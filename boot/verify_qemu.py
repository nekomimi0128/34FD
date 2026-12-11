#!/usr/bin/env python3
"""Boot 34fd.img in headless QEMU, capture screendumps and VGA text memory.

Evidence produced next to this script:
  screenshot-boot.png  - screen right after boot
  screenshot-echo.png  - after typing: h i <Enter> 3 4 x <Backspace>
  vga-text.txt         - decoded 80x25 VGA text buffer for both moments
"""
import os, re, socket, struct, subprocess, sys, time, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
SOCK = "/tmp/34fd-monitor.sock"

def ppm_to_png(ppm_path, png_path):
    data = open(ppm_path, "rb").read()
    # Parse P6 header (whitespace separated, optional comments)
    tokens, i = [], 0
    while len(tokens) < 4:
        while data[i:i+1].isspace():
            i += 1
        if data[i:i+1] == b"#":
            while data[i:i+1] != b"\n":
                i += 1
            continue
        j = i
        while not data[j:j+1].isspace():
            j += 1
        tokens.append(data[i:j]); i = j
    i += 1  # single whitespace after maxval
    assert tokens[0] == b"P6", tokens
    w, h, maxval = int(tokens[1]), int(tokens[2]), int(tokens[3])
    assert maxval == 255
    raw = data[i:i + w * h * 3]
    assert len(raw) == w * h * 3, (len(raw), w, h)
    scan = b"".join(b"\x00" + raw[y * w * 3:(y + 1) * w * 3] for y in range(h))
    def chunk(tag, payload):
        c = struct.pack(">I", len(payload)) + tag + payload
        return c + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(scan))
           + chunk(b"IEND", b""))
    open(png_path, "wb").write(png)
    return w, h

class Monitor:
    def __init__(self, path):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.settimeout(10)
        self.s.connect(path)
        self.buf = b""
        self._until_prompt()
    def _until_prompt(self):
        while b"(qemu)" not in self.buf:
            chunk = self.s.recv(65536)
            if not chunk:
                break
            self.buf += chunk
        out, self.buf = self.buf, b""
        return out.decode("utf-8", "replace")
    def cmd(self, c):
        self.s.sendall((c + "\n").encode())
        return self._until_prompt()

def vga_text(mon):
    out = mon.cmd("xp /4000bx 0xb8000")
    byts = []
    for line in out.splitlines():
        if ":" not in line:
            continue
        byts += [int(t, 16) for t in re.findall(r"0x([0-9a-fA-F]{2})\b", line.split(":", 1)[1])]
    assert len(byts) >= 4000, f"only {len(byts)} bytes from xp"
    rows = []
    for r in range(25):
        row = "".join(chr(byts[(r * 80 + c) * 2]) if 32 <= byts[(r * 80 + c) * 2] < 127 else " "
                      for c in range(80)).rstrip()
        rows.append(row)
    while rows and not rows[-1]:
        rows.pop()
    return rows

def main():
    if os.path.exists(SOCK):
        os.unlink(SOCK)
    proc = subprocess.Popen(
        ["qemu-system-i386", "-fda", os.path.join(HERE, "34fd.img"),
         "-boot", "order=a", "-display", "none",
         "-monitor", f"unix:{SOCK},server,nowait"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try:
        for _ in range(50):
            if os.path.exists(SOCK):
                break
            time.sleep(0.1)
        mon = Monitor(SOCK)
        time.sleep(2.0)  # BIOS + boot sector
        boot_ppm = os.path.join(HERE, "screenshot-boot.ppm")
        mon.cmd(f"screendump {boot_ppm}")
        boot_rows = vga_text(mon)

        for key in ["h", "i", "ret", "3", "4", "x", "backspace"]:
            mon.cmd(f"sendkey {key}")
            time.sleep(0.15)
        time.sleep(0.5)
        echo_ppm = os.path.join(HERE, "screenshot-echo.ppm")
        mon.cmd(f"screendump {echo_ppm}")
        echo_rows = vga_text(mon)
        mon.cmd("quit")
    finally:
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()

    for name in ["boot", "echo"]:
        w, h = ppm_to_png(os.path.join(HERE, f"screenshot-{name}.ppm"),
                          os.path.join(HERE, f"screenshot-{name}.png"))
        print(f"screenshot-{name}.png: {w}x{h}")

    report = ("== after boot ==\n" + "\n".join(boot_rows) +
              "\n\n== after typing h i <Enter> 3 4 x <Backspace> ==\n" +
              "\n".join(echo_rows) + "\n")
    open(os.path.join(HERE, "vga-text.txt"), "w").write(report)
    print(report)

    ok = (boot_rows[:2] == ["34FD kernel", "34>"] and
          echo_rows[:4] == ["34FD kernel", "34> hi", "? hi", "34> 34"])
    print("CHECK:", "PASS" if ok else "FAIL")
    return 0 if ok else 1

if __name__ == "__main__":
    sys.exit(main())

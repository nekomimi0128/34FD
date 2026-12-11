#!/usr/bin/env python3
"""Boot 34fd.img with the serial console on stdio and drive it.

This is the headless equivalent of the developer typing in a
Codespace terminal. The recommended interactive command is the
mux form, because plain "-serial stdio" gives no way to quit
(Ctrl+A x and Ctrl+C both go to the guest; measured 2026-12-11):

    qemu-system-i386 -fda 34fd.img -display none \\
        -chardev stdio,id=s0,mux=on -serial chardev:s0 -monitor chardev:s0

A pty stands in for the terminal. The script waits for the banner
and prompt, types lines (CR enter, LF enter, CRLF enter, DEL and
BS erase), and checks the echo and fresh prompts come back.
QEMU is quit with Ctrl+A x, same as interactively.

Note: QEMU leaves ONLCR on the tty, so the kernel's CRLF arrives
as CR CR LF. Matching normalises that; the raw transcript is
printed as-is.

Exit status 0 and "CHECK: PASS" only if every expectation matched.
"""
import os, pty, select, subprocess, sys, time, tty

HERE = os.path.dirname(os.path.abspath(__file__))
IMG = os.path.join(HERE, "34fd.img")
TIMEOUT = 15.0


class Serial:
    def __init__(self, proc, master):
        self.proc = proc
        self.master = master
        self.buf = b""
        self.transcript = b""

    def _pump(self, deadline):
        left = deadline - time.monotonic()
        if left <= 0:
            return False
        r, _, _ = select.select([self.master], [], [], left)
        if not r:
            return False
        try:
            data = os.read(self.master, 4096)
        except OSError:
            return False
        if not data:
            return False
        self.buf += data
        self.transcript += data
        # tty ONLCR turns the kernel's CRLF into CR CR LF
        self.buf = self.buf.replace(b"\r\r\n", b"\r\n")
        return True

    def expect(self, needle):
        """Wait until needle appears in output; consume through it."""
        deadline = time.monotonic() + TIMEOUT
        while True:
            i = self.buf.find(needle)
            if i >= 0:
                self.buf = self.buf[i + len(needle):]
                return True
            if self.proc.poll() is not None:
                return False
            if not self._pump(deadline):
                return False

    def send(self, data):
        os.write(self.master, data)


def main():
    master, slave = pty.openpty()
    tty.setraw(slave)  # no echo / no CR-LF translation by the pty
    proc = subprocess.Popen(
        ["qemu-system-i386", "-fda", IMG, "-boot", "order=a",
         "-display", "none", "-chardev", "stdio,id=s0,mux=on",
         "-serial", "chardev:s0", "-monitor", "chardev:s0"],
        stdin=slave, stdout=slave, stderr=subprocess.PIPE)
    os.close(slave)
    ser = Serial(proc, master)
    checks = []

    def check(name, ok):
        checks.append((name, ok))
        print(f"  {'ok' if ok else 'FAIL'}: {name}")
        return ok

    try:
        ok = True
        ok &= check("banner", ser.expect(b"34FD kernel\r\n"))
        ok &= check("first prompt", ser.expect(b"34> "))

        ser.send(b"hi\r")                      # CR enter, unknown cmd
        ok &= check("echo hi + unknown error + new prompt",
                    ser.expect(b"hi\r\n? hi\r\n34> "))

        ser.send(b"34x\x7f\r")                 # DEL erases the x
        ok &= check("echo 34x, DEL erase, unknown 34, new prompt",
                    ser.expect(b"34x\x08 \x08\r\n? 34\r\n34> "))

        ser.send(b"ab\x08c\n")                 # BS erases b, LF enter
        ok &= check("echo ab, BS erase, c, LF enter, unknown ac",
                    ser.expect(b"ab\x08 \x08c\r\n? ac\r\n34> "))

        ser.send(b"crlf\r\n")                  # CRLF = one enter
        ok &= check("CRLF single enter + unknown + new prompt",
                    ser.expect(b"crlf\r\n? crlf\r\n34> "))
        # a second prompt would mean CRLF was counted twice
        time.sleep(0.5)
        ser._pump(time.monotonic() + 0.2)
        ok &= check("no double prompt after CRLF",
                    b"34>" not in ser.buf)

        ser.send(b"help\r")
        ok &= check("help lists all commands",
                    ser.expect(b"help\r\n"
                               b"go my li cr dl te td se\r\n"
                               b"co aw rn fr fm sr pr vr\r\n"
                               b"rb st wt clr by help pk\r\n"
                               b"34> "))

        ser.send(b'pr "hello 34"\r')
        ok &= check("pr quoted",
                    ser.expect(b'pr "hello 34"\r\nhello 34\r\n34> '))

        ser.send(b"pr plain text here\r")
        ok &= check("pr unquoted rest of line",
                    ser.expect(b"pr plain text here\r\n"
                               b"plain text here\r\n34> "))

        ser.send(b"pr\r")
        ok &= check("pr with no argument prints empty line",
                    ser.expect(b"pr\r\n\r\n34> "))

        ser.send(b"zz top\r")
        ok &= check("unknown command with argument",
                    ser.expect(b"zz top\r\n? zz\r\n34> "))

        ser.send(b"\r")
        ok &= check("empty line just reprompts",
                    ser.expect(b"\r\n34> "))

        ser.send(b"\x01x")                     # Ctrl+A x: quit QEMU
        try:
            proc.wait(timeout=5)
            check("qemu exited via Ctrl+A x", True)
        except subprocess.TimeoutExpired:
            check("qemu exited via Ctrl+A x", False)
            ok = False
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        os.close(master)

    print("transcript:", repr(ser.transcript))
    passed = all(c for _, c in checks)
    print("CHECK:", "PASS" if passed else "FAIL")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())

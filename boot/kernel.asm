; 34FD kernel (stage 3 prototype: serial console)
; 16-bit real mode. The boot sector loads this at 1000:0000 and
; jumps here with the boot drive number in DL.
;
; Prints "34FD kernel" and the "34> " prompt to BOTH the VGA text
; screen and COM1 serial (115200 8N1), and accepts input from
; either the PS/2 keyboard (int 16h) or the serial line, polled.
; This lets the developer type at the prompt from a host terminal:
;   qemu-system-i386 -fda 34fd.img -display none -serial stdio
; Enter is CR or LF (a CRLF pair counts once). Backspace and DEL
; erase one character but never eat into the prompt.
;
; No commands, no 34xFS yet: this only proves the console works.

        bits 16
        org  0x0000

COM1    equ 0x3F8

start:
        cli
        mov  ax, cs            ; CS = 0x1000 (set by boot sector jump)
        mov  ds, ax
        mov  es, ax
        xor  ax, ax
        mov  ss, ax
        mov  sp, 0x7C00        ; stack below the old boot sector area
        sti
        cld
        mov  [boot_drive], dl  ; handed over by the boot sector

        call serial_init

        ; 80x25 colour text mode (also clears the screen)
        mov  ax, 0x0003
        int  0x10

        mov  si, msg_banner
        call print

prompt:
        mov  byte [line_len], 0
        mov  si, msg_prompt
        call print

.read_key:
        ; serial input waiting?
        mov  dx, COM1+5        ; line status register
        in   al, dx
        test al, 0x01          ; data ready?
        jnz  .serial_key
        ; keyboard input waiting?
        mov  ah, 0x01          ; int 16h AH=01: check keystroke
        int  0x16              ; ZF=1 if none
        jz   .read_key
        xor  ah, ah            ; int 16h AH=00: read keystroke
        int  0x16              ; AL = ASCII, AH = scancode
        jmp  .handle
.serial_key:
        mov  dx, COM1          ; receive buffer
        in   al, dx
.handle:
        cmp  al, 0x0A          ; LF: Enter, unless it follows a CR
        je   .lf
        mov  byte [skip_lf], 0
        cmp  al, 0x0D          ; CR: Enter
        je   .enter_cr
        cmp  al, 0x08          ; Backspace
        je   .backspace
        cmp  al, 0x7F          ; DEL also erases
        je   .backspace
        cmp  al, 0x20          ; ignore control / function keys
        jb   .read_key
        cmp  al, 0x7E
        ja   .read_key

        call putc              ; echo printable character
        inc  byte [line_len]
        jmp  .read_key

.lf:
        cmp  byte [skip_lf], 0
        jne  .swallow_lf       ; second half of a CRLF pair
        jmp  .enter
.swallow_lf:
        mov  byte [skip_lf], 0
        jmp  .read_key

.enter_cr:
        mov  byte [skip_lf], 1 ; swallow a following LF
.enter:
        mov  si, msg_crlf
        call print
        jmp  prompt

.backspace:
        cmp  byte [line_len], 0
        je   .read_key         ; nothing typed: keep the prompt intact
        dec  byte [line_len]
        mov  al, 0x08          ; move back, overwrite with space, move back
        call putc
        mov  al, ' '
        call putc
        mov  al, 0x08
        call putc
        jmp  .read_key

; initialise COM1: 115200 baud, 8 data bits, no parity, 1 stop bit
serial_init:
        push ax
        push dx
        mov  dx, COM1+1        ; interrupt enable: none (we poll)
        xor  al, al
        out  dx, al
        mov  dx, COM1+3        ; line control: set DLAB
        mov  al, 0x80
        out  dx, al
        mov  dx, COM1          ; divisor low: 1 = 115200
        mov  al, 0x01
        out  dx, al
        mov  dx, COM1+1        ; divisor high
        xor  al, al
        out  dx, al
        mov  dx, COM1+3        ; line control: 8N1, DLAB clear
        mov  al, 0x03
        out  dx, al
        mov  dx, COM1+2        ; FIFO control: enable + clear both
        mov  al, 0xC7
        out  dx, al
        mov  dx, COM1+4        ; modem control: DTR + RTS + OUT2
        mov  al, 0x0B
        out  dx, al
        pop  dx
        pop  ax
        ret

; print NUL-terminated string at DS:SI
print:
        lodsb
        test al, al
        jz   .done
        call putc
        jmp  print
.done:
        ret

; print character in AL to VGA (BIOS teletype) and COM1
putc:
        push ax
        push bx
        push cx
        push dx
        mov  [putc_char], al
        ; serial first: wait for transmit holding register empty.
        ; Bounded wait so a machine without COM1 cannot hang us.
        mov  cx, 0xFFFF
        mov  dx, COM1+5        ; line status register
.wait_thre:
        in   al, dx
        test al, 0x20          ; THRE?
        jnz  .send
        loop .wait_thre
        jmp  .vga              ; gave up: VGA only
.send:
        mov  al, [putc_char]
        mov  dx, COM1
        out  dx, al
.vga:
        mov  al, [putc_char]
        mov  ah, 0x0E
        xor  bh, bh            ; page 0
        mov  bl, 0x07          ; light grey on black
        int  0x10
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        ret

msg_banner: db "34FD kernel", 0x0D, 0x0A, 0
msg_prompt: db "34> ", 0
msg_crlf:   db 0x0D, 0x0A, 0
boot_drive: db 0
line_len:   db 0
skip_lf:    db 0
putc_char:  db 0

; 34FD kernel (stage 4 prototype: help / pr commands)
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
; Typed lines are buffered (max 127 chars) and interpreted on
; Enter. Implemented commands: help, pr. Anything else gets a
; short "? <word>" error. No 34xFS yet.

        bits 16
        org  0x0000

COM1    equ 0x3F8
LINE_MAX equ 127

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
        cmp  byte [line_len], LINE_MAX
        jae  .read_key         ; buffer full: ignore

        xor  bx, bx
        mov  bl, [line_len]
        mov  [line_buf+bx], al
        inc  byte [line_len]
        call putc              ; echo printable character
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
        xor  bx, bx
        mov  bl, [line_len]
        mov  byte [line_buf+bx], 0   ; NUL-terminate the line
        call exec_line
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

; interpret line_buf as a command
exec_line:
        mov  si, line_buf
.skip_lead:
        cmp  byte [si], ' '
        jne  .word
        inc  si
        jmp  .skip_lead
.word:
        cmp  byte [si], 0
        je   .done             ; empty line
        mov  [cmd_ptr], si
        mov  di, cmd_help
        call word_eq
        je   .do_help
        mov  si, [cmd_ptr]
        mov  di, cmd_pr
        call word_eq
        je   .do_pr
        ; unknown command: "? <word>"
        mov  si, msg_unknown
        call print
        mov  si, [cmd_ptr]
.unknown_loop:
        lodsb
        test al, al
        jz   .unknown_done
        cmp  al, ' '
        je   .unknown_done
        call putc
        jmp  .unknown_loop
.unknown_done:
        mov  si, msg_crlf
        call print
.done:
        ret

.do_help:
        mov  si, msg_help
        call print
        ret

.do_pr:
        ; SI points just past "pr"; skip spaces
.pr_skip:
        cmp  byte [si], ' '
        jne  .pr_arg
        inc  si
        jmp  .pr_skip
.pr_arg:
        cmp  byte [si], '"'
        je   .pr_quoted
.pr_plain:                     ; print the rest of the line as-is
        lodsb
        test al, al
        jz   .pr_done
        call putc
        jmp  .pr_plain
.pr_quoted:                    ; print until closing quote or NUL
        inc  si
.pr_qloop:
        lodsb
        test al, al
        jz   .pr_done
        cmp  al, '"'
        je   .pr_done
        call putc
        jmp  .pr_qloop
.pr_done:
        mov  si, msg_crlf
        call print
        ret

; compare word at DS:SI with NUL-terminated string at DS:DI.
; ZF=1 if equal and the word ends there (space or NUL).
; On return SI points just past the matched word.
word_eq:
        push si
        push di
.loop:
        mov  al, [di]
        test al, al
        jz   .end_of_cmd
        cmp  al, [si]
        jne  .no
        inc  si
        inc  di
        jmp  .loop
.end_of_cmd:
        cmp  byte [si], 0
        je   .yes
        cmp  byte [si], ' '
        je   .yes
.no:
        pop  di
        pop  si
        or   al, 1             ; ZF=0
        ret
.yes:
        pop  di
        add  sp, 2             ; drop saved SI, keep advanced SI
        xor  al, al            ; ZF=1
        ret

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
msg_unknown: db "? ", 0
cmd_help:   db "help", 0
cmd_pr:     db "pr", 0
msg_help:
        db "go my li cr dl te td se", 0x0D, 0x0A
        db "co aw rn fr fm sr pr vr", 0x0D, 0x0A
        db "rb st wt clr by help pk", 0x0D, 0x0A, 0
boot_drive: db 0
line_len:   db 0
skip_lf:    db 0
putc_char:  db 0
cmd_ptr:    dw 0
line_buf:   times LINE_MAX+1 db 0

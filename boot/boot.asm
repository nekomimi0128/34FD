; 34FD boot sector prototype
; 16-bit real mode, BIOS boot from floppy (loaded at 0000:7C00).
; Prints "34FD" and the "34> " prompt, echoes keyboard input.
; Enter starts a new prompt line. Backspace erases one character
; (but never eats into the prompt).
;
; This is only a boot-sector prototype: no kernel load, no 34xFS yet.

        bits 16
        org  0x7C00

start:
        cli
        xor  ax, ax
        mov  ds, ax
        mov  es, ax
        mov  ss, ax
        mov  sp, 0x7C00        ; stack grows down below the boot sector
        sti
        cld
        mov  [boot_drive], dl  ; BIOS passes the boot drive in DL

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
        xor  ah, ah            ; int 16h AH=00: wait for key
        int  0x16              ; AL = ASCII, AH = scancode

        cmp  al, 0x0D          ; Enter
        je   .enter
        cmp  al, 0x08          ; Backspace
        je   .backspace
        cmp  al, 0x20          ; ignore control / function keys
        jb   .read_key
        cmp  al, 0x7E
        ja   .read_key

        call putc              ; echo printable character
        inc  byte [line_len]
        jmp  .read_key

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

; print NUL-terminated string at DS:SI
print:
        lodsb
        test al, al
        jz   .done
        call putc
        jmp  print
.done:
        ret

; print character in AL (BIOS teletype)
putc:
        push ax
        push bx
        mov  ah, 0x0E
        xor  bh, bh            ; page 0
        mov  bl, 0x07          ; light grey on black
        int  0x10
        pop  bx
        pop  ax
        ret

msg_banner: db "34FD", 0x0D, 0x0A, 0
msg_prompt: db "34> ", 0
msg_crlf:   db 0x0D, 0x0A, 0
boot_drive: db 0
line_len:   db 0

        times 510 - ($ - $$) db 0
        dw 0xAA55              ; boot signature (55 AA on disk)

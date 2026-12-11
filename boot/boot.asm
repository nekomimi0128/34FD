; 34FD boot sector (stage 2: kernel load)
; 16-bit real mode, BIOS boot from floppy (loaded at 0000:7C00).
;
; Loads the kernel from the sectors right after the boot sector
; (LBA 1..KERNEL_SECTORS) into 1000:0000 via int 13h, then jumps
; there with the boot drive number in DL.
;
; KERNEL_SECTORS is passed by build.sh (-DKERNEL_SECTORS=n) from the
; actual kernel.bin size, so the kernel can grow without touching
; this file. Default 1 keeps a bare `nasm boot.asm` working.
;
; Sectors are read one at a time with LBA->CHS conversion
; (1.44MB geometry: 80 cylinders, 2 heads, 18 sectors/track), so
; reads crossing track/head boundaries work on real hardware too.
; Each sector gets 3 attempts with a disk reset in between.
; On failure: prints an error and halts.

        bits 16
        org  0x7C00

%ifndef KERNEL_SECTORS
%define KERNEL_SECTORS 1
%endif

KERNEL_SEG   equ 0x1000
SECTORS_PER_TRACK equ 18
HEADS        equ 2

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

        ; load KERNEL_SECTORS sectors starting at LBA 1 -> 1000:0000
        mov  ax, KERNEL_SEG
        mov  es, ax
        mov  word [lba], 1
        mov  word [remaining], KERNEL_SECTORS

.load_sector:
        mov  byte [retries], 3

.try_read:
        ; LBA -> CHS: sector = LBA % 18 + 1
        ;             head   = (LBA / 18) % 2
        ;             cyl    = (LBA / 18) / 2
        mov  ax, [lba]
        xor  dx, dx
        mov  bx, SECTORS_PER_TRACK
        div  bx                ; AX = LBA/18, DX = LBA%18
        inc  dx
        mov  cl, dl            ; CL = sector (1..18)
        xor  dx, dx
        mov  bx, HEADS
        div  bx                ; AX = cylinder, DX = head
        mov  ch, al            ; CH = cylinder low 8 bits (<=79)
        mov  dh, dl            ; DH = head
        mov  dl, [boot_drive]
        xor  bx, bx            ; ES:BX = destination (offset always 0,
                               ; ES advances by 0x20 per sector)
        mov  ax, 0x0201        ; int 13h AH=02, read 1 sector
        int  0x13
        jnc  .sector_ok

        ; read failed: reset disk and retry
        xor  ah, ah            ; int 13h AH=00: reset
        mov  dl, [boot_drive]
        int  0x13
        dec  byte [retries]
        jnz  .try_read
        jmp  load_error

.sector_ok:
        inc  word [lba]
        mov  ax, es
        add  ax, 0x20          ; next 512 bytes
        mov  es, ax
        dec  word [remaining]
        jnz  .load_sector

        ; hand over to the kernel, boot drive in DL
        mov  dl, [boot_drive]
        jmp  KERNEL_SEG:0x0000

load_error:
        mov  ax, 0x0003        ; 80x25 colour text mode (clears screen)
        int  0x10
        mov  si, msg_error
.print:
        lodsb
        test al, al
        jz   .halt
        mov  ah, 0x0E
        xor  bh, bh
        mov  bl, 0x07
        int  0x10
        jmp  .print
.halt:
        cli
        hlt
        jmp  .halt

msg_error:  db "34FD load error", 0x0D, 0x0A, 0
boot_drive: db 0
retries:    db 0
lba:        dw 0
remaining:  dw 0

        times 510 - ($ - $$) db 0
        dw 0xAA55              ; boot signature (55 AA on disk)

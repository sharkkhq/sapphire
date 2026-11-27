bits 16
org 0x7c00

start:
	cli
	xor ax, ax
	mov ss, ax
	mov sp, 0x7c00
	mov ds, ax

	mov ax, 0xb800
	mov es, ax
	xor di, di
	cld

	mov si, message
	mov ah, 0x0f
	call console.write
.idle:
	hlt
	jmp .idle

message: byte "OK", 0

include "console.asm"
padto 510
word 0xaa55

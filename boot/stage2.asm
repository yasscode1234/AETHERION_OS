; boot/stage2.asm - Stage 2 Bootloader (logique complète)
; Charge le kernel, configure paging, passe en long mode
; Assemble avec: nasm -f bin boot/stage2.asm -o build/stage2.bin

BITS 16
ORG 0x10000

; ============================================================
; CONSTANTES (injectées au build)
; ============================================================
KERNEL_OFFSET     equ 0x100000
KERNEL_LBA_START  equ 33       ; LBA après Stage 1 (1) + Stage 2 (32) = 33
%include "kernel_sectors.inc"
MAX_CHS_READ      equ 16

; Adresse de chargement kernel = 1MB (0x100000)
; En mode réel, segment:offset 16-bit max = 0xFFFF:0xFFFF = 0x10FFEF
; Pour 0x100000 : utiliser 0xFFFF:0x0010 (0xFFFF0 + 0x10 = 0x100000)
KERNEL_SEG        equ 0xFFFF   ; Segment pour atteindre 1MB via INT 13h AH=42h
KERNEL_OFF        equ 0x0010   ; Offset pour atteindre 1MB (0xFFFF0 + 0x10 = 0x100000)

; Codes de debug Stage 2 (affichés via INT 10h AH=0Eh)
S2_DBG_ENTRY      equ 'A'      ; Entrée Stage 2
S2_DBG_CPU_CHK    equ 'B'      ; Test CPU 64-bit
S2_DBG_CPU_OK     equ 'C'      ; CPU 64-bit OK
S2_DBG_LBA_CHK    equ 'D'      ; Test support LBA
S2_DBG_LBA_OK     equ 'E'      ; LBA supporté
S2_DBG_LBA_READ   equ 'F'      ; Lecture LBA kernel
S2_DBG_LBA_DONE   equ 'G'      ; Lecture LBA OK
S2_DBG_CHS_FB     equ 'H'      ; Fallback CHS
S2_DBG_CHS_DONE   equ 'J'      ; Lecture CHS OK
S2_DBG_PM_GDT     equ 'K'      ; Chargement GDT
S2_DBG_PM_CR0     equ 'L'      ; CR0.PE=1 (protected mode)
S2_DBG_PM_JMP     equ 'M'      ; Saut far vers pm_entry
S2_DBG_PG_CR3     equ 'N'      ; CR3 = PML4
S2_DBG_PG_PML4    equ 'O'      ; PML4 configuré
S2_DBG_PG_PDPT    equ 'P'      ; PDPT configuré
S2_DBG_PG_PD      equ 'Q'      ; PD configuré
S2_DBG_PG_CR4     equ 'R'      ; CR4.PAE=1
S2_DBG_PG_EFER    equ 'S'      ; EFER.LME=1
S2_DBG_PG_CR0_PG  equ 'T'      ; CR0.PG=1 (paging)
S2_DBG_LM_JMP     equ 'U'      ; Saut far vers lm_entry
S2_DBG_LM_READY   equ 'V'      ; Long mode prêt
S2_DBG_KERNEL_JMP equ 'W'      ; Saut vers kernel
S2_ERR_CPU_ID     equ '1'      ; CPUID non supporté
S2_ERR_CPU_LM     equ '2'      ; Long mode non supporté
S2_ERR_LBA        equ '3'      ; LBA non supporté
S2_ERR_DISK       equ '4'      ; Erreur lecture disque
S2_ERR_CHS        equ '5'      ; Erreur CHS

stage2_start:
    cli
    ; IMMEDIATE DEBUG: Stage 2 entry - print 'A' FIRST before anything else
    call dbg_putc
    db S2_DBG_ENTRY
    
    ; IMPORTANT: Stage 2 est chargé à 0x1000:0x0000 (physique 0x10000)
    ; ORG 0x10000 signifie que les labels sont relatifs à 0x10000
    ; Mais le far jump depuis Stage 1 met CS=0x1000, IP=0
    ; Donc DS doit être 0x1000 pour accéder aux données à 0x10000+
    mov ax, 0x1000
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x9000

    ; Récupérer le drive de boot depuis l'adresse fixe en mémoire basse (0x7BFF)
    ; ATTENTION: DS=0x1000, donc [0x7BFF] accéderait à 0x17BFF au lieu de 0x7BFF
    ; Il faut temporairement mettre DS=0 pour lire l'adresse physique 0x7BFF
    push ds
    xor ax, ax
    mov ds, ax
    mov dl, [0x7BFF]
    pop ds              ; Restaurer DS=0x1000
    mov [boot_drive], dl ; Sauvegarder dans boot_drive (DS=0x1000)

    ; --- Obtenir la géométrie du disque (INT 13h AH=08h) ---
    call get_drive_params

    ; --- 1. CPU 64-bit check ---
    call dbg_putc
    db S2_DBG_CPU_CHK
    call check_cpu64
    jc .cpu_err_lm
    call dbg_putc
    db S2_DBG_CPU_OK

    ; --- 2. LBA support ---
    call dbg_putc
    db S2_DBG_LBA_CHK
    mov ah, 0x41
    mov bx, 0x55AA
    mov dl, [boot_drive]
    int 0x13
    jnc .lba_ok
    cmp bx, 0xAA55
    jne .lba_fail
    test cl, 1
    jz .lba_fail

.lba_ok:
    call dbg_putc
    db S2_DBG_LBA_OK

    ; --- 3. Read kernel via LBA ---
    call dbg_putc
    db S2_DBG_LBA_READ
    ; DS is already 0x1000 (set at stage2_start), DAP is in same segment
    mov si, dap
    mov ah, 0x42
    mov dl, [boot_drive]
    int 0x13
    jnc .lba_read_ok

    ; Erreur LBA - afficher code erreur AH
    mov al, ah
    call dbg_put_hex
    call dbg_putc
    db S2_ERR_DISK
    jmp .lba_fail

.lba_read_ok:
    call dbg_putc
    db S2_DBG_LBA_DONE
    jmp .kernel_loaded

.lba_fail:
    ; --- Fallback CHS ---
    call dbg_putc
    db S2_DBG_CHS_FB
    call read_chs
    jc .disk_err
    call dbg_putc
    db S2_DBG_CHS_DONE

.kernel_loaded:
    ; --- 4. Protected mode ---
    call dbg_putc
    db S2_DBG_PM_GDT
    lgdt [gdt_ptr]

    call dbg_putc
    db S2_DBG_PM_CR0
    mov eax, cr0
    or al, 1
    mov cr0, eax

    call dbg_putc
    db S2_DBG_PM_JMP
    jmp 0x08:pm_entry

.cpu_err:
    call dbg_putc
    db S2_ERR_CPU_ID
    mov si, msg_cpu_id
    jmp .die
.cpu_err_lm:
    call dbg_putc
    db S2_ERR_CPU_LM
    mov si, msg_cpu_lm
    jmp .die
.disk_err:
    call dbg_putc
    db S2_ERR_DISK
    mov si, msg_disk
.die:
    call print
    hlt

; ============================================================
; ROUTINES 16-BIT
; ============================================================

check_cpu64:
    ; Test si CPUID est supporté (bit 21 EFLAGS modifiable)
    pushfd
    pop eax
    mov ecx, eax
    xor eax, 1<<21
    push eax
    popfd
    pushfd
    pop eax
    push ecx
    popfd
    xor eax, ecx
    test eax, 1<<21
    jz .no_cpuid

    ; CPUID supporté - vérifier fonction étendue 0x80000001
    mov eax, 0x80000000
    cpuid
    cmp eax, 0x80000001
    jb .no_lmode

    mov eax, 0x80000001
    cpuid
    test edx, 1<<29        ; Bit 29 = Long Mode (LM)
    jz .no_lmode

    clc
    ret

.no_cpuid:
.no_lmode:
    stc
    ret

; ============================================================
; Lecture CHS fallback pour le kernel
; Retourne: CF=1 si erreur, CF=0 si OK
; SANS debug verbose
; ============================================================
read_chs:
    ; Convertir LBA en CHS pour le kernel
    mov eax, KERNEL_LBA_START
    xor edx, edx
    div dword [secs_trk]
    inc edx
    mov cl, dl
    mov ch, 0
    xor edx, edx
    div dword [heads]
    mov dh, dl
    mov ch, al
    
    mov ah, 0x02
    mov al, 1
    mov dl, [boot_drive]
    mov bx, KERNEL_OFF
    mov ax, KERNEL_SEG
    mov es, ax
    int 0x13
    jc .chs_error
    
    clc
    ret

.chs_error:
    stc
    ret

; ============================================================
; Obtenir les paramètres du disque (INT 13h AH=08h)
; Met à jour heads et secs_trk
; SANS debug verbose
; ============================================================
get_drive_params:
    push ax
    push bx
    push cx
    push dx
    push es
    push di
    mov ah, 0x08
    mov dl, [boot_drive]
    int 0x13
    jc .use_defaults

    ; Sectors per track = CL & 0x3F
    movzx ax, cl
    and ax, 0x3F
    mov [secs_trk], ax

    ; Heads = DH + 1
    movzx ax, dh
    inc ax
    mov [heads], ax

    pop di
    pop es
    pop dx
    pop cx
    pop bx
    pop ax
    ret

.use_defaults:
    ; Valeurs par défaut pour disquette 1.44MB
    mov word [secs_trk], 18
    mov word [heads], 2
    pop di
    pop es
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================
; ROUTINES DEBUG
; ============================================================

; Affiche un caractère de debug (passé en DB après CALL)
dbg_putc:
    pop si              ; Récupère l'adresse de retour (qui pointe sur le DB)
    lodsb               ; Charge le caractère
    push si             ; Remet l'adresse suivante comme retour
    mov ah, 0x0E
    mov bx, 0x0007      ; Page 0, attribut blanc sur noir
    int 0x10
    ret

; Affiche AL en hexa (2 chiffres)
dbg_put_hex:
    push ax
    shr al, 4
    call dbg_put_nibble
    pop ax
    call dbg_put_nibble
    ret

dbg_put_nibble:
    and al, 0x0F
    add al, '0'
    cmp al, '9'
    jbe .put
    add al, 7           ; 'A' - '9' - 1
.put:
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    ret

; Affiche une chaîne terminée par 0 (SI = adresse)
print:
    lodsb
    test al, al
    jz .ret
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp print
.ret:
    ret

; ============================================================
; DATA
; ============================================================
boot_drive    db 0
heads         dw 2
secs_trk      dw 18
msg_cpu_id    db "CPU ID not supported", 0x0D, 0x0A, 0
msg_cpu_lm    db "Long mode not supported", 0x0D, 0x0A, 0
msg_disk      db "Kernel disk error", 0x0D, 0x0A, 0

; DAP pour kernel (Disk Address Packet)
align 16
dap:
    db 0x10             ; Taille du paquet (16 octets)
    db 0                ; Réservé
    dw 1                ; Nombre de secteurs à lire (1 secteur pour test)
    dw KERNEL_OFF       ; Offset de destination
    dw KERNEL_SEG       ; Segment de destination
    dq KERNEL_LBA_START ; LBA de départ (64-bit)

; ============================================================
; GDT pour Protected Mode
; ============================================================
gdt_start:
    dq 0                ; Null descriptor

gdt_code:               ; Code segment 32-bit
    dw 0xFFFF           ; Limit 0-15
    dw 0x0000           ; Base 0-15
    db 0x00             ; Base 16-23
    db 0x9A             ; Access: Present, Ring 0, Code, Readable
    db 0xCF             ; Flags: 4KB granularity, 32-bit, Limit 16-19
    db 0x00             ; Base 24-31

gdt_data:               ; Data segment 32-bit
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 0x92             ; Access: Present, Ring 0, Data, Writable
    db 0xCF
    db 0x00

gdt_end:

gdt_ptr:
    dw gdt_end - gdt_start - 1
    dd gdt_start

CODE_SEG equ gdt_code - gdt_start
DATA_SEG equ gdt_data - gdt_start

; ============================================================
; PROTECTED MODE ENTRY
; ============================================================
BITS 32
pm_entry:
    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x90000

    ; --- 5. Paging setup ---
    call dbg_putc
    db S2_DBG_PG_CR3
    mov eax, pml4_table
    mov cr3, eax

    call dbg_putc
    db S2_DBG_PG_PML4
    ; PML4[0] -> PDPT
    mov dword [pml4_table], pdpt_table + 3  ; Present + RW

    call dbg_putc
    db S2_DBG_PG_PDPT
    ; PDPT[0] -> PD
    mov dword [pdpt_table], pd_table + 3

    call dbg_putc
    db S2_DBG_PG_PD
    ; PD[0] -> 2MB page at 0x00000000
    mov dword [pd_table], 0x00000083  ; Present + RW + PS (2MB)

    call dbg_putc
    db S2_DBG_PG_CR4
    mov eax, cr4
    or eax, 1<<5        ; PAE
    mov cr4, eax

    call dbg_putc
    db S2_DBG_PG_EFER
    mov ecx, 0xC0000080 ; EFER MSR
    rdmsr
    or eax, 1<<8        ; LME
    wrmsr

    call dbg_putc
    db S2_DBG_PG_CR0_PG
    mov eax, cr0
    or eax, 1<<31       ; PG
    mov cr0, eax

    ; --- 6. Long Mode ---
    call dbg_putc
    db S2_DBG_LM_JMP
    jmp CODE_SEG:lm_entry

; ============================================================
; LONG MODE ENTRY
; ============================================================
BITS 64
lm_entry:
    ; Setup 64-bit segments
    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    call dbg_putc
    db S2_DBG_LM_READY

    ; --- 7. Jump to kernel ---
    call dbg_putc
    db S2_DBG_KERNEL_JMP
    jmp KERNEL_OFFSET

; ============================================================
; PAGE TABLES (identity mapped 2MB)
; ============================================================
align 4096
pml4_table:
    times 512 dq 0

pdpt_table:
    times 512 dq 0

pd_table:
    times 512 dq 0

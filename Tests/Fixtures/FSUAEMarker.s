        ; Original AmigaDOS fixture. Build twice to mark entry under KickEmu
        ; and to mark resumption of the outer startup-sequence after the slave exits.
        section marker,code

TaggedOpenLibrary equ -810
CloseLibrary      equ -414
Open              equ -30
Close             equ -36
Write             equ -48
DOSLibraryTag     equ 4
ModeNewFile       equ 1006

        movem.l d2-d3/d7/a6,-(sp)
        moveq   #20,d7
        move.l  (4).w,a6
        moveq   #DOSLibraryTag,d0
        jsr     (TaggedOpenLibrary,a6)
        tst.l   d0
        beq.s   .exit
        move.l  d0,a6

        lea     (MarkerPath,pc),a0
        move.l  a0,d1
        move.l  #ModeNewFile,d2
        jsr     (Open,a6)
        tst.l   d0
        beq.s   .closeDOS
        move.l  d0,d7
        move.l  d0,d1
        lea     (MarkerData,pc),a0
        move.l  a0,d2
        moveq   #4,d3
        jsr     (Write,a6)
        move.l  d7,d1
        move.l  d0,d7
        jsr     (Close,a6)
        cmpi.l  #4,d7
        bne.s   .writeFailed
        tst.l   d0
        beq.s   .writeFailed
        moveq   #0,d7
        bra.s   .closeDOS
.writeFailed:
        moveq   #20,d7

.closeDOS:
        move.l  a6,a1
        move.l  (4).w,a6
        jsr     (CloseLibrary,a6)
.exit:
        move.l  d7,d0
        movem.l (sp)+,d2-d3/d7/a6
        rts

        ifnd    HOST_MARKER
MarkerPath: dc.b "SYS:wsb-started",0
        else
MarkerPath: dc.b "SYS:wsb-returned",0
        endc
MarkerData: dc.b "WSB",10
        even

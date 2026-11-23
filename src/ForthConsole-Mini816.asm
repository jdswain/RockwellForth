********************************************************************************
* Console for the Mini816                                                      *
*                                                                              *
* The Mini816 (OS16's Hardware/Mini816) keeps the Forth in its flash, bank     *
* $09, behind a stub (OS16's rom/forth816.asm) that MiniMon's go 090000 runs:  *
* it copies the 16K to bank 1 at FORTH_BASE ($C000) and jumps to FORTH_COLD    *
* here, with the data bank 1 and the direct page 0. The Forth runs there at    *
* the T20K's addresses: code, dictionary, user area, TIB and block buffers in  *
* bank 1 ($01:1000-$01:FFFF), the direct page and the return stack in bank 0   *
* ($00:0040-$00:00FF, $00:0100-$00:01FF). Bank 1's $0000-$0FFF are MiniMon's   *
* (its screen, keyboard ring and line), as is bank 0's $0200-$02FF.            *
*                                                                              *
* The console is MiniMon's, through its BIOS: the table of JMLs at $00:FF00,   *
* each entry called by JSL from any bank, with the caller's widths, D and DBR  *
* kept (OS16's doc/Mini816_ROM_Plan.md, section 4). It writes to the screen    *
* (the VDP's 40 x 24 text) and the serial port, and reads the keyboard or the  *
* serial port. BYE goes back to MiniMon's prompt by mon_warm.                  *
*                                                                              *
* CON_INIT, CON_EMIT, CON_KEY, CON_QTERM and CON_BYE are the entry points the  *
* Forth uses, called with 8 bit registers, as for the T20K's console. No zero  *
* page is used: the BIOS has its own direct page and uses the Forth's return   *
* stack, some 20 bytes and what its routines push.                            *
********************************************************************************

	;; MiniMon's BIOS table, called by JSL
		bios_init = $00ff00	;the console set up again, the screen cleared
		bios_putc = $00ff04	;A: written
		bios_getc = $00ff08	;A: read, waited for
		bios_peek = $00ff0c	;carry set if a key is waiting (not taken)
		mon_warm  = $00ff14	;back to MiniMon's prompt
		bios_sdinit  = $00ff1c	;the SD card started
		bios_sdread  = $00ff20	;X, A: a parameter block; its block of 512 read
		bios_sdwrite = $00ff24	;and written
		bios_flread  = $00ff2c	;the flash's banks $0B-$0E, the same
		bios_flwrite = $00ff30

	;; The cold start, at FORTH_BASE+$200B: the stub's go 090000. CLD/WRM
	;; cleared, so the dictionary is started afresh; FORTH_ENTRY, just
	;; before, at +$2008, is the warm start (the stub's go 090004), which
	;; keeps it if this Forth left it there.
FORTH_COLD:	STZ CLD_WARM
		STZ CLD_WARM+1
		JMP COLD+5
		errorif FORTH_ENTRY != FORTH_BASE+$2008, "FORTH_ENTRY is not at FORTH_BASE+$2008"
		errorif FORTH_COLD != FORTH_BASE+$200b, "FORTH_COLD is not at FORTH_BASE+$200B"

	;; The console set up: the serial port, the screen (cleared) and the
	;; keyboard.
CON_INIT:	JSL bios_init
		RTS

	;; Character in A, written. Preserves A, X and Y. A NUL (CR's last) is
	;; left out.
CON_EMIT:	CMP #0
		BEQ con_e1
		JSL bios_putc
con_e1:		RTS

	;; Waits for a key and returns it in A. Preserves X and Y. Backspace
	;; is Delete, which EXPECT erases with (the keyboard's Del is $7F
	;; already).
CON_KEY:	JSL bios_getc
		CMP #$08
		BNE con_k1
		LDA #$7f
con_k1:		RTS

	;; A 1 if a key is waiting, 0 if not; the key is left for KEY.
	;; Preserves X and Y.
CON_QTERM:	JSL bios_peek
		LDA #0
		ROL A
		RTS

	;; BYE: the line ended, and back to MiniMon's prompt.
CON_BYE:	LDA #$0d
		JSR CON_EMIT
		LDA #$0a
		JSR CON_EMIT
		JML mon_warm

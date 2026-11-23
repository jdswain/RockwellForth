********************************************************************************
*                                                                              *
*                            Rockwell Forth Kernel                             *
*                                                                              *
*                      Based on FIG-FORTH with extensions.                     *
*                                                                              *
********************************************************************************
;
;                        Through the courtesy of
;
;                         FORTH INTEREST GROUP
;                            P.O. BOX  2154
;                         OAKLAND, CALIFORNIA
;                                94621
;
;
;                             Release 1.1
;
;                        with compiler security
;                                  and
;                        variable length names
;
;    Further distribution must include the above notice.
;    The FIG installation Manual is required as it contains
;    the model of FORTH and glossary of the system.
;    Available from FIG at the above address for **.** postpaid.
;
;    Translated from the FIG model by W.F. Ragsdale with input-
;    output given for the Rockwell System-65. Transportation to
;    other systems requires only the alteration of :
;                 XEMIT, XKEY, XQTER, XCR, AND RSLW
;
;    Equates giving memory assignments, machine
;    registers, and disk parameters.
;

; This version targets the R6501Q microcontroller. It has the same instruction
; set as the R65F11 and R65F12 but the memory layout is different.

* Target Machines
	;; R6501Q microcontroller with built in I/O
	machine_R6501Q = "R6501Q"

	;;  65C02 cpu with 6551 serial port
	machine_65C02 = "65C02"

	;; 65C816 emulator with emulated 6551
	machine_65C816 = "65C816"

	;; Tang Nano 20K FPGA board: 65C816 in native mode, 6551 at $0200, text
	;; display and ADB keyboard. See ForthConsole-T20K.asm.
	machine_T20K = "T20K"

	;; The same as a ROM at $C000 in place of the board's monitor.
	machine_T20KROM = "T20KROM"

	;; OS16, the 65C816 machines' operating system: the T20K's Forth in a
	;; bank of its own, in a Terminal window. See ForthConsole-OS16.asm.
	machine_OS16 = "OS16"

	;; The Mini816 (OS16's Hardware/Mini816): the T20K's Forth in bank 1,
	;; started from MiniMon's flash. See ForthConsole-Mini816.asm.
	machine_Mini816 = "Mini816"

	;; 	machine := machine_65C816
	if machine {
	  message "Assembling for ", machine
	} else {
	  message "Target machine needs to be defined:"
	  message "   -Dmachine=\"R6501Q\""
	  message "   -Dmachine=\"65C02\""
	  message "   -Dmachine=\"65C816\""
	  message "   -Dmachine=\"T20K\""
	  message "   -Dmachine=\"T20KROM\""
	  message "   -Dmachine=\"OS16\""
	  message "   -Dmachine=\"Mini816\""
	}
	
	if machine == machine_R6501Q {
        cpu := "R6501Q"
	    stack_base := $00
	    start_offset := $400
	} else if machine == machine_65C02 {
        cpu := "R65C02"
	    stack_base := $0100
	    start_offset := $40d			; pads the kernel so the vectors land at $FFFA
	} else if machine == machine_65C816 {
        cpu := "65C816"
	    stack_base := $0100
	    start_offset := $400-$14+$0a-$0b-$09+$1d ; Space for extra vectors
	} else {
	;; T20K, T20KROM, OS16 and Mini816
        cpu := "65C816"
	    stack_base := $0100
	    start_offset := $1007			; pads the kernel so the vectors end the image
	    ext_size := $100				; of that, kept for more dictionary headers
	}

	;; t20k: either of the two Tang Nano 20K targets
	if machine == machine_T20K {
	    t20k := 1
	    FORTH_BASE := $a000
	} else if machine == machine_T20KROM {
	    t20k := 1
	    FORTH_BASE := $c000
	} else if machine == machine_OS16 {
	    t20k := 1				; the T20K's layout, in OS16's bank
	    FORTH_BASE := $a000
	} else if machine == machine_Mini816 {
	    t20k := 1				; the T20K's layout, in bank 1
	    FORTH_BASE := $c000
	} else {
	    t20k := 0
	}

	;; os16: OS16 runs the Forth, in a bank of its own (D, S, the data and
	;; program banks all that bank). The console is OS16's terminal, and no
	;; code is written to: the indirect jumps, whose pointers JMP (a)
	;; would read from bank 0, go through the stack instead.
	if machine == machine_OS16 {
	    os16 := 1
	} else {
	    os16 := 0
	}

	;; m816: the Mini816. MiniMon's go 090000 runs a stub in the flash that
	;; copies the Forth to bank 1 and starts it there, its data and program
	;; banks 1: the code, the dictionary, the user area, the TIB and the
	;; block buffers all in bank 1, at the T20K's addresses. The direct page
	;; (D = 0) and the return stack are bank 0's page 0 and 1, as they are
	;; on any 65C816, so what reads the stacks by an absolute address, which
	;; the data bank would make bank 1's, reads them by a long one instead
	;; ((LOOP), (+LOOP), LEAVE, R, PICK, and SETUP's STA N,Y). The jumps through W are OS16's
	;; (stackjmp, below). The console is MiniMon's BIOS, by JSL.
	;; Bank 1's $0000-$0FFF are MiniMon's, never touched.
	if machine == machine_Mini816 {
	    m816 := 1
	} else {
	    m816 := 0
	}

	;; stackjmp: no JMP (W) at W-1, which would be code written to and,
	;; on OS16, a JMP (a) with its pointer in bank 0: NEXT, EXECUTE and
	;; the interrupt check push the code's address, less one, for an RTS.
	;; On the Mini816 W-1's JMP would be in bank 1, the program bank.
	if os16 {
	    stackjmp := 1
	} else if m816 {
	    stackjmp := 1
	} else {
	    stackjmp := 0
	}

* Memory layout

	;; The original keeps its user variables and terminal input buffer in
	;; page 3 and starts the dictionary at $0400. On the Tang Nano 20K
	;; $0200-$0FFF is the I/O block, so everything moves above it, and the
	;; dictionary gets what is left below the Forth itself.
	;;
	;; FORTH_BASE is where the 16 KB of the Forth are: the development ROM,
	;; then at +$2000 the console driver and at +$3000 the kernel. For T20K
	;; it is at $A000, a program in RAM below MiniMon's ROM, loaded with the
	;; monitor's ld command and started with go at FORTH_ENTRY. For T20KROM
	;; it is at $C000, a ROM in place of the monitor with its vectors at $FFFA.
	;;
	;; native: the processor is a 65C816 in native mode. Direct page indexing
	;; does not wrap there, and TXS with an 8 bit X clears the high byte of S.
	if t20k {
	    native := 1
	    USER_BASE := $1000			; user variables, TIB at +$80
	    DICT_BASE := $1100			; RAM dictionary
	    BUF_FIRST := FORTH_BASE-$808	; disk buffers (two of $404 bytes)
	    BUF_LIMIT := FORTH_BASE
	    ROM_SCAN := >FORTH_BASE		; page the search for a ROM starts at
	} else {
	    native := 0
	    USER_BASE := $0300
	    DICT_BASE := $0400
	    BUF_FIRST := $17f8
	    BUF_LIMIT := $2000
	    ROM_SCAN := $04
	}

* R6501Q Hardware Registers 	

	;; $00-$0F - internal ports
	
    	PortA := $0000
        PortB := $0001
        PortC := $0002
        PortD := $0003
        PortE := $0004
        PortF := $0005
        PortG := $0006

	;; $10-$1F- internal registers

    	ClearIntFlag := $0010
        IFR := $0011
        IER := $0012
        MCR := $0014
        SCCR := $0015
        SCSR := $0016
        SRDR := $0017
        LCACLR := $0018
        UCA := $0019
        LCA := $001a
        LCBCLR := $001c
        UCB := $001d
    	LCB := $001e

	;; Zero page RAM usage (Note that the R6501Q stack is also in zero page)
	
        IRQVEC := $0040			; User IRQ vector, points to (COLD)
        NMIVEC := IRQVEC+2		; User NMI vector, points to (COLD)
		UKEY := NMIVEC+2		; User keyboard input vector, points to (IN)
		UEMIT := UKEY+2			; User output vector, points to (OUT)
    	UP := UEMIT+2			; user area pointer.
    	INTFLAG := UP+2
	 ;; W-1 := $004b 	        ; Contains $6C to make W a jump location
        W := INTFLAG+2			; code field pointer.
        IP := W+2				; interpretive pointer.
	;;  N-1 := $0050
        N := IP+3				; N is general purpose scratch area
        XSAVE := N+8
    	INTVEC := XSAVE+2
		TOS := INTVEC+2			; Top of data stack, in zero page.

	;; 5D to C1 is parameter (data) stack (100 bytes).
	;; C2 to FF is return stack.

	;; Page 1 RAM usage

	;;  For R65F11 and R65F12 the disk registers are at 100-106,
	;;  For the R6501Q these registers are at E000 and E100.
	;;  For 65C02 the stack is in page 1

	;; Page 2 RAM usage

	;; Page 2 is not used
	
	;; Page 3 RAM usage - User variables
	
    	TIBX := USER_BASE		; Terminal Input Buffer address
        RO := TIBX+2				; Return stack base address
        SO := RO+2				; Parameter stack base address
        UC_L := SO+2			; Number of characters per line
        UV_PAD := UC_L+2			; Location of PAD in memory
        UR_W := UV_PAD+2			; CFA of UR/W orphan word
        UV_BASE := UR_W+2			; Current I/O base number
        CLD_WARM := UV_BASE+2		; Cold/Warm reset flag
        UV_IN := CLD_WARM+2		; Byte offset in current input stream
        UV_DPL := UV_IN+2				; Number of decimals in double precision input
        UV_HLD := UV_DPL+2			; Address of current output
        DISKNO := UV_HLD+2			; Number of selected disk drive
        CYLINDER := DISKNO+2	; Track of each disk
        B_SIDE := CYLINDER+4	; Blocks per side per disk

	;; 31E - 37E used by development ROM
	;; 380 - 3FF TIB
	
(*
	Disk controller registers. For the R6501Q the disk registers must be available
	at both $E000 and $E100. This should be fixed.
*)
	if t20k {
	;; There is no disk controller yet. These point at eight zero bytes at
	;; the start of the ROM so that anything polling the status sees "idle"
	;; and returns, rather than hanging on whatever happens to be there.
    	DSK_STATUS := FORTH_BASE+$2000
        DSK_TRACK := FORTH_BASE+$2001
        DSK_SECTOR := FORTH_BASE+$2002
        DSK_DATA := FORTH_BASE+$2003
        DSK_CTL := FORTH_BASE+$2006
	} else {
    	DSK_STATUS := $e000
        DSK_TRACK := $e101
        DSK_SECTOR := $e102
        DSK_DATA := $e103
        DSK_CTL := $e106
	}

(*
	This is a 4k ROM starting at $F400, but the first $400 bytes are not used
*)

	if t20k {
	;; An 8k ROM: the console driver sits in front of the kernel proper.
    		ORG := FORTH_BASE+$2000
			FILL.B 8, 0			; stand-in disk registers, see above
	if os16 {
			Include "ForthConsole-OS16.asm"	; the link to OS16 first, at +$2008
	} else if m816 {
FORTH_ENTRY:	JMP COLD+5			; the warm start (the stub's at 090004)
			Include "ForthConsole-Mini816.asm"
	} else {
FORTH_ENTRY:	JMP COLD+5			; where the monitor's go command starts it
			Include "ForthConsole-T20K.asm"
	}
	;; Room for dictionary headers that do not fit in the development ROM,
	;; which is full. ForthDevelopment.asm fills it.
EXT_BASE:
    		ORG := EXT_BASE+ext_size
	if os16 == 0 {
	if m816 == 0 {
 			FILL.B start_offset-ext_size, $ff
	}
	}
	} else {
    		ORG := $f000
 			FILL.B start_offset, $ff
	}

;; Data table of initial values for registers, used by INIT 
INITTAB:    DATA.W USER_BASE+$80		; TIB
			DATA.W $00c2				; S0
			DATA.W $00ff				; R0
			DATA.W $0050				; C/L
			DATA.W USER_BASE+$7e		; UPAD
	if os16 {
			DATA.W FILERW				; UR/W: blocks on a file
	} else if m816 {
			DATA.W BLKRW				; UR/W: the BIOS's blocks
	} else {
			DATA.W DISK					; UR/W
	}
			DATA.W $000a				; BASE
;;
;;    LIT
;;
LIT:		DATA.W LIT+2
	if native {
    		REP #$30
    		LDY IP
    		LDA $0000,Y
    		DEX 
    		DEX 
    		STA 0,X
    		INY 
    		INY 
    		JMP NEXTY
	} else {
  			LDA (IP),Y
    		PHA 
    		INC IP
    		BNE L30
    		INC IP+1
L30    		LDA (IP),Y
	}
L31    		INC IP
    		BNE PUSH
    		INC IP+1
;
PUSH:		DEX 
    		DEX 
;
PUT_: 		STA 1,X
    		PLA 
    		STA 0,X
;
;    NEXT is the address interpreter that moves from machine
;    level word to word.
;
NEXT: 		BIT INTFLAG			; Check if INTFLAG is set
    		BMI HANDLEINT
	if native {
	;; The 65C816 moves the code field address and steps IP as words, with
	;; IP in a 16 bit Y while it does. The registers are 8 bits again, and
	;; Y is 0, before the word runs. X keeps the data stack pointer through
	;; the change of width, its high byte being 0.
	;;
	;; NEXTY is the entry for the words below that already have 16 bit
	;; registers and the new IP in Y, which saves storing IP and loading it
	;; again. They skip the interrupt test, which the next word makes.
NOINT  		REP #$30
    		LDY IP
NEXTY  		LDA $0000,Y			; Fetch code field address pointed
    		STA W				; to by IP.
    		INY 				; Increment IP by two.
    		INY 
    		STY IP
	if stackjmp {
	;; JMP (W) would read W in bank 0 (OS16) or JMP W-1 be in bank 1 (the
	;; Mini816): the code field's address is pushed instead, less one,
	;; for an RTS to go to.
    		TAY
    		LDA $0000,Y
    		DEC A
    		PHA
    		SEP #$30
    		LDY #0
    		RTS
	} else {
    		SEP #$30
    		LDY #0
	}
	} else {
NOINT  		LDY #$01
    		LDA (IP),Y			; Fetch code field address pointed
    		STA W+1				; to by IP.
    		DEY 
    		LDA (IP),Y
    		STA W
    		CLC 				; Increment IP by two.
    		LDA IP
    		ADC #2
    		STA IP
    		BCC L54
    		INC IP+1
	}
L54    		JMP W-1				; Jump to an indirect jump (W) which
;                                 vectors to code pointed to by a code
;                                 field. 
HANDLEINT:	BVS NOINT			; Are interrupts disabled?
    		LDA INTVEC
    		STA W				; Jump to int vector
    		LDA INTVEC+1
    		STA W+1
    		LDA #$40
    		STA INTFLAG
    		LDY #0
	if stackjmp {
    		JMP JUMPW
	} else {
    		JMP W-1
	}
	if stackjmp {
;; JMP (W) through the stack, on OS16 and the Mini816 (NEXT's own is
;; inline). Y is 0, and A not kept.
JUMPW  		REP #$20
    		LDA (W)
    		DEC A
    		PHA
    		SEP #$20
    		RTS
	}
;;
;;    CLIT pushes the next inline byte to data stack
;;
CLIT:		DATA.W CLIT+2
    		LDA (IP),Y
    		PHA 
    		TYA 
    		BEQ L31				; a forced branch into LIT
;;
;; 
SETUP:		ASL A
    		STA N-1
L63    		LDA 0,X
	if m816 {
	;; STA N,Y is absolute (there is no direct page,Y), in the data bank,
	;; bank 1: N,X is the direct page's
    		PHX
    		TYX
    		STA N,X
    		PLX
	} else {
    		STA N,Y
	}
    		INX 
    		INY 
    		CPY N-1
    		BNE L63
    		LDY #$00
    		RTS 
;;
;;    EXECUTE
;;
EXECUTE:    DATA.W EXECUTE+2
    		LDA 0,X
    		STA W
    		LDA 1,X
    		STA W+1
    		INX 
    		INX 
	if stackjmp {
    		JMP JUMPW
	} else {
    		JMP W-1				; to JMP (W) in z-page
	}
;;
;;    BRANCH
;;
BRAN:		DATA.W BRAN+4		; CLC is start of BRANCH, 
   			LDX XSAVE			; Restore X is used internally
   			CLC 
	if native {
    		REP #$30
    		LDA (IP)
    		ADC IP
    		TAY 
    		JMP NEXTY
	} else {
    		LDA (IP),Y
    		ADC IP
    		PHA 
    		INY 
    		LDA (IP),Y
    		ADC IP+1
    		STA IP+1
    		PLA 
    		STA IP
    		JMP NEXT
	}
;;
;;    0BRANCH
;;
ZBRAN:      DATA.W ZBRAN+2
	if native {
    		LDA 0,X				; $fe,X does not wrap in native mode
    		ORA 1,X
    		PHP
    		INX 
    		INX 
    		PLP
    		BEQ BRAN+4
	} else {
    		INX 
    		INX 
    		LDA $fe,X
    		ORA $ff,X
    		BEQ BRAN+4
	}
;; 
BUMP   		CLC 
    		LDA IP
    		ADC #2
    		STA IP
    		BCC L301
    		INC IP+1
L301   		JMP NEXT
;;
;;    LOOP
;;
LOOP:       DATA.W LOOP+2
    		STX XSAVE
    		TSX 
	if m816 {
	;; The return stack by long addresses, in bank 0 (see m816)
    		REP #$20
    		LDA.L stack_base+1,X
    		INC A
    		STA.L stack_base+1,X
    		SEP #$20
L311   		CLC 
    		LDA.L stack_base+3,X
    		SBC.L stack_base+1,X
    		LDA.L stack_base+4,X
    		SBC.L stack_base+2,X
	} else {
    		INC stack_base+1,X
    		BNE L311
    		INC stack_base+2,X
L311   		CLC 
    		LDA stack_base+3,X
    		SBC stack_base+1,X
    		LDA stack_base+4,X
    		SBC stack_base+2,X
	}
L316   		BPL BRAN+2
    		BVS BRAN+2
    		INX 
    		INX 
    		INX 
    		INX 
	if native {
    		LDA #>stack_base	; TXS would clear the high byte of S
    		XBA
    		TXA
    		TCS
	} else {
    		TXS 
	}
    		LDX XSAVE
    		BVC BUMP
;;
;;    (LOOP) - this is different to FIG-Forth
;;
PLOOP:      DATA.W PLOOP+2
	if native {
    		LDA 1,X				; $ff,X does not wrap in native mode
    		PHA 
    		PHA 
    		LDA 0,X
    		INX 
    		INX 
    		STX XSAVE
	} else {
    		INX 
    		INX 
    		STX XSAVE
    		LDA $ff,X
    		PHA 
    		PHA 
    		LDA $fe,X
	}
    		TSX 
    		INX 
    		INX 
	if m816 {
    		CLC 
    		ADC.L stack_base+1,X
    		STA.L stack_base+1,X
    		PLA 
    		ADC.L stack_base+2,X
    		STA.L stack_base+2,X
    		PLA 
    		BPL L311
    		CLC 
    		LDA.L stack_base+1,X
    		SBC.L stack_base+3,X
    		LDA.L stack_base+2,X
    		SBC.L stack_base+4,X
	} else {
    		CLC 
    		ADC stack_base+1,X
    		STA stack_base+1,X
    		PLA 
    		ADC stack_base+2,X
    		STA stack_base+2,X
    		PLA 
    		BPL L311
    		CLC 
    		LDA stack_base+1,X
    		SBC stack_base+3,X
    		LDA stack_base+2,X
    		SBC stack_base+4,X
	}
    		JMP L316
;;
;;
;;
DO:         DATA.W DO+2
    		LDA 3,X
    		PHA 
    		LDA 2,X
    		PHA 
    		LDA 1,X
    		PHA 
    		LDA 0,X
    		PHA 
;
POPTWO: 	INX 
    		INX 
;
POP: 		INX 
    		INX 
    		JMP NEXT
;;
;; 
;;
DIGIT:      DATA.W DIGIT+2
    		SEC 
    		LDA 2,X
    		SBC #$30
    		BMI L391
    		CMP #$0a
    		BMI L386
    		SEC 
    		SBC #$07
    		CMP #$0a
    		BMI L391
L386   		CMP 0,X
    		BPL L391
    		STA 2,X
    		LDA #$01
    		PHA 
   			TYA 
    		JMP PUT_			; exit true with converted value
L391    	TYA 
    		PHA 
    		INX 
    		INX 
    		JMP PUT_			; exit false with bad conversion
;;
;;
;;
FIND:       DATA.W FIND+2
    		LDA #$02
    		JSR SETUP
    		STX XSAVE
L249   		LDY #$00
    		LDA (N),Y
    		EOR (N+2),Y
;;
;; 
    		AND #$3f
    		BNE L281
L254   		INY 
    		LDA (N),Y
    		EOR (N+2),Y
    		ASL A
    		BNE L280
    		BCC L254
    		LDX XSAVE
    		DEX 
    		DEX 
    		DEX 
    		DEX 
    		CLC 
    		TYA 
    		ADC #$03
    		ADC N
    		STA 2,X
    		LDY #$00
    		TYA 
    		ADC N+1
    		STA 3,X
    		STY 1,X
    		LDA (N),Y
    		STA 0,X
    		LDA #$01
    		PHA 
    		JMP PUSH
L280   		BCS L284
L281   		INY 
    		LDA (N),Y
    		BPL L281
L284   		INY 
    		LDA (N),Y
    		TAX 
    		INY 
    		LDA (N),Y
    		STA N+1
    		STX N
    		ORA N
    		BNE L249
    		LDX XSAVE
    		LDA #$00
    		PHA 
    		JMP PUSH			; exit false upon reading null link
;;
;;    ENCLOSE
;;
ENCLOSE:    DATA.W ENCLOSE+2
    		LDA #$02
    		JSR SETUP
    		TXA 
    		SEC 
    		SBC #8
    		TAX 
    		STY 3,X
    		STY 1,X
    		BNE L474
L468   		INY 
    		BNE L474
    		INC N+3
    		INC 1,X
    		INC 3,X
    		INC 5,X
L474   		LDA (N+2),Y
    		CMP N
    		BEQ L468
    		STY 4,X
L478   		LDA (N+2),Y
    		BNE L487
    		STY 2,X
    		STY 0,X
    		TYA 
    		CMP 4,X
    		BNE L486
    		INC 2,X
L486   		JMP NEXT
L487   		STY 2,X
    		INY 
    		CMP N
    		BNE L478
    		STY 0,X
    		JMP NEXT
;;
;;    EMIT
;;
EMIT:       DATA.W EMIT+2
    		LDA 0,X
    		CMP #8
    		BNE L504
    		JSR L506
    		LDA #$20
    		JSR L506
    		LDA #8
L504   		JSR L506
    		JMP POP
	if os16 {
;; JMP (UEMIT) would read UEMIT in bank 0. The character in A is kept.
L506   		STA con_a
    		REP #$20
    		LDA UEMIT
    		DEC A
    		PHA
    		SEP #$20
    		LDA con_a
    		RTS
	} else {
L506   		JMP (UEMIT)
	}
	if t20k {
XEMIT  		JMP CON_EMIT		; serial port and display
	} else {
XEMIT  		BIT SCSR
    		BVC XEMIT
    		STA SRDR
    		RTS 
	}
;;
;;    KEY
;;
KEY:        DATA.W KEY+2
    		JSR L517
    		JMP PUSH0A
	if os16 {
L517   		REP #$20			; JMP (UKEY), as L506's
    		LDA UKEY
    		DEC A
    		PHA
    		SEP #$20
    		RTS
	} else {
L517   		JMP (UKEY)
	}
	if t20k {
L518   		JMP CON_KEY			; serial port or keyboard
	} else {
L518   		LDA SCSR
    		AND #1
    		BEQ L518
    		LDA SRDR
    		RTS 
	}
;;
;;    ?TERMINAL
;;
QTERM:      DATA.W QTERM+2
	if os16 {
    		JSR CON_QTERM		; a key typed and not yet read
	} else if m816 {
    		JSR CON_QTERM		; a key typed and not yet read
	} else if t20k {
    		LDA ser_status		; serial port only
    		AND #ser_rxrdy
	} else {
    		LDA SCSR
    		AND #1
	}
    		JMP PUSH0A
;;
;;    CR
;;
CR:         DATA.W CR+2
    		LDA #$0d
    		JSR L506
    		LDA #$0a
    		JSR L506
    		TYA 
    		JSR L506
    		JMP NEXT
;;
;;    CMOVE
;;
CMOVE:      DATA.W CMOVE+2
    		LDA #3
    		JSR SETUP
L547   		CPY N
    		BNE L552
    		DEC N+1
    		BPL L552
    		JMP NEXT
L552   		LDA (N+4),Y
    		STA (N+2),Y
    		INY 
    		BNE L547
    		INC N+5
    		INC N+3
    		JMP L547
;;
;;    U*
;;
USTAR:      DATA.W USTAR+2
    		LDA 2,X
    		STA N
    		STY 2,X
    		LDA 3,X
    		STA N+1
    		STY 3,X
    		LDY #$10
L570   		ASL 2,X
    		ROL 3,X
    		ROL 0,X
    		ROL 1,X
    		BCC L586
    		CLC 
    		LDA N
    		ADC 2,X
    		STA 2,X
    		LDA N+1
    		ADC 3,X
    		STA 3,X
    		BCC L586
    		INC 0,X
    		BNE L586
    		INC 1,X
L586   		DEY 
    		BNE L570
    		JMP NEXT
;;
;;    U/
;;
USLAS:      DATA.W USLAS+2
    		LDA 4,X
    		LDY 2,X
    		STY 4,X
    		ASL A
    		STA 2,X
    		LDA 5,X
    		LDY 3,X
    		STY 5,X
    		ROL A
    		STA 3,X
    		LDA #$10
    		STA N
L433   		ROL 4,X
    		ROL 5,X
    		PHP 
    		SEC 
    		LDA 4,X
    		SBC 0,X
    		TAY 
    		LDA 5,X
    		SBC 1,X
    		BCC L620
    		STY 4,X
    		STA 5,X
L617   		PLP 
    		SEC 
    		BCS L624
L620   		PLP 
    		BCC L624
    		STY 4,X
    		STA 5,X
L624   		ROL 2,X
    		ROL 3,X
    		DEC N
    		BNE L433
    		JMP POP
;;
;;    AND
;;
ANDD:       DATA.W ANDD+2
    		LDA 0,X
    		AND 2,X
    		PHA 
    		LDA 1,X
    		AND 3,X
;
BINARY: 	INX 
    		INX 
    		JMP PUT_
;;
;;    OR
;;
OR:         DATA.W OR+2
    		LDA 0,X
    		ORA 2,X
    		PHA 
    		LDA 1,X
    		ORA 3,X
    		JMP BINARY
;;
;;    XOR
;;
XOR:        DATA.W XOR+2
    		LDA 0,X
    		EOR 2,X
    		PHA 
    		LDA 1,X
    		EOR 3,X
    		JMP BINARY
;;
;;    SP@
;;
SPAT:     	DATA.W SPAT+2
    		TXA 
;
PUSH0A: 	PHA 
    		LDA #0
    		JMP PUSH
;;
;;    SP!
;;
SPSTO:    DATA.W SPSTO+2
    		LDY #2
    		LDA (UP),Y			; load data stack pointer (X reg) from
    		TAX 				; silent user variable S0.
    		JMP NEXT
;;
;;    RP!
;;
RPSTO:      DATA.W RPSTO+2
    		STX XSAVE
    		LDY #$04
    		LDA (UP),Y
	if native {
    		XBA
    		LDA #>stack_base	; TXS would clear the high byte of S
    		XBA
    		TCS
	} else {
    		TAX 
    		TXS 
	}
    		LDX XSAVE
    		JMP NEXT
;;
;;
;;
PUSHS:      DATA.W PUSHS+2
    		STX XSAVE
    		TSX 
    		TXA 
    		LDX XSAVE
    		JMP PUSH0A
;;
;;
;;
SEMIS:      DATA.W SEMIS+2
	if native {
    		REP #$30
    		PLY 
    		JMP NEXTY
	} else {
 			PLA 
    		STA IP
    		PLA 
    		STA IP+1
    		JMP NEXT
	}
;;
;;
;;
LEAVE:      DATA.W LEAVE+2
    		STX XSAVE
    		TSX 
	if m816 {
    		LDA.L stack_base+1,X
    		STA.L stack_base+3,X
    		LDA.L stack_base+2,X
    		STA.L stack_base+4,X
	} else {
    		LDA stack_base+1,X
    		STA stack_base+3,X
    		LDA stack_base+2,X
    		STA stack_base+4,X
	}
    		LDX XSAVE
    		JMP NEXT
;;
;;
;;
GTR:        DATA.W GTR+2
    		LDA 1,X
    		PHA 
    		LDA 0,X
    		PHA 
    		JMP POP
;;
;;
;;
RFROM:      DATA.W RFROM+2
    		DEX 
    		DEX 
    		PLA 
    		STA 0,X
    		PLA 
    		STA 1,X
    		JMP NEXT
;;
;;
;;
R:          DATA.W R+2
    		STX XSAVE
    		TSX 
	if m816 {
    		LDA.L stack_base+1,X
    		PHA 
    		LDA.L stack_base+2,X
	} else {
    		LDA stack_base+1,X
    		PHA 
    		LDA stack_base+2,X
	}
    		LDX XSAVE
    		JMP PUSH
;;
;;
;;
ZEQ:        DATA.W ZEQ+2
    		LDA 1,X				; Corrected from FIG-Forth
    		STY 1,X
    		ORA 0,X
    		BNE L760
    		INY 
L760   		STY 0,X
    		JMP NEXT
;;
;;
;;
ZLT:        DATA.W ZLT+2
    		ASL 1,X
    		TYA 
    		ROL A
    		STY 1,X
    		STA 0,X
    		JMP NEXT
;;
;;
;;
PLUS:       DATA.W PLUS+2
    		CLC 
    		LDA 0,X
    		ADC 2,X
    		PHA 
    		LDA 1,X
    		ADC 3,X
    		JMP BINARY
;;
;;
;;
DPLUS:      DATA.W DPLUS+2
    		CLC 
    		LDA 2,X
    		ADC 6,X
    		STA 6,X
    		LDA 3,X
    		ADC 7,X
    		STA 7,X
    		LDA 0,X
    		ADC 4,X
    		STA 4,X
    		LDA 1,X
    		ADC 5,X
    		STA 5,X
    		JMP POPTWO
;;
;;
;;
NEGATE:     DATA.W NEGATE+2
    		SEC 
L806   		TYA 
    		SBC 0,X
    		STA 0,X
    		TYA 
    		SBC 1,X
    		STA 1,X
    		JMP NEXT
;;
;;
;;
DNEGATE:    DATA.W DNEGATE+2
    		SEC 
    		TYA 
    		SBC 2,X
    		STA 2,X
    		TYA 
    		SBC 3,X
    		STA 3,X
    		JMP L806
;;
;;
;;
OVER:       DATA.W OVER+2
    		LDA 2,X
    		PHA 
    		LDA 3,X
    		JMP PUSH
;;
;;
;;
DROP:       DATA.W POP
;;
;;
;;
TWODROP:    DATA.W POPTWO
;;
;;
;;
SWAP:       DATA.W SWAP+2
    		LDA 2,X
    		PHA 
    		LDA 0,X
    		STA 2,X
    		LDA 3,X
    		LDY 1,X
    		STY 3,X
    		JMP PUT_
;;
;;
;;
DUP:        DATA.W DUP+2
    		LDA 0,X
    		PHA 
    		LDA 1,X
    		JMP PUSH
;;
;;
;;
TWODUP:     DATA.W TWODUP+2
    		DEX 
    		DEX 
    		LDA 4,X
    		STA 0,X
    		LDA 5,X
    		STA 1,X
    		LDA 2,X
    		PHA 
    		LDA 3,X
    		JMP PUSH
;;
;;
;;
BOUNDS:     DATA.W BOUNDS+2
    		LDY 3,X
    		LDA 2,X
    		PHA 
    		CLC 
    		ADC 0,X
    		STA 2,X
    		TYA 
    		ADC 1,X
    		STA 3,X
    		TYA 
    		JMP PUT_
;;
;;
;;
PSTORE:     DATA.W PSTORE+2
    		CLC 
    		LDA (0,X)
    		ADC 2,X
    		STA (0,X)
    		INC 0,X
    		BNE L868
    		INC 1,X
L868   		LDA (0,X)
    		ADC 3,X
    		STA (0,X)
    		JMP POPTWO
;;
;;
;;
TOGGL:      DATA.W TOGGL+2
    		LDA (2,X)
    		EOR 0,X
    		STA (2,X)
    		JMP POPTWO
;;
;;
;;
AT:         DATA.W AT+2
    		LDA (0,X)
    		PHA 
    		INC 0,X
    		BNE L922
    		INC 1,X
L922   		LDA (0,X)
    		JMP PUT_
;;
;;
;;
CAT:        DATA.W CAT+2
    		LDA (0,X)
L929   		STA 0,X
    		LDY #$00
    		STY 1,X
    		JMP NEXT
;;
;;
;;
STORE:      DATA.W STORE+2
    		LDA 2,X
    		STA (0,X)
    		INC 0,X
    		BNE L942
    		INC 1,X
L942   		LDA 3,X
    		STA (0,X)
    		JMP POPTWO
;;
;;
;;
CSTOR:      DATA.W CSTOR+2
    		LDA 2,X
    		STA (0,X)
    		JMP POPTWO
;;
;;
;; 
	if native {
DOCOL:      REP #$30
    		LDA IP
    		PHA 
    		LDY W
    		INY 
    		INY 
    		JMP NEXTY
	} else {
DOCOL:      LDA IP+1
    		PHA 
    		LDA IP
    		PHA 
    		CLC 
    		LDA W
    		ADC #$02
    		STA IP
    		TYA 
    		ADC W+1
    		STA IP+1
    		JMP NEXT
	}
;;
;;
;; 
DOCON:      LDY #$02
    		LDA (W),Y
    		PHA 
    		INY 
    		LDA (W),Y
    		JMP PUSH
;;
;;
;; 
DOVAR: 		CLC 
    		LDA W
    		ADC #$02
    		PHA 
    		TYA 
    		ADC W+1
    		JMP PUSH
;;
;;
;; 
DOUSE: 		LDY #$02
    		CLC 
    		LDA (W),Y
    		ADC UP
    		PHA 
    		LDA #$00
    		ADC UP+1
    		JMP PUSH
;;
;;
;;
ZERO:       DATA.W DOCON
            DATA.W 0
;;
;;
;;
ONE:        DATA.W DOCON
            DATA.W 1
;;
;;
;;
TWO:        DATA.W DOCON
            DATA.W 2
;;
;;
;;
THREE:      DATA.W DOCON
            DATA.W 3
;;
;;
;;
FOUR:       DATA.W DOCON
            DATA.W 4
;;
;;
;;
BL:         DATA.W DOCON
            DATA.W $0020
;;
;;
;;
TIB:        DATA.W DOUSE
    		DATA.B $00
;;
;;
;;
SZ:         DATA.W DOUSE
    		DATA.B $02
;;
;;
;;
RZ:         DATA.W DOUSE
    		DATA.B $04
;;
;;
;;
UCL:        DATA.W DOUSE
    		DATA.B $06
;;
;;
;;
UPAD:       DATA.W DOUSE
    		DATA.B $08
;;
;;
;;
URW:        DATA.W DOUSE
    		DATA.B $0a
;;
;;
;;
BASE:       DATA.W DOUSE
    		DATA.B $0c
;;
;;
;;
CLDWRM:     DATA.W DOUSE
    		DATA.B $0e
;;
;;
;;
IN:         DATA.W DOUSE
    		DATA.B $10
;;
;;
;;
DPL:        DATA.W DOUSE
    		DATA.B $12
;;
;;
;;
HLD:        DATA.W DOUSE
    		DATA.B $14
;;
;;
;;
CL:         DATA.W DOCOL
            DATA.W UCL
            DATA.W AT
            DATA.W SEMIS
;;
;;
;;
PAD:        DATA.W DOCOL
            DATA.W UPAD
            DATA.W AT
            DATA.W SEMIS
;;
;;
;;
ONEPLUS:    DATA.W ONEPLUS+2
    		INC 0,X
    		BNE L1091
    		INC 1,X
L1091  		JMP NEXT
;;
;;
;;
TWOPLUS:    DATA.W TWOPLUS+2
    		CLC 
    		LDA 0,X
    		ADC #$02
    		STA 0,X
    		BCC L1102
    		INC 1,X
L1102  		JMP NEXT
;;
;;
;;
ONEMINUS:   DATA.W ONEMINUS+2
    		LDA 0,X
    		BNE L1110
    		DEC 1,X
L1110  		DEC 0,X
  			JMP NEXT
;;
;;
;;
TWOMINUS:   DATA.W TWOMINUS+2
    		SEC 
    		LDA 0,X
    		SBC #$02
    		STA 0,X
    		BCS L1122
    		DEC 1,X
L1122  		JMP NEXT
;;
;;
;;
SUB:        DATA.W DOCOL
            DATA.W NEGATE
            DATA.W PLUS
            DATA.W SEMIS
;;
;;
;;
EQUAL:      DATA.W DOCOL
            DATA.W SUB
            DATA.W ZEQ
            DATA.W SEMIS
;;
;;
;;
ULESS:      DATA.W ULESS+2
    		SEC 
    		LDA 2,X
    		SBC 0,X
    		LDA 3,X
    		SBC 1,X
    		TYA 
    		ROL A
    		EOR #$01
    		INX 
    		INX 
    		JMP L929
;;
;;
;;
LESS:       DATA.W LESS+2
    		LDA 2,X				; Why no SEC here?
    		CMP 0,X				; Carry does not need to be cleared
    		LDA 3,X
    		SBC 1,X				; Subtract
    		STY 3,X				; Zero high byte
    		BVC L1163
    		EOR #$80			; Correct overflow
L1163  		BPL L1165
    		INY 				; Invert boolean
L1165  		STY 2,X				; Leave boolean
    		JMP POP
;;
;;
;;
GT:         DATA.W DOCOL
            DATA.W SWAP
            DATA.W LESS
            DATA.W SEMIS
;;
;;
;;
ROT:        DATA.W ROT+2
    		LDA 4,X
    		PHA 
    		LDA 2,X
    		STA 4,X
    		LDA 0,X
    		STA 2,X
    		LDY 5,X
    		LDA 3,X
    		STA 5,X
    		LDA 1,X
    		STA 3,X
    		TYA 
    		JMP PUT_
;;
;;
;;
	if m816 {
	;; SP@ + @ would read the stack's address in bank 1: the cell is read
	;; by a long address, in bank 0.
PICK:       DATA.W PICK+2
    		REP #$30
    		PHX
    		TXA					; X's high byte is 0
    		CLC
    		ADC 0,X
    		ADC 0,X
    		TAX
    		LDA.L $000000,X
    		PLX
    		STA 0,X
    		SEP #$30
    		JMP NEXT
	} else {
PICK:       DATA.W DOCOL
    		DATA.W DUP
    		DATA.W PLUS
    		DATA.W SPAT
    		DATA.W PLUS
    		DATA.W AT
    		DATA.W SEMIS
	}
;;
;;    SPACE
;;
SPACE: 	   	DATA.W DOCOL
    		DATA.W BL
    		DATA.W EMIT
    		DATA.W SEMIS
;;
;;    -DUP
;;
DDUP:       DATA.W DOCOL
    		DATA.W DUP
    		DATA.W ZBRAN
    		DATA.W $0004
    		DATA.W DUP
            DATA.W SEMIS
;;
;;    HEX
;;
HEX:        DATA.W DOCOL
    		DATA.W CLIT
    		DATA.B $10
L1170  		DATA.W BASE
    		DATA.W STORE
    		DATA.W SEMIS
;;
;;    DECIMAL
;;
DECIMAL:    DATA.W DOCOL
    		DATA.W CLIT
    		DATA.B $0a
    		DATA.W BRAN
    		DATA.W $fff3		; L1170
;;
;;    DOES>
;; 
DOES: 		LDA IP+1
    		PHA 
    		LDA IP
    		PHA 
    		LDY #$02
    		LDA (W),Y
    		STA IP
    		INY 
    		LDA (W),Y
    		STA IP+1
    		CLC 
    		LDA W
    		ADC #$04
    		PHA 
    		LDA W+1
    		ADC #$00
    		JMP PUSH
;;
;;    COUNT
;;
COUNT:      DATA.W DOCOL
            DATA.W DUP
            DATA.W ONEPLUS
            DATA.W SWAP
            DATA.W CAT
            DATA.W SEMIS
;;
;;    TYPE
;; 
TYPE:		DATA.W DOCOL
            DATA.W DDUP
            DATA.W ZBRAN
L1639  		DATA.W $0012		;L1651-L1639
    		DATA.W BOUNDS
    		DATA.W DO
    		DATA.W R
    		DATA.W CAT
    		DATA.W EMIT
    		DATA.W LOOP
    		DATA.W $fff8
    		DATA.W SEMIS
L1651  		DATA.W DROP
    		DATA.W SEMIS
;;
;;    -TRAILING
;;
DTRAI:      DATA.W DOCOL
    		DATA.W DUP
    		DATA.W ZERO
    		DATA.W DO
    		DATA.W TWODUP
    		DATA.W PLUS
    		DATA.W ONEMINUS
    		DATA.W CAT
    		DATA.W BL
    		DATA.W SUB
    		DATA.W ZBRAN
    		DATA.W $0008
    		DATA.W LEAVE
    		DATA.W BRAN
    		DATA.W $0004
    		DATA.W ONEMINUS
    		DATA.W LOOP
    		DATA.W $ffe6
    		DATA.W SEMIS
;;
;;
;;
PDOTQ:      DATA.W DOCOL
    		DATA.W R
    		DATA.W COUNT
    		DATA.W DUP
    		DATA.W ONEPLUS
    		DATA.W RFROM
    		DATA.W PLUS
    		DATA.W GTR
    		DATA.W TYPE
    		DATA.W SEMIS
;;
;;
;;
EXPECT:     DATA.W DOCOL
    		DATA.W OVER
    		DATA.W PLUS
    		DATA.W OVER
    		DATA.W ZERO
    		DATA.W OVER
    		DATA.W STORE
    		DATA.W KEY
    		DATA.W DUP
    		DATA.W CLIT
    		DATA.B $0d			; Return
    		DATA.W EQUAL
    		DATA.W ZBRAN
    		DATA.W $000c
    		DATA.W DROP
    		DATA.W SPACE
    		DATA.W ONE
    		DATA.W BRAN
    		DATA.W $003a
    		DATA.W DUP
    		DATA.W CLIT
    		DATA.B $7f			; DEL
    		DATA.W EQUAL
    		DATA.W ZBRAN
    		DATA.W $001f
    		DATA.W DROP
    		DATA.W THREE
    		DATA.W PICK
    		DATA.W OVER
    		DATA.W ULESS
    		DATA.W NEGATE
    		DATA.W DUP
    		DATA.W NEGATE
    		DATA.W ZBRAN
    		DATA.W $0015
    		DATA.W CLIT
    		DATA.B $08			; Backspace
    		DATA.W EMIT
    		DATA.W BRAN
    		DATA.W $000c
    		DATA.W TWODUP
    		DATA.W SWAP
    		DATA.W CSTOR
    		DATA.W EMIT
    		DATA.W ONE
    		DATA.W PLUS
    		DATA.W TWODUP
    		DATA.W EQUAL
    		DATA.W ZBRAN
    		DATA.W $ffa9
    		DATA.W TWODROP
    		DATA.W DROP
    		DATA.W SEMIS
;;
;;
;;
QUERY:      DATA.W DOCOL
    		DATA.W TIB
    		DATA.W AT
    		DATA.W CL
    		DATA.W EXPECT
    		DATA.W ZERO
    		DATA.W IN
    		DATA.W STORE
    		DATA.W SEMIS
;;
;;
;;
FILL_:      DATA.W DOCOL
    		DATA.W SWAP
    		DATA.W DUP
    		DATA.W ONE
    		DATA.W LESS
    		DATA.W ZBRAN
    		DATA.W $0008
    		DATA.W TWODROP
    		DATA.W DROP
    		DATA.W SEMIS
    		DATA.W GTR
    		DATA.W OVER
    		DATA.W CSTOR
    		DATA.W DUP
    		DATA.W ONEPLUS
    		DATA.W RFROM
    		DATA.W ONEMINUS
    		DATA.W CMOVE
    		DATA.W SEMIS
;;
;;
;;
ERASE:      DATA.W DOCOL
    		DATA.W ZERO
    		DATA.W FILL_
    		DATA.W SEMIS
;;
;;
;;
BLANKS:     DATA.W DOCOL
    		DATA.W BL
    		DATA.W FILL_
    		DATA.W SEMIS
;;
;;
;;
HOLD:       DATA.W DOCOL
    		DATA.W LIT
    		DATA.W $ffff
    		DATA.W HLD
    		DATA.W PSTORE
    		DATA.W HLD
    		DATA.W AT
    		DATA.W CSTOR
    		DATA.W SEMIS
;;
;;
;;
LTNUMBER:   DATA.W DOCOL
    		DATA.W ONEPLUS
    		DATA.W DUP
    		DATA.W GTR
    		DATA.W CAT
    		DATA.W BASE
    		DATA.W AT
    		DATA.W DIGIT
    		DATA.W ZBRAN
    		DATA.W $002c
    		DATA.W SWAP
    		DATA.W BASE
    		DATA.W AT
    		DATA.W USTAR
    		DATA.W DROP
    		DATA.W ROT
    		DATA.W BASE
    		DATA.W AT
    		DATA.W USTAR
    		DATA.W DPLUS
    		DATA.W DPL
    		DATA.W AT
    		DATA.W ONEPLUS
    		DATA.W ZBRAN
    		DATA.W $0008
    		DATA.W ONE
    		DATA.W DPL
    		DATA.W PSTORE
    		DATA.W RFROM
    		DATA.W BRAN
    		DATA.W $ffc6
    		DATA.W RFROM
    		DATA.W SEMIS
;;
;;
;;
COLD:       DATA.W COLD+2
    		STY CLD_WARM

	if machine == machine_R6501Q {

L1485  		LDX #$ff
    		TXS 
    		CLD 
    		CLC
    		LDA #0
    		STA MCR				; Full address mode
    		LDA #0
    		STA IFR
    		STA IER
    		LDA #$c4
    		STA SCCR
    		LDA #$34
    		STA LCACLR
    		LDA #$00
    		STA LCA
    		STA SCSR
    STA INTFLAG

	} else if machine == machine_65C02 {

	;; Runs as-is on a 65C816 left in emulation mode.
L1485  		LDX #$ff
    		TXS 
    		CLD 
    		LDA #0
    		STA INTFLAG

	} else if machine == machine_65C816 {

L1485		CLC
			XCE
	;; ToDo: set up serial, interrupts, display etc.

	} else if os16 {

	;; From FENTER, native mode, D and S already the Forth's
L1485		CLD
			SEP #$30
    		LDA #0
    		STA INTFLAG
			JSR CON_INIT

	} else if t20k {

L1485		SEI
    		CLD 
    		CLC
			XCE					; native mode; A, X and Y stay 8 bit
			REP #$10
			longi=on
			LDX #stack_base+$ff
			TXS
			SEP #$30
			longi=off
	if m816 {
			PHK					; the data bank the program's, bank 1
			PLB
			PEA $0000			; the direct page 0
			PLD
	}
    		LDA #0
    		STA INTFLAG
			JSR CON_INIT		; serial port, text display, keyboard
	}
	if stackjmp == 0 {
    		LDA #$6c			; JMP (W) at W-1
    		STA W-1
	}
    		LDA #<XEMIT
    		STA UEMIT
    		LDA #>XEMIT
    		STA UEMIT+1
    		LDA #<XKEY
    		STA UKEY
    		LDA #>XKEY
    		STA UKEY+1
    		LDA #<USER_BASE
    		STA UP
    		LDA #>USER_BASE
    		STA UP+1
    		LDY #5
    		JSR L1549
    		LDA CLD_WARM
    		CMP #$5a
    		BNE L1505
    		LDA CLD_WARM+1
    		CMP #$a5
    		BEQ L1515
L1505  		LDA #<(COLD+2)
  			STA IRQVEC
    		STA NMIVEC
    		STA INTVEC
  			LDA #>(COLD+2)
    		STA IRQVEC+1
    		STA NMIVEC+1
    		STA INTVEC+1
    		LDY #$0d
    		JSR L1549
	if os16 {
    		LDA #<BREAK			; Control-C (ForthConsole-OS16.asm)
    		STA INTVEC
    		LDA #>BREAK
    		STA INTVEC+1
	;; The block buffers, which nothing above sets: USE and PREV the first,
	;; and both buffers empty (block $7FFF, not the 0 of a zeroed bank,
	;; which 0 BLOCK would take as read)
    		REP #$20
			longa=on
    		LDA #BUF_FIRST
    		STA USER_BASE+$40	; USE
    		STA USER_BASE+$42	; PREV
    		LDA #$7fff
    		STA BUF_FIRST
    		STA BUF_FIRST+$404
    		SEP #$20
			longa=off
	}
	if m816 {
			JSR BUFINIT			; the block buffers, as OS16's
			STZ RWDEV			; the blocks' device not chosen yet
	}
L1515  		LDA #>DSKBOOT
    		STA IP+1
    		LDA #<DSKBOOT
    		STA IP
    		CLI 
    		LDX #$c2		 	; X is parameter (data) stack
    		LDA #ROM_SCAN		; Load $0400 into TOS to start ROM search
    		STA TOS+1
    		LDY #0
    		STY TOS
L1525  		TYA 
    		LDA (TOS),Y			; Do we have $5aa5
    		CMP #$5a
    		BNE L1540
    		INY 
    		LDA (TOS),Y
    		CMP #$a5
    		BNE L1540
    		INY 
    		LDA (TOS),Y
    		STA IP
    		INY 
    		LDA (TOS),Y
    		STA IP+1
L1539		JMP NEXT
L1540  		LDY TOS+1			; Add 8 to high byte (1k)
    		INY 
    		INY 
    		INY    
    		INY 
    		BEQ L1539			; Not found, start DSKBOOT word 
    		STY TOS+1
    		LDY #0
    		BEQ L1525
L1549  		LDA INITTAB,Y
    		STA (UP),Y
    		DEY 
    		BPL L1549
    		RTS 
;;
;;
;;
DSKBOOT:	DATA.W CR
            DATA.W PDOTQ
NOROMSTR:	DATA.B $06, "NO ROM"
    		DATA.W CTLRQ
    		DATA.W ZERO
    		DATA.W L2149
    		DATA.W ZERO
    		DATA.W SEEK
;;
;;
;;
unkn2:      DATA.W unkn2+2
			DATA.W unkn2+4
    		LDA #$df
			STA N
    		LDA #$ff
    		STA N+1
    		LDA #1
    		STA N+2
    		LDA #$80
    		JSR DSTAT
    		LDY #$80
    		JSR L1826
    		BNE L1601
    		JMP $005f 			; Appears to be a value on the stack
L1601  		JMP L1485
;;
;;    S->D - Single to double precision
;;
STOD:       DATA.W DOCOL
    		DATA.W DUP
    		DATA.W ZLT
    		DATA.W NEGATE
    		DATA.W SEMIS
;;
;;
;;
PM:         DATA.W DOCOL
    		DATA.W ZLT
    		DATA.W ZBRAN
    		DATA.W $0004
    		DATA.W NEGATE
    		DATA.W SEMIS
;;
;;
;;
DPLUS1:     DATA.W DOCOL
    		DATA.W ZLT
    		DATA.W ZBRAN
    		DATA.W $0004
    		DATA.W DNEGATE
    		DATA.W SEMIS
;;
;;
;;
ABS:        DATA.W DOCOL
    		DATA.W DUP
    		DATA.W PM
    		DATA.W SEMIS
;;
;;
;;
DABS:       DATA.W DOCOL
    		DATA.W DUP
    		DATA.W DPLUS1
    		DATA.W SEMIS
;;
;;    MIN
;;
MIN:        DATA.W DOCOL
    		DATA.W TWODUP
    		DATA.W GT
    		DATA.W ZBRAN
    		DATA.W $0004
    		DATA.W SWAP
    		DATA.W DROP
    		DATA.W SEMIS
;;
;;    MAX
;; 
MAX:	    DATA.W DOCOL
R_FC70: 	DATA.W TWODUP
    		DATA.W LESS
    		DATA.W ZBRAN
    		DATA.W $0004
    		DATA.W SWAP
    		DATA.W DROP
    		DATA.W SEMIS
;;
;;
;;
MMUL:       DATA.W DOCOL
    		DATA.W TWODUP
    		DATA.W XOR
    		DATA.W GTR
    		DATA.W ABS
    		DATA.W SWAP
    		DATA.W ABS
    		DATA.W USTAR
    		DATA.W RFROM
    		DATA.W DPLUS1
    		DATA.W SEMIS
;;
;;
;;
MDIV:       DATA.W DOCOL
    		DATA.W OVER
    		DATA.W GTR
    		DATA.W GTR
    		DATA.W DABS
    		DATA.W R
    		DATA.W ABS
    		DATA.W USLAS
    		DATA.W RFROM
    		DATA.W R
    		DATA.W XOR
    		DATA.W PM
    		DATA.W SWAP
    		DATA.W RFROM
    		DATA.W PM
    		DATA.W SWAP
    		DATA.W SEMIS
;;
;;
;;
MUL:        DATA.W DOCOL
    		DATA.W USTAR
    		DATA.W DROP
    		DATA.W SEMIS
;;
;;
;;
DIVMOD:     DATA.W DOCOL
    		DATA.W GTR
    		DATA.W STOD
    		DATA.W RFROM
    		DATA.W MDIV
    		DATA.W SEMIS
;;
;;
;;
DIV_:       DATA.W DOCOL
    		DATA.W DIVMOD
    		DATA.W SWAP
    		DATA.W DROP
    		DATA.W SEMIS
;;
;;
;;
MOD_:       DATA.W DOCOL
    		DATA.W DIVMOD
    		DATA.W DROP
    		DATA.W SEMIS
;;
;;
;;
MULDIVMOD:  DATA.W DOCOL
    		DATA.W GTR
    		DATA.W MMUL
    		DATA.W RFROM
    		DATA.W MDIV
    		DATA.W SEMIS
;;
;;
;;
MULDIV:     DATA.W DOCOL
    		DATA.W MULDIVMOD
    		DATA.W SWAP
    		DATA.W DROP
    		DATA.W SEMIS
;;
;;
;;
MDIVMOD:    DATA.W DOCOL
    		DATA.W GTR
    		DATA.W ZERO
    		DATA.W R
    		DATA.W USLAS
    		DATA.W RFROM
    		DATA.W SWAP
    		DATA.W GTR
    		DATA.W USLAS
    		DATA.W RFROM
    		DATA.W SEMIS
;;
;;
;;
DISK:       DATA.W DOCOL
    		DATA.W SWAP
    		DATA.W LIT
    		DATA.W B_SIDE
    		DATA.W AT
    		DATA.W DIVMOD
    		DATA.W L2149
    		DATA.W FOUR
    		DATA.W DIVMOD
    		DATA.W SEEK
    		DATA.W SWAP
    		DATA.W ZBRAN
    		DATA.W $0008
    		DATA.W DREAD
    		DATA.W BRAN
    		DATA.W $0004
    		DATA.W DWRITE
    		DATA.W DDUP
    		DATA.W ZBRAN
    		DATA.W $0013
    		DATA.W PDOTQ
    		DATA.B $0c, "DISK ERROR #"
    		DATA.W DOT
    		DATA.W SEMIS
;;
;;
;;
SELECT:     DATA.W SELECT+2
  			LDA 0,X
    		LSR A
    		STA DISKNO
    		STY DISKNO+1
    		JSR L1886
    		STA DSK_CTL
    		JMP POP
;;
;; DREAD (addr n --- err )
;;
;; Reads multiple (4) disk sectors starting at sector 4n + 1 of selected disk,
;; current track to addr and leaves the disk error byte.
DREAD*:     DATA.W DREAD+2
    		JSR CALCSEC
.RDSEC 		JSR DRSETUP
    		LDA #$90
    		JSR DSTAT
    		JSR L1826
    		AND #$bf
    		BEQ DRDONE
    		DEC N+3
    		BNE .RDSEC
DRDONE:		INX 
    		INX 				
    		JMP L929
CALCSEC:	ASL 0,X				; n := 4n + 1
    		ASL 0,X
    		INC 0,X
    		LDA #5
    		STA N+3
    		RTS 
DRSETUP:	LDA #4
    		STA N+2
    		LDA 2,X
    		STA N
    		LDA 3,X
    		STA N+1
    		LDA 0,X
    		STA DSK_SECTOR
    		JMP L1836
L1826  		BIT DSK_CTL
    		BVS L1826
    		BPL L1838
    		LDA DSK_DATA
    		STA (N),Y
    		INY 
    		BNE L1826
    		INC N+1
    		DEC N+2
    		BNE L1826
L1836  		LDA #$d4
L1837  		JSR DSTAT
L1838  		LDA DSK_STATUS
    		LSR A
    		BCS L1838
    		ROL A
    		RTS 
DSTAT:		STA DSK_STATUS
    		LDY #8
.WAILOOP:	DEY 
    		BNE .WAILOOP
    		RTS 
;;
;;
;;
DWRITE:     DATA.W DWRITE+2
    		JSR CALCSEC
L1853  		JSR DRSETUP
    		LDA #$b0
    		JSR DSTAT
    		JSR L1862
    		AND #$fd
    		BEQ L1861
    		DEC N+3
    		BNE L1853
L1861  		JMP DRDONE
L1862  		BIT DSK_CTL
    		BVS L1862
    		BPL L1838
    		LDA (N),Y
    		STA DSK_DATA
    		INY 
    		BNE L1862
    		INC N+1
    		DEC N+2
    		BNE L1862
    		JMP L1836
;;
;;
;;
INIT:       DATA.W INIT+2
    		LDA DSK_STATUS
    		LDA #$ff
    		LDY #$03
L1880  		STA CYLINDER,Y
    		DEY 
    		BPL L1880
    		JMP NEXT
SUB1: 		NOP 
    		NOP 
L1886  		TAY 
    		LDA #0
    		ROL A
    		ORA TAB1,Y
    		RTS 
TAB1:       DATA.B $22, $24, $28, $30
;;
;;
;;
SEEK:       DATA.W SEEK+2
    		LDY DISKNO
    		LDA CYLINDER,Y
    		CMP #$50
    		BCC L1903
    		LDA #3
    		JSR L1837
    		LDA #0
L1903  		STA DSK_TRACK
    		LDA 0,X
    		STA DSK_DATA
    		LDY DISKNO
    		STA CYLINDER,Y
    		LDA #$13
    		JSR L1837
    		JMP POP
;;
;;
;;
SPACES:     DATA.W DOCOL
    		DATA.W ZERO
    		DATA.W MAX
    		DATA.W DDUP
    		DATA.W ZBRAN
    		DATA.W $000c
    		DATA.W ZERO
    		DATA.W DO
    		DATA.W SPACE
    		DATA.W LOOP
    		DATA.W $fffc		; branch offset
    		DATA.W SEMIS
;;
;;
;;
LEQ:        DATA.W DOCOL
    		DATA.W PAD
    		DATA.W HLD
    		DATA.W STORE
    		DATA.W SEMIS
;;
;;
;;
HASHGT:     DATA.W DOCOL
    		DATA.W TWODROP
    		DATA.W HLD
    		DATA.W AT
    		DATA.W PAD
    		DATA.W OVER
    		DATA.W SUB
    		DATA.W SEMIS
;;
;;
;;
SIGN:       DATA.W DOCOL
    		DATA.W ROT
    		DATA.W ZLT
    		DATA.W ZBRAN
    		DATA.W $0007
    		DATA.W CLIT
    		DATA.B '-'
    		DATA.W HOLD
    		DATA.W SEMIS
;;
;;
;;
DIG:        DATA.W DOCOL
    		DATA.W BASE
    		DATA.W AT
    		DATA.W MDIVMOD
    		DATA.W ROT
    		DATA.W CLIT
    		DATA.B $09		
    		DATA.W OVER
    		DATA.W LESS
    		DATA.W ZBRAN
    		DATA.W $0007
    		DATA.W CLIT
    		DATA.B $07 			
    		DATA.W PLUS
    		DATA.W CLIT
    		DATA.B $30
    		DATA.W PLUS
    		DATA.W HOLD
    		DATA.W SEMIS
;;
;;
;;
HASHS:      DATA.W DOCOL
    		DATA.W DIG
    		DATA.W TWODUP
    		DATA.W OR
    		DATA.W ZEQ
    		DATA.W ZBRAN
    		DATA.W $fff6
    		DATA.W SEMIS
;;
;;
;;
DDOTR:      DATA.W DOCOL
    		DATA.W GTR
    		DATA.W SWAP
    		DATA.W OVER
    		DATA.W DABS
    		DATA.W LEQ
    		DATA.W HASHS
    		DATA.W SIGN
    		DATA.W HASHGT
    		DATA.W RFROM
    		DATA.W OVER
    		DATA.W SUB
    		DATA.W SPACES
    		DATA.W TYPE
    		DATA.W SEMIS
;;
;;    D. - Print double precision
;;
DDOT:       DATA.W DOCOL
    		DATA.W ZERO
    		DATA.W DDOTR
    		DATA.W SPACE
    		DATA.W SEMIS
;;
;;    .R
;;
DOTR:       DATA.W DOCOL
    		DATA.W GTR
    		DATA.W STOD
    		DATA.W RFROM
    		DATA.W DDOTR
    		DATA.W SEMIS
;;
;;    . - Print number
;;
DOT:        DATA.W DOCOL
    		DATA.W STOD
    		DATA.W DDOT
    		DATA.W SEMIS
;;
;;
;;
Q:          DATA.W DOCOL
    		DATA.W AT
    		DATA.W DOT
    		DATA.W SEMIS
;;
;;    EEC! - works only with R65F11 and R65F12
;;

	if machine == machine_R6501Q {
	
EECSTORE:   DATA.W EECSTORE+2
    		LDY #4
    		LDA 3,X
L2046  		ROR A
    		ROR 2,X
    		DEY 
    		BNE L2046
    		LDY 2,X
    		STY PortD
    		ROR A
    		ROR A
    		PHP 
    		LSR A
    		PLP 
    		ROR A
    		SEC 
    		ROR A
    		STA PortC
    		LDA #$60
    		NOP 
    		NOP 
    		LDA 4,X
    		RMB 7, PortC
    		STA PortD
    		LDA 0,X
    		STA LCBCLR
    		LDA 1,X
    		STA LCB
L2071  		BBR 5, IFR, L2071
    		SMB 5, PortC
    		LDA #$e0
    		NOP 
    		NOP 
    		INX 
    		INX 
    		JMP POPTWO
;;
;;
;;
BANKPSH:    DATA.W BANKPSH+2
    		LDA PortB
    		PHA 
    		LDA 0,X
    		STA PortB
    		JMP POP
;;
;;
;;
BANKPOP:    DATA.W BANKPOP+2
    		PLA 
    		STA PortB
    		JMP SEMIS+2

	} else {

	;; Empty words for now
	
EECSTORE:   DATA.W EECSTORE+2
    		LDY #4
    		LDA 3,X
L2046  		ROR A
    		ROR 2,X
    		DEY 
    		BNE L2046
    		LDY 2,X
    		STY PortD
    		ROR A
    		ROR A
    		PHP 
    		LSR A
    		PLP 
    		ROR A
    		SEC 
    		ROR A
    		STA PortC
    		LDA #$60
    		NOP 
    		NOP 
    		LDA 4,X
    NOP
	NOP
    		STA PortD
    		LDA 0,X
    		STA LCBCLR
    		LDA 1,X
    		STA LCB
	L2071  		NOP
	NOP
	NOP
    NOP
	NOP
    		LDA #$e0
    		NOP 
    		NOP 
    		INX 
    		INX 
    		JMP POPTWO
;;
;;
;;
BANKPSH:    DATA.W BANKPSH+2
    		JMP POP
;;
;;
;;
BANKPOP:    DATA.W BANKPOP+2
    		JMP SEMIS+2
			
	}
	
;;
;;
;;
	if t20k {
	;; The bank here is the top byte of a 24 bit address, reached with long
	;; indirect addressing rather than by switching anything.
	;;
	;; BANKC! ( b addr bank -- )
BANKCSTOR:  DATA.W BANKCSTOR+2
    		JSR BANKPTR
    		LDA 4,X
    		STA [N]
    		INX
    		INX
    		JMP POPTWO
	;; BANK! ( n addr bank -- )
BANKSTOR:   DATA.W BANKSTOR+2
    		JSR BANKPTR
    		REP #$20
    		LDA 4,X
    		STA [N]
    		SEP #$20
    		INX
    		INX
    		JMP POPTWO
	;; BANK@ ( addr bank -- n )
BANKAT:     DATA.W BANKAT+2
    		JSR BANKPTR
    		REP #$20
    		LDA [N]
    		STA 2,X
    		SEP #$20
    		JMP POP
	;; Copies addr and bank from the stack into the 24 bit pointer at N.
BANKPTR:	LDA 0,X
    		STA N+2
    		LDA 2,X
    		STA N
    		LDA 3,X
    		STA N+1
    		RTS
	} else {
BANKCSTOR:  DATA.W DOCOL
    		DATA.W BANKPSH
    		DATA.W CSTOR
    		DATA.W BANKPOP
	}
;;
;;
;;
	if t20k {
	;; BANKC@ ( addr bank -- b )
BANKCAT:    DATA.W BANKCAT+2
    		JSR BANKPTR
    		LDA [N]
    		STA 2,X
    		STY 3,X
    		JMP POP
	} else {
BANKCAT:    DATA.W DOCOL
    		DATA.W BANKPSH
    		DATA.W CAT
    		DATA.W BANKPOP
	}
;;
;;
;;
BANKEECS:   DATA.W DOCOL
    		DATA.W BANKPSH
    		DATA.W EECSTORE
    		DATA.W BANKPOP
;;
;;
;;
BANKEXEC:   DATA.W DOCOL
    		DATA.W BANKPSH
    		DATA.W EXECUTE
    		DATA.W BANKPOP

	if m816 {
;;
;;    BYE - back to MiniMon (ForthConsole-Mini816.asm)
;;
BYE:        DATA.W BYE+2
    		JMP CON_BYE
;;
;;    BLKRW - UR/W ( addr blk f -- ): block blk, 1K, read into addr (f 1)
;;    or written from it (f 0), as two of the BIOS's blocks of 512, 2 blk
;;    and 2 blk + 1: on the SD card or in the flash's banks $0B-$0E,
;;    whichever RWDEV says. The first R/W after the cold start chooses: the
;;    SD card if sd_init finds one, else the flash; SD and FLASH choose
;;    from then on. A failure marks the buffers empty (BLOCK has given one
;;    to blk already), says R/W ERROR and the BIOS's error, and empties the
;;    stacks, back to QUIT.
;;
BLKRW:      DATA.W DOCOL
    		DATA.W XBLKRW
RWEND:      DATA.W DDUP
    		DATA.W ZBRAN
    		DATA.W RWEND1-pc
    		DATA.W BUFEMPTY
    		DATA.W PDOTQ
    		DATA.B 11, " R/W ERROR "
    		DATA.W DOT
    		DATA.W SPSTO
    		DATA.W QUIT
RWEND1:     DATA.W SEMIS
;;
;;    SD - the blocks on the SD card from now on: the buffers written to
;;    where they were, and the card started (sd_init)
;;
FSD:        DATA.W DOCOL
    		DATA.W FLUSH
    		DATA.W XSD
    		DATA.W BRAN
    		DATA.W RWEND-pc
;;
;;    FLASH - the blocks in the flash from now on (banks $0B-$0E, blocks
;;    0-255), the buffers written to where they were first
;;
FFLASH:     DATA.W DOCOL
    		DATA.W FLUSH
    		DATA.W XFLASH
    		DATA.W SEMIS
;;
;;    XBLKRW ( addr blk f -- n ): R/W by the BIOS, n 0 or its error. Its
;;    parameter block is N, in bank 0: the BIOS's block (32 bit), the
;;    buffer (24 bit, in the Forth's bank); N+7 f.
;;
XBLKRW:     DATA.W XBLKRW+2
    		STX XSAVE
    		LDA RWDEV			; not chosen yet: the SD card if it starts
    		BNE xrw1
    		JSL bios_sdinit
    		LDA #1
    		BCC xrw0
    		LDA #2
xrw0:  		STA RWDEV
xrw1:  		LDA 2,X				; 2 blk
    		ASL A
    		STA N
    		LDA 3,X
    		ROL A
    		STA N+1
    		STY N+2
    		STY N+3
    		LDA 4,X				; addr
    		STA N+4
    		LDA 5,X
    		STA N+5
    		PHB
    		PLA
    		STA N+6
    		LDA 0,X
    		STA N+7
    		JSR xrw4			; the first 512
    		BCS xrw3
    		INC N				; and the second
    		INC N+5
    		INC N+5
    		JSR xrw4
    		BCS xrw3
    		LDA #0
xrw3:  		LDX XSAVE
    		INX
    		INX
    		INX
    		INX
    		STA 0,X
    		STY 1,X
    		JMP NEXT
;; One of the four calls, by RWDEV and f: the carry set and A an error if
;; it fails
xrw4:  		REP #$10
			longi=on
    		LDX #N
    		LDA RWDEV
    		CMP #1
    		BNE xrw6
    		LDA N+7
    		BEQ xrw5
    		LDA #0
    		JSL bios_sdread
    		BRA xrw8
xrw5:  		LDA #0
    		JSL bios_sdwrite
    		BRA xrw8
xrw6:  		LDA N+7
    		BEQ xrw7
    		LDA #0
    		JSL bios_flread
    		BRA xrw8
xrw7:  		LDA #0
    		JSL bios_flwrite
xrw8:  		SEP #$10
			longi=off
    		RTS
;;
;;    XSD ( -- n ): sd_init, n 0 or its error; RWDEV the SD card if 0
;;
XSD:        DATA.W XSD+2
    		JSL bios_sdinit
    		BCS xsd1
    		LDA #1
    		STA RWDEV
    		LDA #0
xsd1:  		DEX
    		DEX
    		STA 0,X
    		STY 1,X
    		JMP NEXT
XFLASH:     DATA.W XFLASH+2
    		LDA #2
    		STA RWDEV
    		JMP NEXT
;; The blocks' device: 0 not chosen yet, 1 the SD card, 2 the flash
RWDEV:		DATA.B 0
BUFEMPTY:   DATA.W BUFEMPTY+2
    		JSR BUFINIT
    		JMP NEXT
;; USE and PREV the first buffer, and both buffers empty (block $7FFF, not
;; updated). The data bank is the Forth's.
BUFINIT:	REP #$20
			longa=on
    		LDA #BUF_FIRST
    		STA USER_BASE+$40	; USE
    		STA USER_BASE+$42	; PREV
    		LDA #$7fff
    		STA BUF_FIRST
    		STA BUF_FIRST+$404
    		SEP #$20
			longa=off
    		RTS
;;
;;    KEYRST - KEY from the console again: FINIS and ERROR's
;;    LIT XKEY $44 ! in the development ROM, which would store into bank 1
;;
KEYRST:     DATA.W KEYRST+2
    		LDA #<XKEY
    		STA UKEY
    		LDA #>XKEY
    		STA UKEY+1
    		JMP NEXT
	}

	if os16 {
;;
;;    BYE - back to OS16's shell
;;
BYE:        DATA.W BYE+2
    		JMP CON_BYE
;;
;;    BREAK - Control-C, typed in OS16's terminal: OS16 sets INTFLAG's
;;    bit 7, and NEXT runs the word at INTVEC, which the cold start makes
;;    this. The dictionary stays, the stacks are emptied, and QUIT reads
;;    the next line.
;;
INTOFF:     DATA.W INTOFF+2		; INTFLAG cleared: Control-C taken again
    		STY INTFLAG
    		JMP NEXT
BREAK:      DATA.W DOCOL
    		DATA.W INTOFF
    		DATA.W SPSTO
    		DATA.W PDOTQ
    		DATA.B $03, " ^C"
    		DATA.W QUIT
;;
;;    Files, through OS16's Forth.Service (ForthConsole-OS16.asm's
;;    CON_SVC). Each service prints its own error, so the words here
;;    only stop (FERR) when one fails.
;;
;;    FILE-R/W ( addr blk f -- ) is R/W (UR/W): block blk of the blocks file
;;    read into addr (f 1) or written from it (f 0)
;;
FILERW:     DATA.W DOCOL
    		DATA.W XRW
    		DATA.W ZBRAN
    		DATA.W FILERW1-pc
    		DATA.W FERR
FILERW1:   	DATA.W SEMIS
;;
;;    USING name - the blocks file is name, from now on
;;
USING:      DATA.W DOCOL
    		DATA.W FLUSH			; the old file's blocks written to it
    		DATA.W EMPTYBUFFERS
    		DATA.W BL
    		DATA.W FWORD
    		DATA.W HERE
    		DATA.W XUSING
    		DATA.W ZBRAN
    		DATA.W USING1-pc
    		DATA.W FERR
USING1:    	DATA.W SEMIS
;;
;;    INCLUDE name - the text file name interpreted, a line at a time, into
;;    a line buffer of its own (OS16 nests four), with BLK 0. TIB, BLK and
;;    IN are put back after, so the rest of the line that names it runs.
;;
FINCLUDE:   DATA.W DOCOL
    		DATA.W BL
    		DATA.W FWORD
    		DATA.W HERE
    		DATA.W XINCL			; ( -- buffer ), 0 if the file can't be read
    		DATA.W DDUP
    		DATA.W ZBRAN
    		DATA.W INCL3-pc
    		DATA.W TIB
    		DATA.W AT
    		DATA.W GTR
    		DATA.W BLK
    		DATA.W AT
    		DATA.W GTR
    		DATA.W IN
    		DATA.W AT
    		DATA.W GTR
    		DATA.W TIB
    		DATA.W STORE
    		DATA.W ZERO
    		DATA.W BLK
    		DATA.W STORE
INCL1:   	DATA.W XLINE			; ( -- f ): the next line in the buffer
    		DATA.W ZBRAN
    		DATA.W INCL2-pc
    		DATA.W ZERO
    		DATA.W IN
    		DATA.W STORE
    		DATA.W INTERPRET
    		DATA.W BRAN
    		DATA.W INCL1-pc
INCL2:   	DATA.W RFROM
    		DATA.W IN
    		DATA.W STORE
    		DATA.W RFROM
    		DATA.W BLK
    		DATA.W STORE
    		DATA.W RFROM
    		DATA.W TIB
    		DATA.W STORE
    		DATA.W SEMIS
INCL3:   	DATA.W FERR
;;
;;    A service has failed and said why: the stacks emptied, back to QUIT
;;
FERR:       DATA.W DOCOL
    		DATA.W SPSTO
    		DATA.W QUIT
;;
;;    The services' words. Each gives the service the top three cells.
;;
XRW:        DATA.W XRW+2		; ( addr blk f -- n )
    		LDA #SV_BLOCK
    		JSR CON_SVC
    		INX
    		INX
    		INX
    		INX
XRES   		LDA os_res			; the service's result on top
    		STA 0,X
    		LDA os_res+1
    		STA 1,X
    		JMP NEXT
XUSING:     DATA.W XUSING+2		; ( name -- n )
    		LDA #SV_USING
    		JSR CON_SVC
    		JMP XRES
XINCL:      DATA.W XINCL+2		; ( name -- buffer )
    		LDA #SV_INCLUDE
    		JSR CON_SVC
    		JMP XRES
XLINE:      DATA.W XLINE+2		; ( -- f )
    		LDA #SV_LINE
    		JSR CON_SVC
    		DEX
    		DEX
    		JMP XRES
;;
;;    The terminal's TIB again, and the files being included closed (after
;;    an error in one, they are where it was): the start of QUIT
;;
TIBRESET:   DATA.W TIBRESET+2
    		LDA #<(USER_BASE+$80)
    		STA TIBX
    		LDA #>(USER_BASE+$80)
    		STA TIBX+1
    		LDA #SV_RESET
    		JSR CON_SVC
    		JMP NEXT
	}

unkn5: 		STA W
    		STY W+1
    		LDY #0
    		PLA 
    		STA TOS
    		PLA 
    		STA TOS+1
    		INC TOS
    		BNE L2134
    		INC TOS+1
L2134  		LDA #<unkn6
    		STA IP
    		LDA #>unkn6
    		STA IP+1
	if stackjmp {
    		JMP JUMPW
	} else {
    		JMP W-1
	}
	
unkn6:      DATA.W $005d

NMIJMP		JMP ($0042)
IRQJMP		JMP ($0040)
R_FF87: 	DATA.W OVER
			DATA.W PLUS
			DATA.W PLUS
			DATA.W AT
    		DATA.W EXECUTE
    		DATA.W SEMIS 
	
L2149  		DATA.W L2149+2
    		LDA #$20
    		BIT DSK_CTL
    		BEQ L2161
    		STA DSK_CTL
    		STY TOS
L2157  		DEC TOS
    		BNE L2157
    		DEY 
    		BNE L2157
L2161  		JSR L1836
    		JMP SELECT+2
XKEY:		LDA #0
    		STA DSK_CTL
    		JMP L518
;;
;;    CTLRQ - check for control-R
;;
	if m816 {
	;; No serial data register at $17 to look at (its address would be bank
	;; 1's): no Control-R, and MMON is not run
CTLRQ:      DATA.W DOCOL
    		DATA.W CR
    		DATA.W SEMIS
	} else {
CTLRQ:      DATA.W DOCOL
    		DATA.W CR			; Output CR
    		DATA.W CLIT			; Read from serial port
    		DATA.B SRDR
    		DATA.W CAT
    		DATA.W CLIT
    		DATA.B $12			; Control-R
    		DATA.W EQUAL		; Do we have a Control-R character?
    		DATA.W ZBRAN
    		DATA.W $ffcb
    		DATA.W MMON
	}
;;
;;    MMON - the micro monitor
;;
MMON:       DATA.W DOCOL
    		DATA.W CR
    		DATA.W CLIT
    		DATA.B '>'			
    		DATA.W EMIT
    		DATA.W HEX
    		DATA.W QUERY
    		DATA.W ZERO
    		DATA.W ZERO
    		DATA.W TIB
    		DATA.W AT
    		DATA.W LTNUMBER
    		DATA.W TWODROP
    		DATA.W TIB
    		DATA.W AT
    		DATA.W CAT
    		DATA.W CLIT
    		DATA.B 'W'
    		DATA.W EQUAL
    		DATA.W ZBRAN
    		DATA.W $0004
    		DATA.W EXECUTE
    		DATA.W BRAN
    		DATA.W $ffd6

	if cpu == "65C816" {

N_COP:		DATA.W COLD+5
N_BRK:		DATA.W COLD+5
N_ABORT:	DATA.W COLD+5
N_NMI:		DATA.W NMIJMP
			DATA.W $ffff
N_IRQ:		DATA.W IRQJMP
			DATA.W $ffff
			DATA.W $ffff
E_COP:		DATA.W COLD+5
			DATA.W $ffff
E_ABORT:	DATA.W COLD+5
NMI:     	DATA.W NMIJMP
RESET:   	DATA.W COLD+5
IRQ:	    DATA.W IRQJMP
	} else {
    		DATA.W $ffff		; Padding
	
NMI:     	DATA.W NMIJMP
RESET:   	DATA.W COLD+5
IRQ:	    DATA.W IRQJMP
	}

	if os16 {
	errorif pc > FORTH_BASE+$4000, "the kernel runs past the Forth's 16 KB"
	} else if m816 {
	errorif pc > FORTH_BASE+$4000, "the kernel runs past the Forth's 16 KB"
	} else if t20k {
	errorif NMI != FORTH_BASE+$3ffa, "vectors do not end the image: adjust start_offset"
	} else {
	errorif NMI != $fffa, "vectors are not at $FFFA: adjust start_offset"
	}


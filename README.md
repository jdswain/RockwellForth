# Rockwell Forth

RSC-FORTH, the FIG-Forth derivative Rockwell shipped in ROM for the R65F11 and
R65F12 microcontrollers, as assembler source that builds for several 65xx
machines. The original ROM images are in `roms/` and the R6501Q build still
reproduces them.

The Forth is two ROMs:

* **Kernel** (4 KB, `$F000`-`$FFFF`): the inner interpreter, the primitive
  words, terminal and disk I/O, and the reset code. It runs on its own with
  minimal functionality, as a headerless system with a tiny monitor.
* **Development ROM** (8 KB, `$C000`-`$DFFF`): the dictionary headers for the
  kernel's words, the outer interpreter and compiler, the disk words and a
  6502 assembler. The kernel finds it at reset by looking for the
  signature `$5A $A5` on a 1 KB boundary.

The development source includes the kernel source, so one assembly produces
both and the two always agree on addresses.

## Source files

All in `src/`.

| File | What it is |
|------|------------|
| `ForthKernel.asm`, `ForthDevelopment.asm` | The main source. One file pair, several target machines, chosen with `-Dmachine=`. |
| `ForthConsole-T20K.asm` | Display, keyboard and serial driver for the Tang Nano 20K target. Included by the kernel for that target only. |
| `ForthConsole-OS16.asm` | The console for OS16: the link to OS16's `Forth` module, KEY and EMIT through its terminal. Included by the kernel for that target only. |
| `ForthConsole-Mini816.asm` | The console for the Mini816: KEY, EMIT, ?TERMINAL and BYE through MiniMon's BIOS, by JSL. Included by the kernel for that target only. |
| `ForthKernel-Rockwell.asm`, `ForthDevelopment-Rockwell.asm` | The original disassembly, kept as the reference. |
| `ForthKernel-RC19.asm` | Kernel for the Rockwell R65C19 family. |
| `ForthKernel-L28.asm`, `ForthDevelopment-L28.asm` | The L28 microcontroller version, with its LCD and keyboard. Built by `src/Makefile`. |

## Target machines

| `machine` | Processor | Console | Status |
|-----------|-----------|---------|--------|
| `R6501Q` | R6501Q, stack in page zero | On-chip serial port | Assembles byte-for-byte to the Rockwell ROMs, apart from two deliberate edits (a fix to `0=` and the version string). |
| `65C02` | 65C02, or a 65C816 left in emulation mode | R6501-style serial registers at `$15`-`$17` | Working. Tested on the Tang Nano 20K FPGA board in its Forth memory map. |
| `T20K` | 65C816 in native mode, on the Tang Nano 20K FPGA board | 80x30 text display and serial port; serial or ADB keyboard | Loaded into RAM at `$A000` under the board's monitor. Working. |
| `T20KROM` | The same | The same | The same Forth as a ROM at `$C000` in place of the monitor. Working. |
| `OS16` | The same, under OS16 | OS16's Terminal | The `T20K` Forth in a bank of its own, a command of OS16's shell (`forth`). Working. |
| `Mini816` | 65C816 in native mode, on the Mini816 board | MiniMon's BIOS: the VDP's 40 x 24 text and keyboard, and the serial port | The `T20K` Forth in bank 1, from the board's flash. Working (under em16). |
| `65C816` | 65C816 emulator | Unfinished | Incomplete: the cold start does not set up the machine. Left as it was. |

## Building

The assembler is `as` from the 65Tools repository, expected at
`../65Tools/bin/as`. It writes an ELF file when the output name has no
extension, and always writes a listing (`.lst`) beside the source, which is the
place to look up addresses.

    cd src
    ../../65Tools/bin/as -o ForthDevelopment-T20K -Dmachine='"T20K"' ForthDevelopment.asm

Substitute `R6501Q` or `65C02` for the other targets. To build a kernel on its
own, assemble `ForthKernel.asm` the same way.

The ELF file has two sections, `kernel` and `development`, each with its load
address.

The L28 version has its own build: `make` in `src/`.

### The vector check

The kernel is padded at the front so that the interrupt vectors land at
`$FFFA`. The padding is a constant per machine (`start_offset`), and the build
fails with `vectors are not at $FFFA: adjust start_offset` if a change to the
kernel moves them. Add or subtract the difference; the listing shows where
`NMI` ended up.

## The Tang Nano 20K target

The board is the 65C816 system-on-chip in the Verilog65C816 repository. Its
Makefile builds the Forth and gets it onto the board, in either of two ways:

    cd ../Verilog65C816/fpga
    make forth-load             # T20K: load into RAM under MiniMon and start it
    make forth-rom forth-bit    # T20KROM: a bitstream with the Forth as its ROM
    make prog                   # ... loaded into the FPGA (lost at power-off)

`make forth-load` needs the board at the prompt of a MiniMon that has the `ld`
command, and the serial port free. It sends the image, starts it with
`go c008` and passes the terminal through until control-]. `FORTH_ENTRY` at
`FORTH_BASE+$2008` is a jump to the cold start, for that `go`.

The two targets differ in one constant, `FORTH_BASE` in `ForthKernel.asm`:
`$A000` for `T20K` and `$C000` for `T20KROM`. The 16 KB are the development
ROM, then the console driver at +`$2000` and the kernel at +`$3000`. In RAM
the vectors at the end of the kernel are not used; the monitor's ROM has the
processor's.

The serial port is channel A of the board's Z85C30 SCC, at `$0820`, which
the FPGA emulates until the carrier board's Z85C80 exists. The Forth comes up
on the monitor and on the serial port (115200 baud, 8N1)
with

     RSC-FORTH V2.0

and takes input from either the serial port or an ADB keyboard. Lines end with
CR. Words are upper case.

    HEX 1F 2 + .                    21 OK
    : SQ DUP * ; 7 SQ .             49 OK
    VLIST

### Memory map

| Address | Use |
|---------|-----|
| `$0040`-`$005C` | Interpreter registers: `IP`, `W`, `UP`, `N`, the I/O vectors |
| `$005D`-`$00C1` | Data stack, growing down from `$C2` |
| `$00E0`-`$00F9` | Console driver variables |
| `$0100`-`$01FF` | Return stack |
| `$0200`-`$0FFF` | The board's I/O block |
| `$1000`-`$107F` | User variables |
| `$1080`-`$10FF` | Terminal input buffer |
| `$1100`-`$97F7` | Dictionary |
| `$97F8`-`$9FFF` | Two disk buffers |
| `$A000`-`$BFFF` | Development ROM |
| `$C000`-`$DFFF` | Console driver, extra dictionary headers and kernel, with about 4 KB free |
| `$E000`-`$FFFF` | The board's monitor ROM |

That is the `T20K` target. For `T20KROM` everything from the disk buffers up
is `$2000` higher and there is no monitor.

The original keeps its user variables in page 3 and starts the dictionary at
`$0400`. Both had to move because that is the board's I/O block. The addresses
are the symbols `USER_BASE`, `DICT_BASE`, `BUF_FIRST` and `BUF_LIMIT` at the top
of `ForthKernel.asm`; the last two follow `FORTH_BASE`.

### Reaching memory above 64 KB

The board has 8 MB of RAM and the display is at `$70_0000`, but Forth addresses
are 16 bits. Four words take a bank number as well:

    BANK@   ( addr bank -- n )
    BANK!   ( n addr bank -- )
    BANKC@  ( addr bank -- b )
    BANKC!  ( b addr bank -- )

    HEX 41 0 70 BANKC!      puts an A in the top left corner of the screen
    HEX 4241 0 70 BANK!     puts AB there

`BANK@` and `BANK!` are new, for this target only. The development ROM is
full, so their dictionary headers are in the kernel's ROM, in a section called
`extension` that `ForthDevelopment.asm` fills. `ext_size` in `ForthKernel.asm`
is the room kept for it.

On the Rockwell parts these words switch a bank latch. Here the bank is the top
byte of a 24-bit address.

### How it differs from the 6502 versions

The processor runs in native mode with 8-bit registers, so most of the kernel
is still 6502 code. The inner interpreter is not: `NEXT`, `DOCOL`, `;S`, `LIT`
and `BRANCH` switch to 16-bit registers, hold `IP` in Y while they move the
code field address and step `IP` as words, and switch back before the next
word runs, with Y at 0 as the 6502 code expects. `DOCOL`, `;S`, `LIT` and
`BRANCH` hand the new `IP` to `NEXT` in Y (at `NEXTY`) rather than storing it
and having `NEXT` load it again. That entry is after the interrupt test, so
an interrupt waits one word longer after those.

On this board the time goes on memory accesses, not instructions, and saving
those is what counts: a loop of a colon word, a literal and `DROP` runs 11%
faster than with the 6502 interpreter. Doing the same moves as words but
keeping `IP` in memory throughout gained less than 1%.

Native mode differs from a 6502 in two ways that mattered:

* Direct page indexing does not wrap at the end of the page. `0BRANCH` and
  `(+LOOP)` read the stack with `$FE,X` after dropping an item, which relies on
  the wrap.
* `TXS` with an 8-bit X register clears the high byte of the stack pointer,
  which would move the return stack into page zero. `(LOOP)`, `RP!` and the
  cold start set the stack pointer.

All of these are assembled differently when `native` is set.

### Not done yet

* **No disk** (the Mini816 has blocks: below). The disk registers point at
  eight zero bytes in front of the console driver, so the disk words return
  instead of hanging. `LOAD`, `LIST` and the
  editor have nothing to work on.
* **`?TERMINAL`** looks at the serial port only, not the keyboard.
* **The Control-R check at start-up** (which forces a cold start) still reads
  the R6501 serial data register at `$17`. On this board that is ordinary RAM.
* **`BANKEXECUTE` and `BANKEEC!`** do nothing.
* **Only the inner interpreter uses 16-bit operations.** The stack and
  arithmetic words still work a byte at a time.
* **Interrupts are untested.** Nothing on the board raises one, and a handler
  would have to allow for being entered with 16-bit registers.
* The words for the R6501's own ports and timers (`PA`, `PB`, `MCR`, `IFR` and
  so on) are still in the dictionary and address page zero.

## The OS16 target

OS16, the operating system of the 65C816 machines (`../OS16`), runs the
`T20K` Forth as the shell's `forth` command, in a Terminal window. OS16's
build assembles this source with `-Dmachine='"OS16"'` and makes the image
an OS16 module. `../OS16/app/forth/README.md` describes how it runs.
`os16` is set for this target, and `t20k` too, because it has the
`T20K`'s layout:

* **A bank of its own.** OS16 has the board's banked direct page and stack
  (`../Verilog65C816/docs/BankedDP.md`). The Forth's direct page and return
  stack are page 0 and 1 of its bank, and its data and program banks are
  that bank too. So the Forth runs at the `T20K`'s addresses, from `$A000`.
* **The console** is `ForthConsole-OS16.asm`, in the T20K console's place.
  It starts with the link at `FORTH_BASE+$2008`, which OS16's `Forth` module
  reads: `FENTER`, the entry OS16 calls, the Forth's D, the address of the
  service that `os_call` reaches, and the output buffer. `KEY`, `EMIT` and
  `?TERMINAL` go to OS16's terminal through the service. `BYE`, a word of
  this target only, returns to the shell.
* **No `JMP (a)`.** Its pointer is read from bank 0, which is OS16's. NEXT,
  `EXECUTE` and the `UEMIT` and `UKEY` vectors push the address, less one,
  and `RTS` to it. NEXT does it inline. `JMP W-1`, and the `$6C` that the
  cold start wrote there, are gone: no code is written to.
* **The cold start** is entered from `FENTER`, already in native mode with D
  and S set. There are no vectors, and nothing pads the kernel to `$FFFA`.
* **Files.** `UR/W` is `FILE-R/W`, which reads and writes 1K blocks of a
  file through OS16, in place of `DISK`. `USING name` names the blocks file,
  and `INCLUDE name` interprets a text file a line at a time. Both are words
  of this target only. The cold start sets `USE` and `PREV` and marks the
  buffers empty. The other targets' cold start doesn't, and here the first
  `BLOCK` used address 0. `QUIT` starts with `TIBRESET`.
* **Control-C** uses the kernel's own interrupt check. NEXT tests `INTFLAG`
  before every word. OS16 sets its bit 7 when Control-C is typed, and the cold
  start makes `INTVEC` `BREAK`: the stacks emptied, ` ^C`, `QUIT`.

## The Mini816 target

The Mini816 (OS16's `Hardware/Mini816`, `em16 -mini816`) keeps the Forth
in its flash, bank `$09`, behind a stub that MiniMon's `go 090000` runs.
OS16's `rom/Makefile` assembles this source with `-Dmachine='"Mini816"'`
and builds the flash; `../OS16/doc/Mini816_ROM_Plan.md` (section 5)
describes it. `m816` is set for this target, and `t20k` too:

* **Bank 1**, as OS16's port runs in a bank of its own: the stub copies
  the 16 KB to `$01:C000` (`FORTH_BASE` `$C000`) and jumps to it, and
  the code, dictionary (`$1100` up), user area, TIB and block buffers are
  in bank 1, which is the data and program bank. The direct page (D = 0)
  and the return stack are bank 0's page 0 and 1, where a 65C816 always
  has them. Bank 1's `$0000`-`$0FFF` are MiniMon's.
* **Long addresses for the stacks.** What read the stacks by an absolute
  address would read bank 1: `(LOOP)`, `(+LOOP)`, `LEAVE` and `R` read
  the return stack by long addresses, `PICK` is code that reads the data
  stack by one, and `SETUP` stores into N by `N,X`. The jumps through W
  are OS16's (`stackjmp`): pushed, less one, for an `RTS`.
* **The console** is `ForthConsole-Mini816.asm`: `CON_INIT`, `CON_EMIT`,
  `CON_KEY` and `CON_QTERM` call MiniMon's BIOS (the table at `$00:FF00`)
  by `JSL`; `BYE` goes back to MiniMon's prompt (`mon_warm`).
  `FORTH_ENTRY` (`+$2008`) is the warm start, `FORTH_COLD` (`+$200B`)
  the cold.
* **Blocks** on MiniMon's BIOS (its storage calls, `sd_read`,
  `sd_write`, `flash_read`, `flash_write`, blocks of 512 bytes): `UR/W`
  is `BLKRW`, and Forth's block n, 1K, is the BIOS's blocks 2n and
  2n + 1, on the SD card or in the flash's banks `$0B`-`$0E` (blocks
  0-255 there). The first `R/W` after the cold start chooses: the SD
  card if `sd_init` starts one, else the flash. Two words of this target
  choose from then on:

      SD       the buffers flushed, the card started: the blocks on it
      FLASH    the buffers flushed: the blocks in the flash

  The card is used raw, Forth's block n at its blocks 2n and 2n + 1
  (`OFFSET` moves them). `BLOCK`, `BUFFER`, `UPDATE`, `FLUSH`,
  `EMPTY-BUFFERS`, `LIST`, `LOAD`, `-->` and `>LINE` work as they are.
  A failure marks the buffers empty, prints ` R/W ERROR` and the BIOS's
  error (1 no card, 3 past the end, 4 and 5 the card's read and write,
  6 the flash not writable, 7 the flash failed), and goes back to
  `QUIT`. `EMPTY-BUFFERS` zeroes the buffers' headers, which `0 BLOCK`
  then takes as read: use blocks from 1. A write to the flash erases a
  4K sector when it must, and takes a moment on the board.

      1 BLOCK 1024 BLANKS UPDATE 1 SCR !
      0 >LINE : HI ." HELLO" ;
      FLUSH  1 LIST  1 LOAD HI

  The cold start sets `USE` and `PREV` and marks the buffers empty, as
  OS16's does.
* `ERROR` and `FINIS` set the `KEY` vector with a word (`KEYRST`) rather
  than `XKEY $44 !`, which would store into bank 1, and the Control-R
  checks of the R6501's serial data register at `$17` are left out.

## Changes made to the original source

These apply to every target.

* **Raw addresses are now labels.** The development ROM referred to about sixty
  places in itself and in the kernel by number (`JMP $F5EC`, `data.w $FC70`,
  `BNE $D6C2`), which were only right for the R6501Q layout. The kernel can now
  change size, and the whole Forth can move, without breaking it.
* **`LITERAL` called `C,` by its raw address.** For a number below 256 it
  compiled `CLIT`, then went on to `$C5AA` (as two `data.b`), which is `C,`
  only in Rockwell's layout. On the `T20K`, `: E 7 ;` crashed. It is
  `data.w CCOMMA` now. The R6501Q build is unchanged.
* **Two branch offsets had been written as labels** (`data.w NMI` for `$FFFA`,
  `data.w RESET` for `$FFFC`) and are numbers again.
* **The 65C02 and T20K cold starts clear `INTFLAG`**, which `NEXT` tests on
  every word.
* **Duplicate labels are gone.** The addresses of some user variables had the
  same names as the words that return them (`BASE`, `IN`, `DPL`, `HLD`, `UPAD`);
  the addresses are now `UV_BASE` and so on. The header labels of `+LOOP` and
  of the assembler's own `NOT` and `0=` clashed with `(LOOP)`, `NOT` and `0=`;
  they are now `_PLUSLOOP`, `_NOTC` and `_ZEQC`.

## Other documentation

`doc/` has the Rockwell manual text (`RockwellForth.txt`), the FIG-Forth 6502
listing this descends from (`FIG6502.ASM`), notes on the assembler and the
emulator (`AS.md`, `EM16.md`), and the L28 material.

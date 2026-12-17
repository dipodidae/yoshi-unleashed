; Fixes to the pinned SA-1 Pack 1.40 code, applied to the base right after sa1.asm (core/rf/smw.py ensure_base).
; Every fix asserts the bytes it replaces, so a different pack version fails the base build instead of corrupting it.
; Changing this file changes the base key (core/rf/smw.py base_key) and rebuilds every cached base.
sa1rom

; --- SA-1 boot hang with non-zero power-on RAM (screwloose M0-46) ------------------------------------------
; SA1_Reset (.tools/smw/SA1-Pack-140/sa1.asm, "SA1_Reset:") does `LDA #$37FF : TCS : PHK : PLB` before it
; enables SA-1 I-RAM writes (`LDA #$FF : STA $222A`, CIWP). CIWP is 0 after reset (MesenCE Sa1.cpp:299), so
; the PHK push is dropped and PLB loads whatever I-RAM $37FF held at power-on. Zeroed RAM gives DB=$00 and the
; boot works; $FF (or most random values) gives DB=$FF, so `STA $222A`, `STA $2227` ... write ROM, I-RAM is never
; cleared, and the SA-1 jumps through the garbage background-mode pointer [$3186] to $FF:FFFF (measured
; 2026-12-14, `-- @ram ones`). The fix drops PHK/PLB: the 65816 reset already sets DB=$00, the exact state
; every zeroed-RAM boot has always run with. The pack's own reset vector `JML SA1_Reset` sits at $008A64
; (sa1.asm "Reset:").
!sa1_reset = read3($008A65)
assert read1($008A64) == $5C, "sa1_fixes.asm: $008A64 is not the SA-1 Pack's JML SA1_Reset"
assert read1(!sa1_reset+$09) == $A9 && read2(!sa1_reset+$0A) == $37FF && read1(!sa1_reset+$0C) == $1B, "sa1_fixes.asm: SA1_Reset+9 is not LDA #$37FF : TCS"
assert read1(!sa1_reset+$0D) == $4B && read1(!sa1_reset+$0E) == $AB, "sa1_fixes.asm: SA1_Reset+$0D is not PHK : PLB"
org !sa1_reset+$0D
	NOP #2

; =============================================================================
; Yoshi Unleashed: a new game starts without carried eggs (UberASM gamemode $08, file select)   uberasm/list.txt
; I-RAM keeps the carried-egg list (shared/eggs.asm !eg_save_n) through everything but a reset, so the file select
; clears it (design/eggs.md "Carried eggs").
; =============================================================================
incsrc "../shared/eggs.asm"

init:
    STZ !eg_save_n
    STZ !eg_respawn
    RTL

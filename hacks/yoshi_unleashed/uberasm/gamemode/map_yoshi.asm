; =============================================================================
; Yoshi Unleashed: M0 switch, a caped Mario on a green Yoshi on the map (UberASM gamemode $0E, S-CPU)   list.txt "gamemode: 0E"
; OFF for beta 1 (human, 2026-12-17; design/pitch.md "Yoshi in M0"): both flags are 0, so main is a bare RTL and the
; map is vanilla (Yoshi found the vanilla way, no free cape). The file and its list.txt entry stay so a flag can turn
; the switch back on for a debug session. What each flag did when 1:
; Yoshi (M0-4, design/pitch.md "Yoshi in M0"): so the flutter is on screen in the first minute (CORE-018). Entering a level from a
; map tile copies SavedPlayerYoshi into the ride (OWPU_EnterLevel, SMWDisX bank_04.asm:1806-1809) and the level load
; brings Yoshi in under Mario, so keeping it non-zero on the map is enough; vanilla still leaves Yoshi outside castles
; and ghost houses and loses him on a hit (he comes back on the next map).
; Cape (M0-4b, design/flutter.md "M0 switch"): the same routine loads Powerup ($19) from SavedPlayerPowerup,x
; (bank_04.asm:1804-1805; also on the player switch, :3281-3282), and the level end saves $19 back into it
; (bank_00.asm:4278-4279), so writing $19 on the map would be overwritten: the saved slot is what is kept at 2.
; A hit in the level still takes the cape; the next map gives it back.
; =============================================================================
!m0_map_yoshi = 0                   ; 1: a green Yoshi on every map (M0-4)
!m0_map_cape = 0                    ; 1: a cape on every map (M0-4b)

main:
if !m0_map_yoshi|!m0_map_cape
    LDX $0DB3|!addr                 ; the current player (PlayerTurnLvl)
endif
if !m0_map_yoshi
    LDA $0DBA|!addr,x               ; SavedPlayerYoshi (packs/smw/RAM.md saved_player_yoshi)
    BNE +
    LDA #$0A                        ; green (yoshi_color, packs/smw/RAM.md)
    STA $0DBA|!addr,x
+
endif
if !m0_map_cape
    LDA #$02                        ; cape (powerup, packs/smw/RAM.md)
    STA $0DB8|!addr,x               ; SavedPlayerPowerup (packs/smw/RAM.md saved_player_powerup)
endif
    RTL

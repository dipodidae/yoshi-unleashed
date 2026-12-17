; =============================================================================
; Yoshi Unleashed: flutter state and numbers, shared by src/ (asar) and uberasm/
; ./rf build copies shared/ into build/tools/<tool>/shared/ (packs/smw/README.md), so an UberASM file includes it as
; "../shared/flutter.asm"; src/ includes it by its relative path (CORE-007).
; Spec: design/flutter.md. Rules and numbers: design/pillars.md "Rules" (= design/flutter_sim.py `Rules`).
; RAM rows + citations: RAM.md.
; =============================================================================
if not(defined("flutter_defs"))
!flutter_defs = 1

; --- State: I-RAM $3600-$360D. Both CPUs: the physics run on the SA-1 with the player code, UberASM gamemode code
; on the S-CPU (SMW-062). Cleared on reset only; uberasm/gamemode/flutter.asm init: resets it on every level start.
!fl                 = $3600
!fl_st              = !fl+0     ; 0 used (re-armed by a fresh B press), 1 armed, 2 kicking
!fl_v256            = !fl+1     ; 2 bytes: speed while kicking, 1/256 px per frame, + = down
!fl_cd              = !fl+3     ; cooldown frames left
!fl_used            = !fl+4     ; 1 = this airtime had its first flutter (no Perfect Flutter any more)
!fl_ext             = !fl+5     ; 1 = the next or running flutter is extended (after a bounce)
!fl_rel             = !fl+6     ; 1 = B was released since takeoff (a Perfect Flutter needs a re-press)
!fl_last_v          = !fl+7     ; $7D the kick wrote last frame (a different $7D = a ceiling or a push)
!fl_bounce          = !fl+8     ; 1 = BoostMarioSpeed ran since the last physics frame (a stomp)
!fl_perfect         = !fl+9     ; 1 = the running flutter is a Perfect Flutter
!fl_count           = !fl+10    ; flutters started since power-on, wraps (tests)
!fl_anim            = !fl+11    ; 1 = uberasm/gamemode/flutter.asm end: is showing a kick (0 = the next kick starts fresh)
!fl_kick_t          = !fl+12    ; frames left in this kick pose
!fl_kick_p          = !fl+13    ; kick pose 0..2

; --- Numbers (YI constants / 16 where they are speeds)
!fl_trigger         = 23        ; held B: a flutter starts once $7D >= 23 (falling faster than 22)
!fl_pf_window       = 12        ; Perfect Flutter: |$7D| <= 12 at the fresh press
!fl_end             = $FE80     ; -384: the flutter ends once v256 <= this
!fl_ext_end         = $FD40     ; -704: the extended one
!fl_knee            = 272       ; the brake works above this v256
!fl_lift            = 16        ; lift, 1/256 px per frame per frame
!fl_cooldown        = 18
!fl_cape_cooldown   = 24        ; caped rider (18 lets him climb: flutter_sim.py --search)
!fl_repress         = 8         ; a fresh press re-arms once the cooldown is below this
!fl_ceiling_cd      = 20        ; after a ceiling bonk
!fl_kick_frames     = 3         ; frames per kick pose (YI: 3 poses x 3 frames)
!fl_puff_dy         = 24        ; the Perfect / extended flutter's puff: Yoshi's sprite Y + this (his feet)

; --- Sounds (design/sfx.md): our MML in music/1DF9, music/1DFC
!fl_sfx_kick        = $34       ; $1DF9: the huff, on the first kick and on every loop
!fl_sfx_perfect     = $3C       ; $1DFC: the ding, on a Perfect Flutter's first kick
!fl_sfx_extended    = $35       ; $1DF9: the whoop, instead of the huff on an extended flutter's first kick

endif

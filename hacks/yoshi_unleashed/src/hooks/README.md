# Hooks

One file per hook, included from `src/main.asm`. Every hook file starts with this header:

```asm
; =============================================================================
; HOOK: <short name>
; Address:  $BBAAAA (SNES, SA-1 sa1rom), PC offset 0xXXXXX
; Replaces: <the exact vanilla instructions/bytes>  (cite vendor/smw/SMWDisX/<file>:<line>)
; Does:     <one sentence>
; Space:    <ledger row(s) in src/FREESPACE.md>
; =============================================================================
```

Before hooking vanilla code, check that Lunar Magic, the SA-1 Pack or a tool does not already hijack it.
`./rf check` fails if a tool step rewrites a `hook` row, but our hook can also overwrite a hijack that the base
already has (LM, SA-1 Pack): compare the bytes in `packs/smw/build/base/*/base.smc` with SMWDisX first.
Prefer UberASM (uberasm/) for per-level and per-game-mode code.

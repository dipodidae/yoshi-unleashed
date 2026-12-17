#!/usr/bin/env bash
# Link the gitignored local state into a fresh linked git worktree (CORE-023), called by ./rf on every run.
# A linked worktree (git-dir != git-common-dir, e.g. .claude/worktrees/*) has no .venv, .tools, vendor or
# roms/<pack>.sfc. Each missing one that exists in the main checkout becomes a symlink to it (the ROM is
# linked, never copied: AGENTS.md) and is listed in the repo's info/exclude (`.venv/` in .gitignore does not
# match a symlink). Prints one notice line when it links something; silent and fast otherwise.
# Usage: worktree_links.sh <worktree root>
root="$1"
[ -n "$root" ] || exit 0

missing=()
for d in .venv .tools vendor; do
  [ -e "$root/$d" ] || [ -L "$root/$d" ] || missing+=("$d")
done
for p in "$root"/packs/*/; do
  [ -d "$p" ] || continue
  r="roms/$(basename "$p").sfc"
  [ -e "$root/$r" ] || [ -L "$root/$r" ] || missing+=("$r")
done
[ ${#missing[@]} -gt 0 ] || exit 0

git_dir="$(git -C "$root" rev-parse --absolute-git-dir 2>/dev/null)" || exit 0
common="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || exit 0
[ "$git_dir" != "$common" ] || exit 0          # the main checkout itself: nothing to link from
main="$(cd "$common/.." && pwd)"
[ "$main" != "$(cd "$root" && pwd)" ] || exit 0
exclude="$(git -C "$root" rev-parse --path-format=absolute --git-path info/exclude)"

linked=()
for m in "${missing[@]}"; do
  src="$main/$m"
  [ -e "$src" ] || continue
  mkdir -p "$(dirname "$root/$m")"
  ln -s "$src" "$root/$m" || continue
  linked+=("$m")
  mkdir -p "$(dirname "$exclude")"
  touch "$exclude"
  grep -qxF "/$m" "$exclude" || echo "/$m" >> "$exclude"
done
[ ${#linked[@]} -eq 0 ] || echo "rf: worktree: linked ${linked[*]} from $main (CORE-023)" >&2
exit 0

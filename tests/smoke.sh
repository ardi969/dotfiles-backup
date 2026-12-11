#!/usr/bin/env bash
# Smoke test dotfiles-backup — home + dest sementara, tanpa menyentuh $HOME asli.
set -uo pipefail

ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
BIN="$ROOT/dotfiles-backup"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

HOME_T="$TMP/home"
DEST="$TMP/backup"
mkdir -p "$HOME_T/.ssh" "$HOME_T/.config/fish" "$HOME_T/.config/kitty"
printf 'export EDITOR=vim\n' > "$HOME_T/.bashrc"
printf '[user]\n\tname = Test\n' > "$HOME_T/.gitconfig"
printf 'Host server\n  HostName example.com\n' > "$HOME_T/.ssh/config"
chmod 600 "$HOME_T/.ssh/config"
printf 'set -g fish_greeting\n' > "$HOME_T/.config/fish/config.fish"
printf 'font_size 12\n' > "$HOME_T/.config/kitty/kitty.conf"
printf 'PRIVATE KEY PALSU\n' > "$HOME_T/.ssh/id_ed25519"
printf 'SECRET=1\n' > "$HOME_T/.env"

PASS=0
FAIL=0
check() { # check <nama> <kondisi...>
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then
    PASS=$((PASS + 1)); printf 'ok   %s\n' "$name"
  else
    FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$name"
  fi
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
run() { "$BIN" --home "$HOME_T" --dest "$DEST" "$@"; }

# 1. backup default + include
OUT="$(run backup --include .config/kitty/kitty.conf 2>&1)"; RC=$?
check "backup exit 0"            test "$RC" -eq 0
check ".bashrc terbackup"        test -f "$DEST/files/.bashrc"
check ".ssh/config terbackup"    test -f "$DEST/files/.ssh/config"
check "mode .ssh/config 600"     test "$(stat -c '%a' "$DEST/files/.ssh/config")" = "600"
check "include terbackup"        test -f "$DEST/files/.config/kitty/kitty.conf"
check "private key TIDAK ikut"  test ! -e "$DEST/files/.ssh/id_ed25519"
check ".env TIDAK ikut"         test ! -e "$DEST/files/.env"
check "manifest ada"             test -f "$DEST/manifest.tsv"
check "repo git dibuat"          test -d "$DEST/.git"
check "commit pertama ada"       git -C "$DEST" rev-parse -q --verify HEAD
check "ringkasan menyebut salin" contains "$OUT" "disalin"

# 2. backup kedua tanpa perubahan: tidak ada commit baru
HEAD1="$(git -C "$DEST" rev-parse HEAD)"
OUT="$(run backup --include .config/kitty/kitty.conf 2>&1)"; RC=$?
check "backup ulang exit 0"      test "$RC" -eq 0
check "semua tidak berubah"      contains "$OUT" "0 disalin"
check "tidak ada commit baru"    test "$(git -C "$DEST" rev-parse HEAD)" = "$HEAD1"

# 3. penolakan file berbahaya + path di luar home
run backup --include .ssh/id_ed25519 >/dev/null 2>&1; RC=$?
check "include private key ditolak (exit 2)" test "$RC" -eq 2
run backup --include .env >/dev/null 2>&1; RC=$?
check "include .env ditolak (exit 2)"        test "$RC" -eq 2
run backup --include /etc/passwd >/dev/null 2>&1; RC=$?
check "include di luar home ditolak"         test "$RC" -eq 2
run backup --include .tidak-ada >/dev/null 2>&1; RC=$?
check "include hilang exit 2"                test "$RC" -eq 2

# 4. dry-run tidak mengubah apa pun
printf 'export EDITOR=nvim\n' > "$HOME_T/.bashrc"
OUT="$(run backup --dry-run 2>&1)"; RC=$?
check "dry-run exit 0"           test "$RC" -eq 0
check "dry-run tidak menyalin"   bash -c "grep -qx 'export EDITOR=vim' '$DEST/files/.bashrc'"
check "dry-run ditandai"         contains "$OUT" "dry-run"

# 5. status: changed terdeteksi, exit 1
OUT="$(run status 2>&1)"; RC=$?
check "status changed exit 1"    test "$RC" -eq 1
check "status .bashrc changed"   contains "$OUT" "changed"
OUT="$(run status --json 2>&1)"
check "status JSON valid"        python3 -c 'import json,sys; d=json.load(sys.stdin); assert any(e["path"]==".bashrc" and e["status"]=="changed" for e in d)' <<<"$OUT"

# 6. restore: tanpa --yes di non-tty ditolak; dengan --yes jalan + safety copy
run restore </dev/null >/dev/null 2>&1; RC=$?
check "restore non-tty tanpa --yes exit 2" test "$RC" -eq 2
OUT="$(run restore --yes 2>&1)"; RC=$?
check "restore exit 0"           test "$RC" -eq 0
check ".bashrc kembali ke versi backup" bash -c "grep -qx 'export EDITOR=vim' '$HOME_T/.bashrc'"
check "salinan pengaman dibuat"  bash -c "grep -rq 'export EDITOR=nvim' '$DEST/.restore-backups/'"
OUT="$(run status 2>&1)"; RC=$?
check "status bersih exit 0"     test "$RC" -eq 0

# 7. file hilang dari home: status missing-home, restore mengembalikan
rm "$HOME_T/.gitconfig"
OUT="$(run status 2>&1)"; RC=$?
check "missing-home exit 1"      test "$RC" -eq 1
check "missing-home terdeteksi"  contains "$OUT" "missing-home"
run restore --yes >/dev/null 2>&1
check ".gitconfig ter-restore"   test -f "$HOME_T/.gitconfig"

# 8. prune: entri yang sumbernya hilang dihapus dari backup
rm "$HOME_T/.config/kitty/kitty.conf"
run backup --prune >/dev/null 2>&1; RC=$?
check "prune exit 0"             test "$RC" -eq 0
check "file prune terhapus"      test ! -e "$DEST/files/.config/kitty/kitty.conf"
OUT="$(run list 2>&1)"
check "manifest tanpa kitty"     bash -c "! grep -q kitty <<<\"$OUT\""

# 9. file-list + json backup
printf '# komentar\n.config/fish/config.fish\n\n' > "$TMP/list.txt"
OUT="$(run backup --file-list "$TMP/list.txt" --json 2>&1)"; RC=$?
check "file-list+JSON exit 0"    test "$RC" -eq 0
check "JSON backup valid"        python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["dry_run"] is False and d["commit"]' <<<"$OUT"

# 10. manifest berbahaya (edit tangan) -> restore dibatalkan
cp "$DEST/manifest.tsv" "$TMP/manifest.bak"
printf '.ssh/id_ed25519\t600\tabc\t10\n' >> "$DEST/manifest.tsv"
run restore --yes >/dev/null 2>&1; RC=$?
check "manifest berbahaya ditolak" test "$RC" -eq 2
cp "$TMP/manifest.bak" "$DEST/manifest.tsv"

# 11. salah pakai
"$BIN" --ngawur >/dev/null 2>&1; RC=$?
check "opsi ngawur exit 2"       test "$RC" -eq 2
"$BIN" list --home "$HOME_T" --dest "$TMP/kosong" >/dev/null 2>&1; RC=$?
check "list tanpa manifest exit 2" test "$RC" -eq 2
OUT="$("$BIN" --help 2>&1)"; RC=$?
check "--help exit 0"            test "$RC" -eq 0
check "--help menyebut restore"  contains "$OUT" "restore"
OUT="$("$BIN" --version 2>&1)"
check "--version"                contains "$OUT" "dotfiles-backup"

printf '\n%d lolos, %d gagal\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]

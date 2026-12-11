# dotfiles-backup

Backup dotfiles penting (`~/.bashrc`, `~/.zshrc`, `~/.vimrc`,
`~/.tmux.conf`, `~/.gitconfig`, `~/.ssh/config`, config fish/starship/
nvim, dll) ke satu folder yang dijadikan repo git lokal — lalu restore
di mesin baru dengan satu perintah.

File disimpan apa adanya di `<dest>/files/<path relatif dari $HOME>`,
plus `manifest.tsv` berisi path, mode permission, SHA-256, dan ukuran
tiap file. Tiap backup yang mengubah sesuatu dibuatkan commit git,
jadi riwayat perubahan dotfiles-mu tercatat. Tool ini **tidak pernah
push** ke mana pun.

## Keamanan

- Private key SSH, `*.pem`/`*.key`/`*.p12`, `.env`, `.netrc`,
  `.git-credentials`, isi `.gnupg`/`.aws`/`.password-store` dan
  sejenisnya **ditolak** — termasuk kalau kamu minta lewat
  `--include` atau manifest hasil editan tangan.
- Dari `~/.ssh/` hanya `config` yang dibackup, bukan key-nya.
- Restore menyalin file yang akan tertimpa ke
  `<dest>/.restore-backups/<timestamp>/` dulu, dan minta konfirmasi
  (atau `--yes`).
- Kalau kamu push folder backup ke remote **publik**, periksa dulu
  isinya — `.gitconfig` kadang memuat token, dan `~/.ssh/config`
  memuat nama host servermu. Remote privat lebih aman.

## Install

```bash
git clone https://github.com/ardi969/dotfiles-backup.git
cd dotfiles-backup
chmod +x dotfiles-backup
# opsional: taruh di PATH
cp dotfiles-backup ~/.local/bin/
```

Butuh Bash 4.4+, `sha256sum` (atau `shasum`), dan git (opsional,
matikan dengan `--no-git`).

## Pakai

```bash
# Backup ke ~/dotfiles-backup (default)
dotfiles-backup

# Folder tujuan lain + file tambahan
dotfiles-backup backup --dest ~/backup/dotfiles \
    --include .config/alacritty/alacritty.toml \
    --include .config/kitty/kitty.conf

# Daftar file tambahan dari file (satu path relatif per baris)
dotfiles-backup backup --file-list ~/.config/dotfiles-backup/list.txt

# Lihat rencana tanpa mengubah apa pun
dotfiles-backup backup --dry-run

# Apa saja isi backup, dan apakah masih sama dengan home saat ini?
dotfiles-backup list
dotfiles-backup status          # exit 1 kalau ada yang berubah/hilang
dotfiles-backup status --json

# Di mesin baru: clone folder backup-mu, lalu
dotfiles-backup restore --dest ~/dotfiles-backup --dry-run
dotfiles-backup restore --dest ~/dotfiles-backup

# Hapus dari backup file yang sudah tidak ada di home
dotfiles-backup backup --prune
```

Contoh output:

```
  backup  .bashrc
  sama    .gitconfig
  backup  .ssh/config
Backup ke /home/kamu/dotfiles-backup: 2 disalin, 1 tidak berubah, 12 dilewati (commit 9f31c2a)
```

Exit code: `0` OK · `1` ada perbedaan (khusus `status`) · `2` salah
pakai / error — enak buat cron pengingat "dotfiles berubah, backup
lagi" lewat `dotfiles-backup status || notify-send ...`.

## Catatan

- File yang di-symlink dibackup isinya (bukan link-nya); restore
  menghasilkan file biasa dengan mode permission yang sama.
- Entri lama di manifest dipertahankan walau file sumbernya hilang,
  sampai kamu jalanin `--prune`.
- `--home DIR` membackup/me-restore home lain (berguna buat testing
  atau backup user lain yang bisa kamu baca).

## Test

```bash
bash tests/smoke.sh
```

Smoke test membuat home + folder backup sementara: backup default +
`--include`, penolakan private key/`.env`, dry-run tidak mengubah
apa pun, commit git kedua hanya saat ada perubahan, `list`/`status`
(ok/changed/missing), restore dengan salinan pengaman, `--prune`,
JSON valid, dan exit code 0/1/2.

## Lisensi

MIT — lihat [LICENSE](LICENSE).

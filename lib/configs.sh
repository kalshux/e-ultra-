#!/usr/bin/env bash
# e-ultra/lib/configs.sh: change config files without breaking them
#
# Every change goes the same way: back the file up, write the new version,
# check it with the tool that understands it, and put the backup back if
# the check says it's broken. Backups live in E_BACKUP_DIR, newest last in
# its index (epoch, file, backup; "-" means the file didn't exist before).

E_BACKUP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/e-ultra/backups"

_cfg_have() { command -v "$1" >/dev/null 2>&1; }

# the file for a config name e knows, or the path itself
_cfg_path() {
  local n="${1,,}" c="${XDG_CONFIG_HOME:-$HOME/.config}"
  case "$1" in
    */*) printf '%s\n' "$1"; return 0 ;;
    \~*) printf '%s\n' "${HOME}${1#\~}"; return 0 ;;
  esac
  case "$n" in
    bash|bashrc)         echo "$HOME/.bashrc" ;;
    zsh|zshrc)           echo "$HOME/.zshrc" ;;
    fish)                echo "$c/fish/config.fish" ;;
    sway)                echo "$c/sway/config" ;;
    hyprland|hypr)       echo "$c/hypr/hyprland.conf" ;;
    i3)                  echo "$c/i3/config" ;;
    kitty)               echo "$c/kitty/kitty.conf" ;;
    alacritty)           echo "$c/alacritty/alacritty.toml" ;;
    foot)                echo "$c/foot/foot.ini" ;;
    waybar)              echo "$c/waybar/config.jsonc" ;;
    git)                 echo "$HOME/.gitconfig" ;;
    ssh)                 echo "$HOME/.ssh/config" ;;
    nvim|neovim)         echo "$c/nvim/init.lua" ;;
    pacman)              echo "/etc/pacman.conf" ;;
    makepkg)             echo "/etc/makepkg.conf" ;;
    mkinitcpio)          echo "/etc/mkinitcpio.conf" ;;
    fstab)               echo "/etc/fstab" ;;
    hosts)               echo "/etc/hosts" ;;
    hostname)            echo "/etc/hostname" ;;
    grub)                echo "/etc/default/grub" ;;
    sudo|sudoers)        echo "/etc/sudoers" ;;
    sshd)                echo "/etc/ssh/sshd_config" ;;
    nixos|nix)           echo "${E_NIXOS_CONFIG:-/etc/nixos/configuration.nix}" ;;
    dnf)                 echo "/etc/dnf/dnf.conf" ;;
    apt)                 [[ -f /etc/apt/sources.list.d/ubuntu.sources ]] && echo "/etc/apt/sources.list.d/ubuntu.sources" || echo "/etc/apt/sources.list" ;;
    environment)         echo "/etc/environment" ;;
    locale)              echo "/etc/locale.conf" ;;
    *)                   return 1 ;;
  esac
}

# copy FILE into the backups folder and list it; prints the backup path
_cfg_backup() {
  local f="$1" b name
  mkdir -p "$E_BACKUP_DIR" || return 1
  if [[ -e "$f" ]]; then
    name="${f#/}"; name="${name//\//_}"
    b="$E_BACKUP_DIR/${name}.$(date +%s).$$.$RANDOM"
    # shellcheck disable=SC2024  # read as root if needed, but the backup is written as you
    { cat -- "$f" > "$b"; } 2>/dev/null || sudo cat -- "$f" > "$b" || { rm -f "$b"; return 1; }
    chmod 600 "$b"
  else
    b="-"
  fi
  printf '%s\t%s\t%s\n' "$(date +%s)" "$f" "$b" >> "$E_BACKUP_DIR/index"
  printf '%s\n' "$b"
}

# 0 = looks fine, 1 = broken (says why), 2 = no tool to check it with
_cfg_check() {
  local f="$1" out rc=0 s=""
  [[ -r "$f" ]] || s="sudo"
  case "$f" in
    *.nix)            _cfg_have nix-instantiate || return 2; out=$($s nix-instantiate --parse "$f" 2>&1 >/dev/null) || rc=1 ;;
    *sudoers*)        _cfg_have visudo || return 2; out=$(sudo visudo -cf "$f" 2>&1) || rc=1 ;;
    *sshd_config)     _cfg_have sshd || return 2; out=$(sudo sshd -t -f "$f" 2>&1) || rc=1 ;;
    *fstab)           _cfg_have findmnt || return 2; out=$(findmnt --verify --tab-file "$f" 2>&1) || rc=1 ;;
    *pacman.conf)     _cfg_have pacman-conf || return 2; out=$(pacman-conf --config "$f" 2>&1 >/dev/null) || rc=1 ;;
    *.json)           if _cfg_have python3; then out=$($s python3 -m json.tool "$f" 2>&1 >/dev/null) || rc=1
                      elif _cfg_have jq; then out=$($s jq . "$f" 2>&1 >/dev/null) || rc=1
                      else return 2; fi ;;
    *.toml)           _cfg_have python3 || return 2
                      out=$($s python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$f" 2>&1) || rc=1
                      [[ "$out" == *"No module named"* ]] && return 2 ;;
    */sway/config)    _cfg_have sway || return 2; out=$(sway -C -c "$f" 2>&1) || rc=1 ;;
    */i3/config)      _cfg_have i3 || return 2; out=$(i3 -C -c "$f" 2>&1) || rc=1 ;;
    *.sh|*/.bashrc|*/.bash_profile|*/.profile|/etc/default/grub)
                      out=$($s bash -n "$f" 2>&1) || rc=1 ;;
    */.zshrc|*.zsh)   _cfg_have zsh || return 2; out=$($s zsh -n "$f" 2>&1) || rc=1 ;;
    *.fish)           _cfg_have fish || return 2; out=$($s fish -n "$f" 2>&1) || rc=1 ;;
    *)                return 2 ;;
  esac
  (( rc == 1 )) && printf '%s\n' "$out" | head -5
  return "$rc"
}

# write the contents of FROM into FILE, as root when FILE isn't ours
_cfg_put() {
  local f="$1" from="$2"
  if [[ -w "$f" ]] || { [[ ! -e "$f" ]] && [[ -w "$(dirname "$f")" ]]; }; then
    cat -- "$from" > "$f"
  else
    sudo tee -- "$f" < "$from" > /dev/null
  fi
}

_cfg_put_back() {
  local f="$1" b="$2"
  if [[ "$b" == "-" ]]; then
    rm -f -- "$f" 2>/dev/null || sudo rm -f -- "$f"
  else
    _cfg_put "$f" "$b"
  fi
}

_cfg_drop_last() {
  local -a lines
  mapfile -t lines < "$E_BACKUP_DIR/index"
  (( ${#lines[@]} )) || return 0
  unset 'lines[-1]'
  if (( ${#lines[@]} )); then printf '%s\n' "${lines[@]}" > "$E_BACKUP_DIR/index"; else : > "$E_BACKUP_DIR/index"; fi
}

# replace FILE with NEWFILE: backup, write, check, put back if broken
_cfg_write() {
  local f="$1" new="$2" b rc
  b=$(_cfg_backup "$f") || { _t "Couldn't back up %s, so nothing was changed." "$f"; echo; return 1; }
  _cfg_put "$f" "$new" || { _cfg_drop_last; _t "Couldn't write %s." "$f"; echo; return 1; }
  _cfg_check "$f"; rc=$?
  case "$rc" in
    0) return 0 ;;
    1) _cfg_put_back "$f" "$b"; _cfg_drop_last
       [[ "$b" != "-" ]] && rm -f -- "$b"
       _t 'That change would break %s, so e put it back.' "$f"; echo
       return 1 ;;
    *) _t "Couldn't check %s, but there's a backup: %s" "$f" "$b"; echo
       return 0 ;;
  esac
}

# undo: put back the newest backup (of FILE, or of whatever changed last)
_cfg_restore_last() {
  local want="${1:-}" ts f b i
  local -a lines=()
  [[ -s "$E_BACKUP_DIR/index" ]] && mapfile -t lines < "$E_BACKUP_DIR/index"
  for (( i = ${#lines[@]} - 1; i >= 0; i-- )); do
    IFS=$'\t' read -r ts f b <<< "${lines[i]}"
    [[ -z "$want" || "$f" == "$want" ]] && break
  done
  if (( i < 0 )); then
    if [[ -n "$want" ]]; then _t 'No backups of %s yet.' "$want"; else _t 'No backups yet.'; fi
    echo; return 1
  fi
  _cfg_put_back "$f" "$b" || return 1
  unset 'lines[i]'
  if (( ${#lines[@]} )); then printf '%s\n' "${lines[@]}" > "$E_BACKUP_DIR/index"; else : > "$E_BACKUP_DIR/index"; fi
  _t 'Put back %s from %s.' "$f" "$(date -d "@$ts" '+%F %H:%M' 2>/dev/null || echo "$ts")"; echo
}

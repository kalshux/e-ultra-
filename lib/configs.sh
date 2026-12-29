#!/usr/bin/env bash
# e-ultra/lib/configs.sh: change config files without breaking them
#
# Every change goes the same way: back the file up, write the new version,
# check it with the tool that understands it, and put the backup back if
# the check says it's broken. Backups live in E_BACKUP_DIR, newest last in
# its index (epoch, file, backup; "-" means the file didn't exist before).

E_BACKUP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/e-ultra/backups"

# true when two files are the same; uses sha256sum where cmp (diffutils) isn't installed
_cfg_same() {
  [[ -f "$1" && -f "$2" ]] || return 1
  if command -v cmp &>/dev/null; then cmp -s "$1" "$2"; return; fi
  [[ "$(sha256sum < "$1")" == "$(sha256sum < "$2")" ]]
}

_cfg_have() { command -v "$1" >/dev/null 2>&1; }

# _cfg_changes OLD NEW NAME: the lines that changed, - before and + after.
# Where diff (diffutils) isn't installed: the lines that went, then the new ones
_cfg_changes() {
  if _cfg_have diff; then diff -u --label "$3" --label "$3" "$1" "$2" | tail -n +3; return 0; fi
  awk 'NR == FNR { now[$0]; next } !($0 in now) { print "-" $0 }' "$2" "$1"
  awk 'NR == FNR { was[$0]; next } !($0 in was) { print "+" $0 }' "$1" "$2"
}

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
    hyprlock)            echo "$c/hypr/hyprlock.conf" ;;
    hypridle)            echo "$c/hypr/hypridle.conf" ;;
    hyprpaper)           echo "$c/hypr/hyprpaper.conf" ;;
    wofi)                echo "$c/wofi/config" ;;
    rofi)                echo "$c/rofi/config.rasi" ;;
    mako)                echo "$c/mako/config" ;;
    dunst)               echo "$c/dunst/dunstrc" ;;
    i3)                  echo "$c/i3/config" ;;
    kitty)               echo "$c/kitty/kitty.conf" ;;
    alacritty)           echo "$c/alacritty/alacritty.toml" ;;
    foot)                echo "$c/foot/foot.ini" ;;
    waybar)              echo "$c/waybar/config.jsonc" ;;
    git|gitconfig)       echo "$HOME/.gitconfig" ;;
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
    apt)                 _cfg_apt_sources ;;
    environment)         echo "/etc/environment" ;;
    locale)              echo "/etc/locale.conf" ;;
    *)                   return 1 ;;
  esac
}

# where apt keeps its list of package sources: by the name this system gives
# it (Ubuntu, Debian 13, Pop!_OS, Mint), else sources.list when it has lines in
# it, else the first list in sources.list.d
_cfg_apt_sources() {
  local - a="${E_APT_ETC:-/etc/apt}" f; set +f   # e matches with globbing off
  for f in ubuntu.sources debian.sources system.sources official-package-repositories.list; do
    [[ -f "$a/sources.list.d/$f" ]] && { echo "$a/sources.list.d/$f"; return 0; }
  done
  if grep -qE '^[[:space:]]*deb' "$a/sources.list" 2>/dev/null; then echo "$a/sources.list"; return 0; fi
  for f in "$a"/sources.list.d/*.sources "$a"/sources.list.d/*.list; do
    [[ -f "$f" ]] && { echo "$f"; return 0; }
  done
  echo "$a/sources.list"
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

# open FILE in your editor (sudoedit for system files), then check it
_cfg_edit() {
  local f="$1" b ed="${VISUAL:-${EDITOR:-}}" rc
  if [[ -z "$ed" ]]; then
    for ed in nano vim vi ""; do [[ -n "$ed" ]] && _cfg_have "$ed" && break; done
  fi
  [[ -n "$ed" ]] || { _t 'No text editor found. Get one with: e install nano'; echo; return 1; }
  b=$(_cfg_backup "$f") || { _t "Couldn't back up %s, so nothing was changed." "$f"; echo; return 1; }
  [[ -e "$f" ]] || mkdir -p "$(dirname "$f")" 2>/dev/null || true
  if [[ -w "$f" ]] || { [[ ! -e "$f" ]] && [[ -w "$(dirname "$f")" ]]; }; then
    $ed "$f"
  else
    SUDO_EDITOR="$ed" sudoedit "$f"
  fi
  if [[ "$b" != "-" ]] && _cfg_same "$f" "$b"; then
    _cfg_drop_last; rm -f -- "$b"; _t 'No changes.'; echo; return 0
  fi
  _cfg_check "$f"; rc=$?
  if (( rc == 1 )); then
    printf '   %s %s ' "$(_t 'That breaks %s. Undo your change?' "$f")" "$(_t '[Y/n]')"
    local REPLY; _tty_read REPLY y
    if _is_yes "$REPLY"; then
      _cfg_put_back "$f" "$b"; _cfg_drop_last; [[ "$b" != "-" ]] && rm -f -- "$b"
      _t 'Put it back. Nothing was changed.'; echo
      return 1
    fi
  elif (( rc == 2 )); then
    _t "Couldn't check %s, but there's a backup: %s" "$f" "$b"; echo
  fi
}

# change one setting: KEY = VALUE, KEY=VALUE, KEY VALUE, or a bare flag
_cfg_set() {
  local f="$1" k="$2" v="$3" i hit=-1 kre re new old sep="" ind="" sections=false pass
  local -a L=()
  if [[ -r "$f" ]]; then mapfile -t L < "$f"
  elif [[ -e "$f" ]]; then mapfile -t L < <(sudo cat -- "$f")
  fi
  kre=$(printf '%s' "$k" | sed 's/[][\.*^$(){}?+|/]/\\&/g')
  # a real line wins over a commented-out example
  for pass in live commented; do
    for i in "${!L[@]}"; do
      [[ "${L[i]}" =~ ^[[:space:]]*\[ ]] && sections=true
      if [[ $pass == live ]]; then re="^([[:space:]]*)${kre}([[:space:]]*=[[:space:]]*|[[:space:]]+|$)"
      else re="^([[:space:]]*)[#;]+[[:space:]]*${kre}([[:space:]]*=[[:space:]]*|[[:space:]]+|$)"; fi
      if [[ "${L[i]}" =~ $re ]]; then hit=$i; ind="${BASH_REMATCH[1]}"; sep="${BASH_REMATCH[2]}"; break 2; fi
    done
  done
  if (( hit >= 0 )) && [[ -z "$sep" ]]; then
    # a bare flag like pacman's Color: yes turns it on, no turns it off
    case "${v,,}" in
      yes|true|on|1)  new="${ind}${k}" ;;
      no|false|off|0) new="${ind}#${k}" ;;
      *)              new="${ind}${k} = ${v}" ;;
    esac
    L[hit]="$new"
  elif (( hit >= 0 )); then
    [[ "$sep" == "=" && "$v" == *" "* && "$v" != \"*\" ]] && v="\"$v\""
    L[hit]="${ind}${k}${sep}${v}"
  else
    if $sections; then
      _t "Couldn't find %s in %s, and e won't guess which section it goes in. Change it with: e edit %s" "$k" "$f" "$f"; echo
      return 1
    fi
    sep=" = "
    for i in "${!L[@]}"; do
      if [[ "${L[i]}" =~ ^[A-Za-z_][A-Za-z0-9_.-]*([[:space:]]*=[[:space:]]*) ]]; then sep="${BASH_REMATCH[1]}"; break; fi
    done
    [[ "$sep" == "=" && "$v" == *" "* && "$v" != \"*\" ]] && v="\"$v\""
    L+=("${k}${sep}${v}")
  fi
  old=$(mktemp) new=$(mktemp)
  if (( ${#L[@]} )); then printf '%s\n' "${L[@]}" > "$new"; else : > "$new"; fi
  # shellcheck disable=SC2024  # read as root if needed, keep the copy as you
  if [[ -r "$f" ]]; then cat -- "$f" > "$old"; elif [[ -e "$f" ]]; then sudo cat -- "$f" > "$old"; fi
  if _cfg_write "$f" "$new"; then
    _cfg_changes "$old" "$new" "$f"
    rm -f -- "$old" "$new"
  else
    rm -f -- "$old" "$new"; return 1
  fi
}

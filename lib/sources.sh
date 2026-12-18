#!/usr/bin/env bash
# e-ultra/lib/sources.sh: install from the AUR, Flathub, or another distro
#
#   e install spotify from aur      the AUR (Arch only), through paru or yay
#   e install vlc from flathub      Flathub, just for you (no sudo)
#   e install htop from ubuntu      a distrobox called e-ubuntu, added to your menu

declare -A E_BOX_IMAGE=(
  [ubuntu]=docker.io/library/ubuntu:latest
  [debian]=docker.io/library/debian:stable
  [fedora]=registry.fedoraproject.org/fedora:latest
  [opensuse]=registry.opensuse.org/opensuse/tumbleweed:latest
  [alpine]=docker.io/library/alpine:latest
  [void]=ghcr.io/void-linux/void-glibc-full:latest
  [arch]=docker.io/library/archlinux:latest
)

_src_pretty() {
  case "$1" in
    ubuntu) echo Ubuntu ;; debian) echo Debian ;; fedora) echo Fedora ;; opensuse) echo openSUSE ;;
    alpine) echo Alpine ;; void) echo "Void Linux" ;; arch) echo "Arch Linux" ;; *) echo "$1" ;;
  esac
}

_src_install() { _src_do install "$@"; }
_src_remove()  { _src_do remove "$@"; }

_src_do() {
  local act="$1" src="${2,,}" name="$3"
  case "$src" in
    flathub|flatpak) _src_flatpak "$act" "$name" ;;
    aur)             _src_aur "$act" "$name" ;;
    *)               _src_box "$act" "$src" "$name" ;;
  esac
}

# the Flathub ID for a typed app name, from the name table (fails if there isn't one)
_src_flatpak_id() {
  local want="${1,,}" line
  local -a f
  while IFS= read -r line; do
    [[ -n "$line" && ",${line%%|*}," == *",$want,"* ]] || continue
    IFS='|' read -ra f <<< "$line"
    [[ "${f[5]:--}" == - || "${f[5]}" == @* ]] && return 1
    echo "${f[5]}"; return 0
  done <<< "${E_PKG_TABLE:-}"
  return 1
}

_src_on_nixos() { declare -f _nixos_is &>/dev/null && _nixos_is; }

# ── Flathub ──────────────────────────────────────────────────────────────────
_src_need_flatpak() {
  command -v flatpak &>/dev/null && return 0
  _t 'Installing Flatpak first...'; echo
  if _src_on_nixos; then _nixos_enable services.flatpak.enable true || return 1
  else eval "$(_pkg install flatpak)" || return 1
  fi
  hash -r
  command -v flatpak &>/dev/null || { _t "Flatpak didn't install."; echo; return 1; }
  _src_new_flatpak=1
}

_src_flatpak() {
  local act="$1" id="$2" _src_new_flatpak=0
  if [[ "$act" == remove ]]; then
    command -v flatpak &>/dev/null || { _t "%s isn't installed from Flathub." "$id"; echo; return 1; }
    flatpak uninstall --user -y "$id"
    return
  fi
  _src_need_flatpak || return 1
  flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo || return 1
  flatpak install --user -y flathub "$id" || return 1
  if (( _src_new_flatpak )); then _t "If %s isn't in your app menu yet, log out and back in once." "$id"; echo; fi
}

# ── AUR ──────────────────────────────────────────────────────────────────────
_src_aur_helper() {
  local h
  for h in paru yay; do command -v "$h" &>/dev/null && { echo "$h"; return 0; }; done
  return 1
}

# yay isn't in the Arch repos, so build yay-bin from the AUR once (or paru-bin,
# the other helper, if yay can't be built)
_src_get_yay() {
  local REPLY d p
  printf '   %s %s ' "$(_t 'Installing from the AUR needs a helper called yay. Install yay now?')" "$(_t '[y/N]')"
  _tty_read REPLY n
  _is_yes "$REPLY" || { _t 'Cancelled. Nothing was changed.'; echo; return 1; }
  sudo pacman -S --needed --noconfirm git base-devel || return 1
  for p in yay-bin paru-bin; do
    d=$(mktemp -d) || return 1
    if git clone --depth 1 "https://aur.archlinux.org/$p.git" "$d/$p" && (cd "$d/$p" && makepkg -si --noconfirm); then
      rm -rf "$d"; return 0
    fi
    rm -rf "$d"
  done
  return 1
}

_src_aur() {
  local act="$1" name="$2" h
  if [[ "${E_PKG_MGR:-}" != pacman ]]; then
    _t 'The AUR is only for Arch-based systems. Try: e install %s from flathub' "$name"; echo
    return 1
  fi
  if [[ "$act" == remove ]]; then sudo pacman -Rns --noconfirm "$name"; return; fi
  _t 'AUR packages are made by users, not checked by Arch.'; echo
  if (( EUID == 0 )); then
    _t "AUR packages can't be built as root. Run e as your normal user."; echo
    return 1
  fi
  h=$(_src_aur_helper) || { _src_get_yay || return 1; h=$(_src_aur_helper) || h=yay; }
  "$h" -S --needed "$name"
}

# ── other distros, through distrobox ─────────────────────────────────────────
_src_box_cmd() {
  local n; n=$(printf '%q' "$3")
  case "$1:$2" in
    ubuntu:install|debian:install) echo "sudo apt-get update && sudo apt-get install -y $n" ;;
    ubuntu:remove|debian:remove)   echo "sudo apt-get remove -y $n" ;;
    fedora:install)   echo "sudo dnf install -y $n" ;;
    fedora:remove)    echo "sudo dnf remove -y $n" ;;
    opensuse:install) echo "sudo zypper --non-interactive install $n" ;;
    opensuse:remove)  echo "sudo zypper --non-interactive remove $n" ;;
    alpine:install)   echo "sudo apk update && sudo apk add $n" ;;
    alpine:remove)    echo "sudo apk del $n" ;;
    void:install)     echo "sudo xbps-install -Sy $n" ;;
    void:remove)      echo "sudo xbps-remove -Ry $n" ;;
    # the signing keys first, so a box left alone for months still updates
    arch:install)     echo "sudo pacman -Sy --needed --noconfirm archlinux-keyring && sudo pacman -Su --needed --noconfirm $n" ;;
    arch:remove)      echo "sudo pacman -Rns --noconfirm $n" ;;
  esac
}

# NixOS: podman and distrobox go in configuration.nix, in one rebuild
_src_nixos_boxes() {
  local f t
  f=$(_nixos_file); t=$(_nixos_copy) || return 1
  if ! { _nixos_set "$t" virtualisation.podman.enable true && _nixos_add_pkgs "$t" distrobox; }; then
    rm -f "$t"; return 1
  fi
  if _cfg_same "$t" "$f"; then rm -f "$t"; return 0; fi
  _cfg_write "$f" "$t" || { rm -f "$t"; return 1; }
  rm -f "$t"
  _nixos_apply
}

_src_need_boxes() {
  if command -v distrobox &>/dev/null && { command -v podman &>/dev/null || command -v docker &>/dev/null; }; then
    return 0
  fi
  _t 'Installing distrobox and podman first...'; echo
  if _src_on_nixos; then _src_nixos_boxes || return 1
  else
    local want=distrobox
    command -v podman &>/dev/null || command -v docker &>/dev/null || want="podman distrobox"
    eval "$(_pkg install "$want")" || return 1
  fi
  hash -r
  command -v distrobox &>/dev/null || { _t "distrobox didn't install. See https://distrobox.it"; echo; return 1; }
}

_src_box_has() {
  distrobox list --no-color 2>/dev/null | awk -F'|' 'NR > 1 { gsub(/ /, "", $2); print $2 }' | grep -qx "$1"
}

_src_box() {
  local act="$1" src="$2" name="$3" box="e-$2" img q
  img="${E_BOX_IMAGE[$src]:-}"
  if [[ -z "$img" ]]; then
    _t "e doesn't know %s. It knows: %s" "$src" "aur flathub $(printf '%s\n' "${!E_BOX_IMAGE[@]}" | sort | tr '\n' ' ')"; echo
    return 1
  fi
  q=$(printf '%q' "$name")
  if [[ "$act" == remove ]]; then
    if ! command -v distrobox &>/dev/null || ! _src_box_has "$box"; then
      _t "There's no %s box, so %s wasn't installed from %s." "$src" "$name" "$src"; echo
      return 1
    fi
    distrobox enter "$box" -- distrobox-export --app "$name" --delete >/dev/null 2>&1
    distrobox enter "$box" -- sh -c "distrobox-export --bin \"\$(command -v $q)\" --export-path \"\$HOME/.local/bin\" --delete" >/dev/null 2>&1
    distrobox enter "$box" -- sh -c "$(_src_box_cmd "$src" remove "$name")"
    return
  fi
  _src_need_boxes || return 1
  if ! _src_box_has "$box"; then
    _t 'Making a %s box called %s. The first time downloads %s, so it takes a while...' "$src" "$box" "$src"; echo
    distrobox create --yes -n "$box" -i "$img" || return 1
  fi
  distrobox enter "$box" -- sh -c "$(_src_box_cmd "$src" install "$name")" || return 1
  if distrobox enter "$box" -- distrobox-export --app "$name" >/dev/null 2>&1; then
    _t '%s is in your app menu. It runs inside the %s box.' "$name" "$src"; echo
  elif distrobox enter "$box" -- sh -c "distrobox-export --bin \"\$(command -v $q)\" --export-path \"\$HOME/.local/bin\"" >/dev/null 2>&1; then
    _t 'Run it with: %s (it runs inside the %s box)' "$name" "$src"; echo
  else
    _t 'Installed in the %s box. Get in with: distrobox enter %s' "$src" "$box"; echo
  fi
}

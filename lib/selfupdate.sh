#!/usr/bin/env bash
# e-ultra/lib/selfupdate.sh: e update yourself
#
# e checks the newest release on GitHub and updates the same way it was
# installed: git pull for a checkout, the release package for pacman, dpkg and
# rpm installs, and the release tarball for install.sh copies. A copy is
# swapped in with mv, so the running e never reads half a new file.

E_UPDATE_REPO="${E_UPDATE_REPO:-kalshux/e-ultra-}"
E_UPDATE_API="${E_UPDATE_API:-https://api.github.com/repos/$E_UPDATE_REPO/releases/latest}"
E_UPDATE_PAGE="${E_UPDATE_PAGE:-https://github.com/$E_UPDATE_REPO/releases/latest}"
E_UPDATE_DL="${E_UPDATE_DL:-https://github.com/$E_UPDATE_REPO/releases/download}"
E_UPDATE_TARBALL="${E_UPDATE_TARBALL:-https://github.com/$E_UPDATE_REPO/archive/refs/tags/v%s.tar.gz}"

# the folder that holds e and lib/
_e_dir() { dirname "$_E_LIB_DIR"; }

# run as root: directly when we are root, else through sudo, doas or run0
# (lib/distro.sh has the same, this is for when this file is used alone)
declare -f _e_sudo &>/dev/null || _e_sudo() {
  if (( EUID == 0 )); then "$@"
  elif type -P sudo &>/dev/null; then sudo "$@"
  elif type -P doas &>/dev/null; then doas "$@"
  elif type -P run0 &>/dev/null; then run0 "$@"
  else "$@"; fi
}

# print URL, or save it to FILE
_e_fetch() {
  local url="$1" out="${2:-}" t="${E_FETCH_TIMEOUT:-10}"
  if command -v curl &>/dev/null; then
    if [[ -n "$out" ]]; then curl -fsSL --connect-timeout "$t" -o "$out" "$url"
    else curl -fsSL --connect-timeout "$t" --max-time "${E_FETCH_MAX:-$(( t * 2 ))}" "$url"
    fi
  elif command -v wget &>/dev/null; then
    if [[ -n "$out" ]]; then wget -q --timeout="$t" -O "$out" "$url"
    else wget -q --timeout="$t" -O- "$url"
    fi
  else
    return 1
  fi
}

# the newest release, without the v (fails when offline): GitHub's API, or
# where its releases page sends you when the API says no (it answers 60
# questions an hour for each address)
_e_latest_version() {
  local j v="" u=""
  if j=$(_e_fetch "$E_UPDATE_API" 2>/dev/null); then
    v=$(printf '%s' "$j" | grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1)
    v="${v%\"}"; v="${v##*\"}"
  fi
  if [[ -z "$v" ]] && command -v curl &>/dev/null; then
    u=$(curl -fsSIL -o /dev/null -w '%{url_effective}' --connect-timeout "${E_FETCH_TIMEOUT:-10}" --max-time 30 "$E_UPDATE_PAGE" 2>/dev/null) || u=""
  elif [[ -z "$v" ]] && command -v wget &>/dev/null; then
    # wget names each place it's sent on; the last one is the release
    u=$(wget -S --spider --tries=1 --timeout="${E_FETCH_TIMEOUT:-10}" "$E_UPDATE_PAGE" 2>&1 | grep -i '^[[:space:]]*location:' | tail -1) || u=""
    u="${u#*[Ll]ocation:}"; u="${u//$'\r'/}"; read -r u _ <<< "$u"
  fi
  [[ "$u" == */releases/tag/* ]] && v="${u##*/releases/tag/}"
  v="${v#v}"
  [[ "$v" =~ ^[0-9][0-9A-Za-z.+~-]*$ ]] || return 1
  echo "$v"
}

# is version $1 newer than $2?
_e_newer() {
  [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" == "$1" ]]
}

# how this copy got here: git, pacman, dpkg, rpm or copy
_e_install_kind() {
  local d f
  d=$(_e_dir); f="$d/e"
  if [[ "$d" == /nix/store/* ]]; then echo nix
  elif [[ -d "$d/.git" ]]; then echo git
  elif command -v pacman &>/dev/null && pacman -Qoq "$f" &>/dev/null; then echo pacman
  elif command -v dpkg &>/dev/null && dpkg -S "$f" &>/dev/null; then echo dpkg
  elif command -v rpm &>/dev/null && rpm -qf "$f" &>/dev/null; then echo rpm
  else echo copy
  fi
}

# download the release tarball and swap it in for the folder e runs from
_e_update_copy() {
  local v="$1" d="$2" tmp src x s=""
  tmp=$(mktemp -d) || return 1
  if ! _e_fetch "$(printf "$E_UPDATE_TARBALL" "$v")" "$tmp/e.tar.gz" || ! tar -xzf "$tmp/e.tar.gz" -C "$tmp" 2>/dev/null; then
    _t "Couldn't download e ultra %s." "$v"; echo
    rm -rf "$tmp"; return 1
  fi
  for src in "$tmp"/*/; do [[ -f "$src/e" && -d "$src/lib" ]] && break; done
  if [[ ! -f "$src/e" || ! -d "$src/lib" ]]; then
    _t "The e ultra %s download doesn't look right, so nothing was changed." "$v"; echo
    rm -rf "$tmp"; return 1
  fi
  [[ -w "$(dirname "$d")" ]] || s=_e_sudo
  $s rm -rf "$d.new" "$d.old"
  if ! { $s mkdir -p "$d.new" && $s cp -R "$src/lib" "$d.new/lib" && $s cp "$src/e" "$d.new/e"; }; then
    $s rm -rf "$d.new"; rm -rf "$tmp"; return 1
  fi
  [[ -f "$src/hooks.example.sh" ]] && $s cp "$src/hooks.example.sh" "$d.new/"
  # keep anything else that lives next to e (your plugins, for example)
  for x in "$d"/* "$d"/.[!.]*; do
    [[ -e "$x" ]] || continue
    case "${x##*/}" in e|lib|hooks.example.sh) continue ;; esac
    $s cp -R "$x" "$d.new/"
  done
  $s chmod -R a+rX "$d.new"; $s chmod 755 "$d.new/e"
  if ! $s mv "$d" "$d.old"; then $s rm -rf "$d.new"; rm -rf "$tmp"; return 1; fi
  if ! $s mv "$d.new" "$d"; then $s mv "$d.old" "$d"; rm -rf "$tmp"; return 1; fi
  $s rm -rf "$d.old"
  rm -rf "$tmp"
}

# fetch a release package into a temp folder and print its path
_e_update_pkgfile() {
  local name="$1" tmp
  tmp=$(mktemp -d) || return 1
  chmod 755 "$tmp"
  if ! _e_fetch "$E_UPDATE_DL/v$2/$name" "$tmp/$name"; then
    _t "Couldn't download %s." "$name" >&2; echo >&2
    rm -rf "$tmp"; return 1
  fi
  chmod 644 "$tmp/$name"
  echo "$tmp/$name"
}

# e update yourself; with "check", only say whether there's a new version
_e_self_update() {
  local mode="${1:-}" latest kind d f
  if ! command -v curl &>/dev/null && ! command -v wget &>/dev/null; then
    _t 'Checking for updates needs curl or wget. Get one with: e install curl'; echo
    return 1
  fi
  if ! latest=$(_e_latest_version); then
    _t "Can't reach GitHub to check for updates. Are you online?"; echo
    return 1
  fi
  if ! _e_newer "$latest" "$VERSION"; then
    _t 'e ultra %s is up to date.' "$VERSION"; echo
    return 0
  fi
  if [[ "$mode" == check ]]; then
    _t 'e ultra %s is out (you have %s). Update with: e update yourself' "$latest" "$VERSION"; echo
    return 0
  fi
  kind=$(_e_install_kind); d=$(_e_dir)
  # Fedora Atomic, openSUSE Aeon: a package that's part of the system can't be
  # swapped for a newer file; the install.sh copy in your home folder can
  if [[ "$kind" == rpm && -n "${E_PKG_ATOMIC:-}" ]]; then
    f="sudo rpm-ostree uninstall e-ultra"
    [[ "$E_PKG_ATOMIC" == transactional-update ]] && f="sudo transactional-update --continue -n pkg remove e-ultra"
    _t "e ultra %s is out. This system can't update a copy that's part of it. Take this one out with %s, restart, then install e ultra with install.sh (see the README): that copy updates itself." "$latest" "$f"; echo
    return 0
  fi
  if [[ "$kind" == nix ]]; then
    _t 'e ultra %s is out. This copy came from Nix, so update it the way you installed it (nix profile upgrade, or nixos-rebuild switch).' "$latest"; echo
    return 0
  fi
  _t 'Updating e ultra %s to %s...' "$VERSION" "$latest"; echo
  case "$kind" in
    git)    git -C "$d" pull --ff-only || return 1 ;;
    # pacman -U with a link also wants a .sig file; a downloaded file doesn't
    pacman) f=$(_e_update_pkgfile "e-ultra-$latest-1-any.pkg.tar.zst" "$latest") || return 1
            _e_sudo pacman -U --noconfirm "$f" || { rm -rf "$(dirname "$f")"; return 1; }
            rm -rf "$(dirname "$f")" ;;
    dpkg)   f=$(_e_update_pkgfile "e-ultra_${latest}-1_all.deb" "$latest") || return 1
            _e_sudo apt-get install -y "$f" || { rm -rf "$(dirname "$f")"; return 1; }
            rm -rf "$(dirname "$f")" ;;
    rpm)    f="$E_UPDATE_DL/v$latest/e-ultra-$latest-1.noarch.rpm"
            if command -v dnf &>/dev/null; then _e_sudo dnf install -y "$f" || return 1
            else _e_sudo zypper --non-interactive install --allow-unsigned-rpm "$f" || return 1
            fi ;;
    *)      _e_update_copy "$latest" "$d" || return 1 ;;
  esac
  _t 'Updated e ultra to %s.' "$latest"; echo
  _t "What's new: %s" "https://github.com/$E_UPDATE_REPO/releases/tag/v$latest"; echo
  exit 0
}

# a quiet note after system updates, only when a newer e ultra is out
_e_update_notice() {
  local latest
  latest=$(E_FETCH_TIMEOUT=2 E_FETCH_MAX=3 _e_latest_version 2>/dev/null) || return 0
  _e_newer "$latest" "$VERSION" || return 0
  echo
  _t 'e ultra %s is out (you have %s). Update with: e update yourself' "$latest" "$VERSION"; echo
}

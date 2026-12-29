#!/usr/bin/env bash
# e-ultra/lib/distro.sh
# Exports: E_PKG_MGR, E_SVC_MGR, E_OPEN_CMD
# Functions: _pkg _pkg_clean _svc _xdg_app_dirs _distro_name

# the ID line of os-release (ubuntu, fedora, steamos...)
_e_os_id() {
  local f="${E_OS_RELEASE:-/etc/os-release}" l
  [[ -r "$f" ]] || return 1
  while IFS= read -r l; do
    [[ "$l" == ID=* ]] && { l="${l#ID=}"; l="${l//\"/}"; printf '%s' "$l"; return 0; }
  done < "$f"
  return 1
}

# is / mounted read-only? (the last line for / is the one in use)
_e_root_ro() {
  local f="${E_PROC_MOUNTS:-/proc/mounts}" mnt opts o=""
  [[ -r "$f" ]] || return 1
  while read -r _ mnt _ opts _; do [[ "$mnt" == / ]] && o="$opts"; done < "$f"
  [[ ",$o," == *,ro,* ]]
}

# atomic systems can't be changed in place. Fedora Atomic (Silverblue,
# Kinoite, Bazzite, Bluefin) changes with rpm-ostree, openSUSE Aeon and
# MicroOS with transactional-update; both at the next start. SteamOS and other
# read-only systems take apps from Flathub and programs in a box (readonly)
_pkg_atomic() {
  local mark="${E_OSTREE_MARK:-/run/ostree-booted}" id=""
  id=$(_e_os_id) || id=""
  if [[ -e "$mark" ]] && command -v rpm-ostree &>/dev/null; then echo rpm-ostree
  elif command -v transactional-update &>/dev/null && _e_root_ro; then echo transactional-update
  elif [[ "$id" == steamos || -e "$mark" ]] || _e_root_ro; then echo readonly
  fi
}

_pkg_detect() {
  E_PKG_ATOMIC=$(_pkg_atomic)
  case "$E_PKG_ATOMIC" in
    rpm-ostree)           E_PKG_MGR="dnf" ;;     # Fedora's package names
    transactional-update) E_PKG_MGR="zypper" ;;  # openSUSE's
  esac
  if   [[ -n "${E_PKG_MGR:-}" ]]; then :
  elif command -v pacman       &>/dev/null; then E_PKG_MGR="pacman"
  elif command -v apt-get      &>/dev/null; then E_PKG_MGR="apt"
  elif command -v dnf          &>/dev/null; then E_PKG_MGR="dnf"
  elif command -v zypper       &>/dev/null; then E_PKG_MGR="zypper"
  elif command -v xbps-install &>/dev/null; then E_PKG_MGR="xbps"
  elif command -v apk          &>/dev/null; then E_PKG_MGR="apk"
  elif command -v nix-env      &>/dev/null; then E_PKG_MGR="nix-env"
  elif command -v nix          &>/dev/null; then E_PKG_MGR="nix"
  elif command -v pkg          &>/dev/null; then E_PKG_MGR="pkg"   # Termux/FreeBSD
  elif command -v brew         &>/dev/null; then E_PKG_MGR="brew"
  else                                           E_PKG_MGR="unknown"
  fi
  export E_PKG_MGR E_PKG_ATOMIC
}

# the box a read-only system's programs go in: the same family, so the names match
_pkg_box() {
  case "${E_PKG_MGR:-}" in
    apt) echo debian ;; dnf) echo fedora ;; zypper) echo opensuse ;;
    apk) echo alpine ;; xbps) echo void ;; *) echo arch ;;
  esac
}
[[ -z "${E_PKG_MGR:-}" ]] && _pkg_detect

# NixOS has /etc/NIXOS, and says ID=nixos in os-release (some setups only have one)
_e_is_nixos() {
  [[ -e "${E_NIXOS_MARK:-/etc/NIXOS}" ]] && return 0
  grep -qsx 'ID=nixos\|ID="nixos"' "${E_OS_RELEASE:-/etc/os-release}"
}

# nix profile add: what newer Nix calls nix profile install (the old
# name is going). An older Nix only knows install
_nix_add() {
  if nix --extra-experimental-features nix-command profile add --help &>/dev/null; then echo add; else echo install; fi
}

# how nix-env should install a package here: from <nixpkgs> when that path
# exists, from the "nixos" channel NixOS sets up, or with nix profile on
# systems that only use flakes
_nix_env_install() {
  local w out=""
  if nix-instantiate --find-file nixpkgs &>/dev/null; then
    echo "nix-env -f '<nixpkgs>' -iA $1"
  elif { nix-channel --list 2>/dev/null; sudo -n nix-channel --list 2>/dev/null; } | grep -q '^nixos ' \
       || [[ -e /nix/var/nix/profiles/per-user/root/channels/nixos ]]; then
    for w in $1; do out+="${out:+ }nixos.$w"; done
    echo "nix-env -iA $out"
  elif command -v nix &>/dev/null; then
    for w in $1; do out+="${out:+ }nixpkgs#$w"; done
    echo "nix profile $(_nix_add) $out"
  else
    echo "nix-env -f '<nixpkgs>' -iA $1"
  fi
}

# nixpkgs names that differ from what people type
_nix_name() {
  local w out=()
  for w in $1; do
    case "$w" in
      claude)          w=claude-code ;;
      code|vs-code)    w=vscode ;;
      chrome)          w=google-chrome ;;
      node)            w=nodejs ;;
      python)          w=python3 ;;
    esac
    out+=("$w")
  done
  echo "${out[*]}"
}

_pkg() {
  local action="${1:-}" pkg="${2:-}" w nixp="" nixmode=config
  if [[ "${E_PKG_MGR}" == nix || "${E_PKG_MGR}" == nix-env ]]; then
    pkg=$(_nix_name "$pkg")
    for w in $pkg; do nixp+="nixpkgs#$w "; done; nixp="${nixp% }"
    # on NixOS, apps go in configuration.nix (unless the nix_installs setting says profile)
    declare -p E_SET &>/dev/null && nixmode="${E_SET[nix_installs]:-config}"
    if [[ "$nixmode" == config ]] && declare -f _nixos_is &>/dev/null && _nixos_is; then
      case "$action" in
        install) echo "_nixos_install ${pkg}"; return ;;
        remove)  echo "_nixos_remove ${pkg}"; return ;;
        update)  echo "sudo nixos-rebuild switch --upgrade"; return ;;
      esac
    fi
  fi
  case "${E_PKG_ATOMIC:-}:$action" in
    rpm-ostree:install) echo "sudo rpm-ostree install --idempotent --allow-inactive ${pkg}"; return ;;
    rpm-ostree:remove)  echo "sudo rpm-ostree uninstall ${pkg}"; return ;;
    rpm-ostree:update)  echo "sudo rpm-ostree upgrade"; return ;;
    rpm-ostree:search)  command -v dnf &>/dev/null || { echo "rpm-ostree search ${pkg}"; return; } ;;
    # --continue: on top of changes made since the last start, not instead of them
    transactional-update:install) echo "sudo transactional-update --continue -n pkg install ${pkg}"; return ;;
    transactional-update:remove)  echo "sudo transactional-update --continue -n pkg remove ${pkg}"; return ;;
    transactional-update:update)  echo "sudo transactional-update --continue -n dup"; return ;;
    readonly:install|readonly:remove)
      local line="" b; b=$(_pkg_box)
      for w in $pkg; do line+="${line:+ && }_src_$action $b $(printf '%q' "$w")"; done
      echo "$line"; return ;;
    # the system updates itself (SteamOS from Steam); the apps are yours
    readonly:update) echo "flatpak update -y"; return ;;
  esac
  case "${E_PKG_MGR}" in
    pacman)
      case "$action" in
        install) echo "sudo pacman -S --needed --noconfirm ${pkg}" ;;
        remove)  echo "sudo pacman -Rns --noconfirm ${pkg}" ;;
        update)  echo "_e_pacman_update" ;;
        search)  echo "pacman -Ss ${pkg}" ;;
      esac ;;
    apt)
      case "$action" in
        # lists from days ago can name versions the mirrors have dropped since
        # (404 Not Found): they're fetched first. With ";", one broken extra
        # repository doesn't stop the install
        install) if declare -f _pkg_lists_old &>/dev/null && _pkg_lists_old; then echo "sudo apt-get update; sudo apt-get install -y ${pkg}"
                 else echo "sudo apt-get install -y ${pkg}"; fi ;;
        remove)  echo "sudo apt-get remove -y ${pkg}" ;;
        update)  echo "sudo apt-get update && sudo apt-get upgrade -y" ;;
        search)  echo "apt-cache search ${pkg}" ;;
      esac ;;
    dnf)
      case "$action" in
        install) echo "sudo dnf install -y ${pkg}" ;;
        remove)  echo "sudo dnf remove -y ${pkg}" ;;
        update)  echo "sudo dnf upgrade -y" ;;
        search)  echo "dnf search ${pkg}" ;;
      esac ;;
    zypper)
      case "$action" in
        install) echo "sudo zypper install -y ${pkg}" ;;
        remove)  echo "sudo zypper remove -y ${pkg}" ;;
        update)  echo "sudo zypper update -y" ;;
        search)  echo "zypper search ${pkg}" ;;
      esac ;;
    xbps)
      case "$action" in
        install) echo "sudo xbps-install -Sy ${pkg}" ;;
        remove)  echo "sudo xbps-remove -Ry ${pkg}" ;;
        update)  echo "sudo xbps-install -Suy" ;;
        search)  echo "xbps-query -Rs ${pkg}" ;;
      esac ;;
    apk)
      case "$action" in
        install) echo "sudo apk add ${pkg}" ;;
        remove)  echo "sudo apk del ${pkg}" ;;
        update)  echo "sudo apk update && sudo apk upgrade" ;;
        search)  echo "apk search ${pkg}" ;;
      esac ;;
    nix-env)
      case "$action" in
        install) _nix_env_install "${pkg}" ;;
        remove)  echo "nix-env -e ${pkg}" ;;
        update)  echo "nix-channel --update && nix-env -u" ;;
        search)  echo "nix-env -f '<nixpkgs>' -qaP '.*${pkg// /.*}.*'" ;;
      esac ;;
    nix)
      case "$action" in
        install) echo "nix profile $(_nix_add) ${nixp}" ;;
        remove)  echo "nix profile remove ${pkg}" ;;
        update)  echo "nix profile upgrade --all" ;;
        search)  echo "nix search nixpkgs ${pkg}" ;;
      esac ;;
    pkg)
      case "$action" in
        install) echo "pkg install -y ${pkg}" ;;
        remove)  echo "pkg uninstall -y ${pkg}" ;;
        update)  echo "pkg upgrade -y" ;;
        search)  echo "pkg search ${pkg}" ;;
      esac ;;
    brew)
      case "$action" in
        install) echo "brew install ${pkg}" ;;
        remove)  echo "brew uninstall ${pkg}" ;;
        update)  echo "brew update && brew upgrade" ;;
        search)  echo "brew search ${pkg}" ;;
      esac ;;
    *)
      echo "echo $(printf '%q' "$(_t 'No package manager detected. Install %s manually.' "$pkg")")"
      return 1 ;;
  esac
}

# how e runs a command as root here: nothing when it's root already, else
# sudo, doas, or run0 (systemd's own, on systems that don't have sudo). With
# none of them, sudo, so what fails says what's missing
_e_root_tool() {
  if (( EUID == 0 )); then echo ""
  elif type -P sudo &>/dev/null; then echo sudo
  elif type -P doas &>/dev/null; then echo doas
  elif type -P run0 &>/dev/null; then echo run0
  else echo sudo; fi
}

# _e_su_swap COMMANDS TOOL: sudo at the start of each command becomes TOOL,
# or goes when TOOL is empty (root). sudo inside a word, as in visudo, stays
_e_su_swap() {
  local rest="$1" to="${2:+$2 }" res=""
  local re='^([[:space:]]*)sudo[[:space:]]+(.*)$' sep=$'^([^;&|({\n]*[;&|({\n])(.*)$'
  while :; do
    # root: "sudo -i" keeps its sudo, there's no command after it to run
    if [[ "$rest" =~ $re ]] && [[ -n "$to" || "${BASH_REMATCH[2]}" != -* ]]; then
      res+="${BASH_REMATCH[1]}$to"; rest="${BASH_REMATCH[2]}"
    fi
    if [[ "$rest" =~ $sep ]]; then res+="${BASH_REMATCH[1]}"; rest="${BASH_REMATCH[2]}"
    else res+="$rest"; break; fi
  done
  printf '%s' "$res"
}

# run as root, the way this system does it
declare -f _e_sudo &>/dev/null || _e_sudo() {
  case "$(_e_root_tool)" in
    "")   "$@" ;;
    doas) doas "$@" ;;
    run0) run0 "$@" ;;
    *)    sudo "$@" ;;
  esac
}

# e's own functions say sudo. Where there's no sudo, that's doas or run0, or
# nothing for root
if ! type -P sudo &>/dev/null; then
  case "$(_e_root_tool)" in
    "")   sudo() { while [[ "${1:-}" == -* ]]; do shift; done; "$@"; } ;;
    doas) sudo() { doas "$@"; } ;;
    run0) sudo() { [[ "${1:-}" == -n ]] && return 1; run0 "$@"; } ;;
  esac
fi

# Arch's update, with the signing keys first. Packagers come and go, so a
# system left alone for months can't check the new packages until its
# keyrings are new too (Arch's own advice: -Sy archlinux-keyring, then -Su).
# Only keyrings that are installed and in a repo: archlinux, manjaro, ...
_e_pacman_keyrings() { pacman -Qqn 2>/dev/null | grep -e '-keyring$' || true; }
_e_pacman_update() {
  local -a keys=()
  mapfile -t keys < <(_e_pacman_keyrings)
  if (( ${#keys[@]} == 0 )); then _e_sudo pacman -Syu --noconfirm; return; fi
  _e_sudo pacman -Sy --needed --noconfirm "${keys[@]}" && _e_sudo pacman -Su --noconfirm
}
# the same pacman lines, to show before they run
_e_pacman_update_show() {
  local s k
  s=$(_e_root_tool); s="${s:+$s }"
  k=$(_e_pacman_keyrings | tr '\n' ' '); k="${k% }"
  if [[ -n "$k" ]]; then echo "${s}pacman -Sy --needed --noconfirm $k && ${s}pacman -Su --noconfirm"
  else echo "${s}pacman -Syu --noconfirm"; fi
}

_svc_detect() {
  if   command -v systemctl &>/dev/null && systemctl --version &>/dev/null 2>&1; then
    E_SVC_MGR="systemd"
  elif command -v rc-service &>/dev/null; then E_SVC_MGR="openrc"
  elif command -v sv         &>/dev/null; then E_SVC_MGR="runit"
  elif command -v s6-rc      &>/dev/null; then E_SVC_MGR="s6"
  elif command -v service    &>/dev/null; then E_SVC_MGR="sysv"
  else                                         E_SVC_MGR="none"
  fi
  export E_SVC_MGR
}
[[ -z "${E_SVC_MGR:-}" ]] && _svc_detect

_svc() {
  local action="${1:-}" svc="${2:-}"
  case "${E_SVC_MGR}" in
    systemd) echo "sudo systemctl ${action} ${svc}" ;;
    openrc)
      case "$action" in
        start|stop|restart|status) echo "sudo rc-service ${svc} ${action}" ;;
        enable)  echo "sudo rc-update add ${svc} default" ;;
        disable) echo "sudo rc-update del ${svc} default" ;;
        reload)  echo "sudo rc-service ${svc} reload" ;;
      esac ;;
    runit)
      case "$action" in
        start|stop|restart|status) echo "sudo sv ${action} ${svc}" ;;
        enable)  echo "sudo ln -s /etc/sv/${svc} /var/service/" ;;
        disable) echo "sudo rm /var/service/${svc}" ;;
        reload)  echo "sudo sv reload ${svc}" ;;
      esac ;;
    s6)
      case "$action" in
        start|stop|restart) echo "sudo s6-rc -u change ${svc}" ;;
        status)             echo "sudo s6-rc -a list" ;;
        *)                  echo "echo 's6: ${action} ${svc} — do it manually'" ;;
      esac ;;
    sysv|*) echo "sudo service ${svc} ${action}" ;;
  esac
}

_open_detect() {
  # Windows (Git Bash) has start, and WSL opens things with Windows itself
  if [[ "${E_OS:-}" == windows ]] || { [[ -z "${E_OS:-}" ]] && [[ "$(uname -s 2>/dev/null)" == MINGW* || "$(uname -s 2>/dev/null)" == MSYS* ]]; }; then E_OPEN_CMD="start"
  elif grep -qsi microsoft /proc/sys/kernel/osrelease && command -v wslview &>/dev/null; then E_OPEN_CMD="wslview"
  elif grep -qsi microsoft /proc/sys/kernel/osrelease && command -v explorer.exe &>/dev/null; then E_OPEN_CMD="explorer.exe"
  elif command -v xdg-open         &>/dev/null; then E_OPEN_CMD="xdg-open"
  elif command -v gio               &>/dev/null; then E_OPEN_CMD="gio open"
  elif command -v mimeo             &>/dev/null; then E_OPEN_CMD="mimeo"
  elif command -v open              &>/dev/null; then E_OPEN_CMD="open"  # macOS
  elif command -v firefox           &>/dev/null; then E_OPEN_CMD="firefox"
  elif command -v chromium          &>/dev/null; then E_OPEN_CMD="chromium"
  elif command -v chromium-browser  &>/dev/null; then E_OPEN_CMD="chromium-browser"
  else                                                E_OPEN_CMD="echo"
  fi
  export E_OPEN_CMD
}
[[ -z "${E_OPEN_CMD:-}" ]] && _open_detect


_xdg_app_dirs() {
  local -a dirs=(
    "/usr/share/applications"
    "/usr/local/share/applications"
    "${HOME}/.local/share/applications"
    "/var/lib/flatpak/exports/share/applications"
    "${HOME}/.local/share/flatpak/exports/share/applications"
    "/var/lib/snapd/desktop/applications"
    "/run/current-system/sw/share/applications"   # NixOS system profile
    "${HOME}/.nix-profile/share/applications"     # NixOS user profile
    "/opt/homebrew/share/applications"
  )
  for d in "${dirs[@]}"; do
    [[ -d "$d" ]] && echo "$d"
  done
}

_distro_name() {
  if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    . /etc/os-release 2>/dev/null
    echo "${PRETTY_NAME:-${NAME:-unknown}}"
  elif [[ -f /etc/issue ]]; then
    head -1 /etc/issue | tr -d '\\'
  else
    uname -s
  fi
}

_pkg_clean() {
  # an atomic system: its own cache, and the Flathub apps' leftovers
  local fp=""; command -v flatpak &>/dev/null && fp="flatpak uninstall --unused -y"
  case "${E_PKG_ATOMIC:-}" in
    rpm-ostree)           echo "sudo rpm-ostree cleanup -m${fp:+ && $fp}"; return ;;
    transactional-update) echo "sudo zypper clean --all${fp:+ && $fp}"; return ;;
    readonly)             [[ -n "$fp" ]] && { echo "$fp"; return; } ;;
  esac
  case "${E_PKG_MGR}" in
    pacman)  echo "sudo pacman -Sc --noconfirm" ;;
    apt)     echo "sudo apt-get clean && sudo apt-get autoremove -y" ;;
    dnf)     echo "sudo dnf clean all && sudo dnf autoremove -y" ;;
    zypper)  echo "sudo zypper clean --all" ;;
    xbps)    echo "sudo xbps-remove -Oo" ;;
    apk)     echo "sudo apk cache clean" ;;
    nix|nix-env) echo "nix-collect-garbage -d" ;;
    pkg)     echo "pkg clean" ;;
    brew)    echo "brew cleanup" ;;
    *)       echo "echo 'Not sure how to clean the package cache here.'" ;;
  esac
}

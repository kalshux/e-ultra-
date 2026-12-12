#!/usr/bin/env bash
# e-ultra/lib/nixos.sh: install and remove apps the NixOS way
#
# On NixOS the system is described by /etc/nixos/configuration.nix, so e adds
# apps to environment.systemPackages there and runs nixos-rebuild. Every edit
# goes through lib/configs.sh (backup, check), and if the rebuild fails e puts
# the old configuration.nix back. The system itself stays on its last working
# generation, because nixos-rebuild only switches after a successful build.

_nixos_is() { if declare -f _e_is_nixos &>/dev/null; then _e_is_nixos; else [[ -e "${E_NIXOS_MARK:-/etc/NIXOS}" ]]; fi; }
_nixos_file() { printf '%s\n' "${E_NIXOS_CONFIG:-/etc/nixos/configuration.nix}"; }

# where the active systemPackages list is: "start end with oneline"
# (start = -1 when there's no list; end = -1 when e can't tell where it ends)
_nixos_find_list() {
  local -n _L="$1"
  local i j start=-1 end=-1 with=0 one=0
  for i in "${!_L[@]}"; do
    [[ "${_L[i]}" =~ ^[[:space:]]*environment\.systemPackages[[:space:]]*= ]] || continue
    start=$i
    [[ "${_L[i]}" == *"with pkgs;"* ]] && with=1
    if [[ "${_L[i]}" =~ \[.*\][[:space:]]*\;[[:space:]]*(#.*)?$ ]]; then one=1; end=$i; break; fi
    [[ "${_L[i]}" == *"["* ]] || break
    for (( j = i + 1; j < ${#_L[@]}; j++ )); do
      if [[ "${_L[j]}" =~ ^[[:space:]]*\][[:space:]]*\;[[:space:]]*(#.*)?$ ]]; then end=$j; break; fi
      [[ "${_L[j]}" == *"]"* ]] && break
    done
    break
  done
  echo "$start $end $with $one"
}

# index of the closing brace of the whole file, or -1
_nixos_last_brace() {
  local -n _B="$1"
  local i
  for (( i = ${#_B[@]} - 1; i >= 0; i-- )); do
    [[ "${_B[i]}" =~ ^\}[[:space:]]*$ ]] && { echo "$i"; return; }
    [[ "${_B[i]}" =~ ^[[:space:]]*(#.*)?$ ]] || break
  done
  echo -1
}

_nixos_has() {
  local line="${1%%#*}" p="$2"
  [[ " ${line//[\[\];]/ } " =~ [[:space:]](pkgs\.)?${p//./\\.}[[:space:]] ]]
}

# add PKG... to environment.systemPackages in FILE (FILE is edited in place)
_nixos_add_pkgs() {
  local f="$1"; shift
  local -a L new
  mapfile -t L < "$f"
  local start end with one i p pfx="" ind="    " last items pre mid post found
  read -r start end with one <<< "$(_nixos_find_list L)"
  if (( start >= 0 && end < 0 )); then
    _t "Couldn't find the end of environment.systemPackages in %s, so e left it alone." "$f"; echo
    return 1
  fi
  if (( start < 0 )); then
    last=$(_nixos_last_brace L)
    if (( last < 0 )); then
      _t "Couldn't understand %s, so e left it alone." "$f"; echo
      return 1
    fi
    if ! grep -q '^[[:space:]]*{[^}]*\bpkgs\b' "$f"; then
      _t "%s doesn't take pkgs, so e left it alone." "$f"; echo
      return 1
    fi
    items=()
    for p in "$@"; do items+=("    $p"); done
    new=("${L[@]:0:last}" "  environment.systemPackages = with pkgs; [" "${items[@]}" "  ];" "${L[@]:last}")
    printf '%s\n' "${new[@]}" > "$f"
    return 0
  fi
  (( with )) || pfx="pkgs."
  if (( one )); then
    [[ "${L[start]}" =~ ^(.*\[)(.*)(\][[:space:]]*\;.*)$ ]] || return 1
    pre="${BASH_REMATCH[1]}" mid="${BASH_REMATCH[2]}" post="${BASH_REMATCH[3]}"
    mid="${mid#"${mid%%[![:space:]]*}"}"; mid="${mid%"${mid##*[![:space:]]}"}"
    for p in "$@"; do _nixos_has "$mid" "$p" || mid+="${mid:+ }${pfx}${p}"; done
    L[start]="${pre} ${mid} ${post}"
    printf '%s\n' "${L[@]}" > "$f"
    return 0
  fi
  for (( i = start + 1; i < end; i++ )); do
    if [[ "${L[i]}" =~ ^([[:space:]]+)[^[:space:]#] ]]; then ind="${BASH_REMATCH[1]}"; break; fi
  done
  items=()
  for p in "$@"; do
    found=0
    for (( i = start + 1; i < end; i++ )); do _nixos_has "${L[i]}" "$p" && { found=1; break; }; done
    (( found )) || items+=("${ind}${pfx}${p}")
  done
  (( ${#items[@]} )) || return 0
  new=("${L[@]:0:end}" "${items[@]}" "${L[@]:end}")
  printf '%s\n' "${new[@]}" > "$f"
}

# take PKG... out of environment.systemPackages in FILE
_nixos_remove_pkgs() {
  local f="$1"; shift
  local -a L keep=()
  mapfile -t L < "$f"
  local start end with one i p hit removed=0 pre mid post tok
  read -r start end with one <<< "$(_nixos_find_list L)"
  (( start >= 0 && end >= 0 )) || return 1
  if (( one )); then
    [[ "${L[start]}" =~ ^(.*\[)(.*)(\][[:space:]]*\;.*)$ ]] || return 1
    pre="${BASH_REMATCH[1]}" mid="" post="${BASH_REMATCH[3]}"
    for tok in ${BASH_REMATCH[2]}; do
      hit=0
      for p in "$@"; do [[ "$tok" == "$p" || "$tok" == "pkgs.$p" ]] && hit=1; done
      if (( hit )); then removed=1; else mid+="${mid:+ }$tok"; fi
    done
    L[start]="${pre} ${mid} ${post}"
    printf '%s\n' "${L[@]}" > "$f"
    (( removed )); return
  fi
  for i in "${!L[@]}"; do
    hit=0
    if (( i > start && i < end )); then
      for p in "$@"; do
        [[ "${L[i]}" =~ ^[[:space:]]*(pkgs\.)?${p//./\\.}[[:space:]]*(#.*)?$ ]] && hit=1
      done
    fi
    if (( hit )); then removed=1; else keep+=("${L[i]}"); fi
  done
  (( removed )) || return 1
  printf '%s\n' "${keep[@]}" > "$f"
}

# set OPTION = VALUE; in FILE (replace it if it's there, add it if it isn't)
_nixos_set() {
  local f="$1" opt="$2" v="$3" i last re
  local -a L new
  mapfile -t L < "$f"
  case "$v" in
    true|false|null|[0-9]*|\"*|\[*|\{*) ;;
    *) v="\"$v\"" ;;
  esac
  re="^([[:space:]]*)${opt//./\\.}[[:space:]]*=[^;]*;(.*)$"
  for i in "${!L[@]}"; do
    if [[ "${L[i]}" =~ $re ]]; then
      L[i]="${BASH_REMATCH[1]}${opt} = ${v};${BASH_REMATCH[2]}"
      printf '%s\n' "${L[@]}" > "$f"
      return 0
    fi
  done
  last=$(_nixos_last_brace L)
  (( last >= 0 )) || { _t "Couldn't understand %s, so e left it alone." "$f"; echo; return 1; }
  new=("${L[@]:0:last}" "  ${opt} = ${v};" "${L[@]:last}")
  printf '%s\n' "${new[@]}" > "$f"
}

# rebuild; if that fails, put the old configuration.nix back
_nixos_apply() {
  _t 'Rebuilding NixOS. This can take a few minutes...'; echo
  if sudo nixos-rebuild switch; then return 0; fi
  _cfg_restore_last "$(_nixos_file)" >/dev/null
  _t 'The rebuild failed, so e put configuration.nix back. Your system is unchanged.'; echo
  return 1
}

# copy configuration.nix to a temp file we can edit as ourselves
_nixos_copy() {
  local f t
  f=$(_nixos_file); t=$(mktemp)
  # shellcheck disable=SC2024  # read as root if needed, keep the copy as you
  { cat -- "$f" > "$t"; } 2>/dev/null || sudo cat -- "$f" > "$t" || { rm -f "$t"; return 1; }
  echo "$t"
}

_nixos_install() {
  local f t p REPLY
  local -a unfree=()
  f=$(_nixos_file)
  [[ -e "$f" ]] || { _t "Can't find %s." "$f"; echo; return 1; }
  if declare -f _pkg_exists &>/dev/null; then
    for p in "$@"; do
      _pkg_exists "$p"; (( $? == 1 )) && { _t "Can't find %s." "$p"; echo; return 1; }
    done
  fi
  t=$(_nixos_copy) || return 1
  if command -v nix-instantiate >/dev/null && ! grep -Eq '^[[:space:]]*nixpkgs\.config\.allowUnfree[[:space:]]*=[[:space:]]*true' "$t"; then
    for p in "$@"; do
      [[ "$(nix-instantiate --eval -E "with import <nixpkgs> { config.allowUnfree = true; }; (pkgs.\"$p\".meta.unfree or false)" 2>/dev/null)" == true ]] && unfree+=("$p")
    done
  fi
  if (( ${#unfree[@]} )); then
    printf '   %s %s ' "$(_t "%s isn't free software. Allow non-free apps in configuration.nix?" "${unfree[*]}")" "$(_t '[y/N]')"
    _tty_read REPLY n
    _is_yes "$REPLY" || { _t 'Cancelled. Nothing was changed.'; echo; rm -f "$t"; return 1; }
    _nixos_set "$t" nixpkgs.config.allowUnfree true || { rm -f "$t"; return 1; }
  fi
  _nixos_add_pkgs "$t" "$@" || { rm -f "$t"; return 1; }
  if _cfg_same "$t" "$f"; then
    rm -f "$t"; _t '%s is already in configuration.nix.' "$*"; echo; return 0
  fi
  _cfg_write "$f" "$t" || { rm -f "$t"; return 1; }
  rm -f "$t"
  _nixos_apply
}

_nixos_remove() {
  local f t
  f=$(_nixos_file)
  t=$(_nixos_copy) || return 1
  if ! _nixos_remove_pkgs "$t" "$@"; then
    rm -f "$t"
    _t "%s isn't in configuration.nix. If you installed it with nix-env, remove it with: nix-env -e %s" "$*" "$*"; echo
    return 1
  fi
  _cfg_write "$f" "$t" || { rm -f "$t"; return 1; }
  rm -f "$t"
  _nixos_apply
}

# turn on a NixOS option (like services.flatpak.enable) and rebuild
_nixos_enable() {
  local f t
  f=$(_nixos_file)
  t=$(_nixos_copy) || return 1
  _nixos_set "$t" "$1" "${2:-true}" || { rm -f "$t"; return 1; }
  if _cfg_same "$t" "$f"; then rm -f "$t"; return 0; fi
  _cfg_write "$f" "$t" || { rm -f "$t"; return 1; }
  rm -f "$t"
  _nixos_apply
}

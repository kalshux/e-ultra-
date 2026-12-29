#!/usr/bin/env bash
# e-ultra/lib/raw.sh: commands typed the way you would type them in a terminal
#
# "e ls -la", "e sudo apt update", "e git stash": e runs them as typed. It shows
# the command first and runs it at once if it only shows something; if it
# changes something, e asks first. A few commands e won't run at all, because
# they would wipe the computer (rm -rf /, a fork bomb, writing over the disk it
# runs from), and some get a warning before e asks (rm -rf, dd, curl | sh).
# shellcheck disable=SC2034  # E_RAW_CMD, E_RAW_WHY and E_DANGER are read by e

E_RAW_CMD=""; E_RAW_WHY=""; E_RAW_INTENT=raw; E_RAW_TARGET=""; E_DANGER=""
_E_RAW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# builtins worth running through e (cd or exit would do nothing for you)
_E_RAW_BUILTINS=" echo printf pwd type kill ulimit umask test true false "
# these change the shell you type in, and e runs in a shell of its own, so e
# never runs them, not even the /usr/bin/cd some systems have
_E_RAW_SHELL=" cd pushd popd dirs alias unalias export source . exit logout fg bg jobs wait read hash getopts fc set unset shopt "
# commands e reads as words instead: "install vlc" installs an app
_E_RAW_NOT=" install uninstall remove update upgrade "
# English words that are mostly typed as commands ("man ls", "apt update"), and
# the commands projects tell you to type (E_CMD_TABLE: "make install")
_E_RAW_FIRST=" apt pip cat tar dig host less man tail head node fish bash curl zip which "
# commands that take any text ("echo hello there")
_E_RAW_TEXT=" echo printf notify-send espeak espeak-ng spd-say say figlet toilet cowsay banner "
# words that make a line a sentence: "ip of google.com" asks something, "ip a" is a command
_E_RAW_SENTENCE=" the an my your me to into in of for from with about at by and or is are was it this that these those all some please what how why where when "

# _e_cmd_word WORD: true for an English word that is mostly typed as a command
_e_cmd_word() {
  [[ "$_E_RAW_FIRST" == *" $1 "* ]] || { declare -f _cmd_known &>/dev/null && _cmd_known "$1"; }
}

# _e_raw_sub_ok WORD NEXT...: for English words that are commands too, true if
# NEXT is one of that command's own commands: "go build" is go, "go home" is a
# sentence. git takes its own commands or a word that isn't English ("git
# undo last commit" is about git). make takes targets, files and settings
# ("make run.sh executable" asks for chmod). Other commands take any word.
_e_raw_sub_ok() {
  local w
  case "$1" in
    make)   for w in "${@:2}"; do
              [[ "$w" == -* || "$w" == *[./=]* ]] && continue
              _e_english "${w,,}" || continue
              [[ " all install uninstall clean distclean mrproper check test tests build run dist release debug docs doc html help lint format fmt deps setup dev serve start stop deploy config configure menuconfig package bench benchmark coverage modules " == *" ${w,,} "* ]] || return 1
            done ;;
    go)     [[ " build run test install get mod fmt vet version env clean generate work tool doc list bug fix telemetry help " == *" $2 "* ]] ;;
    gem)    [[ " install uninstall update list search build push query cleanup sources help env info open outdated pristine which contents dependency fetch owner rdoc server signin signout specification unpack yank " == *" $2 "* ]] ;;
    bundle) [[ " install update exec add remove init config check list outdated show open package binstubs cache clean doctor info lock platform plugin pristine " == *" $2 "* ]] ;;
    # git with an English word that isn't one of its commands: "git undo last commit"
    git)    [[ " add am annotate apply archive bisect blame branch bundle checkout cherry cherry-pick citool clean clone commit config describe diff difftool fetch format-patch fsck gc grep gui help init instaweb log ls-files ls-remote maintenance merge mergetool mv notes prune pull push range-diff rebase reflog remote repack replace request-pull rerere reset restore revert rm send-email shortlog show sparse-checkout stash status submodule switch tag version whatchanged worktree " == *" ${2,,} "* ]] || ! _e_english "${2,,}" ;;
    *)      return 0 ;;
  esac
}

# _e_runnable WORD: true if WORD is a program, or a builtin worth running
_e_runnable() {
  local w="$1"
  [[ -n "$w" && "$w" != _* && "$w" != -* ]] || return 1
  [[ "$_E_RAW_SHELL" == *" $w "* ]] && return 1
  if [[ "$w" == */* ]]; then
    w="${w/#\~/$HOME}"
    [[ -f "$w" && -x "$w" ]]; return
  fi
  [[ "$_E_RAW_BUILTINS" == *" $w "* ]] && return 0
  type -P -- "$w" &>/dev/null
}

# _e_shell_only LINE: for cd, export, alias and the like, the line to type in
# your own terminal instead ("cd to downloads" is cd ~/Downloads)
_e_shell_only() {
  local -a w=()
  local c rest p
  read -ra w <<< "$*"
  c="${w[0]:-}"
  case "$c" in
    cd|pushd)
      rest="${w[*]:1}"
      [[ "${w[1]:-}" == to || "${w[1]:-}" == into ]] && rest="${w[*]:2}"
      # a folder by its name, the way e finds it: "downloads" is ~/Downloads,
      # "my files" is ~/My Files
      if [[ -n "$rest" && ! -d "$rest" ]]; then
        p=""; declare -f _path &>/dev/null && p=$(_path "$rest")
        if [[ ! -d "$p" ]]; then
          local - d b; set +f
          for d in ./*/ "$HOME"/*/; do
            d="${d%/}"; b="${d##*/}"
            [[ "${b,,}" == "${rest,,}" ]] && { p="${d/#./$PWD}"; break; }
          done
        fi
        # shellcheck disable=SC2088  # the ~ is for you to type
        if [[ "$p" == "$HOME" ]]; then rest="~"
        elif [[ -d "$p" && "$p" == "$HOME"/* ]]; then rest="~/$(printf '%q' "${p#"$HOME"/}")"
        elif [[ -d "$p" ]]; then rest=$(printf '%q' "$p")
        else rest=$(printf '%q' "$rest"); fi
      fi
      printf '%s' "$c${rest:+ $rest}" ;;
    popd|exit|logout|dirs) (( ${#w[@]} == 1 )) && printf '%s' "$c" ;;
    export|unset|unalias) (( ${#w[@]} > 1 )) && [[ "${w[1]}" =~ ^[A-Za-z_][A-Za-z0-9_]*(=.*)?$ ]] && printf '%s' "$*" ;;
    alias)  { (( ${#w[@]} == 1 )) || [[ "${w[1]}" == *=* ]]; } && printf '%s' "$*" ;;
    source|.) (( ${#w[@]} == 2 )) && printf '%s' "$*" ;;
    *) return 1 ;;
  esac
}

# _e_near WORD < NAMES: the names a letter or two off from WORD, closest first,
# each after how far off it is ("1<TAB>thunderbird"): the same first letter (or
# the first two swapped), one letter wrong, missing, extra or swapped with the
# next (two for words of 7 letters or more). A short word must be close: in 3
# letters a swap ("vcl" for vlc) or one letter missing or extra, in 2 a swap.
_e_near() {
  awk -v w="$1" '
    function osa(a, b,   la, lb, i, j, c, d) {
      la = length(a); lb = length(b)
      for (i = 0; i <= la; i++) D[i, 0] = i
      for (j = 0; j <= lb; j++) D[0, j] = j
      for (i = 1; i <= la; i++) for (j = 1; j <= lb; j++) {
        c = (substr(a, i, 1) == substr(b, j, 1)) ? 0 : 1
        d = D[i-1, j] + 1
        if (D[i, j-1] + 1 < d) d = D[i, j-1] + 1
        if (D[i-1, j-1] + c < d) d = D[i-1, j-1] + c
        if (i > 1 && j > 1 && substr(a, i, 1) == substr(b, j-1, 1) && substr(a, i-1, 1) == substr(b, j, 1) && D[i-2, j-2] + 1 < d) d = D[i-2, j-2] + 1
        D[i, j] = d
      }
      return D[la, lb]
    }
    BEGIN { L = length(w); max = (L >= 7) ? 2 : 1 }
    $0 == w || $0 == "" || seen[$0]++ || $0 ~ /^_/ { next }
    {
      c = $0; lc = length(c)
      if (substr(c, 1, 1) != substr(w, 1, 1) && !(substr(c, 1, 2) == substr(w, 2, 1) substr(w, 1, 1))) next
      if (lc - L > max || L - lc > max) next
      d = osa(w, c)
      if (d > max) next
      if (L <= 3 && lc == L) {
        sw = 0
        for (k = 1; k < L; k++) if (substr(w, 1, k - 1) substr(w, k + 1, 1) substr(w, k, 1) substr(w, k + 2) == c) sw = 1
        if (!sw) next
      }
      if (L <= 2 && lc != L) next
      printf "%d\t%d\t%s\n", d, (lc > L ? lc - L : L - lc), c
    }' | sort -t$'\t' -k1,1n -k2,2n -k3,3 | cut -f1,3
}

# _e_english WORD: true if WORD is an English word (lib/brain_english.sh)
_e_english() {
  grep -qxF -- "${1,,}" "$_E_RAW_DIR/brain_english.sh" 2>/dev/null
}

# _e_argv_cmd ARG...: the command line, quoted the way you typed it. A single
# argument is a whole line you quoted yourself ("ls | wc -l"): it runs as written.
_e_argv_cmd() {
  (( $# == 1 )) && { printf '%s' "$1"; return 0; }
  local a out=""
  for a in "$@"; do
    case "$a" in
      # a | or > you escaped on purpose ("e ls \| wc -l") is still a pipe
      '|'|'||'|'&&'|';'|'>'|'>>'|'<'|'2>'|'2>>'|'&>'|'2>&1'|'|&') out+="${out:+ }$a" ;;
      *) out+="${out:+ }$(printf '%q' "$a")" ;;
    esac
  done
  printf '%s' "$out"
}

# _e_raw_split ARG...: the words of a command line into _RW, with _RI the place
# of the program (after VAR=value, and after sudo with its options), _RS the sudo
_e_raw_split() {
  _RW=("$@"); _RI=0; _RS=""
  if (( $# == 1 )); then read -ra _RW <<< "$1"; fi
  local n=${#_RW[@]}
  while (( _RI < n )) && [[ "${_RW[_RI]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do _RI=$((_RI + 1)); done
  if (( _RI < n )) && [[ "${_RW[_RI]}" == sudo || "${_RW[_RI]}" == doas ]]; then
    _RS="${_RW[_RI]}"; _RI=$((_RI + 1))
    while (( _RI < n )) && [[ "${_RW[_RI]}" == -* ]]; do
      case "${_RW[_RI]}" in -u|-g|-h|-p|-C|-D|-R|-T|-U|-r|-t) _RI=$((_RI + 1)) ;; esac
      _RI=$((_RI + 1))
    done
  fi
  (( _RI < n ))
}

# ── package managers this computer doesn't have ─────────────────────────────
# A guide for another Linux says "sudo apt install vlc": on Arch, e reads it as
# "install vlc" and uses pacman. Installs, removals, updates, searches, the list
# of installed packages and cleaning up are changed; for the rest e says so.

# _e_pkg_family NAME: the package manager a program belongs to
_e_pkg_family() {
  case "$1" in
    apt|apt-get|apt-cache|aptitude|nala|dpkg) echo apt ;;
    dnf|dnf5|yum|microdnf|rpm)                echo dnf ;;
    pacman|yay|paru)                          echo pacman ;;
    zypper)                                   echo zypper ;;
    apk)                                      echo apk ;;
    xbps-install|xbps-remove|xbps-query)      echo xbps ;;
    snap)                                     echo snap ;;
    *) return 1 ;;
  esac
}

# _e_pkg_one PROGRAM ARG...: what one package command asks for, in _PK_KIND
# (install, reinstall, uninstall, refresh, update, search, list, autoremove or
# clean) and _PK_NAMES. Returns 1 for one of its commands that e can't change,
# and 2 for words that aren't one of its commands ("zypper is a ...").
_e_pkg_one() {
  local c="${1##*/}" a="${2:-}" w k="" flags="" skip=false n all
  _PK_KIND=""; _PK_NAMES=()
  (( $# >= 2 )) || return 2
  # the names: words that aren't options or the value of one ("-t bookworm")
  for w in "${@:3}"; do
    if $skip; then skip=false; continue; fi
    case "$w" in
      -o|-t|-c|-r|-x|--repo|--from|--enablerepo|--disablerepo|--exclude|--releasever|--installroot|--target-release|--option|--type|--ignore) skip=true ;;
      -*) ;;
      *) _PK_NAMES+=("$w") ;;
    esac
  done
  # xbps takes options and names in any order: "xbps-install -Su", "xbps-install -S vlc"
  if [[ "$c" == xbps-* ]]; then
    _PK_NAMES=()
    for w in "${@:2}"; do [[ "$w" == -* ]] && flags+="${w#-}" || _PK_NAMES+=("$w"); done
  fi
  n=${#_PK_NAMES[@]}; all=" ${*:3} "
  case "$c" in
    apt|apt-get|aptitude|nala)
      case "$a" in
        install) k=install ;;
        reinstall) k=reinstall ;;
        remove|purge) k=uninstall ;;
        autoremove|autopurge) k=autoremove ;;
        update) k=refresh ;;
        upgrade|full-upgrade|dist-upgrade|safe-upgrade) if (( n )); then k=install; else k=update; fi ;;
        search) k=search ;;
        list) [[ "$all" == *" --installed "* || "$all" == *" --manual-installed "* ]] && k=list ;;
        clean|autoclean) k=clean ;;
        show|policy|depends|rdepends|build-dep|source|download|changelog|edit-sources|satisfy|showsrc|mark|hold|unhold|markauto|unmarkauto) ;;
        *) return 2 ;;
      esac ;;
    apt-cache)
      case "$a" in
        search) k=search ;;
        show|policy|depends|rdepends|showpkg|pkgnames|madison|showsrc) ;;
        *) return 2 ;;
      esac ;;
    dpkg)
      case "$a" in
        -l|--list) (( n )) || k=list ;;
        -r|--remove|-P|--purge) k=uninstall ;;
        -i|--install|-L|--listfiles|-S|--search|-s|--status|--configure|--get-selections|--set-selections) ;;
        *) return 2 ;;
      esac ;;
    dnf|dnf5|yum|microdnf)
      case "$a" in
        install) k=install ;;
        reinstall) k=reinstall ;;
        remove|erase) k=uninstall ;;
        autoremove) k=autoremove ;;
        update|upgrade|distro-sync|upgrade-minimal|update-minimal) if (( n )); then k=install; else k=update; fi ;;
        check-update|makecache) k=refresh ;;
        search) k=search ;;
        list) [[ "$all" == *" installed "* || "$all" == *" --installed "* ]] && { _PK_NAMES=(); n=0; k=list; } ;;
        clean) _PK_NAMES=(); n=0; k=clean ;;
        info|provides|whatprovides|group|groupinstall|groupremove|groupupdate|repolist|history|config-manager|copr|module|swap|downgrade|repoquery|mark|builddep|download) ;;
        *) return 2 ;;
      esac ;;
    rpm)
      case "$a" in
        -qa) (( n )) || k=list ;;
        -e|--erase) k=uninstall ;;
        -i*|-U*|-F*|-q*|-V*|--install|--upgrade|--freshen|--query|--verify|--import) ;;
        *) return 2 ;;
      esac ;;
    pacman|yay|paru)
      case "$a" in
        -S*|--sync)
          w="${a#-S}"; [[ "$a" == --sync ]] && w=""
          if [[ "$w" == *s* ]]; then k=search
          elif [[ "$w" == *i* ]]; then :
          elif [[ "$w" == *c* ]]; then k=clean
          elif (( n )); then k=install
          elif [[ "$w" == *u* ]]; then k=update
          elif [[ "$w" == *y* ]]; then k=refresh
          fi ;;
        -R*|--remove) k=uninstall ;;
        -Q*|--query) w="${a#-Q}"; [[ "$a" == --query ]] && w=""; (( n )) || [[ "$w" =~ [^eqnt] ]] || k=list ;;
        -U*|--upgrade|-F*|--files|-D*|--database|-T*|--deptest) ;;
        *) return 2 ;;
      esac ;;
    zypper)
      case "$a" in
        install|in) k=install ;;
        remove|rm) k=uninstall ;;
        update|up) if (( n )); then k=install; else k=update; fi ;;
        dist-upgrade|dup|patch) k=update ;;
        refresh|ref) k=refresh ;;
        search|se) k=search ;;
        clean|cc) k=clean ;;
        info|if|addrepo|ar|removerepo|rr|repos|lr|packages|pa|patches|lu|list-updates|verify|ve|source-install|si|addlock|al|removelock|rl) ;;
        *) return 2 ;;
      esac ;;
    apk)
      case "$a" in
        add) k=install ;;
        del) k=uninstall ;;
        update) k=refresh ;;
        upgrade) k=update ;;
        search) k=search ;;
        info) (( n )) || k=list ;;
        cache) [[ "${3:-}" == clean ]] && { _PK_NAMES=(); n=0; k=clean; } ;;
        fix|policy|version|stats|audit|fetch|dot|manifest) ;;
        *) return 2 ;;
      esac ;;
    xbps-install)
      if (( n )); then k=install; elif [[ "$flags" == *u* ]]; then k=update; elif [[ "$flags" == *S* ]]; then k=refresh; else return 2; fi ;;
    xbps-remove)
      if (( n )); then k=uninstall; elif [[ "$flags" == *o* ]]; then k=autoremove; elif [[ "$flags" == *O* ]]; then k=clean; else return 2; fi ;;
    xbps-query)
      if [[ "$flags" == *R* && "$flags" == *s* ]]; then k=search
      elif [[ "$flags" == *[lm]* ]]; then (( n )) || k=list
      elif [[ -z "$flags" ]]; then return 2; fi ;;
    snap)
      case "$a" in
        install) k=install ;;
        remove) k=uninstall ;;
        refresh) if (( n )); then k=install; else k=update; fi ;;
        find) k=search ;;
        list) (( n )) || k=list ;;
        info|run|connect|disconnect|alias|unalias|services|start|stop|restart|logs|set|get|unset|revert|enable|disable|switch|download|ack|known|login|logout|version|changes|tasks|interfaces|connections|save|saved|restore|forget|wait|watch|pack|try) ;;
        *) return 2 ;;
      esac ;;
    *) return 2 ;;
  esac
  [[ -n "$k" ]] || return 1
  # installs, removals and searches name packages, and nothing else names one
  case "$k" in
    install|reinstall|uninstall) (( n )) || return 1 ;;
    search) (( n == 1 )) || return 1 ;;
    *) (( n == 0 )) || return 1 ;;
  esac
  for w in "${_PK_NAMES[@]}"; do [[ "$w" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || return 1; done
  _PK_KIND="$k"
}

# _e_pkg_req KIND NAME...: what a package command asks for, in e's words
_e_pkg_req() {
  local k="$1"; shift
  case "$k" in
    install|reinstall|uninstall) echo "$k $*" ;;
    refresh|update) echo "update everything" ;;
    search)     echo "search for package $1" ;;
    list)       echo "list installed packages" ;;
    autoremove) echo "remove unused packages" ;;
    clean)      echo "clean package cache" ;;
  esac
}

# _e_pkg_foreign: for the words in _RW, a command line for a package manager
# this computer doesn't have: e runs the same request in words ("install vlc"),
# lists the requests when there are several, or says what it can't change.
# Returns if the words aren't a package command.
_e_pkg_foreign() {
  local -a seg=() req=() args=() asked=() steps=() names=() plan=()
  local w c="" k="" native="" note="" ok=true first=true rc i
  # one command at a time: "sudo apt update && sudo apt install -y vlc"
  for w in "${_RW[@]}" ';'; do
    if [[ "$w" != '&&' && "$w" != *';' ]]; then seg+=("$w"); continue; fi
    if [[ "$w" == *';' && "$w" != ';' ]]; then seg+=("${w%;}"); fi
    (( ${#seg[@]} )) || continue
    # past VAR=value, and sudo with its options
    while (( ${#seg[@]} )) && [[ "${seg[0]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do seg=("${seg[@]:1}"); done
    if (( ${#seg[@]} )) && [[ "${seg[0]}" == sudo || "${seg[0]}" == doas ]]; then
      seg=("${seg[@]:1}")
      while (( ${#seg[@]} )) && [[ "${seg[0]}" == -* ]]; do
        case "${seg[0]}" in -u|-g|-h|-p|-C|-D|-R|-T|-U|-r|-t) seg=("${seg[@]:1}") ;; esac
        (( ${#seg[@]} )) && seg=("${seg[@]:1}")
      done
    fi
    rc=2
    if (( ${#seg[@]} )) && _e_pkg_family "${seg[0]##*/}" >/dev/null; then
      rc=0; _e_pkg_one "${seg[@]}" || rc=$?
    fi
    if $first; then
      # words that only start with its name ("zypper is a package manager") stay words
      (( rc == 2 )) && return 0
      c="${seg[0]##*/}"; first=false
    fi
    if (( rc )); then ok=false
    else
      asked+=("$_PK_KIND"); steps+=("$(_e_pkg_req "$_PK_KIND" "${_PK_NAMES[@]}")")
      case "$_PK_KIND" in install|reinstall|uninstall|search) names+=("${_PK_NAMES[@]}") ;; esac
    fi
    seg=()
  done
  # refreshing the package lists only matters before something else
  for k in "${asked[@]}"; do
    [[ "$k" == refresh || " ${plan[*]} " == *" $k "* ]] || plan+=("$k")
  done
  (( ${#plan[@]} == 0 && ${#asked[@]} )) && plan=(update)
  # one kind of request: one request, with every package it names
  if $ok && (( ${#plan[@]} == 1 )) && ! [[ "${plan[0]}" == search && ${#names[@]} -gt 1 ]]; then
    for w in "${names[@]}"; do [[ " ${req[*]} " == *" $w "* ]] || req+=("$w"); done
    read -ra req <<< "$(_e_pkg_req "${plan[0]}" "${req[@]}")"
  fi
  case "${E_PKG_MGR:-}" in
    pacman|apt|dnf|zypper|xbps|apk|pkg|brew) native="$E_PKG_MGR" ;;
    nix|nix-env) native=nix ;;
  esac
  if declare -f _e_on_windows &>/dev/null && _e_on_windows; then native=winget; fi
  if [[ -n "$native" && "$(_e_pkg_family "$c")" != "$native" ]]; then
    note=$(_t 'This computer uses %s, not %s.' "$native" "$c")
  fi
  if (( ${#req[@]} == 0 )) && $ok && (( ${#steps[@]} > 1 )); then
    # several requests: e runs one at a time, so it says what each one is
    echo -e "  ${CY:-}${note:+$note }$(_t 'e does these one at a time:')${C0:-}"
    w=$'\n'
    for i in "${!steps[@]}"; do
      [[ "${asked[i]}" == refresh || "$w" == *$'\n'"${steps[i]}"$'\n'* ]] && continue
      w+="${steps[i]}"$'\n'
      echo -e "    ${CB:-}e ${steps[i]}${C0:-}"
    done
    exit 1
  fi
  if (( ${#req[@]} == 0 )); then
    # the same package manager's helper, or no package manager e knows: e goes on as before
    [[ -n "$note" ]] || return 0
    echo -e "  ${CR:-}e:${C0:-} $note $(_t 'e changes installs, removals, updates and searches to %s, but not this.' "$native")"
    if declare -f _log_miss &>/dev/null; then _log_miss "${E_SAID:-${_RW[*]}}"; fi
    exit 1
  fi
  [[ "${DRY_RUN:-false}" == true ]] && args+=(-n)
  echo -e "  ${CD:-}${note:+$note }$(_t 'Reading that as: %s' "${C0:-}${req[*]}${CD:-}")${C0:-}"
  exec bash "$SELF" "${args[@]}" "${req[@]}"
}

# ── commands that aren't installed yet ──────────────────────────────────────
# A project's instructions say "make install" or "cargo build --release", and
# the command isn't on this computer: e offers to install the package that has
# it, then runs what you typed. (e os hands every command bash can't find to
# e, so this is also what typing one there does.)

# _e_missing early|brain|late ARG...: for a command line whose program isn't
# installed, E_RAW_CMD installs the package that has it and then runs the line
# (returns 0). When no package has it, e says so and stops. Returns 1 when the
# words aren't such a command line. "early" (before e reads the words) and
# "brain" (when no rule fit) take the commands in E_CMD_TABLE, early only with
# options or shell symbols. "late" (once e found no typo either: "gti" is
# git) takes any other program: a package with its name, or with options, a
# note that it isn't installed.
_e_missing() {
  local mode="$1" c w pkg="" ins sig=false known=false eng=false
  local -a pk=()
  shift
  # one quoted argument with words in it, and no | ; & < >: a sentence
  (( $# == 1 )) && [[ "$1" == *[[:space:]]* && "$1" != *[\|\;\&\<\>]* ]] && return 1
  _e_raw_split "$@" || return 1
  c="${_RW[_RI]}"
  [[ "$c" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || return 1
  _e_runnable "$c" && return 1
  [[ "$_E_RAW_NOT" == *" ${c,,} "* || "$_E_RAW_SHELL" == *" $c "* ]] && return 1
  _e_pkg_family "$c" >/dev/null && return 1
  _e_english "$c" && eng=true
  for w in "${_RW[@]:_RI+1}"; do
    case "$w" in
      -[A-Za-z0-9]*|--[A-Za-z0-9]*|..|../*) sig=true ;;
      '|'|'||'|'&&'|';'|'>'|'>>'|'<'|'2>&1'|'&>') sig=true ;;
    esac
    # "make the text bigger", "pip is broken", "make a game": words about it
    [[ "$_E_RAW_SENTENCE" == *" ${w,,} "* ]] && return 1
    $eng && [[ "${w,,}" == a ]] && return 1
  done
  (( _RI > 0 )) && sig=true
  (( $# == 1 )) && [[ "$1" == *[\|\;\&\<\>]* ]] && sig=true
  _cmd_known "$c" && known=true
  # "go build" is go, "go home" is a sentence
  if ! $sig && (( ${#_RW[@]} > _RI + 1 )) && ! _e_raw_sub_ok "$c" "${_RW[@]:_RI+1}"; then return 1; fi
  case "$mode" in
    early) $known && $sig || return 1 ;;
    brain) $known || return 1 ;;
    # an English word could be a request e didn't get ("weather")
    *)     ! $known && { $sig || ! $eng; } || return 1 ;;
  esac
  pkg=$(_cmd_pkg "$c") || pkg=""
  # a word that isn't a command e knows, and no package has it: maybe a typo
  [[ -z "$pkg" ]] && ! $known && ! $sig && return 1
  [[ -n "$pkg" ]] && pk=("$pkg")
  if [[ "$c" == docker && "${_RW[_RI+1]:-}" == compose ]] && (( ${#pk[@]} )); then
    pkg=$(_cmd_pkg docker-compose) && pk+=("$pkg")
  fi
  ins=""
  if (( ${#pk[@]} )) && ! { declare -f _e_on_windows &>/dev/null && _e_on_windows; }; then
    ins=$(_pkg install "${pk[*]}" 2>/dev/null) || ins=""
  fi
  if [[ -z "$ins" ]]; then
    echo -e "  ${CR:-}e:${C0:-} $(_t "%s isn't installed. Try: e install %s" "$c" "$c")"
    exit 1
  fi
  # docker does nothing until its service runs (NixOS turns it on in its settings)
  if [[ "${pk[*]}" == *docker* && "${E_PKG_MGR:-}" != nix* ]] && declare -f _svc &>/dev/null; then
    ins+=" && $(_svc enable docker) && $(_svc start docker)"
  fi
  # instructions that install from Flathub take it for granted, but a new
  # flatpak doesn't know Flathub yet
  if [[ "$c" == flatpak && " $* " == *" flathub "* ]]; then
    if [[ " $* " == *" --user "* ]]; then ins+=" && flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo"
    else ins+=" && sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo"; fi
  fi
  E_RAW_CMD="$ins && $(_e_argv_cmd "$@")"
  E_RAW_WHY=$(_t "%s isn't installed. This installs %s first, then runs your command." "$c" "${pk[*]}")
  E_RAW_INTENT=raw; E_RAW_TARGET=""
  return 0
}

# _e_raw ARG...: true, with the command in E_RAW_CMD, if what you typed can only
# be a command: options (-la), sudo, a program's path, VAR=value, or shell symbols
_e_raw() {
  (( $# )) || return 1
  local sig=false w c
  if (( $# == 1 )); then
    # a whole line in quotes: pipes, && and ; make it shell
    [[ "$1" == *'|'* || "$1" == *'&&'* || "$1" == *';'* || "$1" == *'$('* || "$1" == *'`'* ]] && sig=true
    # and so does writing into a file ("ls > list.txt"), but not "files > 1.5gb"
    local re='[0-9&]?>>?[[:space:]]*([^[:space:]]*/[^[:space:]]*|[^[:space:]]*\.[A-Za-z][A-Za-z0-9]{0,4})([[:space:]]|$)'
    [[ "$1" =~ $re ]] && sig=true
    # a loop or a function in quotes is shell too: "for f in *.png; do ...; done"
    re='^[[:space:]]*(for|while|until|if|case|select|function|\{|\(|\[\[|[A-Za-z_:.][A-Za-z0-9_:.]*[[:space:]]*\(\))'
    if $sig && [[ "$1" =~ $re ]]; then _e_raw_use "$@"; return; fi
  fi
  _e_raw_split "$@" || return 1
  c="${_RW[_RI]}"
  [[ "$_E_RAW_NOT" == *" ${c,,} "* ]] && return 1
  # an atomic system: "sudo dnf install vlc" can't change it, so e does it its way
  if [[ -n "${E_PKG_ATOMIC:-}" ]] && _e_pkg_family "${c##*/}" >/dev/null; then _e_pkg_foreign; fi
  if ! _e_runnable "$c"; then
    # a package manager this computer doesn't have: "sudo apt install vlc" on Arch
    if _e_pkg_family "${c##*/}" >/dev/null; then _e_pkg_foreign; fi
    # a program that isn't installed yet ("make -j4", "cmake .."): e offers it
    _e_missing early "$@"; return
  fi
  (( _RI > 0 )) && [[ -z "$_RS" ]] && sig=true
  [[ "$c" == */* ]] && sig=true
  for w in "${_RW[@]:_RI+1}"; do
    case "$w" in
      -[A-Za-z0-9]*|--[A-Za-z0-9]*) sig=true ;;
      '|'|'||'|'&&'|';'|'>'|'>>'|'<'|'2>&1'|'&>') sig=true ;;
      *=*) [[ "$w" =~ ^[A-Za-z0-9_.-]+= ]] && sig=true ;;
    esac
  done
  # "kill -9 firefox": kill only takes numbers, so e finds firefox by name instead
  if [[ "${c##*/}" == kill ]]; then
    for w in "${_RW[@]:_RI+1}"; do [[ "$w" =~ ^(-[A-Za-z0-9]+|[0-9]+|%[0-9]+)$ ]] || return 1; done
  fi
  # sudo and nothing else: "sudo find big files" is still a sentence
  if ! $sig && [[ -n "$_RS" ]]; then
    for w in "${_RW[@]:_RI+1}"; do [[ "$_E_RAW_SENTENCE" == *" ${w,,} "* ]] && return 1; done
    _e_cmd_word "$c" || ! _e_english "$c" || return 1
    sig=true
  fi
  $sig || return 1
  _e_raw_use "$@"
}

# _e_raw_use ARG...: what e runs for a command you typed, in E_RAW_CMD, what it
# does, in E_RAW_WHY, and e's name for it, in E_RAW_INTENT (raw, or launch-app
# with E_RAW_TARGET). Installs go through e's own installer (it knows this
# computer's package manager), apps open in their own window, and commands that
# only work as admin get sudo.
_e_raw_use() {
  local c a1 p act="" sum shell=false
  local -a pk=() args=()
  _e_raw_split "$@" || return 1
  c="${_RW[_RI]##*/}"; a1="${_RW[_RI+1]:-}"
  E_RAW_CMD=$(_e_argv_cmd "$@"); E_RAW_WHY=""; E_RAW_INTENT=raw; E_RAW_TARGET=""
  (( $# == 1 )) && [[ "$1" == *[\|\;\&\<\>\`]* || "$1" == *'$('* ]] && shell=true
  [[ "${DRY_RUN:-false}" == true ]] && args+=(-n)
  if [[ -z "$_RS" ]] && ! $shell; then
    # "apt install vlc", "pacman -S vlc": the same as "e install vlc", on any Linux
    case "$c:$a1" in
      apt:install|apt-get:install|dnf:install|yum:install|zypper:install|zypper:in|apk:add|pacman:-S|pacman:-Sy|pacman:-Syu) act=install ;;
      apt:remove|apt:purge|apt-get:remove|apt-get:purge|dnf:remove|dnf:erase|yum:remove|yum:erase|zypper:remove|zypper:rm|apk:del|pacman:-R|pacman:-Rs|pacman:-Rn|pacman:-Rns) act=uninstall ;;
    esac
    if [[ -n "$act" ]]; then
      for p in "${_RW[@]:_RI+2}"; do [[ "$p" == -* ]] || pk+=("$p"); done
      if (( ${#pk[@]} )); then
        echo -e "  ${CD:-}$(_t 'Reading that as: %s' "${C0:-}$act ${pk[*]}${CD:-}")${C0:-}"
        exec bash "$SELF" "${args[@]}" "$act" "${pk[@]}"
      fi
    fi
    # an app with a window: "e firefox" opens it the way "e open firefox" does,
    # and your terminal stays free
    if (( _RI == 0 )) && _e_gui_app "$c"; then
      E_RAW_CMD="nohup $E_RAW_CMD >/dev/null 2>&1 &"; E_RAW_INTENT=launch-app; E_RAW_TARGET="$c"
      return 0
    fi
    # it only works as admin: add sudo, and say so
    if (( _RI == 0 && EUID != 0 )) && _e_needs_root "$c" "$a1"; then
      E_RAW_CMD="sudo $E_RAW_CMD"; E_RAW_WHY=$(_t 'Adds sudo: %s needs admin rights for this.' "$c")
      return 0
    fi
  fi
  if sum=$(_e_whatis "$c"); then E_RAW_WHY="$c: ${sum%.}."
  else E_RAW_WHY=$(_t 'Runs this command exactly as typed.'); fi
  return 0
}

# _e_whatis NAME: the one-line summary from NAME's manual, if there is one
_e_whatis() {
  command -v whatis &>/dev/null || return 1
  local s
  s=$(whatis -l -- "$1" 2>/dev/null | head -n1) || return 1
  [[ "$s" == *" - "* ]] || return 1
  s="${s#* - }"
  [[ -n "$s" ]] && printf '%s' "$s"
}

# _e_needs_root NAME FIRST-ARG: true if this only works as admin
_e_needs_root() {
  local c="$1" a="${2:-}"
  case "$c" in
    apt|apt-get|aptitude) [[ "$a" =~ ^(install|reinstall|remove|purge|autoremove|autopurge|update|upgrade|full-upgrade|dist-upgrade|clean|autoclean|build-dep|satisfy)$ ]] ;;
    dnf|yum)  [[ "$a" =~ ^(install|reinstall|remove|erase|autoremove|update|upgrade|downgrade|distro-sync|makecache|clean|swap)$ ]] ;;
    zypper)   [[ "$a" =~ ^(install|in|remove|rm|update|up|dist-upgrade|dup|refresh|ref|patch|clean|addrepo|ar|removerepo|rr)$ ]] ;;
    pacman)   [[ "$a" =~ ^-[SRUD] && ! "$a" =~ ^-S[a-zA-Z]*[silgp] ]] ;;
    apk)      [[ "$a" =~ ^(add|del|update|upgrade|fix)$ ]] ;;
    dpkg)     [[ "$a" =~ ^(-i|--install|-r|--remove|-P|--purge|--configure)$ ]] ;;
    snap)     [[ "$a" =~ ^(install|remove|refresh|revert|enable|disable)$ ]] ;;
    mount|umount) [[ -n "$a" && "$a" != -l && "$a" != --list ]] ;;
    mkfs|mkfs.*|ufw|iptables|ip6tables|nft|fdisk|sfdisk|cfdisk|gdisk|sgdisk|parted|wipefs|mkswap|modprobe|rmmod|insmod|useradd|userdel|usermod|groupadd|groupdel|visudo|update-grub|grub-mkconfig|grub-install|mkinitcpio|update-initramfs|dracut)
      [[ "$a" != --version && "$a" != --help ]] ;;
    *) return 1 ;;
  esac
}

# _e_gui_app NAME: true if NAME opens a window (an app's .desktop file starts
# it, and not in a terminal)
_e_gui_app() {
  local n="$1" re d f
  [[ "$n" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || return 1
  re="${n//./\\.}"; re="${re//+/\\+}"
  while IFS= read -r d; do
    [[ -d "$d" ]] || continue
    while IFS= read -r f; do
      [[ -n "$f" ]] || continue
      grep -qE '^(Terminal=true|NoDisplay=true)' "$f" 2>/dev/null || return 0
    done < <(grep -rlE --include='*.desktop' "^Exec=(env [^ ]+ )*([^ ]*/)?${re}( |$)" "$d" 2>/dev/null)
  done < <(if declare -f _xdg_app_dirs &>/dev/null; then _xdg_app_dirs; else printf '%s\n' /usr/share/applications "$HOME/.local/share/applications"; fi)
  return 1
}

# ─────────────────────────────────────────────────────────────────────────────
# WHAT MAY RUN WITHOUT ASKING
# ─────────────────────────────────────────────────────────────────────────────

# _e_readonly CMD: true if every part of CMD only shows something
_e_readonly() {
  local cmd="$1" part w1 w2 w3 rest a
  local -a aw
  [[ "$cmd" == *'`'* || "$cmd" == *'$('* || "$cmd" == *sudo* || "$cmd" == *doas* ]] && return 1
  # output may only be thrown away
  rest="${cmd//2>&1/}"; rest="${rest//&>\/dev\/null/}"; rest="${rest//2>\/dev\/null/}"; rest="${rest//>\/dev\/null/}"
  [[ "$rest" == *">"* ]] && return 1
  rest="${rest//&&/;}"; rest="${rest//||/;}"; rest="${rest//|/;}"
  while [[ -n "$rest" ]]; do
    part="${rest%%;*}"; [[ "$rest" == *";"* ]] && rest="${rest#*;}" || rest=""
    read -ra aw <<< "$part"
    (( ${#aw[@]} )) || continue
    w1="${aw[0]##*/}"; w2="${aw[1]:-}"; w3="${aw[2]:-}"
    # "--version" and "--help" alone only show something, whatever the program
    (( ${#aw[@]} == 2 )) && [[ "$w2" == --version || "$w2" == --help ]] && continue
    case "$w1" in
      cat|tac|head|tail|less|more|wc|cut|tr|grep|egrep|fgrep|column|nl|fold|fmt|od|hexdump|strings|stat) ;;
      du|df|free|uptime|uname|whoami|id|who|w|last|groups|users|cal|ncal|nproc|getconf|arch) ;;
      lsblk|lsusb|lspci|lscpu|lsmod|lshw|lsof|lsb_release|ls|findmnt|blkid|locate|which|whereis|type|realpath|readlink|basename|dirname|pwd|echo|printf|printenv) ;;
      ss|netstat|ping|traceroute|tracepath|dig|nslookup|host|acpi|upower|inxi|neofetch|fastfetch|screenfetch) ;;
      ps|pgrep|pidof|pstree|top|htop|btop|vmstat|iostat|mpstat|sha256sum|sha1sum|md5sum|b2sum|cksum|diff|cmp|comm|jq|man|apropos|whatis|true|false|test|seq|apt-cache|getent) ;;
      # these write when given a file to write to
      sort)  [[ " $part " == *" -o"* || "$part" == *--output* ]] && return 1 ;;
      uniq|xxd) local -a ops=(); for a in "${aw[@]:1}"; do [[ "$a" == -* ]] || ops+=("$a"); done; (( ${#ops[@]} < 2 )) || return 1 ;;
      tree)  [[ " $part " == *" -o "* ]] && return 1 ;;
      file)  [[ " $part " == *" -C"* ]] && return 1 ;;
      rg)    [[ "$part" == *--pre* ]] && return 1 ;;
      sensors) [[ " $part " == *" -s"* ]] && return 1 ;;
      # these run whatever comes after them
      env)     for a in "${aw[@]:1}"; do [[ "$a" == -* ]] || return 1; done ;;
      command) [[ "$w2" == -v || "$w2" == -V ]] || return 1 ;;
      # these change things when told to
      hostname) for a in "${aw[@]:1}"; do [[ "$a" == -* ]] || return 1; done ;;
      date)    [[ " $part " == *" -s"* || "$part" == *--set* ]] && return 1
               for a in "${aw[@]:1}"; do [[ "$a" =~ ^[0-9]{6,}$ ]] && return 1; done ;;
      ip)      for a in "${aw[@]:1}"; do case "$a" in add|del|delete|change|replace|set|flush|append|prepend|restore|exec|up|down|attach|detach|save) return 1 ;; esac; done ;;
      ifconfig|iwconfig) local -a ops=(); for a in "${aw[@]:1}"; do [[ "$a" == -* ]] || ops+=("$a"); done; (( ${#ops[@]} < 2 )) || return 1 ;;
      find)  [[ "$part" =~ -(delete|exec|execdir|ok|okdir|fprint|fprintf|fls) ]] && return 1 ;;
      dmesg) [[ "$part" =~ [[:space:]]-[a-zA-Z]*[cCDEn] || "$part" == *--clear* ]] && return 1 ;;
      journalctl) [[ "$part" == *--vacuum* || "$part" == *--rotate* || "$part" == *--flush* ]] && return 1 ;;
      curl)  [[ "$part" =~ [[:space:]](-[a-zA-Z]*[oOdTFXK]|--output|--remote-name|--data|--upload|--form|--request|--config) ]] && return 1 ;;
      wget)  [[ "$part" == *" -q"*"-O-"* || "$part" == *" -qO-"* || "$part" == *"-O -"* ]] || return 1 ;;
      systemctl) case "$w2" in status|list-units|list-unit-files|list-timers|is-active|is-enabled|is-failed|show|cat|--failed) ;; *) return 1 ;; esac ;;
      git)   case "$w2" in
               status|log|diff|show|shortlog|blame|describe|rev-parse|ls-files) ;;
               remote) [[ -z "$w3" || "$w3" == -v || "$w3" == show || "$w3" == get-url ]] || return 1 ;;
               *) return 1 ;;
             esac ;;
      docker|podman)
             case "$w2" in
               ps|images|logs|inspect|version|info|top|port|history|search|stats) ;;
               container|image|volume|network) [[ "$w3" =~ ^(ls|list|ps|inspect|logs|history)$ ]] || return 1 ;;
               compose) [[ "$w3" =~ ^(ps|ls|logs|config|images|top|version)$ ]] || return 1 ;;
               *) return 1 ;;
             esac ;;
      kubectl) [[ "$w2" =~ ^(get|describe|logs|top|version|explain|api-resources|cluster-info)$ ]] || return 1 ;;
      apt)   case "$w2" in list|show|search|policy) ;; *) return 1 ;; esac ;;
      dpkg)  case "$w2" in -l|-L|-s|-S|--list|--listfiles|--status|--search) ;; *) return 1 ;; esac ;;
      pacman) [[ "$w2" == -Q* || "$w2" == -Ss* || "$w2" == -Si* ]] || return 1 ;;
      rpm)   [[ "$w2" == -q* ]] || return 1 ;;
      dnf|yum|zypper|brew|flatpak|snap) case "$w2" in list|info|search|se|show|--version) ;; *) return 1 ;; esac ;;
      nmcli) local nre='^[[:space:]]*nmcli[[:space:]]+(-[a-z]+[[:space:]]+)*((general|g)([[:space:]]+(status|permissions))?|(device|dev|d)([[:space:]]+(status|show([[:space:]]+[^[:space:]]+)?|wifi([[:space:]]+list)?))?|(connection|con|c)([[:space:]]+(show|list)([[:space:]]+[^[:space:]]+)?)?|(radio|r)([[:space:]]+(all|wifi|wwan))?)[[:space:]]*$'
             [[ "$part" =~ $nre ]] || return 1 ;;
      wpctl) [[ "$w2" == status || "$w2" == get-volume || "$w2" == inspect ]] || return 1 ;;
      pactl) [[ "$w2" == list || "$w2" == info || "$w2" == get-* ]] || return 1 ;;
      *) return 1 ;;
    esac
  done
  return 0
}

# ─────────────────────────────────────────────────────────────────────────────
# WHAT E WON'T RUN, AND WHAT GETS A WARNING FIRST
# ─────────────────────────────────────────────────────────────────────────────

# the words of a command line as the shell splits them, one per line: a shell
# symbol comes as \037 and the symbol, and a word with an unquoted * ? or [ in
# it (a pattern the shell expands) comes with \036 in front
_E_SPLIT_AWK='
function emit() { if (has || tok != "") print (g ? "\036" : "") tok; tok = ""; has = 0; g = 0 }
{ s = s (NR > 1 ? "\n" : "") $0 }
END {
  n = length(s); tok = ""; has = 0; g = 0; q = ""
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1)
    if (q == q1) { if (c == q1) q = ""; else tok = tok c; continue }
    if (q == "\"") {
      if (c == "\"") q = ""
      else if (c == "\\" && i < n) { i++; tok = tok substr(s, i, 1) }
      else tok = tok c
      continue
    }
    if (c == q1 || c == "\"") { q = c; has = 1; continue }
    if (c == "\\" && i < n) { i++; tok = tok substr(s, i, 1); has = 1; continue }
    if (c == " " || c == "\t" || c == "\n") { emit(); continue }
    if (index(";&|<>()", c)) {
      emit(); op = c
      while (i < n && index(";&|<>", substr(s, i + 1, 1))) { i++; op = op substr(s, i, 1) }
      print "\037" op
      continue
    }
    if (index("*?[", c)) g = 1
    tok = tok c; has = 1
  }
  emit()
}'

# _dg LEVEL WHY: keep the worst thing found (2: e won't run it, 1: a warning)
_dg() { if (( $1 > _DLVL )); then _DLVL=$1; E_DANGER="$2"; fi; }

# a path as e would show it: ~/notes.txt, "your home folder"
_e_dg_show() {
  if declare -f _human_path &>/dev/null; then _human_path "$1"; else printf '%s' "$1"; fi
}

# _e_dg_path WORD PATTERN: the folder or file a word means, with ~ and $HOME
# filled in. For a pattern that takes everything ("~/*") it is the folder.
_e_dg_path() {
  local t="$1"
  # shellcheck disable=SC2088  # a ~ as typed in the command, not one to expand here
  case "$t" in "~"|"~/"*) t="$HOME${t#\~}" ;; esac
  t="${t//\$\{HOME\}/$HOME}"; t="${t//\$HOME/$HOME}"; t="${t//\$\{PWD\}/$PWD}"; t="${t//\$PWD/$PWD}"
  while [[ "$t" == */ && "$t" != / ]]; do t="${t%/}"; done
  if [[ "$2" == true ]]; then
    case "$t" in
      '*'|'.*'|'*.*'|'{*,.*}') t=. ;;
      */'*'|*/'.*'|*/'*.*'|*/'{*,.*}') t="${t%/*}"; [[ -n "$t" ]] || t=/ ;;
    esac
  fi
  [[ "$t" == /* ]] || t="$PWD/$t"
  if command -v realpath &>/dev/null; then t=$(realpath -m -- "$t" 2>/dev/null) || true; fi
  printf '%s' "$t"
}

# _e_dg_never PATH: true for the folders a computer can't do without, and your home
_e_dg_never() {
  local p="${1%/}" h
  [[ -n "$p" ]] || p=/
  h=$(realpath -m -- "$HOME" 2>/dev/null) || h="$HOME"
  [[ "$p" == "${h%/}" || "$p" == "${HOME%/}" ]] && return 0
  case "$p" in
    /|/bin|/boot|/dev|/etc|/home|/lib|/lib32|/lib64|/libx32|/media|/mnt|/nix|/opt|/proc|/root|/run|/sbin|/snap|/srv|/sys|/usr|/var|/efi|/boot/efi) return 0 ;;
    /usr/bin|/usr/sbin|/usr/lib|/usr/lib32|/usr/lib64|/usr/libexec|/usr/share|/usr/local|/usr/include|/var/lib|/nix/store) return 0 ;;
    /[a-z]) return 0 ;;   # a whole drive in Git Bash on Windows (/c)
  esac
  return 1
}

# _e_disk_busy /dev/X: true if the system runs from X or one of its partitions
_e_disk_busy() {
  local d="$1" dev mp _r
  while read -r dev mp _r; do
    [[ "$dev" == "$d"* ]] || continue
    case "$mp" in /|/boot|/boot/*|/efi|/nix|/nix/*|/usr|/home|/var) return 0 ;; esac
  done < "${E_PROC_MOUNTS:-/proc/mounts}"
  [[ -n "${E_PROC_MOUNTS:-}" ]] && return 1
  # swap in use, and what sits on it through LVM or encryption
  grep -q "^$d" /proc/swaps 2>/dev/null && return 0
  command -v lsblk &>/dev/null &&
    lsblk -nrpo MOUNTPOINT -- "$d" 2>/dev/null | grep -qxE '/|/boot(/.*)?|/efi|/nix|/usr|/home|/var|\[SWAP\]'
}

# _e_dg_disk WORD: true if WORD is a disk; writing to it erases it
_e_dg_disk() {
  local t="$1" d n base="" info=""
  [[ "$t" == /dev/* ]] || return 1
  d=$(readlink -f -- "$t" 2>/dev/null) || d=""
  [[ -n "$d" ]] || d="$t"
  n="${d#/dev/}"
  [[ "$n" =~ ^(sd[a-z]+|hd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+|md[0-9]+|dm-[0-9]+|loop[0-9]+|zram[0-9]+|mapper/.+|disk/by-.+)(p?[0-9]+)?$ ]] || return 1
  if _e_disk_busy "$d"; then
    _dg 2 "$(_t 'It would erase %s, the disk this computer runs from.' "$t")"
    return 0
  fi
  if [[ "$n" =~ ^(nvme[0-9]+n[0-9]+|mmcblk[0-9]+)(p[0-9]+)?$ || "$n" =~ ^([shvx]+d[a-z]+)[0-9]*$ ]]; then base="${BASH_REMATCH[1]}"; fi
  [[ -n "$base" && -e "${E_SYS_BLOCK:-/sys/block}/$base" ]] && declare -f _e_drive_info &>/dev/null && info=$(_e_drive_info "$base" 2>/dev/null)
  _dg 1 "$(_t 'Erases everything on %s.' "$t${info:+ ($info)}")"
  return 0
}

# _e_dg_write OP WORD: writing into WORD with > or tee
_e_dg_write() {
  local t="$2" p
  case "$t" in /dev/null|/dev/stdout|/dev/stderr|/dev/tty*|/dev/fd/*|/dev/pts/*) return 0 ;; esac
  _e_dg_disk "$t" && return 0
  p=$(_e_dg_path "$t" false)
  case "$p" in
    /etc/passwd|/etc/shadow|/etc/group|/etc/gshadow|/etc/sudoers)
      [[ "$1" == *'>>'* ]] || { _dg 2 "$(_t 'It would empty %s, and nobody could log in.' "$p")"; return 0; } ;;
    /proc/sysrq-trigger) _dg 1 "$(_t 'Can crash or restart the computer at once.')"; return 0 ;;
    /etc/*|/boot/*|/usr/*) _dg 1 "$(_t 'Changes a system file: %s.' "$p")"; return 0 ;;
  esac
  [[ "$1" != *'>>'* && -f "$p" && -s "$p" ]] && _dg 1 "$(_t 'Replaces what is in %s.' "$t")"
  return 0
}

# "a.txt, b.txt and 3 more"
_e_dg_list() {
  local n=$# s="$1"
  (( n == 2 )) && s=$(_t '%s and %s' "$1" "$2")
  (( n > 2 )) && s=$(_t '%s, %s and %s more' "$1" "$2" "$((n - 2))")
  printf '%s' "$s"
}

# _e_dg_cmd: one simple command (words in _DW, pattern flags in _DG, writes in _DR)
_e_dg_cmd() {
  local -a w=("${_DW[@]}") g=("${_DG[@]}")
  local i=0 n=${#_DW[@]} c a r p sudo=false rec=false nopres=false dashdash=false listing=false del=false filt=false
  local -a tg=() tgg=() ops=()
  for r in "${_DR[@]}"; do _e_dg_write "${r%%$'\t'*}" "${r#*$'\t'}"; done
  # VAR=value, sudo and the like come before the program
  while (( i < n )); do
    case "${w[i]##*/}" in
      sudo|doas) sudo=true; i=$((i + 1))
                 while (( i < n )) && [[ "${w[i]}" == -* ]]; do
                   case "${w[i]}" in -u|-g|-h|-p|-C|-D|-R|-T|-U|-r|-t) i=$((i + 1)) ;; esac
                   i=$((i + 1))
                 done; continue ;;
      command|exec|nohup|time|builtin) i=$((i + 1)); continue ;;
      env)       i=$((i + 1)); while (( i < n )) && [[ "${w[i]}" == -* || "${w[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do i=$((i + 1)); done; continue ;;
      nice|ionice) i=$((i + 1)); while (( i < n )) && [[ "${w[i]}" == -* ]]; do [[ "${w[i]}" =~ ^-(n|c|p)$ ]] && i=$((i + 1)); i=$((i + 1)); done; continue ;;
      xargs)     i=$((i + 1)); while (( i < n )) && [[ "${w[i]}" == -* ]]; do i=$((i + 1)); done; continue ;;
    esac
    [[ "${w[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] && { i=$((i + 1)); continue; }
    break
  done
  (( i < n )) || { _DC=""; return 0; }
  c="${w[i]##*/}"; _DC="$c"; i=$((i + 1))
  local first=$i
  # what came before in this pipeline: curl ... | sh
  if [[ -n "$_DNET" && "$c" =~ ^(sh|bash|zsh|dash|ksh|fish|python|python3|perl|ruby|node)$ ]]; then
    _dg 1 "$(_t 'Runs a script from the internet without showing it first.')"
  fi
  # the words after the program: options, and what it works on
  for (( ; i < n; i++ )); do
    a="${w[i]}"
    if ! $dashdash && [[ "$a" == -- ]]; then dashdash=true; continue; fi
    if ! $dashdash && [[ "$a" == -* && "$a" != - ]]; then ops+=("$a"); continue; fi
    tg+=("$a"); tgg+=("${g[i]}")
  done
  for a in "${ops[@]}"; do
    [[ "$a" == --recursive || "$a" =~ ^-[a-zA-Z]*[rR] ]] && rec=true
    [[ "$a" == --no-preserve-root ]] && nopres=true
  done
  case "$c" in
    rm)
      $nopres && _dg 2 "$(_t 'It would delete everything on this computer.')"
      for (( a=0; a < ${#tg[@]}; a++ )); do
        p=$(_e_dg_path "${tg[a]}" "${tgg[a]}")
        $rec && _e_dg_never "$p" && _dg 2 "$(_t 'It would delete everything in %s.' "$(_e_dg_show "$p")")"
      done
      (( ${#tg[@]} )) || return 0
      if $rec; then _dg 1 "$(_t 'Deletes %s and everything in it. Deleted files skip the trash.' "$(_e_dg_list "${tg[@]}")")"
      else _dg 1 "$(_t 'Deletes %s. Deleted files skip the trash.' "$(_e_dg_list "${tg[@]}")")"; fi ;;
    chmod|chown|chgrp)
      # the first word is the mode or the owner, the rest is what changes
      (( ${#tg[@]} > 1 )) || return 0
      for (( a=1; a < ${#tg[@]}; a++ )); do
        p=$(_e_dg_path "${tg[a]}" "${tgg[a]}")
        if $rec && _e_dg_never "$p" && [[ "$p" != "$(realpath -m -- "$HOME" 2>/dev/null || echo "$HOME")" ]]; then
          _dg 2 "$(_t 'It would change everything in %s, and the computer could stop working.' "$p")"
        elif $rec; then _dg 1 "$(_t 'Changes %s and everything in it.' "${tg[a]}")"; fi
      done ;;
    mv)
      (( ${#tg[@]} > 1 )) || return 0
      for (( a=0; a < ${#tg[@]} - 1; a++ )); do
        p=$(_e_dg_path "${tg[a]}" "${tgg[a]}")
        _e_dg_never "$p" && _dg 2 "$(_t 'It would move %s away, and the computer could stop working.' "$(_e_dg_show "$p")")"
      done
      _e_dg_write '>' "${tg[-1]}" ;;
    cp|install) (( ${#tg[@]} > 1 )) && _e_dg_write '>' "${tg[-1]}" ;;
    tee) for a in "${ops[@]}"; do [[ "$a" == -a || "$a" == --append ]] && return 0; done
         for a in "${tg[@]}"; do _e_dg_write '>' "$a"; done ;;
    dd)  for a in "${tg[@]}"; do [[ "$a" == of=* ]] && _e_dg_write '>' "${a#of=}"; done ;;
    mkfs|mkfs.*|mke2fs|mkswap|wipefs|blkdiscard|fdisk|sfdisk|cfdisk|gdisk|sgdisk|parted|shred|cryptsetup)
      for a in "${ops[@]}" "${tg[@]}"; do [[ "$a" =~ ^(-l|--list|print|-p|--print)$ ]] && listing=true; done
      [[ "$c" =~ ^(fdisk|sfdisk|gdisk|sgdisk|parted)$ ]] && $listing && return 0
      [[ "$c" == cryptsetup && ! " ${tg[*]} " =~ \ (luksFormat|erase|luksErase|reencrypt)\  ]] && return 0
      for a in "${tg[@]}"; do
        _e_dg_disk "$a" && continue
        [[ "$c" == shred ]] && _dg 1 "$(_t 'Destroys %s for good.' "$a")"
      done ;;
    find)
      # the folders come first, then the tests: find ~ -name '*.tmp' -delete
      local -a starts=()
      for (( a=first; a < n; a++ )); do
        [[ "${w[a]}" == -* || "${w[a]}" == '(' || "${w[a]}" == '!' ]] && break
        starts+=("${w[a]}")
      done
      for a in "${ops[@]}"; do
        case "$a" in
          -delete) del=true ;;
          -exec|-execdir|-ok|-okdir) [[ " ${tg[*]} " =~ \ (rm|shred|unlink)\  ]] && del=true ;;
          -name|-iname|-path|-ipath|-regex|-iregex|-type|-size|-mtime|-mmin|-atime|-amin|-ctime|-cmin|-newer|-user|-group|-empty|-perm|-wholename|-iwholename|-links|-inum|-samefile|-lname|-ilname) filt=true ;;
        esac
      done
      $del || return 0
      (( ${#starts[@]} )) || starts=(.)
      if ! $filt; then
        p=$(_e_dg_path "${starts[0]}" false)
        _e_dg_never "$p" && { _dg 2 "$(_t 'It would delete everything in %s.' "$(_e_dg_show "$p")")"; return 0; }
      fi
      _dg 1 "$(_t 'Deletes every file it finds.')" ;;
    kill)
      # kill -9 -1 stops every program; as admin, kill 1 stops the computer
      for a in "${ops[@]:1}" "${tg[@]}"; do
        if [[ "$a" == -1 ]] || { $sudo && [[ "$a" == 1 ]]; }; then
          if $sudo || (( EUID == 0 )); then _dg 2 "$(_t 'It would stop every program on the computer.')"
          else _dg 1 "$(_t 'Stops every program you are running.')"; fi
        fi
      done ;;
    killall5) _dg 1 "$(_t 'Stops every program you are running.')" ;;
    shutdown) [[ " ${ops[*]} " == *" -c "* ]] && return 0
              if [[ " ${ops[*]} " == *" -r "* || " ${ops[*]} " == *" --reboot "* ]]; then _dg 1 "$(_t 'Restarts the computer.')"
              else _dg 1 "$(_t 'Turns the computer off.')"; fi ;;
    reboot) _dg 1 "$(_t 'Restarts the computer.')" ;;
    poweroff|halt) _dg 1 "$(_t 'Turns the computer off.')" ;;
    init|telinit) [[ "${tg[0]:-}" == 0 ]] && _dg 1 "$(_t 'Turns the computer off.')"
                  [[ "${tg[0]:-}" == 6 ]] && _dg 1 "$(_t 'Restarts the computer.')" ;;
    systemctl|loginctl)
      case "${tg[0]:-}" in
        poweroff|halt) _dg 1 "$(_t 'Turns the computer off.')" ;;
        reboot|kexec|soft-reboot) _dg 1 "$(_t 'Restarts the computer.')" ;;
      esac ;;
    crontab) [[ " ${ops[*]} " == *" -r "* ]] && _dg 1 "$(_t 'Deletes all your scheduled tasks.')" ;;
    git)
      # git -C folder reset --hard: the first word that isn't an option is what git does
      local sub="${tg[0]:-}"
      [[ " ${ops[*]} " == *" -C "* || " ${ops[*]} " == *" -c "* ]] && sub="${tg[1]:-}"
      case "$sub" in
        reset)    [[ " ${ops[*]} " == *" --hard "* ]] && _dg 1 "$(_t 'Throws away changes git has not saved.')" ;;
        clean)    [[ " ${ops[*]} " =~ \ -[a-zA-Z]*f ]] && _dg 1 "$(_t 'Deletes files git does not track.')" ;;
        checkout) [[ " ${tg[*]} " == *" . "* ]] || $dashdash && _dg 1 "$(_t 'Throws away changes git has not saved.')" ;;
        restore)  [[ " ${ops[*]} " == *" --staged "* ]] || _dg 1 "$(_t 'Throws away changes git has not saved.')" ;;
        push)     [[ " ${ops[*]} " =~ \ (-f|--force|--force-with-lease)(=|\ ) || " ${tg[*]} " == *" +"* ]] && _dg 1 "$(_t 'Replaces the history on the server.')" ;;
        branch)   [[ " ${ops[*]} " == *" -D "* ]] && _dg 1 "$(_t 'Deletes a branch, even work that is only on it.')" ;;
        stash)    [[ "${tg[1]:-}" == clear || "${tg[1]:-}" == drop ]] && _dg 1 "$(_t 'Throws away changes git has not saved.')" ;;
      esac ;;
    iptables|ip6tables) [[ " ${ops[*]} " =~ \ (-F|--flush|-X)\  ]] && _dg 1 "$(_t 'Removes all firewall rules.')" ;;
    ufw) [[ "${tg[0]:-}" == reset || "${tg[0]:-}" == disable ]] && _dg 1 "$(_t 'Turns off the firewall.')" ;;
    nft) [[ "${tg[0]:-}" == flush ]] && _dg 1 "$(_t 'Removes all firewall rules.')" ;;
    userdel|deluser) (( ${#tg[@]} )) && _dg 1 "$(_t 'Deletes the user %s.' "${tg[-1]}")" ;;
    truncate) [[ " ${ops[*]} ${tg[*]} " =~ \ (-s\ ?0|--size=0)\  ]] && _dg 1 "$(_t 'Empties %s.' "$(_e_dg_list "${tg[@]}")")" ;;
  esac
  return 0
}

# _e_danger CMD: 0 if fine; 1 with E_DANGER if it deserves a warning; 2 with
# E_DANGER if e won't run it at all
_e_danger() {
  E_DANGER=""; _DLVL=0
  local line="$1" sq fb re i n tk op nx
  # a fork bomb: a function that starts two copies of itself
  sq="${line//[[:space:]]/}"
  if [[ "$sq" =~ ([A-Za-z_:.][A-Za-z0-9_:.]*)\(\)\{ ]]; then
    fb="${BASH_REMATCH[1]}"
    [[ "$sq" == *"$fb|$fb"* ]] && _dg 2 "$(_t 'It would start copies of itself until the computer freezes.')"
  fi
  re='(sh|bash|zsh|dash|python3?)[[:space:]]+(<\(|-c[[:space:]]+["'\'']?\$\()[[:space:]]*(curl|wget)'
  [[ "$line" =~ $re ]] && _dg 1 "$(_t 'Runs a script from the internet without showing it first.')"
  local -a toks=()
  mapfile -t toks < <(printf '%s\n' "$line" | awk -v q1="'" "$_E_SPLIT_AWK")
  n=${#toks[@]}
  _DW=(); _DG=(); _DR=(); _DNET=""; _DC=""
  for (( i=0; i <= n; i++ )); do
    if (( i == n )); then tk=$'\037;'; else tk="${toks[i]}"; fi
    if [[ "$tk" == $'\037'* ]]; then
      op="${tk#$'\037'}"
      if [[ "$op" == *[\<\>]* ]]; then
        nx="${toks[i+1]:-}"; nx="${nx#$'\036'}"
        # writing: > file, >> file, &> file (not >&2, and not < reading)
        [[ "$op" != *'<'* && "$op" != *'>&' && "$nx" != $'\037'* ]] && _DR+=("$op"$'\t'"$nx")
        [[ "$nx" != $'\037'* ]] && i=$((i + 1))
        continue
      fi
      (( ${#_DW[@]} )) && _e_dg_cmd
      # a pipe keeps what came before it: curl ... | sh
      if [[ "$op" == '|' || "$op" == '|&' ]]; then [[ "$_DC" == curl || "$_DC" == wget ]] && _DNET=1
      else _DNET=""; fi
      _DW=(); _DG=(); _DR=()
      continue
    fi
    # 2>/dev/null: the 2 is not a word of the command
    [[ "$tk" =~ ^[0-9]+$ && "${toks[i+1]:-}" == $'\037'[\<\>]* ]] && continue
    if [[ "$tk" == $'\036'* ]]; then _DW+=("${tk#$'\036'}"); _DG+=(true)
    else _DW+=("$tk"); _DG+=(false); fi
  done
  return "$_DLVL"
}

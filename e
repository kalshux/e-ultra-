#!/usr/bin/env bash
# e ultra: plain-English commands for the Linux terminal
# https://github.com/kalshux/e-ultra-
# Usage: e <anything you'd say out loud>

# the version: a new release changes only this line
VERSION="2.1"

# e needs bash 4.4 or newer; a Mac comes with 3.2 (written so any shell can read it)
case "${BASH_VERSION:-}" in
  ""|[0-3].*|4.[0-3].*)
    echo "e ultra needs bash 4.4 or newer (this is ${BASH_VERSION:-not bash})." >&2
    echo "  On a Mac: brew install bash  Anywhere else: install bash with your package manager." >&2
    exit 1 ;;
esac
# sh on Fedora and Arch is bash, in its POSIX mode: e runs as plain bash
case ":${SHELLOPTS:-}:" in *:posix:*) set +o posix ;; esac
set -euo pipefail
HISTORY_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/e-ultra/history"
MISSES_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/e-ultra/misses"
E_HOOK="${E_HOOK:-}"
SELF="$0"
_TTY=""; { : >/dev/tty; } 2>/dev/null && _TTY="/dev/tty" || true
if [[ -n "$_TTY" ]]; then exec 3>"$_TTY"; else exec 3>&2; fi

C0='\033[0m'; CG='\033[32m'; CY='\033[33m'; CR='\033[31m'
CL='\033[38;5;117m'; CD='\033[2m'; CB='\033[1m'

# ─────────────────────────────────────────────────────────────────────────────
# UI HELPERS
# ─────────────────────────────────────────────────────────────────────────────
_H="──────────────────────────────────────────────────"   # 50 dashes → box inner=50

# _tty_read VAR [default]  — reads from /dev/tty if available, else stdin
_tty_read() {
  local -n _r="$1"; local _d="${2:-}"
  { read -r _r < /dev/tty; } 2>/dev/null \
    || { read -r _r 2>/dev/null; } \
    || _r="$_d"
  [[ -z "$_r" ]] && _r="$_d" || true
}

# _log_miss WORDS  — notes a request e didn't understand; the last 500 stay
_log_miss() {
  [[ -n "${1// /}" ]] || return 0
  mkdir -p "${MISSES_FILE%/*}" 2>/dev/null || return 0
  echo "$(date +%F) | $1" >> "$MISSES_FILE" 2>/dev/null || return 0
  if (( $(wc -l < "$MISSES_FILE") > 500 )); then
    tail -n 500 "$MISSES_FILE" > "$MISSES_FILE.new" && mv -f "$MISSES_FILE.new" "$MISSES_FILE"
  fi
  return 0
}

# helper_box TITLE PROMPT item...  →  echoes selected 1-based index or 0
helper_box() {
  local title="$1" prompt="$2"; shift 2
  local -a items=("$@"); local n=${#items[@]}

  if command -v dialog &>/dev/null && [[ -t 0 && -n "$_TTY" ]]; then
    local da=()
    for i in "${!items[@]}"; do da+=("$((i+1))" "${items[$i]}"); done
    local sel
    sel=$(dialog --clear --title " $title " --menu "$prompt" 20 62 "$n" \
          "${da[@]}" 2>&1 > "$_TTY") && echo "$sel" || echo "0"
    clear > "$_TTY"; return
  fi

  if command -v whiptail &>/dev/null && [[ -t 0 && -n "$_TTY" ]]; then
    local wa=()
    for i in "${!items[@]}"; do wa+=("$((i+1))" "${items[$i]}"); done
    local sel
    sel=$(whiptail --title " $title " --menu "$prompt" 20 62 "$n" \
          "${wa[@]}" 2>&1 > "$_TTY") && echo "$sel" || echo "0"; return
  fi

  local w=42 it hl dw
  for it in "${items[@]}"; do dw=$(_dw "$it"); (( dw > w )) && w=$dw; done
  dw=$(_dw "$title");  (( dw > w + 4 )) && w=$(( dw - 4 ))
  dw=$(_dw "$prompt"); (( dw > w + 4 )) && w=$(( dw - 4 ))
  printf -v hl '%*s' $(( w + 8 )) ''; hl=${hl// /─}
  {
    echo -e "\n  ${CL}╭${hl}╮${C0}"
    printf "  ${CL}│${C0}  ${CB}%s${C0}  ${CL}│${C0}\n" "$(_pad "$title" $(( w + 4 )))"
    echo -e "  ${CL}├${hl}┤${C0}"
    printf "  ${CL}│${C0}  ${CD}%s${C0}  ${CL}│${C0}\n" "$(_pad "$prompt" $(( w + 4 )))"
    echo -e "  ${CL}├${hl}┤${C0}"
    for i in "${!items[@]}"; do
      printf "  ${CL}│${C0}  ${CG}%-4s${C0}%s  ${CL}│${C0}\n"  "$((i+1)))" "$(_pad "${items[$i]}" "$w")"
    done
    printf "  ${CL}│${C0}  ${CD}%-4s%s${C0}  ${CL}│${C0}\n"  "q)" "$(_pad "$(_t cancel)" "$w")"
    echo -e "  ${CL}╰${hl}╯${C0}"
    printf "\n  %s" "$(_t 'Choose [1-%d/q]: ' "$n")"
  } >&3

  local sel tries=0
  while true; do
    _tty_read sel "0"
    sel="${sel//[[:space:]]/}"
    if [[ "$sel" == [qQ] || "$sel" == "0" ]]; then
      echo "0"; return
    elif [[ "$sel" =~ ^[0-9]+$ ]] && (( 10#$sel >= 1 && 10#$sel <= n )); then
      echo "$(( 10#$sel ))"; return
    fi
    # bad input: ask again instead of quietly closing the menu
    (( ++tries >= 5 )) && { echo "0"; return; }
    printf "  ${CR}%s${C0}  %s" "$(_t 'Pick a number from 1 to %d.' "$n")" "$(_t 'Choose [1-%d/q]: ' "$n")" >&3
  done
}

# ask_input PROMPT  →  echoes user input (empty on cancel)
ask_input() {
  local prompt="$1"

  if command -v dialog &>/dev/null && [[ -t 0 && -n "$_TTY" ]]; then
    local v
    v=$(dialog --clear --title " e ultra " --inputbox "$prompt" 8 56 "" \
        2>&1 > "$_TTY") && echo "$v" || echo ""
    clear > "$_TTY"; return
  fi

  if command -v whiptail &>/dev/null && [[ -t 0 && -n "$_TTY" ]]; then
    local v
    v=$(whiptail --title " e ultra " --inputbox "$prompt" 8 56 "" \
        2>&1 > "$_TTY") && echo "$v" || echo ""; return
  fi

  {
    echo -e "\n  ${CL}╭${_H}╮${C0}"
    printf "  ${CL}│${C0}  ${CB}%-46s${C0}  ${CL}│${C0}\n"  "e ultra"
    echo -e "  ${CL}├${_H}┤${C0}"
    printf "  ${CL}│${C0}  ${CD}%s${C0}  ${CL}│${C0}\n"  "$(_pad "$prompt" 46)"
    echo -e "  ${CL}╰${_H}╯${C0}"
    printf "  ${CG}▶${C0} "
  } >&3
  local v; _tty_read v ""
  [[ "$v" == "q" ]] && v=""
  echo "$v"
}

# ─────────────────────────────────────────────────────────────────────────────
# LIB MODULES  (sourced here so they share UI helpers + color vars)
# ─────────────────────────────────────────────────────────────────────────────
# follow symlinks, so /usr/bin/e -> /usr/share/e-ultra/e still finds lib/
_E_SELF="${BASH_SOURCE[0]}"
while [[ -L "$_E_SELF" ]]; do
  _E_LINK="$(readlink "$_E_SELF")"
  [[ "$_E_LINK" == /* ]] && _E_SELF="$_E_LINK" || _E_SELF="$(dirname "$_E_SELF")/$_E_LINK"
done
_E_LIB_DIR="$(cd "$(dirname "$_E_SELF")" && pwd)/lib"
# shellcheck source=lib/i18n.sh
[[ -f "${_E_LIB_DIR}/i18n.sh" ]] && source "${_E_LIB_DIR}/i18n.sh" || { _t() { local f="$1"; shift; printf -- "$f" "$@"; }; _dw() { echo "${#1}"; }; _pad() { printf '%-*s' "$2" "$1"; }; _is_yes() { [[ "${1,,}" == y* ]]; }; _detect_lang() { :; }; _lang_load() { :; }; _lang_ok() { false; }; declare -A TR=(); }
# shellcheck source=lib/distro.sh
[[ -f "${_E_LIB_DIR}/distro.sh"  ]] && source "${_E_LIB_DIR}/distro.sh"  || true
# shellcheck source=lib/apps.sh
[[ -f "${_E_LIB_DIR}/apps.sh"    ]] && source "${_E_LIB_DIR}/apps.sh"    || true
# shellcheck source=lib/images.sh
[[ -f "${_E_LIB_DIR}/images.sh"  ]] && source "${_E_LIB_DIR}/images.sh"  || true
# shellcheck source=lib/codegen.sh
[[ -f "${_E_LIB_DIR}/codegen.sh" ]] && source "${_E_LIB_DIR}/codegen.sh" || true
# shellcheck source=lib/settings.sh
[[ -f "${_E_LIB_DIR}/settings.sh" ]] && source "${_E_LIB_DIR}/settings.sh" || true
# shellcheck source=lib/pkgnames.sh
[[ -f "${_E_LIB_DIR}/pkgnames.sh" ]] && source "${_E_LIB_DIR}/pkgnames.sh" || true
# shellcheck source=lib/raw.sh
[[ -f "${_E_LIB_DIR}/raw.sh" ]] && source "${_E_LIB_DIR}/raw.sh" || true
# shellcheck source=lib/configs.sh
[[ -f "${_E_LIB_DIR}/configs.sh" ]] && source "${_E_LIB_DIR}/configs.sh" || true
# shellcheck source=lib/nixos.sh
[[ -f "${_E_LIB_DIR}/nixos.sh" ]] && source "${_E_LIB_DIR}/nixos.sh" || true
# shellcheck source=lib/android.sh
[[ -f "${_E_LIB_DIR}/android.sh" ]] && source "${_E_LIB_DIR}/android.sh" || true
# shellcheck source=lib/sources.sh
[[ -f "${_E_LIB_DIR}/sources.sh" ]] && source "${_E_LIB_DIR}/sources.sh" || true
# shellcheck source=lib/selfupdate.sh
[[ -f "${_E_LIB_DIR}/selfupdate.sh" ]] && source "${_E_LIB_DIR}/selfupdate.sh" || true
# shellcheck source=lib/everyday.sh
[[ -f "${_E_LIB_DIR}/everyday.sh" ]] && source "${_E_LIB_DIR}/everyday.sh" || true
# shellcheck source=lib/plugins.sh
[[ -f "${_E_LIB_DIR}/plugins.sh" ]] && source "${_E_LIB_DIR}/plugins.sh" || true
# shellcheck source=lib/windows.sh
[[ -f "${_E_LIB_DIR}/windows.sh" ]] && source "${_E_LIB_DIR}/windows.sh" || true
# shellcheck source=lib/cepro.sh
[[ -f "${_E_LIB_DIR}/cepro.sh" ]] && source "${_E_LIB_DIR}/cepro.sh" || true
settings_load
_ui="${E_LANG:-${E_SET[lang]:-auto}}"
[[ "$_ui" == auto ]] && _ui=$(_lang_from_env 2>/dev/null || echo en)
_lang_ok "$_ui" || _ui=en
_lang_load "$_ui" || _lang_load en

show_help() {
  if [[ -n "${TR[__help__]-}" ]]; then local h="${TR[__help__]}"; echo "${h//\{v\}/$VERSION}"; return; fi
  cat <<HELP
e ${VERSION}: say what you want, e finds the command.

  e what's eating my ram           e install vlc
  e how much space do i have       e remove vlc
  e find pdfs bigger than 5mb      e update everything
  e find photos from this week     e is git installed
  e what's my ip                   e restart bluetooth
  e am i online                    e close firefox
  e battery                        e open firefox
  e about this computer            e extract backup.tar.gz
  e move notes.txt to documents    e delete temp files in downloads
  e turn the volume up             e take a screenshot
  e what's my wifi password        e set a timer for 5 minutes
  e find duplicate files           e what's the weather
  e burn linux.iso to usb          e install obs studio
  e go to workspace 3              e turn on night light

  e            open the menu
  e ultra      settings: what to ask about, simplify level and more
  e -n ...     show the command without running it
  e ai ...     ask an AI for the command (Claude Code or Ollama)
  e --history  list what you ran before
  e --misses   list what e didn't understand (kept only on this computer)
  e --version  print the version
  e --update   update e ultra to the newest version

Anything that installs, deletes, closes programs or restarts asks first.
HELP
}

case "${1:-}" in
  ultra|settings|--settings|config|preferences)
    shift; settings_main "$@"; exit $? ;;
esac

# set when e reads a request again in words it knows (lib/brain.sh)
E_GUESSED="${E_BRAIN_PASS:-}"; unset E_BRAIN_PASS

DRY_RUN=false
case "${1:-}" in
  --version)      echo "e ${VERSION}"; exit 0 ;;
  -h|--help|help) show_help; exit 0 ;;
  --history)      cat "$HISTORY_FILE" 2>/dev/null || _t '(no history yet)'; echo; exit 0 ;;
  --misses)
    if [[ "${2:-}" == clear ]]; then : > "$MISSES_FILE" 2>/dev/null; _t 'Cleared.'; echo; exit 0; fi
    if [[ -s "$MISSES_FILE" ]]; then
      cat "$MISSES_FILE"; echo
      _t 'This list is only on this computer. To help e learn these, send it in an issue: %s' "https://github.com/kalshux/e-ultra-/issues"; echo
    else
      _t "(nothing yet: requests e doesn't understand are listed here)"; echo
    fi
    exit 0 ;;
  --refresh-apps) _apps_force_refresh; exit 0 ;;
  -n|--dry-run)   DRY_RUN=true; shift ;;
esac
[[ "${1:-}" == --update ]] && set -- update yourself

if [[ $# -eq 0 ]]; then
  $DRY_RUN && { show_help; exit 0; }
  _menu=(); _acts=()
  for _m in "about:About this PC   (system, memory, disk)" "find:Find files      (type, size, date, name)" \
            "open:Open an app     (search installed apps)" "images:Browse images   (photos, pictures, search)" \
            "clean:Clean up        (temp, caches, trash)" "install:Install or remove software" \
            "updates:Install updates" "services:Services        (start, stop, restart)"; do
    _acts+=("${_m%%:*}"); _menu+=("$(_t "${_m#*:}")")
  done
  command -v kal-theme &>/dev/null && { _acts+=(kal); _menu+=("$(_t "Kal OS          (theme, desktop)")"); }
  _acts+=(settings help); _menu+=("$(_t "Settings        (e ultra)")" "$(_t "Help            (examples to try)")")
  _E_MAINSEL=$(helper_box "e ultra ${VERSION}" "$(_t 'What do you want to do?')" "${_menu[@]}")
  (( _E_MAINSEL > 0 )) || exit 0
  case "${_acts[$((_E_MAINSEL-1))]}" in
    about)    exec bash "$0" about this computer ;;
    find)     exec bash "$0" find ;;
    open)     exec bash "$0" open ;;
    images)   exec bash "$0" images ;;
    clean)    exec bash "$0" clean up ;;
    install)  exec bash "$0" install ;;
    updates)  exec bash "$0" update everything ;;
    services) exec bash "$0" restart service ;;
    kal)      exec bash "$0" kal theme status ;;
    settings) exec bash "$0" ultra ;;
    help)     show_help; exit 0 ;;
  esac
fi

# the words as you typed them, quotes and all (lib/raw.sh runs commands from them)
E_ARGV=("$@")
INPUT="$*"
# your own words, kept for an AI to read if nothing in e fits (lib/ai.sh)
E_SAID="${E_BRAIN_SAID:-$INPUT}"; unset E_BRAIN_SAID
I="${INPUT,,}"
I="${I//’/\'}"
I="${I%%[?!.]}"
declare -f _cepro_match &>/dev/null && _cepro_match || true

_egg=""
if [[ "$I" =~ ^((do|does)[[:space:]]+(you|u|ya|people|anyone|anybody|someone|somebody|everyone|everybody|nobody)[[:space:]]+(even[[:space:]]+)?(love|like)[[:space:]]+me|(does|do)[[:space:]]+e[[:space:]]+(love|like)[[:space:]]+me|am[[:space:]]+i[[:space:]]+loved|(does|do)[[:space:]]+(anyone|people)[[:space:]]+care[[:space:]]+about[[:space:]]+me)$ ]]; then
  _egg=en
else
  { _lc="${LC_ALL-}"; LC_ALL=C.UTF-8; } 2>/dev/null
  _L="${INPUT,,}"
  { if [[ -n "$_lc" ]]; then LC_ALL="$_lc"; else unset LC_ALL; fi; } 2>/dev/null
  _L="${_L//’/\'}"
  for _p in '?' '!' '.' '¿' '¡' '？' '！' '。' '؟' '।' '۔' '、'; do _L="${_L//"$_p"/}"; done
  case "$_L" in
    *"la gente me quiere"*|*"me quiere la gente"*|*"alguien me quiere"*|*"la gente me ama"*|*"me ama la gente"*|*"alguien me ama"*) _egg="es" ;;
    *"les gens m'aiment"*|*"est-ce qu'on m'aime"*|*"quelqu'un m'aime"*|*"on m'aime"*) _egg="fr" ;;
    *"as pessoas me amam"*|*"as pessoas gostam de mim"*|*"alguém me ama"*|*"alguém gosta de mim"*|*"me amam"*) _egg="pt" ;;
    *"меня любят"*|*"любят ли меня"*|*"меня кто-нибудь любит"*|*"кто-нибудь меня любит"*) _egg="ru" ;;
    *"爱我吗"*|*"愛我嗎"*|*"喜欢我吗"*|*"喜歡我嗎"*) _egg="zh" ;;
    *"मुझसे प्यार करते"*|*"मुझसे प्यार करता"*|*"मुझे प्यार करते"*) _egg="hi" ;;
    *"مجھ سے پیار کرتے"*|*"مجھ سے پیار کرتا"*|*"مجھ سے محبت کرتے"*|*"مجھ سے محبت کرتا"*) _egg="ur" ;;
    *"يحبني"*|*"يحبونني"*) _egg="ar" ;;
    *"আমাকে ভালোবাসে"*|*"আমাকে ভালবাসে"*) _egg="bn" ;;
    *"mencintaiku"*|*"mencintai saya"*|*"sayang aku"*|*"sayang saya"*|*"menyukaiku"*) _egg="id" ;;
    *"lieben mich"*|*"liebt mich"*|*"mögen mich"*|*"mag mich jemand"*) _egg="de" ;;
    *"私のこと好き"*|*"私を愛して"*|*"愛されてる"*|*"愛されている"*) _egg="ja" ;;
    *"나를 사랑"*|*"날 사랑"*|*"나를 좋아"*|*"날 좋아"*|*"사랑받고 있"*) _egg="ko" ;;
  esac
fi
if [[ -n "$_egg" ]]; then
  case "$_egg" in
    es) _love=("sí." "no." "quizás.") ;;
    fr) _love=("oui." "non." "peut-être.") ;;
    pt) _love=("sim." "não." "talvez.") ;;
    ru) _love=("да." "нет." "может быть.") ;;
    zh) _love=("是的。" "不是。" "也许。") ;;
    hi) _love=("हाँ।" "नहीं।" "शायद।") ;;
    ur) _love=("ہاں۔" "نہیں۔" "شاید۔") ;;
    ar) _love=("نعم." "لا." "ربما.") ;;
    bn) _love=("হ্যাঁ।" "না।" "হয়তো।") ;;
    id) _love=("ya." "tidak." "mungkin.") ;;
    de) _love=("ja." "nein." "vielleicht.") ;;
    ja) _love=("はい。" "いいえ。" "たぶん。") ;;
    ko) _love=("네." "아니요." "아마도.") ;;
    *)
    _love=(
      "yes."
      "no."
      "maybe."
      "\"Love all, trust a few, do wrong to none.\" — Shakespeare"
      "\"The best way to find out if you can trust somebody is to trust them.\" — Ernest Hemingway"
      "\"We accept the love we think we deserve.\" — Stephen Chbosky"
      "\"The greatest thing you'll ever learn is just to love and be loved in return.\" — eden ahbez"
      "\"To love and be loved is to feel the sun from both sides.\" — David Viscott"
      "\"The best and most beautiful things in the world cannot be seen or even touched. They must be felt with the heart.\" — Helen Keller"
    )
      ;;
  esac
  echo -e "  ${CL}e:${C0} ${_love[RANDOM % ${#_love[@]}]}"
  exit 0
fi
# a command typed as in a terminal ("ls -la", "sudo apt update"): e runs it as
# typed, so its words are never read as English or French (lib/raw.sh)
E_RAW_CMD=""
if [[ -z "$E_GUESSED" ]] && declare -f _e_raw &>/dev/null; then _e_raw "$@" || E_RAW_CMD=""; fi
if [[ -n "$INPUT" && -z "$E_RAW_CMD" ]]; then
  E_IN_LANG=$(_detect_lang "$INPUT")
  _keep_ui="$E_UI_LANG"
  if [[ -n "$E_IN_LANG" ]] && { [[ "$E_IN_LANG" == "$E_UI_LANG" ]] || _lang_load "$E_IN_LANG"; }; then
    INPUT=$(_to_en "$INPUT")
    # replies follow the language you typed in, unless you picked one in e ultra
    [[ -n "${E_LANG:-}" || "${E_SET[lang]:-auto}" != auto ]] && _lang_load "$_keep_ui"
    I="${INPUT,,}"; I="${I//’/\'}"; I="${I%%[?!.]}"
    [[ "$I" =~ ^(help|e[[:space:]]+help|examples)$ ]] && { show_help; exit 0; }
    [[ -n "$INPUT" ]] || { show_help; exit 0; }
  fi
fi
# drop polite filler so "pls find me a photo under 100mb, thanks" reads as "find a photo under 100mb"
_polite() {
  local x="$1" o=""
  shopt -s nocasematch
  while [[ "$x" != "$o" ]]; do
    o="$x"
    [[ "$x" =~ ^(hey|hi|yo|ok|okay|e)[,[:space:]]+(.+)$ ]] && x="${BASH_REMATCH[2]}"
    [[ "$x" =~ ^(pls|plz|please|kindly|(can|could|would|will)[[:space:]]+(you|u)|i[[:space:]]+(want|need)[[:space:]]+(you[[:space:]]+)?to)[,[:space:]]+(.+)$ ]] && x="${BASH_REMATCH[6]}"
    [[ "$x" =~ ^(.+[^,[:space:]])[,[:space:]]+(pls|plz|please|thanks|thank[[:space:]]+you|thx|ty|for[[:space:]]+me)$ ]] && x="${BASH_REMATCH[1]}"
    [[ "$x" =~ ^(sudo|doas)[[:space:]]+(.+)$ ]] && x="${BASH_REMATCH[2]}"
  done
  [[ "$x" =~ ^(find|get|search)[[:space:]]+me[[:space:]]+(.+)$ ]] && x="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
  shopt -u nocasematch
  printf '%s' "$x"
}
if [[ -n "$INPUT" && -z "$E_RAW_CMD" ]]; then
  _p=$(_polite "$INPUT")
  if [[ -n "$_p" && "$_p" != "$INPUT" ]]; then
    INPUT="$_p"; I="${INPUT,,}"; I="${I//’/\'}"; I="${I%%[?!.]}"
    [[ "$I" =~ ^(help|examples)$ ]] && { show_help; exit 0; }
  fi
fi

declare -f _plugins_load &>/dev/null && _plugins_load
shopt -s nocasematch
set -f

# ─────────────────────────────────────────────────────────────────────────────
# ENTITY EXTRACTION HELPERS
# ─────────────────────────────────────────────────────────────────────────────

parse_size() {
  local raw="$1"
  if [[ "$raw" =~ ([0-9]+(\.[0-9]+)?)[[:space:]]*(kb?|mb?|gb?|bytes?|b) ]]; then
    local num="${BASH_REMATCH[1]%.*}" unit="${BASH_REMATCH[3]}"
    case "${unit:0:1}" in
      k) SIZE_UNIT="k" ;;
      m) SIZE_UNIT="M" ;;
      g) SIZE_UNIT="G" ;;
      b) SIZE_UNIT="c" ;;
    esac
    SIZE_VAL="$num"; return 0
  fi
  return 1
}

size_arg() {
  case "$1" in
    lt) echo "-size -${SIZE_VAL}${SIZE_UNIT}" ;;
    gt) echo "-size +${SIZE_VAL}${SIZE_UNIT}" ;;
    eq) echo "-size ${SIZE_VAL}${SIZE_UNIT}"  ;;
  esac
}

size_op() {
  local p="$1"
  [[ "$p" =~ (under|less than|smaller than|below|at most|not bigger than) ]]  && { echo lt; return; }
  [[ "$p" =~ (over|larger than|bigger than|above|more than|at least|exceeds) ]] && { echo gt; return; }
  [[ "$p" =~ (exactly|equal to|sized) ]]                                       && { echo eq; return; }
  echo ""
}

filetype_patterns() {
  case "$1" in
    midi|mid)                   echo '-name "*.mid" -o -name "*.midi"' ;;
    image|images|photo|photos|picture|pictures)
                                echo '-name "*.jpg" -o -name "*.jpeg" -o -name "*.png" -o -name "*.gif" -o -name "*.bmp" -o -name "*.webp" -o -name "*.svg"' ;;
    video|videos|movie|movies|film|films)
                                echo '-name "*.mp4" -o -name "*.mkv" -o -name "*.avi" -o -name "*.mov" -o -name "*.webm" -o -name "*.flv"' ;;
    audio|music|sound|song|songs)
                                echo '-name "*.mp3" -o -name "*.flac" -o -name "*.wav" -o -name "*.ogg" -o -name "*.m4a" -o -name "*.aac"' ;;
    document|documents|doc|docs)
                                echo '-name "*.pdf" -o -name "*.docx" -o -name "*.doc" -o -name "*.odt" -o -name "*.txt" -o -name "*.rtf"' ;;
    pdf|pdfs)                   echo '-name "*.pdf"' ;;
    text|txt)                   echo '-name "*.txt" -o -name "*.md" -o -name "*.log"' ;;
    archive|archives|zip|zips|compressed)
                                echo '-name "*.zip" -o -name "*.tar" -o -name "*.gz" -o -name "*.bz2" -o -name "*.xz" -o -name "*.7z" -o -name "*.rar"' ;;
    script|scripts|bash|shell) echo '-name "*.sh" -o -name "*.bash" -o -name "*.zsh"' ;;
    python|py)                  echo '-name "*.py"' ;;
    code|source)                echo '-name "*.py" -o -name "*.js" -o -name "*.ts" -o -name "*.c" -o -name "*.cpp" -o -name "*.h" -o -name "*.go" -o -name "*.rs"' ;;
    log|logs)                   echo '-name "*.log" -o -name "*.log.*"' ;;
    temp|tmp|temporary)         echo '-name "*.tmp" -o -name "*.temp" -o -name "*~" -o -name "*.swp"' ;;
    ext:*)                      echo "-iname \"*.${1#ext:}\"" ;;
    *)                          echo "-name \"*${1}*\""  ;;
  esac
}

# _xdg KEY FALLBACK: a user folder, by the name the desktop gave it (Descargas, Загрузки...)
_xdg() {
  local f="${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs" line v
  if [[ -f "$f" ]]; then
    line=$(grep -m1 "^XDG_${1}_DIR=" "$f" 2>/dev/null) || line=""
    v="${line#*=}"; v="${v//\"/}"; v="${v/\$HOME/$HOME}"
    [[ -n "$line" && -d "$v" ]] && { echo "$v"; return; }
  fi
  echo "$HOME/$2"
}

resolve_location() {
  case "$1" in
    home|"my home"|"~")    echo "$HOME" ;;
    downloads|download)    _xdg DOWNLOAD Downloads ;;
    desktop)               _xdg DESKTOP Desktop ;;
    documents|docs)        _xdg DOCUMENTS Documents ;;
    music)                 _xdg MUSIC Music ;;
    pictures|photos)       _xdg PICTURES Pictures ;;
    videos|movies)         _xdg VIDEOS Videos ;;
    tmp|temp|"/tmp")       echo "/tmp" ;;
    root|"/")              echo "/" ;;
    here|current|".")      echo "." ;;
    *)                     echo "$1" ;;
  esac
}

extract_location() {
  local -a w=()
  read -ra w <<< "$1"
  local i cand next
  for (( i=0; i<${#w[@]}-1; i++ )); do
    [[ "${w[i]}" =~ ^(in|inside|from|within|under)$ ]] || continue
    next=$(( i+1 ))
    [[ "${w[next]}" =~ ^(my|the)$ ]] && (( next++ ))
    (( next < ${#w[@]} )) || continue
    cand=$(_path "${w[next]}")
    [[ -d "$cand" ]] && { echo "$cand"; return; }
  done
  echo "."
}

extract_time() {
  MTIME_ARG=""
  [[ "$1" =~ older[[:space:]]than[[:space:]]([0-9]+)[[:space:]]day   ]] && { MTIME_ARG="+${BASH_REMATCH[1]}"; return; }
  [[ "$1" =~ newer[[:space:]]than[[:space:]]([0-9]+)[[:space:]]day   ]] && { MTIME_ARG="-${BASH_REMATCH[1]}"; return; }
  [[ "$1" =~ (modified|created)[[:space:]]today                       ]] && { MTIME_ARG="-1";  return; }
  [[ "$1" =~ yesterday                                                 ]] && { MTIME_ARG="1";   return; }
  [[ "$1" =~ (this week|last[[:space:]]7[[:space:]]days|past week)    ]] && { MTIME_ARG="-7";  return; }
  [[ "$1" =~ (this month|last[[:space:]]30[[:space:]]days|past month) ]] && { MTIME_ARG="-30"; return; }
  [[ "$1" =~ (last|past)[[:space:]]([0-9]+)[[:space:]]day             ]] && { MTIME_ARG="-${BASH_REMATCH[2]}"; return; }
  return 0
}

_path() {
  local p="$1"
  p="${p#\"}"; p="${p%\"}"; p="${p#\'}"; p="${p%\'}"
  p="${p/#\~/$HOME}"
  [[ -e "$p" ]] && { echo "$p"; return; }
  if [[ "$p" == */* && "$p" != /* ]]; then
    local first="${p%%/*}" r
    r=$(resolve_location "$first")
    [[ "$r" != "$first" ]] && p="$r/${p#*/}"
  fi
  resolve_location "$p"
}

_q() { printf '%q' "$1"; }

_human_path() {
  local p="$1"
  [[ "$p" == "." ]] && { _t 'this folder'; return; }
  [[ "$p" == "$HOME" ]] && { _t 'your home folder'; return; }
  echo "${p/#$HOME/\~}"
}


_extract_cmd() {
  local f; f=$(_q "$1")
  case "$1" in
    *.tar.gz|*.tgz|*.tar.xz|*.txz|*.tar.bz2|*.tbz2|*.tar.zst|*.tar) echo "tar -xvf $f" ;;
    *.zip)  echo "unzip $f" ;;
    *.7z)   echo "7z x $f" ;;
    *.rar)  echo "unrar x $f" ;;
    *.gz)   echo "gunzip -k $f" ;;
    *.xz)   echo "unxz -k $f" ;;
    *.bz2)  echo "bunzip2 -k $f" ;;
    *.zst)  echo "unzstd $f" ;;
    *)      echo "echo $(_q "$(_t "e doesn't know how to extract %s" "$1")")" ;;
  esac
}

_e_about() {
  local -a lab=("$(_t 'System:')" "$(_t 'Kernel:')" "$(_t 'CPU:')" "$(_t 'Memory:')" "$(_t 'Disk:')" "$(_t 'Up for:')")
  local lw=8 x pn cpu="" k v t=0 a=0 s u p
  for x in "${lab[@]}"; do (( $(_dw "$x") + 1 > lw )) && lw=$(( $(_dw "$x") + 1 )); done
  pn=$( . /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-}" )
  while IFS= read -r x; do [[ "$x" == "model name"* ]] && { cpu="${x#*: }"; break; }; done < /proc/cpuinfo 2>/dev/null
  echo "$(_pad "${lab[0]}" $lw) ${pn:-$(uname -s)}"
  echo "$(_pad "${lab[1]}" $lw) $(uname -r)"
  echo "$(_pad "${lab[2]}" $lw) ${cpu:-?} ($(_t '%s cores' "$(_e_cores)"))"
  while read -r k v _; do case "$k" in MemTotal:) t=$v ;; MemAvailable:) a=$v ;; esac; done < /proc/meminfo 2>/dev/null
  (( t > 0 )) && echo "$(_pad "${lab[3]}" $lw) $(_t '%s used of %s' "$(_e_hsize $(( t - a )))" "$(_e_hsize "$t")")"
  { read -r _; read -r _ s u _ p _; } < <(df -h / 2>/dev/null) || true
  [[ -n "${u:-}" ]] && echo "$(_pad "${lab[4]}" $lw) $(_t '%s used of %s (%s full)' "$u" "$s" "$p")"
  x=$(_e_uptime 2>/dev/null) && x="${x#up }" && [[ -n "$x" ]] && echo "$(_pad "${lab[5]}" $lw) $x"
  return 0
}
_e_battery() {
  local b found=0 st
  for b in /sys/class/power_supply/BAT*; do
    [[ -e "$b/capacity" ]] || continue
    found=1; st=$(cat "$b/status" 2>/dev/null); st="${st,,}"
    echo "${b##*/}: $(cat "$b/capacity")% ($(_t "${st:-unknown}"))"
  done
  (( found )) || { _t 'No battery found (this looks like a desktop).'; echo; }
}
_e_online() {
  if ping -c 2 -W 3 1.1.1.1 >/dev/null 2>&1 || curl -sI -m 5 https://example.com >/dev/null 2>&1; then
    if getent hosts example.com >/dev/null 2>&1; then _t 'Online. Internet and DNS both work.'
    else _t 'Connected, but names are not resolving (DNS problem).'; fi
  else
    _t 'Offline. Check your Wi-Fi or cable.'
  fi
  echo
}
_e_empty_trash() {
  gio trash --empty 2>/dev/null
  local d="${XDG_DATA_HOME:-$HOME/.local/share}/Trash"
  if command -v find >/dev/null; then find "$d/files" "$d/info" -mindepth 1 -delete 2>/dev/null
  else rm -rf "$d"/files/* "$d"/files/.[!.]* "$d"/info/* 2>/dev/null; fi
  _t 'Trash is empty.'; echo
}
_e_simple_disk() {
  local s u p m
  { df -h -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null || df -h; } | tail -n +2 |
    while read -r _ s u _ p m; do _t '%s: %s used of %s (%s full)' "$m" "$u" "$s" "$p"; echo; done
}
# top apps by memory or cpu, with helper processes added to their app
# (firefox tabs count as firefox, .spotify-wrapped shows as spotify)
_e_top_apps() {
  local what="${1:-mem}" n="${2:-4}" col=rss
  [[ "$what" == cpu ]] && col=pcpu
  ps -eo "$col=,args=" 2>/dev/null | awk -v what="$what" -v n="$n" '
    {
      v = $1; a = $2
      if (a ~ /^\[/) next                      # kernel threads
      sub(/.*\//, "", a); sub(/:$/, "", a); sub(/^\./, "", a)
      sub(/-wrap(ped|per)?$/, "", a); sub(/\.(bin|real)$/, "", a)
      if ((a == "python" || a == "python3" || a == "node" || a == "bash" || a == "sh") && $3 != "" && $3 !~ /^-/) {
        b = $3; sub(/.*\//, "", b); sub(/\.(py|js|pl|sh)$/, "", b); a = b
      }
      if (a ~ /^(ps|awk|sort|head|e)$/ || a == "") next
      t[a] += v
    }
    END { for (k in t) print t[k], k }' | sort -rn | head -"$n" |
    while read -r v a; do
      if [[ "$what" == cpu ]]; then printf '%-20s %5.1f%%\n' "$a" "$v"
      else printf '%-20s %6.0f MB\n' "$a" "$(( v / 1024 ))"; fi
    done
}
_e_installed() {
  if command -v "$1" >/dev/null; then echo "$(_t 'yes:') $(command -v "$1")"
  else _t 'no, %s is not installed (try: e install %s)' "$1" "$1"; echo; fi
}
ABOUT_CMD="_e_about"
BATTERY_CMD="_e_battery"
DISK_CMD="df -h -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null || df -h"
EMPTY_TRASH_CMD="_e_empty_trash"
ONLINE_CMD="_e_online"

# ─────────────────────────────────────────────────────────────────────────────
# INTENT CLASSIFICATION + COMMAND BUILDER
# ─────────────────────────────────────────────────────────────────────────────
CMD=""
INTENT=""
IS_DESTRUCTIVE=false
AI_PRE=""; AI_WHY=""
# X_SHOW is the command line e shows when CMD is a function; a plugin may set it
X_SHOW=""; X_DIR="."
declare -f _plugins_run &>/dev/null && _plugins_run
# on Windows (Git Bash), answer with winget, PowerShell and the rest first
_E_WIN=false; declare -f _e_on_windows &>/dev/null && _e_on_windows && _E_WIN=true
[[ -z "$CMD" ]] && $_E_WIN && { _windows_match || true; }
# a command typed as in a terminal, found before e read any words (lib/raw.sh)
[[ -z "$CMD" && -n "$E_RAW_CMD" ]] && { CMD="$E_RAW_CMD"; INTENT="$E_RAW_INTENT"; TARGET="$E_RAW_TARGET"; }
# cd, export and alias change the shell you type in, and e runs in its own
if [[ -z "$CMD" ]] && declare -f _e_shell_only &>/dev/null && _shl=$(_e_shell_only "$INPUT"); then
  echo -e "  ${CY}$(_t '%s only works in your own terminal. Type it there:' "${_shl%% *}")${C0}"
  echo -e "    ${CB}${_shl}${C0}"
  if [[ "${_shl%% *}" == alias || "${_shl%% *}" == export ]] && [[ "$_shl" == *=* ]]; then
    case "${SHELL##*/}" in bash) _rc="$HOME/.bashrc" ;; zsh) _rc="$HOME/.zshrc" ;; *) _rc="" ;; esac
    [[ -n "$_rc" ]] && echo -e "  ${CD}$(_t 'To keep it, add that line to %s.' "$(_human_path "$_rc")")${C0}"
  fi
  exit 1
fi
# "e ai ...": ask an AI for the command straight away (lib/ai.sh)
if [[ -z "$CMD" && "$E_SAID" =~ ^(ai|ask[[:space:]]+(an[[:space:]]+)?ai)([[:space:]:,]+(.*))?$ ]] && [[ -f "$_E_LIB_DIR/ai.sh" ]]; then
  _ai_req="${BASH_REMATCH[4]}"
  [[ -n "$_ai_req" ]] || _ai_req=$(ask_input "$(_t 'What should the AI do?')")
  [[ -n "$_ai_req" ]] || exit 0
  # shellcheck source=lib/ai.sh
  source "$_E_LIB_DIR/ai.sh"
  _ai_offer "$_ai_req" now || { echo -e "  ${CR}e:${C0} $(_t 'There is no AI on this computer to ask.')"; _ai_get_hint; exit 1; }
fi
# "install a video editor", "get me a pdf reader", "i need something to edit
# photos": a kind of app, not an app's name (lib/appkinds.sh)
_E_AK_RE='^(install|download|get([[:space:]]+me)?|give[[:space:]]+me|i[[:space:]]+(need|want)|need|want|recommend([[:space:]]+me)?|suggest)[[:space:]]+(.+)$'
if [[ -z "$CMD" && "$I" =~ $_E_AK_RE ]] && [[ -f "$_E_LIB_DIR/appkinds.sh" ]]; then
  _ak_verb="${BASH_REMATCH[1]}"; _ak_what="${BASH_REMATCH[5]}"
  declare -f _app_kind_offer &>/dev/null || source "$_E_LIB_DIR/appkinds.sh"
  _ak_mode=strict; [[ "$_ak_verb" == install || "$_ak_verb" == download ]] && _ak_mode=""
  _app_kind_offer "$_ak_what" "$_ak_mode" || true
fi
# installs, removals, closing apps and power: ask first, like on Linux
$_E_WIN && case "$INTENT" in power-cancel) ;; package-install|package-remove|package-update-*|x-install|kill|restart-app|x-delete|power-*|x-power) IS_DESTRUCTIVE=true ;; esac

# ── ALIASES / SHORT FORMS ─────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  case "$I" in
    mem|memory|ram)                CMD="free -h";                                   INTENT="system" ;;
    cpu|processor)                 CMD="lscpu | grep -E 'Model name|^CPU\(s\)|MHz'"; INTENT="system" ;;
    disk|storage|space|df)         CMD="$DISK_CMD";                                     INTENT="disk"   ;;
    net|network|wifi|inet)         CMD="ip addr show | grep -E 'inet |state'";      INTENT="network";;
    proc|ps|processes|tasks)       CMD="ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -15"; INTENT="process";;
    temp|temperature|thermal)      CMD="cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | awk '{printf \"%.1f\xc2\xb0C\\n\",\$1/1000}'"; INTENT="system" ;;
    top|htop|monitor)              CMD="top";                                        INTENT="process";;
    uptime)                        CMD="uptime -p 2>/dev/null || uptime";           INTENT="system" ;;
    ports|listening)               CMD="ss -tlnp";                                  INTENT="network";;
    who|users|logged)              CMD="who";                                        INTENT="system" ;;
    logs|journal|syslog)           CMD="journalctl -n 50 --no-pager 2>/dev/null || tail -50 /var/log/syslog 2>/dev/null"; INTENT="system" ;;
    services|daemons)              CMD="systemctl list-units --type=service --state=running 2>/dev/null || service --status-all 2>/dev/null"; INTENT="service-list" ;;
    history)                       CMD="cat \"$HISTORY_FILE\" 2>/dev/null || echo $(_q "$(_t '(no history yet)')")"; INTENT="history" ;;
    battery|bat|power|charge)      CMD="$BATTERY_CMD";                              INTENT="battery" ;;
    online|internet|ping)          CMD="$ONLINE_CMD";                               INTENT="online" ;;
    about|specs|sysinfo|info)      CMD="$ABOUT_CMD";                                INTENT="about" ;;
  esac
fi

if [[ -z "$CMD" ]]; then
  if [[ "$I" =~ (about this (computer|pc|machine|laptop)|system info|my specs|what (computer|pc|hardware) (is this|do i have)) ]]; then
    CMD="$ABOUT_CMD"; INTENT="about"
  elif [[ "$I" =~ (battery|charge level|how much charge|charging) ]]; then
    CMD="$BATTERY_CMD"; INTENT="battery"
  elif [[ "$I" =~ (am i (online|connected)|internet (working|down|up)|is the internet|check (the )?(internet|connection)|no internet) ]]; then
    CMD="$ONLINE_CMD"; INTENT="online"
  elif [[ "$I" =~ (wifi|wi-fi|wireless)[[:space:]]+(networks|list|nearby|available) || "$I" =~ (available|nearby)[[:space:]]+(wifi|wi-fi|networks) ]]; then
    CMD="nmcli device wifi list 2>/dev/null || echo $(_q "$(_t 'nmcli not found. Is NetworkManager installed?')")"; INTENT="wifi"
  elif [[ "$I" =~ ^(is|check if)[[:space:]]+([a-z0-9._+-]+)[[:space:]]+(installed|available)$ ]] \
    || [[ "$I" =~ ^(do i have|have i got)[[:space:]]+([a-z0-9._+-]+)([[:space:]]+installed)?$ ]] \
    || [[ "$I" =~ ^(the[[:space:]]+)?([a-z0-9._+-]+)[[:space:]]+(is[[:space:]]+)?installed$ ]] \
    || [[ "$I" =~ ^(is[[:space:]]+)?installed[[:space:]]+([a-z0-9._+-]+)$ ]]; then
    PKG="${BASH_REMATCH[2]}"
    CMD="_e_installed $(_q "$PKG")"
    INTENT="check-installed"
  elif [[ "$INPUT" =~ ^(extract|unzip|unpack|untar|decompress)[[:space:]]+(.+)$ ]]; then
    ARCHIVE=$(_path "${BASH_REMATCH[2]}")
    CMD=$(_extract_cmd "$ARCHIVE"); INTENT="extract"
  fi
fi

# ── EVERYDAY REQUESTS (lib/everyday.sh) ──────────────────────────────────────
if [[ -z "$CMD" ]] && declare -f _everyday &>/dev/null; then _everyday || true; fi

# ── FIND / SEARCH ─────────────────────────────────────────────────────────────
_FILE_WORDS="midi mid image images photo photos picture pictures video videos movie movies audio music song songs document documents doc docs pdf pdfs text txt archive archives zip zips script scripts python code log logs temp tmp"
if [[ -z "$CMD" ]] && ! [[ "$I" =~ (package|pkg) ]]; then
  _find_trigger=false
  [[ "$I" =~ ^(find|search|search[[:space:]]for|locate|look[[:space:]]for|where[[:space:]]is|where[[:space:]]are)[[:space:]] ]] && _find_trigger=true
  if [[ "$I" =~ ^(show[[:space:]]me|list|get)[[:space:]] ]]; then
    for word in files file $_FILE_WORDS; do
      [[ " $I " == *" $word "* ]] && { _find_trigger=true; break; }
    done
  fi
  # "find big files" means the biggest files, not files named "big" (handled below)
  [[ "$I" =~ (^|[[:space:]])(big|bigger|biggest|large|larger|largest|huge)[[:space:]]+files ]] && ! parse_size "$I" && _find_trigger=false
  # "where is my sway config" asks where that config file lives (handled in CONFIG FILES)
  [[ "$I" =~ ^where[[:space:]]+is[[:space:]].*[[:space:]](config|configuration)([[:space:]]+file)?$ ]] && _find_trigger=false
  # "search for todo in notes.txt" looks inside that file (lib/brain.sh), not for file names
  _in_re='[[:space:]]in[[:space:]]+("[^"]+"|[^[:space:]"]+)$'
  [[ "$INPUT" =~ $_in_re ]] && [[ -f "$(_path "${BASH_REMATCH[1]}")" ]] && _find_trigger=false
  if $_find_trigger; then
    INTENT="find"
    FTYPE=""
    for word in $_FILE_WORDS; do
      if [[ " $I " == *" $word "* || "$I" =~ ${word}[[:space:]]file ]]; then
        FTYPE="$word"; break
      fi
    done
    if [[ -z "$FTYPE" ]] && [[ "$I" =~ (^|[[:space:]])\*?\.([a-z0-9]+)([[:space:]]|$) ]]; then
      FTYPE="ext:${BASH_REMATCH[2]}"
    fi

    SIZE_OP=""; SIZE_FIND=""
    if parse_size "$I"; then
      SIZE_OP=$(size_op "$I")
      [[ -n "$SIZE_OP" ]] && SIZE_FIND=$(size_arg "$SIZE_OP")
    fi
    LOC=$(extract_location "$INPUT")
    extract_time "$I"

    NAME=""; _left=""
    if [[ "$INPUT" =~ (named|called)[[:space:]]+\"([^\"]+)\" || "$INPUT" =~ (named|called)[[:space:]]+([^[:space:]]+) ]]; then
      NAME="${BASH_REMATCH[2]}"
    elif [[ -z "$FTYPE" && -z "$SIZE_FIND" && -z "${MTIME_ARG:-}" ]]; then
      _left=""
      _skip=false
      for w in $INPUT; do
        $_skip && { _skip=false; continue; }
        case "${w,,}" in
          find|search|locate|look|where|is|are|for|me|my|all|the|a|an|file|files|show|list|get|any|every|that|with|of|folder|empty) ;;
          in|inside|from|within|under) _skip=true ;;
          *) _left+="${_left:+ }$w" ;;
        esac
      done
      [[ -n "$_left" && "$_left" != *" "* ]] && NAME="$_left"
    fi
  fi
  # "find broken links": nothing here to search files by, so the brain may know a command
  _empty=""; [[ " $I " == *" empty "* ]] && _empty=" -empty"
  if $_find_trigger && [[ -z "$FTYPE$NAME$SIZE_FIND${MTIME_ARG:-}$_empty" && "$_left" == *" "* ]]; then
    INTENT=""
  elif $_find_trigger; then
    FIND_CMD="find $(_q "$LOC") -type f"
    [[ -n "$FTYPE" ]]         && FIND_CMD+=" \( $(filetype_patterns "$FTYPE") \)"
    if [[ -n "$NAME" ]]; then
      [[ "$NAME" == *[*?]* ]] || NAME="*${NAME}*"
      FIND_CMD+=" -iname $(_q "$NAME")"
    fi
    [[ -n "$SIZE_FIND" ]]       && FIND_CMD+=" ${SIZE_FIND}"
    [[ -n "${MTIME_ARG:-}" ]]   && FIND_CMD+=" -mtime ${MTIME_ARG}"
    FIND_CMD+="${_empty} -not -path '*/.*' 2>/dev/null"

    if [[ "$I" =~ (biggest|largest|sort by size|by size) ]]; then
      CMD="${FIND_CMD} -exec du -h {} + | sort -rh | head -20"
    elif [[ "$I" =~ (newest|most recent|latest) ]]; then
      CMD="${FIND_CMD} -exec ls -lt {} + | head -20"
    elif [[ "$I" =~ (count|how many) ]]; then
      CMD="${FIND_CMD} | wc -l"
    else
      CMD="${FIND_CMD} | head -200"
    fi
  fi
fi

# ── IMAGE BROWSER ─────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  _img_trigger=false
  [[ "$I" =~ ^(images?|photos?|pictures?)[[:space:]]*$ ]]                          && _img_trigger=true
  [[ "$I" =~ ^(show|browse|open|find)[[:space:]]+(my[[:space:]]*)?(images?|photos?|pictures?) ]] && _img_trigger=true
  [[ "$I" =~ (photo|picture|image)[[:space:]]+(with|of|that|containing|showing) ]] && _img_trigger=true
  [[ "$I" =~ i[[:space:]]want[[:space:]]a[[:space:]](photo|picture|image) ]]        && _img_trigger=true
  if $_img_trigger; then
    INTENT="images"
    if declare -f _images_browse &>/dev/null; then
      _images_browse "$I"
    else
      echo -e "  ${CY}$(_t 'Image browser not available (lib/images.sh not found).')${C0}"
    fi
    exit 0
  fi
fi

# ── EVERYDAY ───────────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  if [[ "$I" =~ (big|bigger|biggest|large|largest|huge)[[:space:]]+files ]]; then
    LOC=$(extract_location "$INPUT"); [[ "$LOC" == "." ]] && LOC="$HOME"
    CMD="find $(_q "$LOC") -type f -not -path '*/.*' -exec du -h {} + 2>/dev/null | sort -rh | head -15"
    INTENT="big-files"
  elif [[ "$I" =~ ^(what|which)[[:space:]]+(time|day|date)[[:space:]]+is[[:space:]]+it || "$I" =~ ^(what.s|whats)[[:space:]]+the[[:space:]]+(time|date|day) || "$I" =~ ^(today.s[[:space:]]+date|date|time)$ ]]; then
    CMD="date '+%A %-d %B %Y, %H:%M'"; INTENT="system"
  elif [[ "$I" =~ ^(who.s|who[[:space:]]+is|who[[:space:]]+else[[:space:]]+is)[[:space:]]+(logged|signed)[[:space:]]+(in|on) ]]; then
    CMD="who"; INTENT="system"
  elif [[ "$I" =~ ^(where[[:space:]]+am[[:space:]]+i|which[[:space:]]+folder[[:space:]]+am[[:space:]]+i[[:space:]]+in|current[[:space:]]+folder)$ ]]; then
    CMD="pwd"; INTENT="where"
  elif [[ "$I" =~ (show|list|see)[[:space:]]+(me[[:space:]]+)?(the[[:space:]]+)?hidden[[:space:]]+files ]]; then
    LOC=$(extract_location "$INPUT")
    CMD="ls -lAh $(_q "$LOC")"; INTENT="list-all"
  elif [[ "$I" =~ ^(what.s|whats|what[[:space:]]+is|show[[:space:]]+me[[:space:]]+what.s|list[[:space:]]+what.s)[[:space:]]+in[[:space:]]+(here|this[[:space:]]+folder|the[[:space:]]+folder|this[[:space:]]+directory)$ || "$I" =~ ^(list|show)[[:space:]]+(me[[:space:]]+)?(the[[:space:]]+)?(files[[:space:]]+)?(here|in[[:space:]]+this[[:space:]]+folder)$ ]]; then
    LOC="."; CMD="ls -lh"; INTENT="list"
  elif [[ "$INPUT" =~ ^([Ww]hat\'?s|[Ww]hats|[Ww]hat[[:space:]]+is|[Ss]how[[:space:]]+me[[:space:]]+what\'?s)[[:space:]]+in[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?([^[:space:]]+)([[:space:]]+folder)?$ ]] && [[ -d "$(_path "${BASH_REMATCH[3]}")" ]]; then
    LOC=$(_path "${BASH_REMATCH[3]}"); CMD="ls -lh $(_q "$LOC")"; INTENT="list"
  elif [[ "$I" =~ ^(empty|clear|clean)[[:space:]]+(out[[:space:]]+)?(the[[:space:]]+|my[[:space:]]+)?(trash|bin|recycle[[:space:]]+bin)$ ]]; then
    CMD="$EMPTY_TRASH_CMD"
    INTENT="empty-trash"; IS_DESTRUCTIVE=true
  elif [[ "$I" =~ ^(clear|clean|empty)[[:space:]]+(up[[:space:]]+)?(the[[:space:]]+)?(package[[:space:]]+|apt[[:space:]]+|installer[[:space:]]+)?cache$ ]]; then
    CMD="$(_pkg_clean)"; INTENT="clean-cache"; IS_DESTRUCTIVE=true
  elif [[ "$INPUT" =~ ^([Mm]ake|[Cc]reate|[Nn]ew)[[:space:]]+(a[[:space:]]+)?(new[[:space:]]+)?(empty[[:space:]]+)?file[[:space:]]+(called[[:space:]]+|named[[:space:]]+)?(.+)$ ||
          "$INPUT" =~ ^([Mm]ake|[Cc]reate|[Nn]ew)[[:space:]]+([^[:space:]]+\.[A-Za-z][A-Za-z0-9]{0,7})$ ]]; then
    # "create notes.txt": a name with an ending says "file" on its own
    TARGET=$(_path "${BASH_REMATCH[-1]}")
    if [[ -e "$TARGET" ]]; then
      echo -e "  ${CY}e:${C0} $(_t '%s already exists. Nothing to do.' "${CB}${TARGET}${C0}")"; exit 0
    fi
    CMD="touch $(_q "$TARGET") && echo $(_q "$(_t 'created %s' "$TARGET")")"; INTENT="new-file"
  elif [[ "$INPUT" =~ ^(show[[:space:]]+)?(of[[:space:]]+)?([^[:space:]]+)[[:space:]]+(last|first)[[:space:]]+([0-9]+)[[:space:]]+lines?$ ]] \
    && [[ -f "$(_path "${BASH_REMATCH[3]}")" ]]; then
    # "notes.txt last 20 lines": the word order of Chinese, Hindi and friends
    _which="${BASH_REMATCH[4],,}"; _nl="${BASH_REMATCH[5]}"; TARGET=$(_path "${BASH_REMATCH[3]}")
    [[ "$_which" == last ]] && CMD="tail -n ${_nl} $(_q "$TARGET")" || CMD="head -n ${_nl} $(_q "$TARGET")"
    INTENT="view-lines"
  elif [[ "$INPUT" =~ (([0-9]+)[[:space:]]+)?(last|first)[[:space:]]+([0-9]+[[:space:]]+)?lines?([[:space:]]+(of|in|from))?[[:space:]]+(.+)$ ]]; then
    _which="${BASH_REMATCH[3],,}"; _nl="${BASH_REMATCH[4]// /}"; _nl="${_nl:-${BASH_REMATCH[2]}}"; TARGET=$(_path "${BASH_REMATCH[7]}")
    [[ -f "$TARGET" ]] || { echo -e "  ${CR}e:${C0} $(_t "there's no file called %s" "${CB}${TARGET}${C0}")"; exit 1; }
    [[ -n "$_nl" ]] || _nl=10
    [[ "$_which" == last ]] && CMD="tail -n ${_nl} $(_q "$TARGET")" || CMD="head -n ${_nl} $(_q "$TARGET")"
    INTENT="view-lines"
  elif [[ "$INPUT" =~ ^([Zz]ip|[Cc]ompress|[Aa]rchive|[Bb]ack[[:space:]]?up)[[:space:]]+(up[[:space:]]+)?(my[[:space:]]+|the[[:space:]]+)?(.+[^[:space:]])$ ||
          "$INPUT" =~ ^([Mm]ake|[Cc]reate|[Tt]ake|[Dd]o)[[:space:]]+(a[[:space:]]+)?([Bb]ackup|[Bb]ack-up|[Zz]ip|[Zz]ip[[:space:]]+file|[Aa]rchive)[[:space:]]+(copy[[:space:]]+)?(of|from)[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?(.+[^[:space:]])$ ]]; then
    # the last group is the file or folder in both
    _src="${BASH_REMATCH[-1]}"; _src="${_src% folder}"; _src="${_src% directory}"
    SRC=$(_path "$_src")
    [[ -e "$SRC" ]] || { echo -e "  ${CR}e:${C0} $(_t "there's no file or folder called %s" "${CB}${SRC}${C0}")"; exit 1; }
    _base=$(basename "$SRC"); _parent=$(dirname "$SRC")
    if command -v zip &>/dev/null; then
      DST="${PWD}/${_base}.zip"
      CMD="(cd $(_q "$_parent") && zip -r $(_q "$DST") $(_q "$_base"))"
    else
      DST="${PWD}/${_base}.tar.gz"
      CMD="tar -czvf $(_q "$DST") -C $(_q "$_parent") $(_q "$_base")"
    fi
    if [[ -e "$DST" ]]; then
      echo -e "  ${CY}e:${C0} $(_t '%s already exists. Rename or delete it first.' "${CB}${DST}${C0}")"; exit 1
    fi
    INTENT="compress"
  fi
fi

# ── DISK / SPACE ──────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  if [[ "$I" =~ (how much space|how much (free )?storage|disk usage|disk space|free space|storage|how big is|size of|running out of space|what.s using (my )?(space|disk)|taking up (all )?(the |my )?space|eating (my )?(disk|space|storage))[[:space:]]*(.*) ]]; then
    INTENT="disk"
    TARGET=$(extract_location "in ${BASH_REMATCH[${#BASH_REMATCH[@]}-1]}")
    [[ "$TARGET" == "." ]] && TARGET=$(extract_location "$INPUT")
    if [[ "$I" =~ (breakdown|detail|verbose|what.s using|what is using|biggest folders|taking up|eating) ]]; then
      CMD="du -sh $(_q "$TARGET")/* 2>/dev/null | sort -rh | head -20"
    elif [[ "$TARGET" != "." ]]; then
      CMD="du -sh $(_q "$TARGET") 2>/dev/null"
    else
      CMD="$DISK_CMD"
    fi
  fi
fi

# ── CONFIG FILES ──────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]] && declare -f _cfg_path &>/dev/null; then
  _cn="" _cact="" _ck="" _cv=""
  if [[ "$INPUT" =~ ^(edit|open|change|modify|fix)[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?([^[:space:]]+)[[:space:]]+(config|configuration|conf|config[[:space:]]+file|settings[[:space:]]+file)$ ]]; then
    _cn="${BASH_REMATCH[3]}"; _cact=edit
  elif [[ "$INPUT" =~ ^(edit|open)[[:space:]]+(the[[:space:]]+|my[[:space:]]+)?(config|configuration)[[:space:]]+(file[[:space:]]+)?(for|of)[[:space:]]+([^[:space:]]+)$ ]]; then
    _cn="${BASH_REMATCH[6]}"; _cact=edit
  elif [[ "$INPUT" =~ ^edit[[:space:]]+([^[:space:]]*/[^[:space:]]+)$ ]]; then
    _cn="${BASH_REMATCH[1]}"; _cact=edit
  elif [[ "$INPUT" =~ ^(edit|modify|change)[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?([^[:space:]]+)([[:space:]]+file)?$ ]] && _cw="${BASH_REMATCH[3]}" && { [[ -f "$_cw" ]] || _cfg_path "$_cw" >/dev/null; }; then
    # a file in this folder wins over a config name ("edit hosts" next to a file called hosts)
    if [[ -f "$_cw" ]]; then _cn="$PWD/$_cw"; else _cn="$_cw"; fi
    _cact=edit
  elif [[ "$INPUT" =~ ^set[[:space:]]+([^[:space:]=]+)[[:space:]]*(=|[[:space:]]to[[:space:]])[[:space:]]*(.+)[[:space:]]+in[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?([^[:space:]]+)([[:space:]]+(config|configuration|conf|file))?$ ]]; then
    _ck="${BASH_REMATCH[1]}"; _cv="${BASH_REMATCH[3]}"; _cn="${BASH_REMATCH[5]}"; _cact="set"
  elif [[ "$I" =~ ^(undo|revert)[[:space:]]+(the[[:space:]]+|my[[:space:]]+)?(last[[:space:]]+)?(config|configuration)([[:space:]]+(file[[:space:]]+)?(change|edit))?$ ]]; then
    CMD="_cfg_restore_last"; INTENT="config-undo"; IS_DESTRUCTIVE=true
  elif [[ "$INPUT" =~ ^(restore|undo[[:space:]]+changes[[:space:]]+to)[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?([^[:space:]]+)[[:space:]]+(config|configuration)$ ]]; then
    _cn="${BASH_REMATCH[3]}"; _cact=undo
  elif [[ "$INPUT" =~ ^(where[[:space:]]+is|show|show[[:space:]]+me)[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?([^[:space:]]+)[[:space:]]+(config|configuration)([[:space:]]+file)?$ ]]; then
    _cn="${BASH_REMATCH[3]}"; [[ "${BASH_REMATCH[1],,}" == where* ]] && _cact=where || _cact=show
  fi
  if [[ -n "$_cn" ]]; then
    if _cf=$(_cfg_path "$_cn"); then
      TARGET="$_cf"
      case "$_cact" in
        edit)  CMD="_cfg_edit $(_q "$_cf")"; INTENT="config-edit"
               _ed="${VISUAL:-${EDITOR:-}}"
               [[ -n "$_ed" ]] || for _ed in nano vim vi; do command -v "$_ed" &>/dev/null && break; done
               X_SHOW="$_ed ${_cf/#$HOME/\~}" ;;
        set)   CMD="_cfg_set $(_q "$_cf") $(_q "$_ck") $(_q "$_cv")"; INTENT="config-set"; IS_DESTRUCTIVE=true ;;
        undo)  CMD="_cfg_restore_last $(_q "$_cf")"; INTENT="config-undo"; IS_DESTRUCTIVE=true ;;
        show)  CMD="cat $(_q "$_cf")"; INTENT="config-show" ;;
        where) CMD="echo $(_q "$_cf")"; INTENT="config-show" ;;
      esac
    elif [[ "$_cact" != show && "$_cact" != where ]]; then
      echo -e "  ${CR}e:${C0} $(_t "e doesn't know where the %s config is. Use its path, like: e edit /etc/%s.conf" "$_cn" "${_cn,,}")"
      exit 1
    fi
  fi
fi

# ── SHOW / LIST ───────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  # "show me the processes", "what programs are running": a process is running by being one
  if   [[ "$I" =~ (whats|what.s|show|list|display)[[:space:]]+(me[[:space:]]+)?(running|active|open)[[:space:]]*(process|app|task|program) || "$I" =~ ^(what.s|whats|what[[:space:]]+is)[[:space:]]+running$ ||
          "$I" =~ ^(show|list|display)[[:space:]]+(me[[:space:]]+)?((the|all|all[[:space:]]+the|my)[[:space:]]+)?(process|processes|tasks)$ ||
          "$I" =~ ^(what|which)[[:space:]]+(process|processes|programs|apps|tasks)[[:space:]]+(are[[:space:]]+)?(running|open)(\?)?$ ]]; then
    CMD="ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -21"; INTENT="process"
  elif [[ "$I" =~ (eating.*(ram|memory)|most memory|most ram|top memory|highest memory) ]]; then
    CMD="ps -eo pid,user,%mem,rss,comm --sort=-%mem | head -11"; INTENT="process"
  elif [[ "$I" =~ (whats eating|what.s eating|most cpu|top cpu|highest cpu|using (my |the )?(cpu|processor)|(so|running|is) slow|slowing|lagging|freezing) ]]; then
    CMD="ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -11"; INTENT="process"
  elif [[ "$I" =~ (open port|listening port|active port|network connection) ]]; then
    CMD="ss -tlnp";                                            INTENT="network"
  elif [[ "$I" =~ (public|external|outside)[[:space:]]+ip ]]; then
    CMD="_e_public_ip"; X_SHOW="curl -s https://ifconfig.me";  INTENT="public-ip"
  elif [[ "$I" =~ (my ip|ip address|what.s (my|the) ip|what is (my|the) ip|local ip) && ! "$I" =~ ip([[:space:]]+address)?[[:space:]]+(of|for)[[:space:]]+[^[:space:]] ]]; then
    if command -v ip &>/dev/null; then CMD="ip addr show | grep 'inet ' | awk '{print \$2}'"
    else CMD="awk '/32 host/ {print f} {f=\$2}' /proc/net/fib_trie 2>/dev/null | grep -v '^127\\.' | sort -u"; fi;                                          INTENT="network"
  elif [[ "$I" =~ (network|wifi|interface)[[:space:]]*(status|info|up|down) ]]; then
    CMD="ip link show && ip addr show";                        INTENT="network"
  elif [[ "$I" =~ (memory|ram)[[:space:]]*(usage|free|left|info|status) || "$I" =~ how[[:space:]]much[[:space:]](ram|memory) || "$I" =~ (free|available)[[:space:]](ram|memory) ]]; then
    CMD="free -h";                                             INTENT="system"
  elif [[ "$I" =~ (cpu|processor)[[:space:]]*(info|model|usage|speed|load) ]]; then
    CMD="lscpu | grep -E 'Model name|CPU\(s\)|MHz|Architecture'"; INTENT="system"
  elif [[ "$I" =~ (uptime|how long.*(running|been on|been up)|since.*boot) ]]; then
    CMD="uptime -p 2>/dev/null || uptime";                    INTENT="system"
  elif [[ "$I" =~ (^|[[:space:]])(os|system|distro|linux|kernel)[[:space:]]*(version|name|release) || "$I" =~ (which|what)[[:space:]]+(version[[:space:]]+of[[:space:]]+)?(linux|distro|kernel) || "$I" =~ kernel[[:space:]]+(am i|do i) || "$I" =~ (what\'?s|whats|what[[:space:]]+is)[[:space:]]+my[[:space:]]+(linux|distro|kernel|os)$ ]]; then
    CMD='. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-$(uname -s)}"; echo "Kernel $(uname -r)"'; INTENT="system"
  elif [[ "$I" =~ (temperature|thermal|how hot|too hot|overheating|cpu temp) ]]; then
    CMD="cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | awk '{printf \"%.1f\xc2\xb0C\\n\",\$1/1000}'"; INTENT="system"
  elif [[ "$I" =~ (disk|drive|block|partition|mount)[[:space:]]*(list|show|info|status) || "$I" =~ (show|list)[[:space:]]+(disk|drive|block|partition) ]]; then
    CMD="lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE,LABEL 2>/dev/null || df -h"; INTENT="disk"
  fi
fi

# ── DELETE / REMOVE ───────────────────────────────────────────────────────────
_trash_or_rm() {
  local p; p=$(_q "$1")
  if [[ "${E_SET[trash]}" == yes ]] && command -v gio &>/dev/null; then echo "gio trash $p"
  elif [[ "${E_SET[trash]}" == yes ]] && command -v trash-put &>/dev/null; then echo "trash-put $p"
  elif [[ -d "$1" ]]; then echo "rm -r $p"
  else echo "rm $p"
  fi
}

_protected_path() {
  local p; p=$(realpath -m "$1" 2>/dev/null || echo "$1")
  [[ "$p" == "/" || "$p" == "$HOME" || "$p" == "/home" ]] && return 0
  [[ "$p" =~ ^/(bin|boot|dev|etc|lib|lib32|lib64|opt|proc|root|run|sbin|srv|sys|usr|var)$ ]] && return 0
  [[ "$p" =~ ^/(usr|etc|boot)/ ]] && return 0
  return 1
}

if [[ -z "$CMD" ]]; then
  if [[ "$I" =~ ^(delete|remove|erase|clean[[:space:]]up|wipe|trash|bin)[[:space:]] ]]; then
    FTYPE=""
    _no_loc=" $(sed -E 's/ (in|inside|from|within|under) (my |the )?[^ ]+/ /g' <<< " $I ") "
    for word in temp tmp log logs cache midi images video videos audio archive archives; do
      [[ "$_no_loc" == *" $word "* ]] && { FTYPE="$word"; break; }
    done
    [[ -n "$FTYPE" && ! "$_no_loc" =~ [[:space:]](files|file)[[:space:]] && ! "$FTYPE" =~ s$ ]] && FTYPE=""
    # "delete all .tmp files here": the files with that ending
    FEXT=""
    # "the files .tmp" (Spanish and French word order), "files with extension .bak".
    # One file ("the .bashrc file") is that file
    if [[ "$_no_loc" =~ [[:space:]]\*?\.([a-z0-9]{1,10})[[:space:]]+files[[:space:]] ||
          "$_no_loc" =~ [[:space:]](every|each|any)[[:space:]]+\*?\.([a-z0-9]{1,10})[[:space:]]+file[[:space:]] ||
          "$_no_loc" =~ [[:space:]]files[[:space:]]+(with[[:space:]]+(the[[:space:]]+)?(extension|ending)[[:space:]]+)?\*?\.([a-z0-9]{1,10})[[:space:]] ]]; then
      FEXT="${BASH_REMATCH[-1]}"; FTYPE=""
    fi
    SIZE_FIND=""
    if parse_size "$I"; then
      SIZE_OP=$(size_op "$I")
      [[ -n "$SIZE_OP" ]] && SIZE_FIND=$(size_arg "$SIZE_OP")
    fi
    LOC=$(extract_location "$INPUT"); extract_time "$I"
    if [[ -n "$FTYPE" || -n "$FEXT" || -n "$SIZE_FIND" || -n "${MTIME_ARG:-}" ]]; then
      if _protected_path "$LOC"; then
        _lp="$LOC"; [[ "$_lp" == . ]] && _lp="$PWD"
        echo -e "  ${CR}e:${C0} $(_t 'not bulk-deleting files in %s. Name a folder like downloads or /tmp.' "$(_human_path "$_lp")")"
        exit 1
      fi
      DEL_FIND="find $(_q "$LOC") -type f"
      [[ -n "$FTYPE" ]]           && DEL_FIND+=" \( $(filetype_patterns "$FTYPE") \)"
      [[ -n "$FEXT" ]]            && DEL_FIND+=" -name $(_q "*.$FEXT")"
      [[ -n "$SIZE_FIND" ]]       && DEL_FIND+=" ${SIZE_FIND}"
      [[ -n "${MTIME_ARG:-}" ]]   && DEL_FIND+=" -mtime ${MTIME_ARG}"
      DEL_FIND+=" -not -path '*/.*'"
      CMD="${DEL_FIND} -print -delete 2>/dev/null"
      INTENT="delete-bulk"; IS_DESTRUCTIVE=true
    elif [[ "$INPUT" =~ ^[^[:space:]]+[[:space:]]+(the[[:space:]]+)?((file|folder|directory)[[:space:]]+)?(.+)$ ]]; then
      _what="${BASH_REMATCH[4]}"
      TARGET=$(_path "$_what")
      if [[ ! -e "$TARGET" && "$_what" =~ ^(.+)[[:space:]]+(in|from|inside)[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?([^[:space:]]+)$ ]]; then
        _nm="${BASH_REMATCH[1]}"; _dir=$(_path "${BASH_REMATCH[4]}")
        # "the old.bak file in documents": the word after the name says what it is
        [[ -d "$_dir" && ! -e "$_dir/$_nm" && "$_nm" =~ ^(.+)[[:space:]]+(file|folder|directory)$ ]] && _nm="${BASH_REMATCH[1]}"
        [[ -d "$_dir" ]] && TARGET="$_dir/$_nm"
      fi
      if [[ ! -e "$TARGET" && "$_what" =~ ^(.+)[[:space:]]+(file|folder|directory)$ && -e "$(_path "${BASH_REMATCH[1]}")" ]]; then
        TARGET=$(_path "${BASH_REMATCH[1]}")
      fi
      if [[ -e "$TARGET" || -L "$TARGET" ]]; then
        if _protected_path "$TARGET"; then
          echo -e "  ${CR}e:${C0} $(_t 'refusing to delete %s. That would break your system or wipe your home folder.' "$TARGET")"
          exit 1
        fi
        CMD=$(_trash_or_rm "$TARGET"); INTENT="delete"; IS_DESTRUCTIVE=true
      elif [[ "$I" =~ (file|folder|directory|\.|/) ]]; then
        echo -e "  ${CR}e:${C0} $(_t "there's no file or folder called %s" "${CB}${TARGET}${C0}")"
        echo -e "  ${CD}$(_t 'Check the name with: e find %s' "${TARGET##*/}")${C0}"
        exit 1
      fi
    fi
  fi
fi

# ── MOVE / COPY ───────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  if [[ "$INPUT" =~ ^(move|mv|copy|cp|duplicate)[[:space:]]+(.+)[[:space:]]+(to|into|in)[[:space:]]+(.+)$ ]]; then
    _verb="${BASH_REMATCH[1],,}"
    SRC=$(_path "${BASH_REMATCH[2]}"); DST=$(_path "${BASH_REMATCH[4]}")
    if [[ ! -e "$SRC" ]]; then
      echo -e "  ${CR}e:${C0} $(_t "there's no file or folder called %s" "${CB}${SRC}${C0}")"
      exit 1
    fi
    if [[ "$_verb" =~ ^(move|mv)$ ]]; then
      CMD="mv -iv $(_q "$SRC") $(_q "$DST")"; INTENT="move"
    else
      CMD="cp -riv $(_q "$SRC") $(_q "$DST")"; INTENT="copy"
    fi
  elif [[ "$INPUT" =~ ^(rename)[[:space:]]+(.+)[[:space:]]+(to|as)[[:space:]]+(.+)$ ]]; then
    SRC=$(_path "${BASH_REMATCH[2]}"); DST="${BASH_REMATCH[4]}"
    [[ -e "$SRC" ]] || { echo -e "  ${CR}e:${C0} $(_t "there's no file or folder called %s" "${CB}${SRC}${C0}")"; exit 1; }
    [[ "$DST" == */* ]] || DST="$(dirname "$SRC")/$DST"
    CMD="mv -iv $(_q "$SRC") $(_q "$DST")"; INTENT="move"
  elif [[ "$INPUT" =~ ^(make|create|new)[[:space:]]+(a[[:space:]]+)?(new[[:space:]]+)?(folder|directory|dir)[[:space:]]+(called[[:space:]]+|named[[:space:]]+)?(.+)$ ]]; then
    CMD="mkdir -pv $(_q "$(_path "${BASH_REMATCH[6]}")")"; INTENT="mkdir"
  elif [[ "$INPUT" =~ ^(make|create|new)[[:space:]]+(a[[:space:]]+)?(new[[:space:]]+)?(named|called)[[:space:]]+([^[:space:]]+)[[:space:]]+(folder|directory|dir)$ ]]; then
    # "photos2 named folder make": Hindi, Urdu and Bengali put the name first
    CMD="mkdir -pv $(_q "$(_path "${BASH_REMATCH[5]}")")"; INTENT="mkdir"
  fi
fi

# ── GIT ───────────────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]] && git rev-parse --is-inside-work-tree &>/dev/null; then
  if   [[ "$I" =~ ^(push|upload)[[:space:]]+(my[[:space:]]+|the[[:space:]]+)?(code|changes|commits|work)$ ]]; then I="git push"
  elif [[ "$I" =~ ^(pull|get|download)[[:space:]]+(the[[:space:]]+)?(latest|newest|changes|updates)([[:space:]]+(code|changes))?$ ]]; then I="git pull"
  elif [[ "$I" =~ ^(what[[:space:]]+did[[:space:]]+i[[:space:]]+change|what.s[[:space:]]+changed|show[[:space:]]+(my[[:space:]]+)?changes)$ ]]; then I="git status"
  elif [[ "$INPUT" =~ ^([Cc]ommit|[Ss]ave)[[:space:]]+(my[[:space:]]+|the[[:space:]]+|all[[:space:]]+)?(changes|work|code)([[:space:]]+(as|with[[:space:]]+message|message)[[:space:]]+(.+))?$ ]]; then
    _msg="${BASH_REMATCH[6]}"; _msg="${_msg#\"}"; _msg="${_msg%\"}"
    if [[ -z "$_msg" ]]; then
      _msg=$(ask_input "$(_t 'Commit message:')")
      [[ -n "$_msg" ]] || exit 0
    fi
    CMD="git add -A && git commit -m $(_q "$_msg")"; INTENT="git-commit"
  fi
fi
if [[ -z "$CMD" && "$I" =~ (^|[[:space:]])git([[:space:]]|$) ]]; then
  [[ "$I" =~ git[[:space:]]+(status|changes|modified)       ]] && CMD="git status"
  [[ "$I" =~ git[[:space:]]+(log|history|commits|past)      ]] && CMD="git log --oneline -15"
  [[ "$I" =~ git[[:space:]]+(push|upload|sync up)           ]] && { CMD="git push"; IS_DESTRUCTIVE=true; }
  [[ "$I" =~ git[[:space:]]+(pull|fetch|sync down|download) ]] && CMD="git pull"
  [[ "$I" =~ git[[:space:]]+(add|stage)                     ]] && CMD="git add -A && git status"
  [[ "$I" =~ git[[:space:]]+diff                            ]] && CMD="git diff"
  [[ -n "$CMD" ]] && INTENT="git"
fi

# ── KAL OS ────────────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]] && command -v kal-theme &>/dev/null; then
  [[ "$I" =~ (enable glass|glass mode|turn on glass|glassmorphism)   ]] && CMD="kal-theme glass"       && INTENT="kal"
  [[ "$I" =~ (performance mode|disable glass|no blur|turn off glass) ]] && CMD="kal-theme performance" && INTENT="kal"
  [[ "$I" =~ (theme status|current theme|what.*theme)                ]] && CMD="kal-theme status"      && INTENT="kal"
fi
if [[ -z "$CMD" && "$I" =~ ^(reload|restart)[[:space:]]+(the[[:space:]]+)?(bar|waybar|panel)$ ]] && command -v waybar &>/dev/null; then
  CMD="pkill -x waybar; nohup waybar >/dev/null 2>&1 &"; INTENT="kal"
fi

# ── RESTART / SHUTDOWN ────────────────────────────────────────────────────────
_PC="(the[[:space:]]+|my[[:space:]]+|this[[:space:]]+)?(computer|pc|system|machine|laptop|device)"
if [[ -z "$CMD" ]]; then
  # "schedule a shutdown in 30 minutes" is "shutdown in 30 minutes"
  _PW="$I"
  [[ "$I" =~ ^schedule[[:space:]]+((a|the)[[:space:]]+)?(shut[[:space:]]?down|reboot|restart)[[:space:]]+(.+)$ ]] && _PW="${BASH_REMATCH[3]} ${BASH_REMATCH[4]}"
  if   [[ "$I" =~ ^(cancel|abort|stop)[[:space:]]+(the[[:space:]]+)?(shutdown|reboot|restart) ]]; then
    CMD="sudo shutdown -c"; INTENT="power-cancel"
  elif [[ "$_PW" =~ ^(shut[[:space:]]?down|power[[:space:]]off|turn[[:space:]]off|poweroff|reboot|restart)([[:space:]]+${_PC})?[[:space:]]+(in[[:space:]]+|after[[:space:]]+)?([0-9]+)[[:space:]]*(minutes?|mins?|m|hours?|hrs?|h)$ ]]; then
    MINS="${BASH_REMATCH[6]}"
    [[ "${BASH_REMATCH[7]}" == h* ]] && MINS=$(( MINS * 60 ))
    [[ "$_PW" =~ ^(reboot|restart) ]] && CMD="sudo shutdown -r +${MINS}" || CMD="sudo shutdown +${MINS}"
    IS_DESTRUCTIVE=true; INTENT="power-later"
  elif [[ "$I" =~ ^(restart|reboot)([[:space:]]+now)?([[:space:]]+${_PC})?([[:space:]]+now)?$ ]]; then
    CMD="sudo reboot"; IS_DESTRUCTIVE=true; INTENT="power-reboot"
  elif [[ "$I" =~ ^(shut[[:space:]]?down|power[[:space:]]off|turn[[:space:]]off|poweroff)([[:space:]]+now)?([[:space:]]+${_PC})?([[:space:]]+now)?$ ]]; then
    CMD="sudo poweroff"; IS_DESTRUCTIVE=true; INTENT="power-off"
  elif [[ "$I" =~ ^(sleep|suspend)([[:space:]]+${_PC})?$ ]]; then
    CMD="systemctl suspend"; IS_DESTRUCTIVE=true; INTENT="power-sleep"
  elif [[ "$I" =~ ^lock([[:space:]]+(the[[:space:]]+|my[[:space:]]+)?(screen|computer|pc|laptop))?$ ]]; then
    CMD="_e_lock"; X_SHOW=$(_e_lock_show); INTENT="lock"
  fi
fi

# ── SERVICE MANAGEMENT ────────────────────────────────────────────────────────
_svc_alias() {
  case "$1" in
    wifi|wi-fi|network|networking|internet) echo "NetworkManager" ;;
    printer|printers|printing)              echo "cups" ;;
    # Debian and Ubuntu call it ssh (/usr/sbin isn't in their PATH, so it's found by its service)
    ssh)                                    if [[ -e "${E_UNIT_ROOT:-}/usr/lib/systemd/system/ssh.service" || -e "${E_UNIT_ROOT:-}/lib/systemd/system/ssh.service" ]]; then echo ssh; else echo sshd; fi ;;
    *)                                      echo "$1" ;;
  esac
}

_is_service() {
  local n="$1"
  [[ " ${E_KNOWN_SERVICES:-} " == *" $n "* ]] && return 0
  case "${E_SVC_MGR:-}" in
    systemd)    systemctl list-unit-files "${n}.service" --no-legend 2>/dev/null | grep -q . ;;
    openrc|sysv) [[ -e "/etc/init.d/$n" ]] ;;
    runit)      [[ -d "/etc/sv/$n" ]] ;;
    *)          return 1 ;;
  esac
}

if [[ -z "$CMD" ]]; then
  SVC_ACTION=""; SVC_NAME=""
  if [[ "$I" =~ ^(start|stop|restart|reload|enable|disable|status|turn[[:space:]]on|turn[[:space:]]off)[[:space:]]+(the[[:space:]]+)?(service[[:space:]]+)?([a-z0-9_.@-]+)([[:space:]]+service)?$ ]]; then
    SVC_ACTION="${BASH_REMATCH[1]}"; SVC_NAME="${BASH_REMATCH[4]}"
  elif [[ "$I" =~ ^(status[[:space:]]+of|is)[[:space:]]+(the[[:space:]]+)?([a-z0-9_.@-]+)[[:space:]]*(running|on|working)?$ && -n "${BASH_REMATCH[4]}${BASH_REMATCH[1]#is}" ]]; then
    SVC_ACTION="status"; SVC_NAME="${BASH_REMATCH[3]}"
  elif [[ "$I" =~ ^([a-z0-9_.@-]+)[[:space:]]+(start|stop|restart|reload|enable|disable|status)$ ]]; then
    SVC_NAME="${BASH_REMATCH[1]}"; SVC_ACTION="${BASH_REMATCH[2]}"
  fi
  case "$SVC_ACTION" in "turn on") SVC_ACTION="start" ;; "turn off") SVC_ACTION="stop" ;; esac

  if [[ -n "$SVC_NAME" && "$SVC_NAME" =~ ^(sound|audio)$ && "$SVC_ACTION" == "restart" ]]; then
    CMD="systemctl --user restart pipewire pipewire-pulse wireplumber 2>/dev/null || pulseaudio -k"
    INTENT="service-sound"
  elif [[ -n "$SVC_NAME" ]]; then
    _svc_real=$(_svc_alias "$SVC_NAME")
    if _is_service "$_svc_real"; then
      SVC_NAME="$_svc_real"
      CMD=$(_svc "$SVC_ACTION" "$SVC_NAME")
      [[ "$SVC_ACTION" != "status" ]] && IS_DESTRUCTIVE=true
      INTENT="service"
    elif [[ "$SVC_ACTION" == "stop" ]]; then
      KILL_NAME="$SVC_NAME"
    elif [[ "$SVC_ACTION" == "restart" ]] && pgrep -x "$SVC_NAME" &>/dev/null; then
      CMD="pkill -x $(_q "$SVC_NAME"); sleep 1; nohup $(_q "$SVC_NAME") >/dev/null 2>&1 &"
      IS_DESTRUCTIVE=true; INTENT="restart-app"
    elif [[ "$I" == "$SVC_NAME "* ]] && ! _e_runnable "$SVC_NAME" && [[ -f "${_E_LIB_DIR}/brain.sh" ]] &&
         { declare -f _brain_cmd_near &>/dev/null || source "${_E_LIB_DIR}/brain.sh"; } && [[ -n "$(_brain_cmd_near "$SVC_NAME")" ]]; then
      # "gti status": not a service, but a command with a typo (the brain offers git)
      :
    elif [[ "$SVC_ACTION" != "start" ]]; then
      echo -e "  ${CY}$(_t "There's no service or running program called %s." "${CB}${SVC_NAME}${C0}${CY}")${C0}"
      echo -e "  ${CD}$(_t "See what's running with: e services")${C0}"
      exit 1
    fi
  fi
fi

# ── CLOSE / KILL PROGRAMS ─────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  FORCE=false
  [[ "$I" =~ (force|-9|won.t close|frozen|not responding|hung) ]] && FORCE=true
  # "kill whatever is on port 3000" is about a port, not a program called whatever
  if [[ -z "${KILL_NAME:-}" && ! "$I" =~ port[[:space:]]+[0-9]+ && "$I" =~ ^(force[[:space:]]+)?(kill|close|quit|exit|end|stop)[[:space:]]+(-[a-z0-9]+[[:space:]]+)*(the[[:space:]]+)?((process|processes|program|app|application)[[:space:]]+)?([a-z0-9_.+-]+)([[:space:]].*)?$ ]]; then
    KILL_NAME="${BASH_REMATCH[7]}"
    [[ "$KILL_NAME" == -* ]] && KILL_NAME=""
  fi
  # "firefox is frozen", "firefox is not responding": force it closed
  if [[ -z "${KILL_NAME:-}" && "$I" =~ ^((my|the)[[:space:]]+)?([a-z0-9_.+-]+)[[:space:]]+((is|has)[[:space:]]+)?(frozen|froze|stuck|hung|hanging|not[[:space:]]+responding|unresponsive|locked[[:space:]]+up)$ ]] &&
     _fz="${BASH_REMATCH[3]}" && ! [[ "$_fz" =~ ^(it|this|that|everything|computer|pc|laptop|system|screen|display|monitor|mouse|cursor|keyboard|touchpad|trackpad|desktop|machine|wifi|wi-fi|internet|network|connection|sound|audio|printer|phone|update|download)$ ]]; then
    KILL_NAME="$_fz"; FORCE=true
  fi
  # "kill 1234": a process number
  if [[ "${KILL_NAME:-}" =~ ^[0-9]+$ && "$I" =~ ^(force[[:space:]]+)?kill[[:space:]] ]]; then
    if [[ ! -d "/proc/$KILL_NAME" ]] && ! kill -0 "$KILL_NAME" 2>/dev/null; then
      echo -e "  ${CY}$(_t 'Nothing called %s is running.' "${CB}${KILL_NAME}${C0}${CY}")${C0}"
      exit 0
    fi
    $FORCE && CMD="kill -9 $KILL_NAME" || CMD="kill $KILL_NAME"
    KILL_NAME="$(cat "/proc/$KILL_NAME/comm" 2>/dev/null || echo "$KILL_NAME")"
    IS_DESTRUCTIVE=true; INTENT="kill"
  elif [[ -n "${KILL_NAME:-}" ]]; then
    if ! command -v pkill &>/dev/null; then
      echo -e "  ${CR}e:${C0} $(_t 'closing programs needs pkill. Get it with: e install procps')"
      exit 1
    elif pgrep -x "$KILL_NAME" &>/dev/null; then
      :
    else
      mapfile -t _cands < <(ps -eo comm= 2>/dev/null | grep -i -F -- "$KILL_NAME" | sort -u | head -8)
      if (( ${#_cands[@]} == 1 )); then
        KILL_NAME="${_cands[0]}"
      elif (( ${#_cands[@]} > 1 )); then
        SEL=$(helper_box "e: $(_t close)" "$(_t 'Which one?')" "${_cands[@]}")
        [[ "$SEL" == "0" ]] && exit 0
        KILL_NAME="${_cands[$((SEL-1))]}"
      else
        echo -e "  ${CY}$(_t 'Nothing called %s is running.' "${CB}${KILL_NAME}${C0}${CY}")${C0}"
        exit 0
      fi
    fi
    $FORCE && CMD="pkill -9 -x $(_q "$KILL_NAME")" || CMD="pkill -x $(_q "$KILL_NAME")"
    IS_DESTRUCTIVE=true; INTENT="kill"
  fi
fi

# ── PACKAGES ──────────────────────────────────────────────────────────────────
_pkg_list() {
  local pl="" pw
  for pw in $1; do
    pw="${pw%,}"; pw="${pw,,}"
    case "$pw" in and|the|a|an|package|packages|app|apps|program|programs|please|for|me|latest|newest|version|of|called|named|"&"|"") continue ;; esac
    [[ "$pw" =~ ^[a-z0-9@][a-z0-9._+@/-]*$ ]] || { echo "BAD:$pw"; return 1; }
    pl+="${pl:+ }$pw"
  done
  echo "$pl"
}

# ── E ULTRA ITSELF ────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]] && declare -f _e_self_update &>/dev/null; then
  if [[ "$I" =~ ^((update|upgrade)[[:space:]]+(yourself|itself|e|e[[:space:]-]?ultra)|self[[:space:]-]?update)$ ]]; then
    CMD="_e_self_update"; INTENT="self-update"; IS_DESTRUCTIVE=true
  elif [[ "$I" =~ ^(check[[:space:]]+for[[:space:]]+(e[[:space:]-]?ultra|e)[[:space:]]+updates?|is[[:space:]]+there[[:space:]]+an?[[:space:]]+new(er)?[[:space:]]+(version[[:space:]]+of[[:space:]]+)?(e[[:space:]-]?ultra|e)|what[[:space:]]+version[[:space:]]+(are[[:space:]]+you|is[[:space:]]+this|of[[:space:]]+e([[:space:]-]?ultra)?[[:space:]]+(is[[:space:]]+this|do[[:space:]]+i[[:space:]]+have)))$ ]]; then
    CMD="_e_self_update check"; INTENT="self-check"
  fi
fi

# "get a browser", "i need a calculator": one word for a kind of app counts
# only here, after the rules that know other meanings ("get a screenshot")
if [[ -z "$CMD" && "$I" =~ $_E_AK_RE ]] && declare -f _app_kind_offer &>/dev/null; then
  _ak_verb="${BASH_REMATCH[1]}"; _ak_what="${BASH_REMATCH[5]}"
  [[ "$_ak_verb" == install || "$_ak_verb" == download ]] || _app_kind_offer "$_ak_what" late || true
fi

if [[ -z "$CMD" ]]; then
  PKG=""
  # "install steam on my laptop", "remove vlc from this pc": the place isn't part of the name
  [[ "$I" =~ ^((re|un)?install|remove|get|purge)[[:space:]].+[[:space:]]+((from|on|off|onto|to)[[:space:]]+(my|this|the)[[:space:]]+(computer|pc|laptop|system|machine|device))$ ]] && I="${I%[[:space:]]"${BASH_REMATCH[3]}"}"
  if [[ "$I" =~ ^(install|get|uninstall|remove)[[:space:]]+(.+)[[:space:]]+from[[:space:]]+(the[[:space:]]+)?(aur|flathub|flatpak|ubuntu|debian|fedora|opensuse|alpine|void|arch)$ ]]; then
    _verb="${BASH_REMATCH[1]}"; _what="${BASH_REMATCH[2]}"; SRC="${BASH_REMATCH[4],,}"
    case "$_verb" in uninstall|remove) _act=remove ;; *) _act=install ;; esac
    [[ "$SRC" == flatpak ]] && SRC=flathub
    if [[ "$SRC" == flathub ]] && _id=$(_src_flatpak_id "$_what"); then
      PKG="$_what"; SRC_WHAT="$_what"; CMD="_src_$_act flathub $(_q "$_id")"
    elif PKG=$(_pkg_list "$_what"); then
      for _p in $PKG; do
        _id="$_p"; [[ "$SRC" == flathub ]] && { _src_flatpak_id "$_p" >/dev/null && _id=$(_src_flatpak_id "$_p"); }
        CMD+="${CMD:+ && }_src_$_act $SRC $(_q "$_id")"
      done
    fi
    INTENT="package-$_act-src"; IS_DESTRUCTIVE=true
  elif [[ "$I" =~ ^(install|uninstall)[[:space:]]+.+[[:space:]]+from[[:space:]]+(the[[:space:]]+)?[a-z0-9.-]+$ ]]; then
    echo -e "  ${CR}e:${C0} $(_t 'e can install from: %s' "aur, flathub, ubuntu, debian, fedora, opensuse, alpine, void, arch")"
    exit 1
  elif [[ "$I" =~ ^((set[[:space:]]*up|install|get|enable)[[:space:]]+(waydroid|android)|(install|run|get|use)[[:space:]]+android[[:space:]]+apps?)$ ]]; then
    CMD="_e_android_app"; INTENT="android-app"; IS_DESTRUCTIVE=true
  elif [[ "$I" =~ ^reinstall[[:space:]]+(.+)$ ]]; then
    PKG=$(_pkg_list "${BASH_REMATCH[1]}") && CMD="$(_pkg remove "$PKG") && $(_pkg install "$PKG")"
    IS_DESTRUCTIVE=true; INTENT="reinstall"
  elif [[ "$I" =~ ^(uninstall|remove|purge|get[[:space:]]rid[[:space:]]of)[[:space:]]+(.+)$ ]] && _what="${BASH_REMATCH[2]}" &&
       ! [[ "$_what" =~ ^(the[[:space:]]+)?(user|account|user[[:space:]]+account)[[:space:]]+[^[:space:]]+$ ]]; then
    # "remove user bob" is a user account (e's command dictionary), not packages
    if _fp=$(_e_flatpak_id "$_what"); then PKG="$_what"; CMD="flatpak uninstall -y $(_q "$_fp")"
    else PKG=$(_pkg_list "$_what") && CMD=$(_pkg remove "$PKG"); fi
    IS_DESTRUCTIVE=true; INTENT="package-remove"
  elif [[ "$I" =~ ^(search|look[[:space:]]up|find)[[:space:]]+(for[[:space:]]+)?(a[[:space:]]+)?(package|pkg)s?[[:space:]]+(for[[:space:]]+|called[[:space:]]+|named[[:space:]]+)?([a-z0-9._+-]+)$ ]]; then
    PKG="${BASH_REMATCH[6]}"; CMD=$(_pkg search "$PKG"); INTENT="package-search"
  elif [[ "$I" =~ ^get[[:space:]]+(the[[:space:]]+)?(.+)$ ]] && _get="${BASH_REMATCH[2]}" && declare -f _pkg_table &>/dev/null && _pkg_table "$_get" >/dev/null; then
    # "get" only installs apps e knows by name, so "get the time" isn't an install
    INTENT="package-install"
    if PKG=$(_pkg_list "$_get"); then _pkg_install_cmd "$PKG"; fi
    IS_DESTRUCTIVE=true
  elif [[ "$I" =~ ^download[[:space:]]+(the[[:space:]]+)?([a-z0-9][a-z0-9._+-]*)$ ]] && _get="${BASH_REMATCH[2]}" && declare -f _pkg_table &>/dev/null &&
       { _pkg_table "$_get" >/dev/null || { ! _e_english "$_get" && _pkg_exists "$_get"; }; }; then
    # "download vlc": a package is installed; "download the report" isn't one
    INTENT="package-install"
    if PKG=$(_pkg_list "$_get"); then _pkg_install_cmd "$PKG"; fi
    IS_DESTRUCTIVE=true
  elif ! [[ "$I" =~ ^install[[:space:]]+(the[[:space:]]+|all[[:space:]]+)?updates$ ]] && [[ "$I" =~ ^(install|add[[:space:]]+package|add[[:space:]]+packages)[[:space:]]+(.+)$ ]]; then
    INTENT="package-install"
    if PKG=$(_pkg_list "${BASH_REMATCH[2]}"); then
      if declare -f _pkg_install_cmd &>/dev/null; then _pkg_install_cmd "$PKG"; else CMD=$(_pkg install "$PKG"); fi
    fi
    IS_DESTRUCTIVE=true
  elif [[ "$I" =~ ^(update|upgrade|install[[:space:]]updates|get[[:space:]]updates|check[[:space:]]for[[:space:]]updates)([[:space:]]+(my|the))?([[:space:]]+(system|computer|pc|packages|everything|all|apps|software|linux))?([[:space:]]+(and|then)[[:space:]]+(restart|reboot|shut[[:space:]]*down|turn[[:space:]]+off|power[[:space:]]+off))?$ ]]; then
    CMD=$(_pkg update); IS_DESTRUCTIVE=true; INTENT="package-update"
    # apps from Flathub update apart from the system (no sudo: it asks itself)
    type -P flatpak &>/dev/null && [[ "$CMD" != *"flatpak update"* ]] && CMD+=" && flatpak update -y"
    [[ "${E_PKG_ATOMIC:-}" == readonly ]] && echo -e "  ${CD}$(_t 'This system updates itself. This updates your apps.')${C0}" >&2
    [[ "$I" =~ (restart|reboot)$ ]] && { CMD="${CMD} && sudo reboot"; INTENT="package-update-reboot"; }
    [[ "$I" =~ (down|off)$ ]] && { CMD="${CMD} && sudo poweroff"; INTENT="package-update-off"; }
  fi
  if [[ "$PKG" == BAD:* ]]; then
    echo -e "  ${CR}e:${C0} $(_t "\"%s\" doesn't look like a package name." "${PKG#BAD:}")"
    echo -e "  ${CD}$(_t 'Try: e search package <name>')${C0}"
    exit 1
  fi
fi

# ── OPEN APPS, FILES AND LINKS ────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then
  _app_query=""
  if [[ "$INPUT" =~ ^(open|launch|run|start|boot[[:space:]]up|fire[[:space:]]up|load)[[:space:]]+(.+)$ ]]; then
    _app_query="${BASH_REMATCH[2]}"
  elif [[ "$I" =~ ^(launch|open)$ ]]; then
    _app_query=$(ask_input "$(_t 'Which app?')")
    [[ -z "$_app_query" ]] && exit 0
  fi
  if [[ -n "$_app_query" ]]; then
    _target=$(_path "$_app_query")
    # "open the downloads folder", "open my notes.txt file", "open the vlc app":
    # the name without the words around it
    _q_name="$_app_query"
    while [[ "$_q_name" =~ ^(the|my|a|an|this|that|file|folder|directory|app|application|program)[[:space:]]+(.+)$ ]]; do _q_name="${BASH_REMATCH[2]}"; done
    [[ "$_q_name" =~ ^(.+)[[:space:]]+(folder|directory|dir|file|app|application|program)$ ]] && _q_name="${BASH_REMATCH[1]}"
    if [[ ! -e "$_target" && "$_q_name" != "$_app_query" ]]; then
      _t2=$(_path "$_q_name"); [[ -e "$_t2" ]] && _target="$_t2"
    fi
    # "open google.com": a site, unless there's a file by that name
    [[ ! -e "$_target" && "${_app_query,,}" =~ ^[a-z0-9-]+(\.[a-z0-9-]+)*\.(com|org|net|io|dev|edu|gov|co|uk|de|fr|es|br|in|ru|cn|kr|app|ai|tv|me|gg|info)(/[^[:space:]]*)?$ ]] && _app_query="https://$_app_query"
    if [[ "$_app_query" =~ ^(https?://|www\.) ]]; then
      CMD="${E_OPEN_CMD:-xdg-open} $(_q "$_app_query") >/dev/null 2>&1 &"; INTENT="open-url"; TARGET="$_app_query"
    elif [[ -e "$_target" ]]; then
      CMD="${E_OPEN_CMD:-xdg-open} $(_q "$_target") >/dev/null 2>&1 &"; INTENT="open-file"; TARGET="$_target"
    else
      _q_clean="${_q_name,,}"
      _resolved=""
      if declare -f _apps_launch &>/dev/null; then
        _resolved=$(_apps_launch "$_q_clean") || _resolved=""
      fi
      if [[ -n "$_resolved" ]]; then
        TARGET="${_resolved%%$'\t'*}"
        CMD="nohup ${_resolved#*$'\t'} >/dev/null 2>&1 &"; INTENT="launch-app"
      elif _e_runnable "${_app_query%% *}"; then
        TARGET="$_app_query"
        CMD="$_app_query"; INTENT="launch-cmd"; IS_DESTRUCTIVE=true
        # "e run grep 'a b' notes.txt": keep the quotes you typed
        [[ ${#E_ARGV[@]} -gt 1 && "${E_ARGV[0],,}" =~ ^(open|launch|run|start|load)$ && "${E_ARGV[*]:1}" == "$_app_query" ]] && CMD=$(_e_argv_cmd "${E_ARGV[@]:1}")
      else
        echo -e "  ${CY}$(_t 'No app, file or command called %s.' "${CB}${_q_name}${C0}${CY}")${C0}"
        echo -e "  ${CD}$(_t 'Install it with: e install %s' "${_q_clean%% *}")${C0}"
        exit 1
      fi
    fi
  fi
fi

# ── CODING WITH AI ────────────────────────────────────────────────────────────
# "code a snake game", "write a script that...": Claude Code if it's there, else a local model
if [[ -z "$CMD" ]]; then
  _req=""
  if [[ "$INPUT" =~ ^code[[:space:]]+(.+)$ ]]; then _req="${BASH_REMATCH[1]}"
  elif [[ "$I" =~ ^(write|make|build)[[:space:]](.*[[:space:]])?(code|script|app|program|game|website)s?([[:space:]]|$) ]]; then _req="$INPUT"
  fi
  [[ "$_req" == . || -e "$_req" ]] && _req=""
  if [[ -n "$_req" ]]; then
    if command -v claude &>/dev/null; then
      CMD="claude ${_req@Q}"; INTENT="code-ai"
    elif [[ "$I" =~ ^code[[:space:]] ]]; then
      if command -v ollama &>/dev/null || [[ -n "${E_ULTRA_CODEGEN_CMD:-}" ]]; then
        CMD="_codegen_run ${_req@Q} ai"; INTENT="code-ai-local"
      else
        echo -e "  ${CR}e:${C0} $(_t 'e code needs Claude Code or a local AI model.')"
        echo -e "  ${CD}$(_t 'Get Claude Code: e install claude code')${C0}"
        echo -e "  ${CD}$(_t 'Or a free local model: e install ollama')${C0}"
        exit 1
      fi
    fi
  fi
fi

# ── CODE GENERATION ───────────────────────────────────────────────────────────
if [[ -z "$CMD" ]] && declare -f _codegen_detect &>/dev/null && _codegen_detect "$I"; then
  INTENT="codegen"
  CMD="_codegen_run ${INPUT@Q}"
fi

# ── EXTERNAL HOOK ─────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]] && [[ -n "$E_HOOK" && -x "$E_HOOK" ]]; then
  HOOK_OUT=$("$E_HOOK" "$INPUT" 2>/dev/null) && CMD="$HOOK_OUT"
fi

# ─────────────────────────────────────────────────────────────────────────────
# FALLBACK: ask for missing details, or suggest close matches
# ─────────────────────────────────────────────────────────────────────────────
if [[ -z "$CMD" ]]; then

  if [[ "$I" =~ ^(install|uninstall|remove|reinstall|purge)$ ]]; then
    ACTION="${BASH_REMATCH[1]}"
    case "$ACTION" in install) _askq='What do you want to install?' ;; reinstall) _askq='What do you want to reinstall?' ;; *) _askq='What do you want to uninstall?' ;; esac
    PKG=$(ask_input "$(_t "$_askq")")
    [[ -z "$PKG" ]] && exit 0
    exec bash "$SELF" "${ACTION}" "${PKG}"
  fi

  if [[ "$I" =~ ^(find|search|locate)[[:space:]]*(files?|me)?$ ]]; then
    SEL=$(helper_box "e: $(_t find)" "$(_t 'What do you want to find?')" \
      "$(_t "Images     (jpg, png, gif...)")" \
      "$(_t "Videos     (mp4, mkv, avi...)")" \
      "$(_t "Audio      (mp3, flac, wav...)")" \
      "$(_t "Documents  (pdf, docx, txt...)")" \
      "$(_t "Archives   (zip, tar, gz...)")" \
      "$(_t "Temp and junk files")" \
      "$(_t "By name...")" \
      "$(_t "By size...")")
    case "$SEL" in
      1) exec bash "$SELF" find images ;;
      2) exec bash "$SELF" find videos ;;
      3) exec bash "$SELF" find audio ;;
      4) exec bash "$SELF" find documents ;;
      5) exec bash "$SELF" find archives ;;
      6) exec bash "$SELF" find temp files ;;
      7) N=$(ask_input "$(_t 'Name or pattern (e.g. invoice or *.conf):')"); [[ -n "$N" ]] && exec bash "$SELF" find files named "${N}"; exit 0 ;;
      8) S=$(ask_input "$(_t 'Size (e.g. bigger than 100mb):')"); [[ -n "$S" ]] && exec bash "$SELF" find files "${S}"; exit 0 ;;
      *) exit 0 ;;
    esac
  fi

  if [[ "$I" =~ ^(kill|close|quit|stop|end)([[:space:]]+(a[[:space:]]+)?(process|app|program))?$ ]]; then
    mapfile -t PROCS < <(ps -eo comm= --sort=-%cpu 2>/dev/null | awk '!seen[$0]++' | grep -v -x -E 'ps|awk|bash|sh|e' | head -12) || true
    if (( ${#PROCS[@]} > 0 )); then
      SEL=$(helper_box "e: $(_t close)" "$(_t 'Which program? (busiest first)')" "${PROCS[@]}")
      [[ "$SEL" == "0" ]] && exit 0
      exec bash "$SELF" close "${PROCS[$((SEL-1))]}"
    fi
    PNAME=$(ask_input "$(_t 'Which program?')")
    [[ -z "$PNAME" ]] && exit 0
    exec bash "$SELF" close "${PNAME}"
  fi

  if [[ "$I" =~ ^(start|stop|restart|reload|enable|disable|status)([[:space:]]+(a[[:space:]]+)?service)?$ ]]; then
    SVC_ACTION="${BASH_REMATCH[1]}"
    mapfile -t SVCS < <(systemctl list-units --type=service --state=running --no-legend 2>/dev/null | awk '{print $1}' | sed 's/\.service$//' | head -15) || true
    if (( ${#SVCS[@]} > 0 )); then
      SEL=$(helper_box "e: $(_t services)" "$(_t 'Which service?') (${SVC_ACTION})" "${SVCS[@]}")
      [[ "$SEL" == "0" ]] && exit 0
      SVC_NAME="${SVCS[$((SEL-1))]}"
    else
      SVC_NAME=$(ask_input "$(_t 'Which service?') (${SVC_ACTION})")
      [[ -z "$SVC_NAME" ]] && exit 0
    fi
    exec bash "$SELF" "${SVC_ACTION}" "${SVC_NAME}"
  fi

  # "clean up", "clean my computer", "clean up the disk": ask what to clean
  if [[ "$I" =~ ^(clean|cleanup|clean[[:space:]]up|clear[[:space:]]up|free[[:space:]]up[[:space:]](space|disk|disk[[:space:]]space))$ ||
        "$I" =~ ^(clean|cleanup|clean[[:space:]]+up)[[:space:]]+((the|my)[[:space:]]+)?(system|computer|pc|laptop|machine|disk|drive|hard[[:space:]]+drive|ssd)$ ]]; then
    SEL=$(helper_box "e: $(_t 'clean up')" "$(_t 'What do you want to clean?')" \
      "$(_t 'Temp files in /tmp')" \
      "$(_t 'Package cache (downloaded installers)')" \
      "$(_t 'Trash')" \
      "$(_t 'Show the biggest folders in my home')")
    case "$SEL" in
      1) exec bash "$SELF" delete temp files in /tmp ;;
      2) CMD="$(_pkg_clean)"; INTENT="clean-cache"; IS_DESTRUCTIVE=true ;;
      3) CMD="$EMPTY_TRASH_CMD"; INTENT="empty-trash"; IS_DESTRUCTIVE=true ;;
      4) exec bash "$SELF" breakdown of space in home ;;
      *) exit 0 ;;
    esac
  fi
fi

# "edit photos", "video editor": a kind of app named with no verb (and in two
# words or more, so it can't be anything else)
if [[ -z "$CMD" && -f "$_E_LIB_DIR/appkinds.sh" ]]; then
  declare -f _app_kind_offer &>/dev/null || source "$_E_LIB_DIR/appkinds.sh"
  _app_kind_offer "$I" words || true
fi

# words e didn't know: typos, slang, short forms (lib/brain.sh)
if [[ -z "$CMD" && -f "${_E_LIB_DIR}/brain.sh" ]]; then
  # shellcheck source=lib/brain.sh
  source "${_E_LIB_DIR}/brain.sh"
  _brain
fi

if [[ -z "$CMD" ]]; then
  FLABELS=(
    "show disk space"        "show memory use"         "show busiest programs"
    "show network addresses" "about this computer"     "check temperature"
    "show recent system logs" "list running services"  "list disks"
    "find files"             "install something"       "install updates"
    "restart the computer"   "shut down the computer"  "check the internet"
    "show battery"
  )
  FKEYWORDS=(
    "disk space storage full drive df"
    "memory ram mem"
    "process processes slow busy cpu programs"
    "network ip address addresses interface"
    "system os distro linux version kernel specs computer hardware"
    "temperature temp hot thermal heat fan"
    "log logs journal syslog error errors"
    "service services daemon daemons systemctl"
    "disks drives partitions lsblk usb mounted"
    "find search locate where lost"
    "install package packages download"
    "update updates upgrade upgrades"
    "restart reboot"
    "shutdown poweroff halt"
    "internet online offline wifi connection connected"
    "battery charge charging"
  )
  FCMDS=(
    "$DISK_CMD"
    "free -h"
    "ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -15"
    "ip -brief addr show"
    "$ABOUT_CMD"
    "cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | awk '{printf \"%.1f°C\\n\",\$1/1000}'"
    "journalctl -n 50 --no-pager 2>/dev/null || tail -50 /var/log/syslog 2>/dev/null"
    "systemctl list-units --type=service --state=running 2>/dev/null || service --status-all 2>/dev/null"
    "lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE 2>/dev/null || df -h"
    "__interactive_find"
    "__interactive_install"
    "$(_pkg update)"
    "sudo reboot"
    "sudo poweroff"
    "$ONLINE_CMD"
    "$BATTERY_CMD"
  )
  FRISKY=" 11 12 13 "

  declare -a MATCH_LABELS=() MATCH_CMDS=() MATCH_IDX=()
  for idx in "${!FLABELS[@]}"; do
    for kw in ${FKEYWORDS[$idx]}; do
      if [[ " $I " == *" $kw "* ]]; then
        MATCH_LABELS+=("$(_t "${FLABELS[$idx]}")"); MATCH_CMDS+=("${FCMDS[$idx]}"); MATCH_IDX+=("$idx")
        break
      fi
    done
  done

  # the last thing e tries is an AI (lib/ai.sh); not for a command typed alone
  _ai_ok=false; _ai_now=""; _ai_who=""
  if [[ -f "${_E_LIB_DIR}/ai.sh" && ! ( "$INPUT" != *[[:space:]]* && "$(type -t -- "$INPUT" 2>/dev/null)" == file ) ]]; then
    # shellcheck source=lib/ai.sh
    source "${_E_LIB_DIR}/ai.sh"
    [[ "${E_SET[ai_help]:-ask}" != no ]] && _ai_t=$(_ai_tool) && { _ai_ok=true; _ai_who=$(_ai_name "$_ai_t"); }
  fi

  _pick=""
  if (( ${#MATCH_LABELS[@]} == 1 )); then
    if $DRY_RUN; then
      echo -e "  ${CL}$(_t 'Did you mean:')${C0} ${CB}${MATCH_LABELS[0]}${C0}?"
      exit 0
    else
      echo -e "\n  ${CL}$(_t 'Did you mean:')${C0} ${CB}${MATCH_LABELS[0]}${C0}?"
      printf "  %s " "$(_t '[y/N]')"
      _tty_read REPLY "n"
      # no: the AI can try, if there is one
      if _is_yes "$REPLY"; then _pick=0; else $_ai_ok || exit 0; fi
    fi
  elif (( ${#MATCH_LABELS[@]} > 1 )); then
    $_ai_ok && MATCH_LABELS+=("$(_t 'None of these: ask %s' "$_ai_who")")
    SEL=$(helper_box "e: $(_t 'did you mean?')" "$(_t 'Closest matches for "%s"' "${INPUT}")" "${MATCH_LABELS[@]}")
    [[ "$SEL" == "0" ]] && exit 0
    if (( SEL > ${#MATCH_CMDS[@]} )); then _ai_now=now; else _pick=$(( SEL - 1 )); fi
  fi
  if [[ -n "$_pick" ]]; then
    CMD="${MATCH_CMDS[$_pick]}"; INTENT="suggested"
    [[ "$FRISKY" == *" ${MATCH_IDX[$_pick]} "* ]] && IS_DESTRUCTIVE=true
    [[ "$CMD" == "__interactive_find" ]] && exec bash "$SELF" find
    [[ "$CMD" == "__interactive_install" ]] && exec bash "$SELF" install
  fi

  if [[ -z "$CMD" ]]; then
    _log_miss "$E_SAID"
    (( ${#MATCH_LABELS[@]} )) || echo -e "  ${CR}e:${C0} $(_t 'not sure what you mean by %s' "${CB}\"$*\"${C0}")"
    _ai_rc=2
    if declare -f _ai_offer &>/dev/null; then _ai_offer "$E_SAID" "$_ai_now" && _ai_rc=0 || _ai_rc=$?; fi
    if (( _ai_rc != 0 )); then
      # you turned down e's guess
      (( ${#MATCH_LABELS[@]} )) && exit 0
      if [[ "$(type -t -- "${INPUT%% *}" 2>/dev/null)" == file ]]; then
        echo -e "  ${CD}$(_t '%s is a command. Run it directly: %s' "${INPUT%% *}" "${INPUT}")${C0}"
      elif (( _ai_rc == 2 )) && [[ "${E_SET[ai_help]:-ask}" != no ]]; then
        echo -e "  ${CD}$(_t 'Run %s for examples, or let an AI help: %s' "${C0}e help${CD}" "${C0}e install claude code${CD}")${C0}"
      else
        echo -e "  ${CD}$(_t 'Run %s for examples.' "${C0}e help${CD}")${C0}"
      fi
      exit 1
    fi
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# EXPLAIN, PREVIEW, CONFIRM, RUN
# ─────────────────────────────────────────────────────────────────────────────
SIMPLE_MEM="_e_top_apps mem"
SIMPLE_CPU="_e_top_apps cpu"
SIMPLE_DISK="_e_simple_disk"
SIMPLE_IP="ip -brief -4 addr show 2>/dev/null | awk '\$1 != \"lo\" {print \$1 \": \" \$3}'"

_simplify() {
  (( ${E_SET[simplify]} >= 1 )) || return 0
  case "$INTENT" in
    process)
      if [[ "$CMD" == *sort=-%mem* ]]; then CMD="$SIMPLE_MEM"; _SIMPLE_LABEL="ps, top 4 programs by memory"
      else CMD="$SIMPLE_CPU"; _SIMPLE_LABEL="ps, top 4 programs by CPU"; fi ;;
    disk)
      [[ "$CMD" == "$DISK_CMD" ]] && { CMD="$SIMPLE_DISK"; _SIMPLE_LABEL="df, one line per disk"; }
      [[ "$CMD" == du\ -sh*'| head -20' ]] && CMD="${CMD%| head -20}| head -5" ;;
    network)
      [[ "$CMD" == ip\ * ]] && { CMD="$SIMPLE_IP"; _SIMPLE_LABEL="ip, one line per connection"; } ;;
    find)
      CMD="${CMD%| head -200}| head -10" ;;
    service-list)
      CMD="systemctl list-units --type=service --state=running --no-legend 2>/dev/null | awk '{print \$1}' | sed 's/\\.service\$//' | head -10"
      _SIMPLE_LABEL="systemctl, first 10 running services" ;;
    system)
      [[ "$CMD" == journalctl* ]] && CMD="journalctl -n 10 --no-pager -o cat 2>/dev/null || tail -10 /var/log/syslog 2>/dev/null" ;;
  esac
  return 0
}

# "a b c" -> "a, b and c"; items with spaces in them are separated by | ("vs code|gimp")
_and() {
  local -a w
  if [[ "$1" == *"|"* ]]; then IFS='|' read -ra w <<< "$1"; else read -ra w <<< "$1"; fi
  local n=${#w[@]} head
  if (( n <= 1 )); then echo "${1//|/}"
  else head=$(printf '%s, ' "${w[@]:0:n-1}"); _t '%s and %s' "${head%, }" "${w[n-1]}"
  fi
}

_explain() {
  case "$INTENT" in
    plugin*)          printf '%s' "$E_PLUGIN_WHY" ;;
    brain)            printf '%s' "$BRAIN_WHY" ;;
    ai)               printf '%s' "$AI_WHY" ;;
    raw)              printf '%s' "$E_RAW_WHY" ;;
    x|x-*)            if [[ -n "${X_A2:-}" ]]; then _t "$X_WHY" "$X_A1" "$X_A2"
                      elif [[ -n "${X_A1:-}" ]]; then _t "$X_WHY" "$X_A1"
                      else _t "$X_WHY"; fi ;;
    self-update)      _t 'Downloads the newest e ultra from GitHub and puts it in place of this one (%s).' "$VERSION" ;;
    self-check)       _t 'Checks GitHub for a newer e ultra. You have %s.' "$VERSION" ;;
    code-ai)          _t 'Asks Claude Code to do this in %s. It asks before it changes any file.' "$(_human_path "$PWD")" ;;
    code-ai-local)    _t 'Asks the local model %s (Ollama) to write this, and saves it in %s.' "$(_codegen_model)" "$(_human_path "$E_PROJECTS_DIR")" ;;
    codegen)          _t 'Writes a starter program and saves it in %s.' "$(_human_path "$E_PROJECTS_DIR")" ;;
    android-app)      if [[ "$CMD" == "_e_android_app "?* ]]; then _t '%s is an Android app. e can run it with Waydroid, which runs Android apps on Linux.' "$(_android_pretty "${CMD#_e_android_app }")"
                      else _t 'Sets up Waydroid, which runs Android apps on Linux.'; fi ;;
    config-edit)      _t 'Opens %s in your editor. e saves a copy first and checks the file after.' "$TARGET" ;;
    config-set)       _t 'Changes one setting in %s. e saves a copy first and puts it back if the change would break the file.' "$TARGET" ;;
    config-undo)      if [[ -n "${TARGET:-}" ]]; then _t 'Puts back the copy of %s that e saved before its last change.' "$TARGET"; else _t 'Puts back the last config file e changed.'; fi ;;
    config-show)      _t 'Shows %s.' "$TARGET" ;;
    big-files)        _t 'Lists the biggest files in %s (hidden files skipped).' "$(_human_path "$LOC")" ;;
    where)            _t "Shows which folder you're in." ;;
    list)             _t "Lists what's in %s." "$(_human_path "$LOC")" ;;
    list-all)         _t 'Lists everything in %s, hidden files included.' "$(_human_path "$LOC")" ;;
    new-file)         _t 'Creates an empty file called %s.' "$(_human_path "$TARGET")" ;;
    view-lines)
      if [[ "$_which" == last ]]; then _t 'Shows the last %s lines of %s.' "$_nl" "$(_human_path "$TARGET")"
      else _t 'Shows the first %s lines of %s.' "$_nl" "$(_human_path "$TARGET")"; fi ;;
    compress)         _t 'Packs %s into %s.' "$(_human_path "$SRC")" "$(_human_path "$DST")" ;;
    git-commit)       _t 'Saves all your changes in git with that message.' ;;
    about)            _t 'Shows a summary of this computer.' ;;
    battery)          _t 'Shows how charged the battery is.' ;;
    online)           _t 'Checks whether you can reach the internet.' ;;
    wifi)             _t 'Lists Wi-Fi networks in range.' ;;
    public-ip)        _t 'Asks ifconfig.me which IP address the internet sees you as.' ;;
    check-installed)  _t 'Checks whether %s is on this computer.' "$PKG" ;;
    extract)          _t 'Unpacks %s into this folder.' "$(_human_path "$ARCHIVE")" ;;
    find)             _t 'Searches %s for matching files (hidden files skipped).' "$(_human_path "$LOC")" ;;
    delete-bulk)      _t 'Permanently deletes every file listed above.' ;;
    delete)
      if [[ "$CMD" == gio\ trash* || "$CMD" == trash-put* ]]; then _t 'Moves %s to the trash (you can restore it).' "$(_human_path "$TARGET")"
      else _t 'Permanently deletes %s' "$(_human_path "$TARGET")"; fi ;;
    move)             _t 'Moves %s to %s. Asks before overwriting.' "$(_human_path "$SRC")" "$(_human_path "$DST")" ;;
    copy)             _t 'Copies %s to %s. Asks before overwriting.' "$(_human_path "$SRC")" "$(_human_path "$DST")" ;;
    mkdir)            _t 'Creates a new folder.' ;;
    git)              _t 'Runs git in this folder.' ;;
    kal)              _t 'Changes Kal OS desktop settings.' ;;
    power-cancel)     _t 'Cancels a scheduled shutdown or restart.' ;;
    power-later)
      if [[ "$CMD" == *" -r "* ]]; then _t 'Restarts the computer in %s minutes. Undo with: e cancel shutdown' "$MINS"
      else _t 'Turns the computer off in %s minutes. Undo with: e cancel shutdown' "$MINS"; fi ;;
    power-reboot)     _t 'Restarts the computer now. Save your work first.' ;;
    power-off)        _t 'Turns the computer off now. Save your work first.' ;;
    power-sleep)      _t 'Puts the computer to sleep.' ;;
    lock)             _t 'Locks the screen.' ;;
    service)
      case "$SVC_ACTION" in
        status)  _t 'Shows whether the %s service is running.' "$SVC_NAME" ;;
        enable)  _t 'Makes %s start automatically at boot.' "$SVC_NAME" ;;
        disable) _t 'Stops %s from starting at boot.' "$SVC_NAME" ;;
        start)   _t 'Starts the %s background service.' "$SVC_NAME" ;;
        stop)    _t 'Stops the %s background service.' "$SVC_NAME" ;;
        reload)  _t 'Reloads the %s background service.' "$SVC_NAME" ;;
        *)       _t 'Restarts the %s background service.' "$SVC_NAME" ;;
      esac ;;
    service-sound)    _t "Restarts the sound system. Fixes most 'no sound' problems." ;;
    restart-app)      _t 'Closes %s and opens it again.' "$SVC_NAME" ;;
    kill)
      if [[ "$CMD" == *" -9 "* || "$CMD" == *" /F "* ]]; then _t 'Force-closes every %s window. Unsaved work is lost.' "$KILL_NAME"
      else _t 'Closes every running %s, the same as clicking its X.' "$KILL_NAME"; fi ;;
    reinstall)        _t 'Uninstalls %s, then installs it fresh.' "$(_and "$PKG")" ;;
    package-remove)   if [[ "$CMD" == _nixos_remove\ * ]]; then _t 'Takes %s out of configuration.nix and rebuilds the system.' "$(_and "$PKG")"
                      else _t 'Uninstalls %s. Your own files are not touched.' "$(_and "$PKG")"; fi ;;
    package-search)   _t 'Searches the software list for %s.' "$PKG" ;;
    package-install)  if [[ "$CMD" == _nixos_install\ * ]]; then _t 'Adds %s to configuration.nix and rebuilds the system, so it stays installed.' "$(_and "$PKG")"
                      elif [[ -n "${PKG_SHOW:-}" ]]; then _t 'Downloads and installs %s.' "$(_and "$PKG_SHOW|")"
                      else _t 'Downloads and installs %s.' "$(_and "$PKG")"; fi ;;
    package-install-src)
                      case "$SRC" in
                        aur)     _t 'Installs %s from the AUR, where Arch users share packages.' "${SRC_WHAT:-$(_and "$PKG")}" ;;
                        flathub) _t 'Installs %s from Flathub, just for you (no admin password needed).' "${SRC_WHAT:-$(_and "$PKG")}" ;;
                        *)       _t 'Installs %s in a box running %s (distrobox) and adds it to your app menu.' "${SRC_WHAT:-$(_and "$PKG")}" "$(_src_pretty "$SRC")" ;;
                      esac ;;
    package-remove-src)
                      case "$SRC" in
                        aur)     _t 'Uninstalls %s. Your own files are not touched.' "${SRC_WHAT:-$(_and "$PKG")}" ;;
                        flathub) _t 'Uninstalls the Flathub copy of %s.' "${SRC_WHAT:-$(_and "$PKG")}" ;;
                        *)       _t 'Uninstalls %s from the box running %s.' "${SRC_WHAT:-$(_and "$PKG")}" "$(_src_pretty "$SRC")" ;;
                      esac ;;
    package-update)   _t 'Downloads and installs all available updates.' ;;
    package-update-reboot) _t 'Installs all updates, then restarts the computer.' ;;
    package-update-off) _t 'Installs all updates, then turns the computer off.' ;;
    clean-cache)      _t 'Deletes downloaded installer files. Installed apps are not affected.' ;;
    empty-trash)      _t 'Empties the trash for good.' ;;
    open-url)         _t 'Opens the link in your browser.' ;;
    open-file)        _t 'Opens %s with its default app.' "$(_human_path "$TARGET")" ;;
    launch-app)       _t 'Opens %s.' "$TARGET" ;;
    launch-cmd)       _t 'Runs this command exactly as typed.' ;;
    process)
      if [[ "$CMD" == *sort=-%mem* || "$CMD" == "$SIMPLE_MEM" ]]; then _t 'Lists the programs using the most memory.'
      else _t 'Lists the programs using the most CPU.'; fi ;;
    disk)
      case "$CMD" in
        du\ -sh*/\**) _t 'Shows which folders take the most space.' ;;
        du*)          _t 'Adds up how much space it uses.' ;;
        lsblk*)       _t 'Lists your disks and partitions.' ;;
        *)            _t 'Shows how full each disk is.' ;;
      esac ;;
    network)
      case "$CMD" in
        ss*) _t 'Lists programs waiting for network connections.' ;;
        *)   _t "Shows this computer's network addresses." ;;
      esac ;;
    system)
      case "$CMD" in
        free*)       _t 'Shows how much memory is in use.' ;;
        lscpu*)      _t 'Shows processor details.' ;;
        uptime*)     _t 'Shows how long the computer has been on.' ;;
        *os-release*) _t 'Shows which Linux this is.' ;;
        *thermal*)   _t 'Shows temperature sensor readings.' ;;
        journalctl*) _t 'Shows the latest system log messages.' ;;
        who*)        _t 'Shows who is logged in.' ;;
        date*)       _t 'Shows the date and time.' ;;
      esac ;;
    service-list)     _t 'Lists running background services.' ;;
    history)          _t 'Shows what you ran with e before.' ;;
  esac
}

$DRY_RUN || mkdir -p "$(dirname "$HISTORY_FILE")"

# as root, sudo goes; with no sudo here, doas or run0 runs things as root
_e_rt=sudo; declare -f _e_root_tool &>/dev/null && _e_rt=$(_e_root_tool)
if [[ "$_e_rt" != sudo ]]; then
  CMD=$(_e_su_swap "$CMD" "$_e_rt"); AI_PRE=$(_e_su_swap "$AI_PRE" "$_e_rt"); X_SHOW=$(_e_su_swap "$X_SHOW" "$_e_rt")
fi

if [[ "$INTENT" == "delete-bulk" ]]; then
  command -v find &>/dev/null || { echo -e "  ${CR}e:${C0} $(_t 'deleting by type needs find. Get it with: e install findutils')"; exit 1; }
  set +f
  mapfile -t _victims < <(eval "${DEL_FIND} -print 2>/dev/null" | head -1000)
  set -f
  if (( ${#_victims[@]} == 0 )); then
    echo -e "  ${CG}$(_t 'Nothing matches.')${C0} $(_t 'Nothing to delete.')"
    exit 0
  fi
  echo -e "  $(_t '%s file(s) match:' "${CB}${#_victims[@]}${C0}")"
  for f in "${_victims[@]:0:8}"; do echo -e "    ${CD}${f}${C0}"; done
  (( ${#_victims[@]} > 8 )) && echo -e "    ${CD}$(_t '... and %s more' "$(( ${#_victims[@]} - 8 ))")${C0}"
fi

_why=$(_explain)
# who wrote a command is always said
[[ "${E_SET[explain]}" == yes || "$INTENT" == ai ]] || _why=""
_simplify
# a tool is missing: answer from /proc and /sys instead (not for what an AI
# wrote: e installs what that needs first)
_FB_SHOW=""
[[ "$INTENT" != ai ]] && declare -f _e_fallback &>/dev/null && _e_fallback
# a Linux-only command on Windows: say so instead of failing
if $_E_WIN; then _c0="$CMD"; _windows_guard; [[ "$CMD" != "$_c0" ]] && { _why=$(_explain); [[ "${E_SET[explain]}" == yes ]] || _why=""; }; fi
# installs from the AUR, Flathub or a distro box: show the commands they run
_e_show_src() {
  local out="" part rest="$1" h
  while [[ -n "$rest" ]]; do
    if [[ "$rest" == *" && "* ]]; then part="${rest%% && *}"; rest="${rest#* && }"; else part="$rest"; rest=""; fi
    if [[ "$part" =~ ^_src_(install|remove)\ ([a-z]+)\ (.+)$ ]]; then
      local act="${BASH_REMATCH[1]}" src="${BASH_REMATCH[2]}" n="${BASH_REMATCH[3]}"
      case "$src:$act" in
        aur:install) h=$(_src_aur_helper 2>/dev/null) || h=yay; part="$h -S --needed $n" ;;
        aur:remove) part="sudo pacman -Rns $n" ;;
        flathub:install|flatpak:install) part="flatpak install --user flathub $n" ;;
        flathub:remove|flatpak:remove) part="flatpak uninstall --user $n" ;;
        *) part="distrobox enter e-$src -- sh -c \"$(_src_box_cmd "$src" "$act" "$n" 2>/dev/null)\"" ;;
      esac
    fi
    out+="${out:+ && }$part"
  done
  printf '%s\n' "$out"
}
[[ -z "$X_SHOW" && "$CMD" == *_src_* ]] && declare -f _src_box_cmd &>/dev/null && X_SHOW=$(_e_show_src "$CMD")
# on NixOS, apps go in configuration.nix: show that instead of the function's name
if [[ "$CMD" =~ ^_nixos_(install|remove)\ ([a-zA-Z0-9._+\ -]+)$ ]] && declare -f _nixos_file &>/dev/null; then
  _nf=$(_nixos_file); _nf="${_nf/#$HOME/\~}"
  if [[ "${BASH_REMATCH[1]}" == install ]]; then X_SHOW="add ${BASH_REMATCH[2]} to $_nf, then sudo nixos-rebuild switch"
  else X_SHOW="remove ${BASH_REMATCH[2]} from $_nf, then sudo nixos-rebuild switch"; fi
fi
# Arch's update is a function (signing keys first): show the pacman lines it runs
[[ -z "$X_SHOW" && "$CMD" == _e_pacman_update* ]] && declare -f _e_pacman_update_show &>/dev/null && X_SHOW="$(_e_pacman_update_show)${CMD#_e_pacman_update}"
case "$INTENT" in
  about)   _show="uname, free, df and /etc/os-release" ;;
  battery) _show="cat /sys/class/power_supply/BAT*/capacity" ;;
  online)  _show="ping 1.1.1.1, then a DNS lookup" ;;
  empty-trash) _show="gio trash --empty, ~/.local/share/Trash" ;;
  check-installed) _show="${X_SHOW:-command -v ${PKG}}" ;;
  ai)      _show="${AI_PRE:+$AI_PRE && }$CMD" ;;
  *)       _show="${_FB_SHOW:-${X_SHOW:-${_SIMPLE_LABEL:-$CMD}}}" ;;
esac
if [[ "${E_SET[simplify]}" == 2 && "$INTENT" != launch-cmd && "$INTENT" != raw && "$INTENT" != ai ]]; then
  [[ -n "$_why" ]] && printf "   ${CG}→${C0} %s\n" "$_why"
else
  printf "   ${CG}→${C0} ${CB}%s${C0}\n" "$_show"
  [[ -n "$_why" ]] && printf "     ${CD}%s${C0}\n" "$_why"
fi

# what e won't run, and what gets a warning before e asks (lib/raw.sh)
_dg=0
if [[ "$CMD" != _* || "$INTENT" == ai ]] && declare -f _e_danger &>/dev/null; then
  _e_danger "$CMD" || _dg=$?
  if (( _dg >= 2 )); then
    echo -e "  ${CR}e:${C0} $(_t "e won't run this.") ${E_DANGER}"
    echo -e "  ${CD}$(_t 'If you really mean it, type it in a terminal yourself.')${C0}"
    exit 1
  elif (( _dg == 1 )) && [[ "$INTENT" =~ ^(raw|launch-cmd|brain|ai)$ ]]; then
    printf "     ${CY}%s${C0}\n" "$E_DANGER"
    IS_DESTRUCTIVE=true
  else
    _dg=0
  fi
fi

$DRY_RUN && { echo -e "\n  ${CD}$(_t 'Dry run: nothing was changed.')${C0}"; exit 0; }

if [[ "$CMD" == ps\ * ]] && ! command -v ps &>/dev/null; then
  echo -e "  ${CR}e:${C0} $(_t 'listing programs needs ps. Get it with: e install procps')"
  exit 1
fi

if [[ "$CMD" == *awk* ]] && ! command -v awk &>/dev/null; then
  echo -e "  ${CR}e:${C0} $(_t 'this needs awk. Get it with: e install gawk')"
  exit 1
fi

if [[ "$CMD" == find\ * ]] && ! command -v find &>/dev/null; then
  echo -e "  ${CR}e:${C0} $(_t 'searching for files needs find. Get it with: e install findutils')"
  exit 1
fi

case "$INTENT" in
  package-*|reinstall|clean-cache|android-app|self-update|x-install) _confirm_key=confirm_install ;;
  delete|delete-bulk|empty-trash|x-delete) _confirm_key=confirm_delete ;;
  kill|restart-app)                    _confirm_key=confirm_close ;;
  service|service-sound)               _confirm_key=confirm_services ;;
  power-*|x-power)                     _confirm_key=confirm_power ;;
  move|copy|mkdir|extract|new-file|compress) _confirm_key=confirm_files ;;
  git)                                 _confirm_key=confirm_git ;;
  config-set|config-undo|x-config)     _confirm_key=confirm_config ;;
  *)                                   _confirm_key="" ;;
esac
if [[ -n "$_confirm_key" ]]; then
  if [[ "${E_SET[$_confirm_key]}" == yes ]]; then
    [[ "$_confirm_key" == confirm_files || "$_confirm_key" == confirm_git && "$CMD" == "git push" ]] && IS_DESTRUCTIVE=true
    [[ "$_confirm_key" == confirm_git && "$CMD" != "git push" ]] && IS_DESTRUCTIVE=false
  else
    IS_DESTRUCTIVE=false
  fi
fi
# a command you typed: it runs at once if it only shows something, else e asks
if [[ "$INTENT" == raw || "$INTENT" == launch-cmd ]]; then
  if (( _dg == 0 )) && declare -f _e_readonly &>/dev/null && _e_readonly "$CMD"; then IS_DESTRUCTIVE=false; else IS_DESTRUCTIVE=true; fi
fi
# e guessed what you meant: it asks first, unless the command only shows something
if [[ -n "$E_GUESSED" ]] && ! $IS_DESTRUCTIVE && [[ -f "${_E_LIB_DIR}/brain.sh" ]]; then
  declare -f _brain_shows_only &>/dev/null || source "${_E_LIB_DIR}/brain.sh"
  _brain_shows_only || IS_DESTRUCTIVE=true
fi

if $IS_DESTRUCTIVE; then
  printf "   ${CY}%s${C0} %s " "$(_t 'Run it?')" "$(_t '[y/N]')"
  _tty_read REPLY "n"
  _is_yes "$REPLY" || { echo "   $(_t 'Cancelled. Nothing was changed.')"; exit 0; }
fi

echo "$(date -Iseconds) | ${INTENT:-?} | $INPUT | ${AI_PRE:+$AI_PRE && }$CMD" >> "$HISTORY_FILE"
set +f
set +e
if [[ "$INTENT" == ai ]]; then
  # what an AI wrote runs in a shell of its own, so it can't reach into e
  if [[ -n "$AI_PRE" ]]; then eval "$AI_PRE" && bash -c "$CMD"; else bash -c "$CMD"; fi
else
  eval "$CMD"
fi
rc=$?
set -e
# grep finding nothing, or diff finding a difference, is an answer, not a failure
if (( rc == 1 )) && [[ "$INTENT" =~ ^(raw|launch-cmd|brain|ai)$ ]]; then
  read -r _w1 _w2 _ <<< "$CMD"; [[ "$_w1" == sudo || "$_w1" == doas ]] && _w1="$_w2"
  case "${_w1##*/}" in
    grep|egrep|fgrep|zgrep|rg|pgrep|pidof|getent|which|locate) echo -e "  ${CD}$(_t 'Nothing found.')${C0}"; exit 1 ;;
    diff|cmp|test|"[") exit 1 ;;
  esac
fi
if (( rc != 0 && rc != 130 )); then
  echo -e "\n  ${CR}$(_t "That didn't work")${C0} ${CD}($(_t 'exit code %s' "$rc"))${C0}"
  case "$INTENT" in
    package-install|reinstall) echo -e "  ${CD}$(_t 'Check the name is right: e search package %s' "${PKG%% *}")${C0}"
                               _sug=$(declare -f _pkg_suggest &>/dev/null && _pkg_suggest "${PKG%% *}") || _sug=""
                               [[ -n "$_sug" ]] && echo -e "  ${CD}$(_t 'Did you mean: %s' "$_sug")${C0}"
                               # Arch's mirrors keep only the newest packages, and pacman can't
                               # fetch its lists alone without a partial upgrade
                               if [[ "${E_PKG_MGR:-}" == pacman ]] && declare -f _pkg_lists_old &>/dev/null && _pkg_lists_old; then
                                 echo -e "  ${CD}$(_t "Your package lists are old, so the mirrors may not have these versions anymore. Update first: e update everything")${C0}"
                               fi ;;
    package-remove)            if [[ "${E_PKG_ATOMIC:-}" == rpm-ostree ]]; then
                                 echo -e "  ${CD}$(_t 'A program that came with the system is taken out with: %s' "sudo rpm-ostree override remove ${PKG%% *}")${C0}"
                               else
                                 echo -e "  ${CD}$(_t 'Is it installed? See: e list installed packages')${C0}"
                               fi ;;
    package-*)                 echo -e "  ${CD}$(_t 'Is your internet working? Try: e am i online')${C0}" ;;
    android-app)               echo -e "  ${CD}$(_t 'Waydroid help: %s' https://docs.waydro.id)${C0}" ;;
    service)                   echo -e "  ${CD}$(_t 'See why with: e status %s' "$SVC_NAME")${C0}" ;;
    git-commit)                echo -e "  ${CD}$(_t 'If git asked who you are, set it once:')${C0}"
                               echo -e "  ${CD}  git config --global user.name \"Your Name\"${C0}"
                               echo -e "  ${CD}  git config --global user.email \"you@example.com\"${C0}" ;;
  esac
  if (( rc == 127 )); then
    _miss=$(declare -f _e_missing_tool &>/dev/null && _e_missing_tool "$CMD") || _miss=""
    [[ -n "$_miss" ]] && echo -e "  ${CD}$(_t "A program it needs isn't installed. Try: e install %s" "$(_e_pkg_for "$_miss")")${C0}"
  fi
  exit "$rc"
fi
if [[ "$INTENT" == package-update* ]] && declare -f _e_update_notice &>/dev/null; then _e_update_notice || true; fi
# Fedora Atomic, openSUSE Aeon: the change is made, and starts with the computer
if [[ "$INTENT" =~ ^package-(install|remove|update)$ && "$CMD" =~ (^|[;&|[:space:]])(rpm-ostree|transactional-update)[[:space:]] ]]; then
  echo -e "  ${CY}$(_t 'Restart the computer to finish. This system makes changes when it starts.')${C0}"
fi
[[ "$INTENT" == kill ]] && echo -e "  ${CG}$(_t 'Closed %s.' "$KILL_NAME")${C0}"
exit 0

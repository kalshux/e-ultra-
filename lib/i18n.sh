#!/usr/bin/env bash
# e-ultra/lib/i18n.sh: talk to e in your own language
# Replies come from lib/lang/<code>.sh. Requests in another language are turned
# into the English phrases e already understands, using the same files.

# shellcheck disable=SC2034  # used by lib/settings.sh
E_LANGS=(en zh hi es fr ar bn pt ru ur ko)
E_LANG_NAMES=("English" "中文" "हिन्दी" "Español" "Français" "العربية" "বাংলা" "Português" "Русский" "اردو" "한국어")
declare -A TR=()
declare -A E_DICT=()
E_DICT_MAX=1
E_YES=""
E_PARTICLES=""
E_UI_LANG=en
# shellcheck disable=SC2034  # read by e
E_IN_LANG=""

# bash needs a UTF-8 locale to see characters instead of bytes
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
  *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;;
  *) { if [[ -n "${LC_ALL:-}" ]]; then LC_ALL=C.UTF-8; else LC_CTYPE=C.UTF-8; fi; } 2>/dev/null || true ;;
esac

_lang_ok() { [[ " ${E_LANGS[*]} " == *" $1 "* ]]; }

_lang_from_env() {
  local l="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
  l="${l%%[_.@-]*}"; l="${l,,}"
  _lang_ok "$l" && echo "$l" || echo en
}

# _lang_load CODE: replies and dictionary for that language
_lang_load() {
  local l="$1"
  TR=(); E_DICT=(); E_DICT_MAX=1; E_YES=""; E_PARTICLES=""
  E_UI_LANG=en
  [[ "$l" == en ]] && return 0
  local f="${_E_LIB_DIR}/lang/${l}.sh"
  [[ -f "$f" ]] || return 1
  # shellcheck source=/dev/null
  source "$f"
  E_UI_LANG="$l"
  local k
  local -a kw
  for k in "${!E_DICT[@]}"; do
    read -ra kw <<< "$k"; (( ${#kw[@]} > E_DICT_MAX )) && E_DICT_MAX=${#kw[@]}
  done
  return 0
}

# _t FORMAT [ARGS]: the translated message, printf-style
_t() {
  local f="$1"; shift
  f="${TR[$f]:-$f}"
  # shellcheck disable=SC2059
  printf -- "$f" "$@"
}

# display width: CJK counts double, combining marks count zero
_dw() {
  local LC_ALL=C
  if [[ "$1" == *[^\ -~]* ]]; then
    printf '%s' "$1" | LC_ALL=C.UTF-8 wc -L
  else
    echo "${#1}"
  fi
}

# _pad TEXT WIDTH: TEXT followed by spaces up to WIDTH columns
_pad() {
  local n; n=$(_dw "$1")
  printf '%s%*s' "$1" $(( $2 > n ? $2 - n : 0 )) ''
}

_is_yes() {
  local r="${1,,}" w
  [[ "$r" == y* ]] && return 0
  for w in $E_YES; do [[ -n "$r" && "$r" == "$w"* ]] && return 0; done
  return 1
}

# ── reading other languages ───────────────────────────────────────────────────
# shellcheck source=lang/hints.sh
[[ -f "${_E_LIB_DIR}/lang/hints.sh" ]] && source "${_E_LIB_DIR}/lang/hints.sh"
_HINT_es="${_HINT_es:- }"; _HINT_fr="${_HINT_fr:- }"; _HINT_pt="${_HINT_pt:- }"

# no Urdu-only letter: count words each dictionary knows, Arabic wins a tie
# unless the system speaks Urdu
_ar_or_ur() {
  local -a w=(); read -ra w <<< "$1"
  local t a=0 u=0
  for t in "${w[@]}"; do
    [[ "${_WORDS_ar-}" == *" $t "* ]] && (( a += 1 ))
    [[ "${_WORDS_ur-}" == *" $t "* ]] && (( u += 1 ))
  done
  if (( u > a )) || { (( u == a )) && [[ "$(_lang_from_env 2>/dev/null)" == ur ]]; }; then echo ur; else echo ar; fi
}

# common English words no other Latin-script language e speaks uses
_EN_COMMON=" the for in of to my is are what what's whats how which show find search list word with from and all this that it you your where when info stuff about system files folder file my computer some any have has "
_detect_lang() {
  local LC_ALL=C.UTF-8
  local s="$1"
  case "$s" in
    *[а-яА-ЯёЁ]*) echo ru; return ;;
    *[ऀ-ॿ]*)     echo hi; return ;;
    *[ঀ-৿]*)     echo bn; return ;;
    *[가-힣ㄱ-ㅎㅏ-ㅣ]*) echo ko; return ;;
    *[一-鿿]*)    echo zh; return ;;
    *[ٹڈڑںےہھکگیپچ]*) echo ur; return ;;
    *[؀-ۿ]*)     _ar_or_ur "$s"; return ;;
  esac
  local -a w=() lw=" ${s,,} " t
  # "e os" and "e ultra" are names, not the Portuguese word for "and"
  lw="${lw// e os / }"; lw="${lw// e-os / }"; lw="${lw// e ultra / }"
  # file names, paths, numbers ("e-os-x86_64.iso") and options ("-o") are no language
  read -ra w <<< "$lw"; lw=""
  for t in "${w[@]}"; do
    [[ "$t" == */* || "$t" == *_* || "$t" == *[0-9]* || "$t" == -* || "$t" =~ [a-z0-9]\.[a-z0-9] ]] || lw+=" $t"
  done
  read -ra w <<< "${lw//-/ }"
  # words only one language uses count 10, shared ones (es/pt "instala") 1.
  # A tie goes to the system language, then to the first in the list.
  # Any other word the language knows only breaks ties ("move" is Portuguese
  # and English, so alone it proves nothing).
  local l t best="" bs=0 sc own shared all sys
  sys=$(_lang_from_env 2>/dev/null)
  for l in es fr pt; do
    own="_HINT_${l}"; shared="_HINTS_${l}"; all="_WORDS_${l}"; sc=0
    for t in "${w[@]}"; do
      t="${t#[¿¡]}"; t="${t%%[?!,.]}"
      if [[ "${!own-}" == *" $t "* ]]; then (( sc += 100 ))
      elif [[ "${!shared-}" == *" $t "* ]]; then (( sc += 10 ))
      fi
    done
    if (( sc )); then
      for t in "${w[@]}"; do [[ "${!all-}" == *" ${t%%[?!,.]} "* ]] && (( sc += 1 )); done
    fi
    if (( sc > bs )) || { (( sc && sc == bs )) && [[ "$l" == "$sys" ]]; }; then bs=$sc; best=$l; fi
  done
  # "search for the word todo": English words around one foreign-looking word keep it English
  if [[ -n "$best" ]] && (( bs < 200 )); then
    local en=0 known=0 more=0
    local -a other=()
    all="_WORDS_${best}"
    for t in "${w[@]}"; do
      t="${t%%[?!,.]}"; [[ -n "$t" ]] || continue
      if [[ "$_EN_COMMON" == *" $t "* ]]; then (( en += 1 ))
      elif [[ "${!all-}" == *" $t "* ]]; then (( known += 1 ))
      else other+=("$t"); fi
    done
    # "make a folder called test": English words the other language doesn't
    # have ("make", "called") outnumber the one it shares ("test")
    if (( ${#other[@]} )) && [[ -f "${_E_LIB_DIR}/brain_english.sh" ]]; then
      more=$(printf '%s\n' "${other[@]}" | grep -cxFf - "${_E_LIB_DIR}/brain_english.sh" 2>/dev/null) || more=0
    fi
    (( en >= 2 || ( en >= 1 && ${#w[@]} <= 3 ) || ( en + more >= 2 && en + more > known ) )) && best=""
  fi
  echo "$best"
}

# _lang_split WORD: Korean endings stick to the word before them (vlc를,
# 다운로드에서, 20줄). Prints the word's parts, one per line. E_PARTICLES lists
# the endings; one marked "-" means nothing (를) and is dropped, the others
# (에서 "from", 보다 "than") stay for the dictionary.
_lang_split() {
  local word="$1" p e st num
  if [[ -n "${E_DICT[${word,,}]+x}" ]]; then echo "$word"; return; fi
  num="${word%%[!0-9]*}"
  if [[ -n "$num" && "$word" != "$num" && "${word#"$num"}" != *[!가-힣]* && -n "${E_DICT[${word#"$num"}]+x}" ]]; then
    # a number and its unit stay one piece: 7일 is "7 days"
    printf '\x1f%s %s\n' "$num" "${E_DICT[${word#"$num"}]}"; return
  fi
  for p in $E_PARTICLES; do
    e="${p#-}"
    [[ "$word" == ?*"$e" ]] || continue
    st="${word%"$e"}"; num="${st%%[!0-9]*}"
    if [[ -n "${E_DICT[${st,,}]+x}" || "$st" != *[가-힣]* || ( -n "$num" && "${st#"$num"}" != *[!가-힣]* ) ]]; then
      _lang_split "$st"
      [[ "$p" == -* ]] || echo "$e"
      return
    fi
  done
  echo "$word"
}

_E_VERBS=" find search show list delete remove uninstall move copy rename install update open close kill restart reboot shut lock sleep suspend empty clean clear zip compress extract unzip make create push pull commit start stop help cancel "

# _to_en TEXT: the request in English, using the loaded dictionary
_to_en() {
  local LC_ALL=C.UTF-8
  local s="$1" d i j n key val
  local -a digits=('٠١٢٣٤٥٦٧٨٩' '۰۱۲۳۴۵۶۷۸۹' '०१२३४५६७८९' '০১২৩৪৫৬৭৮৯')
  for d in "${digits[@]}"; do
    for (( i=0; i<10; i++ )); do s="${s//"${d:i:1}"/$i}"; done
  done
  for d in '?' '!' '？' '！' '，' '。' '؟' '،' '।' '۔' '¿' '¡'; do s="${s//"$d"/ }"; done
  s="${s//’/\'}"

  local -a tok=() out=()
  if [[ "$E_UI_LANG" == zh ]]; then
    # no spaces in Chinese: split Han runs from everything else, then cut words
    local cur="" ch han=0 was=-1
    for (( i=0; i<${#s}; i++ )); do
      ch="${s:i:1}"
      if [[ "$ch" == [[:space:]] ]]; then [[ -n "$cur" ]] && tok+=("$cur"); cur=""; was=-1; continue; fi
      [[ "$ch" == [一-鿿] ]] && han=1 || han=0
      if (( was >= 0 && han != was )); then tok+=("$cur"); cur=""; fi
      cur+="$ch"; was=$han
    done
    [[ -n "$cur" ]] && tok+=("$cur")
    local -a seg=() t2 unk
    for t2 in "${tok[@]}"; do
      if [[ "$t2" != *[一-鿿]* ]]; then seg+=("$t2"); continue; fi
      i=0; unk=""
      while (( i < ${#t2} )); do
        for (( n=10; n>=1; n-- )); do
          key="${t2:i:n}"
          (( ${#key} == n )) || continue
          if [[ -n "${E_DICT[$key]+x}" ]]; then
            [[ -n "$unk" ]] && { seg+=("$unk"); unk=""; }
            seg+=("=${E_DICT[$key]}"); i=$(( i + n )); continue 2
          fi
        done
        unk+="${t2:i:1}"; i=$(( i + 1 ))
      done
      [[ -n "$unk" ]] && seg+=("$unk")
    done
    out=("${seg[@]}")
  else
    read -ra tok <<< "$s"
    if [[ "$E_UI_LANG" == ar ]]; then
      # "آلة nixos الافتراضية" (nixos's virtual machine) has the name between
      # the noun and its adjective: the name goes after both. An Arabic word
      # there isn't a name: "آلة الطباعة الافتراضية" is the default printer
      for (( i=0; i+2<${#tok[@]}; i++ )); do
        [[ "${tok[i+1]}" == *[ء-ي]* ]] && continue
        case "${tok[i]} ${tok[i+2]}" in
          "آلة الافتراضية"|"الآلة الافتراضية") tok=("${tok[@]:0:i}" "الآلة" "الافتراضية" "${tok[@]:i+1:1}" "${tok[@]:i+3}") ;;
          "جهاز الافتراضي"|"الجهاز الافتراضي") tok=("${tok[@]:0:i}" "الجهاز" "الافتراضي" "${tok[@]:i+1:1}" "${tok[@]:i+3}") ;;
        esac
      done
    fi
    if [[ -n "$E_PARTICLES" ]]; then
      local -a sp=(); local part raw
      for raw in "${tok[@]}"; do
        while IFS= read -r part; do sp+=("$part"); done < <(_lang_split "$raw")
      done
      tok=("${sp[@]}")
    fi
    i=0; n=${#tok[@]}
    while (( i < n )); do
      local raw="${tok[i]}" hit="" hl=0
      if [[ "$raw" == $'\x1f'* ]]; then out+=("=${raw:1}"); i=$(( i + 1 )); continue; fi
      if [[ "$raw" != */* && "$raw" != *.?* && ! -e "$raw" ]]; then
        for (( j=E_DICT_MAX; j>=1; j-- )); do
          (( i + j <= n )) || continue
          key="${tok[*]:i:j}"; key="${key,,}"; key="${key%[,:;]}"
          if [[ -n "${E_DICT[$key]+x}" ]]; then hit="${E_DICT[$key]}"; hl=$j; break; fi
        done
      fi
      if (( ! hl )) && [[ "$E_UI_LANG" == fr && "$raw" != */* && "$raw" != *.?* && "${raw,,}" =~ ^(l|d|j|m|t|s|c|n|qu)\'(.+)$ ]]; then
        # French elision: l'ordinateur is l' + ordinateur
        tok=("${tok[@]:0:i}" "${raw:0:${#BASH_REMATCH[1]}+1}" "${raw:${#BASH_REMATCH[1]}+1}" "${tok[@]:i+1}")
        n=${#tok[@]}; continue
      fi
      if (( hl )); then out+=("=$hit"); i=$(( i + hl )); else out+=("$raw"); i=$(( i + 1 )); fi
    done
  fi

  # "=" marks dictionary output. In it, "-" drops the word, "@x" puts x before
  # the word in front of it (postpositions), "!x" is a verb that goes first.
  local -a res=() verbs=()
  for val in "${out[@]}"; do
    if [[ "$val" == =* ]]; then
      val="${val#=}"
      case "$val" in
        -)  ;;
        @*) if (( ${#res[@]} )); then res=("${res[@]:0:${#res[@]}-1}" "${val#@}" "${res[-1]}"); else res+=("${val#@}"); fi ;;
        !*) res+=("!${val#!}") ;;
        *)  res+=("$val") ;;
      esac
    else
      res+=("$val")
    fi
  done
  local first=1 v lead=0
  out=()
  for v in "${res[@]}"; do
    if [[ "$v" == !* ]]; then
      if (( first )); then out+=("${v#!}"); lead=1; else verbs+=("${v#!}"); fi
    else
      out+=("$v")
    fi
    first=0
  done
  # a verb that came later (Hindi, Bengali, Urdu, Chinese order) moves to the front
  if (( ${#verbs[@]} )); then
    local w0="${out[0]:-}"
    # "empty folders" starts with a verb-looking word but isn't one
    if (( lead )) || [[ "$w0" != *" "* && "$_E_VERBS" == *" $w0 "* ]]; then out+=("${verbs[@]}")
    else out=("${verbs[0]}" "${out[@]}" "${verbs[@]:1}"); fi
  fi
  local r="${out[*]}"
  r="${r//  / }"; r="${r# }"; r="${r% }"
  r=" $r "; r="${r// in in / in }"; r="${r# }"; r="${r% }"
  echo "$r"
}

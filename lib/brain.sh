#!/usr/bin/env bash
# e-ultra/lib/brain.sh: what e does when none of its rules knew what you meant
#
# e has no mind of its own here. It reads your words more carefully, shows
# you what it found, and you decide:
#   1. typos, slang, short forms and phrases become words e knows, and e
#      reads the request again ("plz instal vlc" -> "install vlc")
# e sources this file only when no rule matched, so it costs nothing otherwise.

_BRAIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/brain_words.sh
source "$_BRAIN_DIR/brain_words.sh"

# ─────────────────────────────────────────────────────────────────────────────
# 1. WORDS: typos, slang, short forms and phrases
# ─────────────────────────────────────────────────────────────────────────────

# The word list (E_BRAIN_WORDS) comes in first, then the English words.
# A typo is a word that is neither English nor known to e, and is one letter
# off (two for long words) from a word e knows, with the same first letter.
# Three-letter words only count as typos for a swapped or a missing letter.
_BRAIN_REWRITE_AWK='
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function add(s, w) { return s == "" ? w : s " " w }
function keyof(t) {
  t = tolower(t); gsub(q, "", t)
  sub(/^[,;:!?"(]+/, "", t); sub(/[,;:!?")]+$/, "", t); sub(/[.]+$/, "", t)
  return t
}
function target(w) {
  if (!(w in istarget)) { ntg++; tg[ntg] = w; istarget[w] = 1 }
  known[w] = 1
}
function phrase(p, c, first,   n, w, i) {
  p = tolower(trim(p)); gsub(/[ \t]+/, " ", p); gsub(q, "", p)
  if (p == "" || (p in map)) return
  map[p] = c; start[p] = first
  n = split(p, w, " "); if (n > maxn) maxn = n
  for (i = 1; i <= n; i++) known[w[i]] = 1
}
# edit distance, counting a swap of two letters as one edit; stops past lim
function dist(a, b, lim,   la, lb, i, j, x, y, ca, d, best) {
  la = length(a); lb = length(b)
  if (la - lb > lim || lb - la > lim) return lim + 1
  for (i = 0; i <= la; i++) d[i, 0] = i
  for (j = 0; j <= lb; j++) d[0, j] = j
  for (i = 1; i <= la; i++) {
    ca = substr(a, i, 1); best = lim + 1
    for (j = 1; j <= lb; j++) {
      x = d[i-1, j-1] + (ca != substr(b, j, 1))
      y = d[i-1, j] + 1; if (y < x) x = y
      y = d[i, j-1] + 1; if (y < x) x = y
      if (i > 1 && j > 1 && ca == substr(b, j-1, 1) && substr(a, i-1, 1) == substr(b, j, 1)) {
        y = d[i-2, j-2] + 1; if (y < x) x = y
      }
      d[i, j] = x; if (x < best) best = x
    }
    if (best > lim) return lim + 1
  }
  return d[la, lb]
}
function swapped(a, b,   i, n) {
  n = length(a); if (n != length(b)) return 0
  for (i = 1; i < n; i++)
    if (substr(a, 1, i-1) == substr(b, 1, i-1) && substr(a, i, 1) == substr(b, i+1, 1) &&
        substr(a, i+1, 1) == substr(b, i, 1) && substr(a, i+2) == substr(b, i+2)) return 1
  return 0
}
# "files", "opened" and "louder" are fine when "file", "open" and "loud" are
function inflected(k,   L) {
  L = length(k)
  if (L > 3 && substr(k, L) == "s" && (substr(k, 1, L-1) in known)) return 1
  if (L > 4 && (substr(k, L-1) == "es" || substr(k, L-1) == "ed" || substr(k, L-1) == "er") && (substr(k, 1, L-2) in known)) return 1
  if (L > 4 && substr(k, L) == "d" && (substr(k, 1, L-1) in known)) return 1
  if (L > 5 && substr(k, L-2) == "ing" && ((substr(k, 1, L-3) in known) || (substr(k, 1, L-3) "e" in known))) return 1
  return 0
}
FNR == 1 { file++ }
file == 1 {
  line = trim($0)
  if (line == "" || substr(line, 1, 1) == "#") next
  if (substr(line, 1, 1) == "=") { n = split(substr(line, 2), w, " "); for (i = 1; i <= n; i++) target(w[i]); next }
  c = index(line, ":"); if (!c) next
  canon = trim(substr(line, 1, c - 1)); rest = substr(line, c + 1)
  first = 0; if (substr(canon, 1, 1) == "^") { first = 1; canon = substr(canon, 2) }
  if (canon == "-") canon = ""
  if (canon != "") {
    phrase(canon, canon, 0)
    n = split(canon, w, " "); for (i = 1; i <= n; i++) if (w[i] ~ /^[a-z]+$/) target(w[i])
  }
  n = split(rest, v, ","); for (i = 1; i <= n; i++) phrase(v[i], canon, first)
  next
}
/^[a-z]+$/ { known[$0] = 1 }
END {
  text = ENVIRON["BRAIN_TEXT"]; protect = ENVIRON["BRAIN_KEEP"]
  nt = split(text, orig, " ")
  for (i = 1; i <= nt; i++) {
    k = keyof(orig[i]); key[i] = k; fixed[i] = k
    if (k == "" || (k in known) || k ~ /[^a-z]/ || index(protect, " " k " ") || inflected(k)) continue
    L = length(k); if (L < 3) continue
    lim = (L >= 8) ? 2 : 1; best = ""; bd = lim + 1
    for (j = 1; j <= ntg; j++) {
      t = tg[j]
      if (substr(t, 1, 1) != substr(k, 1, 1) && !(substr(t, 1, 1) == substr(k, 2, 1) && substr(t, 2, 1) == substr(k, 1, 1))) continue
      d = dist(k, t, lim)
      if (d >= bd) continue
      if (L == 3 && !(length(t) == 4 || swapped(k, t))) continue
      bd = d; best = t
    }
    if (best != "") fixed[i] = best
  }
  out = ""; i = 1
  while (i <= nt) {
    hit = 0
    for (n = maxn; n >= 1 && !hit; n--) {
      if (i + n - 1 > nt) continue
      p = fixed[i]; for (m = 1; m < n; m++) p = p " " fixed[i + m]
      if (!(p in map) || (start[p] && out != "")) continue
      c = map[p]
      if (c == p) { for (m = 0; m < n; m++) out = add(out, fixed[i+m] == key[i+m] ? orig[i+m] : fixed[i+m]) }
      else if (c != "") out = add(out, c)
      i += n; hit = 1
    }
    if (!hit) { out = add(out, fixed[i] == key[i] ? orig[i] : fixed[i]); i++ }
  }
  print out
}'

# _brain_rewrite TEXT: the request in words e knows (the same text if nothing changed)
_brain_rewrite() {
  local keep=" " w
  local -a toks=()
  read -ra toks <<< "${1//’/\'}"
  # files, folders and commands on this computer keep their names
  for w in "${toks[@]}"; do
    if [[ "$w" == */* || -e "$w" ]] || type -P -- "${w,,}" &>/dev/null; then keep+="${w,,} "; fi
  done
  printf '%s\n' "$E_BRAIN_WORDS" |
    BRAIN_TEXT="${toks[*]}" BRAIN_KEEP="$keep" awk -v q="'" "$_BRAIN_REWRITE_AWK" - "$_BRAIN_DIR/brain_english.sh"
}

# e reads the request again, as if you had typed the new words
_brain_again() {
  echo -e "  ${CD:-}$(_t 'Reading that as: %s' "${C0:-}$1${CD:-}")${C0:-}"
  local -a args=() words=()
  [[ "${DRY_RUN:-false}" == true ]] && args+=(-n)
  read -ra words <<< "$1"
  export E_BRAIN_PASS=1
  # keep answering in the language you typed in
  [[ -z "${E_LANG:-}" && -n "${E_UI_LANG:-}" && "$E_UI_LANG" != en ]] && export E_LANG="$E_UI_LANG"
  exec bash "$SELF" "${args[@]}" "${words[@]}"
}

# ─────────────────────────────────────────────────────────────────────────────
# SAFETY: what may run without asking
# ─────────────────────────────────────────────────────────────────────────────

# _brain_readonly CMD: true if every part of CMD only shows something
_brain_readonly() {
  local cmd="$1" part w1 w2 rest
  [[ "$cmd" == *'`'* || "$cmd" == *'$('* || "$cmd" == *sudo* || "$cmd" == *doas* ]] && return 1
  # output may only be thrown away
  rest="${cmd//2>&1/}"; rest="${rest//&>\/dev\/null/}"; rest="${rest//2>\/dev\/null/}"; rest="${rest//>\/dev\/null/}"
  [[ "$rest" == *">"* ]] && return 1
  rest="${rest//&&/;}"; rest="${rest//||/;}"; rest="${rest//|/;}"
  while [[ -n "$rest" ]]; do
    part="${rest%%;*}"; [[ "$rest" == *";"* ]] && rest="${rest#*;}" || rest=""
    read -r w1 w2 _ <<< "$part"
    [[ -z "$w1" ]] && continue
    w1="${w1##*/}"
    case "$w1" in
      cat|tac|head|tail|less|more|wc|sort|uniq|cut|tr|grep|egrep|fgrep|rg|column|nl|fold|fmt|od|xxd|hexdump|strings|file|stat) ;;
      du|df|free|uptime|uname|hostname|whoami|id|who|w|last|groups|users|date|cal|ncal|nproc|getconf|arch) ;;
      lsblk|lsusb|lspci|lscpu|lsmod|lshw|lsof|lsb_release|ls|tree|findmnt|blkid|locate|which|whereis|type|command|realpath|readlink|basename|dirname|pwd|echo|printf|env|printenv) ;;
      ip|ifconfig|ss|netstat|ping|traceroute|tracepath|dig|nslookup|host|iwconfig|sensors|acpi|upower|inxi|neofetch|fastfetch|screenfetch) ;;
      ps|pgrep|pidof|pstree|top|htop|btop|vmstat|iostat|mpstat|sha256sum|sha1sum|md5sum|b2sum|cksum|diff|cmp|comm|jq|man|apropos|whatis|true|false|test|seq|apt-cache) ;;
      find)  [[ "$part" =~ -(delete|exec|execdir|ok|okdir|fprint|fprintf|fls) ]] && return 1 ;;
      dmesg) [[ "$part" =~ [[:space:]]-[a-zA-Z]*[cCDEn] || "$part" == *--clear* ]] && return 1 ;;
      journalctl) [[ "$part" == *--vacuum* || "$part" == *--rotate* || "$part" == *--flush* ]] && return 1 ;;
      curl)  [[ "$part" =~ [[:space:]](-[a-zA-Z]*[oOdTFX]|--output|--remote-name|--data|--upload|--form|--request) ]] && return 1 ;;
      wget)  [[ "$part" == *" -q"*"-O-"* || "$part" == *" -qO-"* || "$part" == *"-O -"* ]] || return 1 ;;
      systemctl) case "$w2" in status|list-units|list-unit-files|is-active|is-enabled|is-failed|show|cat|--failed) ;; *) return 1 ;; esac ;;
      git)   case "$w2" in status|log|diff|show|remote|shortlog|blame|describe|rev-parse|ls-files) ;; *) return 1 ;; esac ;;
      apt)   case "$w2" in list|show|search|policy) ;; *) return 1 ;; esac ;;
      dpkg)  case "$w2" in -l|-L|-s|-S|--list|--listfiles|--status|--search) ;; *) return 1 ;; esac ;;
      pacman) [[ "$w2" == -Q* || "$w2" == -Ss* || "$w2" == -Si* ]] || return 1 ;;
      rpm)   [[ "$w2" == -q* ]] || return 1 ;;
      dnf|yum|zypper|brew|flatpak|snap) case "$w2" in list|info|search|se|show|--version) ;; *) return 1 ;; esac ;;
      nmcli) [[ "$part" =~ ^[[:space:]]*nmcli[[:space:]]+(-[a-z]+[[:space:]]+)*(general|device|dev|d|connection|con|c)([[:space:]]+(status|show|list|wifi[[:space:]]+list))?[[:space:]]*$ ]] || return 1 ;;
      wpctl) [[ "$w2" == status || "$w2" == get-volume || "$w2" == inspect ]] || return 1 ;;
      pactl) [[ "$w2" == list || "$w2" == info || "$w2" == get-* ]] || return 1 ;;
      *) return 1 ;;
    esac
  done
  return 0
}

# true if what e picked only shows something, so it may run without asking
_brain_shows_only() {
  case "${INTENT:-}" in
    about|battery|online|wifi|public-ip|check-installed|find|big-files|where|list|list-all|view-lines|process|disk|network|system|service-list|history|config-show|package-search|images) return 0 ;;
    plugin*|x|x-*|suggested) _brain_readonly "$CMD" ;;
    *) return 1 ;;
  esac
}

# ─────────────────────────────────────────────────────────────────────────────
# THE BRAIN: e calls this when no rule matched
# ─────────────────────────────────────────────────────────────────────────────
_brain() {
  local again said
  # the first time: read the words again (the second time e already did)
  if [[ -z "${E_GUESSED:-}" ]]; then
    local -a w=(); read -ra w <<< "${INPUT//’/\'}"; said="${w[*]}"
    again=$(_brain_rewrite "$INPUT") || again=""
    [[ -n "$again" && "$again" != "$said" ]] && _brain_again "$again"
  fi
  return 0
}

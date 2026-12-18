#!/usr/bin/env bash
# e-ultra/lib/brain.sh: what e does when none of its rules knew what you meant
#
# e has no mind of its own here. It reads your words more carefully, shows
# you what it found, and you decide:
#   1. typos, slang, short forms and phrases become words e knows, and e
#      reads the request again ("plz instal vlc" -> "install vlc")
#   2. the command dictionary: commands found by what they do, with the
#      blanks filled from your words ("count words in notes.txt" -> wc -w)
#   3. commands typed by name ("lsblk", "git stash", "cat notes.txt"), and
#      typos in a command's name ("gti status" -> git status)
# e sources this file only when no rule matched, so it costs nothing otherwise.
# shellcheck disable=SC2034  # CMD, INTENT, BRAIN_WHY and IS_DESTRUCTIVE are read by e

_BRAIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/brain_words.sh
source "$_BRAIN_DIR/brain_words.sh"
# shellcheck source=lib/brain_cmds.sh
source "$_BRAIN_DIR/brain_cmds.sh"
# shellcheck source=lib/raw.sh
declare -f _e_readonly &>/dev/null || source "$_BRAIN_DIR/raw.sh"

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
  text = ENVIRON["BRAIN_TEXT"]; protect = ENVIRON["BRAIN_KEEP"]; names = ENVIRON["BRAIN_NAMES"]
  nt = split(text, orig, " ")
  for (i = 1; i <= nt; i++) {
    k = keyof(orig[i]); key[i] = k; fixed[i] = k
    # a name ("called n") is neither a typo nor slang
    isname[i] = index(names, " " i " ") > 0
    if (isname[i] || k == "" || (k in known) || k ~ /[^a-z]/ || index(protect, " " k " ") || inflected(k)) continue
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
      nm = 0; for (m = 0; m < n; m++) if (isname[i + m]) nm = 1
      if (nm) continue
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
  local keep=" " namepos=" " w out prev="" rest="${1//’/\'}" i=0
  local -a toks=()
  local next_re='^[[:space:]]*("[^"]*"|'\''[^'\'']*'\''|[^[:space:]]+)(.*)$'
  while [[ "$rest" =~ $next_re ]]; do
    w="${BASH_REMATCH[1]}"; rest="${BASH_REMATCH[2]}"
    # "quoted text" stays exactly as you typed it
    [[ "$w" == \"*\" || "$w" == \'*\' ]] && w="${w// /$'\001'}"
    toks+=("$w")
  done
  # files, folders and commands on this computer keep their names, and so
  # does the word after "called" or "named"
  for w in "${toks[@]}"; do
    i=$(( i + 1 ))
    if [[ "$w" == */* || -e "$w" ]] || type -P -- "${w,,}" &>/dev/null; then keep+="${w,,} "
    # and so do commands e knows that aren't installed yet ("npm" isn't "nm")
    elif declare -f _cmd_known &>/dev/null && _cmd_known "${w,,}"; then keep+="${w,,} "; fi
    [[ "${prev,,}" == called || "${prev,,}" == named ]] && namepos+="$i "
    prev="$w"
  done
  out=$(printf '%s\n' "$E_BRAIN_WORDS" |
    BRAIN_TEXT="${toks[*]}" BRAIN_KEEP="$keep" BRAIN_NAMES="$namepos" awk -v q="'" "$_BRAIN_REWRITE_AWK" - "$_BRAIN_DIR/brain_english.sh") || return 1
  printf '%s\n' "${out//$'\001'/ }"
}

# e reads the request again, as if you had typed the new words
_brain_again() {
  echo -e "  ${CD:-}$(_t 'Reading that as: %s' "${C0:-}$1${CD:-}")${C0:-}"
  local -a args=() words=()
  [[ "${DRY_RUN:-false}" == true ]] && args+=(-n)
  read -ra words <<< "$1"
  export E_BRAIN_PASS=1
  # an AI, if e asks one, reads what you typed, not e's guess
  export E_BRAIN_SAID="${E_SAID:-$INPUT}"
  # keep answering in the language you typed in
  [[ -z "${E_LANG:-}" && -n "${E_UI_LANG:-}" && "$E_UI_LANG" != en ]] && export E_LANG="$E_UI_LANG"
  exec bash "$SELF" "${args[@]}" "${words[@]}"
}

# ─────────────────────────────────────────────────────────────────────────────
# 2. COMMANDS: found by what they do (lib/brain_cmds.sh)
# ─────────────────────────────────────────────────────────────────────────────

# _brain_tokens TEXT: sorts your words into _BT_KIND and _BT_WORD
#   U web address  H computer or site name  F file  D folder  P a name that
#   looks like a file  N number  T "quoted text"  W any other word
#   wf, wd  a plain word that is the name of a file or folder here, followed by
#   S, the same word as a word
# Folder names like "downloads" are a folder (D) and a word (W) at once.
_brain_tokens() {
  local rest="$1" w kind loc line two
  _BT_KIND=(); _BT_WORD=(); _BT_PATH=()
  if [[ -z "${_BRAIN_JOINS_READ:-}" ]]; then
    declare -gA _BRAIN_JOINS=(); _BRAIN_JOINS_READ=1
    while IFS= read -r line; do
      [[ "$line" == *:* ]] || continue
      IFS=, read -ra two <<< "${line#*:}"
      for w in "${two[@]}"; do w="${w# }"; w="${w% }"; [[ -n "$w" ]] && _BRAIN_JOINS[$w]="${line%%:*}"; done
    done <<< "$E_BRAIN_JOIN"
  fi
  local tlds='com|org|net|io|dev|app|co|uk|de|fr|es|it|nl|ru|br|jp|cn|edu|gov|info|xyz|me|tv|us|ca|au|eu|ch|se|no|fi|be|at|in|kr|tr|id|za|nz|local|lan'
  local next_re='^[[:space:]]*("([^"]*)"|'\''([^'\'']*)'\''|([^[:space:]]+))(.*)$' end_re='^(.*[^.,?!:;])[.,?!:;]+$'
  while [[ "$rest" =~ $next_re ]]; do
    rest="${BASH_REMATCH[5]}"
    if [[ -n "${BASH_REMATCH[2]}${BASH_REMATCH[3]}" ]]; then
      # "quoted text", or a file or folder name with spaces in it
      w="${BASH_REMATCH[2]}${BASH_REMATCH[3]}"; loc="${w/#\~/$HOME}"
      if [[ -d "$loc" ]]; then kind=D; elif [[ -e "$loc" ]]; then kind=F; else kind=T; loc=""; fi
      _BT_KIND+=("$kind"); _BT_WORD+=("$w"); _BT_PATH+=("$loc"); continue
    fi
    w="${BASH_REMATCH[4]}"; loc=""
    # a full stop, comma or question mark at the end is not part of a name
    [[ "$w" =~ $end_re ]] && [[ ! -e "$w" ]] && w="${BASH_REMATCH[1]}"
    if [[ "$w" =~ ^(https?|ftp)://[^[:space:]]+$ || "$w" =~ ^www\.[^[:space:]]+$ ]]; then kind=U
    elif [[ -d "${w/#\~/$HOME}" && ( "$w" == */* || "$w" == .* || "$w" == "~"* ) ]]; then kind=D; loc="${w/#\~/$HOME}"
    elif [[ -e "${w/#\~/$HOME}" && ( "$w" == */* || "$w" == *.* || "$w" == "~"* ) ]]; then kind=F; loc="${w/#\~/$HOME}"
    elif [[ "${w,,}" =~ ^([a-z0-9_.-]+@)?[a-z0-9-]+(\.[a-z0-9-]+)*\.($tlds)$ || "$w" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then kind=H
    elif [[ "$w" =~ ^[0-9]+$ ]]; then kind=N
    elif [[ "$w" == */* || "$w" == "~"* || "$w" =~ ^[^.]+\.[A-Za-z0-9]{1,5}$ ]]; then kind=P; loc="${w/#\~/$HOME}"
    elif [[ -e "$w" && "$w" =~ [A-Za-z] ]]; then
      # a plain word that names something here, like "src" or "words": a file or
      # folder taken last (wf, wd), and still a word (S), so "count the words in
      # notes.txt" means notes.txt even with a folder called words here
      if [[ -d "$w" ]]; then kind=wd; else kind=wf; fi
      _BT_KIND+=("$kind"); _BT_WORD+=("$w"); _BT_PATH+=("$w")
      kind=S
    else kind=W
    fi
    case "${w,,}" in
      home|downloads|desktop|documents|docs|music|pictures|photos|videos|movies)
        if [[ "$kind" == W ]] && declare -f resolve_location &>/dev/null; then
          _BT_KIND+=(D); _BT_WORD+=("$w"); _BT_PATH+=("$(resolve_location "${w,,}")")
        fi ;;
    esac
    # two words that are one thing: "time zone" -> timezone
    if [[ "$kind" == W && ${#_BT_KIND[@]} -gt 0 && "${_BT_KIND[-1]}" == W && -n "${_BRAIN_JOINS[${_BT_WORD[-1],,} ${w,,}]:-}" ]]; then
      _BT_WORD[-1]="${_BRAIN_JOINS[${_BT_WORD[-1],,} ${w,,}]}"; continue
    fi
    _BT_KIND+=("$kind"); _BT_WORD+=("$w"); _BT_PATH+=("$loc")
  done
}

# The command dictionary comes in on stdin; your words come in BRAIN_WORDS as
# "index:word", and the kinds of blanks you gave (file, folder...) in BRAIN_KINDS.
# A line fits when most of what it says is in your words, and most of your
# words are in it. Rare words count more than common ones like "show", and a
# word with "?" after it may be left out ("web? server?"). A word written
# "index:~word" is also a file or folder here: it counts when a line uses it,
# and costs a line that doesn't only a little, as it may be the file you mean.
# Prints up to six that fit, best first: score, safe/ask, command, what it
# does, and the words left for blanks like {name} (as indexes; "~3" means
# word 3 was a "~" word the line uses).
_BRAIN_LOOKUP_AWK='
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function stem(w,   L) {
  L = length(w)
  if (L > 4 && w ~ /ies$/) return substr(w, 1, L-3) "y"
  if (L > 4 && w ~ /sses$/) return substr(w, 1, L-2)
  if (L > 3 && w ~ /(ss|us|is)$/) return w
  if (L > 4 && w ~ /(x|z|ch|sh)es$/) return substr(w, 1, L-2)
  if (L > 3 && w ~ /s$/) { w = substr(w, 1, L-1); L-- }
  if (L > 5 && w ~ /ing$/) { w = substr(w, 1, L-3); L -= 3 }
  else if (L > 4 && w ~ /ed$/) { w = substr(w, 1, L-2); L -= 2 }
  else if (L > 3 && w ~ /e$/) { w = substr(w, 1, L-1); L-- }
  if (L > 3 && substr(w, L, 1) == substr(w, L-1, 1) && w !~ /(ll|ss|zz)$/) w = substr(w, 1, L-1)
  return w
}
function canon(w,   s) { s = stem(w); return (s in same) ? same[s] : s }
function idf(s) { return log((N + 1) / (((s in df) ? df[s] : 0) + 0.5)) }
BEGIN {
  n = split(ENVIRON["BRAIN_SAME"], lines, "\n")
  for (i = 1; i <= n; i++) {
    c = index(lines[i], ":"); if (!c) continue
    head = stem(trim(substr(lines[i], 1, c - 1))); same[head] = head
    m = split(substr(lines[i], c + 1), alts, " ")
    for (j = 1; j <= m; j++) same[stem(alts[j])] = head
  }
  m = split(ENVIRON["BRAIN_STOP"], sw, " "); for (j = 1; j <= m; j++) stop[sw[j]] = 1
  # verbs that say what to do, not which command: "make" fits many
  m = split("show search count remove stop start make change", sw, " "); for (j = 1; j <= m; j++) verb[canon(sw[j])] = 1
  nr = split(ENVIRON["BRAIN_WORDS"], rw, " ")
  for (j = 1; j <= nr; j++) {
    c = index(rw[j], ":"); ri[j] = substr(rw[j], 1, c - 1); w = tolower(substr(rw[j], c + 1))
    if (substr(w, 1, 1) == "~") { soft[j] = 1; w = substr(w, 2) }
    gsub(/[^a-z0-9]/, "", w)
    rs[j] = (w == "" || (w in stop)) ? "" : canon(w)
  }
  m = split(ENVIRON["BRAIN_KINDS"], kw, " "); for (j = 1; j <= m; j++) implied[canon(kw[j])] = 1
}
{
  line = trim($0); if (line == "" || substr(line, 1, 1) == "#") next
  n = split(line, f, / \| /); if (n < 4) next
  N++; flag[N] = trim(f[n]); desc[N] = trim(f[n-1])
  t = f[2]; for (j = 3; j <= n - 2; j++) t = t " | " f[j]
  tpl[N] = trim(t)
  nc[N] = split(trim(f[1]), cs, " ")
  for (j = 1; j <= nc[N]; j++) {
    opt[N, j] = sub(/[?]$/, "", cs[j])
    m = split(cs[j], alts, "/"); list = " "
    for (k = 1; k <= m; k++) {
      s = canon(alts[k]); list = list s " "
      if (!((N, s) in seen)) { seen[N, s] = 1; df[s]++ }
    }
    con[N, j] = list
  }
}
END {
  for (e = 1; e <= N; e++) {
    me = 0; te = 0; real = 0; said = 0; own = 0; split("", used)
    for (j = 1; j <= nc[e]; j++) {
      # a word counts as much as its most common form ("devices/cards" as "devices")
      m = split(trim(con[e, j]), alts, " "); w = -1
      for (k = 1; k <= m; k++) { x = idf(alts[k]); if (w < 0 || x < w) w = x }
      if (!opt[e, j]) te += w
      hit = 0; noun = 0
      for (r = 1; r <= nr; r++) if (rs[r] != "" && index(con[e, j], " " rs[r] " ")) { used[r] = 1; hit = 1; if (!(rs[r] in verb)) noun = 1 }
      if (hit) { real += w; said++; own += noun }
      # a file, folder or address you typed says "file", "folder" and so on
      if (!hit) for (k = 1; k <= m; k++) if (alts[k] in implied) { hit = 1; said++; break }
      if (hit) { me += w; if (opt[e, j]) te += w }
    }
    # your own words must say something more than "show" or "make"
    if (real < 1.5 || te == 0) continue
    texty = (tpl[e] ~ /\{text\}/); words = (tpl[e] ~ /\{name\}/) + (tpl[e] ~ /\{user\}/)
    # {name} and {user} take any word, so a command that changes something
    # needs two of its own words, one of them more than a verb like "make" or
    # "delete": "delete photos" is not "remove user photos", and "make docs" is
    # not "make a link to docs". A file you typed counts where the command takes
    # one: "symlink notes.txt mylink".
    if (words && flag[e] == "ask" && (said < 2 || !own)) continue
    free = ""; nfree = 0; ur = 0; xr = 0; twin = ""
    for (r = 1; r <= nr; r++) {
      if (rs[r] == "") continue
      if (r in used) { ur += idf(rs[r]); if (r in soft) twin = twin ",~" ri[r]; continue }
      if (texty || nfree < words) { free = free (free == "" ? "" : ",") ri[r]; nfree++; continue }
      xr += (r in soft) ? idf(rs[r]) / 4 : idf(rs[r])
    }
    ce = me / te; cr = (ur + xr > 0) ? ur / (ur + xr) : 1
    if (ce < 0.5 || cr < 0.6) continue
    nk++; ks[nk] = me * ce * cr; ke[nk] = e; kf[nk] = (free == "") ? substr(twin, 2) : free twin
  }
  for (a = 1; a <= nk && a <= 6; a++) {
    b = a; for (c = a + 1; c <= nk; c++) if (ks[c] > ks[b]) b = c
    x = ks[a]; ks[a] = ks[b]; ks[b] = x; x = ke[a]; ke[a] = ke[b]; ke[b] = x; x = kf[a]; kf[a] = kf[b]; kf[b] = x
    e = ke[a]; printf "%.3f\t%s\t%s\t%s\t%s\n", ks[a], flag[e], tpl[e], desc[e], kf[a]
  }
}'

# _brain_lookup: the commands that fit the words from _brain_tokens, best first
_brain_lookup() {
  local said="" kinds=" " i
  for i in "${!_BT_KIND[@]}"; do
    case "${_BT_KIND[$i]}" in
      W) said+="$i:${_BT_WORD[$i]} " ;;
      S) said+="$i:~${_BT_WORD[$i]} " ;;
      F|P|wf) kinds+="file path "
           case "${_BT_WORD[$i],,}" in
             *.mp4|*.mkv|*.webm|*.avi|*.mov|*.m4v|*.flv|*.wmv|*.mpg|*.mpeg|*.3gp) kinds+="video " ;;
             *.mp3|*.wav|*.flac|*.ogg|*.opus|*.m4a|*.aac|*.wma|*.aiff) kinds+="audio " ;;
             *.png|*.jpg|*.jpeg|*.gif|*.webp|*.bmp|*.tif|*.tiff|*.svg|*.heic|*.avif|*.ico) kinds+="image " ;;
             *.pdf) kinds+="pdf " ;;
             *.json) kinds+="json " ;;
             *.sh|*.bash) kinds+="script " ;;
             *.py) kinds+="python " ;;
             *.c) kinds+="c " ;;
           esac ;;
      D|wd) kinds+="folder path " ;;
      U) kinds+="website url " ;;
      H) kinds+="host website " ;;
    esac
  done
  printf '%s\n' "$E_BRAIN_CMDS" |
    BRAIN_SAME="$E_BRAIN_SAME" BRAIN_STOP="$E_BRAIN_STOP" BRAIN_WORDS="$said" BRAIN_KINDS="$kinds" \
    awk "$_BRAIN_LOOKUP_AWK"
}

# _brain_fill COMMAND WHAT FREE ASK: fills the blanks of a command from your
# words, into _BF_CMD and _BF_WHY. FREE lists the words left for {name} and
# {text}. A blank you didn't give: asked for when ASK is "ask", shown as
# <file> otherwise. Returns 1 if you were asked and gave no answer.
_brain_fill() {
  local tpl="$1" why="$2" ask="${4:-}" rest name val shown q i k order
  local -a free=() names=()
  local -A defs=() raws=() vals=() shows=() taken=()
  IFS=, read -ra free <<< "${3:-}"
  # ~N: word N is one of the command's own words ("lines" in "count lines in
  # todo"), so the file or folder of that name just before it is not a blank
  for i in "${!free[@]}"; do
    [[ "${free[$i]}" == "~"* ]] || continue
    taken[$(( ${free[$i]#\~} - 1 ))]=1; unset 'free[i]'
  done
  # the blanks, in order ({base} comes from {file}, so {file} goes first)
  rest="$tpl"
  while [[ "$rest" =~ \{([a-z]+[0-9]?)(=([^}]*))?\}(.*)$ ]]; do
    name="${BASH_REMATCH[1]}"; rest="${BASH_REMATCH[4]}"
    [[ -n "${defs[$name]+x}" ]] && continue
    [[ "$name" == base && -z "${defs[file]+x}" ]] && { defs[file]=""; names+=(file); }
    defs[$name]="${BASH_REMATCH[3]}"; names+=("$name")
  done
  for name in "${names[@]}"; do
    val=""; shown=""
    case "$name" in
      file|file2|path)
        # plain words that name something here (wf, wd) come last
        order="F P wf"; [[ "$name" == path ]] && order="F D P wf wd"
        for k in $order; do
          for i in "${!_BT_KIND[@]}"; do
            [[ "${_BT_KIND[$i]}" == "$k" && -z "${taken[$i]:-}" ]] || continue
            val="${_BT_PATH[$i]:-${_BT_WORD[$i]}}"; taken[$i]=1; break 2
          done
        done ;;
      dir)
        for k in D wd; do
          for i in "${!_BT_KIND[@]}"; do
            [[ "${_BT_KIND[$i]}" == "$k" && -z "${taken[$i]:-}" ]] && { val="${_BT_PATH[$i]}"; taken[$i]=1; break 2; }
          done
        done ;;
      url|host)
        order="U H"; [[ "$name" == host ]] && order="H U"
        for k in $order; do
          for i in "${!_BT_KIND[@]}"; do
            [[ "${_BT_KIND[$i]}" == "$k" && -z "${taken[$i]:-}" ]] || continue
            val="${_BT_WORD[$i]}"; taken[$i]=1
            if [[ "$name" == url && "$k" == H ]]; then val="https://$val"
            elif [[ "$name" == host && "$k" == U ]]; then val="${val#*://}"; val="${val%%/*}"; fi
            break 2
          done
        done ;;
      port|num)
        for i in "${!_BT_KIND[@]}"; do
          [[ "${_BT_KIND[$i]}" == N && -z "${taken[$i]:-}" ]] && { val="${_BT_WORD[$i]}"; taken[$i]=1; break; }
        done ;;
      name|user)
        for i in "${free[@]}"; do
          [[ -z "${taken[$i]:-}" ]] && { val="${_BT_WORD[$i]}"; taken[$i]=1; break; }
        done
        if [[ -z "$val" ]]; then
          for i in "${!_BT_KIND[@]}"; do [[ "${_BT_KIND[$i]}" == T ]] && { val="${_BT_WORD[$i]}"; break; }; done
        fi
        # a name with a slash in it, like Europe/Berlin
        if [[ -z "$val" ]]; then
          for i in "${!_BT_KIND[@]}"; do
            [[ "${_BT_KIND[$i]}" == P && -z "${taken[$i]:-}" ]] && { val="${_BT_WORD[$i]}"; taken[$i]=1; break; }
          done
        fi ;;
      text)
        for i in "${!_BT_KIND[@]}"; do [[ "${_BT_KIND[$i]}" == T ]] && { val="${_BT_WORD[$i]}"; break; }; done
        if [[ -z "$val" ]]; then
          for i in "${free[@]}"; do val+="${val:+ }${_BT_WORD[$i]}"; done
        fi ;;
      base)
        val="${raws[file]:-}"; [[ "$val" == "<file>" ]] && val="" || val="${val%.*}" ;;
    esac
    [[ -z "$val" ]] && val="${defs[$name]}"
    if [[ -z "$val" ]]; then
      if [[ "$ask" == ask && "$name" != base ]] && declare -f ask_input &>/dev/null; then
        case "$name" in
          file*) q=$(_t 'Which file?') ;;
          dir)   q=$(_t 'Which folder?') ;;
          path)  q=$(_t 'Which file or folder?') ;;
          url)   q=$(_t 'Which web address?') ;;
          host)  q=$(_t 'Which computer or website?') ;;
          port)  q=$(_t 'Which port?') ;;
          num)   q=$(_t 'How many?') ;;
          user)  q=$(_t 'Which user?') ;;
          text)  q=$(_t 'What text?') ;;
          *)     q=$(_t 'What name?') ;;
        esac
        val=$(ask_input "$q")
        val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"
        [[ -z "$val" ]] && return 1
        [[ "$name" == file* || "$name" == path || "$name" == dir ]] && val="${val/#\~/$HOME}"
      else
        raws[$name]="<$name>"; vals[$name]="<$name>"; shows[$name]="<$name>"; continue
      fi
    fi
    raws[$name]="$val"; shown="$val"
    if [[ "$name" == dir && "$val" == . ]]; then vals[$name]=.; else vals[$name]=$(printf '%q' "$val"); fi
    if [[ "$name" == file* || "$name" == path || "$name" == dir || "$name" == base ]] && declare -f _human_path &>/dev/null; then
      shown=$(_human_path "$val")
    fi
    shows[$name]="$shown"
  done
  for name in "${names[@]}"; do
    tpl="${tpl//"{$name=${defs[$name]}}"/"${vals[$name]}"}"; tpl="${tpl//"{$name}"/"${vals[$name]}"}"
    why="${why//"{$name}"/"${shows[$name]}"}"
  done
  _BF_CMD="$tpl"; _BF_WHY="$why"
}

# the command dictionary: one clear fit runs like any rule of e (you are asked
# first unless it only shows something); a few close ones are offered to pick from
_brain_commands() {
  local -a cand=() labels=()
  local line s1 s2 i pick=0 n
  _brain_tokens "$INPUT"
  mapfile -t cand < <(_brain_lookup) || true
  (( ${#cand[@]} )) || return 1
  # close scores: let you pick
  n=1
  s1="${cand[0]%%$'\t'*}"; s1="${s1/./}"
  for (( i = 1; i < ${#cand[@]}; i++ )); do
    s2="${cand[$i]%%$'\t'*}"; s2="${s2/./}"
    (( 10#$s2 * 4 >= 10#$s1 * 3 )) && n=$(( i + 1 ))
  done
  if (( n > 1 )); then
    for (( i = 0; i < n; i++ )); do
      IFS=$'\t' read -r _ _ s1 s2 line <<< "${cand[$i]}"
      _brain_fill "$s1" "${TR[$s2]:-$s2}" "$line"
      labels+=("$_BF_WHY")
      if [[ "${DRY_RUN:-false}" == true ]]; then
        (( i == 0 )) && echo -e "  ${CL:-}$(_t 'A few commands fit:')${C0:-}"
        printf "   ${CG:-}→${C0:-} ${CB:-}%s${C0:-}\n     ${CD:-}%s${C0:-}\n" "$_BF_CMD" "$_BF_WHY"
      fi
    done
    [[ "${DRY_RUN:-false}" == true ]] && { echo -e "\n  ${CD:-}$(_t 'Dry run: nothing was changed.')${C0:-}"; exit 0; }
    pick=$(helper_box "e: $(_t 'did you mean?')" "$(_t 'Closest matches for "%s"' "$INPUT")" "${labels[@]}")
    (( pick > 0 )) || exit 0
    pick=$(( pick - 1 ))
  fi
  IFS=$'\t' read -r _ BRAIN_FLAG s1 s2 line <<< "${cand[$pick]}"
  if [[ "${DRY_RUN:-false}" == true ]]; then _brain_fill "$s1" "${TR[$s2]:-$s2}" "$line"
  else _brain_fill "$s1" "${TR[$s2]:-$s2}" "$line" ask || { echo "   $(_t 'Cancelled. Nothing was changed.')"; exit 0; }
  fi
  CMD="$_BF_CMD"; BRAIN_WHY="$_BF_WHY"; INTENT=brain
  [[ "$BRAIN_FLAG" == safe ]] && IS_DESTRUCTIVE=false || IS_DESTRUCTIVE=true
  return 0
}

# ─────────────────────────────────────────────────────────────────────────────
# SAFETY: what may run without asking (_e_readonly is in lib/raw.sh)
# ─────────────────────────────────────────────────────────────────────────────

# true if what e picked only shows something, so it may run without asking
_brain_shows_only() {
  case "${INTENT:-}" in
    about|battery|online|wifi|public-ip|check-installed|find|big-files|where|list|list-all|view-lines|process|disk|network|system|service-list|history|config-show|package-search|images) return 0 ;;
    plugin*|x|x-*|suggested|raw|launch-cmd) _e_readonly "$CMD" ;;
    brain) [[ "${BRAIN_FLAG:-}" == safe ]] ;;
    *) return 1 ;;
  esac
}

# ─────────────────────────────────────────────────────────────────────────────
# 3. COMMANDS BY NAME, AND TYPOS IN THEM (lib/raw.sh runs them)
# ─────────────────────────────────────────────────────────────────────────────

# _brain_argv: the words of the request as you typed them (quotes kept), into
# _BA; e may have dropped a "please" from either end
_brain_argv() {
  local -a a=("${E_ARGV[@]}")
  local s e n=${#a[@]}
  for (( s=0; s<n; s++ )); do
    for (( e=n; e>s; e-- )); do
      [[ "${a[*]:s:e-s}" == "$INPUT" ]] && { _BA=("${a[@]:s:e-s}"); return 0; }
    done
  done
  return 1
}

# _brain_raw first|last: a command typed by name. First, before e reads the
# words: a name that isn't an English word ("lsblk", "git stash", "ip a"), or
# one mostly typed as a command ("man ls"). Last, when nothing else fit: an
# English word with what a command takes after it ("cat notes.txt").
_brain_raw() {
  _brain_argv || return 1
  local w1="${_BA[0]}" w i
  (( ${#_BA[@]} == 1 )) && [[ "$w1" == *[[:space:]]* ]] && return 1
  _e_runnable "$w1" || return 1
  [[ "$_E_RAW_NOT" == *" ${w1,,} "* ]] && return 1
  # "git undo last commit" talks about git: git has no command called undo.
  # When git can't list its commands, it stays a git command
  if [[ "$w1" == git && ${#_BA[@]} -gt 1 ]] && _e_english "${_BA[1],,}"; then
    local subs; subs=" $(git --list-cmds=main,others,alias,nohelpers 2>/dev/null | tr '\n' ' ') "
    [[ "$subs" != "  " && "$subs" != *" ${_BA[1]} "* ]] && return 1
  fi
  if [[ "$_E_RAW_TEXT" == *" $w1 "* ]]; then
    (( ${#_BA[@]} > 1 )) || return 1
  else
    # words that make it a sentence: "ip of google.com" asks something
    for w in "${_BA[@]:1}"; do [[ "$_E_RAW_SENTENCE" == *" ${w,,} "* ]] && return 1; done
    if [[ "$1" == first ]]; then
      if _e_english "$w1"; then
        _e_cmd_word "$w1" && (( ${#_BA[@]} > 1 )) || return 1
        # "make a game" and "go home" are sentences, "make install" and "go build" commands
        [[ " ${_BA[*]:1} " == *" "[aA]" "* ]] && return 1
        _e_raw_sub_ok "$w1" "${_BA[@]:1}" || return 1
      fi
    else
      # "cat notes.txt", "which python3": files, names and numbers after it
      (( ${#_BA[@]} > 1 )) || return 1
      _brain_tokens "$INPUT"
      for (( i=1; i<${#_BT_KIND[@]}; i++ )); do
        [[ "${_BT_KIND[i]}" == W ]] && _e_english "${_BT_WORD[i]}" && return 1
      done
    fi
  fi
  _e_raw_use "${_BA[@]}" || return 1
  CMD="$E_RAW_CMD"; INTENT="$E_RAW_INTENT"; TARGET="$E_RAW_TARGET"
}

# _brain_missing [late]: a command that isn't installed yet ("make install",
# "pip install requests"): e offers to install it, then runs it (lib/raw.sh)
_brain_missing() {
  declare -f _e_missing &>/dev/null || return 1
  _brain_argv || return 1
  _e_missing "${1:-brain}" "${_BA[@]}" || return 1
  CMD="$E_RAW_CMD"; INTENT="$E_RAW_INTENT"; TARGET="$E_RAW_TARGET"
}

# _brain_cmd_near WORD: the programs on this computer WORD is a typo of, best first
_brain_cmd_near() {
  local w="$1" c
  [[ "$w" =~ ^[a-z][a-z0-9._+-]*$ && ${#w} -ge 2 ]] || return 0
  _e_english "$w" && return 0
  compgen -c 2>/dev/null | _e_near "$w" | while IFS=$'\t' read -r _ c; do _e_runnable "$c" && printf '%s\n' "$c"; done | head -4
}

# _brain_cmd_typo: a typo in a command's name ("gti status", "lsbk"): e shows
# what it read, and asks first unless the command only shows something
_brain_cmd_typo() {
  _brain_argv || return 1
  local w1="${_BA[0]}" w pick c
  local -a near=() fixed=() labels=()
  (( ${#_BA[@]} == 1 )) && [[ "$w1" == *[[:space:]]* ]] && return 1
  _e_runnable "$w1" && return 1
  # a command e knows by name isn't a typo of another one ("pip" isn't "ip")
  declare -f _cmd_known &>/dev/null && _cmd_known "$w1" && return 1
  for w in "${_BA[@]:1}"; do [[ "$_E_RAW_SENTENCE" == *" ${w,,} "* ]] && return 1; done
  mapfile -t near < <(_brain_cmd_near "$w1")
  (( ${#near[@]} )) || return 1
  if (( ${#near[@]} > 1 )); then
    for c in "${near[@]}"; do labels+=("$(_e_argv_cmd "$c" "${_BA[@]:1}")"); done
    if [[ "${DRY_RUN:-false}" == true ]]; then
      echo -e "  ${CL:-}$(_t 'Did you mean:')${C0:-}"
      for c in "${labels[@]}"; do echo -e "   ${CG:-}→${C0:-} ${CB:-}${c}${C0:-}"; done
      echo -e "\n  ${CD:-}$(_t 'Dry run: nothing was changed.')${C0:-}"; exit 0
    fi
    pick=$(helper_box "e: $(_t 'did you mean?')" "$(_t 'Closest matches for "%s"' "$INPUT")" "${labels[@]}")
    (( pick > 0 )) || exit 0
    c="${near[pick-1]}"
  else
    c="${near[0]}"
  fi
  fixed=("$c" "${_BA[@]:1}")
  echo -e "  ${CD:-}$(_t 'Reading that as: %s' "${C0:-}$(_e_argv_cmd "${fixed[@]}")${CD:-}")${C0:-}"
  _e_raw_use "${fixed[@]}" || return 1
  CMD="$E_RAW_CMD"; INTENT="$E_RAW_INTENT"; TARGET="$E_RAW_TARGET"; E_GUESSED=1
}

# ─────────────────────────────────────────────────────────────────────────────
# THE BRAIN: e calls this when no rule matched
# ─────────────────────────────────────────────────────────────────────────────
_brain() {
  local again said
  # a command you know by name: "lsblk", "git stash", "nmcli dev wifi"
  _brain_raw first && return 0
  # a command that isn't installed yet: "make install", "cargo build"
  _brain_missing && return 0
  # the first time: read the words again (the second time e already did)
  if [[ -z "${E_GUESSED:-}" ]]; then
    local -a w=(); read -ra w <<< "${INPUT//’/\'}"; said="${w[*]}"
    again=$(_brain_rewrite "$INPUT") || again=""
    [[ -n "$again" && "$again" != "$said" ]] && _brain_again "$again"
  fi
  # a command found by what it does
  _brain_commands && return 0
  # a command after all, with what it works on: "cat notes.txt", "which bash"
  _brain_raw last && return 0
  # a typo in a command's name: "gti status", "lsbk"
  _brain_cmd_typo && return 0
  # a program that isn't installed, and that no typo explains: "btop"
  _brain_missing late && return 0
  return 0
}

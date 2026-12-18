#!/usr/bin/env bash
# e-ultra/lib/ai.sh: the last thing e tries, when none of its rules, words or
# commands fit what you asked. It can ask an AI for one command:
#   Claude Code, if it's installed
#   a local model with Ollama (pick one with: e ultra set ai_model NAME)
#   any program you name in E_ULTRA_AI_CMD: it gets the question as its last
#   argument and prints the answer
# e shows the command and who wrote it, keeps its own limits on what it will
# run, and runs it only if you say yes. The AI only answers: it can't run
# anything itself.
#   e ultra set ai_help ask   ask before asking the AI (the default)
#   e ultra set ai_help yes   ask it straight away
#   e ultra set ai_help no    never on its own ("e ai ..." still asks)
# e sources this file only when it needs it.
# shellcheck disable=SC2034  # CMD, INTENT, AI_WHY, AI_PRE and IS_DESTRUCTIVE are read by e

# which AI e can ask: cmd (E_ULTRA_AI_CMD), claude or ollama
_ai_tool() {
  if [[ -n "${E_ULTRA_AI_CMD:-}" ]]; then echo cmd
  elif command -v claude &>/dev/null; then echo claude
  elif command -v ollama &>/dev/null; then echo ollama
  else return 1
  fi
}

# the Ollama model (lib/codegen.sh picks it)
_ai_model() {
  if declare -f _codegen_model &>/dev/null; then _codegen_model; else printf '%s' "${E_SET[ai_model]:-qwen2.5-coder}"; fi
}

# the name e shows for it
_ai_name() {
  local -a c=()
  case "$1" in
    cmd)    read -ra c <<< "$E_ULTRA_AI_CMD"; printf '%s' "${c[0]##*/}" ;;
    claude) printf 'Claude Code' ;;
    ollama) printf '%s (Ollama)' "$(_ai_model)" ;;
  esac
}

# what this computer is, so the command fits it (nothing personal: no names,
# no folders)
_ai_system() {
  local s os
  if [[ "${_E_WIN:-false}" == true ]]; then
    s="Windows, in Git Bash"
  else
    os=$(sed -n 's/^PRETTY_NAME=//p' "${E_OS_RELEASE:-/etc/os-release}" 2>/dev/null | tr -d '"' | head -1)
    s="${os:-Linux}"
  fi
  [[ -n "${E_PKG_MGR:-}" && "${E_PKG_MGR:-}" != unknown ]] && s+=", package manager $E_PKG_MGR"
  [[ -n "${XDG_CURRENT_DESKTOP:-}" ]] && s+=", desktop $XDG_CURRENT_DESKTOP"
  [[ -n "${XDG_SESSION_TYPE:-}" ]] && s+=" ($XDG_SESSION_TYPE)"
  (( EUID == 0 )) && s+=", running as root"
  printf '%s' "$s"
}

# the question e asks
_ai_prompt() {
  printf '%s\n' \
    "Write one bash command that does this on my computer: $1" \
    "My computer: $(_ai_system)." \
    "Answer with the command only, on one line, with no explanation and no code fences." \
    "Use sudo only where the command needs it." \
    "Don't delete, overwrite or change anything the request doesn't ask for." \
    "If no command can do it, or the request isn't clear, answer NONE."
}

# _ai_ask TOOL QUESTION: the answer goes in _AI_OUT, the last thing the AI
# complained about in _AI_ERR
_ai_ask() {
  local tool="$1" q="$2" err m rc=0
  local -a t=() c=()
  _AI_OUT=""; _AI_ERR=""
  command -v timeout &>/dev/null && t=(timeout "${E_AI_TIMEOUT:-180}")
  err=$(mktemp) || return 1
  case "$tool" in
    cmd)
      read -ra c <<< "$E_ULTRA_AI_CMD"
      _AI_OUT=$("${t[@]}" "${c[@]}" "$q" </dev/null 2>"$err") || rc=$? ;;
    claude)
      # no tools and no connectors: Claude only answers, it can't look
      # around or run anything
      _AI_OUT=$("${t[@]}" claude -p "$q" --tools "" --strict-mcp-config --no-session-persistence </dev/null 2>"$err") || rc=$?
      # a Claude Code without those options (older, or changed since)
      if (( rc && rc != 124 )) && grep -qiE '(unknown|unrecognized|unexpected|invalid|not recognized).{0,20}(option|argument|flag)|(option|argument|flag).{0,40}(unknown|unrecognized|not recognized|not supported)' "$err"; then
        rc=0; _AI_OUT=$("${t[@]}" claude -p "$q" </dev/null 2>"$err") || rc=$?
      fi ;;
    ollama)
      m=$(_ai_model)
      if declare -f _codegen_ollama_ready &>/dev/null && ! _codegen_ollama_ready "$m"; then rc=1
      else _AI_OUT=$("${t[@]}" ollama run "$m" "$q" </dev/null 2>"$err") || rc=$?; fi ;;
  esac
  _AI_ERR=$(sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$err" | awk 'NF' | tail -1)
  rm -f "$err"
  (( rc == 124 )) && _AI_ERR=$(_t 'It took too long.')
  return "$rc"
}

# true for a line of words, not a command: "Here is the command:"
_ai_prose() {
  local r="$1" w s sentence="^[a-z']+([[:space:]]+[a-z']+){2,}$"
  [[ "$r" =~ ^(sudo|doas)[[:space:]]+(.*)$ ]] && r="${BASH_REMATCH[2]}"
  w="${r%%[[:space:]]*}"
  [[ "$w" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] && return 1
  [[ -n "$(type -t -- "$w" 2>/dev/null)" ]] && return 1
  [[ "$w" =~ [A-Z] || "$w" =~ [:,.!?]$ || "$r" =~ [.:]$ ]] && return 0
  # three or more plain words, the first one English: "you can use ncdu for that".
  # A program you don't have yet is still a command, even with an English name
  # ("convert a.png a.jpg" without ImageMagick): e offers to install it.
  # a `program` named in the sentence is one of its words
  s="$r"; while [[ "$s" =~ \`[^\`]*\` ]]; do s="${s/"${BASH_REMATCH[0]}"/x}"; done
  [[ "$s" =~ $sentence ]] || return 1
  declare -f _e_english &>/dev/null && _e_english "${w,,}" && return 0
  return 1
}

# _ai_pick ANSWER: the command in what the AI said, into _AI_CMD; 1 if it
# has none. Capitals count here, so e's nocasematch is off while it reads.
_ai_pick() {
  local nc rc=0
  nc=$(shopt -p nocasematch); shopt -u nocasematch
  _ai_read "$1" || rc=$?
  eval "$nc"
  return "$rc"
}
_ai_read() {
  local text line prev body="" inside=0 fenced=0 code
  local -a lines=() cmds=()
  _AI_CMD=""
  text=$(printf '%s' "${1//$'\r'/}" | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g')
  # a ```code block```: only what's in it
  if [[ "$text" == *'```'* ]]; then
    while IFS= read -r line; do
      if [[ "$line" =~ ^[[:space:]]*\`\`\` ]]; then (( inside )) && break; inside=1; continue; fi
      (( inside )) && body+="$line"$'\n'
    done <<< "$text"
    text="$body"; fenced=1
  fi
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == '#'* ]] && continue
    [[ "$line" == '$ '* ]] && line="${line:2}"
    # `ls -la`
    [[ ${#line} -gt 2 && "$line" == '`'*'`' && "${line:1:${#line}-2}" != *'`'* ]] && line="${line:1:${#line}-2}"
    # a line that ends in \ goes on in the next one
    if (( ${#lines[@]} )) && [[ "${lines[-1]}" == *'\' ]]; then
      prev="${lines[-1]%\\}"; lines[-1]="${prev%"${prev##*[![:space:]]}"} $line"
    else lines+=("$line"); fi
  done <<< "$text"
  (( ${#lines[@]} )) || return 1
  [[ "${lines[0]^^}" =~ ^[\"\'\`*]*NONE[\"\'\`*.!]*$ ]] && return 1
  for line in "${lines[@]}"; do _ai_prose "$line" || cmds+=("$line"); done
  # only words: a command named in them, like "Use `ncdu` to..."
  if (( ! ${#cmds[@]} )); then
    for line in "${lines[@]}"; do
      while [[ "$line" =~ \`([^\`]+)\` ]]; do
        code="${BASH_REMATCH[1]}"; line="${line#*\`"$code"\`}"
        # a program's name first: not `-h` or `/etc/fstab`
        prev="${code#sudo }"; prev="${prev%%[[:space:]]*}"
        [[ "$prev" =~ ^[a-z][a-z0-9._+-]*$ ]] && ! _ai_prose "$code" && { _AI_CMD="$code"; return 0; }
      done
    done
    return 1
  fi
  if (( fenced && ${#cmds[@]} == ${#lines[@]} && ${#cmds[@]} > 1 )); then
    # a few lines in a code block: one after the other, each only if the last worked
    (( ${#cmds[@]} <= 6 )) || return 1
    _AI_CMD="${cmds[0]}"
    for line in "${cmds[@]:1}"; do
      if [[ "$_AI_CMD" =~ (\&\&|\|\||\||\;|\{|(^|[[:space:]])(then|do|else))$ ]]; then _AI_CMD+=" $line"
      elif [[ "$line" =~ ^(done|fi|esac|\}|then|do|else|elif)([[:space:]\;]|$) ]]; then _AI_CMD+="; $line"
      else _AI_CMD+=" && $line"; fi
    done
  else
    _AI_CMD="${cmds[0]}"
  fi
  return 0
}

# the package with a program the AI's command needs (nothing if e can't tell)
_ai_pkg_for() {
  local p=""
  if declare -f _pkg_table &>/dev/null && p=$(_pkg_table "$1" 2>/dev/null); then
    [[ "$p" == @* ]] && return 1
    printf '%s' "$p"; return 0
  fi
  declare -f _e_pkg_for &>/dev/null && p=$(_e_pkg_for "$1")
  p="${p:-$1}"
  declare -f _pkg_exists &>/dev/null && _pkg_exists "$p" && { printf '%s' "$p"; return 0; }
  return 1
}

# how to get an AI, when there's none to ask
_ai_get_hint() {
  echo -e "  ${CD:-}$(_t 'Get Claude Code: e install claude code')${C0:-}"
  echo -e "  ${CD:-}$(_t 'Or a free local model: e install ollama')${C0:-}"
}

# _ai_offer REQUEST [now]: ask an AI for a command for REQUEST. e asks you
# first when ai_help is "ask", unless it's "now" (you asked for the AI).
# 0: CMD is the AI's command. 1: you said no, or ai_help is "no". 2: there's
# no AI here. When the AI has no command, e says so and stops.
_ai_offer() {
  local req="$1" mode="${2:-}" tool name miss pkg
  tool=$(_ai_tool) || return 2
  name=$(_ai_name "$tool")
  if [[ "$mode" != now ]]; then
    case "${E_SET[ai_help]:-ask}" in
      no) return 1 ;;
      yes) ;;
      *) printf "  %s %s " "$(_t 'Ask %s for a command?' "$name")" "$(_t '[y/N]')"
         _tty_read REPLY "n"
         _is_yes "$REPLY" || return 1 ;;
    esac
  fi
  echo -e "  ${CL:-}$(_t 'Asking %s...' "$name")${C0:-}"
  if ! _ai_ask "$tool" "$(_ai_prompt "$req")"; then
    echo -e "  ${CY:-}$(_t "%s didn't answer." "$name")${C0:-}"
    [[ -n "$_AI_ERR" ]] && echo -e "  ${CD:-}${_AI_ERR}${C0:-}"
    exit 1
  fi
  if ! _ai_pick "$_AI_OUT"; then
    echo -e "  ${CY:-}$(_t "%s didn't find a command for that either." "$name")${C0:-}"
    exit 1
  fi
  CMD="$_AI_CMD"; INTENT=ai; IS_DESTRUCTIVE=true; AI_PRE=""
  AI_WHY=$(_t 'Written by %s. Read it before you say yes.' "$name")
  # it needs a program that isn't installed: install it first
  miss=$(_e_missing_tool "$CMD" 2>/dev/null) || miss=""
  if [[ -n "$miss" ]]; then
    if pkg=$(_ai_pkg_for "$miss") && [[ -n "$pkg" ]]; then
      AI_PRE=$(_pkg install "$pkg")
      AI_WHY=$(_t 'Installs %s first. Written by %s. Read it before you say yes.' "$pkg" "$name")
    else
      AI_WHY=$(_t "It needs %s, which isn't installed. Written by %s. Read it before you say yes." "$miss" "$name")
    fi
  fi
  return 0
}

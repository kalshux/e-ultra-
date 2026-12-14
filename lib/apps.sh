#!/usr/bin/env bash
# e-ultra/lib/apps.sh: find installed apps from their .desktop files
# Requires: helper_box, ask_input, _tty_read, color vars from parent e script

E_APPS_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/e-ultra/apps.tsv"
E_APPS_CACHE_TTL=86400  # rebuild once per day

_apps_needs_refresh() {
  [[ ! -f "$E_APPS_CACHE" ]] && return 0
  local now age
  now=$(date +%s)
  age=$(stat -c %Y "$E_APPS_CACHE" 2>/dev/null || echo 0)
  (( now - age > E_APPS_CACHE_TTL ))
}

# Output: ~/.cache/e-ultra/apps.tsv  — columns: name TAB exec TAB search_text
_apps_rebuild_cache() {
  local tmp="${E_APPS_CACHE}.tmp$$"
  local -; set +f   # e matches with globbing off, and *.desktop must still expand
  mkdir -p "$(dirname "$E_APPS_CACHE")"
  : > "$tmp"

  local -a dirs=()
  if declare -f _xdg_app_dirs &>/dev/null; then
    mapfile -t dirs < <(_xdg_app_dirs)
  else
    dirs=(
      "/usr/share/applications" "/usr/local/share/applications"
      "${HOME}/.local/share/applications"
      "/var/lib/flatpak/exports/share/applications"
      "${HOME}/.local/share/flatpak/exports/share/applications"
      "/var/lib/snapd/desktop/applications"
      "/run/current-system/sw/share/applications"
      "${HOME}/.nix-profile/share/applications"
    )
  fi
  for dir in "${dirs[@]}"; do
    [[ -d "$dir" ]] || continue
    for f in "$dir"/*.desktop; do
      [[ -f "$f" ]] || continue
      local name exec nodisplay comment keywords generic
      name=$(     grep -m1 '^Name='        "$f" | cut -d= -f2- )
      exec=$(     grep -m1 '^Exec='        "$f" | cut -d= -f2- )
      nodisplay=$(grep -m1 '^NoDisplay='   "$f" | cut -d= -f2- )
      comment=$(  grep -m1 '^Comment='     "$f" | cut -d= -f2- )
      keywords=$( grep -m1 '^Keywords='    "$f" | cut -d= -f2- )
      generic=$(  grep -m1 '^GenericName=' "$f" | cut -d= -f2- )
      [[ -z "$name" || -z "$exec" ]]      && continue
      [[ "${nodisplay,,}" == "true" ]]    && continue
      exec=$(echo "$exec" | sed 's/ %[uUfFdDnNickvmwx]//gi; s/^%[uUfFdDnNickvmwx] //')
      printf '%s\t%s\t%s %s %s\n' \
        "$name" "$exec" "${comment}" "${keywords//;/ }" "${generic}" >> "$tmp"
    done
  done
  mv "$tmp" "$E_APPS_CACHE"
}

# _apps_search QUERY — sets APPS_NAMES[] APPS_EXECS[] (up to 10, sorted by score)
_apps_search() {
  local query="${1,,}"
  _apps_needs_refresh && _apps_rebuild_cache 2>/dev/null || true
  [[ -f "$E_APPS_CACHE" ]] || return 1

  APPS_NAMES=(); APPS_EXECS=()
  local -a names=() execs=() scores=()
  local name exec meta

  while IFS=$'\t' read -r name exec meta; do
    local score=0 nlo="${name,,}" mlo="${meta,,}" xlo="${exec%% *}"
    xlo="${xlo##*/}"; xlo="${xlo,,}"
    for word in $query; do
      [[ ${#word} -lt 3 ]] && continue
      [[ " something for with that the and app apps program open launch start run some thing tool " == *" $word "* ]] && continue
      [[ "$nlo $mlo" =~ $word ]] && score=$(( score + 1 ))
      [[ "$nlo" =~ $word ]]      && score=$(( score + 2 ))
      # the program it runs: "open nautilus" finds Files
      [[ "$xlo" == "$word" ]]    && score=$(( score + 3 ))
    done
    (( score > 0 )) || continue
    names+=("$name"); execs+=("$exec"); scores+=("$score")
  done < "$E_APPS_CACHE"

  local n=${#names[@]}
  for (( i=0; i<n && i<10; i++ )); do
    local best=$i
    for (( j=i+1; j<n; j++ )); do
      (( scores[j] > scores[best] )) && best=$j
    done
    if (( best != i )); then
      local tn="${names[$i]}" te="${execs[$i]}" ts="${scores[$i]}"
      names[$i]="${names[$best]}"; execs[$i]="${execs[$best]}"; scores[$i]="${scores[$best]}"
      names[$best]="$tn"; execs[$best]="$te"; scores[$best]="$ts"
    fi
  done

  APPS_NAMES=( "${names[@]::10}" )
  APPS_EXECS=( "${execs[@]::10}" )
}

# _apps_launch QUERY: prints "name<TAB>exec" for the chosen .desktop app
_apps_launch() {
  local query="$1"
  _apps_search "$query" || return 1
  (( ${#APPS_NAMES[@]} > 0 )) || return 1

  if (( ${#APPS_NAMES[@]} == 1 )); then
    printf '%s\t%s\n' "${APPS_NAMES[0]}" "${APPS_EXECS[0]}"; return 0
  fi

  local sel
  sel=$(helper_box "e: $(_t open)" "$(_t 'Which app?')" "${APPS_NAMES[@]}")
  [[ "$sel" == "0" || -z "$sel" ]] && return 1
  printf '%s\t%s\n' "${APPS_NAMES[$((sel-1))]}" "${APPS_EXECS[$((sel-1))]}"
}

_apps_force_refresh() {
  echo -e "  ${CL}$(_t 'Rebuilding app cache...')${C0}"
  _apps_rebuild_cache
  local n
  n=$(wc -l < "$E_APPS_CACHE" 2>/dev/null || echo 0)
  echo -e "  ${CG}$(_t 'Done.')${C0}  $(_t '%s apps indexed' "$n") → ${E_APPS_CACHE}"
}

#!/usr/bin/env bash
# e-ultra/lib/pkgnames.sh: find the right package name before installing
#
# People type app names ("f droid", "obs studio", "chrome"); package managers
# want package names, which differ between distros. E_PKG_TABLE maps one to
# the other. Columns: what people type (comma separated) | pacman | apt | dnf |
# nix | flatpak. "-" means that source doesn't have it, "aur:NAME" means it's
# in the AUR, "@android" means it's an Android app, "@claude" and "@ollama" mean
# use that project's official installer.
# shellcheck disable=SC2034  # _pkg_install_cmd sets INTENT and PKG_SHOW for e

E_PKG_TABLE='
f droid,fdroid,f-droid|@android|@android|@android|@android|@android
play store,google play,google play store,playstore|@android|@android|@android|@android|@android
aurora store|@android|@android|@android|@android|@android
vs code,vscode,visual studio code|code|-|-|vscode|com.visualstudio.code
google chrome,chrome|aur:google-chrome|-|-|google-chrome|com.google.Chrome
chromium|chromium|chromium|chromium|chromium|org.chromium.Chromium
microsoft edge,edge|aur:microsoft-edge-stable-bin|-|-|microsoft-edge|com.microsoft.Edge
brave,brave browser|aur:brave-bin|-|-|brave|com.brave.Browser
firefox|firefox|firefox|firefox|firefox|org.mozilla.firefox
obs studio,obs|obs-studio|obs-studio|obs-studio|obs-studio|com.obsproject.Studio
libreoffice,libre office|libreoffice-fresh|libreoffice|libreoffice|libreoffice|org.libreoffice.LibreOffice
discord|discord|-|-|discord|com.discordapp.Discord
spotify|aur:spotify|-|-|spotify|com.spotify.Client
slack|aur:slack-desktop|-|-|slack|com.slack.Slack
zoom|aur:zoom|-|-|zoom-us|us.zoom.Zoom
telegram|telegram-desktop|telegram-desktop|telegram-desktop|telegram-desktop|org.telegram.desktop
steam|steam|steam-installer|steam|steam|com.valvesoftware.Steam
heroic,heroic launcher,heroic games launcher|aur:heroic-games-launcher-bin|-|-|heroic|com.heroicgameslauncher.hgl
lutris|lutris|lutris|lutris|lutris|net.lutris.Lutris
protonup,proton up,protonup-qt|aur:protonup-qt|-|-|protonup-qt|net.davidotek.pupgui2
minecraft|aur:minecraft-launcher|-|-|-|com.mojang.Minecraft
android studio|aur:android-studio|-|-|android-studio|com.google.AndroidStudio
vlc|vlc|vlc|vlc|vlc|org.videolan.VLC
gimp|gimp|gimp|gimp|gimp|org.gimp.GIMP
claude,claude code|aur:claude-code|@claude|@claude|claude-code|-
ollama|ollama|@ollama|@ollama|ollama|-
node,nodejs,node js|nodejs|nodejs|nodejs|nodejs|-
python,python3|python|python3|python3|python3|-
java,jdk,openjdk|jdk-openjdk|default-jdk|java-latest-openjdk|jdk|-
docker|docker|docker.io|moby-engine|docker|-
balena etcher,etcher,balenaetcher,balena-etcher|aur:balena-etcher|-|-|-|-
procps,procps-ng|procps-ng|procps|procps-ng|procps|-
iproute2,iproute|iproute2|iproute2|iproute|iproute2|-
iputils,ping|iputils|iputils-ping|iputils|iputils|-
networkmanager,network manager,nmcli|networkmanager|network-manager|NetworkManager|networkmanager|-
lm_sensors,lm sensors,sensors|lm_sensors|lm-sensors|lm_sensors|lm_sensors|-
wireplumber|wireplumber|wireplumber|wireplumber|wireplumber|-
'

# 0 = exists, 1 = doesn't exist, 2 = can't tell (no package list, offline, unknown manager)
_pkg_exists() {
  local p="$1" out
  case "${E_PKG_MGR:-}" in
    pacman)  command -v pacman >/dev/null || return 2
             pacman -Si "$p" >/dev/null 2>&1 && return 0
             [[ -n "$(pacman -Sl 2>/dev/null | head -1)" ]] && return 1; return 2 ;;
    apt)     command -v apt-cache >/dev/null || return 2
             apt-cache show "$p" >/dev/null 2>&1 && return 0
             compgen -G '/var/lib/apt/lists/*Packages*' >/dev/null && return 1; return 2 ;;
    dnf)     command -v dnf >/dev/null || return 2
             out=$(dnf -q -C info "$p" 2>&1) && return 0
             [[ "$out" == *"No matching"* ]] && return 1; return 2 ;;
    zypper)  command -v zypper >/dev/null || return 2
             out=$(zypper -q info "$p" 2>&1)
             [[ "$out" == *"not found"* ]] && return 1
             [[ "$out" == *"Name"* ]] && return 0; return 2 ;;
    xbps)    command -v xbps-query >/dev/null || return 2
             xbps-query -R "$p" >/dev/null 2>&1 && return 0; return 1 ;;
    apk)     command -v apk >/dev/null || return 2
             [[ -n "$(apk search -e "$p" 2>/dev/null)" ]] && return 0; return 1 ;;
    nix|nix-env)
             command -v nix-instantiate >/dev/null || return 2
             out=$(nix-instantiate --eval -E "with import <nixpkgs> {}; lib.hasAttr \"$p\" pkgs" 2>/dev/null) || return 2
             [[ "$out" == true ]] && return 0; return 1 ;;
    brew)    command -v brew >/dev/null || return 2
             brew info "$p" >/dev/null 2>&1 && return 0; return 1 ;;
    *)       return 2 ;;
  esac
}

# what the table says for a typed name on this system (fails if it's not in the table)
_pkg_table() {
  local want="$1" col line aliases v canon
  local -a f
  case "${E_PKG_MGR:-}" in
    pacman) col=2 ;; apt) col=3 ;; dnf) col=4 ;; nix|nix-env) col=5 ;; *) col=0 ;;
  esac
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    aliases="${line%%|*}"
    [[ ",$aliases," == *",$want,"* ]] || continue
    IFS='|' read -ra f <<< "$line"
    canon="${aliases%%,*}"
    if (( col )); then v="${f[col-1]}"
    elif [[ "${f[1]}" == @android ]]; then v="@android"
    elif [[ "${f[2]}" == @claude || "${f[2]}" == @ollama ]]; then v="${f[2]}"
    else v="${canon// /-}"; fi
    case "$v" in
      @android) canon="${canon// /}"; echo "@android:${canon//-/}" ;;
      @claude|@ollama) echo "$v" ;;
      aur:*)    echo "@aur:${v#aur:}" ;;
      -)        if [[ "${f[5]}" != "-" ]]; then echo "@flatpak:${f[5]}"; else echo "@missing:${canon// /_}"; fi ;;
      *)        echo "$v" ;;
    esac
    return 0
  done <<< "$E_PKG_TABLE"
  return 1
}

# the app name people know for a Flathub ID ("com.visualstudio.code" -> "vs code")
_pkg_flatpak_name() {
  local line
  while IFS= read -r line; do
    [[ -n "$line" && "${line##*|}" == "$1" ]] && { line="${line%%|*}"; echo "${line%%,*}"; return; }
  done <<< "$E_PKG_TABLE"
  echo "$1"
}

# set CMD (and INTENT) to install what was typed, or explain what can't be found
_pkg_install_cmd() {
  local res t s
  local -a plain=() extra=() missing=()
  res=$(_pkg_resolve "$1")
  PKG_SHOW=""
  for t in $res; do
    case "$t" in
      @android:*) CMD="_e_android_app ${t#@android:}"; INTENT="android-app"; return 0 ;;
      @missing:*) t="${t#@missing:}"; missing+=("${t//_/ }") ;;
      @typo:*)    t="${t#@typo:}"; t="${t//_/ }"
                  echo -e "  ${CD}$(_t 'Taking "%s" to mean %s.' "${t%%=*}" "${t#*=}")${C0}" >&2 ;;
      @aur:*)     extra+=("_src_install aur $(_q "${t#@aur:}")"); PKG_SHOW+="${PKG_SHOW:+|}${t#@aur:}" ;;
      @flatpak:*) extra+=("_src_install flathub $(_q "${t#@flatpak:}")"); PKG_SHOW+="${PKG_SHOW:+|}$(_pkg_flatpak_name "${t#@flatpak:}")" ;;
      @claude)    extra+=("curl -fsSL https://claude.ai/install.sh | bash"); PKG_SHOW+="${PKG_SHOW:+|}claude code" ;;
      @ollama)    extra+=("curl -fsSL https://ollama.com/install.sh | sh"); PKG_SHOW+="${PKG_SHOW:+|}ollama" ;;
      *)          plain+=("$t"); PKG_SHOW+="${PKG_SHOW:+|}$t" ;;
    esac
  done
  if (( ${#missing[@]} )); then
    for t in "${missing[@]}"; do
      echo -e "  ${CR}e:${C0} $(_t "Can't find %s." "$t")"
      s=$(_pkg_suggest "$t")
      [[ -n "$s" ]] && echo -e "  ${CD}$(_t 'Did you mean: %s' "$s")${C0}"
    done
    if [[ " ${missing[*]} " =~ (etcher|rufus|unetbootin|balena) ]]; then
      echo -e "  ${CD}$(_t "To write an ISO to a USB drive you don't need it: e burn file.iso to usb")${C0}"
    else
      echo -e "  ${CD}$(_t 'Or look on Flathub: e install %s from flathub' "${missing[0]}")${C0}"
    fi
    exit 1
  fi
  CMD=""
  (( ${#plain[@]} )) && CMD=$(_pkg install "${plain[*]}")
  for t in "${extra[@]}"; do CMD+="${CMD:+ && }$t"; done
  INTENT="package-install"
}

# turn typed words into package names and markers:
#   @android:NAME  @aur:NAME  @flatpak:ID  @claude  @ollama  @missing:WORD
# edit distance between two short words
_e_lev() {
  local a="$1" b="$2" i j c del ins sub
  local -a prev cur
  for (( j = 0; j <= ${#b}; j++ )); do prev[j]=$j; done
  for (( i = 1; i <= ${#a}; i++ )); do
    cur=("$i")
    for (( j = 1; j <= ${#b}; j++ )); do
      [[ "${a:i-1:1}" == "${b:j-1:1}" ]] && c=0 || c=1
      del=$(( prev[j] + 1 )); ins=$(( cur[j-1] + 1 )); sub=$(( prev[j-1] + c ))
      (( ins < del )) && del=$ins; (( sub < del )) && del=$sub
      cur[j]=$del
    done
    prev=("${cur[@]}")
  done
  echo "${prev[${#b}]}"
}

# the app in the table that PHRASE is a typo of ("beleana etcher" -> balena
# etcher): same number of words, same first letters, and only a letter or two off
_pkg_fuzzy() {
  local want="$1" line al a best="" bd=99 d max n1 n2 i ok
  local -a ww aw as
  read -ra ww <<< "$want"
  max=$(( ${#want} >= 8 ? 2 : (${#want} >= 5 ? 1 : 0) ))
  (( max )) || return 1
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    al="${line%%|*}"
    IFS=',' read -ra as <<< "$al"
    for a in "${as[@]}"; do
      read -ra aw <<< "$a"
      n1=${#ww[@]}; n2=${#aw[@]}
      (( n1 == n2 )) || continue
      ok=1
      for (( i = 0; i < n1; i++ )); do [[ "${ww[i]:0:1}" == "${aw[i]:0:1}" ]] || { ok=0; break; }; done
      (( ok )) || continue
      (( ${#a} - ${#want} <= max && ${#want} - ${#a} <= max )) || continue
      d=$(_e_lev "$want" "$a")
      (( d < bd )) && { bd=$d; best="$a"; }
    done
  done <<< "$E_PKG_TABLE"
  (( bd >= 1 && bd <= max )) || return 1
  echo "$best"
}

_pkg_resolve() {
  local -a w out=() ok=() sure=()
  read -ra w <<< "$1"
  local n=${#w[@]} i=0 len k phrase joined hy r rc gap fx
  # a word is "ok" if it's in the table or a real package (or e can't tell)
  for (( k = 0; k < n; k++ )); do
    ok[k]=1; sure[k]=1
    if ! _pkg_table "${w[k]}" >/dev/null; then
      _pkg_exists "${w[k]}"; rc=$?
      (( rc == 1 )) && ok[k]=0
      (( rc == 0 )) || sure[k]=0
    fi
  done
  while (( i < n )); do
    r=""
    for (( len = (n - i < 4 ? n - i : 4); len >= 1; len-- )); do
      phrase="${w[*]:i:len}"
      if r=$(_pkg_table "$phrase"); then break; fi
      r=""
      # a typo of an app e knows, when some word of it isn't a known package
      gap=0
      for (( k = i; k < i + len; k++ )); do (( sure[k] )) || gap=1; done
      if (( gap )) && fx=$(_pkg_fuzzy "$phrase") && r=$(_pkg_table "$fx"); then
        out+=("@typo:${phrase// /_}=${fx// /_}"); break
      fi
      r=""
      (( len >= 2 )) || continue
      # only glue words together ("f droid" -> fdroid) when one of them isn't a package by itself
      gap=0
      for (( k = i; k < i + len; k++ )); do (( ok[k] )) || gap=1; done
      (( gap )) || continue
      joined=""; hy=""
      for (( k = i; k < i + len; k++ )); do joined+="${w[k]}"; hy+="${hy:+-}${w[k]}"; done
      if _pkg_exists "$joined"; then r="$joined"; break; fi
      if _pkg_exists "$hy"; then r="$hy"; break; fi
    done
    if [[ -z "$r" ]]; then
      len=1
      if (( ok[i] )); then r="${w[i]}"; else r="@missing:${w[i]}"; fi
    fi
    out+=("$r")
    (( i += len ))
  done
  echo "${out[*]}"
}

# up to 5 package names that contain WORD, from a package search
_pkg_suggest() {
  local word="$1" cmd
  cmd=$(_pkg search "$word") || return 0
  [[ -n "$cmd" ]] || return 0
  { if command -v timeout >/dev/null; then timeout 15 bash -c "$cmd"; else bash -c "$cmd"; fi; } 2>/dev/null |
    awk -v w="$word" '/^[^ \t]/ { n = $1; sub(/^[^\/]*\//, "", n); sub(/^(nixpkgs|nixos)\./, "", n); sub(/[.:]$/, "", n); sub(/\.(x86_64|noarch|aarch64|i686)$/, "", n); if (index(n, w) && !seen[n]++) print n }' |
    head -5 | paste -sd, - | sed 's/,/, /g'
}

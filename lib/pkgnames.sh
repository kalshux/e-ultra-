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
java,jdk,openjdk,javac|jdk-openjdk|default-jdk|java-latest-openjdk|jdk|-
docker|docker|docker.io|moby-engine|docker|-
balena etcher,etcher,balenaetcher,balena-etcher|aur:balena-etcher|-|-|-|-
procps,procps-ng|procps-ng|procps|procps-ng|procps|-
iproute2,iproute,ip,ss|iproute2|iproute2|iproute|iproute2|-
iputils,ping|iputils|iputils-ping|iputils|iputils|-
networkmanager,network manager,nmcli|networkmanager|network-manager|NetworkManager|networkmanager|-
lm_sensors,lm sensors,sensors|lm_sensors|lm-sensors|lm_sensors|lm_sensors|-
wireplumber|wireplumber|wireplumber|wireplumber|wireplumber|-
dig,nslookup,dnsutils,bind-utils|bind|bind9-dnsutils|bind-utils|dnsutils|-
ifconfig,netstat,route,arp,net-tools,net tools|net-tools|net-tools|net-tools|nettools|-
7z,7zip,7-zip,p7zip|p7zip|p7zip-full|p7zip|p7zip|-
pip,pip3|python-pip|python3-pip|python3-pip|python3Packages.pip|-
pipx|python-pipx|pipx|pipx|pipx|-
fd,fd-find|fd|fd-find|fd-find|fd|-
rg,ripgrep|ripgrep|ripgrep|ripgrep|ripgrep|-
nvim,neovim|neovim|neovim|neovim|neovim|io.neovim.nvim
convert,magick,imagemagick,image magick|imagemagick|imagemagick|ImageMagick|imagemagick|-
adb,fastboot,android tools,android-tools|android-tools|adb fastboot|android-tools|android-tools|-
go,golang|go|golang|golang|go|-
rust,rustc|rust|rustc|rust|rustc|-
cargo|rust|cargo|cargo|cargo|-
ssh,openssh,ssh client|openssh|openssh-client|openssh-clients|openssh|-
sshd,ssh server,openssh server,openssh-server|openssh|openssh-server|openssh-server|openssh|-
psql,postgres client,postgresql client|postgresql|postgresql-client|postgresql|postgresql|-
mysql,mysql client,mariadb client|mariadb-clients|mariadb-client|mariadb|mariadb|-
wl-copy,wl-paste,wl clipboard,wl-clipboard|wl-clipboard|wl-clipboard|wl-clipboard|wl-clipboard|-
notify-send,libnotify|libnotify|libnotify-bin|libnotify|libnotify|-
docker compose,docker-compose|docker-compose|docker-compose-v2|docker-compose|docker-compose|-
pdftotext,pdfinfo,poppler|poppler|poppler-utils|poppler-utils|poppler_utils|-
killall,pstree,fuser,psmisc|psmisc|psmisc|psmisc|psmisc|-
nc,netcat,ncat|openbsd-netcat|netcat-openbsd|nmap-ncat|netcat|-
npm|npm|npm|nodejs-npm|nodejs|-
yarn|yarn|yarnpkg|yarnpkg|yarn|-
gh,github cli|github-cli|gh|gh|gh|-
lspci,pciutils|pciutils|pciutils|pciutils|pciutils|-
lsusb,usbutils|usbutils|usbutils|usbutils|usbutils|-
telnet|inetutils|telnet|telnet|inetutils|-
gcc,g++,build tools,build essential,build-essential,compiler|base-devel|build-essential|gcc gcc-c++ make|gcc|-
neofetch|aur:neofetch|neofetch|neofetch|neofetch|-
kdenlive|kdenlive|kdenlive|kdenlive|kdePackages.kdenlive|org.kde.kdenlive
openshot|openshot|openshot-qt|-|openshot-qt|org.openshot.OpenShot
transmission|transmission-gtk|transmission-gtk|transmission-gtk|transmission_4-gtk|com.transmissionbt.Transmission
kooha|kooha|-|-|kooha|io.github.seadve.Kooha
spectacle|spectacle|kde-spectacle|spectacle|kdePackages.spectacle|-
vscodium,codium|aur:vscodium-bin|-|-|vscodium|com.vscodium.codium
onlyoffice,only office|aur:onlyoffice-bin|-|-|-|org.onlyoffice.desktopeditors
bitwarden|bitwarden|-|-|bitwarden-desktop|com.bitwarden.desktop
signal|signal-desktop|-|-|signal-desktop|org.signal.Signal
element|element-desktop|-|-|element-desktop|im.riot.Riot
obsidian|obsidian|-|-|obsidian|md.obsidian.Obsidian
joplin|aur:joplin-appimage|-|-|joplin-desktop|net.cozic.joplin_desktop
clamtk|aur:clamtk|clamtk|clamtk|-|-
drawio,draw.io|aur:drawio-desktop|-|-|drawio|com.jgraph.drawio.desktop
ardour|ardour|ardour|ardour8|ardour|-
teams-for-linux|aur:teams-for-linux|-|-|teams-for-linux|com.github.IsmaelMartinez.teams_for_linux
shotcut|shotcut|shotcut|shotcut|shotcut|org.shotcut.Shotcut
krita|krita|krita|krita|krita|org.kde.krita
pinta|pinta|pinta|pinta|pinta|com.github.PintaProject.Pinta
mypaint|mypaint|mypaint|mypaint|mypaint|org.mypaint.MyPaint
darktable|darktable|darktable|darktable|darktable|org.darktable.Darktable
rawtherapee|rawtherapee|rawtherapee|rawtherapee|rawtherapee|com.rawtherapee.RawTherapee
inkscape|inkscape|inkscape|inkscape|inkscape|org.inkscape.Inkscape
blender|blender|blender|blender|blender|org.blender.Blender
freecad|freecad|freecad|freecad|freecad|org.freecad.FreeCAD
librecad|librecad|librecad|librecad|librecad|org.librecad.librecad
okular|okular|okular|okular|kdePackages.okular|org.kde.okular
evince|evince|evince|evince|evince|org.gnome.Evince
papers|papers|papers|papers|papers|org.gnome.Papers
xournalpp,xournal++|xournalpp|xournalpp|xournalpp|xournalpp|com.github.xournalpp.xournalpp
pdfarranger,pdf arranger|pdfarranger|pdfarranger|pdfarranger|pdfarranger|com.github.jeromerobert.pdfarranger
rhythmbox|rhythmbox|rhythmbox|rhythmbox|rhythmbox|org.gnome.Rhythmbox3
strawberry|strawberry|strawberry|strawberry|strawberry|org.strawberrymusicplayer.strawberry
lollypop|lollypop|lollypop|lollypop|lollypop|org.gnome.Lollypop
mpv|mpv|mpv|mpv|mpv|io.mpv.Mpv
celluloid|celluloid|celluloid|celluloid|celluloid|io.github.celluloid_player.Celluloid
eog,eye of gnome|eog|eog|eog|eog|org.gnome.eog
loupe|loupe|loupe|loupe|loupe|org.gnome.Loupe
gwenview|gwenview|gwenview|gwenview|kdePackages.gwenview|org.kde.gwenview
qbittorrent|qbittorrent|qbittorrent|qbittorrent|qbittorrent|org.qbittorrent.qBittorrent
flameshot|flameshot|flameshot|flameshot|flameshot|org.flameshot.Flameshot
gnome-text-editor,gnome text editor|gnome-text-editor|gnome-text-editor|gnome-text-editor|gnome-text-editor|org.gnome.TextEditor
kate|kate|kate|kate|kdePackages.kate|org.kde.kate
mousepad|mousepad|mousepad|mousepad|xfce.mousepad|org.xfce.mousepad
keepassxc|keepassxc|keepassxc|keepassxc|keepassxc|org.keepassxc.KeePassXC
thunderbird|thunderbird|thunderbird|thunderbird|thunderbird|org.mozilla.Thunderbird
evolution|evolution|evolution|evolution|evolution|org.gnome.Evolution
retroarch|retroarch|retroarch|retroarch|retroarch|org.libretro.RetroArch
audacity|audacity|audacity|audacity|audacity|org.audacityteam.Audacity
lmms|lmms|lmms|lmms|lmms|io.lmms.LMMS
deja-dup,deja dup|deja-dup|deja-dup|deja-dup|deja-dup|org.gnome.DejaDup
file-roller,file roller|file-roller|file-roller|file-roller|file-roller|org.gnome.FileRoller
ark|ark|ark|ark|kdePackages.ark|org.kde.ark
calibre|calibre|calibre|calibre|calibre|com.calibre_ebook.calibre
foliate|foliate|foliate|foliate|foliate|com.github.johnfactotum.Foliate
virt-manager,virt manager|virt-manager|virt-manager|virt-manager|virt-manager|org.virt_manager.virt-manager
gnome-boxes,gnome boxes|gnome-boxes|gnome-boxes|gnome-boxes|gnome-boxes|org.gnome.Boxes
remmina|remmina|remmina|remmina|remmina|org.remmina.Remmina
gnome-calculator,gnome calculator|gnome-calculator|gnome-calculator|gnome-calculator|gnome-calculator|org.gnome.Calculator
kcalc|kcalc|kcalc|kcalc|kdePackages.kcalc|org.kde.kcalc
snapshot,gnome snapshot|snapshot|gnome-snapshot|snapshot|snapshot|org.gnome.Snapshot
cheese|cheese|cheese|cheese|cheese|-
simple-scan,simple scan|simple-scan|simple-scan|simple-scan|simple-scan|org.gnome.SimpleScan
copyq|copyq|copyq|copyq|copyq|com.github.hluk.copyq
baobab|baobab|baobab|baobab|baobab|org.gnome.baobab
filelight|filelight|filelight|filelight|kdePackages.filelight|org.kde.filelight
gnucash|gnucash|gnucash|gnucash|gnucash|org.gnucash.GnuCash
homebank|homebank|homebank|homebank|homebank|fr.free.Homebank
ptyxis|ptyxis|ptyxis|ptyxis|ptyxis|app.devsuite.Ptyxis
'

# Commands that projects' instructions tell you to type ("make install", "cargo
# build"), and the package that has each, for when the command isn't installed
# yet. Columns: the command (comma separated) | pacman | apt | dnf | nix. "-"
# means that system has no package that gives the command this name (Debian's
# fd is called fdfind). Other systems use a package with the command's name.
E_CMD_TABLE='
make|make|make|make|gnumake
cmake|cmake|cmake|cmake|cmake
meson|meson|meson|meson|meson
ninja|ninja|ninja-build|ninja-build|ninja
gcc,cc|gcc|gcc|gcc|gcc
g++,c++|gcc|g++|gcc-c++|gcc
clang,clang++|clang|clang|clang|clang
gdb|gdb|gdb|gdb|gdb
autoconf,autoreconf,autoheader|autoconf|autoconf|autoconf|autoconf
automake,aclocal|automake|automake|automake|automake
libtool,libtoolize|libtool|libtool|libtool|libtool
pkg-config,pkgconf|pkgconf|pkg-config|pkgconf-pkg-config|pkg-config
git|git|git|git|git
curl|curl|curl|curl|curl
wget|wget|wget|wget|wget
unzip|unzip|unzip|unzip|unzip
zip|zip|zip|zip|zip
jq|jq|jq|jq|jq
rsync|rsync|rsync|rsync|rsync
tmux|tmux|tmux|tmux|tmux
vim|vim|vim|vim-enhanced|vim
nvim|neovim|neovim|neovim|neovim
htop|htop|htop|htop|htop
fzf|fzf|fzf|fzf|fzf
ffmpeg,ffprobe|ffmpeg|ffmpeg|ffmpeg-free|ffmpeg
rg|ripgrep|ripgrep|ripgrep|ripgrep
fd|fd|-|fd-find|fd
bat|bat|-|bat|bat
gh|github-cli|gh|gh|gh
ssh,scp,sftp,ssh-keygen|openssh|openssh-client|openssh-clients|openssh
sqlite3|sqlite|sqlite3|sqlite|sqlite
python|python|python-is-python3|python3|python3
python3|python|python3|python3|python3
pip,pip3|python-pip|python3-pip|python3-pip|python3Packages.pip
pipx|python-pipx|pipx|pipx|pipx
node,nodejs|nodejs|nodejs|nodejs|nodejs
npm,npx|npm|npm|nodejs-npm|nodejs
yarn|yarn|-|yarnpkg|yarn
pnpm|pnpm|-|-|pnpm
deno|deno|-|-|deno
go,gofmt|go|golang-go|golang|go
cargo|rust|cargo|cargo|cargo
rustc|rust|rustc|rust|rustc
rustup|rustup|rustup|rustup|rustup
java,javac,jar|jdk-openjdk|default-jdk|java-latest-openjdk-devel|jdk
mvn|maven|maven|maven|maven
gradle|gradle|gradle|-|gradle
ruby,irb|ruby|ruby|ruby|ruby
gem|rubygems|ruby|rubygems|ruby
bundle,bundler|ruby-bundler|ruby-bundler|rubygem-bundler|bundler
php|php|php-cli|php-cli|php
composer|composer|composer|composer|-
perl|perl|perl|perl|perl
lua|lua|lua5.4|lua|lua
zig|zig|-|zig|zig
docker|docker|docker.io|moby-engine|docker
docker-compose|docker-compose|docker-compose|docker-compose|docker-compose
podman|podman|podman|podman|podman
flatpak|flatpak|flatpak|flatpak|flatpak
'

# Packages that stopped or were renamed, and what took over: old | new, where
# new is one package or a few to try in order (the first this system has).
# Only used when this system doesn't have the old one anymore.
E_PKG_NEXT='
neofetch|fastfetch
youtube-dl|yt-dlp
exa|eza
cheese|snapshot gnome-snapshot
gedit|gnome-text-editor
totem|showtime
gnome-terminal|ptyxis
p7zip-full|7zip
p7zip|7zip
docker-compose-v2|docker-compose
'

# _pkg_next PACKAGE: what took over from PACKAGE (E_PKG_NEXT), or fails
_pkg_next() {
  local line
  while IFS= read -r line; do
    [[ -n "$line" && "${line%%|*}" == "$1" ]] && { printf '%s' "${line#*|}"; return 0; }
  done <<< "$E_PKG_NEXT"
  return 1
}

# _pkg_successor PACKAGE: the first package that took over from it that this
# system has (if that one stopped too, the one after it); fails if there's none
_pkg_successor() {
  local nx p d="${2:-5}"
  (( d > 0 )) && nx=$(_pkg_next "$1") || return 1
  for p in $nx; do
    if _pkg_exists "$p"; then printf '%s' "$p"; return 0; fi
    _pkg_successor "$p" $(( d - 1 )) && return 0
  done
  return 1
}

# _cmd_known NAME: true if NAME is one of the commands in E_CMD_TABLE
_cmd_known() {
  [[ -n "$1" && "$1" != *[,\|[:space:]]* ]] || return 1
  [[ "$E_CMD_TABLE" =~ (^|$'\n'|,)"$1"(,|\|) ]]
}

# _cmd_pkg NAME: the package that has the command NAME on this system: the one
# E_CMD_TABLE names, or else a package with the command's own name. Fails if
# there isn't one ("-" in the table, or no such package).
_cmd_pkg() {
  local c="$1" line col v rc
  local -a f
  case "${E_PKG_MGR:-}" in
    pacman) col=2 ;; apt) col=3 ;; dnf) col=4 ;; nix|nix-env) col=5 ;; *) col=0 ;;
  esac
  if _cmd_known "$c"; then
    while IFS= read -r line; do
      [[ -n "$line" && ",${line%%|*}," == *",$c,"* ]] || continue
      IFS='|' read -ra f <<< "$line"
      if (( col )); then v="${f[col-1]}"; [[ "$v" != - ]] && echo "$v"; [[ "$v" != - ]]; return; fi
      break
    done <<< "$E_CMD_TABLE"
    # a system the table has no column for: the package with the command's
    # name, unless the package manager says there isn't one
    rc=0; _pkg_exists "$c" || rc=$?
    (( rc != 1 )) && echo "$c"
    (( rc != 1 )); return
  fi
  _pkg_exists "$c" && echo "$c"
}

# 0 = exists, 1 = doesn't exist, 2 = can't tell (no package list, offline, unknown manager)
_pkg_exists() {
  local p="$1" out
  # E_PKG_NAMES: a file with every package name, one per line (the tests use it)
  if [[ -n "${E_PKG_NAMES:-}" ]]; then grep -qxF -- "$p" "$E_PKG_NAMES" 2>/dev/null; return; fi
  # e's copy of the package list answers at once, and it's made again
  # whenever the package manager's own lists change
  if _pkg_lists_dir >/dev/null && out=$(_pkg_names_file); then
    grep -qxF -- "$p" "$out" && return 0
    return 1
  fi
  case "${E_PKG_MGR:-}" in
    pacman)  command -v pacman >/dev/null || return 2
             pacman -Si "$p" >/dev/null 2>&1 && return 0
             [[ -n "$(pacman -Sl 2>/dev/null | head -1)" ]] && return 1; return 2 ;;
    apt)     command -v apt-cache >/dev/null || return 2
             apt-cache show "$p" >/dev/null 2>&1 && return 0
             _pkg_lists_ready && return 1; return 2 ;;
    dnf)     command -v dnf >/dev/null || return 2
             out=$(dnf -q -C info "$p" 2>&1) && return 0
             [[ "$out" == *"No matching"* ]] && return 1; return 2 ;;
    zypper)  command -v zypper >/dev/null || return 2
             out=$(zypper -q info "$p" 2>&1)
             [[ "$out" == *"not found"* ]] && { _pkg_lists_ready && return 1; return 2; }
             [[ "$out" == *"Name"* ]] && return 0; return 2 ;;
    xbps)    command -v xbps-query >/dev/null || return 2
             xbps-query -R "$p" >/dev/null 2>&1 && return 0; return 1 ;;
    apk)     command -v apk >/dev/null || return 2
             [[ -n "$(apk search -e "$p" 2>/dev/null)" ]] && return 0; return 1 ;;
    nix|nix-env)
             command -v nix-instantiate >/dev/null || return 2
             # only a package's name, each part quoted: kdePackages.okular is
             # "kdePackages"."okular", and a typed word is never nix code
             [[ "$p" =~ ^[A-Za-z0-9_+-]+(\.[A-Za-z0-9_+-]+)*$ ]] || return 1
             out=$(nix-instantiate --eval -E "(import <nixpkgs> { }) ? \"${p//./\".\"}\"" 2>/dev/null) || return 2
             [[ "$out" == true ]] && return 0; return 1 ;;
    brew)    command -v brew >/dev/null || return 2
             brew info "$p" >/dev/null 2>&1 && return 0; return 1 ;;
    *)       return 2 ;;
  esac
}

# what the table says for a typed name on this system (fails if it's not in the table).
# With "live": a package this system doesn't have (renamed since, moved to the
# AUR, or in a repository that isn't turned on) is Flathub's copy, if there is one
_pkg_table() {
  local want="$1" live="${2:-}" col line aliases v canon rc fx nx alt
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
      # an atomic system takes apps from Flathub: no restart, and they're yours
      *)        if [[ -n "$live" && "${f[5]:--}" != - && -n "${E_PKG_ATOMIC:-}" ]]; then echo "@flatpak:${f[5]}"; return 0; fi
                fx=""; [[ "${f[5]:--}" != - && "${E_PKG_MGR:-}" != brew ]] && fx="${f[5]}"
                # openSUSE names most packages as Fedora does (dig is bind-utils)
                alt=""; [[ "${E_PKG_MGR:-}" == zypper && "${f[3]}" != "$v" && "${f[3]}" =~ ^[a-z0-9][a-z0-9.+_-]*$ ]] && alt="${f[3]}"
                if [[ -n "$live" ]] && { [[ -n "$fx$alt" ]] || _pkg_next "$v" >/dev/null; }; then
                  rc=0; _pkg_exists "$v" || rc=$?
                  if (( rc == 1 )); then
                    if [[ -n "$alt" ]] && _pkg_exists "$alt"; then echo "$alt"
                    # Flathub's copy of the same app, or what took over from it
                    elif [[ -n "$fx" ]]; then echo "@from:${want// /_}=flathub @flatpak:$fx"
                    elif nx=$(_pkg_successor "$v") || { [[ -n "$alt" ]] && nx=$(_pkg_successor "$alt"); }; then
                      if [[ "$want" == "$v" ]]; then echo "@next:$v=$nx $nx"; else echo "$nx"; fi
                    else echo "@missing:${canon// /_}"; fi
                    return 0
                  fi
                fi
                echo "$v" ;;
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
  local res t s sel nw=""
  local -a plain=() extra=() missing=() near=()
  res=$(_pkg_resolve "$1")
  PKG_SHOW=""
  for t in $res; do
    case "$t" in
      @android:*) CMD="_e_android_app ${t#@android:}"; INTENT="android-app"; return 0 ;;
      @missing:*) t="${t#@missing:}"; missing+=("${t//_/ }") ;;
      @typo:*)    t="${t#@typo:}"; t="${t//_/ }"
                  echo -e "  ${CD}$(_t 'Taking "%s" to mean %s.' "${t%%=*}" "${t#*=}")${C0}" >&2 ;;
      # not in this system's packages, but Flathub or the AUR has it
      @from:*)    t="${t#@from:}"; nw="${t%%=*}"; nw="${nw//_/ }"
                  if [[ "${t#*=}" == aur ]]; then echo -e "  ${CD}$(_t "%s isn't in the Arch packages, but the AUR has it." "$nw")${C0}" >&2
                  else echo -e "  ${CD}$(_t "%s isn't in your system's packages. Flathub has it." "$nw")${C0}" >&2; fi ;;
      # what took over from a program that stopped
      @next:*)    t="${t#@next:}"
                  echo -e "  ${CD}$(_t "%s isn't in your system's packages. %s does the same job." "${t%%=*}" "${t#*=}")${C0}" >&2 ;;
      @aur:*)     extra+=("_src_install aur $(_q "${t#@aur:}")"); PKG_SHOW+="${PKG_SHOW:+|}${t#@aur:}"; nw="" ;;
      @flatpak:*) extra+=("_src_install flathub $(_q "${t#@flatpak:}")"); PKG_SHOW+="${PKG_SHOW:+|}${nw:-$(_pkg_flatpak_name "${t#@flatpak:}")}"; nw="" ;;
      @claude)    extra+=("curl -fsSL https://claude.ai/install.sh | bash"); PKG_SHOW+="${PKG_SHOW:+|}claude code" ;;
      @ollama)    extra+=("curl -fsSL https://ollama.com/install.sh | sh"); PKG_SHOW+="${PKG_SHOW:+|}ollama" ;;
      *)          plain+=("$t"); PKG_SHOW+="${PKG_SHOW:+|}$t" ;;
    esac
  done
  if (( ${#missing[@]} )); then
    for t in "${missing[@]}"; do
      mapfile -t near < <(_pkg_near "$t")
      # one name asked for, and a few packages close to it: pick one
      if (( ${#near[@]} )) && [[ "$1" == "$t" && "${DRY_RUN:-false}" != true && -t 0 ]] && declare -f helper_box &>/dev/null; then
        sel=$(helper_box "e: $(_t 'did you mean?')" "$(_t "Can't find %s." "$t")" "${near[@]}")
        (( sel > 0 )) || exit 0
        exec bash "$SELF" install "${near[sel-1]}"
      fi
      echo -e "  ${CR}e:${C0} $(_t "Can't find %s." "$t")"
      if (( ${#near[@]} )); then s=$(printf '%s, ' "${near[@]}"); s="${s%, }"; else s=$(_pkg_suggest "$t"); fi
      [[ -n "$s" ]] && echo -e "  ${CD}$(_t 'Did you mean: %s' "$s")${C0}"
    done
    if [[ " ${missing[*]} " =~ (etcher|rufus|unetbootin|balena) ]]; then
      echo -e "  ${CD}$(_t "To write an ISO to a USB drive you don't need it: e burn file.iso to usb")${C0}"
    else
      echo -e "  ${CD}$(_t 'Or look on Flathub: e install %s from flathub' "${missing[0]}")${C0}"
    fi
    exit 1
  fi
  # each change makes a new system to start into, so what's here already is left out
  if [[ "${E_PKG_ATOMIC:-}" == rpm-ostree || "${E_PKG_ATOMIC:-}" == transactional-update ]] && (( ${#plain[@]} )) && command -v rpm &>/dev/null; then
    local -a left=()
    for t in "${plain[@]}"; do
      if rpm -q --whatprovides "$t" &>/dev/null; then echo -e "  ${CD}$(_t '%s is already installed.' "$t")${C0}" >&2
      else left+=("$t"); fi
    done
    plain=("${left[@]}")
    (( ${#plain[@]} + ${#extra[@]} )) || exit 0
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
      if r=$(_pkg_table "$phrase" live); then break; fi
      r=""
      # a typo of an app e knows, when some word of it isn't a known package
      gap=0
      for (( k = i; k < i + len; k++ )); do (( sure[k] )) || gap=1; done
      if (( gap )) && fx=$(_pkg_fuzzy "$phrase") && r=$(_pkg_table "$fx" live); then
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
      if (( ok[i] )); then r="${w[i]}"
      # "vlc media player", "firefox web browser": words that say what it is
      elif [[ " media player browser web editor client launcher desktop suite software tool tools manager viewer reader " == *" ${w[i]} "* ]]; then
        (( i += 1 )); continue
      elif fx=$(_pkg_python "${w[i]}"); then out+=("@typo:${w[i]}=$fx"); r="$fx"
      elif [[ "${E_PKG_MGR:-}" == pacman ]] && _pkg_aur_has "${w[i]}"; then out+=("@from:${w[i]}=aur"); r="@aur:${w[i]}"
      elif fx=$(_pkg_flathub_id "${w[i]}"); then out+=("@from:${w[i]}=flathub"); r="@flatpak:$fx"
      elif fx=$(_pkg_successor "${w[i]}"); then out+=("@next:${w[i]}=$fx"); r="$fx"
      elif fx=$(_pkg_alt "${w[i]}"); then out+=("@typo:${w[i]}=$fx"); r="$fx"
      else r="@missing:${w[i]}"; fi
    fi
    out+=("$r")
    (( i += len ))
  done
  echo "${out[*]}"
}

# _pkg_lists_dir: where the package manager keeps the lists of what it can install
_pkg_lists_dir() {
  [[ -n "${E_PKG_LISTS:-}" ]] && { printf '%s' "$E_PKG_LISTS"; return 0; }   # the tests' own
  case "${E_PKG_MGR:-}" in
    apt)    printf '%s' /var/lib/apt/lists ;;
    pacman) printf '%s' /var/lib/pacman/sync ;;
    dnf)    if [[ -d /var/cache/libdnf5 ]]; then printf '%s' /var/cache/libdnf5; else printf '%s' /var/cache/dnf; fi ;;
    zypper) printf '%s' /var/cache/zypp/solv ;;
    xbps)   printf '%s' /var/db/xbps ;;
    *)      return 1 ;;
  esac
}

# _pkg_lists_ready: has the package manager fetched its lists of what it can
# install? Before the first update (a new container, say), apt and zypper know
# only what's installed, so what's missing from them e can't tell
_pkg_lists_ready() {
  local l
  l=$(_pkg_lists_dir) || return 0
  case "${E_PKG_MGR:-}" in
    apt)    compgen -G "$l/*Packages*" >/dev/null ;;
    zypper) compgen -G "$l/*/solv" | grep -v '/@System/solv$' >/dev/null ;;
    *)      return 0 ;;
  esac
}

# _pkg_lists_old: did the package manager fetch its lists more than a day ago,
# or never? apt works in lists/partial on every update, even when nothing
# changed, and only then; pacman gives each .db file the time the mirror last
# changed it, which for the extra repository is many times a day
_pkg_lists_old() {
  local l
  l=$(_pkg_lists_dir) || return 1
  case "${E_PKG_MGR:-}" in
    apt)    [[ -z "$(find "$l/partial" -maxdepth 0 -mmin -1440 2>/dev/null)" ]] ;;
    pacman) [[ -z "$(find "$l" -maxdepth 1 -name '*.db' -mmin -1440 2>/dev/null)" ]] ;;
    *)      return 1 ;;
  esac
}

# _pkg_names_file: a file with every package name this system can install, one
# per line, in e's cache: made again after a day, or when the package manager's
# lists change (fails if the package manager can't say)
_pkg_names_file() {
  if [[ -n "${E_PKG_NAMES:-}" ]]; then [[ -s "$E_PKG_NAMES" ]] && printf '%s' "$E_PKG_NAMES"; return; fi
  _pkg_lists_ready || return 1
  local d="${XDG_CACHE_HOME:-$HOME/.cache}/e-ultra" f t l
  f="$d/pkgnames-${E_PKG_MGR:-none}.txt"
  if [[ -s "$f" && -z "$(find "$f" -mmin +1440 2>/dev/null)" ]]; then
    l=$(_pkg_lists_dir) || l=""
    if [[ -z "$l" || ! -d "$l" || -z "$(find "$l" -newer "$f" ! -name lock ! -name '*.lock' ! -name partial -print -quit 2>/dev/null)" ]]; then
      printf '%s' "$f"; return 0
    fi
  fi
  mkdir -p "$d" 2>/dev/null || return 1
  t="$f.$$"
  {
    case "${E_PKG_MGR:-}" in
      pacman) pacman -Slq; pacman -Sg | awk '{ print $1 }' ;;
      apt)    apt-cache pkgnames ;;
      dnf)    dnf -q -C repoquery --qf '%{name}\n' ;;
      zypper) zypper -q se -t package | awk -F'|' 'NR > 2 { gsub(/ /, "", $2); print $2 }' ;;
      apk)    apk search -q ;;
      xbps)   xbps-query -Rs '' | awk '{ print $2 }' | sed -E 's/-[^-]+$//' ;;
      brew)   brew formulae ;;
      *)      false ;;
    esac
  } 2>/dev/null | awk 'NF' | sort -u > "$t"
  if [[ -s "$t" ]]; then mv -f "$t" "$f"; printf '%s' "$f"; return 0; fi
  rm -f "$t"
  [[ -s "$f" ]] && { printf '%s' "$f"; return 0; }
  return 1
}

# _pkg_near WORD: up to 4 packages WORD looks like a typo of, closest first
_pkg_near() {
  local f
  [[ "$1" =~ ^[a-z0-9][a-z0-9._+-]+$ ]] || return 0
  f=$(_pkg_names_file) || return 0
  _e_near "$1" < "$f" | head -4 | cut -f2
}

# _pkg_python WORD: a Python library's package, when no package has the name
# itself (numpy is python3-numpy)
_pkg_python() {
  local word="$1" p=""
  [[ "$word" =~ ^[a-z0-9][a-z0-9._+-]+$ && "$word" != py* ]] || return 1
  case "${E_PKG_MGR:-}" in
    apt|dnf|xbps) p="python3-$word" ;;
    pacman)       p="python-$word" ;;
    apk)          p="py3-$word" ;;
    *)            return 1 ;;
  esac
  _pkg_exists "$p" && printf '%s' "$p"
}

# _pkg_flathub_id NAME: the Flathub app called NAME, when Flathub is set up here
_pkg_flathub_id() {
  command -v flatpak &>/dev/null || return 1
  flatpak remotes --columns=name 2>/dev/null | grep -qx flathub || return 1
  local want="${1,,}" id name last
  while IFS=$'\t' read -r id name; do
    [[ -n "$id" && -n "$name" ]] || continue
    last="${id##*.}"
    if [[ "${name,,}" == "$want" || "${last,,}" == "$want" ]]; then printf '%s' "$id"; return 0; fi
  done < <({ if command -v timeout &>/dev/null; then timeout 10 flatpak search --columns=application,name "$1"
             else flatpak search --columns=application,name "$1"; fi; } 2>/dev/null)
  return 1
}

# _pkg_aur_has NAME: true if the AUR has NAME, on Arch with an AUR helper set up
_pkg_aur_has() {
  local h
  for h in paru yay ""; do [[ -n "$h" ]] && command -v "$h" &>/dev/null && break; done
  [[ -n "$h" ]] || return 1
  if command -v timeout &>/dev/null; then timeout 15 "$h" -Si "$1" &>/dev/null; else "$h" -Si "$1" &>/dev/null; fi
}

# _pkg_alt WORD: the one package a letter or two off from WORD, when no
# package has that name (thunderbrid is thunderbird)
_pkg_alt() {
  local word="$1" p="" f best="" n=0 d c
  [[ "$word" =~ ^[a-z0-9][a-z0-9._+-]+$ ]] || return 1
  f=$(_pkg_names_file) || return 1
  while IFS=$'\t' read -r d c; do
    [[ -n "$best" ]] || best="$d"
    [[ "$d" == "$best" ]] || break
    n=$((n + 1)); p="$c"
  done < <(_e_near "$word" < "$f" | head -5)
  (( n == 1 )) && { printf '%s' "$p"; return 0; }
  return 1
}

# up to 5 package names that contain WORD, shortest first
_pkg_suggest() {
  local word="$1" cmd f
  if f=$(_pkg_names_file); then
    grep -F -- "$word" "$f" | awk '{ print length($0) "\t" $0 }' | sort -t$'\t' -k1,1n -k2,2 | cut -f2 |
      head -5 | paste -sd, - | sed 's/,/, /g'
    return 0
  fi
  cmd=$(_pkg search "$word") || return 0
  [[ -n "$cmd" ]] || return 0
  { if command -v timeout >/dev/null; then timeout 15 bash -c "$cmd"; else bash -c "$cmd"; fi; } 2>/dev/null |
    awk -v w="$word" '/^[^ \t]/ { n = $1; sub(/^[^\/]*\//, "", n); sub(/^(nixpkgs|nixos)\./, "", n); sub(/[.:]$/, "", n); sub(/\.(x86_64|noarch|aarch64|i686)$/, "", n); if (index(n, w) && !seen[n]++) print n }' |
    head -5 | paste -sd, - | sed 's/,/, /g'
}

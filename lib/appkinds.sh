#!/usr/bin/env bash
# e-ultra/lib/appkinds.sh: "install a video editor", "get me a pdf reader"
#
# Ask for a kind of app instead of an app, and e offers a few good ones: it
# installs the one you pick, or opens it if you have it already. Ask for an
# app that isn't made for Linux (Photoshop, Microsoft Office) and e says so,
# and offers the apps that do the same job.
# shellcheck disable=SC2034  # E_APP_KINDS and E_APPS are read by the functions below

# What people call a kind of app | the apps, best first. Word order and word
# forms don't matter ("edit videos", "video editing" and "a video editor" are
# the same). A name with ! in front is an app that isn't made for Linux.
E_APP_KINDS='
video editor,edit videos,cut videos,make videos,movie maker,video maker,edit movies,!Premiere,!Premiere Pro,!Adobe Premiere,!Final Cut,!Final Cut Pro,!After Effects,!iMovie,!CapCut,!Filmora,!Camtasia,!Vegas Pro,!Sony Vegas|kdenlive,shotcut,openshot
photo editor,edit photos,image editor,edit images,picture editor,edit pictures,!Photoshop,!Adobe Photoshop,!Paint.NET|gimp,krita,pinta
raw photos,raw photo editor,!Lightroom,!Adobe Lightroom|darktable,rawtherapee
drawing,draw,paint,painting,sketch,sketching,digital art,digital painting,!MS Paint,!Microsoft Paint,!mspaint,!Procreate,!Clip Studio Paint|krita,mypaint,pinta
vector graphics,vector,vector editor,svg editor,edit svg,logo maker,!Illustrator,!Adobe Illustrator,!CorelDRAW|inkscape
3d,3d modeling,3d modelling,3d models,3d animation,!Maya,!3ds Max,!Cinema 4D,!ZBrush|blender
cad,!AutoCAD,!SolidWorks,!Fusion 360|freecad,librecad
web browser,browser,internet browser,internet,web,!Internet Explorer,!Safari|firefox,chromium,brave
office,office suite,openoffice,word processor,spreadsheet,spreadsheets,presentations,!Microsoft Office,!MS Office,!Office 365,!Microsoft 365,!Word,!Microsoft Word,!MS Word,!Excel,!Microsoft Excel,!PowerPoint,!Microsoft PowerPoint,!Keynote|libreoffice,onlyoffice
pdf reader,pdf viewer,read pdfs,view pdfs,pdf,!Adobe Reader,!Acrobat Reader,!Adobe Acrobat,!Acrobat|okular,papers,evince
pdf editor,edit pdfs,sign pdfs,merge pdfs|xournalpp,pdfarranger
music player,audio player,play music,mp3 player,listen to music,music,songs,!iTunes,!Winamp,!foobar2000|rhythmbox,strawberry,lollypop
video player,media player,movie player,play videos,watch videos,play movies,watch movies,dvd player,player,!Windows Media Player,!QuickTime,!PotPlayer|vlc,mpv,celluloid
image viewer,photo viewer,picture viewer,view photos,view images,view pictures,!Windows Photos|loupe,gwenview,eog
torrent client,torrents,torrent,bittorrent,!uTorrent|qbittorrent,transmission
screen recorder,record screen,record my screen,screen recording,screencast,streaming,stream,live streaming,record games,!Bandicam,!Fraps|obs,simplescreenrecorder,kooha
screenshot tool,screenshot,screenshots,screen capture,!Snipping Tool,!ShareX,!Snagit,!Lightshot,!Greenshot|flameshot,spectacle
code editor,ide,coding,programming,code,write code,!Visual Studio,!Xcode|vs code,vscodium,neovim
text editor,edit text,!Notepad,!Notepad++,!TextEdit|gnome-text-editor,kate,mousepad
notes,note taking,take notes,notebook,!OneNote,!Evernote,!Notion|obsidian,joplin
password manager,passwords,manage passwords,keepass|keepassxc,bitwarden
email,email client,mail client,e-mail,!Outlook,!Microsoft Outlook|thunderbird,evolution
chat,messenger,messaging,messages,!WhatsApp,!iMessage|telegram,signal,element,discord
video calls,video call,video chat,meetings,video meetings,!Teams,!Microsoft Teams|zoom,teams-for-linux
games,gaming,game launcher,play games|steam,lutris,heroic
!Epic Games,!Epic Games Launcher,!GOG Galaxy|heroic,lutris
emulator,emulators,retro games,emulation|retroarch
audio editor,edit audio,sound editor,edit sound,record audio,record sound,record voice,voice recorder,podcast,podcasting,!Audition,!Adobe Audition|audacity,ardour
music production,make music,music maker,beat maker,make beats,daw,!FL Studio,!Ableton,!Ableton Live,!GarageBand,!Logic Pro|lmms,ardour
backup,backups,back up,snapshots,system restore,restore points,!Time Machine|timeshift,deja-dup
partition editor,partitions,partition manager,disk partitions,partition disks|gparted
system monitor,task manager,resource monitor,!Activity Monitor|gnome-system-monitor,htop,btop
terminal,terminal emulator,console,!iTerm,!iTerm2|kitty,alacritty,ptyxis
file manager,file explorer,file browser,!Windows Explorer,!File Explorer|nautilus,dolphin,thunar
archive manager,archiver,archive tool,!WinRAR,!WinZip|file-roller,ark
ebook reader,ebooks,read ebooks,epub reader,epub,read books,books,!Kindle|calibre,foliate
virtual machines,virtual machine,vm,vms,virtualization|virt-manager,gnome-boxes
remote desktop|remmina
youtube downloader,download youtube videos,download videos from youtube|yt-dlp
antivirus,anti virus,virus scanner,scan for viruses,!Norton,!McAfee,!Malwarebytes,!Avast|clamtk
calculator|gnome-calculator,kcalc,galculator
webcam,camera,web cam|snapshot,guvcview
scanner,scan documents,document scanner,scanning|simple-scan
clipboard manager,clipboard history|copyq
disk usage,disk usage analyzer,disk space analyzer,!WinDirStat,!TreeSize|baobab,filelight
diagrams,diagram,flowchart,flowcharts,!Visio,!Microsoft Visio|drawio,dia
budget,money,finance,personal finance,accounting,!Quicken|gnucash,homebank
'

# The apps: what e installs | its name | the programs that mean you have it |
# t if it runs in the terminal
E_APPS='
kdenlive|Kdenlive|kdenlive
shotcut|Shotcut|shotcut
openshot|OpenShot|openshot-qt openshot
gimp|GIMP|gimp
krita|Krita|krita
pinta|Pinta|pinta
mypaint|MyPaint|mypaint
darktable|darktable|darktable
rawtherapee|RawTherapee|rawtherapee
inkscape|Inkscape|inkscape
blender|Blender|blender
freecad|FreeCAD|freecad FreeCAD
librecad|LibreCAD|librecad
firefox|Firefox|firefox
chromium|Chromium|chromium chromium-browser
brave|Brave|brave brave-browser
libreoffice|LibreOffice|libreoffice soffice
onlyoffice|ONLYOFFICE|onlyoffice-desktopeditors desktopeditors
okular|Okular|okular
papers|Papers|papers
evince|Evince|evince
xournalpp|Xournal++|xournalpp
pdfarranger|PDF Arranger|pdfarranger
rhythmbox|Rhythmbox|rhythmbox
strawberry|Strawberry|strawberry
lollypop|Lollypop|lollypop
vlc|VLC|vlc
mpv|mpv|mpv
celluloid|Celluloid|celluloid
loupe|Loupe|loupe
eog|Eye of GNOME|eog
gwenview|Gwenview|gwenview
qbittorrent|qBittorrent|qbittorrent
transmission|Transmission|transmission-gtk transmission-qt
obs|OBS Studio|obs
simplescreenrecorder|SimpleScreenRecorder|simplescreenrecorder
kooha|Kooha|kooha
flameshot|Flameshot|flameshot
spectacle|Spectacle|spectacle
vs code|VS Code|code
vscodium|VSCodium|codium
neovim|Neovim|nvim|t
gnome-text-editor|GNOME Text Editor|gnome-text-editor
kate|Kate|kate
mousepad|Mousepad|mousepad
obsidian|Obsidian|obsidian
joplin|Joplin|joplin joplin-desktop
keepassxc|KeePassXC|keepassxc
bitwarden|Bitwarden|bitwarden bitwarden-desktop
thunderbird|Thunderbird|thunderbird
evolution|Evolution|evolution
telegram|Telegram|telegram-desktop Telegram
signal|Signal|signal-desktop
element|Element|element-desktop
discord|Discord|discord Discord
zoom|Zoom|zoom
teams-for-linux|Teams for Linux|teams-for-linux
steam|Steam|steam
lutris|Lutris|lutris
heroic|Heroic|heroic
retroarch|RetroArch|retroarch
audacity|Audacity|audacity
ardour|Ardour|ardour ardour8 ardour7
lmms|LMMS|lmms
timeshift|Timeshift|timeshift
deja-dup|Déjà Dup|deja-dup
gparted|GParted|gparted
gnome-system-monitor|GNOME System Monitor|gnome-system-monitor
htop|htop|htop|t
btop|btop|btop|t
kitty|kitty|kitty
alacritty|Alacritty|alacritty
ptyxis|Ptyxis|ptyxis
nautilus|Nautilus|nautilus
dolphin|Dolphin|dolphin
thunar|Thunar|thunar
file-roller|File Roller|file-roller
ark|Ark|ark
calibre|calibre|calibre
foliate|Foliate|foliate
virt-manager|Virtual Machine Manager|virt-manager
gnome-boxes|GNOME Boxes|gnome-boxes
remmina|Remmina|remmina
yt-dlp|yt-dlp|yt-dlp|t
clamtk|ClamTk|clamtk
gnome-calculator|GNOME Calculator|gnome-calculator
kcalc|KCalc|kcalc
galculator|Galculator|galculator
snapshot|Snapshot|snapshot
cheese|Cheese|cheese
guvcview|guvcview|guvcview
simple-scan|Simple Scan|simple-scan
copyq|CopyQ|copyq
baobab|Baobab|baobab
filelight|Filelight|filelight
drawio|draw.io|drawio
dia|Dia|dia
gnucash|GnuCash|gnucash
homebank|HomeBank|homebank
'

# words that say nothing about the kind of app ("a good free app for ...")
_E_KIND_STOP=" a an the some any good best great free nice simple easy new open source opensource app apps application applications program programs software tool tools thing things something to for of that which can could i me my with on in linux computer pc laptop please lightweight light decent cool popular recommended alternative alternatives like replacement version kind type really very "

# _app_kind_norm PHRASE: the words that matter, in a fixed form and order, in
# _AKN ("a free app to edit videos" and "video editor" are both "edit video")
_app_kind_norm() {
  local -a w=() out=()
  local t i
  read -ra w <<< "${1,,}"
  for t in "${w[@]}"; do
    t="${t%%[?!,.]}"
    [[ -n "$t" && "$_E_KIND_STOP" != *" $t "* ]] || continue
    [[ ${#t} -gt 3 && "$t" == *s && "$t" != *ss ]] && t="${t%s}"
    case "$t" in
      *ing) (( ${#t} > 5 )) && t="${t%ing}" ;;
      *er|*or) (( ${#t} > 4 )) && t="${t%??}" ;;
    esac
    i=${#out[@]}
    while (( i > 0 )) && [[ "${out[i-1]}" > "$t" ]]; do out[i]="${out[i-1]}"; i=$((i - 1)); done
    out[i]="$t"
  done
  _AKN="${out[*]}"
  [[ -n "$_AKN" ]]
}

# _app_kind PHRASE: true if PHRASE is a kind of app. Sets _AK_APPS (what to
# install, comma separated), _AK_NOT (the app you named, if it isn't made for
# Linux) and _AK_WORDS (how many words matched)
_app_kind() {
  local want line keys k
  local -a ks ww
  _AK_APPS=""; _AK_NOT=""; _AK_WORDS=0
  _app_kind_norm "$1" || return 1
  want="$_AKN"
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    keys="${line%%|*}"
    IFS=',' read -ra ks <<< "$keys"
    for k in "${ks[@]}"; do
      _app_kind_norm "${k#!}" || continue
      [[ "$_AKN" == "$want" ]] || continue
      _AK_APPS="${line#*|}"
      [[ "$k" == '!'* ]] && _AK_NOT="${k#!}"
      read -ra ww <<< "$want"; _AK_WORDS=${#ww[@]}
      return 0
    done
  done <<< "$E_APP_KINDS"
  return 1
}

# _app_info NAME: the app's row in E_APPS (name|display|programs|t), or a row
# made up from the name
_app_info() {
  local line
  while IFS= read -r line; do
    [[ "${line%%|*}" == "$1" ]] && { printf '%s' "$line"; return 0; }
  done <<< "$E_APPS"
  printf '%s|%s|%s' "$1" "$1" "$1"
}

# _app_have NAME: true, with the program to start it in _AH_RUN, if you have it
# (its program is on your PATH, or it came from Flathub)
_app_have() {
  local row progs p id line
  row=$(_app_info "$1")
  IFS='|' read -r _ _ progs _ <<< "$row"
  _AH_RUN=""
  for p in $progs; do
    command -v -- "$p" &>/dev/null && { _AH_RUN="$p"; return 0; }
  done
  # from Flathub: the ID from e's package table, where it has one
  while IFS= read -r line; do
    [[ -n "$line" && ",${line%%|*}," == *",$1,"* ]] || continue
    id="${line##*|}"
    [[ "$id" != - && ( -d "$HOME/.local/share/flatpak/app/$id" || -d "/var/lib/flatpak/app/$id" ) ]] && { _AH_RUN=""; return 0; }
    break
  done <<< "${E_PKG_TABLE:-}"
  return 1
}

# _app_kind_offer PHRASE [MODE]: if PHRASE is a kind of app, offer the apps
# and go on with the one you pick (e install, or e open if you have it). After
# a word like "get" or "need", one word for a kind ("get my email") counts only
# with "app" or "program" (MODE strict), or also after "a" (MODE late)
_app_kind_offer() {
  local phrase="${1,,}" mode="${2:-}" a row disp progs term i n sel
  local -a apps=() labels=() cmds=() names=() rest=() rlab=() rcmd=() rnam=()
  _app_kind "$phrase" || return 1
  [[ "$mode" == words ]] && (( _AK_WORDS == 1 )) && return 1
  if [[ -n "$mode" ]] && (( _AK_WORDS == 1 )); then
    if ! [[ " $phrase " =~ \ (app|apps|application|program|software|tool|something|client)\  ]]; then
      [[ "$mode" == late && "$phrase" =~ ^(a|an|some|any)[[:space:]] ]] || return 1
    fi
  fi
  IFS=',' read -ra apps <<< "$_AK_APPS"
  # the ones you have come first, and open instead of installing
  for a in "${apps[@]}"; do
    row=$(_app_info "$a"); IFS='|' read -r _ disp progs term <<< "$row"
    if _app_have "$a"; then
      labels+=("$(_t '%s (installed)' "$disp")"); names+=("$disp")
      if [[ "$term" == t ]]; then cmds+=("e ${_AH_RUN:-$a}"); else cmds+=("e open ${_AH_RUN:-$disp}"); fi
    else
      rlab+=("$disp"); rnam+=("$disp"); rcmd+=("e install $a")
    fi
  done
  labels+=("${rlab[@]}"); cmds+=("${rcmd[@]}"); names+=("${rnam[@]}")
  n=${#cmds[@]}
  if [[ -n "$_AK_NOT" ]]; then
    if (( n == 1 )); then echo -e "  ${CY:-}$(_t "%s isn't made for Linux. %s does the same job." "$_AK_NOT" "${names[0]}")${C0:-}"
    else echo -e "  ${CY:-}$(_t "%s isn't made for Linux. These do the same job:" "$_AK_NOT")${C0:-}"; fi
  fi
  if [[ "${DRY_RUN:-false}" == true ]]; then
    [[ -z "$_AK_NOT" ]] && (( n > 1 )) && echo -e "  ${CL:-}$(_t 'A few apps fit:')${C0:-}"
    for (( i = 0; i < n; i++ )); do
      printf "   ${CG:-}→${C0:-} ${CB:-}%s${C0:-}\n     ${CD:-}%s${C0:-}\n" "${cmds[i]}" "${labels[i]}"
    done
    echo -e "\n  ${CD:-}$(_t 'Dry run: nothing was changed.')${C0:-}"
    exit 0
  fi
  sel=1
  if (( n > 1 )); then
    sel=$(helper_box "e: $(_t 'install')" "$(_t 'Which one?')" "${labels[@]}")
    (( sel > 0 )) || exit 0
  fi
  read -ra rest <<< "${cmds[sel-1]#e }"
  exec bash "$SELF" "${rest[@]}"
}

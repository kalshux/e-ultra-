#!/usr/bin/env bash
# Checks what command e picks for a request, without running anything.
# Usage: tests/run.sh
set -u
# run without a terminal, so no question can sit waiting for an answer
if [[ -z "${E_TESTS_NOTTY:-}" ]] && setsid -w true 2>/dev/null; then
  E_TESTS_NOTTY=1 exec setsid -w bash "$0" "$@"
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
E="$ROOT/e"
pass=0 fail=0

SANDBOX=$(mktemp -d)
trap 'rm -rf "$SANDBOX"; kill "$SLEEPER" 2>/dev/null' EXIT
export HOME="$SANDBOX/home" XDG_CONFIG_HOME="$SANDBOX/home/.config" XDG_CACHE_HOME="$SANDBOX/cache" XDG_DATA_HOME="$SANDBOX/data"
export E_PKG_MGR=apt E_SVC_MGR=systemd E_OPEN_CMD=xdg-open
export E_KNOWN_SERVICES="nginx bluetooth NetworkManager cups sshd"
# a stand-in apt-cache that knows every package, so install tests don't depend on this machine
mkdir -p "$SANDBOX/bin"
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/bin/apt-cache"; chmod +x "$SANDBOX/bin/apt-cache"
# a stand-in sudo, so e picks the same on every machine (with sudo, doas, run0
# or none), and nothing in the tests runs as root through it
printf '#!/bin/sh\nwhile [ "${1#-}" != "$1" ]; do shift; done\nexec "$@"\n' > "$SANDBOX/bin/sudo"; chmod +x "$SANDBOX/bin/sudo"
export PATH="$SANDBOX/bin:$PATH"
# apt's lists, as if it had just fetched them (e fetches them first when they're a day old)
export E_PKG_LISTS="$SANDBOX/apt-lists"
mkdir -p "$E_PKG_LISTS/partial"; : > "$E_PKG_LISTS/archive.ubuntu.com_ubuntu_dists_noble_main_binary-amd64_Packages"
mkdir -p "$HOME"/{Downloads,Documents,Pictures}
touch "$HOME/Downloads/Report.PDF" "$HOME/Documents/notes.txt" "$HOME/Downloads/backup.tar.gz"
touch -d "40 days ago" "$HOME/Downloads/old.log"
cd "$HOME" || exit 1

sleep 300 &
SLEEPER=$!

# dry runs only show a command: stand-ins for tools a minimal system lacks keep
# them the same everywhere (the tests near the end cover the missing-tool case)
FAKE="$SANDBOX/faketools"; mkdir -p "$FAKE"
for t in ps free lscpu ss ip who uptime; do
  command -v "$t" >/dev/null || { printf '#!/bin/sh\nexit 0\n' > "$FAKE/$t"; chmod +x "$FAKE/$t"; }
done
picked() {
  PATH="$PATH:$FAKE" bash "$E" -n "$@" </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -m1 '→' | sed 's/^ *→ //; s/sudo //g'
}

said() {
  PATH="$PATH:$FAKE" bash "$E" -n "$@" </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
}

run() { bash "$E" "$@" </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
says() {
  local want="$1"; shift
  local got; got=$(run "$@")
  if [[ "$got" == *"$want"* ]]; then pass=$((pass+1))
  else fail=$((fail+1)); printf 'FAIL  e %s\n      want: *%s*\n      got: %s\n' "$*" "$want" "$got"; fi
}
check() {
  if eval "$1"; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL  %s\n' "$2"; fi
}
# two files with the same bytes (cksum is in coreutils; cmp needs diffutils,
# which minimal systems don't have)
same() { [[ -f "$1" && -f "$2" && "$(cksum < "$1")" == "$(cksum < "$2")" ]]; }
# a PATH with every program here but the ones named
without() {
  local d="$SANDBOX/without-${*// /-}" p
  if [[ ! -d "$d" ]]; then
    mkdir -p "$d"
    (IFS=:; for p in $PATH; do [[ -d "$p" ]] && ln -s "$p"/* "$d"/ 2>/dev/null; done; true)
    for p in "$@"; do rm -f "$d/$p"; done
  fi
  printf '%s' "$d"
}

expect() {
  local want="$1"; shift
  local got; got=$(picked "$@")
  if [[ "$got" == *"$want"* ]]; then
    pass=$((pass+1))
  else
    fail=$((fail+1))
    printf 'FAIL  e %s\n      want: *%s*\n      got:  %s\n' "$*" "$want" "$got"
  fi
}

expect_not() {
  local bad="$1"; shift
  local got; got=$(said "$@")
  if [[ "$got" == *"$bad"* ]]; then
    fail=$((fail+1))
    printf 'FAIL  e %s\n      must not contain: %s\n      got: %s\n' "$*" "$bad" "$got"
  else
    pass=$((pass+1))
  fi
}

expect_says() {
  local want="$1"; shift
  local got; got=$(said "$@")
  if [[ "$got" == *"$want"* ]]; then
    pass=$((pass+1))
  else
    fail=$((fail+1))
    printf 'FAIL  e %s\n      want message: *%s*\n      got: %s\n' "$*" "$want" "$got"
  fi
}

# system info
expect "free -h"                   mem
expect "uname -r"                  "what's my kernel"
expect "uname -r"                  "what is my distro"
expect "uname -r"                  "kernel version"
expect "--sort=-%mem"              "what's eating my ram"
expect "--sort=-%mem"              "what’s eating my memory?"
expect "--sort=-%cpu"              "why is my computer so slow"
expect "df -h -x tmpfs"            "how much space do i have"
expect "df -h -x tmpfs"            disk
expect "du -sh"                    "what's using space in downloads"
expect "uname, free, df"           about this computer
expect "power_supply/BAT"          battery
expect "ping 1.1.1.1"              am i online
expect "ip addr show" "what's my ip"
expect "ifconfig.me"               "what's my public ip"
expect "os-release"                "which linux is this"
expect "thermal"                   "is my cpu too hot"
expect "nmcli device wifi list"    "show wifi networks"
expect "command -v git"            is git installed

# finding files
if command -v find >/dev/null; then
expect "find . -type f"            "find pdf files"
expect "\"*.pdf\""                 "find pdfs"
expect "$HOME/Downloads"           "find pdf files bigger than 5mb in downloads"
expect "-size +5M"                 "find pdf files bigger than 5mb in downloads"
expect "-mtime -7"                 "find photos from this week"
expect_not "find this"             "find photos from this week"
expect "-iname \\*invoice\\*"      "find files named invoice"
expect "-iname \\*vlc\\*"          "search for vlc"
expect "-iname \"*.conf\""         "find *.conf files"
expect "sort -rh"                  "find the biggest videos in downloads"
else
says "needs find"                   "find pdf files"
fi

# deleting
expect "$HOME/Documents/notes.txt" "delete notes.txt in documents"
expect "Documents/notes.txt"       "delete ~/Documents/notes.txt"
if command -v find >/dev/null; then
expect "-mtime +30"                "delete log files older than 30 days in downloads"
expect_says "Nothing matches"      "delete log files older than 90 days in downloads"
fi
expect_not "-delete"               "delete notes.txt in documents"
# one file whose name starts with a dot, or is followed by "file", is just that file
touch "$HOME/Documents/.bashrc" "$HOME/Documents/old.bak"
expect "Documents/.bashrc"         "delete the file .bashrc in documents"
expect_not "-delete"               "delete the file .bashrc in documents"
expect "Documents/old.bak"         "delete the old.bak file in documents"
expect "Documents/.bashrc"         "delete the .bashrc file in documents"
rm -f "$HOME/Documents/.bashrc" "$HOME/Documents/old.bak"
expect_says "refusing"             "delete /"
expect_says "refusing"             "delete ~"
expect_says "not bulk-deleting"    "delete log files older than 1 day in /"
expect_says "no file or folder"    "delete missing-file.txt"
expect "apt-get remove -y vlc"     "remove vlc"

# move, copy, folders, archives
expect "mv -iv $HOME/Downloads/Report.PDF $HOME/Documents" "move downloads/Report.PDF to documents"
expect "cp -riv"                   "copy Documents/notes.txt to Downloads"
expect_says "no file or folder"    "move nope.txt to documents"
expect "mkdir -pv"                 "make a folder called projects"
expect "tar -xvf"                  "extract Downloads/backup.tar.gz"

# packages
expect "apt-get install -y vlc"        install vlc
expect "apt-get install -y vlc gimp"   "install vlc and gimp"
expect "apt-get update && "            update everything
expect "apt-get update && "            "update my system"
expect "&& reboot"                     "update and restart"
expect "&& poweroff"                   "update and shut down"
expect "&& poweroff"                   "update my computer then turn off"
expect_says "then turns the computer off" "update and shut down"
says "Run it?"                          update and shut down
expect "apt-cache search vlc"          "search package vlc"
expect "apt-get remove -y vlc && "     reinstall vlc
expect_says "doesn't look like"        "install vs;code"
expect_not "apt-get"                   "my laptop needs an update soon"

# services
expect "systemctl restart nginx"       restart nginx
expect "systemctl restart bluetooth"   "restart bluetooth"
expect "systemctl restart NetworkManager" "restart wifi"
expect "systemctl status nginx"        "nginx status"
expect "systemctl enable cups"         "enable printer"
expect "pipewire"                      "restart sound"
expect_says "no service or running"    "restart nosuchthing"
expect_not "reboot"                    "restart nosuchthing"

# closing programs
if command -v pkill >/dev/null; then
expect "pkill -x sleep"                close sleep
expect "pkill -x sleep"                "stop sleep"
expect "pkill -9 -x sleep"             "force quit sleep"
expect_says "Nothing called"           close notrunning123
else
expect_says "needs pkill"              close sleep
fi
expect_not "pkill"                     "send an email"
expect_not "pkill"                     "append to file"

# power
expect "reboot"                        restart
expect "reboot"                        "restart the computer"
expect "poweroff"                      "shut down"
expect "shutdown +10"                  "shut down in 10 minutes"
expect "shutdown -r +120"              "restart in 2 hours"
expect "shutdown -c"                   "cancel shutdown"
expect_not "reboot"                    "restart nginx"

# opening things
expect "xdg-open $HOME/Downloads/Report.PDF" "open downloads/Report.PDF"
expect "xdg-open https://example.com"  "open https://example.com"
expect_says "No app, file or command"  "open zzqx-nothing"
expect "xdg-open $HOME/Downloads >"    "open my downloads folder"
expect "xdg-open $HOME/Downloads >"    "open the downloads folder"
expect_says "called zzqx-nothing."     "open the zzqx-nothing app"

# fallbacks never run anything dangerous on their own
expect_says "not sure what you mean"   "purple elephant"
expect_not "reboot"                    "machine learning stuff"

# settings: e ultra
if command -v setsid >/dev/null; then
  got=$(printf '1\n' | setsid bash "$E" 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
  check '[[ "$got" == *"Shows a summary of this computer."* ]]' "menu works without a controlling terminal"
fi

says "Simplify level"                  ultra show
says "simplify takes 0, 1 or 2"        ultra set simplify 9
says "unknown setting"                 ultra set colour pink
says "1 simple"                        ultra set simplify 1
expect "top 4 programs by memory"      "what's eating my ram"
expect "top 4 programs by CPU"         "why is my computer so slow"
command -v find >/dev/null && expect "| head -10" "find pdf files"
expect "one line per disk"             "how much space do i have"
says " MB"                             "what's eating my ram"
says "2 simplest"                      ultra set simplify 2
expect "Lists the programs using the most memory." "what's eating my ram"
expect_not "ps -eo"                    "what's eating my ram"
says "0 full"                          ultra set simplify 0
expect "--sort=-%mem"                  "what's eating my ram"
says "off"                             ultra set explain off
expect_not "Lists the programs"        "what's eating my ram"
run ultra set explain on >/dev/null

run ultra set trash off >/dev/null
touch "$HOME/junk1.txt"
says "Cancelled"                       delete junk1.txt
check '[[ -e "$HOME/junk1.txt" ]]'     "delete asks by default and keeps the file on no"
says "off"                             ultra set confirm_delete off
run delete junk1.txt >/dev/null
check '[[ ! -e "$HOME/junk1.txt" ]]'   "confirm_delete off deletes without asking"
run ultra set confirm_delete on >/dev/null

run make a folder called nofuss >/dev/null
check '[[ -d "$HOME/nofuss" ]]'        "move/copy/mkdir don't ask by default"
says "on"                              ultra set confirm_files on
says "Cancelled"                       make a folder called fussy
check '[[ ! -d "$HOME/fussy" ]]'       "confirm_files on asks before mkdir"
says "reset"                           ultra reset
check '[[ ! -e "$HOME/.config/e-ultra/config" ]]' "e ultra reset removes the config"

# everyday phrasings
if command -v find >/dev/null; then
expect "sort -rh"                          "show big files"
expect "Downloads"                         "show my biggest files in downloads"
fi
expect "du -sh"                            "what's taking up space"
expect "free -h"                           "how much ram do i have"
expect "date "                             "what time is it"
expect "pwd"                               "where am i"
expect "ls -lh"                            "what's in this folder"
expect "ls -lh $HOME/Downloads"            "what's in downloads"
expect "ls -lAh"                           "show hidden files"
expect "uptime"                            "how long has my pc been on"
expect "os-release"                        "what version of linux is this"
expect "who"                               "who is logged in"
expect "--sort=-%cpu"                      "what's running"
expect "--sort=-%cpu"                      "what's using my cpu"
expect "reboot"                            "restart my computer"
expect "Trash"                             "empty trash"
expect "apt-get clean"                     "clear cache"
expect "touch todo.txt"                    "make a new file called todo.txt"
expect "tail -n 20"                        "show me the last 20 lines of Documents/notes.txt"
expect "head -n 3"                         "first 3 lines of Documents/notes.txt"
expect_says "already exists"               "make a file called Documents/notes.txt"
# a name with an ending says "file" on its own
expect "touch todo.md"                     "create todo.md"
expect "touch index.html"                  "make index.html"
expect_says "already exists"               "create Documents/notes.txt"
check '[[ "$(picked make v1.2)" != touch* && "$(picked make a shortcut to Documents/notes.txt called n)" == "ln -s"* ]]' "make without a file name isn't a new file"
check '[[ "$(picked make documents)" != "ln -s"* && "$(picked make it 2.5x)" != "ln -s"* ]]' "make and a folder's name isn't a shortcut"
expect "ln -s Documents/notes.txt mylink"  "create a link to Documents/notes.txt called mylink"
expect_says "no file called"               "last 5 lines of nope.txt"
if command -v zip >/dev/null; then expect "zip -r" "zip my documents folder"
else expect "tar -czvf" "zip my documents folder"; fi
mkdir -p "$HOME/photos"
expect "photos."                           "compress photos"
check '[[ "$(picked compress photos)" != *Pictures* ]]' "a local folder wins over the ~/Pictures shortcut"
rmdir "$HOME/photos"
expect_not "git"                           "push my code"
if command -v git >/dev/null; then
  git init -q "$HOME/proj"
  ( cd "$HOME/proj" && [[ "$(picked push my code)" == "git push" ]] ) && pass=$((pass+1)) || { fail=$((fail+1)); echo "FAIL  push my code inside a repo"; }
  ( cd "$HOME/proj" && [[ "$(picked commit my changes as wip)" == *"git commit -m wip"* ]] ) && pass=$((pass+1)) || { fail=$((fail+1)); echo "FAIL  commit my changes inside a repo"; }
  ( cd "$HOME/proj" && [[ "$(picked pull latest)" == "git pull" ]] ) && pass=$((pass+1)) || { fail=$((fail+1)); echo "FAIL  pull latest inside a repo"; }
  rm -rf "$HOME/proj"
fi
mkdir -p "$XDG_DATA_HOME/Trash/files" "$XDG_DATA_HOME/Trash/info"
touch "$XDG_DATA_HOME/Trash/files/old.txt" "$XDG_DATA_HOME/Trash/files/.hidden"
echo y | bash "$E" empty trash >/dev/null 2>&1
check '[[ -z "$(ls -A "$XDG_DATA_HOME/Trash/files")" ]]' "empty trash removes everything, hidden files too"

# easter egg
says "e:"                         "do people love me"
says "e:"                         "does anyone love me?"
says "e:"                         "am i loved"
check '[[ $(for i in 1 2 3 4 5 6 7 8 9 10 11 12; do run do people love me; done | sort -u | wc -l) -gt 1 ]]' "love answers are random"
lang() { local got; got=$(run "$2"); for w in $3; do [[ "$got" == *"$w"* ]] && { pass=$((pass+1)); return; }; done; fail=$((fail+1)); printf 'FAIL  %s: e %s\n      got: %s\n' "$1" "$2" "$got"; }
lang spanish    "¿La gente me quiere?"            "sí no quizás"
lang french     "Les gens m'aiment ?"             "oui non peut-être"
lang portuguese "As pessoas me amam?"             "sim não talvez"
lang russian    "Меня любят люди?"                "да нет может"
lang chinese    "人们爱我吗？"                     "是的 不是 也许"
lang hindi      "क्या लोग मुझसे प्यार करते हैं?"    "हाँ नहीं शायद"
lang urdu       "کیا لوگ مجھ سے پیار کرتے ہیں؟"   "ہاں نہیں شاید"
lang arabic     "هل يحبني الناس؟"                 "نعم لا ربما"
lang bengali    "মানুষ কি আমাকে ভালোবাসে?"        "হ্যাঁ না হয়তো"
lang indonesian "Apakah orang-orang mencintaiku?" "ya tidak mungkin"
lang german     "Lieben mich die Leute?"          "ja nein vielleicht"
lang japanese   "みんな私のこと好き？"              "はい いいえ たぶん"
lang korean     "사람들이 나를 사랑할까?"          "네 아니요 아마도"

# ── other languages: the request is understood and the reply comes back in it ─
said_has() {
  local want="$1"; shift
  local got; got=$(said "$@")
  if [[ "$got" == *"$want"* ]]; then pass=$((pass+1))
  else fail=$((fail+1)); printf 'FAIL  e %s\n      want: *%s*\n      got: %s\n' "$*" "$want" "$got"; fi
}
expect "--sort=-%mem"   "qué está usando mi ram"
expect "-size +5M"      "busca pdf de más de 5mb"
expect "mv -iv"         "mueve Documents/notes.txt a descargas"
said_has "Muestra"      "cuánto espacio tengo"
expect "--sort=-%mem"   "qu'est-ce qui utilise ma ram"
expect "install -y vlc" "installe vlc"
expect "pwd"            "où suis-je"
said_has "Affiche"      "batterie"
expect "mv -iv"         "move Documents/notes.txt para downloads"
expect "command -v git" "o git está instalado"
said_has "Mostra"       "que horas são"
expect "--sort=-%mem"   "что занимает мою память"
expect "remove -y vlc"  "удали программу vlc"
expect "tail -n 20"     "последние 20 строк Documents/notes.txt"
said_has "Показывает"   "который час"
expect "--sort=-%mem"   "什么占用了我的内存"
expect "shutdown +10"   "10分钟后关机"
expect "tail -n 20"     "Documents/notes.txt最后20行"
said_has "显示"          "现在几点"
expect "-size +5M"      "5mb से बड़ी pdf ढूँढो"
expect "mv -iv"         "Documents/notes.txt को डाउनलोड्स में ले जाओ"
expect "mkdir -pv photos2" "photos2 नाम का फ़ोल्डर बनाओ"
said_has "दिखाता"        "कितने बजे हैं"
expect "command -v git" "کیا git انسٹال ہے"
expect "Downloads"      "ڈاؤن لوڈز میں کیا ہے"
said_has "سمجھتا"        "مدد"
expect "-size +5M"      "ابحث عن pdf أكبر من 5mb"
expect "shutdown +10"   "أطفئ الحاسوب بعد 10 دقائق"
said_has "يعرض"          "كم الساعة"
expect "--sort=-%mem"   "আমার র‍্যাম কে ব্যবহার করছে"
expect "shutdown +10"   "১০ মিনিট পরে কম্পিউটার বন্ধ করো"
expect "Downloads"      "ডাউনলোডসে কী আছে"
said_has "দেখায়"         "কটা বাজে"
expect "--sort=-%mem"   "내 램 누가 쓰고 있어"
expect "-size +5M"      "5mb보다 큰 pdf 찾아줘"
expect "install -y vlc" "vlc 설치해줘"
expect "remove -y vlc"  "vlc 제거해줘"
expect "mv -iv"         "Documents/notes.txt를 다운로드로 옮겨줘"
expect "command -v git" "git 설치되어 있어"
expect "shutdown +10"   "10분 후에 컴퓨터 꺼줘"
expect "tail -n 20"     "Documents/notes.txt 마지막 20줄 보여줘"
expect "Downloads"      "다운로드에 뭐가 있어"
expect "mkdir -pv photos2" "photos2라는 폴더 만들어줘"
said_has "보여 줍니다"   "몇 시야"
# English stays English, even with words other languages share
expect "mv -iv"         "move Documents/notes.txt to downloads"
said_has "Shows how full" "show disk space"
expect_not "Muestra"    "delete old.log"
expect "mkdir -pv test" "make a folder called test"
expect_not "ningún"     "rename test to final"
# a fixed language answers English requests in that language
run ultra set lang es >/dev/null
said_has "Muestra"      "show disk space"
says "Idioma"           ultra show
run ultra set lang auto >/dev/null
said_has "Shows how full" "show disk space"

# things found testing on NixOS
says "e:"                         "do you love me"
says "e:"                         "do u love me?"
expect_not "is a command"         "do the thing"
expect "-size -100M"              "pls find me a photo under 100mb"
expect "-size -100M"              "can you find photos under 100mb please"
expect "du -h"                    "find big files"
expect "-size +1G"                "find big files over 1gb"
expect "--sort=-%mem"             "qué me está comiendo la RAM"
expect "--sort=-%mem"             "o que está comendo minha ram"
expect "--sort=-%mem"             "qu'est-ce qui mange ma ram"
check '[[ "$(PATH="$(without nix nix-instantiate nix-channel)" bash -c "source $ROOT/lib/distro.sh; E_PKG_MGR=nix-env; _pkg install claude")" == "nix-env -f '"'<nixpkgs>'"' -iA claude-code" ]]' "nix-env install works on NixOS"
# nix profile add is what Nix calls nix profile install now; an older Nix only knows install
NXN="$SANDBOX/nix-new"; NXO="$SANDBOX/nix-old"; mkdir -p "$NXN" "$NXO"
printf '#!/bin/sh\nexit 0\n' > "$NXN/nix"
printf '#!/bin/sh\ncase "$*" in *"profile add"*) exit 1 ;; esac\nexit 0\n' > "$NXO/nix"; chmod +x "$NXN/nix" "$NXO/nix"
check '[[ "$(PATH="$NXN:$PATH" bash -c "source $ROOT/lib/distro.sh; E_PKG_MGR=nix; _pkg install \"vlc htop\"")" == "nix profile add nixpkgs#vlc nixpkgs#htop" ]]' "nix profile adds each package"
check '[[ "$(PATH="$NXO:$PATH" bash -c "source $ROOT/lib/distro.sh; E_PKG_MGR=nix; _pkg install vlc")" == "nix profile install nixpkgs#vlc" ]]' "an older Nix: nix profile install"
check '[[ "$(PATH="$NXN:$PATH" bash -c "source $ROOT/lib/distro.sh; E_PKG_MGR=nix; _pkg update")" == "nix profile upgrade --all" ]]' "nix profile: an update upgrades what it has"
check '[[ "$(printf "9/1\n2\n" | bash -c "source <(sed -n \"/^_tty_read()/,/^}/p;/^helper_box()/,/^}/p\" \"$E\"); _t(){ printf \"\$@\"; }; _pad(){ printf %s \"\$1\"; }; exec 3>/dev/null; helper_box t p a b c" 2>/dev/null)" == 2 ]]' "menu asks again after bad input"

# plugins: a script in ~/.config/e-ultra/plugins can claim a request
mkdir -p "$HOME/.config/e-ultra/plugins"
cat > "$HOME/.config/e-ultra/plugins/hello.sh" <<'PLUG'
e_plugin_hello() {
  [[ "$I" == "say hello" ]] || return 0
  CMD="echo hello from plugin"; INTENT=plugin-hello; E_PLUGIN_WHY="Says hello."
}
e_plugin_shown() {
  [[ "$I" == "say hi" ]] || return 0
  CMD="_hi_func"; X_SHOW="echo hi"; INTENT=plugin-hi; E_PLUGIN_WHY="Says hi."
}
PLUG
expect "echo hello from plugin"   "say hello"
expect_says "Says hello."         "say hello"
check '[[ "$(picked say hi)" == "echo hi" ]]' "a plugin can set the command line e shows"
expect "df -h"                    "show disk space"
# "e os" is a name: the "e" in it isn't Portuguese for "and"
cat > "$HOME/.config/e-ultra/plugins/eos.sh" <<'PLUG'
e_plugin_eos() {
  [[ "$I" == "install e os" ]] || return 0
  CMD="echo eos installer"; INTENT=plugin-eos; E_PLUGIN_WHY="Starts it."
}
PLUG
expect "echo eos installer"       "install e os"
expect_not "Não"                  "install e os"
rm -f "$HOME/.config/e-ultra/plugins/hello.sh" "$HOME/.config/e-ultra/plugins/eos.sh"
expect_not "hello from plugin"    "say hello"

# safe config edits: back up, change, check, and put it back if it's broken
CFG_T="$SANDBOX/cfg"; mkdir -p "$CFG_T"
cfg() { ( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$ROOT/lib/configs.sh"; "$@" ) 2>&1; }
# a shell file, since bash -n can always check it (JSON needs python3 or jq)
printf 'a=1\n' > "$CFG_T/s.sh"; printf 'a=2\n' > "$CFG_T/new.sh"; printf 'if then\n' > "$CFG_T/bad.sh"
check '[[ "$(cfg _cfg_write "$CFG_T/s.sh" "$CFG_T/new.sh"; echo "rc=$?")" == *"rc=0"* ]]' "config write keeps a good change"
check 'grep -qx "a=2" "$CFG_T/s.sh"' "the good change is in the file"
check '[[ $(wc -l < "$XDG_DATA_HOME/e-ultra/backups/index") -eq 1 ]]' "the backup is listed"
check '[[ "$(cfg _cfg_write "$CFG_T/s.sh" "$CFG_T/bad.sh"; echo "rc=$?")" == *"put it back"*"rc=1"* ]]' "a breaking change is refused"
check 'grep -qx "a=2" "$CFG_T/s.sh"' "the broken change was put back"
check '[[ $(wc -l < "$XDG_DATA_HOME/e-ultra/backups/index") -eq 1 ]]' "a refused change leaves no backup entry"
check 'cfg _cfg_restore_last "$CFG_T/s.sh" >/dev/null; grep -qx "a=1" "$CFG_T/s.sh"' "undo puts back the earlier version"
check '[[ "$(cfg _cfg_restore_last; echo "rc=$?")" == *"rc=1"* ]]' "undo with no backups left says so"
mkdir -p "$SANDBOX/minbin"; for t in cp mv cat mkdir date dirname tee rm chmod; do ln -sf "$(command -v $t)" "$SANDBOX/minbin/$t"; done
printf '{ a = 1; }\n' > "$CFG_T/c.nix"; printf '{ a = 2; }\n' > "$CFG_T/c2.nix"
check '[[ "$(PATH="$SANDBOX/minbin" cfg _cfg_write "$CFG_T/c.nix" "$CFG_T/c2.nix"; echo "rc=$?")" == *"t check"*"rc=0"* ]]' "a change e can't check says so and keeps a backup"
check '[[ "$(cfg _cfg_path pacman)" == /etc/pacman.conf ]]' "config files by name"
check '[[ "$(cfg _cfg_path sway)" == "$HOME/.config/sway/config" ]]' "user config files by name"
check '! cfg _cfg_path nope >/dev/null' "unknown config name"
# apt's list of where packages come from: wherever this system keeps it
AE="$SANDBOX/aptetc"; mkdir -p "$AE/d1/sources.list.d" "$AE/d2/sources.list.d" "$AE/d3/sources.list.d" "$AE/d4"
printf '# moved to sources.list.d\n' > "$AE/d1/sources.list"; printf 'Types: deb\n' > "$AE/d1/sources.list.d/debian.sources"
printf '# see sources.list.d\n' > "$AE/d2/sources.list"; printf 'Types: deb\n' > "$AE/d2/sources.list.d/system.sources"; printf 'Types: deb\n' > "$AE/d2/sources.list.d/zz-other.sources"
printf 'deb http://deb.debian.org/debian bookworm main\n' > "$AE/d3/sources.list"; printf 'deb http://example.com x main\n' > "$AE/d3/sources.list.d/extra.list"
check '[[ "$(E_APT_ETC=$AE/d1 cfg _cfg_path apt)" == "$AE/d1/sources.list.d/debian.sources" ]]' "apt config: debian 13 keeps it in debian.sources"
check '[[ "$(E_APT_ETC=$AE/d2 cfg _cfg_path apt)" == "$AE/d2/sources.list.d/system.sources" ]]' "apt config: another name (pop!_os, mint): the first in sources.list.d"
check '[[ "$(E_APT_ETC=$AE/d3 cfg _cfg_path apt)" == "$AE/d3/sources.list" ]]' "apt config: debian 12 keeps it in sources.list"
check '[[ "$(E_APT_ETC=$AE/d4 cfg _cfg_path apt)" == "$AE/d4/sources.list" ]]' "apt config: nothing there yet: sources.list"

# config commands: edit, set, undo, by name or path
expect " ~/.config/sway/config"              "edit sway config"
expect " ~/.config/sway/config"              "edit the config for sway"
expect "_cfg_set /etc/pacman.conf ParallelDownloads 10"   "set ParallelDownloads to 10 in pacman config"
expect "_cfg_set /etc/pacman.conf ParallelDownloads 10"   "set ParallelDownloads = 10 in the pacman config"
expect "_cfg_restore_last"                                "undo last config change"
expect "_cfg_restore_last /etc/fstab"                     "restore fstab config"
expect_says "doesn't know where"                          "edit flurb config"
printf '[options]\n#ParallelDownloads = 5\n#Color\nHoldPkg = pacman glibc\n' > "$CFG_T/pacman.conf"
cfg _cfg_set "$CFG_T/pacman.conf" ParallelDownloads 10 >/dev/null
check 'grep -qx "ParallelDownloads = 10" "$CFG_T/pacman.conf"' "set uncomments and changes a key"
check 'grep -qx "#Color" "$CFG_T/pacman.conf" && grep -qx "HoldPkg = pacman glibc" "$CFG_T/pacman.conf"' "set leaves other lines alone"
cfg _cfg_set "$CFG_T/pacman.conf" Color yes >/dev/null
check 'grep -qx "Color" "$CFG_T/pacman.conf"' "set turns on a bare flag"
check '[[ "$(cfg _cfg_set "$CFG_T/pacman.conf" NoSuchKey 1; echo "rc=$?")" == *"rc=1"* ]] && ! grep -q NoSuchKey "$CFG_T/pacman.conf"' "set won't guess which section a new key goes in"
printf 'FOO=1\n' > "$CFG_T/env"
cfg _cfg_set "$CFG_T/env" BAR "a b" >/dev/null
check 'grep -qx "BAR=\"a b\"" "$CFG_T/env"' "set adds a new key in the file's own style"
cfg _cfg_set "$CFG_T/env" FOO 2 >/dev/null
check 'grep -qx "FOO=2" "$CFG_T/env"' "key=value keeps no spaces"
# what changed is shown, with diff or (on a minimal system) without it
check '[[ "$(cfg _cfg_set "$CFG_T/env" FOO 3)" == *"-FOO=2"*"+FOO=3"* ]]' "set shows the line it changed"
check '[[ "$(PATH="$(without diff)" cfg _cfg_set "$CFG_T/env" FOO 2)" == *"-FOO=3"*"+FOO=2"* && "$(PATH="$(without diff)" cfg _cfg_set "$CFG_T/env" FOO 2)" != *"diff: command not found"* ]]' "and without diff, too"
cp "$CFG_T/env" "$CFG_T/env.before"; ls "$XDG_DATA_HOME/e-ultra/backups" > "$CFG_T/bk.before"
said "set FOO to 9 in $CFG_T/env config" >/dev/null
check 'same "$CFG_T/env" "$CFG_T/env.before" && [[ "$(ls "$XDG_DATA_HOME/e-ultra/backups")" == "$(cat "$CFG_T/bk.before")" ]]' "dry run changes no file and no backups"

# installs find the right name first ("f droid" is one app, not two packages)
mkdir -p "$SANDBOX/pacbin"
cat > "$SANDBOX/pacbin/pacman" <<'STUB'
#!/bin/bash
case "$1" in
  -Si) shift; for p in "$@"; do case "$p" in vlc|gimp|obs-studio|fdroidcl) ;; *) exit 1 ;; esac; done ;;
  -Sl) echo "extra vlc 3.0" ;;
  -Ss) printf 'extra/vlc 3.0-1\n    media player\nextra/vlc-plugins-all 3.0-1\n    every plugin\n' ;;
esac
STUB
chmod +x "$SANDBOX/pacbin/pacman"
pk() { PATH="$SANDBOX/pacbin:$PATH" E_PKG_MGR=pacman "$@"; }
pk expect "pacman -S --needed --noconfirm vlc gimp"   "install vlc gimp"
pk expect "pacman -S --needed --noconfirm obs-studio" "install obs studio"
pk expect "pacman -S --needed --noconfirm fdroidcl"   "install fdroid cl"
pk expect "_e_android_app fdroid"                     "install f droid"
pk expect "_e_android_app fdroid"                     "install the fdroid app"
pk expect_says "Can't find zzqx"                      "install zzqx"
pk expect_says "vlc-plugins-all"                      "install vl"
pk expect "-S --needed google-chrome"            "install chrome"
E_PKG_MGR=apt expect "flatpak install --user flathub com.spotify.Client" "install spotify"
E_PKG_MGR=brew expect "brew install zzqx"             "install zzqx"

# Arch updates the signing keys first: a system left alone for months can't
# check packages from packagers who joined since, and the whole update stops
mkdir -p "$SANDBOX/keybin"
cat > "$SANDBOX/keybin/pacman" <<'STUB'
#!/bin/bash
echo "pacman $*" >> "$KEY_LOG"
case "$1" in
  -Qqn) printf 'archlinux-keyring\nbash\nmanjaro-keyring\n' ;;
  -Sy)  [[ -z "$KEY_NONET" ]] ;;
esac
STUB
chmod +x "$SANDBOX/keybin/pacman"
export KEY_LOG="$SANDBOX/key.log" KEY_NONET=""
kp() { PATH="$SANDBOX/keybin:$PATH" E_PKG_MGR=pacman "$@"; }
kp expect "pacman -Sy --needed --noconfirm archlinux-keyring manjaro-keyring && pacman -Su --noconfirm" update my system
kp expect "pacman -Su --noconfirm && reboot"          update and restart
pk expect "pacman -Syu --noconfirm"                   update my system
kpu() { kp bash -c '_e_sudo() { "$@"; }; source "$1"; _e_pacman_update' _ "$ROOT/lib/distro.sh"; }
rm -f "$KEY_LOG"; kpu >/dev/null 2>&1
check '[[ "$(tr "\n" "|" < "$KEY_LOG")" == "pacman -Qqn|pacman -Sy --needed --noconfirm archlinux-keyring manjaro-keyring|pacman -Su --noconfirm|" ]]' "Arch update: signing keys first, then the rest"
rm -f "$KEY_LOG"
check '! KEY_NONET=1 kpu >/dev/null 2>&1' "Arch update fails when the package lists can't be fetched"
check '[[ "$(tr "\n" "|" < "$KEY_LOG")" == "pacman -Qqn|pacman -Sy --needed --noconfirm archlinux-keyring manjaro-keyring|" ]]' "and stops there"

# NixOS: install by editing configuration.nix, and leave files e can't understand alone
nx() { ( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$ROOT/lib/configs.sh"; source "$ROOT/lib/nixos.sh"; "$@" ) 2>&1; }
NXT="$SANDBOX/nixos"; mkdir -p "$NXT"; cp "$ROOT"/tests/nixos/*.nix "$NXT/"
nx _nixos_add_pkgs "$NXT/stock.nix" vlc >/dev/null
check 'grep -qx "  environment.systemPackages = with pkgs; \[" "$NXT/stock.nix" && grep -qx "    vlc" "$NXT/stock.nix" && grep -q "^  # environment.systemPackages" "$NXT/stock.nix"' "stock config gets a real package list"
nx _nixos_add_pkgs "$NXT/active.nix" vlc >/dev/null; nx _nixos_add_pkgs "$NXT/active.nix" vlc >/dev/null
check '[[ $(grep -cx "    vlc" "$NXT/active.nix") -eq 1 ]] && (( $(grep -n "^    vlc$" "$NXT/active.nix" | cut -d: -f1) < $(grep -n "^  \];" "$NXT/active.nix" | cut -d: -f1) ))' "a package is added once, inside the list"
nx _nixos_add_pkgs "$NXT/oneline.nix" vlc >/dev/null
check 'grep -q "\[ vim git vlc \];" "$NXT/oneline.nix"' "one-line package list"
nx _nixos_add_pkgs "$NXT/nowith.nix" vlc >/dev/null
check 'grep -qx "    pkgs.vlc" "$NXT/nowith.nix"' "a list without with pkgs gets pkgs.vlc"
nx _nixos_add_pkgs "$NXT/nolist.nix" vlc >/dev/null
check 'grep -q "environment.systemPackages = with pkgs; \[" "$NXT/nolist.nix" && grep -qx "    vlc" "$NXT/nolist.nix"' "a config with no list gets one"
check '! same "$NXT/active.nix" "$ROOT/tests/nixos/active.nix" && nx _nixos_remove_pkgs "$NXT/active.nix" vlc >/dev/null && same "$NXT/active.nix" "$ROOT/tests/nixos/active.nix"' "removing puts the file back the way it was"
nx _nixos_set "$NXT/nolist.nix" services.flatpak.enable true >/dev/null
check 'grep -qx "  services.flatpak.enable = true;" "$NXT/nolist.nix"' "set adds an option"
nx _nixos_set "$NXT/nolist.nix" services.flatpak.enable false >/dev/null
check '[[ $(grep -c "services.flatpak.enable" "$NXT/nolist.nix") -eq 1 ]] && grep -q "services.flatpak.enable = false;" "$NXT/nolist.nix"' "set replaces an existing option"
printf '{ pkgs, ... }:\n  networking.hostName = "x";\n' > "$NXT/broken.nix"; cp "$NXT/broken.nix" "$NXT/broken.orig"
check '[[ "$(nx _nixos_add_pkgs "$NXT/broken.nix" vlc; echo "rc=$?")" == *"left it alone"*"rc=1" ]] && same "$NXT/broken.nix" "$NXT/broken.orig"' "a file e can't understand is left alone"
if command -v nix-instantiate >/dev/null; then
  for f in stock active oneline nowith nolist; do check "nix-instantiate --parse $NXT/$f.nix >/dev/null 2>&1" "valid nix after edits: $f"; done
fi
# a failed rebuild puts configuration.nix back; a good one keeps the change
mkdir -p "$SANDBOX/nixbin"
printf '#!/bin/sh\nexec "$@"\n' > "$SANDBOX/nixbin/sudo"
printf '#!/bin/sh\n[ "$REBUILD_OK" = 1 ]\n' > "$SANDBOX/nixbin/nixos-rebuild"
chmod +x "$SANDBOX/nixbin/sudo" "$SANDBOX/nixbin/nixos-rebuild"
cp "$ROOT/tests/nixos/active.nix" "$NXT/live.nix"
check '[[ "$(PATH="$SANDBOX/nixbin:$PATH" E_NIXOS_CONFIG="$NXT/live.nix" REBUILD_OK=0 nx _nixos_install vlc)" == *"rebuild failed"* ]] && same "$NXT/live.nix" "$ROOT/tests/nixos/active.nix"' "a failed rebuild puts configuration.nix back"
PATH="$SANDBOX/nixbin:$PATH" E_NIXOS_CONFIG="$NXT/live.nix" REBUILD_OK=1 nx _nixos_install vlc >/dev/null
check 'grep -qx "    vlc" "$NXT/live.nix"' "a good rebuild keeps the new app"
check '[[ "$(PATH="$SANDBOX/nixbin:$PATH" E_NIXOS_CONFIG="$NXT/live.nix" nx _nixos_install vlc)" == *"already in configuration.nix"* ]]' "installing twice says it's already there"
check '[[ "$(PATH="$SANDBOX/nixbin:$PATH" E_NIXOS_CONFIG="$NXT/live.nix" nx _nixos_remove gimp)" == *"nix-env -e gimp"* ]]' "removing an app that isn't in the file points at nix-env"
# config files compare without cmp (minimal systems don't have diffutils)
mkdir -p "$SANDBOX/nocmp"; ln -sf "$(command -v sha256sum)" "$SANDBOX/nocmp/sha256sum"
printf 'a\n' > "$SANDBOX/same1"; printf 'a\n' > "$SANDBOX/same2"; printf 'b\n' > "$SANDBOX/diff1"
check 'PATH="$SANDBOX/nocmp" nx _cfg_same "$SANDBOX/same1" "$SANDBOX/same2" && ! PATH="$SANDBOX/nocmp" nx _cfg_same "$SANDBOX/same1" "$SANDBOX/diff1"' "config files compare without cmp"
check 'nx _cfg_same "$SANDBOX/same1" "$SANDBOX/same2" && ! nx _cfg_same "$SANDBOX/same1" "$SANDBOX/diff1" && ! nx _cfg_same "$SANDBOX/same1" "$SANDBOX/missing"' "config files compare with cmp"
touch "$SANDBOX/NIXOS"
# a Nix that finds nixpkgs (a channel, or NIX_PATH), whatever this machine has
mkdir -p "$SANDBOX/nixfound"; printf '#!/bin/sh\n[ "$1" = --find-file ] && { echo /nix/store/nixpkgs; exit 0; }\nexit 1\n' > "$SANDBOX/nixfound/nix-instantiate"; chmod +x "$SANDBOX/nixfound/nix-instantiate"
E_NIXOS_MARK="$SANDBOX/NIXOS" E_PKG_MGR=nix-env expect "add vlc to /etc/nixos/configuration.nix, then nixos-rebuild switch" "install vlc"
E_NIXOS_MARK="$SANDBOX/NIXOS" E_PKG_MGR=nix-env expect "remove vlc from /etc/nixos/configuration.nix, then nixos-rebuild switch" "remove vlc"
PATH="$SANDBOX/nixfound:$PATH" E_PKG_MGR=nix-env expect "nix-env -f '<nixpkgs>' -iA vlc" "install vlc"
E_NIXOS_MARK="$SANDBOX/NIXOS" E_PKG_MGR=nix-env expect "nixos-rebuild switch --upgrade" "update my system"
check '[[ "$(run ultra show)" != *"NixOS"* ]]' "the NixOS setting is hidden off NixOS"
check '[[ "$(E_NIXOS_MARK=$SANDBOX/NIXOS run ultra show)" == *"NixOS: install apps with"*"configuration.nix"* ]]' "the NixOS setting shows on NixOS"
E_NIXOS_MARK="$SANDBOX/NIXOS" says "nix-env"                         ultra set nix_installs profile
PATH="$SANDBOX/nixfound:$PATH" E_NIXOS_MARK="$SANDBOX/NIXOS" E_PKG_MGR=nix-env expect "nix-env -f '<nixpkgs>' -iA vlc" "install vlc"
E_NIXOS_MARK="$SANDBOX/NIXOS" says "takes one of: config, profile"   ultra set nix_installs maybe
E_NIXOS_MARK="$SANDBOX/NIXOS" run ultra set nix_installs config >/dev/null
E_NIXOS_MARK="$SANDBOX/NIXOS" E_PKG_MGR=nix-env expect "add vlc to /etc/nixos/configuration.nix, then nixos-rebuild switch" "install vlc"


# Android apps through Waydroid
expect "_e_android_app fdroid"     "get f-droid"
expect "_e_android_app fdroid"     "install f droid"
expect "_e_android_app playstore"  "install the play store"
expect "_e_android_app"            "set up waydroid"
expect "_e_android_app"            "install android apps"
expect "_e_android_app"            "run android apps"
expect_says "is an Android app"    "install f droid"
expect_says "runs Android apps"    "set up waydroid"
expect "apt-get update && "        "install updates"
expect "date +%H:%M"                "get the time"
expect_not "install"               "get the time"
expect "apt-get install -y vlc"    "get me vlc"
says "is an Android app"           install f droid
mkdir -p "$SANDBOX/adbin" "$SANDBOX/aptmiss"
cat > "$SANDBOX/adbin/waydroid" <<'STUB'
#!/bin/sh
echo "waydroid $*" >> "$WAYDROID_LOG"
[ "$1" = status ] && printf 'Session:\tRUNNING\n'
exit 0
STUB
printf '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && echo apk > "$2"; shift; done\n' > "$SANDBOX/adbin/curl"
printf '#!/bin/sh\nexec "$@"\n' > "$SANDBOX/adbin/sudo"
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/adbin/systemctl"
printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/aptmiss/apt-cache"
chmod +x "$SANDBOX"/adbin/* "$SANDBOX/aptmiss/apt-cache"
export WAYDROID_LOG="$SANDBOX/waydroid.log"
# shellcheck disable=SC1090  # the lib modules, sourced by name
ad() { ( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; for m in distro pkgnames configs nixos android; do source "$ROOT/lib/$m.sh"; done; "$@" ) 2>&1; }
adw() { PATH="$SANDBOX/adbin:$PATH" E_WAYDROID_CFG="$SANDBOX/waydroid.cfg" ad "$@"; }
check '[[ "$(WAYLAND_DISPLAY= adw _e_android_app)" == *"Wayland"* ]]' "Waydroid warns when the desktop isn't Wayland"
rm -f "$SANDBOX/waydroid.cfg" "$WAYDROID_LOG"
check 'o=$(WAYLAND_DISPLAY=wayland-0 adw _e_android_app fdroid); [[ "$o" != *"Wayland"* && "$o" == *"F-Droid is installed"* ]]' "no Wayland warning on Wayland"
check 'grep -qx "waydroid init" "$WAYDROID_LOG" && grep -qx "waydroid app install $HOME/Downloads/F-Droid.apk" "$WAYDROID_LOG" && [[ -s "$HOME/Downloads/F-Droid.apk" ]]' "F-Droid: set up Waydroid, download the apk, install it"
echo "system_ota = https://ota.waydro.id/system/lineage/waydroid_x86_64/VANILLA.json" > "$SANDBOX/waydroid.cfg"; rm -f "$WAYDROID_LOG"
check '[[ "$(WAYLAND_DISPLAY=wayland-0 adw _e_android_app playstore)" == *"sign in"* ]] && grep -qx "waydroid init -s GAPPS -f" "$WAYDROID_LOG"' "Play Store: switch Waydroid to the Google image, then sign in"
check '[[ "$(PATH="$SANDBOX/pacbin:$PATH" E_PKG_MGR=pacman ad _android_install_cmd)" == "_src_install aur waydroid" ]]' "Waydroid from the AUR when pacman doesn't have it"
check '[[ "$(E_PKG_MGR=apt ad _android_install_cmd)" == *"apt-get install -y waydroid" ]]' "Waydroid from the repos when they have it"
check '[[ "$(PATH="$SANDBOX/aptmiss:$PATH" E_PKG_MGR=apt ad _android_install_cmd)" == *"https://repo.waydro.id"*"apt-get install -y waydroid" ]]' "Waydroid from its own repo on Debian and Ubuntu"
check '[[ "$(E_NIXOS_MARK="$SANDBOX/NIXOS" E_PKG_MGR=nix-env ad _android_install_cmd)" == "_nixos_enable virtualisation.waydroid.enable true" ]]' "Waydroid on NixOS is an option in configuration.nix"
NOWD=$(IFS=:; for d in $PATH; do [[ -x "$d/waydroid" ]] || printf '%s:' "$d"; done); NOWD="${NOWD%:}"
check '[[ "$(PATH="$NOWD" E_PKG_MGR=xyz ad _e_android_app)" == *"docs.waydro.id"* ]]' "unknown systems get the Waydroid docs"


# install from other sources: the AUR, Flathub, or another distro in a box
expect "flatpak install --user flathub org.videolan.VLC"        "install vlc from flathub"
expect "flatpak install --user flathub com.visualstudio.code"   "install vs code from flatpak"
expect_not "apt-get install"                          "install vs code from flatpak"
expect "flatpak install --user flathub htop"                    "install htop from flathub"
expect "distrobox enter e-ubuntu -- sh -c \"apt-get update && apt-get install -y htop\""                     "install htop from ubuntu"
expect "install -y vlc\" && distrobox enter e-debian -- sh -c \"apt-get update && apt-get install -y gimp\"" "install vlc and gimp from debian"
expect "distrobox enter e-fedora -- sh -c \"dnf remove -y htop\""                      "remove htop from fedora"
# a box left alone for months gets its signing keys first, as Arch itself does
expect "distrobox enter e-arch -- sh -c \"pacman -Sy --needed --noconfirm archlinux-keyring && pacman -Su --needed --noconfirm htop\"" "install htop from arch"
expect "flatpak uninstall --user org.videolan.VLC"         "uninstall vlc from flathub"
expect "-S --needed yay"                         "install yay from aur"
expect "-S --needed yay"                         "get yay from the aur"
expect_says "Flathub"                                 "install vlc from flathub"
expect_says "in a box running Ubuntu"                 "install htop from ubuntu"
expect_says "Installs vs code from Flathub"           "install vs code from flatpak"
expect_says "AUR"                                     "install yay from aur"
says "Run it?"                                        install htop from fedora
expect_says "e can install from: aur, flathub"        "install htop from plan9"
expect "apt-get remove -y vlc"                         "uninstall vlc from my computer"
expect_not "computer"                                 "uninstall vlc from my computer"
expect_not "laptop"                                   "install steam on my laptop"
mkdir -p "$SANDBOX/srcbin"
for t in flatpak podman; do printf '#!/bin/sh\necho "%s $*" >> "$SRC_LOG"\n' "$t" > "$SANDBOX/srcbin/$t"; done
cat > "$SANDBOX/srcbin/distrobox" <<'STUB'
#!/bin/sh
[ "$1" = list ] && { echo "ID | NAME | STATUS | IMAGE"; [ -n "$BOXES" ] && echo "abc | $BOXES | Up | img"; exit 0; }
echo "distrobox $*" >> "$SRC_LOG"
STUB
printf '#!/bin/sh\nexec "$@"\n' > "$SANDBOX/srcbin/sudo"
chmod +x "$SANDBOX"/srcbin/*
export SRC_LOG="$SANDBOX/src.log"
# shellcheck disable=SC1090  # the lib modules, sourced by name
sr() { ( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; _tty_read() { printf -v "$1" n; }; _is_yes() { [[ "${1,,}" == y* ]]; }; for m in distro pkgnames configs nixos sources; do source "$ROOT/lib/$m.sh"; done; "$@" ) 2>&1; }
srb() { PATH="$SANDBOX/srcbin:$PATH" sr "$@"; }
rm -f "$SRC_LOG"; srb _src_install flathub org.videolan.VLC >/dev/null
check 'grep -qx "flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo" "$SRC_LOG" && grep -qx "flatpak install --user -y flathub org.videolan.VLC" "$SRC_LOG"' "Flathub installs are just for you, no sudo"
rm -f "$SRC_LOG"; srb _src_remove flathub org.videolan.VLC >/dev/null
check 'grep -qx "flatpak uninstall --user -y org.videolan.VLC" "$SRC_LOG"' "Flathub remove"
check '[[ "$(E_PKG_MGR=apt sr _src_install aur yay)" == *"only for Arch"* ]]' "the AUR is only offered on Arch"
for t in yay paru; do printf '#!/bin/sh\necho "%s $*" >> "$SRC_LOG"\n' "$t" > "$SANDBOX/srcbin/$t"; chmod +x "$SANDBOX/srcbin/$t"; done
check '[[ "$(E_PKG_MGR=pacman srb _src_install aur yay)" == *"made by users, not checked by Arch"* ]]' "AUR installs say who made the package"
check '[[ "$(srb _src_aur_helper)" == paru ]]' "paru is used when it's there"
rm -f "$SANDBOX/srcbin/paru" "$SANDBOX/srcbin/yay"
# no AUR helper yet: e builds yay, or paru if yay can't be built (gone from the AUR, say)
aurb() { srb eval '_tty_read() { printf -v "$1" y; }; sudo() { :; }; git() { [[ "$4" == */"$GITOK".git ]] && mkdir -p "$5"; }; makepkg() { echo "built ${PWD##*/}"; }; _src_get_yay'; }
check '[[ "$(GITOK=yay-bin aurb)" == *"built yay-bin"* ]]' "no AUR helper: e builds yay"
check '[[ "$(GITOK=paru-bin aurb)" == *"built paru-bin"* ]]' "yay can't be built: e builds paru"
rm -f "$SRC_LOG"; srb _src_install ubuntu htop >/dev/null
check 'grep -qx "distrobox create --yes -n e-ubuntu -i docker.io/library/ubuntu:latest" "$SRC_LOG" && grep -q "distrobox enter e-ubuntu -- sh -c sudo apt-get update && sudo apt-get install -y htop" "$SRC_LOG" && grep -q "distrobox enter e-ubuntu -- distrobox-export --app htop" "$SRC_LOG"' "a new ubuntu box: create it, install inside, add it to the menu"
rm -f "$SRC_LOG"; BOXES=e-fedora srb _src_install fedora htop >/dev/null
check '! grep -q "distrobox create" "$SRC_LOG" && grep -q "distrobox enter e-fedora -- sh -c sudo dnf install -y htop" "$SRC_LOG"' "an existing box is reused"
check '[[ "$(srb _src_remove alpine htop)" == *"no alpine box"* ]]' "removing from a box that isn't there says so"
check '[[ "$(srb _src_install plan9 htop)" == *"knows"* ]]' "an unknown distro lists the ones e knows"
if ! command -v flatpak >/dev/null; then
  cp "$ROOT/tests/nixos/active.nix" "$NXT/fp.nix"
  PATH="$SANDBOX/nixbin:$PATH" E_NIXOS_MARK="$SANDBOX/NIXOS" E_NIXOS_CONFIG="$NXT/fp.nix" REBUILD_OK=1 sr _src_install flathub org.videolan.VLC >/dev/null
  check 'grep -qx "  services.flatpak.enable = true;" "$NXT/fp.nix"' "NixOS gets Flatpak through configuration.nix"
fi


# e code: Claude Code if it's there, else a local model through Ollama, else how to get one
mkdir -p "$SANDBOX/clbin" "$SANDBOX/olbin"
printf '#!/bin/sh\n' > "$SANDBOX/clbin/claude"; printf '#!/bin/sh\n' > "$SANDBOX/olbin/ollama"
chmod +x "$SANDBOX/clbin/claude" "$SANDBOX/olbin/ollama"
NOAI=$(IFS=:; for d in $PATH; do [[ -x "$d/claude" || -x "$d/ollama" ]] || printf '%s:' "$d"; done); NOAI="${NOAI%:}"
CL="$SANDBOX/clbin:$NOAI"; OL="$SANDBOX/olbin:$NOAI"
PATH="$CL" expect "claude 'a snake game in python'"                     "code a snake game in python"
PATH="$CL" expect "claude 'write a python script that renames my photos'" "write a python script that renames my photos"
PATH="$CL" expect "claude 'Make a website for my Bakery'"              "Make a website for my Bakery"
PATH="$CL" expect_says "Claude Code"                                    "code a snake game in python"
PATH="$CL" expect_not "claude"                                          "code ."
PATH="$NOAI" expect_says "e install claude code"                        "code a snake game"
PATH="$NOAI" expect_says "e install ollama"                             "code a snake game"
PATH="$OL" expect "_codegen_run 'a snake game in python' ai"            "code a snake game in python"
PATH="$OL" expect_says "qwen2.5-coder"                                  "code a snake game in python"
PATH="$NOAI" said make me a bouncing ball game >/dev/null
check '[[ ! -e "$HOME/e-projects" ]]' "a dry run doesn't write code"
check '! grep -q codellama "$ROOT/lib/codegen.sh"' "codellama is gone"
says "qwen2.5-coder"                                                    ultra show
says "llama3.1:8b"                                                      ultra set ai_model llama3.1:8b
PATH="$OL" expect_says "llama3.1:8b"                                    "code a snake game in python"
says "takes a model name"                                               ultra set ai_model "bad name!"
run ultra set ai_model qwen2.5-coder >/dev/null
# never picked one, and the default isn't here: the model this computer has
# (no big download, and it keeps working if the default is ever retired)
mkdir -p "$SANDBOX/olbin2"
printf '#!/bin/sh\n[ "$1" = list ] && printf "NAME ID SIZE MODIFIED\\nllama3.2:latest a1b2 2.0 GB 1 day ago\\n"\nexit 0\n' > "$SANDBOX/olbin2/ollama"
chmod +x "$SANDBOX/olbin2/ollama"
PATH="$SANDBOX/olbin2:$NOAI" expect_says "llama3.2:latest"              "code a snake game in python"
PATH="$SANDBOX/olbin2:$NOAI" E_PKG_NAMES=/dev/null expect_says "llama3.2:latest (Ollama)" florp the blarg
expect "ollama.com/install.sh"                                          "install ollama"
pk expect "pacman -S --needed --noconfirm ollama"                       "install ollama"

# code language detection (these words never matched before: "\b" in a bash regex is a plain b)
# shellcheck disable=SC2034  # the color variables codegen.sh expects from e
cg() { ( CR="" CG="" CY="" CB="" CD="" CL="" C0=""; _t() { local f="$1"; shift; printf -- "$f" "$@"; }; _tty_read() { printf -v "$1" n; }; _is_yes() { [[ "${1,,}" == y* ]]; }; source "$ROOT/lib/codegen.sh"; "$@" ) 2>&1; }
check '[[ "$(cg _codegen_detect_lang "a snake game in python")" == python ]]' "python is detected"
check '[[ "$(cg _codegen_detect_lang "a backup script in bash")" == bash ]]' "bash is detected"
check '[[ "$(cg _codegen_detect_lang "a bouncing ball in javascript")" == html ]]' "javascript means html"
check '[[ "$(cg _codegen_detect_lang "a cli tool in c++")" == cpp ]]' "c++ is detected"
check '[[ "$(cg _codegen_detect_lang "a happy birthday page")" == "" ]]' "no language when none is named"
check '[[ "$(PATH="$NOAI" HOME="$SANDBOX/cghome" cg _codegen_run "a cli tool in c++")" == *"no starter template"* ]] && [[ -z "$(ls -A "$SANDBOX/cghome/e-projects" 2>/dev/null)" ]]' "no template and no AI: say so, leave no empty file"


# e update yourself
expect "_e_self_update"            "update yourself"
expect "_e_self_update"            "upgrade e ultra"
expect "_e_self_update"            "can you update yourself"
expect "_e_self_update check"      "check for e ultra updates"
expect "_e_self_update check"      "is there a new e ultra"
expect "_e_self_update check"      "what version are you"
expect "_e_self_update"            --update
expect_says "Downloads the newest e ultra" "update yourself"
says "Run it?"                     update yourself
# a real install, then an update to a fake 9.9 release served from files
REL="$SANDBOX/rel"; mkdir -p "$REL/e-ultra--9.9"
cp -r "$ROOT/e" "$ROOT/lib" "$ROOT/hooks.example.sh" "$REL/e-ultra--9.9/"
sed -i 's/^VERSION=.*/VERSION="9.9"/' "$REL/e-ultra--9.9/e"
tar -czf "$REL/v9.9.tar.gz" -C "$REL" e-ultra--9.9
printf '{"url": "x", "tag_name": "v9.9", "name": "e ultra 9.9"}\n' > "$REL/latest.json"
printf 'y\n' | sh "$ROOT/install.sh" --prefix "$SANDBOX/prefix" >/dev/null 2>&1
# the version is written once, in e: install.sh says the one it installs
cp "$ROOT/install.sh" "$REL/e-ultra--9.9/"
check '[[ "$(printf "y\n" | sh "$REL/e-ultra--9.9/install.sh" --prefix "$SANDBOX/prefix99" 2>&1)" == *"Installing e ultra v9.9 "* ]]' "install.sh says the version of the e it installs"
mkdir -p "$SANDBOX/prefix/share/e-ultra/plugins"; echo "# mine" > "$SANDBOX/prefix/share/e-ultra/plugins/mine.sh"
run ultra set confirm_install no >/dev/null
upd() { E_UPDATE_API="file://$REL/${API:-latest.json}" E_UPDATE_PAGE="file://$REL/none" E_UPDATE_TARBALL="file://$REL/v%s.tar.gz" bash "$SANDBOX/prefix/bin/e" "$@" </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
# shellcheck disable=SC1090,SC2034  # the lib modules, sourced by name; selfupdate.sh reads VERSION
su9() { ( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; VERSION="${V:-1.3}"; _E_LIB_DIR="${LIBDIR:-$ROOT/lib}"; source "$ROOT/lib/selfupdate.sh"; "$@" ) 2>&1; }
if command -v curl >/dev/null || command -v wget >/dev/null; then
check '[[ "$(upd check for e ultra updates)" == *"9.9 is out"* ]]' "check says a new version is out"
check '[[ "$(upd update yourself)" == *"Updated e ultra to 9.9"* ]]' "update yourself installs the new release"
check '[[ "$(bash "$SANDBOX/prefix/bin/e" --version)" == "e 9.9" ]]' "the new version runs"
check '[[ -f "$SANDBOX/prefix/share/e-ultra/plugins/mine.sh" && ! -e "$SANDBOX/prefix/share/e-ultra.old" && ! -e "$SANDBOX/prefix/share/e-ultra.new" ]]' "the update keeps your own files and cleans up"
check '[[ "$(upd update yourself)" == *"is up to date"* ]]' "a second update says it's up to date"
check '[[ "$(API=missing.json upd update yourself)" == *"reach GitHub"* && "$(bash "$SANDBOX/prefix/bin/e" --version)" == "e 9.9" ]]' "offline: say so and change nothing"
check '[[ "$(E_UPDATE_API="file://$REL/latest.json" su9 _e_update_notice)" == *"9.9 is out"* ]]' "after a system update, e mentions its own update"
fi
# no curl and no wget: e says what it needs instead of blaming the internet
check '[[ "$(PATH="$(without curl wget)" su9 _e_self_update check)" == *"needs curl or wget"* ]]' "no curl or wget: says what's missing"
run ultra set confirm_install yes >/dev/null
check '[[ -z "$(V=9.9 E_UPDATE_API="file://$REL/latest.json" su9 _e_update_notice)" ]]' "no notice when e is up to date"
# GitHub's API says no (it answers 60 questions an hour for each address):
# the releases page says which version is newest
mkdir -p "$SANDBOX/ghpage"
cat > "$SANDBOX/ghpage/curl" <<'C'
#!/bin/sh
case "$*" in *url_effective*/releases/latest*) printf 'https://github.com/kalshux/e-ultra-/releases/tag/v9.8' ;; *) exit 22 ;; esac
C
chmod +x "$SANDBOX/ghpage/curl"
check '[[ "$(PATH="$SANDBOX/ghpage:$PATH" su9 _e_latest_version)" == 9.8 ]]' "the API says no: the releases page has the newest version"
check '! E_UPDATE_PAGE="https://github.com/kalshux/e-ultra-/releases" PATH="$SANDBOX/ghpage:$PATH" su9 _e_latest_version' "no release found: no version made up"
# the same with wget, on a computer that has no curl
mkdir -p "$SANDBOX/ghwget"
cat > "$SANDBOX/ghwget/wget" <<'W'
#!/bin/sh
case "$*" in
  *--spider*/releases/latest*) printf '  HTTP/1.1 302 Found\r\n  Location: https://github.com/kalshux/e-ultra-/releases/tag/v9.7\r\nLocation: https://github.com/kalshux/e-ultra-/releases/tag/v9.7 [following]\n  HTTP/1.1 200 OK\r\n' >&2 ;;
  *) exit 8 ;;
esac
W
chmod +x "$SANDBOX/ghwget/wget"
check '[[ "$(PATH="$SANDBOX/ghwget:$(without curl wget)" su9 _e_latest_version)" == 9.7 ]]' "no curl: wget finds the newest version on the releases page"
# pacman wants a .sig next to a package it downloads itself, so e downloads it first
mkdir -p "$REL/v9.9" "$SANDBOX/pacupd"; echo pkg > "$REL/v9.9/e-ultra-9.9-1-any.pkg.tar.zst"
printf '#!/bin/sh\necho "$@" > "%s/pacupd/args"; [ -f "$3" ]\n' "$SANDBOX" > "$SANDBOX/pacupd/pacman"; chmod +x "$SANDBOX/pacupd/pacman"
if command -v curl >/dev/null || command -v wget >/dev/null; then
PATH="$SANDBOX/pacupd:$PATH" E_UPDATE_API="file://$REL/latest.json" E_UPDATE_DL="file://$REL" su9 eval '_e_install_kind() { echo pacman; }; _e_sudo() { "$@"; }; _e_self_update' >/dev/null
check '[[ "$(cat "$SANDBOX/pacupd/args" 2>/dev/null)" == "-U --noconfirm /"*"/e-ultra-9.9-1-any.pkg.tar.zst" ]]' "arch: update installs a downloaded file, not a URL"
# an atomic system can't update a package that's part of it: e says what works
check '[[ "$(E_UPDATE_API="file://$REL/latest.json" su9 eval '\''_e_install_kind() { echo rpm; }; E_PKG_ATOMIC=rpm-ostree; _e_self_update'\'')" == *"9.9 is out"*"sudo rpm-ostree uninstall e-ultra"*"install.sh"* ]]' "fedora atomic: the package can't update itself, so e says how to switch"
fi
mkdir -p "$SANDBOX/clone/.git" "$SANDBOX/clone/lib"
check '[[ "$(LIBDIR="$SANDBOX/clone/lib" su9 _e_install_kind)" == git ]]' "a git checkout updates with git"
check '[[ "$(LIBDIR="$SANDBOX/prefix/share/e-ultra/lib" su9 _e_install_kind)" == copy ]]' "an install.sh copy updates from the release download"
check 'su9 _e_newer 1.10 1.9 && ! su9 _e_newer 1.3 1.3 && ! su9 _e_newer 1.2 1.3' "versions compare like numbers"


# explanations name what really gets installed, and more ways to ask for a config file
pk expect_says "installs obs-studio."                "install obs studio"
expect_says "installs vs code."                      "install vs code"
expect_says "installs vlc and gimp."                 "install vlc and gimp"
expect " ~/.bashrc"                     "edit my bashrc"
expect " ~/.zshrc"                      "edit my zshrc"
expect " /etc/fstab"                        "edit fstab"
expect " /etc/hosts"                        "edit the hosts file"
expect "hypr/hyprland.conf"                          "where is my hyprland config"
expect "sway/config"                                 "where is the sway config"
expect "-iname \*config\*"                           "find config files"
echo "hi" > "$HOME/notes.txt"
expect " ~/notes.txt"                   "edit notes.txt"
expect_says "not sure what you mean"                 "edit my wallpaper"

# ── 1.5: more everyday requests ──────────────────────────────────────────────
expect "ss -tlnp"                                    "what's listening on ports"
expect "ss -tlnp"                                    "which ports are open"
expect "nmcli device wifi show-password"             "what's my wifi password"
expect "nmcli --ask device wifi connect HomeNet"     "connect to wifi HomeNet"
expect "nmcli radio wifi off"                        "turn off wifi"
expect "bluetoothctl power on"                       "turn on bluetooth"
expect "id -un"                                      "who am i"
expect "hostname"                                    "what's my hostname"
expect "hostnamectl set-hostname box"                "change my hostname to box"
expect "nproc"                                       "how many cores do i have"
expect "lspci"                                       "what gpu do i have"
expect "smartctl -H"                                 "check disk health"
expect "lsusb"                                       "list usb devices"
expect "XDG_CURRENT_DESKTOP"                         "what desktop am i using"
expect "SHELL"                                       "which shell am i using"
expect_says "screenshot"                             "take a screenshot"
expect_says "volume up"                              "turn the volume up"
expect_says "volume down"                            "lower the volume"
expect_says "volume to 50%"                          "set volume to 50"
expect_says "Mutes"                                  "mute"
expect_says "Unmutes"                                "unmute"
expect_says "brightness to 70%"                      "set brightness to 70"
expect_says "brighter"                               "increase brightness"
expect "loginctl lock-session"                       "lock my screen"
expect "loginctl terminate-session"                  "log out"
expect "systemctl hibernate"                         "hibernate"
expect "shutdown 22:00"                              "shut down at 10pm"
expect "shutdown -r 07:30"                           "restart at 7:30am"
expect "python3 --version"                           "what version of python do i have"
expect "git --version"                               "git version"
expect "apt-mark showmanual"                         "list installed packages"
expect "wc -l"                                       "how many packages are installed"
expect "dpkg.log"                                    "what did i install recently"
expect "apt-get autoremove"                          "remove unused packages"
expect_not "apt-get remove -y unused"                "remove unused packages"
expect "sha256sum"                                   "find duplicate files"
expect "-type d -empty"                              "find empty folders in Downloads"
expect "-type f"                                     "count files in Downloads"
expect "du -sh $HOME/Downloads"                      "how big is downloads"
expect "grep -rIl"                                   "search for the word todo in documents"
expect "curl -fLO"                                   "download https://example.com/file.iso"
expect "ping -c 4 google.com"                        "ping google.com"
expect "speed.cloudflare.com"                        "internet speed test"
expect "resolvectl"                                  "what's my dns server"
expect "ip -brief address"                           "show network interfaces"
expect "systemctl list-units --type=service"         "show running services"
expect "journalctl -u nginx"                         "show logs for nginx"
expect "journalctl -p err --since today"             "show errors from today"
expect "journalctl -b"                               "show boot logs"
expect "journalctl -b -1 -p err"                     "why did my computer crash"
expect "wttr.in"                                     "what's the weather"
expect "wttr.in/paris"                               "weather in paris"
expect "cal"                                         "show calendar"
expect "sleep 300"                                   "set a timer for 5 minutes"
expect "sleep 600"                                   "remind me in 10 minutes to stretch"
expect_says "thumbnail"                              "free up some space"
expect "apt-get clean"                               "clear the cache"
says "Run it?"                                    change my hostname to box

# ── 2.0: everyday requests worded other ways ─────────────────────────────────
for q in "show me the processes" "list processes" "what processes are running" "what programs are running" "show all processes"; do
  expect "ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -21" "$q"
done
cd "$HOME/Documents" || exit 1
touch old.tmp
expect "find . -type f -name \*.tmp -not -path '*/.*' -print -delete"     "delete all .tmp files here"
expect_says "Nothing matches"                        "delete all .log files here"
rm -f old.tmp
cd "$HOME" || exit 1
expect "find $HOME/Downloads -type f -name \*.log -not -path"              "remove the .log files in downloads"
touch "$HOME/Downloads/old.bak" "$HOME/Downloads/old.tmp"
expect "find $HOME/Downloads -type f -name \*.bak -not -path"              "delete files with extension .bak in downloads"
expect "find $HOME/Downloads -type f -name \*.tmp -not -path"              "delete the files .tmp in downloads"
check '[[ "$(E_LANG=es picked "borra los archivos .tmp en descargas")" == "find $HOME/Downloads -type f -name \*.tmp -not -path"* ]]' "delete by ending in es"
rm -f "$HOME/Downloads/old.bak" "$HOME/Downloads/old.tmp"
expect_says "not bulk-deleting files in your home folder." "delete all .tmp files here"
expect_says "not bulk-deleting"                      "delete all .tmp files in /"
# closing a program needs pkill and pgrep (procps), which some small
# containers don't have: there e says how to get them
KILLS=""; command -v pkill >/dev/null && command -v pgrep >/dev/null && KILLS=1
if [[ -n "$KILLS" ]]; then
  expect "pkill -9 -x sleep"                         "sleep is frozen"
  expect "pkill -9 -x sleep"                         "sleep is not responding"
  expect "pkill -9 -x sleep"                         "sleep froze"
  expect_says "Nothing called firefox is running"   "my firefox is frozen"
else
  expect_says "closing programs needs pkill"         "sleep is frozen"
fi
expect_not "pkill"                                   "my computer is frozen"
expect_not "pkill"                                   "the wifi is not responding"
expect_not "pkill"                                   "my mouse is stuck"
for q in "reconnect wifi" "reconnect to the wifi" "turn wifi off and on" "turn the wifi off and on again" "turn off and on the wifi"; do
  expect "nmcli radio wifi off && sleep 2 && nmcli radio wifi on" "$q"
done
expect "systemctl restart NetworkManager"            "restart the wifi"
expect "systemctl restart NetworkManager"            "restart the network"
expect "systemctl restart NetworkManager"            "restart networking"
for q in "clean up my system" "clean my computer" "clean up" "cleanup disk" "clean up the disk" "clean up my pc"; do
  expect_says "What do you want to clean?" "$q"
done
expect_says "thumbnail"                              "free up disk space"
if command -v zip >/dev/null; then
  expect "zip -r $HOME/Documents.zip Documents"      "make a backup of my documents"
  expect "zip -r $HOME/Documents.zip Documents"      "create a backup of documents"
else
  expect "tar -czvf $HOME/Documents.tar.gz -C $HOME Documents" "make a backup of my documents"
fi
expect "grep -rIl --exclude-dir=.git -i -- hello ." "search for hello in all files here"
expect "grep -rIl --exclude-dir=.git -i -- hello ." "find hello in files here"
expect "grep -rIl --exclude-dir=.git -i -- hello $HOME/Documents" "search hello in the files in documents"
expect "grep -rIl --exclude-dir=.git -i -- hello $HOME/Downloads" "look for hello in every file in downloads"
expect "grep -rIl --exclude-dir=.git -i -- hello ." "search for the word hello in all files"
expect "shutdown +30"                                "schedule a shutdown in 30 minutes"
expect "shutdown -r +60"                             "schedule a restart in 1 hour"
for q in "show the programs" "show me the programs" "list my apps" "show apps" "list all programs"; do
  expect "apt-mark showmanual" "$q"
done
expect "ls ~/.config/autostart"                      "show startup programs"
expect "shutdown -r +5"                              "schedule a reboot in 5 min"
expect "git reset --soft HEAD~1"                     git undo last commit
expect "git status"                                  git status
# a typo in a git command goes to git, which says what it meant (when git is here)
if command -v git >/dev/null; then expect "git staus" git staus; fi

# ── 1.5: the new requests in other languages ─────────────────────────────────
expect "show-password"      "cuál es la contraseña del wifi"
expect "autoremove"         "borra los paquetes sin usar"
expect "sleep 300"          "pon un temporizador de 5 minutos"
# "processes" is processes in every language, and app names in each language's own script
while IFS='|' read -r pl pq; do
  check '[[ "$(E_LANG=$pl picked "$pq")" == "ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -21" ]]' "processes in $pl: $pq"
done <<'PROCS'
es|muestra los procesos
fr|affiche les processus
pt|mostra os processos
ru|покажи процессы
zh|显示进程
ar|اعرض العمليات
ko|프로세스 보여줘
PROCS
if [[ -n "$KILLS" ]]; then
  check '[[ "$(E_LANG=fr picked "tue le processus sleep")" == "pkill -9 -x sleep" ]]' "kill a process in fr"
  check '[[ "$(E_LANG=pt picked "mata o processo sleep")" == "pkill -9 -x sleep" ]]' "kill a process in pt"
  check '[[ "$(E_LANG=es picked "cierra el proceso sleep")" == "pkill -x sleep" ]]' "close a process in es"
fi
while IFS='|' read -r al aw aq; do
  check '[[ "$(E_LANG=$al picked "$aq")" == *"$aw"* ]]' "app name in $al: $aq"
done <<'APPS'
zh|firefox|安装火狐
zh|telegram|安装电报
ko|firefox|파이어폭스 설치해줘
ko|Chrome|크롬 설치해줘
ru|telegram|установи телеграм
ru|steam|установи стим
ar|firefox|ثبت فايرفوكس
ar|discord|ثبت ديسكورد
hi|firefox|फ़ायरफ़ॉक्स इंस्टॉल करो
hi|steam|स्टीम इंस्टॉल करो
bn|firefox|ফায়ারফক্স ইনস্টল করো
ur|firefox|فائر فاکس انسٹال کرو
APPS
while IFS='|' read -r wl wq; do
  check '[[ "$(E_LANG=$wl picked "$wq")" == "nmcli radio wifi off && sleep 2 && nmcli radio wifi on" ]]' "reconnect wifi in $wl: $wq"
done <<'WIFI'
fr|reconnecte le wifi
es|reconecta el wifi
pt|reconecta o wifi
ru|переподключи вайфай
zh|重新连接wifi
ko|와이파이 다시 연결해줘
ar|أعد الاتصال بالواي فاي
hi|वाईफाई फिर से कनेक्ट करो
bn|ওয়াইফাই আবার কানেক্ট করো
ur|وائی فائی دوبارہ کنیکٹ کرو
WIFI
while [[ -n "$KILLS" ]] && IFS='|' read -r fl fq; do
  check '[[ "$(E_LANG=$fl picked "$fq")" == "pkill -9 -x sleep" ]]' "a frozen program in $fl: $fq"
done <<'FROZEN'
fr|sleep ne répond plus
es|sleep no responde
pt|sleep travou
ru|sleep завис
zh|sleep卡死了
ko|sleep 응답 없음
ar|sleep لا يستجيب
hi|sleep हैंग हो गया
bn|sleep হ্যাং হয়ে গেছে
ur|sleep ہینگ ہو گیا
FROZEN
expect "apt-mark"           "mostra os pacotes instalados"
expect "radio wifi off"     "désactive le wifi"
expect "ss -tlnp"           "какие порты открыты"
expect "show-password"      "wifi密码"
expect "radio wifi off"     "关闭wifi"
expect "lock-session"       "स्क्रीन लॉक करो"
expect "nproc"              "کتنے کور ہیں"
expect "wttr.in"            "كيف الطقس"
expect "autoremove"         "অদরকারি প্যাকেজ সরাও"
expect "-type d -empty"     "빈 폴더 찾아줘"
expect "nproc"              "코어 몇 개야"
expect "terminate-session"  "로그아웃해줘"
expect "uname, free, df"    "system info"

# the shown command is the one this computer will run
WPB="$SANDBOX/wpbin"; mkdir -p "$WPB"; printf '#!/bin/sh\nexit 0\n' > "$WPB/wpctl"; chmod +x "$WPB/wpctl"
check '[[ "$(PATH="$WPB:$PATH" picked turn the volume up)" == "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 10%+" ]]' "volume shows the real wpctl command"
check '[[ "$(PATH="$WPB:$PATH" picked mute)" == "wpctl set-mute @DEFAULT_AUDIO_SINK@ 1" ]]' "mute shows the real wpctl command"
printf '#!/bin/sh\nexit 0\n' > "$WPB/grim"; printf '#!/bin/sh\nexit 0\n' > "$WPB/scrot"; chmod +x "$WPB/grim" "$WPB/scrot"
check '[[ "$(WAYLAND_DISPLAY= DISPLAY=:0 PATH="$WPB:$PATH" picked take a screenshot)" == scrot* ]]' "on X11 the screenshot shows the X11 tool it runs"
check '[[ "$(WAYLAND_DISPLAY=wayland-0 PATH="$WPB:$PATH" picked take a screenshot)" == grim* ]]' "on Wayland the screenshot shows grim"
# an app installed from Flathub is uninstalled with flatpak
FPB="$SANDBOX/fpbin"; mkdir -p "$FPB"
printf '#!/bin/sh\n[ "$1" = info ] && [ "$2" = com.discordapp.Discord ] && exit 0\nexit 1\n' > "$FPB/flatpak"; chmod +x "$FPB/flatpak"
check '[[ "$(PATH="$FPB:$PATH" picked uninstall discord)" == "flatpak uninstall -y com.discordapp.Discord" ]]' "uninstall uses flatpak for a Flathub app"
check '[[ "$(PATH="$FPB:$PATH" picked uninstall spotify)" != flatpak* ]]' "uninstall uses the package manager otherwise"

# ── NixOS: found without /etc/NIXOS, and nix-env uses the channel NixOS has ──
NXB="$SANDBOX/nxbin"; mkdir -p "$NXB"
printf 'NAME=NixOS\nID=nixos\n' > "$SANDBOX/os-nixos"; printf 'ID=debian\n' > "$SANDBOX/os-debian"
check '( source "$ROOT/lib/distro.sh"; E_NIXOS_MARK=/nonexistent E_OS_RELEASE="$SANDBOX/os-nixos" _e_is_nixos )' "NixOS is found from os-release"
check '! ( source "$ROOT/lib/distro.sh"; E_NIXOS_MARK=/nonexistent E_OS_RELEASE="$SANDBOX/os-debian" _e_is_nixos )' "Debian is not NixOS"
printf '#!/bin/sh\nexit 1\n' > "$NXB/nix-instantiate"
printf '#!/bin/sh\necho "nixos https://nixos.org/channels/nixos-25.05"\n' > "$NXB/nix-channel"
chmod +x "$NXB"/*
check '[[ "$(PATH="$NXB:$PATH" bash -c "source $ROOT/lib/distro.sh; E_PKG_MGR=nix-env; E_NIXOS_MARK=$SANDBOX/os-nixos; declare -A E_SET=([nix_installs]=profile); _pkg install vlc")" == "nix-env -iA nixos.vlc" ]]' "nix-env on NixOS installs from the nixos channel"
printf '#!/bin/sh\nexit 0\n' > "$NXB/nix-channel"; printf '#!/bin/sh\nexit 0\n' > "$NXB/nix"; chmod +x "$NXB/nix"
check '[[ "$(PATH="$NXB:$PATH" bash -c "source $ROOT/lib/distro.sh; E_PKG_MGR=nix-env; E_NIXOS_MARK=/nonexistent; E_OS_RELEASE=/nonexistent; _pkg install vlc")" == "nix profile add nixpkgs#vlc" ]]' "no channels at all (flakes): nix profile"
printf '#!/bin/sh\n[ "$1" = --find-file ] && echo /nix/var/nix/profiles/per-user/root/channels/nixpkgs\n' > "$NXB/nix-instantiate"
check '[[ "$(PATH="$NXB:$PATH" bash -c "source $ROOT/lib/distro.sh; E_PKG_MGR=nix-env; E_NIXOS_MARK=/nonexistent; E_OS_RELEASE=/nonexistent; _pkg install vlc")" == "nix-env -f '"'<nixpkgs>'"' -iA vlc" ]]' "a nixpkgs channel: nix-env -f <nixpkgs>"
check '[[ -f "$ROOT/flake.nix" && -f "$ROOT/default.nix" && -f "$ROOT/package.nix" ]]' "e ultra can be installed with Nix"
check '[[ "$(bash -c "_E_LIB_DIR=/nix/store/abc-e-ultra-1.5/share/e-ultra/lib; source $ROOT/lib/selfupdate.sh; _e_install_kind")" == nix ]]' "a Nix install is recognized"

# ── burn an ISO to a USB drive ───────────────────────────────────────────────
SB="$SANDBOX/sysblock"; mkdir -p "$SB/sda/device" "$SB/sdb/device" "$SB/nvme0n1/device"
echo 0 > "$SB/sda/removable"; echo 500118192 > "$SB/sda/size"; echo "Samsung SSD" > "$SB/sda/device/model"
echo 1 > "$SB/sdb/removable"; echo 62521344 > "$SB/sdb/size"; echo "SanDisk Ultra" > "$SB/sdb/device/model"
echo 0 > "$SB/nvme0n1/removable"; echo 1000215216 > "$SB/nvme0n1/size"
printf '/dev/nvme0n1p2 / ext4 rw 0 0\n' > "$SANDBOX/mounts"
head -c 4096 /dev/zero > "$HOME/Downloads/nixos.iso"
burn() { E_SYS_BLOCK="$SB" E_PROC_MOUNTS="$SANDBOX/mounts" picked "$@"; }
burn_says() { E_SYS_BLOCK="$SB" E_PROC_MOUNTS="$SANDBOX/mounts" said "$@"; }
check '[[ "$(burn burn downloads/nixos.iso to usb)" == "dd if=$HOME/Downloads/nixos.iso of=/dev/sdb bs=4M status=progress conv=fsync oflag=direct" ]]' "burn picks the only USB drive"
check '[[ "$(burn burn an iso to usb)" == "dd if=$HOME/Downloads/nixos.iso of=/dev/sdb"* ]]' "no file named: uses the ISO in Downloads"
check '[[ "$(burn_says flash downloads/nixos.iso to a usb drive)" == *"SanDisk Ultra"*"32"* ]]' "burn names the drive it will erase"
check '[[ "$(burn make a bootable usb from downloads/nixos.iso)" == *"of=/dev/sdb"* ]]' "make a bootable usb"
check '[[ "$(burn_says burn downloads/nixos.iso to usb)" != *"No such file"* ]]' "a drive without a vendor file prints no error"
check '[[ "$(burn write downloads/nixos.iso to /dev/sdb)" == *"of=/dev/sdb"* ]]' "write to a named drive"
check '[[ "$(burn_says burn downloads/nixos.iso to /dev/sda)" == *"not a USB drive"* ]]' "refuses a drive that isn't removable"
check '[[ "$(burn_says burn downloads/missing.iso to usb)" == *"find"*"missing.iso"* ]]' "says when the ISO isn't there"
check '[[ "$(burn burn nixos.iso to usb)" == "dd if=$HOME/Downloads/nixos.iso of=/dev/sdb"* ]]' "a file named alone is found in Downloads"
check '[[ "$(burn_says burn e-os-x86_64.iso to usb)" == *"find"*"e-os-x86_64.iso"* ]]' "a file name with e-os in it isn't read as Portuguese"
echo 1 > "$SB/sda/removable"
check '[[ "$(burn_says burn downloads/nixos.iso to usb)" == *"/dev/sda"*"/dev/sdb"* ]]' "two USB drives: asks which one"
pick() { printf '%s\nn\n' "$1" | E_SYS_BLOCK="$SB" E_PROC_MOUNTS="$SANDBOX/mounts" bash "$E" burn downloads/nixos.iso to usb 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
check '[[ "$(pick 1)" == *"1)  /dev/sda"*"Samsung SSD"*"2)  /dev/sdb"*"SanDisk Ultra"*"of=/dev/sda "* ]]' "two USB drives: a menu to pick one"
check '[[ "$(pick 2)" == *"of=/dev/sdb "*"Run it?"* ]]' "the menu's choice is the drive that gets written"
check '[[ "$(pick q)" == *"Cancelled"* && "$(pick q)" != *"dd if="* ]]' "the drive menu can be cancelled"
echo 0 > "$SB/sda/removable"; printf '/dev/sdb1 / ext4 rw 0 0\n' > "$SANDBOX/mounts"
check '[[ "$(burn_says burn downloads/nixos.iso to usb)" == *"running from"* ]]' "refuses the drive the system runs from"
printf '/dev/nvme0n1p2 / ext4 rw 0 0\n' > "$SANDBOX/mounts"; echo 0 > "$SB/sdb/removable"
check '[[ "$(burn_says burn downloads/nixos.iso to usb)" == *"No USB drive"* ]]' "no USB drive plugged in"
echo 1 > "$SB/sdb/removable"
check '[[ "$(E_SYS_BLOCK="$SB" E_PROC_MOUNTS="$SANDBOX/mounts" run burn downloads/nixos.iso to usb)" == *"Run it?"* ]]' "burning always asks first"
run ultra set confirm_delete no >/dev/null
check '[[ "$(E_SYS_BLOCK="$SB" E_PROC_MOUNTS="$SANDBOX/mounts" run burn downloads/nixos.iso to usb)" == *"Run it?"* ]]' "even with confirm_delete off"
run ultra set confirm_delete yes >/dev/null
while IFS='|' read -r bl bq; do
  check '[[ "$(E_LANG=$bl burn "$bq")" == *"of=/dev/sdb"* ]]' "burn in $bl: $bq"
done <<'BURNS'
es|graba downloads/nixos.iso en un usb
pt|grava downloads/nixos.iso no pendrive
fr|grave downloads/nixos.iso sur une clé usb
ru|запиши downloads/nixos.iso на флешку
zh|把 downloads/nixos.iso 烧录到u盘
hi|downloads/nixos.iso को usb में बर्न करो
ur|downloads/nixos.iso کو usb میں لکھو
ar|اكتب downloads/nixos.iso على الفلاشة
bn|downloads/nixos.iso usb-তে লেখো
ko|downloads/nixos.iso usb에 구워줘
BURNS

# ── run an ISO in a virtual machine ──────────────────────────────────────────
VMB="$SANDBOX/vmbin"; FW="$SANDBOX/fw"; mkdir -p "$VMB" "$FW/usr/share/OVMF"
cat > "$VMB/qemu-system-x86_64" <<STUB
#!/bin/sh
if [ "\$1" = -audiodev ] && [ "\$2" = help ]; then echo "Available audio drivers:"; for d in \${FAKE_QEMU_AUDIO:-none alsa pa pipewire sdl}; do echo "\$d"; done; exit 0; fi
printf '%s\n' "\$@" > "$SANDBOX/qemu.args"
if (: >&3) 2>/dev/null; then echo open > "$SANDBOX/qemu.fd3"; fi
if [ -n "\${FAKE_QEMU_ERR:-}" ]; then echo "qemu-system-x86_64: \$FAKE_QEMU_ERR" >&2; exit 1; fi
case " \$* " in *" -audiodev "*) if [ -n "\${FAKE_QEMU_AUDIO_FAIL:-}" ]; then echo "qemu-system-x86_64: -audiodev pipewire,id=snd0: Could not create a backend for audiodev 'snd0'" >&2; exit 1; fi ;; esac
sleep \${FAKE_QEMU_LIFE:-3}
STUB
cat > "$VMB/qemu-img" <<STUB
#!/bin/sh
if [ "\$1" = convert ]; then
  printf '%s\n' "\$@" > "$SANDBOX/qemu-img-convert.args"
  for a in "\$@"; do out="\$a"; done
  head -c 540672 /dev/zero > "\$out"; exit 0
fi
printf '%s\n' "\$@" > "$SANDBOX/qemu-img.args"
: > "\$4"
STUB
printf '#!/bin/sh\necho "${FAKE_NPROC:-8}"\n' > "$VMB/nproc"
chmod +x "$VMB"/*
head -c 1024 /dev/zero > "$FW/usr/share/OVMF/OVMF_CODE_4M.fd"; head -c 540672 /dev/zero > "$FW/usr/share/OVMF/OVMF_VARS_4M.fd"
head -c 1024 /dev/zero > "$FW/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"; head -c 540672 /dev/zero > "$FW/usr/share/OVMF/OVMF_VARS_4M.ms.fd"
cat > "$VMB/swtpm" <<STUB
#!/bin/sh
printf '%s\n' "\$@" > "$SANDBOX/swtpm.args"
if (: >&3) 2>/dev/null; then echo open > "$SANDBOX/swtpm.fd3"; fi
for a in "\$@"; do case "\$a" in type=unixio,path=*) : > "\${a#type=unixio,path=}" ;; esac; done
STUB
chmod +x "$VMB/swtpm"
: > "$SANDBOX/kvm"; chmod 600 "$SANDBOX/kvm"
printf 'MemTotal: 16303456 kB\n' > "$SANDBOX/meminfo"
head -c 4096 /dev/zero > "$HOME/Downloads/Fedora Workstation 41.iso"
vmenv() { PATH="$VMB:$PATH" DISPLAY=:0 E_FW_ROOT="${E_FW_ROOT:-$FW}" E_DEV_KVM="${E_DEV_KVM:-$SANDBOX/kvm}" E_PROC_MEMINFO="$SANDBOX/meminfo" E_VM_WAIT=1 XDG_RUNTIME_DIR="${VM_RT:-$SANDBOX/run}" PULSE_SERVER="" "$@"; }
vm() { vmenv picked "$@"; }
# the stand-in QEMU of an earlier check stops, so the next start is a fresh one
vmgone() {
  local f p
  for f in "$HOME"/VMs/*/qemu.pid; do
    [[ -r "$f" ]] && p=$(<"$f") && [[ "$p" =~ ^[0-9]+$ ]] && kill "$p" 2>/dev/null
  done
  sleep 0.3; true
}
vm_says() { vmenv said "$@"; }
check '[[ "$(vm run "Fedora Workstation 41.iso" in a vm)" == "qemu-system-x86_64 -name Fedora-Workstation-41 -machine q35 -accel kvm -cpu host -m 4096 -smp 4 "* ]]' "run an ISO in a vm: QEMU with KVM, 4 GB, 4 cores"
check '[[ "$(vm run "Fedora Workstation 41.iso" in a vm)" == *"OVMF_CODE_4M.fd"*"efivars.fd"*"disk.qcow2"*"media=cdrom"* ]]' "the vm boots with UEFI from the ISO"
check '[[ "$(vm_says run "Fedora Workstation 41.iso" in a virtual machine)" == *"4 GB memory, 4 CPU cores, 30 GB disk"* ]]' "says the VM's size"
printf 'MemTotal: 3000000 kB\n' > "$SANDBOX/meminfo"
check '[[ "$(FAKE_NPROC=2 vm run "Fedora Workstation 41.iso" in a vm)" == *"-m 1464 -smp 1 "* ]]' "a small computer: half its memory and cores"
printf 'MemTotal: 16303456 kB\n' > "$SANDBOX/meminfo"
check '[[ "$(E_DEV_KVM=/nonexistent vm run "Fedora Workstation 41.iso" in a vm)" == *"-accel tcg -cpu max"* ]]' "no KVM: QEMU's own CPU"
check '[[ "$(E_DEV_KVM=/nonexistent vm_says run "Fedora Workstation 41.iso" in a vm)" == *"VT-x or AMD-V"* ]]' "no KVM: says how to turn it on"
check '[[ "$(vm make a vm from "Fedora Workstation 41.iso")" == qemu-system-x86_64* ]]' "make a vm from an ISO"
check '[[ "$(vm run in a vm "Fedora Workstation 41.iso")" == qemu-system-x86_64*"Fedora Workstation 41.iso,media=cdrom"* ]]' "run in a vm, then the ISO"
head -c 4096 /dev/zero > "$HOME/Downloads/...iso"; head -c 4096 /dev/zero > "$HOME/Downloads/.hidden.iso"
check '[[ "$(vm run ...iso in a vm)" == "qemu-system-x86_64 -name vm "* && "$(vm run .hidden.iso in a vm)" == "qemu-system-x86_64 -name hidden "* ]]' "a name of only dots, or one that starts with a dot, still makes a VM folder in ~/VMs"
check '[[ "$(PATH="$VMB:$PATH" E_FW_ROOT="$FW" E_DEV_KVM="$SANDBOX/kvm" said run "Fedora Workstation 41.iso" in a vm)" == *"needs a screen"* ]]' "no screen: says so"
check '[[ "$(E_VM_QEMU=no-qemu-here E_PKG_MGR=pacman vm run "Fedora Workstation 41.iso" in a vm)" == "pacman -S --needed --noconfirm qemu-desktop edk2-ovmf && "* ]]' "no QEMU: installs it first (Arch)"
check '[[ "$(E_VM_QEMU=no-qemu-here vm run "Fedora Workstation 41.iso" in a vm)" == "apt-get install -y qemu-system-x86 qemu-system-gui qemu-utils ovmf && "* ]]' "no QEMU: installs it first (Debian)"
check '[[ "$(E_FW_ROOT=$SANDBOX/nofw vm run "Fedora Workstation 41.iso" in a vm)" == *"apt-get install -y "*ovmf* ]]' "no UEFI firmware: installs it"
check '[[ "$(vm_says run missing.iso in a vm)" == *"find"*"missing.iso"* ]]' "says when the ISO isn't there"
# firmware by a name e doesn't know: QEMU's own list of what's installed says where it is
FWJ="$SANDBOX/fwj"; mkdir -p "$FWJ/usr/share/qemu/firmware" "$FWJ/opt/fw"
head -c 1024 /dev/zero > "$FWJ/opt/fw/NEW_CODE.fd"; head -c 540672 /dev/zero > "$FWJ/opt/fw/NEW_VARS.fd"
head -c 1024 /dev/zero > "$FWJ/opt/fw/NEW_CODE.secboot.fd"; head -c 540672 /dev/zero > "$FWJ/opt/fw/NEW_VARS.ms.fd"
fwjson() { printf '{\n  "interface-types": [ "uefi" ],\n  "mapping": {\n    "device": "flash",\n    "executable": { "filename": "%s", "format": "raw" },\n    "nvram-template": { "filename": "%s", "format": "raw" }\n  },\n  "targets": [ { "architecture": "x86_64", "machines": [ "pc-q35-*" ] } ],\n  "features": [ %s ]\n}\n' "$1" "$2" "$3"; }
fwjson /opt/fw/NEW_CODE.secboot.fd /opt/fw/NEW_VARS.ms.fd '"enrolled-keys", "requires-smm", "secure-boot"' > "$FWJ/usr/share/qemu/firmware/40-x86_64-secure-enrolled.json"
fwjson /opt/fw/NEW_CODE.fd /opt/fw/NEW_VARS.fd '"acpi-s3"' > "$FWJ/usr/share/qemu/firmware/60-x86_64.json"
fwjson /opt/fw/ARM_CODE.fd /opt/fw/ARM_VARS.fd '' | sed 's/x86_64/aarch64/' > "$FWJ/usr/share/qemu/firmware/10-aarch64.json"
check '[[ "$(E_FW_ROOT=$FWJ vm run "Fedora Workstation 41.iso" in a vm)" == *"readonly=on,file=$FWJ/opt/fw/NEW_CODE.fd "* ]]' "firmware by a new name: found by QEMU's list"
mkdir -p "$SANDBOX/isos"; head -c 4096 /dev/zero > "$SANDBOX/isos/Win10_22H2_x64.iso"
check '[[ "$(E_FW_ROOT=$FWJ vm run "$SANDBOX/isos/Win10_22H2_x64.iso" in a vm)" == *"smm=on"*"file=$FWJ/opt/fw/NEW_CODE.secboot.fd "* ]]' "and Windows gets the Secure Boot one from it"
# firmware kept as qcow2 (Fedora's newer builds): QEMU is told so, a VM's own
# settings are raw, and a VM finds its firmware by the size qcow2 says it has
FWQ="$SANDBOX/fwq"; mkdir -p "$FWQ/usr/share/qemu/firmware" "$FWQ/opt/fw"
qc() { printf 'QFI\373\0\0\0\3'; head -c 16 /dev/zero; printf '%b' "$1"; head -c 64 /dev/zero; }
qc '\0\0\0\0\0\0100\0\0' > "$FWQ/opt/fw/CODE_4M.qcow2"; qc '\0\0\0\0\0\010\0100\0' > "$FWQ/opt/fw/VARS_4M.qcow2"
head -c 1024 /dev/zero > "$FWQ/opt/fw/CODE_2M.fd"; head -c 131072 /dev/zero > "$FWQ/opt/fw/VARS_2M.fd"
fwjson /opt/fw/CODE_2M.fd /opt/fw/VARS_2M.fd '"acpi-s3"' > "$FWQ/usr/share/qemu/firmware/20-x86_64-2m.json"
fwjson /opt/fw/CODE_4M.qcow2 /opt/fw/VARS_4M.qcow2 '"acpi-s3"' | sed 's/"raw"/"qcow2"/g' > "$FWQ/usr/share/qemu/firmware/30-x86_64-4m-qcow2.json"
head -c 4096 /dev/zero > "$SANDBOX/isos/qcow2-distro.iso"
mkdir -p "$HOME/VMs/qcow2-distro"; head -c 540672 /dev/zero > "$HOME/VMs/qcow2-distro/efivars.fd"
# shellcheck disable=SC2034  # the checks below read it
w_q=$(E_FW_ROOT=$FWQ vm run "$SANDBOX/isos/qcow2-distro.iso" in a vm)
check '[[ "$w_q" == *"if=pflash,format=qcow2,readonly=on,file=$FWQ/opt/fw/CODE_4M.qcow2 "* ]]' "firmware kept as qcow2: QEMU is told it's qcow2, and the VM's size finds it"
check '[[ "$w_q" == *"if=pflash,format=raw,file=$HOME/VMs/qcow2-distro/efivars.fd "* ]]' "and the VM's own settings stay raw"
rm -rf "$HOME/VMs/qcow2-distro" "$FWQ/usr/share/qemu/firmware/20-x86_64-2m.json"; rm -f "$SANDBOX/qemu-img-convert.args"
vmgone; E_FW_ROOT=$FWQ vmenv run run "$SANDBOX/isos/qcow2-distro.iso" in a vm >/dev/null; vmgone
check 'grep -qx raw "$SANDBOX/qemu-img-convert.args" && grep -qx "$FWQ/opt/fw/VARS_4M.qcow2" "$SANDBOX/qemu-img-convert.args" && [[ -s "$HOME/VMs/qcow2-distro/efivars.fd" ]]' "a new VM from qcow2 firmware: its settings are made raw"
rm -rf "$HOME/VMs/qcow2-distro"
# the real thing, with the stand-in QEMU
vmenv run run "Fedora Workstation 41.iso" in a vm >/dev/null
check '[[ -f "$HOME/VMs/Fedora-Workstation-41/disk.qcow2" && -f "$HOME/VMs/Fedora-Workstation-41/efivars.fd" ]]' "the vm gets a disk and its own UEFI settings"
check 'grep -qx "30G" "$SANDBOX/qemu-img.args"' "the disk is 30 GB"
echo installed > "$HOME/VMs/Fedora-Workstation-41/disk.qcow2"; rm -f "$SANDBOX/qemu-img.args"
# a vm that's running isn't started a second time, or deleted
vmgone; FAKE_QEMU_LIFE=30 vmenv run start the fedora vm >/dev/null; rm -f "$SANDBOX/qemu.args"
check '[[ "$(vmenv run start the fedora vm)" == *"The Fedora-Workstation-41 VM is already running."* && ! -f "$SANDBOX/qemu.args" ]]' "a vm that's already running isn't started twice"
check '[[ "$(echo y | vmenv bash "$E" delete the fedora vm 2>&1)" == *"The Fedora-Workstation-41 VM is running. Close its window, then delete it."* && -f "$HOME/VMs/Fedora-Workstation-41/disk.qcow2" ]]' "a vm that's running isn't deleted"
vmgone
check 'vmenv run run "Fedora Workstation 41.iso" in a vm | grep -q "^  The Fedora-Workstation-41 VM is running in its own window"' "says the vm is running, indented like e's other lines"
check '[[ "$(cat "$HOME/VMs/Fedora-Workstation-41/disk.qcow2")" == installed && ! -f "$SANDBOX/qemu-img.args" ]]' "running the ISO again keeps the vm's disk"
vmgone
check '[[ "$(FAKE_QEMU_ERR="Failed to get write lock" vmenv run run "Fedora Workstation 41.iso" in a vm)" == *"didn'"'"'t start"*"write lock"* ]]' "QEMU's error is shown when it doesn't start"
cp "$HOME/Downloads/Fedora Workstation 41.iso" "$HOME/Downloads/My Distro, v2.iso"
vmenv run run "My Distro, v2.iso" in a vm >/dev/null
check 'grep -qxF "file=$HOME/Downloads/My Distro,, v2.iso,media=cdrom,readonly=on" "$SANDBOX/qemu.args"' "a comma in the path is doubled for QEMU"
# sound through PipeWire or PulseAudio, when QEMU has the driver and the sound server runs; no microphone
mkdir -p "$SANDBOX/rt/pulse"; : > "$SANDBOX/rt/pipewire-0"; : > "$SANDBOX/rt/pulse/native"
check '[[ "$(VM_RT=$SANDBOX/rt vm run nixos.iso in a vm)" == *"-audiodev pipewire,id=snd0 -device ich9-intel-hda -device hda-output,audiodev=snd0"* ]]' "the vm has sound through PipeWire"
check '[[ "$(VM_RT=$SANDBOX/rt FAKE_QEMU_AUDIO="none pa" vm run nixos.iso in a vm)" == *"-audiodev pa,id=snd0"* ]]' "QEMU without PipeWire's driver: PulseAudio"
check '[[ "$(vm run nixos.iso in a vm)" == qemu-system-x86_64* && "$(vm run nixos.iso in a vm)" != *audiodev* ]]' "no sound server: no sound, and the vm still starts"
check '[[ "$(VM_RT=$SANDBOX/rt FAKE_QEMU_AUDIO_FAIL=1 vmenv run run nixos.iso in a vm)" == *"is running in its own window"* ]] && ! grep -q audiodev "$SANDBOX/qemu.args"' "sound that fails: the vm starts without it"
# Windows 11 checks for TPM 2.0, Secure Boot, 4 GB memory, 2 cores and a 64 GB disk
head -c 4096 /dev/zero > "$HOME/Downloads/Win11_24H2_English_x64.iso"
head -c 65536 /dev/zero > "$HOME/Downloads/mydisc.iso"; printf 'CCCOMA_X64FRE_EN-US_DV9' | dd of="$HOME/Downloads/mydisc.iso" bs=1 seek=32808 conv=notrunc 2>/dev/null
touch -d "3 days ago" "$HOME/Downloads/Win11_24H2_English_x64.iso" "$HOME/Downloads/mydisc.iso"
W11=$(vm run Win11_24H2_English_x64.iso in a vm)
check '[[ "$W11" == "swtpm socket --tpm2 --tpmstate dir=$HOME/VMs/Win11_24H2_English_x64/tpm "*" && qemu-system-x86_64 -name Win11_24H2_English_x64 -machine q35,smm=on -global driver=cfi.pflash01,property=secure,value=on -accel kvm -cpu host,hv_relaxed,hv_vapic,hv_spinlocks=0x1fff,hv_time -m 4096 -smp 4 "* ]]' "a Windows ISO: its TPM starts first, then Secure Boot firmware with SMM and Hyper-V help for the CPU"
check '[[ "$W11" == *"OVMF_CODE_4M.secboot.fd"*"-tpmdev emulator,id=tpm0,chardev=chrtpm -device tpm-crb,tpmdev=tpm0 -rtc base=localtime"* ]]' "a Windows ISO: a TPM 2.0 and the clock in local time"
check '[[ "$(vm run mydisc.iso in a vm)" == *"tpm-crb"* && "$(vm run nixos.iso in a vm)" != *tpm* ]]' "a Windows ISO is known by its disc label too; a Linux one gets no TPM"
check '[[ "$(vm_says run Win11_24H2_English_x64.iso in a vm)" == *"64 GB disk, TPM and Secure Boot"* ]]' "a Windows ISO: says what the vm gets"
check '[[ "$(FAKE_NPROC=2 vm run Win11_24H2_English_x64.iso in a vm)" == *"-smp 2 "* ]]' "a Windows ISO: at least 2 cores"
printf 'MemTotal: 6291456 kB\n' > "$SANDBOX/meminfo"
check '[[ "$(vm run Win11_24H2_English_x64.iso in a vm)" == *"-m 4096 "* && "$(vm run nixos.iso in a vm)" == *"-m 3072 "* ]]' "a Windows ISO: 4 GB when the computer has 6 GB"
printf 'MemTotal: 16303456 kB\n' > "$SANDBOX/meminfo"
mkdir -p "$SANDBOX/fw2/usr/share/OVMF"; cp "$FW/usr/share/OVMF/OVMF_CODE_4M.fd" "$FW/usr/share/OVMF/OVMF_VARS_4M.fd" "$SANDBOX/fw2/usr/share/OVMF/"
check '[[ "$(E_FW_ROOT=$SANDBOX/fw2 vm run Win11_24H2_English_x64.iso in a vm)" == *"-machine q35 "*"tpm-crb"* && "$(E_FW_ROOT=$SANDBOX/fw2 vm_says run Win11_24H2_English_x64.iso in a vm)" == *"64 GB disk and a TPM."* ]]' "no Secure Boot firmware: the TPM still, and e doesn't say Secure Boot"
LONGW="en-us_windows_11_business_editions_version_24h2_updated_nov_2024_x64_dvd_15fb8fd9_and_more"
head -c 4096 /dev/zero > "$HOME/Downloads/$LONGW.iso"; touch -d "3 days ago" "$HOME/Downloads/$LONGW.iso"
check '[[ "$(VM_RT=$SANDBOX/rt vm run "$LONGW.iso" in a vm)" == *"-chardev socket,id=chrtpm,path=$SANDBOX/rt/e-vm-"*".sock "* ]]' "a long VM name: the TPM's socket goes in the runtime folder (107 bytes at most)"
check '[[ "$(E_VM_SWTPM=no-such-swtpm vm run Win11_24H2_English_x64.iso in a vm)" == *"apt-get install -y "*"swtpm && e run ~/Downloads/Win11_24H2_English_x64.iso in a vm" ]]' "no swtpm: installs it first, after asking"
rm -f "$SANDBOX/swtpm.args" "$SANDBOX/qemu-img.args"
# shellcheck disable=SC2034  # the checks below read it
W11=$(vmenv run run Win11_24H2_English_x64.iso in a vm)
check 'grep -qx 64G "$SANDBOX/qemu-img.args" && [[ -d "$HOME/VMs/Win11_24H2_English_x64/tpm" ]] && grep -qx -- --tpm2 "$SANDBOX/swtpm.args"' "a Windows vm: a 64 GB disk, and its TPM starts before it"
check '[[ ! -f "$SANDBOX/qemu.fd3" && ! -f "$SANDBOX/swtpm.fd3" ]]' "QEMU and swtpm don't keep e's output open (a pipe from e ends when e does)"
check '[[ "$W11" == *"Press any key to boot from CD or DVD"* ]]' "a Windows vm: says to press a key to start from the ISO"
check '[[ "$(vm start the win11 vm)" == *"-device tpm-crb,tpmdev=tpm0"* && "$(vm start the win11 vm)" != *cdrom* ]]' "a Windows vm keeps its TPM when it starts again"
rm -f "$SANDBOX/swtpm.args"; printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s"\necho "swtpm: Could not open TPM state" >&2; exit 1\n' "$SANDBOX/swtpm.args" > "$SANDBOX/swtpm-fail"; chmod +x "$SANDBOX/swtpm-fail"
rm -f "$SANDBOX/qemu.args"; vmgone
check '[[ "$(E_VM_SWTPM=$SANDBOX/swtpm-fail vmenv run start the win11 vm)" == *"didn'"'"'t start"*"Could not open TPM state"* && ! -f "$SANDBOX/qemu.args" ]]' "a TPM that won't start: says why, and QEMU doesn't start"
# start and delete a vm by name
rm -rf "$HOME/VMs"; mkdir -p "$HOME/VMs/ubuntu-24.04-desktop-amd64" "$HOME/VMs/debian-12"; touch "$HOME/VMs/ubuntu-24.04-desktop-amd64/disk.qcow2" "$HOME/VMs/debian-12/disk.qcow2"
check '[[ "$(vm start the ubuntu vm)" == "qemu-system-x86_64 -name ubuntu-24.04-desktop-amd64 "* && "$(vm start the ubuntu vm)" != *cdrom* ]]' "start a vm by part of its name, without the ISO"
check '[[ "$(vm boot my debian-12 virtual machine)" == *"-name debian-12 "* ]]' "boot a vm by its whole name"
check '[[ "$(vm start the vm called debian)" == *"-name debian-12 "* ]]' "start the vm called NAME"
check '[[ "$(vm delete the virtual machine ubuntu)" == "rm -r ~/VMs/ubuntu-24.04-desktop-amd64" ]]' "delete the virtual machine NAME"
check '[[ "$(vm_says open virtual machine manager)" != *"VM called"* && "$(vm_says remove virtual machine manager)" != *"VM called"* ]]' "a name that's no VM is left to other rules"
check '[[ "$(vm start vm nixos.iso)" == qemu-system-x86_64*"nixos.iso,media=cdrom"* ]]' "start vm X.iso runs the ISO"
check '[[ "$(vm_says start the arch vm)" == *"no VM called arch"*"debian-12"*"ubuntu-24.04-desktop-amd64"* ]]' "an unknown name lists the VMs"
check '[[ "$(vm_says start the vm)" == *"More than one VM"* ]]' "several VMs and no name: says so in a dry run"
check '[[ "$(printf "2\n" | vmenv bash "$E" start the vm 2>&1)" == *"Which VM?"* && "$(cat "$SANDBOX/qemu.args")" == *"-name"*"ubuntu-24.04-desktop-amd64"* ]]' "several VMs and no name: a menu"
check '[[ "$(vm delete the debian vm)" == "rm -r ~/VMs/debian-12" ]]' "delete a vm"
check '[[ "$(vm_says delete the debian vm)" == *"gone for good"* ]]' "delete says what's lost"
run ultra set confirm_delete no >/dev/null
check '[[ "$(vmenv run delete the debian vm)" == *"Run it?"* && -d "$HOME/VMs/debian-12" ]]' "deleting a vm always asks first"
run ultra set confirm_delete yes >/dev/null
check '[[ "$(echo y | vmenv bash "$E" delete the debian vm 2>&1)" == *"debian-12"* && ! -d "$HOME/VMs/debian-12" ]]' "yes deletes it"
check '[[ "$(vm start the vm)" == *"-name ubuntu-24.04-desktop-amd64 "* ]]' "one vm left: start the vm starts it"
rm -rf "$HOME/VMs"
check '[[ "$(vm_says start the vm)" == *"no VMs yet"* ]]' "no VMs yet: says how to make one"
# try an ISO: a virtual machine or a USB stick
touch -d "2 days ago" "$HOME/Downloads/nixos.iso"; touch -d "1 day ago" "$HOME/Downloads/Fedora Workstation 41.iso"
check '[[ "$(vm try "Fedora Workstation 41.iso")" == "e run ~/Downloads/Fedora Workstation 41.iso in a vm" ]]' "try an ISO: a vm first"
check '[[ "$(vm_says try "Fedora Workstation 41.iso")" == *"virtual machine, or put it on a USB stick?"*"e burn ~/Downloads/Fedora Workstation 41.iso to usb"*"install it on a computer"* ]]' "try an ISO: or a USB stick"
check '[[ "$(vm open "Fedora Workstation 41.iso")" == "e run "*"in a vm" ]]' "open an ISO asks the same"
check '[[ "$(vm install "Fedora Workstation 41.iso")" == "e run "*"in a vm" ]]' "install an ISO asks the same"
check '[[ "$(vm try)" == "e run ~/Downloads/My Distro, v2.iso in a vm" ]]' "try on its own: the newest ISO"
check '[[ "$(printf "1\n" | vmenv bash "$E" try nixos.iso 2>&1)" == *"Run it in a virtual machine"* && "$(cat "$SANDBOX/qemu.args")" == *"nixos.iso,media=cdrom"* ]]' "picking the vm runs it"
check '[[ "$(printf "2\nn\n" | E_SYS_BLOCK="$SB" E_PROC_MOUNTS="$SANDBOX/mounts" vmenv bash "$E" try nixos.iso 2>&1)" == *"of=/dev/sdb"*"Run it?"* ]]' "picking the USB stick burns it, after asking"
check '[[ "$(printf "q\n" | vmenv bash "$E" try nixos.iso 2>&1)" == *"Cancelled"* ]]' "the question can be cancelled"
check '[[ "$(cd "$SANDBOX" && HOME=$SANDBOX/empty vm_says try)" == *"No ISO files"* ]]' "try with no ISO anywhere"
check '[[ "$(E_OS=windows vm_says try nixos.iso)" == *"e burn"* ]]' "try on Windows asks too"
check '[[ "$(printf "2\n" | E_OS=windows vmenv bash "$E" try nixos.iso 2>&1)" == *"Rufus"* ]]' "on Windows the USB stick is Rufus"
# Windows: VirtualBox
mkdir -p "$SANDBOX/vboxbin" "$SANDBOX/wgbin"
printf '#!/bin/sh\necho "$*" >> "%s"\n' "$SANDBOX/vbox.args" > "$SANDBOX/vboxbin/VBoxManage"
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/wgbin/winget"; chmod +x "$SANDBOX/vboxbin/VBoxManage" "$SANDBOX/wgbin/winget"
vbox() { PATH="$SANDBOX/vboxbin:$SANDBOX/wgbin:$PATH" E_OS=windows "$@"; }
check '[[ "$(vbox vm run nixos.iso in a vm)" == "VBoxManage createvm --name nixos --ostype Linux_64 --basefolder $HOME/VMs --register && VBoxManage modifyvm nixos --memory 4096 --cpus 4 --firmware efi "* ]]' "Windows: a VirtualBox vm"
check '[[ "$(vbox vm run nixos.iso in a vm)" == *"--type dvddrive --medium $HOME/Downloads/nixos.iso && VBoxManage startvm nixos" ]]' "Windows: boots the ISO"
check '[[ "$(vbox vm run nixos.iso in a vm)" == *"--audio-driver default --audio-controller hda --audio-enabled on --audio-out on --audio-in off"* ]]' "Windows: the vm has sound, and no microphone"
check '[[ "$(vbox vm run Win11_24H2_English_x64.iso in a vm)" == *"--ostype Windows11_64 "*"--tpm-type 2.0 "*"--graphicscontroller vboxsvga "*"modifynvram Win11_24H2_English_x64 enrollmssignatures"*"--size 65536"* ]]' "Windows: a Windows ISO gets TPM 2.0, Secure Boot and 64 GB in VirtualBox"
check '[[ "$(PATH="$SANDBOX/wgbin:$PATH" E_OS=windows vm run nixos.iso in a vm)" == "winget install --id Oracle.VirtualBox -e "*"&& e run ~/Downloads/nixos.iso in a vm" ]]' "Windows: no VirtualBox installs it first"
rm -f "$SANDBOX/vbox.args"; vbox vmenv run run nixos.iso in a vm >/dev/null
check 'grep -q "^createvm --name nixos" "$SANDBOX/vbox.args" && grep -q "^startvm nixos" "$SANDBOX/vbox.args"' "Windows: the steps run"
mkdir -p "$HOME/VMs/nixos"; touch "$HOME/VMs/nixos/nixos.vbox"
check '[[ "$(vbox vm start the nixos vm)" == *"--medium emptydrive && VBoxManage startvm nixos" ]]' "Windows: start without the ISO"
check '[[ "$(vbox vm delete the nixos vm)" == "VBoxManage unregistervm nixos --delete && rm -r ~/VMs/nixos" ]]' "Windows: delete"
# in every language
while IFS='|' read -r vl vq; do
  check '[[ "$(E_LANG=$vl vm "$vq")" =~ ^(qemu-system-x86_64|e\ run\ ).*nixos\.iso ]]' "vm in $vl: $vq"
done <<'VMS'
es|ejecuta nixos.iso en una máquina virtual
es|prueba nixos.iso
pt|roda nixos.iso numa máquina virtual
pt|experimenta nixos.iso
fr|lance nixos.iso dans une machine virtuelle
fr|essaie nixos.iso
ru|запусти nixos.iso в виртуальной машине
ru|попробуй nixos.iso
zh|在虚拟机里运行 nixos.iso
zh|试试 nixos.iso
hi|nixos.iso को वर्चुअल मशीन में चलाओ
hi|nixos.iso आज़माओ
ur|nixos.iso کو ورچوئل مشین میں چلاؤ
ur|nixos.iso آزماؤ
ar|شغل nixos.iso في آلة افتراضية
ar|جرب nixos.iso
bn|nixos.iso ভার্চুয়াল মেশিনে চালাও
bn|nixos.iso চালিয়ে দেখো
ko|nixos.iso 가상 머신에서 실행해
ko|nixos.iso 체험해 봐
VMS
# Arabic puts a name between "virtual machine"'s two words, but "الافتراضية"
# also means "default": an Arabic word there is no VM's name
tr_ar() { ( E_UI_LANG="ar"; _E_LIB_DIR="$ROOT/lib"; source "$ROOT/lib/i18n.sh"; _lang_load ar; _to_en "$1" ) 2>&1; }
check '[[ "$(tr_ar "شغل آلة nixos الافتراضية")" == "open the vm nixos" && "$(tr_ar "اطبع على آلة الطباعة الافتراضية")" != *vm* ]]' "Arabic: the name between noun and adjective, but only a name"
# start or delete the nixos VM (made above), whichever side of "vm" the name is on
while IFS='|' read -r vl vw vq; do
  : "$vw"
  check '[[ "$(E_LANG=$vl vm "$vq")" == "$vw"* ]]' "vm in $vl: $vq"
done <<'VMS'
es|qemu-system-x86_64 -name nixos |inicia la máquina virtual nixos
es|rm -r ~/VMs/nixos|borra la máquina virtual nixos
pt|qemu-system-x86_64 -name nixos |inicia a máquina virtual nixos
fr|rm -r ~/VMs/nixos|supprime la machine virtuelle nixos
ru|qemu-system-x86_64 -name nixos |запусти виртуальную машину nixos
zh|rm -r ~/VMs/nixos|删除虚拟机 nixos
ar|qemu-system-x86_64 -name nixos |شغل الآلة الافتراضية nixos
ar|qemu-system-x86_64 -name nixos |شغل آلة nixos الافتراضية
ar|rm -r ~/VMs/nixos|احذف جهاز nixos الافتراضي
hi|rm -r ~/VMs/nixos|nixos वर्चुअल मशीन हटाओ
ur|qemu-system-x86_64 -name nixos |nixos ورچوئل مشین چلاؤ
bn|qemu-system-x86_64 -name nixos |nixos ভার্চুয়াল মেশিন চালু করো
ko|rm -r ~/VMs/nixos|nixos 가상 머신 지워
VMS

# ── Hyprland ─────────────────────────────────────────────────────────────────
HYB="$SANDBOX/hyprbin"; mkdir -p "$HYB" "$SANDBOX/hypics"
cat > "$HYB/hyprctl" <<'STUB'
#!/bin/sh
echo "hyprctl $*" >> "$HYLOG"
case "$1" in
  clients) printf 'Window 55 -> kitty:\n\tworkspace: 1 (1)\n\tclass: kitty\n\ttitle: ~/code\n\nWindow 66 -> Firefox:\n\tworkspace: 2 (2)\n\tclass: firefox\n\ttitle: GitHub\n\n' ;;
  binds) printf 'bind\n\tmodmask: 64\n\tkey: Q\n\tdispatcher: exec\n\targ: kitty\n\nbind\n\tmodmask: 65\n\tkey: 3\n\tdispatcher: movetoworkspace\n\targ: 3\n\n' ;;
  monitors) printf 'Monitor DP-1 (ID 0):\n\t2560x1440@143.99600 at 0x0\n\n' ;;
esac
STUB
for t in hyprlock hyprsunset hyprpicker grim slurp wl-copy wl-paste pkill setsid swww; do
  printf '#!/bin/sh\necho "%s $*" >> "$HYLOG"\n[ %s = slurp ] && echo "1,1 9x9"\nexit 0\n' "$t" "$t" > "$HYB/$t"
done
printf '#!/bin/sh\nexit 1\n' > "$HYB/pidof"; chmod +x "$HYB"/*
export HYLOG="$SANDBOX/hylog"
hy() { HYPRLAND_INSTANCE_SIGNATURE=x WAYLAND_DISPLAY=wayland-1 XDG_PICTURES_DIR="$SANDBOX/hypics" PATH="$HYB:$PATH" "$@"; }
expect_hy() { local want="$1"; shift; local got; got=$(hy picked "$@"); if [[ "$got" == "$want" ]]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL  e %s\n      want: %s\n      got:  %s\n' "$*" "$want" "$got"; fi; }
expect_hy "hyprctl dispatch workspace 3"        go to workspace 3
expect_hy "hyprctl dispatch movetoworkspace 2"  move this window to workspace 2
expect_hy "hyprctl clients"                     what windows are open
expect_hy "hyprctl binds"                       show my keybinds
expect_hy "hyprctl reload"                      reload hyprland
expect_hy "hyprlock"                            lock my screen
expect_hy "hyprsunset -t 4000"                  turn on night light
expect_hy "pkill hyprsunset"                    night light off
expect_hy "hyprpicker -a"                       pick a color
expect_hy "grim - | wl-copy"                    copy a screenshot
expect_hy "hyprctl dispatch exit"               log out
expect_hy "hyprctl monitors"                    "what's my resolution"
check '[[ "$(hy picked take a screenshot of an area)" == "grim -g \"\$(slurp)\""* ]]' "screenshot of an area"
check '[[ "$(picked lock my screen)" == "loginctl lock-session" ]]' "lock elsewhere still uses loginctl"
check '[[ "$(hy run what windows are open)" == *"2   firefox"*"GitHub"* ]]' "windows are listed with their workspace"
check '[[ "$(hy run show my keybinds)" == *"SUPER + SHIFT + 3"*"movetoworkspace 3"* ]]' "keybinds are readable"
check '[[ "$(hy run "what'"'"'s my resolution")" == *"DP-1: 2560x1440, 144 Hz"* ]]' "monitors with their refresh rate"
: > "$HYLOG"; hy run go to workspace 3 >/dev/null
check 'grep -qx "hyprctl -q dispatch workspace 3" "$HYLOG"' "workspace switch runs hyprctl"
: > "$HYLOG"; hy run take a screenshot of an area >/dev/null
check 'grep -q "^grim -g 1,1 9x9 $SANDBOX/hypics/Screenshot-" "$HYLOG"' "area screenshot uses the selected area"
check '[[ "$(run go to workspace 3)" == *"Hyprland and Sway"* ]]' "workspaces elsewhere say where they work"
echo "hello" > "$SANDBOX/clip.txt"
check '[[ "$(hy picked copy "$SANDBOX/clip.txt" to clipboard)" == "wl-copy < $SANDBOX/clip.txt" ]]' "copy a file to the clipboard"
touch "$SANDBOX/wall.jpg"
check '[[ "$(cd "$SANDBOX" && hy picked set my wallpaper to wall.jpg)" == *"$SANDBOX/wall.jpg"* ]]' "wallpaper path is made absolute"
while IFS="|" read -r hl hq hw; do
  : "$hw"
  check '[[ "$(E_LANG=$hl hy picked "$hq")" == "$hw" ]]' "hyprland in $hl: $hq"
done <<'HYPR'
es|ve al espacio de trabajo 3|hyprctl dispatch workspace 3
fr|quelles fenêtres sont ouvertes|hyprctl clients
ru|включи ночной режим|hyprsunset -t 4000
zh|显示快捷键|hyprctl binds
hi|वर्कस्पेस 2 पर जाओ|hyprctl dispatch workspace 2
bn|ওয়ার্কস্পেস 2-এ যাও|hyprctl dispatch workspace 2
ko|워크스페이스 2로 가줘|hyprctl dispatch workspace 2
ar|ما النوافذ المفتوحة|hyprctl clients
pt|liga a luz noturna|hyprsunset -t 4000
ur|نائٹ لائٹ چالو کرو|hyprsunset -t 4000
HYPR

# ── window commands ──────────────────────────────────────────────────────────
expect_hy "hyprctl dispatch fullscreen 0"                    fullscreen
expect_hy "hyprctl dispatch focuswindow 'class:^(firefox)\$' && hyprctl dispatch fullscreen 0"  make firefox fullscreen
expect_hy "hyprctl dispatch fullscreen 1"                    maximize this window
expect_hy "hyprctl dispatch togglefloating 'class:^(firefox)\$'"   float firefox
expect_hy "hyprctl dispatch focuswindow 'class:^(firefox)\$'"      focus firefox
expect_hy "hyprctl dispatch focuswindow 'class:^(firefox)\$'"      switch to firefox
expect_hy "hyprctl dispatch movetoworkspacesilent 4,'class:^(firefox)\$'"  move firefox to workspace 4
expect_hy "hyprctl dispatch movewindow l"                    move this window left
expect_hy "hyprctl dispatch closewindow 'class:^(firefox)\$'"      close the firefox window
expect_hy "hyprctl dispatch centerwindow"                    center this window
check '[[ "$(hy run make chrome fullscreen)" == *"No open window matches chrome"* ]]' "a window that isn't open says so"
: > "$HYLOG"; hy run make firefox fullscreen >/dev/null
check 'grep -qxF "hyprctl dispatch focuswindow class:^(firefox)\$" "$HYLOG" && grep -qxF "hyprctl dispatch fullscreen 0" "$HYLOG"' "fullscreen for an app focuses it first"
WMB="$SANDBOX/wmbin"; mkdir -p "$WMB"
printf '#!/bin/sh\n[ "$1" = "-t" ] && printf %s\nexit 0\n' "'{\"app_id\": \"foot\"}, {\"app_id\": null, \"window_properties\": {\"class\": \"Firefox\"}}'" > "$WMB/swaymsg"
printf '#!/bin/sh\n[ "$1" = "-lx" ] && printf "0x0400000a  0 Navigator.firefox  host  Firefox\\n"\nexit 0\n' > "$WMB/wmctrl"; chmod +x "$WMB"/*
sw() { SWAYSOCK=x WAYLAND_DISPLAY=wayland-1 PATH="$WMB:$PATH" picked "$@"; }
x11() { env -u WAYLAND_DISPLAY DISPLAY=:0 PATH="$WMB:$PATH" bash "$E" -n "$@" </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -m1 '→' | sed 's/^ *→ //'; }
check '[[ "$(sw make firefox fullscreen)" == "swaymsg '"'"'[class=\"^Firefox\$\"] fullscreen toggle'"'"'" ]]' "sway: X11 apps are matched by class"
check '[[ "$(sw float foot)" == "swaymsg '"'"'[app_id=\"^foot\$\"] floating toggle'"'"'" ]]' "sway: Wayland apps by app_id"
check '[[ "$(x11 maximize firefox)" == "wmctrl -x -r firefox -b toggle,maximized_vert,maximized_horz" ]]' "x11: maximize with wmctrl"
check '[[ "$(x11 move firefox to workspace 2)" == "wmctrl -x -r firefox -t 1" ]]' "x11: workspaces count from 1"
check '[[ "$(env -u DISPLAY WAYLAND_DISPLAY=wayland-0 XDG_CURRENT_DESKTOP=GNOME bash "$E" fullscreen </dev/null 2>&1)" == *"GNOME on Wayland"* ]]' "GNOME on Wayland says why it can't"
check '[[ "$(picked go to downloads)" != *hyprctl* && "$(picked go to downloads)" != *wmctrl* ]]' "go to X isn't a window request when X isn't a window"
while IFS='|' read -r wl wq ww; do
  : "$ww"
  check '[[ "$(E_LANG=$wl hy picked "$wq")" == "$ww" ]]' "window in $wl: $wq"
done <<'WIN'
es|pon firefox en pantalla completa|hyprctl dispatch focuswindow 'class:^(firefox)$' && hyprctl dispatch fullscreen 0
fr|plein écran|hyprctl dispatch fullscreen 0
ru|разверни окно|hyprctl dispatch fullscreen 1
zh|全屏|hyprctl dispatch fullscreen 0
hi|firefox को फ़ुलस्क्रीन करो|hyprctl dispatch focuswindow 'class:^(firefox)$' && hyprctl dispatch fullscreen 0
ko|firefox 전체 화면으로 해줘|hyprctl dispatch focuswindow 'class:^(firefox)$' && hyprctl dispatch fullscreen 0
pt|coloca firefox em tela cheia|hyprctl dispatch focuswindow 'class:^(firefox)$' && hyprctl dispatch fullscreen 0
ar|اجعل firefox بملء الشاشة|hyprctl dispatch focuswindow 'class:^(firefox)$' && hyprctl dispatch fullscreen 0
WIN

# ── Microsoft Windows (Git Bash): stand-ins for the Windows tools ────────────
WINB="$SANDBOX/winbin"; WINLOG="$SANDBOX/win.log"; mkdir -p "$WINB"; export WINLOG
for t in powershell.exe winget netsh taskkill shutdown rundll32.exe cmd.exe ipconfig explorer.exe clip tasklist netstat; do
  printf '#!/bin/sh\necho "%s $*" >> "$WINLOG"\n' "$t" > "$WINB/$t"
done
printf '#!/bin/sh\necho "C:\\\\Users\\\\me\\\\Downloads"\n' > "$WINB/cygpath"; chmod +x "$WINB"/*
cat > "$WINB/tasklist" <<'TL'
#!/bin/sh
echo "tasklist $*" >> "$WINLOG"
printf '"firefox.exe","1234","Console","1","300 K"\r\n'
TL
chmod +x "$WINB/tasklist"
wn() { E_OS=windows PATH="$WINB:$PATH" "$@"; }
expect_win() { local want="$1"; shift; local got; got=$(wn picked "$@"); if [[ "$got" == "$want" ]]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL  (windows) e %s\n      want: %s\n      got:  %s\n' "$*" "$want" "$got"; fi; }
expect_win "winget install --id Mozilla.Firefox -e --accept-package-agreements --accept-source-agreements && winget install --id VideoLAN.VLC -e --accept-package-agreements --accept-source-agreements"  install firefox and vlc
expect_win "winget install --id OBSProject.OBSStudio -e --accept-package-agreements --accept-source-agreements"  install obs studio
expect_win "winget install some\\ tool --accept-package-agreements --accept-source-agreements"  install some tool
expect_win "winget uninstall --id Discord.Discord -e"          uninstall discord
expect_win "winget upgrade --all --accept-package-agreements --accept-source-agreements"  update everything
expect_win "winget upgrade --all --accept-package-agreements --accept-source-agreements && shutdown /s /t 0"  update everything and shut down
check '[[ "$(echo n | wn bash "$E" search for an app called zoom 2>&1)" != *"Run it?"* ]]' "windows: searching doesn't ask"
expect_win "winget search zoom"                                 search for an app called zoom
expect_win "winget list --id VideoLAN.VLC -e"                    is vlc installed
expect_win "taskkill /IM chrome.exe"                            close chrome
expect_win "taskkill /F /IM spotify.exe"                        force kill spotify
expect_win "rundll32.exe user32.dll,LockWorkStation"           lock the screen
expect_win "shutdown /s /t 600"                                 shutdown in 10 minutes
expect_win "shutdown /r /t 0"                                   restart
expect_win "shutdown /a"                                        cancel shutdown
expect_win "ipconfig"                                           what is my ip
expect_win "ipconfig /flushdns"                                 flush dns
expect_win "netsh wlan show networks"                           show wifi networks
expect_win "start ms-settings:bluetooth"                        open bluetooth settings
expect_win "start ms-settings:windowsupdate"                    install updates
expect_win "start taskmgr.exe"                                  open task manager
expect_win 'explorer.exe C:\Users\me\Downloads'                 open downloads
expect_win "start ms-screenclip:"                               take a screenshot of an area
expect_win "powershell Clear-RecycleBin -Force"                 empty the trash
expect_win "powershell Get-CimInstance Win32_OperatingSystem"   "how much ram do i have"
expect_win "powershell Get-Process | Sort-Object CPU -Descending"  "what's using my cpu"
expect_win "winget install --id Rufus.Rufus -e --accept-package-agreements --accept-source-agreements"  burn linux.iso to usb
expect_win "powershell SetForegroundWindow(firefox), then F11"    make firefox fullscreen
expect_win "powershell ShowWindow(firefox, SW_MAXIMIZE)"          maximize firefox
expect_win "powershell SetForegroundWindow(firefox)"              switch to firefox
expect_win "powershell PostMessage(firefox, WM_CLOSE)"            close the firefox window
check '[[ "$(wn run make spotify fullscreen)" == *"No open window matches spotify"* ]]' "windows: an app with no window says so"
check '[[ "$(wn said go to workspace 2)" == *"doesn'"'"'t do this on Windows yet"* ]]' "windows: workspaces say so"
expect_win "start ms-settings:bluetooth"                        turn on bluetooth
expect_win "winget upgrade"                                     check for updates
expect_win "powershell Get-CimInstance Win32_Battery"           show battery
check '[[ "$(E_OPEN_CMD= wn picked open google.com)" == "start https://google.com >/dev/null 2>&1 &" ]]' "windows: links open with start"
check '[[ "$(picked open google.com)" == "xdg-open https://google.com >/dev/null 2>&1 &" ]]' "open a site without https://"
# "${S}?" ("+?") works with glibc but is an error in Git Bash's regex library
check '! grep -qF "{S}?" "$ROOT"/e "$ROOT"/lib/*.sh && ! grep -qF "{S}*" "$ROOT"/e "$ROOT"/lib/*.sh' "no lazy repeats in patterns (Windows can't read them)"
for q in "install obs studio" "uninstall discord" "update everything" "update everything and restart" "update and shut down" "close chrome" "restart explorer" "empty the trash" "burn linux.iso to usb"; do
  check '[[ "$(echo n | wn bash "$E" $q 2>&1)" == *"Cancelled. Nothing was changed."* ]]' "windows: asks before: $q"
done
expect_win "shutdown /s /t 1800"                               shut down computer in 30 minutes
check '[[ "$(E_LANG=ru wn picked "выключи компьютер через 30 минут")" == "shutdown /s /t 1800" ]]' "windows: shutdown later in Russian"
check '[[ "$(wn said change my hostname to box)" == *"doesn'"'"'t do this on Windows yet"* ]]' "windows: a command that needs sudo says so"
check '[[ "$(wn said show temperature)" == *"doesn'"'"'t do this on Windows yet"* ]]' "windows: a Linux-only request says so"
check '[[ "$(wn said turn on dark mode)" == *"Switches to dark mode."* ]]' "windows: dark mode"
check '[[ "$(wn said close chrome)" == *"the same as clicking its X"* && "$(wn said force kill chrome)" == *"Unsaved work is lost"* ]]' "windows: close and force-close are explained"
: > "$WINLOG"; wn bash "$E" lock </dev/null >/dev/null 2>&1
check 'grep -qxF "rundll32.exe user32.dll,LockWorkStation" "$WINLOG"' "windows: lock runs rundll32"
: > "$WINLOG"; wn bash "$E" flush dns </dev/null >/dev/null 2>&1
check 'grep -qxF "ipconfig /flushdns" "$WINLOG"' "windows: /flags reach the program unchanged"
check '[[ "$(picked install firefox)" != winget* ]]' "Linux doesn't use winget"
check '[[ "$(E_LANG=es wn picked instala firefox)" == "winget install --id Mozilla.Firefox -e"* ]]' "windows: install in Spanish"
check '[[ "$(E_LANG=fr wn picked "ferme chrome")" == "taskkill /IM chrome.exe" ]]' "windows: close in French"
printf '#!/bin/sh\ncat > "%s/wslclip"\n' "$SANDBOX" > "$WINB/clip.exe"; chmod +x "$WINB/clip.exe"; echo "from wsl" > "$SANDBOX/wsl.txt"
(cd "$SANDBOX" && E_OS=wsl PATH="$WINB:$PATH" env -u WAYLAND_DISPLAY -u DISPLAY bash "$E" copy wsl.txt to clipboard </dev/null >/dev/null 2>&1)
check '[[ "$(cat "$SANDBOX/wslclip" 2>/dev/null)" == "from wsl" ]]' "wsl: copy to the clipboard with clip.exe"
check '[[ "$(XDG_CURRENT_DESKTOP=GNOME picked turn on dark mode)" == "gsettings set org.gnome.desktop.interface color-scheme prefer-dark" || -z "$(command -v gsettings)" ]]' "linux: dark mode on GNOME"
check '[[ "$(said turn on dark mode)" != *"Essai"* ]]' "dark mode isn't read as French"

# ── no password for e's sudo commands: a sudo rule, never a stored password ──
npr() { bash -c '_t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$1/lib/settings.sh" 2>/dev/null; shift; "$@"' _ "$ROOT" "$@"; }
NPB="$SANDBOX/npbin"; mkdir -p "$NPB"
for t in pacman reboot poweroff; do printf '#!/bin/sh\nexit 0\n' > "$NPB/$t"; done; chmod +x "$NPB"/*
NPRULE=$(PATH="$NPB:$PATH" npr _np_rule kal)
check '[[ "$NPRULE" == *"kal ALL=(root) NOPASSWD: $NPB/pacman, "*"$NPB/reboot \"\", $NPB/poweroff \"\""* ]]' "the rule names the package manager, and reboot and poweroff with no arguments"
VISUDO=$(command -v visudo || { [ -x /usr/sbin/visudo ] && echo /usr/sbin/visudo; })
: "$NPRULE" "$VISUDO"   # used inside the checks below
check '[[ -z "$VISUDO" ]] || { printf "%s\n" "$NPRULE" > "$SANDBOX/rule"; "$VISUDO" -cqf "$SANDBOX/rule"; }' "sudo accepts the rule"
check '[[ -z "$(cat "$XDG_CONFIG_HOME"/e-ultra/* 2>/dev/null | grep -i pass | grep -vxE "no_password=(yes|no)")" ]]' "no password is ever saved in the config"
if (( EUID == 0 )); then
  check '[[ "$(run ultra set no_password on)" == *"You'"'"'re root"* && "$(run ultra show)" == *"without my password"*off* ]]' "as root: nothing to turn on"
else
  printf '#!/bin/sh\n"$@"\n' > "$NPB/sudo"; chmod +x "$NPB/sudo"
  printf '#!/bin/sh\nexit 0\n' > "$NPB/visudo"; chmod +x "$NPB/visudo"
  nps() { E_SUDOERS_FILE="$SANDBOX/e-ultra.sudoers" PATH="$NPB:$PATH" bash "$E" ultra set no_password "$@" 2>&1; }
  echo n | nps on >/dev/null
  check '[[ ! -e "$SANDBOX/e-ultra.sudoers" ]]' "saying no writes nothing"
  echo y | nps on >/dev/null
  check 'grep -q "NOPASSWD: $NPB/pacman" "$SANDBOX/e-ultra.sudoers" && [[ "$(run ultra show)" == *"without my password"*on* ]]' "saying yes adds the rule"
  nps off >/dev/null
  check '[[ ! -e "$SANDBOX/e-ultra.sudoers" && "$(run ultra show)" == *"without my password"*off* ]]' "off removes the rule"
fi
check '[[ "$(E_OS=windows run ultra set no_password on)" == *"no sudo"* ]]' "windows: says there's no sudo"

# ── app names with a typo ────────────────────────────────────────────────────
# an apt that knows every package except the misspelled ones
TYB="$SANDBOX/typobin"; mkdir -p "$TYB"
printf '#!/bin/sh\ncase "$2" in beleana|firefx) exit 1 ;; esac\nexit 0\n' > "$TYB/apt-cache"; chmod +x "$TYB/apt-cache"
check '[[ "$(PATH="$TYB:$PATH" said install beleana etcher)" == *"Taking \"beleana etcher\" to mean balena etcher"* && "$(PATH="$TYB:$PATH" said install beleana etcher)" != *"beleana etcher."* ]]' "a misspelled two-word app is one app"
check '[[ "$(said install balena etcher)" == *"e burn"* ]]' "no Etcher here: points to e burn"
check '[[ "$(PATH="$TYB:$PATH" picked install firefx)" == *firefox* ]]' "a one-word typo finds the app"
check '[[ "$(PATH="$TYB:$PATH" picked install vlc gimp)" == *"vlc gimp"* ]]' "real packages are not changed"
check '[[ "$(PATH="$TYB:$PATH" said install vim git)" != *"Taking"* ]]' "packages that exist are never \"corrected\""

# ── 1.5: works when the usual tools are missing ──────────────────────────────
# a PATH with only bash and the coreutils basics: no free, uptime, ps, lscpu, awk, sed
BARE="$SANDBOX/bare"; mkdir -p "$BARE"
for t in bash cat head tail sort uniq wc tr cut date mkdir dirname id uname nproc df sleep getconf sha256sum ls grep env; do
  command -v "$t" &>/dev/null && ln -sf "$(command -v "$t")" "$BARE/$t"
done
bare() { PATH="$BARE" bash "$E" "$@" </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
check '[[ "$(bare how much ram do i have)" == *"used of"* ]]'           "memory without free"
check '[[ "$(bare how long has it been running)" == *"minutes"* ]]'     "uptime without uptime"
check '[[ "$(bare processor info)" == *"cores"* ]]'                    "cpu without lscpu"
check '[[ "$(bare about this computer)" == *"used of"* && "$(bare about this computer)" != *"command not found"* ]]' "about without awk or sed"
check '[[ "$(bare what is eating my ram)" == *" MB"* ]]'               "top programs without ps"
check '[[ "$(bare check temperature)" != *"didn"* ]]'                  "temperature never fails"
check '[[ "$(bare uptime)" != *"command not found"* ]]'                "uptime alias without uptime"
check '[[ "$(bare how much ram do i have)" == *"/proc/meminfo  (no free here)"* ]]' "shows where the answer comes from when free is missing"
check 'bash "$E" where am i </dev/null >/dev/null' "a command that worked exits with 0"
NOFREE="$SANDBOX/nofree"; mkdir -p "$NOFREE"; ln -sf "$(command -v bash)" "$NOFREE/bash"
printf '#!/bin/sh\nexit 127\n' > "$NOFREE/smartctl"
mkdir -p "$SANDBOX/fb/a" "$SANDBOX/fb/hollow"; echo same > "$SANDBOX/fb/x"; echo same > "$SANDBOX/fb/a/y"; echo other > "$SANDBOX/fb/z"
evd() { PATH="$BARE" bash -c '_t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$1"; shift; "$@"' _ "$ROOT/lib/everyday.sh" "$@"; }
check '[[ "$(evd _e_count_files "$SANDBOX/fb")" == 3 ]]'                    "count files without find"
check '[[ "$(evd _e_empty_dirs "$SANDBOX/fb")" == "$SANDBOX/fb/hollow" ]]'  "empty folders without find"
check '[[ "$(evd _e_dupes "$SANDBOX/fb" | sort | tr "\n" " ")" == "$SANDBOX/fb/a/y $SANDBOX/fb/x " ]]' "duplicates without find"
check '[[ "$(evd _e_dupes "$SANDBOX/fb/a")" == "No duplicate files found." ]]' "says when there are no duplicates"
check '[[ "$(evd _e_ports)" == *port* || "$(evd _e_ports)" == "Nothing is listening"* ]]' "ports without ss"
# the hint names the package that has the missing program
check '[[ "$(PATH="$BARE" bash -c "source $ROOT/lib/everyday.sh; _e_pkg_for free; _e_pkg_for lscpu; _e_pkg_for nmcli")" == $'"'"'procps\nutil-linux\nnetworkmanager'"'"' ]]' "missing programs map to their packages"
check '[[ "$(PATH="$BARE" bash -c "source $ROOT/lib/everyday.sh; _e_missing_tool \"free -h | grep Mem\"")" == free ]]' "finds the missing program in a command"
check '[[ -z "$(bash -c "source $ROOT/lib/everyday.sh; _e_missing_tool \"cat /etc/hostname\"")" ]]' "nothing missing, no hint"

# ── 2.0: when a website e asks is gone, e asks another ──────────────────────
# a stand-in curl that answers from FAKE_NET: lines of "part of the address|exit code|answer"
CURLS="$SANDBOX/curlstub"; mkdir -p "$CURLS"
cat > "$CURLS/curl" <<'CURL'
#!/bin/bash
url=""; for a in "$@"; do case "$a" in http*) url="$a" ;; esac; done
while IFS='|' read -r part rc ans; do
  [[ -n "$part" && "$url" == *"$part"* ]] || continue
  printf '%b' "$ans"; exit "$rc"
done <<< "${FAKE_NET:-}"
exit 6
CURL
chmod +x "$CURLS/curl"
evc() { PATH="$CURLS:$BARE" bash -c '_t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$1"; shift; "$@"' _ "$ROOT/lib/everyday.sh" "$@"; }
check '[[ "$(FAKE_NET="ipify|0|203.0.113.7\n" evc _e_public_ip)" == 203.0.113.7 ]]' "public ip: another site when ifconfig.me is gone"
check '[[ "$(FAKE_NET="ifconfig.me|0|2001:db8::7" evc _e_public_ip)" == 2001:db8::7 ]]' "public ip: an IPv6 address"
check '[[ "$(FAKE_NET="ifconfig.me|0|<html>gone</html>" evc _e_public_ip)" == *"public IP address"*"online"* ]]' "public ip: a page that isn't an address doesn't count"
check '[[ "$(FAKE_NET="wttr.in|0|Paris: ☀️ +20°C\n" evc _e_weather paris)" == "Paris: ☀️ +20°C" ]]' "weather: from wttr.in"
# shellcheck disable=SC2034  # the checks below read it
W='geocoding-api|0|{"results":[{"id":1,"name":"Paris","latitude":48.85341,"longitude":2.3488}]}
api.open-meteo.com|0|{"current_units":{"temperature_2m":"°C"},"current":{"time":"x","interval":900,"temperature_2m":3.4,"weather_code":3}}'
check '[[ "$(FAKE_NET="$W" evc _e_weather paris)" == "Paris: ☁️ +3°C" ]]' "weather: Open-Meteo when wttr.in is gone"
check '[[ "$(FAKE_NET="wttr.in|0|<html>Unknown location</html>
$W" evc _e_weather paris)" == "Paris: ☁️ +3°C" ]]' "weather: an error page from wttr.in isn't the weather"
check '[[ "$(TZ=Europe/Paris FAKE_NET="$W" evc _e_weather)" == "Paris: ☁️ +3°C" ]]' "weather: no place given: the city of the time zone"
check '[[ "$(FAKE_NET="${W/3.4/-2.6}" evc _e_weather "new york")" == "Paris: ☁️ -3°C" ]]' "weather: below zero, and a place with a space"
check '[[ "$(FAKE_NET= evc _e_weather paris)" == *"weather"*"online"* ]]' "weather: offline says so"
check '[[ "$(FAKE_NET="ovh.net|0|3000000.000 25000000" evc _e_speedtest)" == "Download speed: 24 Mbit/s" ]]' "speed test: another site when Cloudflare is gone"
check '[[ "$(FAKE_NET="cloudflare|28|500000.000 15000000" evc _e_speedtest)" == "Download speed: 4 Mbit/s" ]]' "speed test: a slow line that runs out of time still counts"
check '[[ "$(FAKE_NET="cloudflare|0|9000000.000 2000" evc _e_speedtest)" == *"speed test"*"online"* ]]' "speed test: an error page isn't a speed"
expect "ifconfig.me"                 "what's my public ip"

# ── screen recording ─────────────────────────────────────────────────────────
printf '#!/bin/sh\nexit 0\n' > "$HYB/wf-recorder"; chmod +x "$HYB/wf-recorder"
expect_hy "timeout -s INT 60 wf-recorder -f ~/Videos/Recording-….mp4"   screen record for 1m
expect_hy "timeout -s INT 30 wf-recorder -f ~/Videos/Recording-….mp4"   record my screen for 30 seconds
expect_hy "wf-recorder -f ~/Videos/Recording-….mp4  (Ctrl+C stops it)"  record my screen
check '[[ "$(hy said screen record for 2 minutes)" == *"Records the screen for 2 min and saves it in ~/Videos."* ]]' "recording is explained"
printf '#!/bin/sh\nexit 0\n' > "$WMB/ffmpeg"; chmod +x "$WMB/ffmpeg"
check '[[ "$(x11 screen record for 1m)" == "ffmpeg -f x11grab -i :0 -t 60 ~/Videos/Recording-….mp4" ]]' "x11: records with ffmpeg"
check '[[ "$(PATH="$WMB:$PATH" wn picked screen record for 1m)" == "ffmpeg -f gdigrab -i desktop -t 60 ~/Videos/Recording-….mp4" ]]' "windows: records with ffmpeg"
check '[[ "$(env -u WAYLAND_DISPLAY -u DISPLAY PATH="$BARE" bash "$E" screen record for 1m </dev/null 2>&1)" != *"not sure what you mean"* ]]' "no recorder: says what to install"

while IFS='|' read -r rl rq; do
  check '[[ "$(E_LANG=$rl hy picked "$rq")" == "timeout -s INT 60 wf-recorder -f ~/Videos/Recording-….mp4" ]]' "screen recording in $rl: $rq"
done <<'REC'
es|graba la pantalla por 1 minuto
pt|grava a tela por 1 minuto
fr|enregistre l'écran pendant 1 minute
ru|запиши экран на 1 минуту
zh|录屏 1 分钟
hi|1 मिनट के लिए स्क्रीन रिकॉर्ड करो
ur|1 منٹ کے لیے اسکرین ریکارڈ کرو
ar|سجل الشاشة لمدة 1 دقيقة
bn|1 মিনিট স্ক্রিন রেকর্ড করো
ko|1분 동안 화면 녹화해줘
REC
# Cepro, the desktop helper
CP="$SANDBOX/cepro"; mkdir -p "$CP/bin" "$CP/home/.config/hypr"
printf '#!/bin/sh\n[ "$1" = -c ] && exit 0\necho "$@" >> "%s/started"\n' "$CP" > "$CP/bin/py"; chmod +x "$CP/bin/py"
printf 'monitor=,preferred,auto,1\nbind = SUPER, Q, killactive\n' > "$CP/home/.config/hypr/hyprland.conf"
cp "$CP/home/.config/hypr/hyprland.conf" "$CP/hypr.before"
cep() { HOME="$CP/home" XDG_CONFIG_HOME="$CP/home/.config" XDG_DATA_HOME="$CP/data" DISPLAY=:9 E_CEPRO_PY="$CP/bin/py" bash "$E" "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
check '[[ "$(echo n | cep hello cepro)" == *"Cancelled"* && ! -e "$CP/data/e-ultra/cepro" ]]' "cepro: saying no changes nothing"
check '[[ "$(echo y | cep hello cepro)" == *"Look at the corner"* ]]' "cepro: moves in when you say yes"
sleep 0.5
check '[[ -f "$CP/data/e-ultra/cepro/installed" && "$(cat "$CP/started" 2>/dev/null)" == *"cepro/cepro.py --e"* ]]' "cepro: starts the app"
check 'grep -q "^Exec=.*cepro.py" "$CP/home/.config/autostart/e-ultra-cepro.desktop"' "cepro: starts at login"
check '[[ "$(grep -c "^exec-once = .*cepro.py" "$CP/home/.config/hypr/hyprland.conf")" == 1 ]]' "cepro: starts with Hyprland"
check '[[ "$(cep hello cepro </dev/null)" == *"back"* ]]' "cepro: hello again starts him again"
check '[[ "$(echo n | cep bye cepro)" == *"Cancelled"* && -f "$CP/data/e-ultra/cepro/installed" ]]' "cepro: keeps him if you say no"
check '[[ "$(echo y | cep bye cepro)" == *"Bye"* && ! -e "$CP/data/e-ultra/cepro" && ! -e "$CP/home/.config/autostart/e-ultra-cepro.desktop" ]]' "cepro: bye removes him"
check 'same "$CP/hypr.before" "$CP/home/.config/hypr/hyprland.conf"' "cepro: Hyprland config is back as it was"
check '[[ "$(cep bye cepro </dev/null)" == *"not sure what you mean"* ]]' "cepro: bye before hello is just unknown"
check '[[ "$(echo y | env -u DISPLAY -u WAYLAND_DISPLAY HOME="$CP/home" XDG_DATA_HOME="$CP/data" bash "$E" hello cepro 2>&1)" == *"need a desktop"* ]]' "cepro: needs a desktop"
check '[[ "$(echo y | E_OS=windows APPDATA="$CP/appdata" cep hello cepro)" == *"Look at the corner"* && -f "$CP/appdata/Microsoft/Windows/Start Menu/Programs/Startup/e-ultra-cepro.cmd" ]]' "cepro: windows starts him at login"
check '[[ "$(E_PKG_NAMES=/dev/null picked hello cepro)" == "" ]]' "cepro: a dry run changes nothing"
if command -v python3 >/dev/null; then
  check '[[ "$(python3 "$ROOT/lib/cepro/cepro.py" --selftest 2>&1)" == "cepro ok"* ]]' "cepro: his drawing stays in his window"
fi

# ── 2.0: the brain ───────────────────────────────────────────────────────────
# the brain's own functions, without the rest of e
br() { ( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$ROOT/lib/brain.sh"; "$@" ) 2>&1; }

# words e didn't know: typos, slang, short forms, phrases
check '[[ "$(br _brain_rewrite "instal vlc")" == "install vlc" ]]' "brain: a typo in a word is fixed"
check '[[ "$(br _brain_rewrite "plz instal vlc thx")" == "install vlc" ]]' "brain: filler words go"
check '[[ "$(br _brain_rewrite "yeet vlc")" == "remove vlc" ]]' "brain: slang becomes the word e knows"
check '[[ "$(br _brain_rewrite "throw away notes.txt")" == "remove notes.txt" ]]' "brain: phrases are words too"
check '[[ "$(br _brain_rewrite "instal ~/Downloads/App-1.2.deb")" == "install ~/Downloads/App-1.2.deb" ]]' "brain: paths and names keep their spelling"
check '[[ "$(br _brain_rewrite "hw much memmory do i hav")" == "how much memory do i have" ]]' "brain: several typos at once"
check '[[ "$(br _brain_rewrite "purple elephant")" == "purple elephant" ]]' "brain: real words are left alone"
check '[[ "$(br _brain_rewrite "turn off the wi fi")" == "turn off the wifi" ]]' "brain: split words are joined"
check '[[ "$(br _brain_rewrite "whats ur ip")" == "what is my ip" ]]' "brain: chat shorthand"
check '[[ "$(br _brain_rewrite "make a link to notes.txt called n")" == "make a link to notes.txt called n" && "$(br _brain_rewrite "add a user named u")" == "add a user named u" ]]' "brain: a name after called or named stays as typed"
expect "ln -s Documents/notes.txt n"     "create a link to Documents/notes.txt called n"
expect "nmcli --ask device wifi connect homenet"  "join wifi homenet"
expect "nmcli --ask device wifi connect homenet"  "join the wifi network homenet"
expect "apt-get install -y vlc"          "instal vlc"
expect_says "Reading that as: install vlc" "instal vlc"
expect "apt-get remove -y vlc"           "uninstal vlc"
expect "apt-get remove -y vlc"           "yeet vlc"
expect "free -h"                         "hw much memmory do i hav"
expect "/sys/class/power_supply"         "chek the batery"
expect "reboot"                          "plz restat the pc"
expect "wpctl, pactl or amixer"          "turn the vol up"
expect "grim, gnome-screenshot"          "tke a screnshot"
expect "/sys/class/thermal"              "whats the temprature"
expect "nmcli radio wifi off"            "turn off the wi fi"
expect "notes.txt"                       "throw away notes.txt"
expect_not "Reading that as"             "how much ram"
expect_says "not sure what you mean"     "purple elephant"
# a guess that changes something is asked about first; one that only shows runs
says "Run it?"                           turn the vol up
check '[[ "$(run hw much memmory do i hav)" != *"Run it?"* ]]' "brain: a guess that only shows runs right away"

# what may run without asking (lib/raw.sh)
check 'br _e_readonly "ls -la /tmp"'                             "readonly: ls only shows"
check '! br _e_readonly "rm -rf /tmp/x"'                         "readonly: rm changes things"
check '! br _e_readonly "cat a > b"'                             "readonly: writing a file changes things"
check 'br _e_readonly "journalctl -n 50 --no-pager 2>/dev/null || tail -50 /var/log/syslog 2>/dev/null"' "readonly: reading logs only shows"
check '! br _e_readonly "find . -name x -delete"'                "readonly: find -delete changes things"
check 'br _e_readonly "systemctl status nginx"'                  "readonly: a service status only shows"
check '! br _e_readonly "systemctl restart nginx"'               "readonly: restarting a service changes things"
check '! br _e_readonly "sudo ls"'                               "readonly: sudo never runs without asking"
check 'br _e_readonly "curl -s wttr.in"'                         "readonly: reading a page only shows"
check '! br _e_readonly "curl -o x https://example.com"'         "readonly: saving a download changes things"
check '! br _e_readonly "env rm -rf x"'                          "readonly: env runs the command after it"
check '! br _e_readonly "command rm x"'                          "readonly: command runs the command after it"
check 'br _e_readonly "command -v ls"'                           "readonly: command -v only shows"
check '! br _e_readonly "ip link set eth0 down"'                 "readonly: ip can change the network"
check 'br _e_readonly "ip -br a"'                                "readonly: ip a only shows"
check '! br _e_readonly "hostname newname"'                      "readonly: hostname with a name sets it"
check 'br _e_readonly "hostname -I"'                             "readonly: hostname -I only shows"
check '! br _e_readonly "date -s 10:00"'                         "readonly: date -s sets the clock"
check 'br _e_readonly "date +%H:%M"'                             "readonly: date only shows"
check '! br _e_readonly "git remote add origin x"'               "readonly: git remote add changes things"
check 'br _e_readonly "git remote -v"'                           "readonly: git remote -v only shows"
check '! br _e_readonly "sort -o out.txt in.txt"'                "readonly: sort -o writes a file"
check 'br _e_readonly "docker ps"'                               "readonly: docker ps only shows"
check '! br _e_readonly "docker rm x"'                           "readonly: docker rm changes things"
check 'br _e_readonly "gcc --version"'                           "readonly: --version only shows"

# the command dictionary: commands found by what they do, blanks filled from your words
touch "$HOME/a.txt" "$HOME/b.txt" "$HOME/run.sh" "$HOME/my notes.txt"
expect "wc -w notes.txt"                          "count words in notes.txt"
expect "wc -l notes.txt"                          "how many lines are in notes.txt"
expect_says "Counts the words in notes.txt."      "count words in notes.txt"
expect "lspci"                                    "show me pci stuff"
expect "stat -c %U notes.txt"                     "who owns notes.txt"
expect "diff a.txt b.txt"                         "compare a.txt and b.txt"
expect "ffmpeg -i clip.mp4 -vn clip.mp3"          "convert clip.mp4 to mp3"
expect "ffmpeg -i clip.mp4 -vf fps=12"            "turn clip.mp4 into a gif"
expect "chmod +x run.sh"                          "make run.sh executable"
expect "fuser -k 3000/tcp"                        "kill whatever is on port 3000"
expect "getent hosts google.com"                  "whats the ip of google.com"
expect "timedatectl set-timezone Europe/Berlin"   "change timezone to Europe/Berlin"
expect "timedatectl list-timezones"               "list all timezones"
expect "ln -s notes.txt mynotes"                  "make a symlink to notes.txt called mynotes"
expect "shuf -i 1-50 -n 1"                        "random number up to 50"
expect "systemd-analyze blame"                    "why is my boot slow"
expect "useradd -m bob"                           "add user bob"
expect "usermod -aG docker"                       "add me to the docker group"
expect "userdel bob"                              "delete user bob"
# "remove" uninstalls a package, but not a user account
expect "userdel bob"                              "remove user bob"
expect "userdel bob"                              "remove the user account bob"
check '[[ "$(picked delete photos)" != *userdel* && "$(picked delete the cache)" != *userdel* && "$(picked wipe xyzzy)" != *userdel* ]]' "a word e doesn't know isn't taken for a user to delete"
# one of the command's own words is enough with a file it fits
expect "ln -s notes.txt mylink"                    "symlink notes.txt mylink"
expect "grep -n -- todo notes.txt"                "search for todo in notes.txt"
expect "wc -w my\\ notes.txt"                     'count words in "my notes.txt"'
expect "wc -w <file>"                             "count the words in my file"
expect "find . -xtype l"                          "find broken links"
expect " -empty "                                 "find empty files in downloads"
expect_says "A few commands fit"                  "convert clip.mp4"
expect_says "not sure what you mean"              "count the stars in the sky"
says "1 notes.txt"                                count words in notes.txt
says "Run it?"                                    make run.sh executable
# a file or folder here with the same name as a word you say: the word still counts
mkdir -p "$SANDBOX/named/words" "$SANDBOX/named/src"
: > "$SANDBOX/named/lines"; : > "$SANDBOX/named/todo"; echo hi > "$SANDBOX/named/notes.txt"
cd "$SANDBOX/named" || exit 1
expect "wc -w notes.txt"                          "count the words in notes.txt"
expect_not "A few commands fit"                   "count the words in notes.txt"
expect "wc -l notes.txt"                          "count the lines in notes.txt"
expect "find src -type f"                         "count files in src"
expect "wc -l todo"                               "count lines in todo"
expect "grep -n -- todo notes.txt"                "search for todo in notes.txt"
cd "$HOME" || exit 1

# ── 2.0: commands typed as in a terminal ────────────────────────────────────
cd "$HOME" || exit 1
# stand-ins, so these don't depend on what this machine has
RAWB="$SANDBOX/rawbin"; mkdir -p "$RAWB"
for t in nmcli lsblk docker pacman fakeapp ping; do printf '#!/bin/sh\nexit 0\n' > "$RAWB/$t"; chmod +x "$RAWB/$t"; done
# the release runs these tests on bare Arch and Fedora, which lack some of these
for t in git man apt sudo which; do
  command -v "$t" >/dev/null || { printf '#!/bin/sh\nexit 0\n' > "$RAWB/$t"; chmod +x "$RAWB/$t"; }
done
PATH="$RAWB:$PATH"
printf 'hello\n' > "$HOME/raw.txt"
printf '/dev/sdz2 / ext4 rw 0 0\n' > "$SANDBOX/rawmounts"
mkdir -p "$HOME/.local/share/applications"
printf '[Desktop Entry]\nName=Fake App\nExec=fakeapp %%U\nType=Application\n' > "$HOME/.local/share/applications/fakeapp.desktop"
rm -f "$XDG_CACHE_HOME/e-ultra/apps.tsv"
# with options, sudo or shell symbols it can only be a command: e runs it as typed
expect "ls -la"                                   ls -la
expect "find . -name x"                           find . -name x
expect "df -h"                                    df -h
expect "kill -9 $SLEEPER"                         kill -9 "$SLEEPER"
expect "ping -c 3 example.com"                    ping -c 3 example.com
expect "du -sh ."                                 du -sh .
expect_not "comprends"                            du -sh .
expect "apt update"                               sudo apt update
expect 'grep foo\ bar raw.txt'                    grep "foo bar" raw.txt
expect "ls | wc -l"                               "ls | wc -l"
expect 'find . -name \*.txt'                      find . -name '*.txt'
expect "apt-get install -y vlc"                   sudo install vlc
# by name, when no rule knew what it meant
expect "lsblk"                                    lsblk
expect "git stash"                                git stash
expect "nmcli dev wifi"                           nmcli dev wifi
expect "getent hosts google.com"                  ip of google.com
expect "cat raw.txt"                              cat raw.txt
expect "man ls"                                   man ls
expect "which bash"                               which bash
expect "touch new.txt"                            touch new.txt
expect "echo hello there"                         echo hello there
expect_says "not sure what you mean"              cat
# cd, export and alias change the shell you type in, and e runs in its own
expect_says "only works in your own terminal"     cd ..
expect_says "cd ~/Downloads"                      cd to downloads
mkdir -p "$HOME/My Files"
expect_says 'cd ~/My\ Files'                      cd my files
rmdir "$HOME/My Files"
expect_says "only works in your own terminal"     export FOO=1
expect_says "only works in your own terminal"     alias ll=ls
printf '#!/bin/sh\nexit 0\n' > "$RAWB/cd"; chmod +x "$RAWB/cd"
check '! br _e_runnable cd'                       "raw: cd never runs, even where /usr/bin/cd exists"
expect_says "only works in your own terminal"     cd /tmp
rm -f "$RAWB/cd"
# what e knows better: names for kill, installs for any package manager, apps
if command -v pkill >/dev/null; then
expect_says "Nothing called firefox is running"   kill -9 firefox
else
expect_says "needs pkill"                         kill -9 firefox
fi
expect "kill $SLEEPER"                            kill "$SLEEPER"
expect "apt-get install -y vlc"                   apt install vlc
expect "apt-get install -y vlc"                   pacman -S vlc
expect "apt update"                               apt update
check 'br _e_needs_root apt update'               "raw: apt update needs admin rights"
check '! br _e_needs_root apt search'             "raw: apt search doesn't"
check '! br _e_needs_root pacman -Ss'             "raw: pacman -Ss doesn't"
# the app list is built while e matches with globbing off: it must still find the apps
rm -f "$XDG_CACHE_HOME/e-ultra/apps.tsv"
expect "nohup fakeapp"                            open fakeapp
expect "nohup fakeapp"                            fakeapp
# a typo in a command's name
expect "git status"                               gti status
expect "lsblk"                                    lsbk
expect_says "Reading that as: lsblk"              lsbk
expect "docker ps"                                dokcer ps
# what e won't run, and what it warns about first (dry runs: nothing runs here)
expect_says "e won't run this"                    rm -rf /
expect_says "e won't run this"                    rm -rf "$HOME"
expect_says "e won't run this"                    rm -rf .
expect_says "e won't run this"                    'rm -rf ~/*'
expect_says "e won't run this"                    sudo rm -rf --no-preserve-root /tmp/x
expect_says "e won't run this"                    ':(){ :|:& };:'
expect_says "e won't run this"                    chmod -R 777 /
expect_says "e won't run this"                    mv "$HOME" /tmp/elsewhere
E_PROC_MOUNTS="$SANDBOX/rawmounts" expect_says "e won't run this" dd if=/dev/zero of=/dev/sdz
E_PROC_MOUNTS="$SANDBOX/rawmounts" expect_says "Erases everything on /dev/sdy" dd if=x.iso of=/dev/sdy
expect_says "Deletes build and everything in it"  rm -rf build
expect_not "won't run"                            rm -rf '*'
expect_says "Replaces what is in raw.txt"         "echo hi > raw.txt"
expect_says "Runs a script from the internet"     "curl -s https://example.com/x.sh | sh"
expect_says "Throws away changes"                 git reset --hard
# what only shows runs at once; the rest asks first
check 'run echo hello | grep -qx hello'           "raw: echo runs and says hello"
check '[[ "$(run echo hello)" != *"Run it?"* ]]'  "raw: a command that only shows runs at once"
says "Run it?"                                    touch new.txt
check '[[ ! -e "$HOME/new.txt" ]]'                "raw: no answer, nothing done"
check '[[ "$(run grep zzz raw.txt)" != *"didn"* ]]' "raw: grep finding nothing is not an error"
check '[[ "$(run run echo hi)" == *hi* && "$(run run echo hi)" != *"Run it?"* ]]' "raw: e run runs a command that only shows at once"

# a package manager this computer doesn't have, from a guide for another Linux:
# e reads it as the same request in words ("sudo apt install vlc" on Arch)
absent() { local t; for t; do command -v "$t" >/dev/null && return 1; done; return 0; }
if absent zypper; then
pk expect "pacman -S --needed --noconfirm vlc"          sudo zypper install vlc
pk expect_says "This computer uses pacman, not zypper"  sudo zypper install vlc
pk expect_says "Reading that as: install vlc gimp"      sudo zypper in -y vlc gimp
pk expect "pacman -Rns --noconfirm vlc"                 sudo zypper rm vlc
pk expect "pacman -Syu --noconfirm"                     sudo zypper dup
pk expect "pacman -Ss vlc"                              zypper se vlc
pk expect "pacman -S --needed --noconfirm vlc"          "sudo zypper refresh && sudo zypper install -y vlc"
pk expect "pacman -Syu --noconfirm"                     "sudo zypper ref; sudo zypper up"
# what e can't change for this computer: it says so, and keeps it in e --misses
pk expect_says "but not this"                           sudo zypper addrepo https://example.com/r r
pk expect_not "→"                                       sudo zypper addrepo https://example.com/r r
check '[[ "$(run --misses)" == *"zypper addrepo"* ]]'   "foreign package manager: what e can't change is kept in e --misses"
pk expect_says "but not this"                           "sudo zypper ref && sudo zypper addrepo https://example.com/r r"
# more than one request: e says what each one is, to run one at a time
pk expect_says "e uninstall vlc"                        "sudo zypper rm vlc && sudo zypper in mpv"
pk expect_says "e install mpv"                          "sudo zypper rm vlc && sudo zypper in mpv"
pk expect_not "→"                                       "sudo zypper rm vlc && sudo zypper in mpv"
# a sentence that only starts with its name is still a sentence
expect_not "This computer uses"                         zypper is a package manager
fi
if absent apt-get apt-cache; then   # every Linux but Debian and Ubuntu
pk expect "pacman -S --needed --noconfirm vlc"          sudo apt-get install -y vlc
pk expect_says "This computer uses pacman, not apt-get" sudo apt-get install vlc
pk expect "pacman -S --needed --noconfirm vlc"          "sudo apt-get update && sudo apt-get install -y vlc"
pk expect "pacman -Syu --noconfirm"                     "sudo apt-get update && sudo apt-get upgrade -y"
pk expect "pacman -Rns --noconfirm vlc"                 sudo apt-get purge vlc
pk expect "pacman -Ss vlc"                              apt-cache search vlc
pk expect_says "but not this"                           sudo apt-get install ./thing.deb
fi
if absent dnf; then
expect "apt-get install -y vlc"                         sudo dnf install -y vlc
expect_says "This computer uses apt, not dnf"           sudo dnf install vlc
expect "apt-get remove -y vlc && apt-get install -y vlc" sudo dnf reinstall vlc
expect "apt-get update && apt-get upgrade -y"           sudo dnf upgrade --refresh
expect "apt-mark showmanual"                            dnf list installed
expect "apt-get autoremove -y"                          sudo dnf autoremove
expect "apt-get clean"                                  sudo dnf clean all
expect_says "e update everything"                       "sudo dnf check-update; sudo dnf upgrade -y && sudo dnf autoremove -y"
expect_says "e remove unused packages"                  "sudo dnf check-update; sudo dnf upgrade -y && sudo dnf autoremove -y"
fi
absent apk && pk expect "pacman -S --needed --noconfirm vlc"          apk add vlc
absent xbps-install && pk expect "pacman -S --needed --noconfirm vlc" sudo xbps-install -S vlc
absent snap && expect "apt-get install -y vlc"                        sudo snap install vlc --classic
# an Arch helper that isn't installed, on Arch: the same request, no note
if absent paru; then
pk expect "pacman -S --needed --noconfirm vlc"          paru -S vlc
pk expect_not "This computer uses"                      paru -S vlc
fi
absent yay && expect_says "This computer uses apt, not yay"           yay -S vlc

# ── 2.0: commands that aren't installed yet ─────────────────────────────────
# a project's instructions say "make install", and make isn't on this computer:
# e offers to install the package that has it, then runs what you typed
NOT="$SANDBOX/notools"; mkdir -p "$NOT"
_gone=" make cmake meson ninja gcc g++ cc clang npm npx node yarn pnpm cargo rustc rustup go gofmt pip pip3 pipx python python3 docker docker-compose podman flatpak git gem bundle composer zzz-cli btop serve fd "
IFS=: read -ra _pd <<< "$PATH"
for d in "${_pd[@]}"; do
  for f in "$d"/*; do
    b="${f##*/}"
    [[ -f "$f" && -x "$f" && ! -e "$NOT/$b" && "$_gone" != *" $b "* ]] && ln -s "$f" "$NOT/$b"
  done
done
printf '%s\n' make cmake gcc npm yarn rust go python python-pip docker docker-compose git btop rubygems > "$SANDBOX/cmdpkgs.txt"
gone() { PATH="$NOT" E_PKG_MGR=pacman E_PKG_NAMES="$SANDBOX/cmdpkgs.txt" "$@"; }
gone_apt() { PATH="$NOT" E_PKG_MGR=apt E_PKG_NAMES="$SANDBOX/cmdpkgs.txt" "$@"; }
gone expect "pacman -S --needed --noconfirm make && make install"                 make install
gone expect_says "make isn't installed"                                            make install
gone expect "pacman -S --needed --noconfirm make && make"                         make
gone expect "pacman -S --needed --noconfirm make && make -j4"                     make -j4
if (( EUID )); then gone expect_says "make && sudo make install"                   sudo make install
else gone expect "pacman -S --needed --noconfirm make && make install"            sudo make install; fi
gone expect "pacman -S --needed --noconfirm rust && cargo build --release"        cargo build --release
gone expect "pacman -S --needed --noconfirm npm && npm install -g yarn"           npm install -g yarn
gone expect_not "nm install"                                                       npm install -g yarn
gone expect "pacman -S --needed --noconfirm docker docker-compose && systemctl enable docker && systemctl start docker && docker compose up -d" docker compose up -d
gone expect_not "dockerd"                                                          docker compose up -d
gone expect "pacman -S --needed --noconfirm gcc && gcc main.c -o main"            gcc main.c -o main
gone expect "pacman -S --needed --noconfirm cmake && cmake .."                    cmake ..
gone expect "pacman -S --needed --noconfirm python-pip && pip install requests"   pip install requests
gone expect "pacman -S --needed --noconfirm go && go install github.com/x/y@latest" go install github.com/x/y@latest
gone expect "pacman -S --needed --noconfirm yarn && yarn add react"               yarn add react
gone expect "pacman -S --needed --noconfirm git && git clone https://github.com/a/b" git clone https://github.com/a/b
gone expect "pacman -S --needed --noconfirm git && git stash pop"                    git stash pop
# git has no command called undo: that's a request about git
gone expect "git reset --soft HEAD~1"                                               git undo last commit
gone expect_not "git undo"                                                          git undo last commit
# "make run.sh executable" asks for chmod: make takes targets, files and settings
touch "$HOME/run.sh"
gone expect "chmod +x run.sh"                                                       make run.sh executable
gone expect "chmod +x run.sh"                                                       "make run.sh executable"
gone expect "pacman -S --needed --noconfirm make && make clean"                     make clean
gone expect "pacman -S --needed --noconfirm make && make CC=clang"                  make CC=clang
# questions about a program don't install it
gone expect_not "pacman -S"                                                         git version
gone expect_not "pacman -S"                                                         is git installed
gone expect "pacman -S --needed --noconfirm python && python3 -m venv .venv"      python3 -m venv .venv
gone expect "pacman -S --needed --noconfirm rubygems && gem install rails"        gem install rails
gone expect "pacman -S --needed --noconfirm composer && composer install"         composer install
gone expect "pacman -S --needed --noconfirm rust && cargo run"                    cargo run
gone expect "pacman -S --needed --noconfirm flatpak && flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo && flatpak install flathub org.gimp.GIMP" flatpak install flathub org.gimp.GIMP
# not in e's list, but a package has the command's name
gone expect "pacman -S --needed --noconfirm btop && btop"                         btop
# no package has it: e says so (in English, though -o is a Portuguese word) and what to try
gone expect_says "zzz-cli isn't installed"                                         zzz-cli --init -o out
gone expect_says "e install zzz-cli"                                               zzz-cli --init -o out
gone expect_says "serve isn't installed"                                           serve -o build
gone expect_not "Não"                                                              serve -o build
# other package managers, and names that differ there
gone_apt expect "apt-get install -y make && make install"                         make install
gone_apt expect "apt-get install -y python-is-python3 && python main.py"          python main.py
gone_apt expect "apt-get install -y golang-go && go build"                        go build
gone_apt expect_says "yarn isn't installed"                                        yarn add react
# words, not commands, stay words
gone expect "mkdir -pv test"                                                       make a folder called test
gone expect "touch gone-notes.txt"                                                 make a new file called gone-notes.txt
for s in "make the text bigger" "go home" "go to downloads" "docker is not working" "pip is broken" "make a game"; do
  check '[[ "$(gone said $s)" != *"isn'"'"'t installed"* ]]' "\"$s\" stays a sentence"
done
# installed, these are commands too, though their names are English words
HAVE="$SANDBOX/havebin"; mkdir -p "$HAVE"
for t in make go cargo yarn gem bundle composer; do printf '#!/bin/sh\nexit 0\n' > "$HAVE/$t"; chmod +x "$HAVE/$t"; done
have() { PATH="$HAVE:$PATH" "$@"; }
have expect "make install"                                                         make install
have expect "go build"                                                             go build
have expect "go install github.com/x/y@latest"                                     go install github.com/x/y@latest
have expect "cargo build"                                                          cargo build
have expect "yarn add react"                                                       yarn add react
have expect "gem install rails"                                                    gem install rails
have expect "bundle install"                                                       bundle install
have expect "composer install"                                                     composer install
have expect "mkdir -pv test"                                                       make a folder called test
have expect "chmod +x run.sh"                                                      make run.sh executable
have expect "make docs"                                                            make docs
check '[[ "$(have picked go home)" != "go home" ]]'                                "go home isn't the go command"
check '[[ "$(have picked make a game)" != "make a game" ]]'                        "make a game isn't the make command"

# ── 2.0: installing anything ────────────────────────────────────────────────
# every package this pretend system has, instead of asking apt
printf '%s\n' firefox thunderbird vlc mpv kdenlive shotcut openshot-qt gimp krita pinta \
  python3-numpy python3-requests bind9-dnsutils net-tools nano nana htop > "$SANDBOX/pkgs.txt"
PN="$SANDBOX/pkgs.txt"
# a kind of app: e offers a few good ones
E_PKG_NAMES="$PN" expect "e install kdenlive"          install a video editor
E_PKG_NAMES="$PN" expect_says "A few apps fit"         install a video editor
E_PKG_NAMES="$PN" expect_says "e install shotcut"      install a video editor
E_PKG_NAMES="$PN" expect "e install kdenlive"          install video editing software
E_PKG_NAMES="$PN" expect "e install kdenlive"          get me a video editor
E_PKG_NAMES="$PN" expect "e install kdenlive"          i need something to edit videos
E_PKG_NAMES="$PN" expect "e install kdenlive"          install an app to edit videos
E_PKG_NAMES="$PN" expect "e install gimp"              install photoshop
E_PKG_NAMES="$PN" expect_says "isn't made for Linux"   install photoshop
E_PKG_NAMES="$PN" expect "libreoffice"                 install microsoft office
E_PKG_NAMES="$PN" expect_says "Chromium"              get me a browser
E_PKG_NAMES="$PN" expect_not "A few apps fit"          get my email
E_PKG_NAMES="$PN" expect "e install gimp"              i want to edit photos
E_PKG_NAMES="$PN" expect "e install kdenlive"          video editor
E_PKG_NAMES="$PN" expect_says "Teams isn't made for Linux" install teams
# words around the name aren't part of it
E_PKG_NAMES="$PN" expect "apt-get install -y firefox"  install the latest version of firefox
E_PKG_NAMES="$PN" expect "apt-get install -y vlc"      install an app called vlc
E_PKG_NAMES="$PN" expect "apt-get install -y vlc"      install vlc media player
E_PKG_NAMES="$PN" expect "apt-get install -y vlc"      download vlc
E_PKG_NAMES="$PN" expect_not "apt-get"                  download the report
# not in this system's packages: Flathub has it, or on Arch the AUR
printf '#!/bin/sh\ncase "$1" in remotes) echo flathub ;; search) [ "$3" = postman ] && printf "com.getpostman.Postman\\tPostman\\n" ;; esac\nexit 0\n' > "$RAWB/flatpak"
printf '#!/bin/sh\n[ "$1" = -Si ] && [ "$2" = yay-only-app ] && exit 0\nexit 1\n' > "$RAWB/yay"
chmod +x "$RAWB/flatpak" "$RAWB/yay"
E_PKG_NAMES="$PN" expect "flathub com.getpostman.Postman" install postman
E_PKG_NAMES="$PN" expect_says "Flathub has it"         install postman
E_PKG_NAMES="$PN" expect_says "Can't find zzqxw"       install zzqxw
E_PKG_MGR=pacman E_PKG_NAMES="$PN" expect "yay-only-app" install yay-only-app
E_PKG_MGR=pacman E_PKG_NAMES="$PN" expect_says "the AUR has it" install yay-only-app
rm -f "$RAWB/flatpak" "$RAWB/yay"
# "get a screenshot" takes one; it isn't asking for a screenshot app
expect_says "Takes a screenshot"                        get a screenshot
expect_says "Takes a screenshot"                        i need a screenshot
# one you have already: e opens it
printf '#!/bin/sh\nexit 0\n' > "$RAWB/vlc"; chmod +x "$RAWB/vlc"
E_PKG_NAMES="$PN" expect "e open vlc"                  install a video player
E_PKG_NAMES="$PN" expect_says "VLC (installed)"        install a video player
rm -f "$RAWB/vlc"
# a single app by name still installs at once
E_PKG_NAMES="$PN" expect "apt-get install -y vlc"      install vlc
# a command that comes in a package with another name
E_PKG_NAMES="$PN" expect "apt-get install -y bind9-dnsutils" install dig
E_PKG_NAMES="$PN" expect "apt-get install -y net-tools" install ifconfig
# a Python library is its python3- package
E_PKG_NAMES="$PN" expect "apt-get install -y python3-numpy" install numpy
E_PKG_NAMES="$PN" expect_says 'Taking "numpy" to mean python3-numpy' install numpy
# a typo in any package's name
E_PKG_NAMES="$PN" expect "apt-get install -y thunderbird" install thunderbrid
E_PKG_NAMES="$PN" expect_says 'Taking "thunderbrid" to mean thunderbird' install thunderbrid
# two names as close: e asks which one
E_PKG_NAMES="$PN" expect_says "Did you mean: nana, nano" install nanu
E_PKG_NAMES="$PN" expect_not "apt-get"                  install nanu
# nothing close: e says so
E_PKG_NAMES="$PN" expect_says "Can't find zzqxw"       install zzqxw
check '[[ "$(source "$ROOT/lib/pkgnames.sh"; source "$ROOT/lib/raw.sh"; E_PKG_NAMES="$PN" _pkg_near thunderbrid)" == thunderbird ]]' "install: thunderbrid is near thunderbird"
check '[[ -z "$(source "$ROOT/lib/pkgnames.sh"; source "$ROOT/lib/raw.sh"; E_PKG_NAMES="$PN" _pkg_near zzqxw)" ]]' "install: nothing is near zzqxw"
# a package e knows by name that this system doesn't have (renamed since, moved
# to the AUR, or in a repository that isn't turned on): Flathub's copy instead
E_PKG_NAMES="$PN" expect "flathub com.obsproject.Studio"           install obs
E_PKG_NAMES="$PN" expect_says "Flathub has it"                     install obs
E_PKG_MGR=pacman E_PKG_NAMES="$PN" expect "flathub com.discordapp.Discord" install discord
# no other place has it: the package manager says what's wrong
E_PKG_MGR=pacman E_PKG_NAMES="$PN" expect "pacman -S --needed --noconfirm nodejs" install node
# never another package that happens to have the program's name: on Debian,
# "ninja", "node" and "docker" were once other programs
printf '%s\n' ninja > "$SANDBOX/renamed.txt"
check '[[ "$(source "$ROOT/lib/pkgnames.sh"; E_PKG_MGR=apt E_PKG_NAMES="$SANDBOX/renamed.txt" _cmd_pkg ninja)" == ninja-build ]]' "a program's package isn't swapped for one with its name"

# ── 2.0: asking an AI when nothing else fits ────────────────────────────────
# made-up words aren't packages here (the stand-in apt-cache knows every name),
# so e doesn't offer to install a program called florp
export E_PKG_NAMES="$PN"
# a stand-in AI: it gets the question as its one argument and answers by what
# the request says
cat > "$SANDBOX/myai" <<'AI'
#!/bin/sh
case "$1" in
  *florp*)    printf '```bash\nls -la\n```\n' ;;
  *quib*)     echo 'echo kept-your-words' ;;
  *glorx\ every*) echo 'rm -rf /' ;;
  *snarf*)    echo '_zz; rm -rf /' ;;
  *plinth*)   echo "no network" >&2; exit 1 ;;
  *frobnicate*) printf 'Here is the command you need:\n\nfind . -name "*.png"\n\nIt lists every PNG file below this folder.\n' ;;
  *quux*)     printf '```\nmkdir -p out\ncp *.txt out/\n```\n' ;;
  *blorf*)    echo 'zzqxtool --go' ;;
  *grommet*)  echo 'touch ai-made.txt' ;;
  *snood*)    case "$1" in *apt*) echo 'echo knows-apt' ;; *) echo NONE ;; esac ;;
  *thermo*)   echo 'cat /sys/class/thermal/thermal_zone*/temp' ;;
  *)          echo NONE ;;
esac
AI
chmod +x "$SANDBOX/myai"
export E_ULTRA_AI_CMD="$SANDBOX/myai"
# the setting: ask first (the default), yes, or no
says "ask first"                                  ultra show
says "takes one of: ask, yes, no"                 ultra set ai_help maybe
says "off"                                        ultra set ai_help off
run ultra set ai_help yes >/dev/null
# e asks the AI, shows what it wrote and who wrote it
expect "ls -la"                                   florp the blarg
expect_says "Asking myai"                         florp the blarg
expect_says "Written by myai"                     florp the blarg
# the AI gets your own words, not e's guess at a typo
expect "echo kept-your-words"                     zorch the quib
# it knows which package manager this system has
expect "echo knows-apt"                           snood the pkgmgr
# an answer with words around the command: just the command
expect 'find . -name "*.png"'                     frobnicate the wibble
# e's stand-ins for missing tools don't replace what the AI wrote
expect "cat /sys/class/thermal/thermal_zone*/temp" zorch the thermo
# a few lines in a code block become one command
expect "mkdir -p out && cp *.txt out/"            quux the zarf
# the AI has no command for it, or doesn't answer
expect_says "didn't find a command"               zorch the nothing
expect_not "→"                                    zorch the nothing
expect_says "didn't answer"                       plinth the wug
# e's own limits still hold
expect_says "e won't run this"                    glorx everything
expect_says "e won't run this"                    snarf the glorx
# a program it needs isn't installed: e installs it first
printf 'zzqxtool\n' > "$SANDBOX/aipkgs.txt"
E_PKG_NAMES="$SANDBOX/aipkgs.txt" expect "apt-get install -y zzqxtool && zzqxtool --go" blorf the zing
E_PKG_NAMES="$SANDBOX/aipkgs.txt" expect_says "Installs zzqxtool first" blorf the zing
# nothing an AI wrote runs without a yes, even a command that only shows something
says "Run it?"                                    grommet the vex
check '[[ ! -e "$HOME/ai-made.txt" ]]'            "ai: nothing runs without a yes"
says "Run it?"                                    florp the blarg
# you said no to e's guess: then e asks the AI
check '[[ "$(run florp lost)" == *"Asking myai"* ]]' "ai: asked after you turn down e's guess"
# ask first: without an answer, e doesn't ask the AI
run ultra set ai_help ask >/dev/null
expect_says "Ask myai for a command?"             florp the blarg
expect_not "Asking myai"                          florp the blarg
# off: e never asks on its own, but "e ai ..." still does
run ultra set ai_help no >/dev/null
expect_not "myai"                                 florp the blarg
expect_says "not sure what you mean"              florp the blarg
expect "ls -la"                                   ai florp the blarg
run ultra set ai_help ask >/dev/null
# no AI on this computer: e says how to get one
check '[[ "$(E_ULTRA_AI_CMD= PATH="$SANDBOX/bin:/usr/bin:/bin" bash "$E" florp the blarg </dev/null 2>&1)" == *"e install claude code"* ]]' "ai: with none installed, says how to get one"
unset E_ULTRA_AI_CMD
# the command in what an AI says, however it says it
aip() {
  local want="$1" reply="$2" got
  got=$( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$ROOT/lib/raw.sh"; source "$ROOT/lib/ai.sh"; shopt -s nocasematch; _ai_pick "$reply" && printf '%s' "$_AI_CMD" )
  if [[ "$got" == "$want" ]]; then pass=$((pass+1))
  else fail=$((fail+1)); printf 'FAIL  ai answer %q\n      want: %s\n      got:  %s\n' "$reply" "$want" "$got"; fi
}
aip "sudo apt install vlc"        $'```sh\nsudo apt install vlc\n```'
aip "find ~ -name '*.mp3'"        $'To do this, run:\n```bash\nfind ~ -name \'*.mp3\'\n```\nThis finds your MP3 files.'
aip "du -sh *"                    '`du -sh *`'
aip "ls -la"                      '$ ls -la'
aip "lsusb"                       $'```bash\n# list usb devices\nlsusb\n```'
aip "find . -type f -size +100M"  $'Sure! Here\'s the command:\nfind . -type f -size +100M'
aip "ls -la"                      $'ls -la\n\nThis lists all files, hidden ones too.'
aip "nmcli radio wifi off"        $'You can use the following command:\n\n    nmcli radio wifi off'
aip 'for f in *.png; do convert "$f" "${f%.png}.jpg"; done' $'```\nfor f in *.png; do\n  convert "$f" "${f%.png}.jpg"\ndone\n```'
aip "find . -name x"              $'find . \\\n  -name x'
# a program that isn't installed but is also an English word is still a command
aip 'for f in *.png; do shrink "$f"; done' $'```\nfor f in *.png; do\n  shrink "$f"\ndone\n```'
aip "shrink photo.png"            'shrink photo.png'
aip "shrink"                      'shrink'
aip "ncdu"                        'you can use `ncdu` for that'
aip "ncdu"                        'Use `ncdu` to look around your disk.'
aip ""                            'The `-h` flag makes sizes easy to read.'
aip ""                            'Edit `/etc/fstab` by hand.'
aip ""                            'None.'
aip ""                            "I'm not sure what you mean."
# a Claude Code that doesn't know one of the options e passes (older, or one
# that changed them since): e asks again without them
mkdir -p "$SANDBOX/clopt"
cat > "$SANDBOX/clopt/claude" <<'CL'
#!/bin/sh
for a in "$@"; do case "$a" in --*) echo "error: unrecognized option '$a'" >&2; exit 2 ;; esac; done
echo uptime
CL
chmod +x "$SANDBOX/clopt/claude"
check '[[ "$(PATH="$SANDBOX/clopt:$PATH" bash -c '\''_t() { printf -- "$1"; }; source "$1/lib/ai.sh"; _ai_ask claude "how long has it been on"; printf "%s" "$_AI_OUT"'\'' _ "$ROOT")" == uptime ]]' "ai: a Claude Code without e's options is asked again plainly"

# what e didn't understand stays in a list on this computer: e --misses
MISSES="$XDG_DATA_HOME/e-ultra/misses"; rm -f "$MISSES"
check '[[ "$(run --misses)" == *"nothing yet"* ]]'          "misses: empty list says so"
run ultra set ai_help no >/dev/null
run florp the blarg >/dev/null
run -n wibble wobble >/dev/null
run list files >/dev/null
check '[[ "$(run --misses)" == *"| florp the blarg"* ]]'    "misses: a request e didn't get is kept"
check '[[ "$(run --misses)" == *"| wibble wobble"* ]]'      "misses: dry runs count too"
check '[[ "$(run --misses)" != *"list files"* ]]'           "misses: understood requests are not kept"
check '[[ "$(run --misses)" == *"send"* ]]'                 "misses: says how to send the list"
for i in $(seq 1 520); do echo "2026-01-01 | old $i"; done >> "$MISSES"
run zorp >/dev/null
check '[[ $(wc -l < "$MISSES") -le 500 && "$(tail -1 "$MISSES")" == *"| zorp" ]]' "misses: the list stays short"
run --misses clear >/dev/null
check '[[ ! -s "$MISSES" ]]'                                "misses: e --misses clear empties it"
run ultra set ai_help ask >/dev/null

# ── 2.1: keeps working as Linux changes ─────────────────────────────────────
# no sudo: doas, or run0 (systemd's own); as root, none. Only sudo at the
# start of a command changes, so visudo stays visudo
ds() { ( _t() { local f="$1"; shift; printf -- "$f" "$@"; }; source "$ROOT/lib/distro.sh"; "$@" ) 2>&1; }
check '[[ "$(ds _e_su_swap "sudo visudo -c && sudo apt-get update" "")" == "visudo -c && apt-get update" ]]' "root: sudo goes, visudo stays visudo"
check '[[ "$(ds _e_su_swap "sudo pacman -Sy && sudo pacman -Su" doas)" == "doas pacman -Sy && doas pacman -Su" ]]' "no sudo: doas, in each command"
check '[[ "$(ds _e_su_swap "echo pseudo | sudo tee /etc/x; (sudo ls) || sudo true" run0)" == "echo pseudo | run0 tee /etc/x; (run0 ls) || run0 true" ]]' "no sudo or doas: run0, after a pipe, ; ( or ||"
check '[[ "$(ds _e_su_swap "apt-get update" run0)" == "apt-get update" ]]' "a command without sudo stays as it is"
# a PATH with every program here but sudo, doas and run0
NOSU="$SANDBOX/nosu"; mkdir -p "$NOSU" "$SANDBOX/run0bin"
(IFS=:; for d in $PATH; do [[ -d "$d" && "$d" != "$SANDBOX"* ]] && ln -s "$d"/* "$NOSU"/ 2>/dev/null; done; true)
rm -f "$NOSU/sudo" "$NOSU/doas" "$NOSU/run0"; ln -sf "$SANDBOX/bin/apt-cache" "$NOSU/apt-cache"
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/run0bin/run0"; chmod +x "$SANDBOX/run0bin/run0"
if (( EUID )); then
  check '[[ "$(PATH="$SANDBOX/run0bin:$NOSU" ds _e_root_tool)" == run0 ]]' "no sudo or doas: run0 runs things as root"
  check '[[ "$(PATH="$SANDBOX/run0bin:$NOSU:$FAKE" bash "$E" -n install vlc </dev/null 2>&1)" == *"run0 apt-get install -y vlc"* ]]' "no sudo or doas: an install runs with run0"
  check '[[ "$(PATH="$NOSU" ds _e_root_tool)" == sudo ]]' "none of them: sudo, so the hint says what's missing"
else
  check '[[ -z "$(PATH="$SANDBOX/run0bin:$NOSU" ds _e_root_tool)" ]]' "root needs no sudo, doas or run0"
fi
# everything means the apps from Flathub too (e installs many apps from there)
mkdir -p "$SANDBOX/fpbin"; printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/fpbin/flatpak"; chmod +x "$SANDBOX/fpbin/flatpak"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" picked update everything)" == *"apt-get upgrade -y && flatpak update -y" ]]' "update everything: the Flathub apps too"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" picked update everything and restart)" == *"flatpak update -y && reboot" ]]' "update and restart: Flathub apps before the restart"
check '[[ "$(PATH="$(without flatpak)" picked update everything)" != *flatpak* ]]' "no Flatpak here: no Flatpak update"

# atomic systems can't be changed in place: Fedora Atomic (Silverblue,
# Bazzite, Bluefin) and openSUSE Aeon change in one piece at the next start;
# SteamOS gets apps from Flathub and programs from a box
mkdir -p "$SANDBOX/atom"
# the packages these tests ask for (the 2.0 tests' list doesn't have them all)
_pn_was="${E_PKG_NAMES:-}"; printf '%s\n' git htop vlc > "$SANDBOX/atom-names"; export E_PKG_NAMES="$SANDBOX/atom-names"
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/atom/rpm-ostree"; cp "$SANDBOX/atom/rpm-ostree" "$SANDBOX/atom/transactional-update"
chmod +x "$SANDBOX/atom/"*; touch "$SANDBOX/ostree-booted"
printf 'rootfs / rootfs rw 0 0\n/dev/vda3 / btrfs ro,relatime 0 0\n' > "$SANDBOX/mounts-ro"
printf '/dev/vda3 / btrfs rw,relatime 0 0\n' > "$SANDBOX/mounts-rw"
printf 'NAME="SteamOS"\nID=steamos\nID_LIKE=arch\n' > "$SANDBOX/os-steamos"; printf 'ID=fedora\n' > "$SANDBOX/os-fedora"
det() { ( unset E_PKG_MGR E_PKG_ATOMIC; _t() { local f="$1"; shift; printf -- "$f" "$@"; }
          export E_OS_RELEASE="${OSR:-$SANDBOX/os-fedora}" E_PROC_MOUNTS="${MNT:-$SANDBOX/mounts-rw}" E_OSTREE_MARK="${MARK:-$SANDBOX/none}"
          source "$ROOT/lib/distro.sh"; echo "$E_PKG_MGR ${E_PKG_ATOMIC:-}" ) 2>&1; }
check '[[ "$(PATH="$SANDBOX/atom:$PATH" MARK="$SANDBOX/ostree-booted" det)" == "dnf rpm-ostree" ]]' "fedora atomic and bazzite: found"
check '[[ "$(PATH="$SANDBOX/atom:$PATH" MNT="$SANDBOX/mounts-ro" det)" == "zypper transactional-update" ]]' "opensuse aeon and microos: found"
check '[[ "$(PATH="$SANDBOX/atom:$PATH" det)" =~ ^[a-z-]+\ $ ]]' "transactional-update on a system that can change: installs as usual"
check '[[ "$(OSR="$SANDBOX/os-steamos" det)" == *" readonly" ]]' "steamos: found"
check '[[ "$(MARK="$SANDBOX/ostree-booted" det)" == *" readonly" ]]' "another ostree system (endless os): found"
check '[[ "$(MNT="$SANDBOX/mounts-ro" det)" == *" readonly" ]]' "a system that can't be written to: found"
check '[[ "$(det)" =~ ^[a-z-]+\ $ ]]' "an ordinary system isn't atomic"
at() { E_PKG_MGR="$1" E_PKG_ATOMIC="$2" picked "${@:3}"; }
check '[[ "$(at dnf rpm-ostree install htop)" == "rpm-ostree install --idempotent --allow-inactive htop" ]]' "fedora atomic: a program is added to the system"
check '[[ "$(at dnf rpm-ostree install vlc)" == "flatpak install --user flathub org.videolan.VLC" ]]' "fedora atomic: an app comes from Flathub"
check '[[ "$(at dnf rpm-ostree remove htop)" == "rpm-ostree uninstall htop" ]]' "fedora atomic: removing a program"
check '[[ "$(PATH="$(without flatpak)" at dnf rpm-ostree update everything)" == "rpm-ostree upgrade" ]]' "fedora atomic: updating"
check '[[ "$(at zypper transactional-update install htop)" == "transactional-update --continue -n pkg install htop" ]]' "aeon: a program goes on top of changes not started yet"
check '[[ "$(at zypper transactional-update remove htop)" == "transactional-update --continue -n pkg remove htop" ]]' "aeon: removing a program"
check '[[ "$(PATH="$(without flatpak)" at zypper transactional-update update everything)" == "transactional-update --continue -n dup" ]]' "aeon: updating"
check '[[ "$(at pacman readonly install htop)" == "distrobox enter e-arch -- sh -c \"pacman -Sy --needed --noconfirm archlinux-keyring && pacman -Su --needed --noconfirm htop\"" ]]' "steamos: a program goes in an Arch box"
check '[[ "$(at pacman readonly install vlc)" == "flatpak install --user flathub org.videolan.VLC" ]]' "steamos: an app comes from Flathub"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" at pacman readonly update everything)" == "flatpak update -y" ]]' "steamos: updating means the apps"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" E_PKG_MGR=pacman E_PKG_ATOMIC=readonly said update everything)" == *"updates itself"* ]]' "steamos: says the system updates itself"
check '[[ "$(at apt readonly install htop)" == "distrobox enter e-debian -- sh -c \"apt-get update && apt-get install -y htop\"" ]]' "endless os: a program goes in a Debian box"
# cleaning up: the system's own way, and the apps' leftovers
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" at dnf rpm-ostree clean the package cache)" == "rpm-ostree cleanup -m && flatpak uninstall --unused -y" ]]' "fedora atomic: clean the package cache"
check '[[ "$(PATH="$(without flatpak)" at dnf rpm-ostree clean the package cache)" == "rpm-ostree cleanup -m" ]]' "fedora atomic, no flatpak: the system's cache only"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" at dnf rpm-ostree remove unused packages)" == "flatpak uninstall --unused -y" ]]' "fedora atomic: unused packages are the apps' leftovers"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" at pacman readonly clean the package cache)" == "flatpak uninstall --unused -y" ]]' "steamos: clean the package cache"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" at zypper transactional-update clean the package cache)" == "zypper clean --all && flatpak uninstall --unused -y" ]]' "aeon: clean the package cache"
cn() { ( E_PKG_MGR="$1" E_PKG_ATOMIC="$2"; source "$ROOT/lib/cepro.sh"; _cepro_needs ) 2>/dev/null; }
check '[[ "$(cn dnf rpm-ostree)" == *"rpm-ostree install --idempotent --allow-inactive "*gtk-layer-shell* ]]' "cepro: on fedora atomic, what he needs is added the system's way"
check '[[ "$(cn zypper transactional-update)" == *"transactional-update --continue -n pkg install "*GtkLayerShell* ]]' "cepro: on aeon too"
check '[[ -z "$(cn pacman readonly)" && "$(cn dnf "")" == *"dnf install -y "* ]]' "cepro: steamos can't add it; other systems as before"
# a program the system already has isn't asked for again
printf '#!/bin/sh\n[ "$3" = git ]\n' > "$SANDBOX/atom/rpm"; chmod +x "$SANDBOX/atom/rpm"
check '[[ "$(PATH="$SANDBOX/atom:$PATH" E_PKG_MGR=dnf E_PKG_ATOMIC=rpm-ostree said install git)" == *"git is already installed"* ]]' "fedora atomic: git is part of the system already"
check '[[ "$(PATH="$SANDBOX/atom:$PATH" at dnf rpm-ostree install git htop)" == "rpm-ostree install --idempotent --allow-inactive htop" ]]' "fedora atomic: only what's missing is added"
# after a change: restart to finish
mkdir -p "$SANDBOX/fakesudo"; printf '#!/bin/sh\nexec "$@"\n' > "$SANDBOX/fakesudo/sudo"; chmod +x "$SANDBOX/fakesudo/sudo"
run ultra set confirm_install no >/dev/null
check '[[ "$(PATH="$SANDBOX/fakesudo:$SANDBOX/atom:$PATH" E_PKG_MGR=dnf E_PKG_ATOMIC=rpm-ostree run install htop)" == *"Restart the computer to finish"* ]]' "fedora atomic: says to restart to finish"
check '[[ "$(PATH="$SANDBOX/fakesudo:$SANDBOX/atom:$PATH" E_PKG_MGR=zypper E_PKG_ATOMIC=transactional-update run remove htop)" == *"Restart the computer to finish"* ]]' "aeon: says to restart to finish"
# shellcheck disable=SC2034  # the checks below read it
w_search=$(PATH="$(without dnf):$SANDBOX/fakesudo:$SANDBOX/atom" E_PKG_MGR=dnf E_PKG_ATOMIC=rpm-ostree run search package htop)
check '[[ "$w_search" == *"rpm-ostree search htop"* && "$w_search" != *"Restart the computer"* ]]' "fedora atomic: a search changes nothing, so no restart"
# a removal that fails: what to try (not "is your internet working")
mkdir -p "$SANDBOX/atomfail"; printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/atomfail/rpm-ostree"; chmod +x "$SANDBOX/atomfail/rpm-ostree"
cp "$SANDBOX/atomfail/rpm-ostree" "$SANDBOX/atomfail/dnf"
check '[[ "$(PATH="$SANDBOX/fakesudo:$SANDBOX/atomfail:$PATH" E_PKG_MGR=dnf E_PKG_ATOMIC=rpm-ostree run remove htop)" == *"rpm-ostree override remove htop"* ]]' "fedora atomic: a program that came with the system is taken out another way"
check '[[ "$(PATH="$SANDBOX/fakesudo:$SANDBOX/atomfail:$PATH" E_PKG_MGR=dnf run remove htop)" == *"e list installed packages"* ]]' "a removal that fails: see what's installed"
run ultra set confirm_install yes >/dev/null
# dnf is there but can't change an atomic system: what was typed is done its way
check '[[ "$(PATH="$SANDBOX/atomfail:$PATH" at dnf rpm-ostree sudo dnf install htop)" == "rpm-ostree install --idempotent --allow-inactive htop" ]]' "fedora atomic: a typed dnf install is done with rpm-ostree"
check '[[ "$(PATH="$SANDBOX/atomfail:$PATH" at dnf rpm-ostree dnf search htop)" == "dnf search htop" ]]' "fedora atomic: a typed dnf search still runs"
export E_PKG_NAMES="$_pn_was"

# a program that stopped, gone from this system's packages: the one that took
# over. Still there, or Flathub has the same app: that comes first
printf '%s\n' fastfetch yt-dlp eza gnome-snapshot htop 7zip docker-compose > "$SANDBOX/next-names"
nxt() { PATH="$(without flatpak)" E_PKG_NAMES="$SANDBOX/next-names" "$@"; }
check '[[ "$(nxt picked install neofetch)" == "apt-get install -y fastfetch" ]]' "neofetch is gone: fastfetch"
# shellcheck disable=SC2034  # the checks below read it
w_next="neofetch isn't in your system's packages. fastfetch does the same job."
check '[[ "$(nxt said install neofetch)" == *"$w_next"* ]]' "says what it installs instead, and why"
check '[[ "$(nxt picked install youtube-dl)" == "apt-get install -y yt-dlp" ]]' "youtube-dl is gone: yt-dlp"
check '[[ "$(nxt picked install exa and htop)" == *"apt-get install -y eza htop" ]]' "exa is gone: eza, with what else was asked for"
check '[[ "$(nxt picked install cheese)" == "apt-get install -y gnome-snapshot" ]]' "cheese is gone: snapshot, with Debian's name for it"
check '[[ "$(nxt picked install evince)" == "flatpak install --user flathub org.gnome.Evince" ]]' "evince is gone, Flathub has it: what was asked for"
# a package that was renamed: the new name, without a word about it
check '[[ "$(nxt picked install 7z)" == "apt-get install -y 7zip" && "$(nxt said install 7z)" != *"does the same job"* ]]' "p7zip-full is gone: 7zip, which has 7z now"
check '[[ "$(nxt picked install docker compose)" == "apt-get install -y docker-compose" ]]' "debian calls docker-compose-v2 docker-compose"
check '[[ "$(nxt picked install dig)" == "apt-get install -y bind9-dnsutils" ]]' "dig: bind9-dnsutils (dnsutils is gone)"
printf '%s\n' neofetch fastfetch > "$SANDBOX/next-both"
check '[[ "$(E_PKG_NAMES="$SANDBOX/next-both" picked install neofetch)" == "apt-get install -y neofetch" ]]' "still there: what was asked for"
# Pinta and FreeCAD: from apt where it has them, from Flathub where it hasn't (Ubuntu 24.04 and 26.04)
printf '%s\n' pinta freecad > "$SANDBOX/apt-has"
check '[[ "$(E_PKG_NAMES="$SANDBOX/apt-has" picked install pinta) | $(E_PKG_NAMES="$SANDBOX/apt-has" picked install freecad)" == "apt-get install -y pinta | apt-get install -y freecad" ]]' "pinta and freecad: from apt when it has them"
check '[[ "$(PATH="$SANDBOX/fpbin:$PATH" nxt picked install pinta) | $(PATH="$SANDBOX/fpbin:$PATH" nxt picked install freecad)" == "flatpak install --user flathub com.github.PintaProject.Pinta | flatpak install --user flathub org.freecad.FreeCAD" ]]' "and from Flathub when it hasn't"
# before apt or zypper has fetched its lists (a new container, before the first
# update), it knows only what's installed: whether vlc is there, e can't tell
mkdir -p "$SANDBOX/acb" "$SANDBOX/lists-none" "$SANDBOX/lists-some" "$SANDBOX/zyb"
: > "$SANDBOX/lists-some/deb.debian.org_debian_dists_trixie_main_binary-amd64_Packages"
cat > "$SANDBOX/acb/apt-cache" <<'STUB'
#!/bin/sh
case "$1" in
  pkgnames) printf 'bash\ncoreutils\n' ;;
  show)     [ "$2" = bash ] && exit 0; exit 100 ;;
esac
STUB
cat > "$SANDBOX/zyb/zypper" <<'STUB'
#!/bin/sh
case "$*" in
  *" se "*) printf 'S | Name | Summary\n--+------+--------\ni | bash | The shell\n' ;;
  *info*)   echo "package '$3' not found." ;;
esac
STUB
chmod +x "$SANDBOX/acb/apt-cache" "$SANDBOX/zyb/zypper"
for d in none some; do mkdir -p "$SANDBOX/solv-$d/@System"; : > "$SANDBOX/solv-$d/@System/solv"; done
mkdir -p "$SANDBOX/solv-some/repo-oss"; : > "$SANDBOX/solv-some/repo-oss/solv"
al() { ( unset E_PKG_NAMES; PATH="$SANDBOX/acb:$SANDBOX/fpbin:$PATH" E_PKG_MGR=apt E_PKG_LISTS="$SANDBOX/lists-$1" XDG_CACHE_HOME="$SANDBOX/cache-a$1" "${@:2}" ); }
zl() { ( unset E_PKG_NAMES; PATH="$SANDBOX/zyb:$SANDBOX/fpbin:$PATH" E_PKG_MGR=zypper E_PKG_LISTS="$SANDBOX/solv-$1" XDG_CACHE_HOME="$SANDBOX/cache-z$1" "${@:2}" ); }
check '[[ "$(al none picked install vlc)" == "apt-get update; apt-get install -y vlc" ]]' "apt without its lists yet: they're fetched, and vlc comes from apt, not Flathub"
check '[[ "$(al some picked install vlc)" == "flatpak install --user flathub org.videolan.VLC" ]]' "apt with its lists, and no vlc in them: Flathub"
check '[[ "$(zl none picked install vlc)" == "zypper install -y vlc" ]]' "zypper without its lists yet: vlc from zypper"
check '[[ "$(zl some picked install vlc)" == "flatpak install --user flathub org.videolan.VLC" ]]' "zypper with its lists, and no vlc in them: Flathub"
# openSUSE names most packages as Fedora does: where zypper hasn't the app's own
# name, Fedora's is tried. A zypper that knows the names in $ZYS_HAS:
mkdir -p "$SANDBOX/zys"
cat > "$SANDBOX/zys/zypper" <<'STUB'
#!/bin/sh
case "$*" in
  *info*) if grep -qx -- "$3" "$ZYS_HAS"; then printf 'Information for package %s:\nName           : %s\n' "$3" "$3"; else echo "package '$3' not found."; fi ;;
esac
STUB
chmod +x "$SANDBOX/zys/zypper"
zs() { ( unset E_PKG_NAMES; printf '%s\n' $1 > "$SANDBOX/zys-has"; PATH="$SANDBOX/zys:$SANDBOX/fpbin:$PATH" E_PKG_MGR=zypper ZYS_HAS="$SANDBOX/zys-has" E_PKG_LISTS="$SANDBOX/solv-$2" XDG_CACHE_HOME="$SANDBOX/cache-zs" "${@:3}" ); }
check '[[ "$(zs "bind-utils bash" some picked install dig)" == "zypper install -y bind-utils" ]]' "opensuse: dig is bind-utils there, as on Fedora"
check '[[ "$(zs "dig bind-utils" some picked install dig)" == "zypper install -y dig" ]]' "the app's own name, when zypper has it"
check '[[ "$(zs "bind-utils" none picked install dig)" == "zypper install -y dig" ]]' "before zypper has its lists, the app's own name"
check '[[ "$(zs "p7zip" some picked install 7z)" == "zypper install -y p7zip" ]]' "opensuse: 7z is p7zip"
check '[[ "$(zs "7zip" some picked install 7z)" == "zypper install -y 7zip" ]]' "and 7zip, once p7zip is gone"
# apt lists from days ago can name versions the mirrors have dropped since (404
# Not Found), so they're fetched first. Arch can't do that without updating
# everything, so there an install that fails with old lists says to update first
mkdir -p "$SANDBOX/lists-old/partial"; : > "$SANDBOX/lists-old/x_Packages"; touch -d '3 days ago' "$SANDBOX/lists-old/partial"
check '[[ "$(E_PKG_LISTS="$SANDBOX/lists-old" picked install vlc)" == "apt-get update; apt-get install -y vlc" ]]' "apt's lists are days old: fetched first"
check '[[ "$(picked install vlc)" == "apt-get install -y vlc" ]]' "fetched today: installed straight away"
mkdir -p "$SANDBOX/pac-old" "$SANDBOX/pac-new" "$SANDBOX/pacfail"; : > "$SANDBOX/pac-old/core.db"; : > "$SANDBOX/pac-new/core.db"
touch -d '10 days ago' "$SANDBOX/pac-old/core.db"; printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/pacfail/pacman"; chmod +x "$SANDBOX/pacfail/pacman"
run ultra set confirm_install no >/dev/null
check '[[ "$(PATH="$SANDBOX/fakesudo:$SANDBOX/pacfail:$PATH" E_PKG_MGR=pacman E_PKG_LISTS="$SANDBOX/pac-old" run install vlc)" == *"Update first: e update everything"* ]]' "arch with lists days old: a failed install says to update first"
check '[[ "$(PATH="$SANDBOX/fakesudo:$SANDBOX/pacfail:$PATH" E_PKG_MGR=pacman E_PKG_LISTS="$SANDBOX/pac-new" run install vlc)" != *"Update first"* ]]' "lists from today: it doesn't"
# when nothing comes up to suggest, e still gives the hints and the program's own exit code
mkdir -p "$SANDBOX/aptfail" "$SANDBOX/lists-fresh/partial"
printf '#!/bin/sh\nexit 100\n' > "$SANDBOX/aptfail/apt-get"; printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/aptfail/apt-cache"; chmod +x "$SANDBOX/aptfail/"*
check '( unset E_PKG_NAMES; PATH="$SANDBOX/fakesudo:$SANDBOX/aptfail:$PATH" E_PKG_LISTS="$SANDBOX/lists-fresh" bash "$E" install vlc </dev/null >/dev/null 2>&1; [[ $? == 100 ]] )' "an install that fails keeps apt's exit code, when the search for a better name fails too"
check '[[ "$(unset E_PKG_NAMES; PATH="$SANDBOX/fakesudo:$SANDBOX/pacfail:$PATH" E_PKG_MGR=pacman E_PKG_LISTS="$SANDBOX/pac-old" run install zzqx)" == *"Update first"* ]]' "and the hints after it still come"
run ultra set confirm_install yes >/dev/null
# NixOS: a package inside a set (kdePackages.okular) is found too
if command -v nix-instantiate >/dev/null; then
  mkdir -p "$SANDBOX/nixpkgs"; printf '{ ... }: { htop = { }; kdePackages = { okular = { }; }; }\n' > "$SANDBOX/nixpkgs/default.nix"
  nixhas() { ( unset E_PKG_NAMES; export E_PKG_MGR=nix NIX_PATH="nixpkgs=$SANDBOX/nixpkgs"; source "$ROOT/lib/pkgnames.sh"; _pkg_exists "$1"; echo $? ) 2>/dev/null; }
  check '[[ "$(nixhas htop) $(nixhas kdePackages.okular) $(nixhas kdePackages.zzz) $(nixhas zzz)" == "0 0 1 1" ]]' "nixos: a package in a set is found, one that isn't there isn't"
  check '[[ "$(nixhas '"'"'x" + builtins.abort "y'"'"')" == 1 ]]' "nixos: a typed word is never read as nix code"
fi
# ssh's service is "ssh" on Debian and Ubuntu, "sshd" everywhere else
mkdir -p "$SANDBOX/units/usr/lib/systemd/system"; : > "$SANDBOX/units/usr/lib/systemd/system/ssh.service"
check '[[ "$(E_UNIT_ROOT=$SANDBOX/units E_KNOWN_SERVICES="ssh sshd" picked start ssh)" == "systemctl start ssh" ]]' "start ssh: debian and ubuntu call it ssh"
check '[[ "$(E_UNIT_ROOT=$SANDBOX/units E_KNOWN_SERVICES="ssh sshd" PATH="$(without sshd)" picked start ssh)" == "systemctl start ssh" ]]' "start ssh: found by its service, whatever the PATH"
check '[[ "$(E_UNIT_ROOT=$SANDBOX/nounits picked start ssh)" == "systemctl start sshd" ]]' "start ssh: everywhere else it's sshd"
# a shell that can't run e (a Mac's bash 3.2, or a plain sh like dash): says what it needs
for nb in dash ksh mksh posh; do command -v "$nb" >/dev/null && break; nb=""; done
if [[ -n "$nb" ]]; then
  check '[[ "$("$nb" "$ROOT/e" --version 2>&1)" == *"e ultra needs bash 4.4 or newer"* ]]' "a shell that isn't bash ($nb): says e needs bash 4.4"
fi
# sh on Fedora and Arch is bash, in its POSIX mode: e works there too
check '[[ "$(bash --posix "$ROOT/e" --version 2>&1)" == "e $(sed -n "s/^VERSION=\"\(.*\)\"/\1/p" "$ROOT/e")" ]]' "bash in its POSIX mode (sh on Fedora and Arch): e works"
check '[[ "$(bash --posix "$ROOT/e" -n install vlc 2>&1)" == *"apt-get install -y vlc"* ]]' "and it answers requests"
check '[[ "$(sh "$ROOT/e" --version 2>&1)" =~ (needs\ bash\ 4\.4|^e\ [0-9]) ]]' "run with sh: e works, or says what it needs"
# what took over has stopped too: the one after it
chain() { ( source "$ROOT/lib/pkgnames.sh"; E_PKG_NEXT=$'zzold|zzmid\nzzmid|zzgone zznew'; printf 'zznew\n' > "$SANDBOX/chain-names"
            E_PKG_NAMES="$SANDBOX/chain-names" _pkg_successor "$1" ) 2>/dev/null; }
check '[[ "$(chain zzold)" == zznew ]]' "what took over stopped too: the one after it"
check '[[ -z "$(chain zznew)" ]]' "nothing took over: nothing"
# shellcheck disable=SC2034  # the checks below read it
w_none="Can't find neofetch"
check '[[ "$(PATH="$(without flatpak)" E_PKG_NAMES=/dev/null said install neofetch)" == *"$w_none"* ]]' "neither is there: says so"

# ── the lists anyone can add to: each line written the way e reads it ───────
# lib/pkgnames.sh: apps, and the programs projects ask for; lib/brain_cmds.sh:
# what commands do. A line written wrong fails here, and the line is named.
list_problems() { (
  bash -n "$ROOT/lib/pkgnames.sh" 2>/dev/null && bash -n "$ROOT/lib/brain_cmds.sh" 2>/dev/null || { echo "a list file doesn't load: is there a ' in it?"; exit; }
  source "$ROOT/lib/pkgnames.sh"; source "$ROOT/lib/brain_cmds.sh"
  local line p a i x n; local -a f al; local -A seen=()
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    p="${line//[^|]/}"
    (( ${#p} == 5 )) || { echo "app list, needs 6 parts with | between them: $line"; continue; }
    IFS='|' read -ra f <<< "$line"; IFS=',' read -ra al <<< "${f[0]}"
    for a in "${al[@]}"; do
      [[ -n "$a" && "$a" != *[[:upper:]]* && "$a" != " "* && "$a" != *" " && "$a" != *"  "* ]] || echo "app list, \"$a\" must be lowercase, with no spaces at its ends: $line"
      [[ -z "${seen[$a]:-}" ]] || echo "app list, \"$a\" is on two lines: $line"
      seen[$a]=1
    done
    for i in 1 2 3 4; do
      [[ "${f[i]}" =~ ^(-|@android|@claude|@ollama|(aur:)?[A-Za-z0-9][A-Za-z0-9._+-]*( (aur:)?[A-Za-z0-9][A-Za-z0-9._+-]*)*)$ ]] || echo "app list, part $((i+1)) isn't package names or -: $line"
    done
    [[ "${f[5]:-}" =~ ^(-|@android|[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,})$ ]] || echo "app list, the last part isn't a Flathub ID (like org.videolan.VLC) or -: $line"
  done <<< "$E_PKG_TABLE"
  seen=()
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    p="${line//[^|]/}"
    (( ${#p} == 4 )) || { echo "program list, needs 5 parts with | between them: $line"; continue; }
    IFS='|' read -ra f <<< "$line"; IFS=',' read -ra al <<< "${f[0]}"
    for a in "${al[@]}"; do
      [[ "$a" =~ ^[a-z0-9][a-z0-9._+-]*$ ]] || echo "program list, \"$a\" isn't a command name: $line"
      [[ -z "${seen[$a]:-}" ]] || echo "program list, \"$a\" is on two lines: $line"
      seen[$a]=1
    done
    for i in 1 2 3 4; do
      [[ "${f[i]:-}" =~ ^(-|[A-Za-z0-9][A-Za-z0-9._+-]*( [A-Za-z0-9][A-Za-z0-9._+-]*)*)$ ]] || echo "program list, part $((i+1)) isn't package names or -: $line"
    done
  done <<< "$E_CMD_TABLE"
  seen=()
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    [[ "$line" =~ ^([a-z0-9][a-z0-9._+-]*)\|([a-z0-9][a-z0-9._+-]*( [a-z0-9][a-z0-9._+-]*)*)$ ]] || { echo "list of programs that took over, needs old|new: $line"; continue; }
    [[ " ${BASH_REMATCH[2]} " != *" ${BASH_REMATCH[1]} "* ]] || echo "list of programs that took over, a program can't take over from itself: $line"
    [[ -z "${seen[${BASH_REMATCH[1]}]:-}" ]] || echo "list of programs that took over, \"${BASH_REMATCH[1]}\" is on two lines: $line"
    seen[${BASH_REMATCH[1]}]="${BASH_REMATCH[2]}"
  done <<< "$E_PKG_NEXT"
  for a in "${!seen[@]}"; do
    # what took over, what took over from those, and so on: a again is a circle
    p="${seen[$a]}"; i=0
    while [[ -n "$p" ]] && (( i++ < 20 )); do
      [[ " $p " == *" $a "* ]] && { echo "list of programs that took over, goes round in a circle: $a"; break; }
      n=""; for x in $p; do n+="${seen[$x]:+ ${seen[$x]}}"; done; p="${n# }"
    done
  done
  printf '%s\n' "$E_BRAIN_CMDS" | awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    { line = trim($0) }
    line == "" || substr(line, 1, 1) == "#" { next }
    { n = split(line, f, / \| /)
      if (n < 4) { print "sentence list, needs 4 parts with \" | \" between them: " line; next }
      if (trim(f[n]) != "safe" && trim(f[n]) != "ask") print "sentence list, the last part must be safe or ask: " line
      if (trim(f[1]) == "") print "sentence list, the words that describe it are missing: " line
      d = trim(f[n-1]); if (d == "" || d ~ /[%\\]/) print "sentence list, the description is empty or has a % or \\ in it: " line
      t = f[2]; for (j = 3; j <= n - 2; j++) t = t " | " f[j]
      if (trim(t) == "") print "sentence list, the command is missing: " line
      while (match(t, /\{[a-z0-9]+(=[^}]*)?\}/)) {
        b = substr(t, RSTART + 1, RLENGTH - 2); sub(/=.*/, "", b)
        if (b !~ /^(file|file2|dir|path|url|host|port|num|name|user|text|base)$/) print "sentence list, {" b "} is not a blank e knows: " line
        t = substr(t, RSTART + RLENGTH)
      } }'
) }
probs=$(list_problems)
check '[[ -z "$probs" ]]' "the app, program and sentence lists are written right${probs:+:$'\n'$probs}"
# and the usual mistakes are caught, each with its line
BADROOT="$SANDBOX/badlists"; mkdir -p "$BADROOT/lib"
sed -e "/^E_PKG_TABLE='\$/a Zzw|zzw|zzw|zzw|zzw|-" -e "/^E_PKG_TABLE='\$/a zzq app|zzq|zzq|zzq|zzq|org.zzq" \
    -e "/^E_PKG_TABLE='\$/a zed editor|zed|-|-|zed" -e "/^E_PKG_TABLE='\$/a vlc|vlc|vlc|vlc|vlc|-" \
    -e "/^E_CMD_TABLE='\$/a zzc|zzc|zzc|zzc" -e "/^E_PKG_NEXT='\$/a zzold zznew" -e "/^E_PKG_NEXT='\$/a zzloop|zzloop" \
    -e "/^E_PKG_NEXT='\$/a zzself|zzx zzself" -e "/^E_PKG_NEXT='\$/a zzc1|zzx zzc2" -e "/^E_PKG_NEXT='\$/a zzc2|zzc1" "$ROOT/lib/pkgnames.sh" > "$BADROOT/lib/pkgnames.sh"
sed -e "/^E_BRAIN_CMDS='\$/a zz thing | ls | Lists." -e "/^E_BRAIN_CMDS='\$/a zz other | ls {flie} | Lists 100% of it. | yes" \
    "$ROOT/lib/brain_cmds.sh" > "$BADROOT/lib/brain_cmds.sh"
probs=$(ROOT="$BADROOT" list_problems)
for want in '"Zzw" must be lowercase' 'a Flathub ID (like org.videolan.VLC) or -: zzq app' 'needs 6 parts with | between them: zed editor' \
            '"vlc" is on two lines' 'program list, needs 5 parts with | between them: zzc' 'needs 4 parts with " | " between them: zz thing' \
            'must be safe or ask: zz other' 'has a % or \ in it: zz other' '{flie} is not a blank e knows' \
            'needs old|new: zzold zznew' "can't take over from itself: zzloop|zzloop" "can't take over from itself: zzself|zzx zzself" \
            'goes round in a circle: zzc1'; do
  check '[[ "$probs" == *"$want"* ]]' "a list line written wrong is named: $want"
done
printf "x|'\n" >> "$BADROOT/lib/brain_cmds.sh"
check '[[ "$(ROOT="$BADROOT" list_problems)" == *"is there a '"'"' in it?"* ]]' "a ' in a list file is caught"

echo
echo "$pass passed, $fail failed"
(( fail == 0 ))

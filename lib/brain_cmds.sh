#!/usr/bin/env bash
# shellcheck disable=SC2034  # read by lib/brain.sh
# e-ultra/lib/brain_cmds.sh: commands e can find by what they do
#
# Used only when no rule of e matched. Each line is
#   words that describe it | the command | what it does | safe or ask
# "safe" commands only show something and run right away; e asks before "ask".
# Words with a slash between them mean the same thing here ("owner/own").
# The command can have blanks that e fills from what you typed:
#   {file} {file2}  a file          {dir}   a folder      {path} a file or folder
#   {url}           a web address   {host}  a computer or website name
#   {port} {num}    a number        {name} {user}  one word   {text}  the rest
#   {base}          {file} without its ending ("clip.mp4" -> "clip")
# A blank can have a default: {dir=.}. e asks for a missing blank.

# words that mean the same when e looks up a command: the first one is used
E_BRAIN_SAME='
show: list display view see check tell get
search: find grep look locate hunt seek
count: many number amount total tally
remove: delete erase wipe
stop: kill end terminate halt
start: run launch execute exec begin
make: create generate new produce
change: set modify edit alter switch
folder: dir directory
image: picture photo pic img
video: movie clip film
audio: music song sound mp3
computer: system pc machine laptop
network: internet net online lan
wifi: wireless wlan
size: big large space bigger biggest largest heavy
password: pw passwd passcode
user: account username
app: program application software
connect: connection join
speed: fast quick
website: site url webpage page
owner: own owns owned
version: release ver
time: clock hour
combine: merge join
compress: shrink smaller reduce
convert: transform into
running: active alive
'

# two words that mean one thing: "time zone" is looked up as timezone
E_BRAIN_JOIN='
timezone: time zone
timezones: time zones
timezonelist: all timezones, list timezones, available timezones, every timezone
hostname: host name, computer name, pc name, machine name
username: user name
filesystem: file system
filesystems: file systems
website: web site
ip: ip address
mac: mac address
venv: virtual environment, virtual env
startup: start up
login: log in, sign in
checksum: check sum
'

# words that say nothing about which command you mean
E_BRAIN_STOP='a an the my me i im is are am was were be been being to of in on at for from with by and or
it its this that these those what whats which who how do does did can could would should will please all
some any there here about out now just so very much thing things stuff info information detail details you
your our we us they them his her mine yours give gimme let lets want need like id would currently current
whole every each using use via onto turn why have has had got called named pick choose whatever anything
something'

E_BRAIN_CMDS='
# ── files and text ──────────────────────────────────────────────────────────
count words file | wc -w {file} | Counts the words in {file}. | safe
count lines file | wc -l {file} | Counts the lines in {file}. | safe
count characters/letters file | wc -m {file} | Counts the characters in {file}. | safe
count files folder | find {dir=.} -type f | wc -l | Counts the files in {dir}, subfolders included. | safe
count folders folder | find {dir=.} -mindepth 1 -type d | wc -l | Counts the folders in {dir}, subfolders included. | safe
show type/kind file | file {file} | Says what kind of file {file} is. | safe
show details/properties/permissions file | stat {file} | Shows the size, owner, permissions and dates of {file}. | safe
show owner file | stat -c %U {file} | Shows who owns {file}. | safe
compare/difference/diff files | diff {file} {file2} | Shows the lines that differ between {file} and {file2}. | safe
compare/difference folders | diff -rq {file} {file2} | Shows which files differ between the two folders. | safe
sort lines file | sort {file} | Shows the lines of {file} in order. | safe
duplicate/repeated lines file | sort {file} | uniq -d | Shows the lines that appear more than once in {file}. | safe
unique lines file | sort -u {file} | Shows the lines of {file} in order, each only once. | safe
reverse lines file | tac {file} | Shows the lines of {file} last to first. | safe
search/grep text? file | grep -n -- {text} {file} | Shows the lines of {file} that contain "{text}". | safe
search/grep text? files folder | grep -rn -- {text} {dir=.} | Searches the files in {dir} for "{text}". | safe
show json file | python3 -m json.tool {file} | Shows {file} with the JSON laid out neatly. | safe
watch/follow file live/new lines | tail -f {file} | Shows new lines of {file} as they come (Ctrl+C stops). | safe
hash/checksum/sha256 file | sha256sum {file} | Works out the SHA-256 checksum of {file}, to compare with the one a site gives. | safe
md5 hash/checksum file | md5sum {file} | Works out the MD5 checksum of {file}. | safe
hex/bytes file | xxd {file} | head -40 | Shows the first bytes of {file}, in hex. | safe
base64 encode file | base64 {file} | Shows {file} as base64 text. | safe
pdf text file | pdftotext {file} - | Shows the text inside the PDF {file}. | safe
make executable/runnable file | chmod +x {file} | Lets {file} run as a program. | ask
make private file | chmod 600 {file} | Lets only you read and change {file}. | ask
take ownership path | sudo chown -R "$USER": {path} | Makes you the owner of {path}. | ask
make link/shortcut/symlink path | ln -s {path} {name} | Makes a shortcut called {name} that points to {path}. | ask
encrypt/lock file password | gpg -c {file} | Locks {file} with a password, into {file}.gpg. | ask
decrypt/unlock file | gpg -o {base} -d {file} | Unlocks {file} into {base}. | ask
split file parts/pieces | split -b 100M {file} {file}.part- | Cuts {file} into 100 MB pieces. | ask
find/show empty files | find {dir=.} -type f -empty | Lists the empty files in {dir}. | safe
find/show empty folders | find {dir=.} -type d -empty | Lists the empty folders in {dir}. | safe
remove empty folders | find {dir=.} -mindepth 1 -type d -empty -delete | Deletes the empty folders in {dir}. | ask
find/show broken links/shortcuts | find {dir=.} -xtype l | Lists shortcuts in {dir} that point to nothing. | safe
show folder tree/structure | find {dir=.} -maxdepth 2 -not -path "*/.*" | sort | Shows what is in {dir} and the folders inside it. | safe
show recent/today changed/modified files | find {dir=.} -type f -mtime -1 -not -path "*/.*" | Lists the files in {dir} changed in the last day. | safe
show hidden files folder | ls -d {dir=.}/.* | Lists the hidden files in {dir}. | safe
combine pdf files | pdfunite {file} {file2} combined.pdf | Puts {file} and {file2} together into combined.pdf. | ask
print file | lp {file} | Sends {file} to the printer. | ask
show printers | lpstat -p -d | Lists your printers and which one is the default. | safe
# ── pictures, sound and video ───────────────────────────────────────────────
convert video mp3/audio | ffmpeg -i {file} -vn {base}.mp3 | Saves the sound of {file} as {base}.mp3. | ask
convert video mp4 | ffmpeg -i {file} {base}.mp4 | Makes an MP4 copy of {file}. | ask
convert video gif | ffmpeg -i {file} -vf fps=12,scale=480:-1 {base}.gif | Makes a GIF from {file}. | ask
compress video | ffmpeg -i {file} -vcodec libx264 -crf 28 {base}-small.mp4 | Makes a smaller copy of {file}: {base}-small.mp4. | ask
convert image png | ffmpeg -i {file} {base}.png | Makes a PNG copy of {file}. | ask
convert image jpg/jpeg | ffmpeg -i {file} {base}.jpg | Makes a JPG copy of {file}. | ask
convert image webp | ffmpeg -i {file} {base}.webp | Makes a WebP copy of {file}. | ask
convert image pdf | ffmpeg -i {file} {base}.pdf | Makes a PDF from {file}. | ask
compress/resize image | ffmpeg -i {file} -vf scale=iw/2:-1 {base}-small.jpg | Makes a copy of {file} half the size: {base}-small.jpg. | ask
show length/duration/long video/audio | ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 {file} | Shows how long {file} is, in seconds. | safe
show resolution/dimensions image/video | ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 {file} | Shows the width and height of {file}. | safe
record microphone/mic | arecord -f cd -d {num=10} recording.wav | Records {num} seconds from the microphone into recording.wav. | ask
test microphone/mic | arecord -d 5 /tmp/e-mic.wav && aplay /tmp/e-mic.wav | Records 5 seconds from the microphone, then plays it back. | ask
show microphones/mic | arecord -l | Lists the microphones and other inputs. | safe
show speakers/headphones/outputs audio | pactl list short sinks | Lists the speakers and headphones. | safe
show cameras/webcam | ls /dev/video* | Lists the cameras. | safe
download video youtube | yt-dlp {url} | Downloads the video at {url}. | ask
download audio/mp3 youtube | yt-dlp -x --audio-format mp3 {url} | Downloads the sound of the video at {url}, as MP3. | ask
# ── network ─────────────────────────────────────────────────────────────────
show routes/routing table | ip route | Shows where your computer sends network traffic. | safe
show gateway/router | ip route show default | Shows your router address (the default gateway). | safe
show dns servers | resolvectl dns 2>/dev/null || grep nameserver /etc/resolv.conf | Shows which DNS servers turn names into addresses. | safe
flush/clear dns cache | resolvectl flush-caches | Forgets the addresses your computer looked up, so it asks again. | ask
lookup/resolve/ip host | getent hosts {host} | Shows the IP address of {host}. | safe
trace route/path host | tracepath {host} | Shows each hop between you and {host}. | safe
ping host | ping -c 4 {host} | Checks whether {host} answers, and how fast. | safe
website up/down/working | curl -sI {url} | head -1 | Checks whether {url} answers. | safe
show headers website | curl -sI {url} | Shows the headers {url} sends back. | safe
download file url | curl -LO {url} | Downloads {url} into this folder. | ask
show mac address | ip link | Shows the hardware (MAC) address of each network device. | safe
show wifi password | nmcli device wifi show-password | Shows the password of the Wi-Fi you are on. | ask
show wifi signal/strength | nmcli -f IN-USE,SSID,SIGNAL,BARS device wifi | Shows how strong each Wi-Fi network is. | safe
connect/join wifi network | nmcli --ask device wifi connect {name} | Joins the Wi-Fi network {name} (asks for its password). | ask
show neighbors/devices network | ip neigh | Lists the devices your computer has seen on this network. | safe
show port | ss -ltnup sport = :{port} | Shows which program is using port {port}. | safe
stop/free port app? | fuser -k {port}/tcp | Closes the program using port {port}. | ask
share/serve folder web? server? | python3 -m http.server {port=8000} | Shares this folder on your network at port {port} (Ctrl+C stops). | ask
show firewall status/rules | sudo ufw status verbose 2>/dev/null || sudo firewall-cmd --list-all | Shows what the firewall allows. | ask
open/allow port firewall | sudo ufw allow {port} | Lets other computers reach port {port}. | ask
connect ssh host | ssh {host} | Opens a terminal on {host} over SSH. | ask
copy ssh key host | ssh-copy-id {host} | Lets you log in to {host} with your SSH key instead of a password. | ask
make ssh key | ssh-keygen -t ed25519 | Makes a new SSH key for logging in to other computers. | ask
show ssh public key | cat ~/.ssh/id_*.pub | Shows your public SSH key, the part you can share. | safe
copy/send file host | scp {file} {host}: | Copies {file} to your home folder on {host}. | ask
# ── this computer ───────────────────────────────────────────────────────────
show pci devices/cards | lspci | Lists the cards and chips inside the computer. | safe
show usb devices | lsusb | Lists what is plugged in over USB. | safe
show drivers/modules kernel | lsmod | Lists the drivers (kernel modules) that are loaded. | safe
show gpu/graphics driver | lspci -k | grep -EA3 "VGA|3D|Display" | Shows your graphics card and the driver it uses. | safe
show gpu/graphics usage | nvidia-smi | Shows how busy the NVIDIA graphics card is. | safe
show vulkan | vulkaninfo --summary | Shows what Vulkan sees: graphics cards and drivers. | safe
show opengl/renderer | glxinfo -B | Shows which graphics card and driver draw the screen. | safe
show hardware | inxi -F | Shows a summary of the hardware. | safe
show bios/firmware version | cat /sys/class/dmi/id/bios_version | Shows the BIOS version. | safe
show motherboard/board | cat /sys/class/dmi/id/board_vendor /sys/class/dmi/id/board_name | Shows the maker and model of the motherboard. | safe
show model/make computer | cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name | Shows the maker and model of this computer. | safe
show serial number computer | sudo cat /sys/class/dmi/id/product_serial | Shows the serial number of this computer. | ask
show memory/ram speed/slots/type | sudo dmidecode -t memory | grep -E "Size|Speed|Type:" | Shows the memory sticks: size, speed and type. | ask
show battery health/details/wear | upower -i "$(upower -e | grep -m1 BAT)" | Shows battery details, wear included. | safe
show fan/fans speed | sensors | Shows fan speeds and temperatures. | safe
count cpu cores/threads | nproc | Shows how many CPU threads this computer has. | safe
show cpu speed/frequency/mhz | grep MHz /proc/cpuinfo | Shows how fast each CPU core is running. | safe
show architecture/arch/bits | uname -m | Shows the processor type (x86_64, aarch64...). | safe
show swap | swapon --show | Shows the swap space. | safe
show partitions/filesystems | lsblk -f | Lists partitions with their file systems and labels. | safe
show mounted drives/disks/mounts | findmnt -D | Lists the drives in use and where they are mounted. | safe
show inodes | df -i | Shows how many file slots (inodes) each disk has left. | safe
show open files | lsof | head -50 | Lists files programs have open. | safe
show kernel messages/dmesg | sudo dmesg | tail -50 | Shows the latest messages from the kernel. | ask
show boot time/speed/long | systemd-analyze | Shows how long the last start-up took. | safe
show slow boot/startup services? | systemd-analyze blame | head -20 | Lists what slowed the last start-up, slowest first. | safe
show failed services | systemctl --failed | Lists services that failed. | safe
show timers/scheduled tasks | systemctl list-timers | Lists scheduled tasks (timers) and when they run next. | safe
show last reboot/boot | who -b | Shows when the computer last started. | safe
show load average | cat /proc/loadavg | Shows how busy the processor has been (1, 5 and 15 minutes). | safe
show network usage/traffic | ip -s link | Shows how much data each network device has sent and received. | safe
show desktop environment | echo "$XDG_CURRENT_DESKTOP" | Shows which desktop you are using. | safe
show wayland/x11/session type | echo "$XDG_SESSION_TYPE" | Shows whether this session runs on Wayland or X11. | safe
show fonts | fc-list : family | sort -u | Lists the installed fonts. | safe
show locale/language | locale | Shows the language and region settings. | safe
show keyboard layout | localectl status | Shows the keyboard layout. | safe
change keyboard layout | localectl set-x11-keymap {name} | Changes the keyboard layout to {name}. | ask
show timezone | timedatectl | Shows the time zone and whether the clock syncs itself. | safe
show timezonelist | timedatectl list-timezones | Lists the time zones you can pick. | safe
change timezone | sudo timedatectl set-timezone {name} | Changes the time zone to {name}. | ask
sync/fix time | sudo timedatectl set-ntp true | Keeps the clock right by syncing it over the internet. | ask
show time | date +%H:%M | Shows the time. | safe
show time utc | date -u | Shows the time in UTC. | safe
show date | date +%A,\ %-d\ %B\ %Y | Shows the date. | safe
show week number | date +%V | Shows the week of the year. | safe
show calendar | cal | Shows this month. | safe
show calendar year | cal -y | Shows the whole year. | safe
show hostname | hostnamectl | Shows the computer name and system details. | safe
change hostname | sudo hostnamectl set-hostname {name} | Renames this computer to {name}. | ask
show users | getent passwd | awk -F: "\$3 >= 1000 && \$3 < 65534 {print \$1}" | Lists the people (user accounts) on this computer. | safe
show groups | groups | Lists the groups you are in. | safe
show user id | id | Shows your user ID and groups. | safe
make/add user | sudo useradd -m {user} | Makes a user account called {user}, with a home folder. | ask
remove user | sudo userdel {user} | Removes the user account {user} (its home folder stays). | ask
add group user | sudo usermod -aG {name} "$USER" | Adds you to the group {name} (log out and in to use it). | ask
change password | passwd | Changes your password. | ask
change shell | chsh -s "$(command -v {name})" | Makes {name} your shell. | ask
show shell | echo "$SHELL" | Shows which shell you use. | safe
show path | echo "$PATH" | tr : "\n" | Lists the folders searched for commands. | safe
show environment variables? | env | sort | Lists the environment variables. | safe
show sudo rights/permissions | sudo -l | Shows what you may run as administrator. | ask
become root/admin | sudo -i | Opens a terminal as the administrator (root). | ask
show logins/login history | last -n 20 | Lists the latest logins. | safe
show cron jobs | crontab -l | Lists your scheduled jobs (cron). | safe
change cron jobs | crontab -e | Opens your scheduled jobs (cron) to change them. | ask
show startup/autostart apps | ls ~/.config/autostart /etc/xdg/autostart | Lists the apps that start when you log in. | safe
restart bios/firmware/uefi | systemctl reboot --firmware-setup | Restarts into the BIOS (UEFI) settings. | ask
show boot entries/menu | efibootmgr | Lists the start-up entries of the computer. | safe
show selinux | getenforce | Shows whether SELinux is on. | safe
clear terminal/screen | clear | Clears the terminal. | safe
show manual/man/help command | man {name} | Shows the manual for {name}. | safe
explain/what command | whatis {name} | Says in one line what {name} does. | safe
# ── coding ──────────────────────────────────────────────────────────────────
show docker containers | docker ps -a | Lists Docker containers, stopped ones included. | safe
show docker images | docker images | Lists Docker images. | safe
stop docker containers | docker stop $(docker ps -q) | Stops all running Docker containers. | ask
clean/prune docker | docker system prune | Removes stopped containers and unused Docker data. | ask
make python? venv | python3 -m venv .venv | Makes a Python virtual environment in .venv. | ask
show python packages/pip | python3 -m pip list | Lists the Python packages. | safe
show python version | python3 --version | Shows the Python version. | safe
show node version | node --version | Shows the Node.js version. | safe
show java version | java -version | Shows the Java version. | safe
show gcc/compiler version | gcc --version | Shows the C compiler version. | safe
update rust | rustup update | Updates Rust. | ask
start script/bash file | bash {file} | Runs the script {file}. | ask
start python file | python3 {file} | Runs the Python program {file}. | ask
compile c file | gcc {file} -o {base} | Turns the C program {file} into a program called {base}. | ask
undo commit git | git reset --soft HEAD~1 | Undoes the last commit; its changes stay in your files. | ask
show branches git | git branch -a | Lists the git branches. | safe
show log/commits/history git | git log --oneline -20 | Shows the last 20 commits. | safe
show remote git | git remote -v | Shows where this git project is pushed and pulled from. | safe
discard/throw changes git | git restore . | Throws away the changes you have not committed. | ask
show flatpaks/flatpak apps | flatpak list --app | Lists the Flatpak apps. | safe
update flatpaks/flatpak | flatpak update | Updates the Flatpak apps. | ask
show snaps/snap apps | snap list | Lists the Snap apps. | safe
# ── just for you ────────────────────────────────────────────────────────────
make password random | tr -dc "A-Za-z0-9!@#%+=" </dev/urandom | head -c 20; echo | Makes a random 20-character password. | safe
make uuid/id random | cat /proc/sys/kernel/random/uuid | Makes a random ID (UUID). | safe
random number up? max? between? | shuf -i 1-{num=100} -n 1 | Picks a random number from 1 to {num}. | safe
flip coin | shuf -n 1 -e heads tails | Flips a coin. | safe
roll dice/die | shuf -i 1-6 -n 1 | Rolls a die. | safe
'

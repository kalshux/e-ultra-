# e ultra

`e` lets you use the terminal in plain English, on Linux and on Windows (in Git Bash). Type what you want, and `e` shows the command it will run with a one-line explanation. It asks first before anything that installs, deletes, closes programs or restarts.

It's meant for people who are new to the terminal, and for anyone who forgets the flags for `find`.

## Install

Packages for the latest release:

```sh
# Ubuntu, Debian, Mint, Pop!_OS, Kali
wget https://github.com/kalshux/e-ultra-/releases/latest/download/e-ultra_all.deb
sudo apt install ./e-ultra_all.deb

# Fedora
sudo dnf install https://github.com/kalshux/e-ultra-/releases/latest/download/e-ultra.noarch.rpm

# Arch, Manjaro, EndeavourOS
curl -LO https://github.com/kalshux/e-ultra-/releases/latest/download/e-ultra-any.pkg.tar.zst
sudo pacman -U ./e-ultra-any.pkg.tar.zst
```

Remove it later with your package manager (`sudo apt remove e-ultra`, `sudo dnf remove e-ultra`, `sudo pacman -R e-ultra`).

On NixOS, or anywhere Nix is installed:

```sh
nix profile add github:kalshux/e-ultra-             # with flakes (an older Nix says install, not add)
nix-env -if https://github.com/kalshux/e-ultra-/archive/main.tar.gz   # without
```

Or add it to `configuration.nix` and run `sudo nixos-rebuild switch`:

```nix
environment.systemPackages = [
  (pkgs.callPackage "${builtins.fetchTarball "https://github.com/kalshux/e-ultra-/archive/main.tar.gz"}/package.nix" { })
];
```

Or install from source, on any distro:

```sh
git clone https://github.com/kalshux/e-ultra-.git
cd e-ultra-
./install.sh            # just you, ~/.local/bin/e
sudo ./install.sh       # everyone, /usr/local/bin/e
```

A user install adds `~/.local/bin` to your `PATH` in `~/.bashrc` and `~/.zshrc` if it isn't there already. Open a new terminal afterwards.

On a system that doesn't change while it runs (Fedora Silverblue and Kinoite, Bazzite, openSUSE Aeon, SteamOS), use `./install.sh` as yourself, without `sudo`: it goes in your home folder, and it updates itself. `e` knows these systems: apps come from Flathub, programs are added the system's way (or, on SteamOS, in a box), and it tells you when a restart finishes a change.

To update later:

```sh
e update yourself              # or: e --update
e check for e ultra updates
```

`e` updates the same way it was installed: `git pull` for a clone, the release package for apt, dnf and pacman installs, and the release download for `install.sh` installs.

On Windows, install [Git for Windows](https://git-scm.com/download/win), open Git Bash, and run:

```sh
git clone https://github.com/kalshux/e-ultra-.git
cd e-ultra-
./install.sh
```

## Usage

```
$ e what's eating my ram
   → ps aux --sort=-%mem | awk 'NR==1 || (NR>1 && NR<=11)'
     Lists the programs using the most memory.

$ e find pdfs bigger than 5mb in downloads
   → find /home/sam/Downloads -type f \( -name "*.pdf" \) -size +5M -not -path '*/.*' 2>/dev/null | head -200
     Searches ~/Downloads for matching files (hidden files skipped).

$ e install vlc and gimp
   → sudo apt-get install -y vlc gimp
     Downloads and installs vlc and gimp.
   Run it? [y/N]

$ e close firefox
   → pkill -x firefox
     Closes every running firefox, the same as clicking its X.
   Run it? [y/N]

$ e delete log files older than 30 days in downloads
  3 file(s) match:
    /home/sam/Downloads/old.log
    ...
```

Some other things it understands:

```
e how much space do i have      e am i online
e battery                       e restart wifi
e about this computer           e update everything
e is git installed              e shut down in 30 minutes
e extract backup.tar.gz         e open report.pdf
e move notes.txt to documents   e remove vlc
e show big files                e empty trash
e zip my documents folder       e last 20 lines of log.txt
e push my code                  e what's in downloads
e turn the volume up            e set brightness to 70
e take a screenshot             e lock my screen
e what's my wifi password       e connect to wifi HomeNet
e set a timer for 5 minutes     e remind me in 10 minutes to stretch
e what's the weather            e internet speed test
e find duplicate files          e find empty folders in downloads
e how big is downloads          e search for the word todo in documents
e what gpu do i have            e how many cores do i have
e show errors from today        e why did my computer crash
e list installed packages       e remove unused packages
e what's listening on ports     e what version of python do i have
```

On a minimal system without `free`, `ps`, `lscpu`, `ip`, `ss` or `find`, `e` reads the same answers from `/proc` and `/sys`. When a command needs a program that isn't there, `e` names the package to install (`e install procps`, not `e install free`).

Run `e` on its own for a menu, `e help` for more examples, or `e ultra` for settings. Add `-n` to see the command without running it (`e -n restart bluetooth`). `e --history` lists what you ran before. `e --misses` lists what `e` didn't understand. That list stays on your computer; if you'd like `e` to learn those, send it in an [issue](https://github.com/kalshux/e-ultra-/issues). `e --misses clear` empties it.

When `gio` or `trash-put` is installed, deleting a single file or folder moves it to the trash. `e` refuses to delete `/`, your home folder or system directories.

## Typos, slang and short forms

```
$ e plz instal vlc
  Reading that as: install vlc
   → sudo apt-get install -y vlc
     Downloads and installs vlc.
   Run it? [y/N]

$ e hw much memmory do i hav
  Reading that as: how much memory do i have
   → free -h
     Shows how much memory is in use.
```

`e` fixes typos, drops filler like "plz" and "thx", and turns slang and chat shorthand ("yeet vlc", "whats ur ip") into words it knows. It always says how it read you, and asks before running a guess that changes anything. Names of files, folders and packages keep their spelling.

When none of its phrases fit, `e` looks through a dictionary of about 180 commands by what they do, and fills in the files, folders, names and numbers from your words:

```
$ e count words in notes.txt
   → wc -w notes.txt
     Counts the words in notes.txt.

$ e whats the ip of google.com
  Reading that as: what is the ip of google.com
   → getent hosts google.com
     Shows the IP address of google.com.
```

If a few fit, you pick one. If you left out a file or a name, `e` asks for it.

## Typing commands

You can also type a command the way you would in a terminal. With options, `sudo`, pipes or quotes it can only be a command, so `e` runs it as typed. Typos in command names are fixed: `e gti status` runs `git status`.

A command that only shows something runs straight away. Anything else asks first, and `e` says what it would change:

```
$ e rm -rf build
   → rm -rf build
     Runs this command exactly as typed.
     Deletes build and everything in it. Deleted files skip the trash.
   Run it? [y/N]
```

Some it won't run at all: `rm -rf /` or your home folder, writing over the disk the computer runs from, a fork bomb. If you really mean it, you can type it in a terminal yourself. `cd`, `export` and `alias` only work in your own terminal, so for those `e` shows the line to type there.

### Programs you don't have yet

A project's instructions say `make install` or `npm install`, and that program isn't on your computer? `e` installs it first, then runs your command:

```
$ e npm install
   → sudo pacman -S --needed --noconfirm npm && npm install
     npm isn't installed. This installs npm first, then runs your command.
   Run it? [y/N]
```

`e` knows which package has each of about 80 programs that instructions take for granted: build tools (make, cmake, gcc), languages and their package managers (python, pip, node, npm, go, cargo, java, ruby, php), git, docker and flatpak among them. Docker's service is turned on too. A program `e` doesn't know comes from the package with its name, when your system has one.

### Guides for another Linux

A guide written for Ubuntu says `sudo apt install vlc`, but your computer runs Arch? Type it after `e` anyway. `e` reads it as `install vlc` and uses your own package manager:

```
$ e sudo apt install vlc
  This computer uses pacman, not apt. Reading that as: install vlc
   → sudo pacman -S --needed --noconfirm vlc
     Downloads and installs vlc.
   Run it? [y/N]
```

This works for apt, dnf, yum, pacman, zypper, apk, xbps and snap commands, whichever one your computer has: installing, removing, updating, searching, listing what's installed and cleaning up. Put a line with `&&` in quotes: `e "sudo apt update && sudo apt install -y vlc"`. When a line asks for more than one thing, `e` lists them so you can run them one at a time. Anything else, like installing a `.deb` file, `e` says it can't change.

## Asking an AI

When nothing else fits, `e` can ask an AI to write the command: Claude Code if you have it, or else a model you run yourself with Ollama. By default it asks you first ("Ask Claude Code for a command? [y/N]"). `e ai` asks straight away:

```
$ e ai show the 3 biggest files here
  Asking Claude Code...
   → find . -maxdepth 1 -type f -printf '%s\t%p\n' | sort -nr | head -n 3
     Written by Claude Code. Read it before you say yes.
   Run it? [y/N]
```

`e` always asks before running what the AI wrote, whatever your other settings, and checks it the same way as a command you type. If it needs a program you don't have, `e` installs that first, and says so. The AI gets your request and one line about your system (distro, package manager, desktop, and whether you're root), nothing else. With Ollama, nothing leaves your computer.

```sh
e ultra set ai_help ask    # ask me first (the default)
e ultra set ai_help yes    # ask the AI without asking me
e ultra set ai_help no     # never ask an AI (e ai still works)
```

To use something else, point `E_ULTRA_AI_CMD` at it: `e` runs it with the question as the last argument (your request, that line about your system, and how to answer) and reads the command from what it prints.

## Installing apps

`e install` works out the package name for your distro before it installs anything. "obs studio" is one app, not two packages:

```
$ e install obs studio
   → sudo pacman -S --needed --noconfirm obs-studio
     Downloads and installs obs-studio.
   Run it? [y/N]
```

If your distro doesn't have an app, `e` gets it from the AUR on Arch, or from Flathub everywhere else. If a name doesn't exist at all, it says so and suggests close matches instead of failing halfway through.

You can also pick where an app comes from:

```
e install spotify from aur        # Arch only, through paru or yay
e install vlc from flathub        # just for you, no admin password
e install htop from fedora        # runs inside a Fedora box, shows up in your app menu
e remove htop from fedora
```

The boxes use [distrobox](https://distrobox.it). You can pick `ubuntu`, `debian`, `fedora`, `opensuse`, `alpine`, `void` or `arch`. The first time, `e` installs distrobox and podman, and downloads that distro.

On NixOS, `e install` uses `nix-env` with whichever channel you have (`nixos` or `nixpkgs`), or `nix profile` if you only use flakes. Run `e ultra` to have it tell you what to add to `configuration.nix` instead.

If you misspell a two-word app, `e` corrects it instead of installing two wrong packages: `e install beleana etcher` takes it to mean Balena Etcher. A typo in any package's name is fixed too (`e install thunderbrid`). When two names are just as close, `e` lists them instead of guessing.

You don't need to know an app's name. Ask for the kind of app, and `e` offers a few good ones:

```
$ e install a video editor
  A few apps fit:
   → e install kdenlive
     Kdenlive
   → e install shotcut
     Shotcut
   → e install openshot
     OpenShot
```

Apps that aren't made for Linux get the ones that do the same job: `e install photoshop` offers GIMP, Krita and Pinta. A command that comes in a package with another name installs that package (`e install dig` gets `bind9-dnsutils` on Debian and Ubuntu), and a Python library gets your distro's package for it (`e install numpy` gets `python3-numpy`).

## Hyprland

On Hyprland, `e` uses `hyprctl` and the Hypr tools:

```
e go to workspace 3               e move this window to workspace 2
e what windows are open           e show my keybinds
e take a screenshot of an area    e copy a screenshot
e screen record for 1m            e record my screen
e set my wallpaper to beach.jpg   e turn on night light
e pick a color                    e reload hyprland
e lock my screen                  e what's in my clipboard
```

```
$ e show my keybinds
   → hyprctl binds
     Lists your keyboard shortcuts.
  SUPER + Q                exec kitty
  SUPER + SHIFT + 3        movetoworkspace 3
```

Locking uses `hyprlock`, night light uses `hyprsunset`, the color picker is `hyprpicker`, and area screenshots use `grim` and `slurp`. Wallpapers go through `swww` or `hyprpaper`, whichever you run. If a tool is missing, `e` names the package to install. Workspaces, windows and keybinds also work on Sway. Setting the wallpaper also works on GNOME and KDE, night light on GNOME (on KDE, `e` tells you where its own Night Light setting is), and the clipboard anywhere `wl-clipboard` or `xclip` is installed. `e edit hyprland config` opens `hyprland.conf`, and `hyprlock`, `hypridle`, `hyprpaper`, `waybar`, `wofi`, `rofi`, `mako` and `dunst` configs work the same way.

## Moving windows

```
e make firefox fullscreen         e maximize this window
e float firefox                   e pin firefox
e focus firefox                   e move firefox to workspace 2
e center this window              e close the firefox window
```

On Hyprland and Sway these use `hyprctl` and `swaymsg`. On other desktops running X11 (GNOME or KDE on X11, XFCE, Cinnamon, MATE) they use `wmctrl`, which can do fullscreen, maximize, pin, focus, close and workspaces. GNOME and KDE on Wayland don't let programs move other windows, so there `e` says so and you use their keyboard shortcuts. On Windows, `e` can maximize, focus, close and fullscreen (F11) a window.

## Windows

In Git Bash, `e` answers with what Windows has: `winget` for apps, PowerShell, `netsh`, `taskkill`, `shutdown` and the Settings app.

```
e install firefox and vlc         e update everything
e uninstall discord               e is obs installed
e how much ram do i have          e what's eating my cpu
e disk space                      e what's my ip
e am i online                     e what's my wifi password
e close chrome                    e force close spotify
e lock                            e shutdown in 30 minutes
e mute                            e set volume to 40
e set brightness to 70            e take a screenshot
e turn on dark mode               e set my wallpaper to beach.jpg
e open bluetooth settings         e open downloads
e empty the trash                 e flush dns
e maximize chrome                 e set a timer for 10 minutes
```

Finding, moving, copying, zipping and renaming files and `git` work the same as on Linux, because Git Bash has the same tools. Things that only exist on Linux, like services, workspaces or `e burn`, say so instead of failing (`e burn` offers to install Rufus). Installing apps needs winget, which comes with Windows 10 and 11 as "App Installer".

In WSL, `e` is on Linux, and it opens files with Windows and uses the Windows clipboard.

## Writing an ISO to a USB drive

You don't need Etcher or Rufus to make a bootable USB drive:

```
$ e burn downloads/nixos.iso to usb
   → sudo dd if=/home/sam/Downloads/nixos.iso of=/dev/sdb bs=4M status=progress conv=fsync oflag=direct
     Writes nixos.iso to SanDisk Ultra, 32 GB (/dev/sdb). Everything on that drive is erased.
   Run it? [y/N]
```

When more than one USB drive is plugged in, `e` asks which one in a menu:

```
  ╭──────────────────────────────────────────────────╮
  │  e: burn                                         │
  ├──────────────────────────────────────────────────┤
  │  Which USB drive should nixos.iso go on?         │
  ├──────────────────────────────────────────────────┤
  │  1)  /dev/sdb   SanDisk Ultra, 32 GB             │
  │  2)  /dev/sdc   Kingston DataTraveler, 16 GB     │
  │  q)  cancel                                      │
  ╰──────────────────────────────────────────────────╯
```

`e burn` on its own does the same for the file: it lists the ISO and IMG files in your Downloads folder and the folder you're in. You can also name the drive yourself (`e burn nixos.iso to /dev/sdc`).

`e` only writes to USB drives. It refuses a disk that isn't removable and the drive your system runs from. It always asks before writing, even if you turned off the other questions. "flash", "write" and "make a bootable usb from nixos.iso" work too.

## Trying an ISO

`e try` asks what to do with an ISO:

```
$ e try nixos.iso

  ╭──────────────────────────────────────────────────────────╮
  │  e: nixos.iso                                            │
  ├──────────────────────────────────────────────────────────┤
  │  Run it in a virtual machine, or put it on a USB stick?  │
  ├──────────────────────────────────────────────────────────┤
  │  1)  Run it in a virtual machine                         │
  │  2)  Put it on a USB stick to install it on a computer   │
  │  q)  cancel                                              │
  ╰──────────────────────────────────────────────────────────╯
```

Plain `e try` takes the newest ISO in Downloads or the folder you're in. "open nixos.iso" and "install nixos.iso" ask the same question, and the USB choice works as in [Writing an ISO to a USB drive](#writing-an-iso-to-a-usb-drive).

To go straight to a virtual machine:

```
$ e run nixos.iso in a vm
   → qemu-system-x86_64 -name nixos -machine q35 -accel kvm -cpu host -m 4096 -smp 4 …
     Runs nixos.iso in a virtual machine: 4 GB memory, 4 CPU cores, 30 GB disk. The VM keeps what you install on it.
  The nixos VM is running in its own window. Start it again later with: e start the nixos vm
```

On Linux the VM runs in QEMU with UEFI firmware (OVMF), and with KVM when the computer has it. If QEMU isn't there, `e` installs it first, after asking. On Windows it uses VirtualBox, installed with winget. A VM gets half the computer's memory up to 4 GB, half its CPU cores up to 4, and a 30 GB disk that only takes up the space that's written to it. It has sound when PipeWire or PulseAudio is running, and no microphone.

A Windows ISO gets what Windows 11 checks for: a TPM 2.0, UEFI with Secure Boot, 4 GB of memory (when the computer has 6 GB or more), 2 CPU cores and a 64 GB disk. `e` knows a Windows ISO by its name or by the label Microsoft gives its discs. On Linux the TPM is [swtpm](https://github.com/stefanberger/swtpm), which `e` installs along with QEMU; it starts with the VM and stops with it. When the VM says "Press any key to boot from CD or DVD", click its window and press a key, or Windows setup won't start.

Each VM lives in `~/VMs`, so what you install in it is still there next time:

- `e start the nixos vm` starts it again, without the ISO. Part of the name is enough.
- `e delete the nixos vm` deletes it and its disk. It always asks first.

If KVM is off or you can't use it yet, `e` says how to fix it. Over SSH, with no screen to show the VM on, it says so instead of starting one.

## Android apps

`e install f droid` sets up [Waydroid](https://waydro.id), which runs Android apps on Linux, and then installs F-Droid inside it. `e install the play store` sets up Waydroid with Google's apps instead, and then you sign in. `e set up waydroid` just sets up Waydroid.

Waydroid needs a Wayland desktop (Plasma, GNOME and most others today). `e` warns you if you're on X11. The first setup downloads Android once, about 1 GB.

## NixOS

On NixOS, `e install vlc` adds `vlc` to `environment.systemPackages` in `/etc/nixos/configuration.nix` and runs `nixos-rebuild switch`. If the rebuild fails, `e` puts your old `configuration.nix` back, and the system stays on the generation it was already running. Apps that aren't free software (Steam, Discord, Spotify...) ask before `e` turns on `allowUnfree`.

`e remove vlc` takes an app out the same way, and `e update everything` runs `nixos-rebuild switch --upgrade`. If you'd rather use `nix-env`, run `e ultra set nix_installs profile`.

## Config files

`e` can open, change and undo config files by name:

```
e edit my bashrc
e edit fstab
e set Color to yes in pacman config
e set PermitRootLogin to no in sshd config
e where is my hyprland config
e undo last config change
```

Before changing a file, `e` saves a copy in `~/.local/share/e-ultra/backups`. Afterwards it checks the file with the program that reads it (`visudo` for sudoers, `sshd -t`, `nix-instantiate`, `findmnt --verify`, `bash -n` and a few others). If the check fails, it puts the old file back and shows you what was wrong.

The names it knows are bash, zsh, fish, git, ssh, sshd, sudoers, pacman, makepkg, mkinitcpio, fstab, hosts, hostname, grub, nixos, dnf, apt, environment, locale, sway, hyprland, i3, kitty, alacritty, foot, waybar and nvim. For anything else, give the path: `e edit /etc/something.conf`.

## Coding

`e code ...` passes your request to [Claude Code](https://claude.com/claude-code) if you have it, in the folder you're in:

```
$ e code a snake game in python
   → claude 'a snake game in python'
     Asks Claude Code to do this in ~/projects. It asks before it changes any file.
```

Without Claude Code, it asks a local model through [Ollama](https://ollama.com) and saves the result in `~/e-projects`. The model is `qwen2.5-coder` unless you pick another one with `e ultra set ai_model NAME`. If you haven't picked one and you already have other models but not that one, `e` uses one you have instead of downloading it. With neither installed, `e` tells you how to get one: `e install claude code` or `e install ollama`.

`e make me a bouncing ball game` still works without either of them, from a built-in template.

## How it works

`e` is a bash script, not an AI. It matches what you type against a list of patterns ("install X", "find pdfs bigger than 5mb", "what's eating my ram"), then against its dictionary of commands, and fills in the matching shell command. The same words always give the same command. Nothing you type is sent anywhere unless you let `e` ask an AI.

The only other network use is the obvious kind: installing packages, `e am i online`, `e what's my public ip` (asks ifconfig.me, or ipify, icanhazip or Amazon's checkip when it doesn't answer), `e what's the weather` (asks wttr.in, or Open-Meteo), `e internet speed test` (downloads a test file from Cloudflare, OVH or Hetzner) and `e update yourself` (asks GitHub). After a system update, `e` also asks GitHub once whether there's a newer `e`.

AI only comes in if you've installed Claude Code or Ollama yourself: for the coding commands (see [Coding](#coding)), and when `e` doesn't know what you mean (see [Asking an AI](#asking-an-ai)). What a model writes is labeled as such, and `e` asks before running it.

The English dictionary that helps `e` tell a typo from a real word comes from [SCOWL](http://wordlist.aspell.net/) by Kevin Atkinson; its copyright notice is in `lib/brain_english.sh`.

## Languages

You can type requests in English, 中文, हिन्दी, Español, Français, العربية, বাংলা, Português, Русский, اردو or 한국어. `e` answers in the language you typed in.

```
$ e busca pdf de más de 5mb
   → find . -type f \( -name "*.pdf" \) -size +5M
     Busca archivos que coincidan en esta carpeta (sin los ocultos).

$ e 什么占用了我的内存
   → ps aux --sort=-%mem
     列出最占内存的程序。

$ e डाउनलोड्स में क्या है
   → ls -lh ~/Downloads

$ e 5mb보다 큰 pdf 찾아줘
   → find . -type f \( -name "*.pdf" \) -size +5M
     이 폴더에서 맞는 파일을 찾습니다 (숨김 파일 제외).
```

It works the same way as English: each language has a word list in `lib/lang/` that turns your request into the English phrase `e` already knows. There's no translation service, so nothing leaves your computer. That also means it only understands the common ways of asking. If a request doesn't work, the English version will.

To always get answers in one language, whatever you type:

```sh
e ultra set lang fr      # or zh hi es fr ar bn pt ru ur ko en
e ultra set lang auto    # back to following what you type
```

`E_LANG=es e ...` does the same for a single command.

The translations haven't been checked by native speakers yet. If something reads wrong in your language, please open an issue or a pull request. Arabic and Urdu need a terminal that handles right-to-left text (Konsole, recent GNOME Terminal); in others the letters can come out in the wrong order.

## Settings

Run `e ultra` to open the settings. That's where you choose what `e` asks about, how much detail it shows, and a few other options.

```
$ e ultra
  1) Language                               [auto]
  2) Run sudo commands without my password  [off]
  3) Ask before install/remove              [on]
  4) Ask before deleting                    [on]
  5) Ask before closing apps                [on]
  6) Ask before service changes             [on]
  7) Ask before restart/shutdown            [on]
  8) Ask before move/copy                   [off]
  9) Ask before git push                    [on]
  10) Ask before changing config files       [on]
  11) Simplify level                         [0 full]
  12) Explain each command                   [on]
  13) Delete to trash if possible            [on]
  14) Ask an AI when e doesn't know          [ask first]
  15) Local AI model (Ollama)                [qwen2.5-coder]
```

On NixOS there's one more: whether apps go in `configuration.nix` or through `nix-env`.

**Run sudo commands without my password.** `e` never saves your password. Turning this on adds a sudo rule, `/etc/sudoers.d/e-ultra`, that lets you run your package manager, `reboot` and `poweroff` without typing it. `e` shows exactly what it allows, asks first, and checks the rule with `visudo` before saving it. Everything else still asks for your password. Keep in mind that any program running as you could then install packages as root, so only turn it on if you're the only one using your account. Turn it off and the rule is deleted: `e ultra set no_password off`.

Pick a number to switch it. Changes are saved straight away to `~/.config/e-ultra/config`.

The simplify level controls how much output you get:

- **0 full** shows the command and its complete output.
- **1 simple** shows short answers. For example, `e what's eating my ram` lists just the top 4 programs and how much memory each uses:

  ```
  $ e what's eating my ram
     → ps, top 4 programs by memory
       Lists the programs using the most memory.
  firefox              2104 MB
  code                 1388 MB
  spotify               612 MB
  discord               540 MB
  ```

  Disk space, network addresses, file searches and service lists get shorter too.
- **2 simplest** is the same as 1, but hides the command and shows only the plain-English answer.

You can also change settings without the menu:

```sh
e ultra show                  # list current settings
e ultra set simplify 1
e ultra set confirm_delete off
e ultra reset                 # back to defaults
```

Even with every "ask before" switch turned off, `e` still refuses to delete `/`, your home folder or system directories. Running a command typed after `e run` always asks first.

## Plugins

A plugin teaches `e` new phrases. It's a bash file in `~/.config/e-ultra/plugins/` (or `/etc/e-ultra/plugins/` for everyone on the computer) with a function whose name starts with `e_plugin_`. The function looks at `$I`, the request in lowercase, and sets `CMD` if the request is one it handles:

```bash
# ~/.config/e-ultra/plugins/weather.sh
e_plugin_weather() {
  [[ "$I" == "weather" || "$I" == "what's the weather" ]] || return 0
  CMD="curl -s wttr.in/?0"
  INTENT="plugin-weather"
  E_PLUGIN_WHY="Shows today's weather from wttr.in."
}
```

Set `IS_DESTRUCTIVE=true` if `e` should ask before running it. `CMD` can also be a function the plugin defines; then set `X_SHOW` to the command line `e` should show for it. Plugins run before the built-in phrases, so they can also change what an existing phrase does.

## Uninstall

```sh
./uninstall.sh          # user install
sudo ./uninstall.sh     # system install
```

This removes the `e` command and its files. It asks before deleting the cache in `~/.cache/e-ultra`. It won't touch an `e` that some other program installed.

## Compatibility

`e` needs bash 4.4 or newer (Git Bash on Windows has it). It detects the package manager (apt, pacman, dnf, zypper, xbps, apk, nix or Termux `pkg`) and the init system (systemd, OpenRC, runit or SysV). The test suite passes on Ubuntu 24.04, Debian 12, Arch, Fedora 41, openSUSE Tumbleweed and Kali Rolling. Alpine and Void should work but haven't been tested.

When you run it as root, it leaves out `sudo`. If `sudo` is missing and `doas` is installed, it uses `doas`. Menus use `dialog` or `whiptail` when available, and plain text otherwise.

To add your own phrases, point `E_HOOK` at a script (see `hooks.example.sh`). `E_PKG_MGR`, `E_SVC_MGR` and `E_OPEN_CMD` override detection.

## Tests

```sh
tests/run.sh
```

Most tests use `e -n`, so they never run anything. The rest work on copies in a temporary folder, with stand-ins for `sudo`, package managers, an AI, `nixos-rebuild`, Waydroid, distrobox and the Windows tools. `tests/windows.sh` runs the real Windows commands, on Windows, in CI.

## Support

If `e` saves you some time and you want to say thanks, you can tip on Cash App: [$Onthemoon487](https://cash.app/$Onthemoon487). Bug reports and ideas help just as much.

## License

MIT. Written by kalshux.

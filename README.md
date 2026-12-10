# e ultra

`e` lets you use the Linux terminal in plain English. Type what you want, and `e` shows the command it will run with a one-line explanation. It asks first before anything that installs, deletes, closes programs or restarts.

It's meant for people who are new to the terminal, and for anyone who forgets the flags for `find`.

## Install

Packages for the latest release (1.2):

```sh
# Ubuntu, Debian, Mint, Pop!_OS, Kali
wget https://github.com/kalshux/e-ultra-/releases/download/v1.2/e-ultra_1.2-1_all.deb
sudo apt install ./e-ultra_1.2-1_all.deb

# Fedora
sudo dnf install https://github.com/kalshux/e-ultra-/releases/download/v1.2/e-ultra-1.2-1.noarch.rpm

# Arch, Manjaro, EndeavourOS
sudo pacman -U https://github.com/kalshux/e-ultra-/releases/download/v1.2/e-ultra-1.2-1-any.pkg.tar.zst
```

Remove it later with your package manager (`sudo apt remove e-ultra`, `sudo dnf remove e-ultra`, `sudo pacman -R e-ultra`).

Or install from source, on any distro:

```sh
git clone https://github.com/kalshux/e-ultra-.git
cd e-ultra-
./install.sh            # just you, ~/.local/bin/e
sudo ./install.sh       # everyone, /usr/local/bin/e
```

A user install adds `~/.local/bin` to your `PATH` in `~/.bashrc` and `~/.zshrc` if it isn't there already. Open a new terminal afterwards.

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
     Downloads and installs vlc gimp.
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
```

Run `e` on its own for a menu, `e help` for more examples, or `e ultra` for settings. Add `-n` to see the command without running it (`e -n restart bluetooth`). `e --history` lists what you ran before.

When `gio` or `trash-put` is installed, deleting a single file or folder moves it to the trash. `e` refuses to delete `/`, your home folder or system directories.

## How it works

`e` is a bash script, not an AI. It matches what you type against a list of patterns ("install X", "find pdfs bigger than 5mb", "what's eating my ram") and fills in the matching shell command. The same words always give the same command. Nothing you type is sent anywhere.

The only network use is the obvious kind: installing packages, `e am i online`, and `e what's my public ip` (asks ifconfig.me).

One optional exception: `e make me a python script that ...` writes a starter file from a built-in template. If you have [Ollama](https://ollama.com) installed, it asks your local `codellama` model instead and tells you the code came from a model before running anything.

## Languages

You can type requests in English, 中文, हिन्दी, Español, Français, العربية, বাংলা, Português, Русский or اردو. `e` answers in the language you typed in.

```
$ e busca pdf de más de 5mb
   → find . -type f \( -name "*.pdf" \) -size +5M
     Busca archivos que coincidan en esta carpeta (sin los ocultos).

$ e 什么占用了我的内存
   → ps aux --sort=-%mem
     列出最占内存的程序。

$ e डाउनलोड्स में क्या है
   → ls -lh ~/Downloads
```

It works the same way as English: each language has a word list in `lib/lang/` that turns your request into the English phrase `e` already knows. There's no translation service, so nothing leaves your computer. That also means it only understands the common ways of asking. If a request doesn't work, the English version will.

To always get answers in one language, whatever you type:

```sh
e ultra set lang fr      # or zh hi es fr ar bn pt ru ur en
e ultra set lang auto    # back to following what you type
```

`E_LANG=es e ...` does the same for a single command.

The translations haven't been checked by native speakers yet. If something reads wrong in your language, please open an issue or a pull request. Arabic and Urdu need a terminal that handles right-to-left text (Konsole, recent GNOME Terminal); in others the letters can come out in the wrong order.

## Settings

Run `e ultra` to open the settings. That's where you choose what `e` asks about, how much detail it shows, and a few other options.

```
$ e ultra
  1) Ask before install/remove              [on]
  2) Ask before deleting                    [on]
  3) Ask before closing apps                [on]
  4) Ask before service changes             [on]
  5) Ask before restart/shutdown            [on]
  6) Ask before move/copy                  [off]
  7) Ask before git push                    [on]
  8) Simplify level                     [0 full]
  9) Explain each command                   [on]
  10) Delete to trash if possible           [on]
```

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

## Uninstall

```sh
./uninstall.sh          # user install
sudo ./uninstall.sh     # system install
```

This removes the `e` command and its files. It asks before deleting the cache in `~/.cache/e-ultra`. It won't touch an `e` that some other program installed.

## Compatibility

`e` needs bash 4 or newer. It detects the package manager (apt, pacman, dnf, zypper, xbps, apk, nix or Termux `pkg`) and the init system (systemd, OpenRC, runit or SysV). The test suite passes on Ubuntu 24.04, Debian 12, Arch, Fedora 41, openSUSE Tumbleweed and Kali Rolling. Alpine and Void should work but haven't been tested.

When you run it as root, it leaves out `sudo`. If `sudo` is missing and `doas` is installed, it uses `doas`. Menus use `dialog` or `whiptail` when available, and plain text otherwise.

To add your own phrases, point `E_HOOK` at a script (see `hooks.example.sh`). `E_PKG_MGR`, `E_SVC_MGR` and `E_OPEN_CMD` override detection.

## Tests

```sh
tests/run.sh
```

The tests use `e -n`, so they never run anything.

## Support

If `e` saves you some time and you want to say thanks, you can tip on Cash App: [$Onthemoon487](https://cash.app/$Onthemoon487). Bug reports and ideas help just as much.

## License

MIT. Written by kalshux.

Name:           e-ultra
Version:        2.1
Release:        1%{?dist}
Summary:        Say what you want in plain words and get the right Linux command
License:        MIT
URL:            https://github.com/kalshux/e-ultra-
Source0:        %{url}/archive/refs/tags/v%{version}.tar.gz#/%{name}-%{version}.tar.gz
BuildArch:      noarch

Requires:       bash coreutils findutils gawk grep procps-ng sed
BuildRequires:  bash coreutils diffutils findutils gawk grep sed
Recommends:     zip
Suggests:       fzf NetworkManager glib2

%description
e turns plain requests like "what's eating my ram" or "find pdfs bigger than
5mb" into the matching shell command, explains it, and asks before anything
risky. It understands English, Chinese, Hindi, Spanish, French, Arabic,
Bengali, Portuguese, Russian, Urdu and Korean, and answers in the language
you used.

%prep
%autosetup -n e-ultra--%{version}

%build

%check
bash tests/run.sh > tests.log 2>&1 || { tail -40 tests.log; exit 1; }

%install
install -d %{buildroot}%{_datadir}/e-ultra/lib/lang %{buildroot}%{_datadir}/e-ultra/lib/cepro %{buildroot}%{_bindir}
install -m755 e %{buildroot}%{_datadir}/e-ultra/e
install -m644 lib/*.sh %{buildroot}%{_datadir}/e-ultra/lib/
install -m644 lib/lang/*.sh %{buildroot}%{_datadir}/e-ultra/lib/lang/
install -m644 lib/cepro/*.py lib/cepro/*.png %{buildroot}%{_datadir}/e-ultra/lib/cepro/
install -m644 hooks.example.sh %{buildroot}%{_datadir}/e-ultra/
ln -s ../share/e-ultra/e %{buildroot}%{_bindir}/e

%files
%license LICENSE
%doc README.md
%{_bindir}/e
%{_datadir}/e-ultra/

%changelog
* Tue Dec 29 2026 kalshux <kalshux@users.noreply.github.com> - 2.1-1
- Keeps working as Linux changes: replaced programs, renamed packages, more apps from Flathub
- Fedora Atomic, openSUSE Aeon and SteamOS; doas or run0 without sudo; wget without curl

* Mon Dec 14 2026 kalshux <kalshux@users.noreply.github.com> - 2.0-1
- Understands typos, slang and typed commands, finds commands and apps by what they do, and can ask an AI

* Sun Dec 13 2026 kalshux <kalshux@users.noreply.github.com> - 1.9-1
- Small fixes

* Sun Dec 13 2026 kalshux <kalshux@users.noreply.github.com> - 1.8-1
- Fixes, and updates now reach people who already had 1.7

* Sat Dec 12 2026 kalshux <kalshux@users.noreply.github.com> - 1.7-1
- Windows (Git Bash): apps with winget, system info, power, sound, screen, windows and settings
- Window commands: fullscreen, maximize, float, pin, focus, close and move windows
- Dark mode on GNOME and KDE

* Sat Dec 12 2026 kalshux <kalshux@users.noreply.github.com> - 1.6-1
- Hyprland: workspaces, windows, keybinds, area screenshots, wallpaper, night light, color picker
- New: e burn file.iso to usb writes an ISO to a USB drive, with a menu to pick the drive
- Installs on NixOS use the right channel, and there's a Nix package and flake
- Two-word app names with a typo are corrected instead of split

* Fri Dec 11 2026 kalshux <kalshux@users.noreply.github.com> - 1.5-1
- Understands volume, brightness, screenshots, Wi-Fi, timers, weather, logs and more
- Answers from /proc and /sys when free, ps, lscpu, ip, ss or find are missing

* Fri Dec 11 2026 kalshux <kalshux@users.noreply.github.com> - 1.4-1
- Speaks Korean
- Works on minimal systems without cmp or ps

* Fri Dec 11 2026 kalshux <kalshux@users.noreply.github.com> - 1.3-1
- Installs apps from the AUR, Flathub, Waydroid or a distrobox
- Edits config files with a backup and a check, and updates itself

* Thu Dec 10 2026 kalshux <kalshux@users.noreply.github.com> - 1.2-1
- Requests and replies in 10 languages

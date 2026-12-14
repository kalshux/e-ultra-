#!/usr/bin/env bash
# shellcheck disable=SC2034  # read by lib/brain.sh
# e-ultra/lib/brain_words.sh: the words people type, and the words e knows
#
# Used only when e didn't understand a request. Each line is
#   word e knows: other ways to say it, comma separated
# "-" on the left means "leave it out" (filler like "pls" or "how do i").
# "^" before it means only at the start: "hello" goes in "hello, show my ip"
# but stays in "search for hello world".
# "^" before a word means the other ways count only as the first word,
# so "yeet vlc" is "remove vlc" but "the yeet song" stays as it is.
# Lines starting with "=" list words e knows: a word that is one or two
# letters off from one of these is taken as a typo of it ("batery" -> battery).
# Real English words are never changed (lib/brain_english.sh has them),
# so only slang, short forms, phrases and words not in English go here.
# Write the other ways without apostrophes: "what's" is looked up as "whats".

E_BRAIN_WORDS='
# ── filler: left out ────────────────────────────────────────────────────────
^-: yo, hey, hi, hello, hiya, oi, ok, okay, okey
-: pls, plz, plez, pleez, pleaz, plss, please, pleeease, pleaseee, kindly, thx, thanx, thnx, thnks, thanks, thank you, thank u, ty, tysm, thanks in advance, ty in advance, lol, lmao, bro, bruh, dude, fam, rn, right now, asap, real quick, quickly, for me, if you can, if u can, if possible, if you could, just, simply, actually, basically, literally, kinda, sorta, maybe, perhaps, um, umm, uh, uhh, hmm, hmmm, so yeah, yeah, idk, i guess, i think, i mean
^-: can you, can u, could you, could u, would you, would u, will you, will u, can ya, could ya, cud u, can i, could i, may i, help me, help me to, i need help to, i need help with, i want to, i wanna, i want u to, i want you to, i need to, i need you to, i need u to, i would like to, id like to, i would like you to, i gotta, i have to, how do i, how do you, how can i, how would i, how should i, how 2, how to, how do u, how can u, is there a way to, is it possible to, is there any way to, show me how to, tell me how to, teach me how to, i was wondering if you could, i wonder if you could, let me, lemme, go ahead and, try to, please could you, you should, you need to, u need to, lets, let us, gotta, wanna
# ── what you want done (first word only) ───────────────────────────────────
^install: instal, instll, isntall, intall, insall, installl, innstall, instlal, intsall, download and install
^uninstall: uninstal, unistall, uninstll, unintall, unisntall, deinstall
^remove: yeet, nuke, zap, axe, ditch, scrap, chuck, toss, throw away, throw out, get rid of, do away with, wipe out, delete forever
^show: see, view, tell me, let me see, lemme see, look at, peek at, give me a look at, gimme a look at, gimme, give me, show me
^find: hunt for, hunt down, track down, dig up, where did i put, where did i save, where did i leave, i lost, i cant find, i cannot find, cant find, cannot find, look for, search for, search up
^open: start up, pull up, bring up, fire up, boot up, load up, run the app
^close: shut, x out, x out of, get out of, terminate, end task, murder
^turn on: switch on, flip on, flick on, activate
^turn off: switch off, flip off, flick off, deactivate
^restart the computer: reset the computer, reset my computer, reset the pc, reset my pc, reset the laptop, reset my laptop, turn it off and on again, turn it off and on, turn off and on
^shut down: power down
^update everything: upgrade everything, refresh everything, get updates, get all updates, get the latest updates, bring everything up to date, update all, update all the things, update my stuff
^check: double check, verify, inspect, examine, test
^rename: ren, change the name of, change name of
^compress: zip up, pack up, tar up, bundle up, squash
^extract: unarchive, un zip
^download: dl, down load, dwnld, dload
^mute: silence, shh, shush, hush, be quiet
^unmute: un mute, turn sound back on, sound back on
^sleep: standby, stand by, nap, doze, go to sleep, put to sleep
mute: shut up
louder: more volume, pump it up, blast it
quieter: less volume, softer, too loud
brighter: more brightness, more light
dimmer: less brightness, less light, too bright
# ── things you ask about ────────────────────────────────────────────────────
volume: vol, sound level, loudness, audio level, volume level
brightness: backlight, screen light, brightness level, display brightness
wallpaper: bg, wall paper, backdrop, desktop picture, desktop image
wifi: wi fi, wi-fi, wlan, wify, wireless internet
bluetooth: bt, blue tooth, bluetooth thing
internet: interwebs, interweb, net connection
computer: rig, puter, compooter
memory: memmory, memery, memroy, ram memory
disk: harddrive, harddisk
space: space left, room left, storage left
battery: batt, juice, battery life, battery level, charge level, power left, juice left
temperature: temperatures
processes: procs, running stuff, background apps
folder: fldr, foldr
folders: fldrs
pictures: pics, pix, fotos
picture: pic, foto
videos: vids
video: vid
music: tunes
documents: docs
password: pw, pword
username: user name, login name, account name
ip address: ip addy, ip adress
public ip: real ip, internet ip, wan ip, external ip, outside ip, outside ip address, external ip address
local ip: lan ip, internal ip, private ip
settings: prefs
trash: rubbish bin, rubbish, garbage can, wastebasket, waste basket, trash can, trashcan, recycling bin
errors: error messages, faults
distro: distribution, linux version, linux distro, flavor of linux, flavour of linux
os: operating system, op system
gpu: video card, gfx, gfx card, graphics chip
usb stick: memory stick, usb key, flash drive, thumb drive, pen drive, pendrive, thumbdrive, flashdrive
a timer: an alarm, a countdown, a stopwatch
timer: alarm, countdown, stopwatch
remind me: set a reminder, make a reminder, create a reminder, add a reminder
weather: forecast, weather forecast, temperature outside, how cold is it, how hot is it outside, is it raining, will it rain, wttr
internet speed: bandwidth, connection speed, wifi speed, download speed, upload speed, net speed, how fast is the internet, how fast is my internet
computer name: pc name, machine name, device name, host name
duplicate files: dupes, dupe files, same files, copies of files, double files
big files: giant files, massive files, fat files, space hogs
taking up space: hogging space, filling up the disk, filling my disk, filling up my disk
slow: laggy, sluggish, stuttering, choppy, really slow, super slow, so slow
freezing: stuck, not moving
not responding: unresponsive, wont respond, doesnt respond, wont close, wont quit
dark mode: darkmode, night theme, black theme
light mode: lightmode, white theme, day theme
night light: nightlight, night shift, nightshift, blue light filter, bluelight filter, warm screen
clipboard: clip board, copied text
keyboard shortcuts: hot keys, shortcut keys, key binds, key bindings
workspace: virtual desktop
fullscreen: full-screen
resolution: screen res, display size
screenshot: screen shot, screengrab, screen grab, screen cap, screencap, screen capture, screencapture, snip, prtsc, prt sc, printscreen, print screen, prnt scrn, screenie, screeny, snap of the screen, pic of the screen, picture of the screen, photo of the screen
# ── short forms and misspellings of everyday words ──────────────────────────
my: ur, yur, yor, your
you: u, ya, yah, yu, yall
are: r
the: da, tha, teh
and: n, nd
with: w/, wiht
without: w/o
about: abt
because: cuz, coz, bcuz, bcoz, b/c
though: tho, altho
through: thru
something: smth, sth, smthn, somethin, sumthin, sumthing
nothing: nothin, nuthin
everything: evrything, everythin, evrythin
people: ppl
number: num, nr
numbers: nums
night: nite
tonight: tonite
tomorrow: tmrw, tmr, tomoro, tomorow, 2moro, 2morrow
today: 2day, tday
before: b4
have: hav, hv
know: kno, knw
what: wat, wut, wht, whut, wot
what is: whats, wats, wuts, whts, whatz, wat is, wut is, wot is
how: hw, hwo
how much: hw much, how mch, how mich
why: wy, whyy
where: wher
where is: were is, wear is
when: wen, whn
which: wich, whic
this: ths, thsi
that: tht
there: ther
okay: kk
minutes: minuts, minuites, mnts
percent: per cent, pct, procent
# ── numbers in words ────────────────────────────────────────────────────────
1 minute: one minute, a minute
1 hour: one hour, an hour
2 minutes: a couple minutes, a couple of minutes, couple minutes, couple of minutes
15 minutes: a quarter hour, quarter of an hour, a quarter of an hour, quarter hour
30 minutes: half an hour, half hour, a half hour
90 minutes: an hour and a half, one and a half hours
2 hours: a couple hours, a couple of hours, couple hours, couple of hours
2: two
3: three
4: four
5: five
6: six
7: seven
8: eight
9: nine
10: ten
11: eleven
12: twelve
13: thirteen
14: fourteen
15: fifteen
16: sixteen
17: seventeen
18: eighteen
19: nineteen
20: twenty
25: twenty five, twenty-five
30: thirty
40: forty, fourty
45: forty five, forty-five
50: fifty
60: sixty
70: seventy
80: eighty
90: ninety
100: hundred, a hundred, one hundred
volume 100: max volume, maximum volume, full volume, volume all the way up, full blast
volume 50: half volume
volume 0: no volume, zero volume
brightness 100: max brightness, maximum brightness, full brightness, brightest
brightness 50: half brightness
brightness 10: lowest brightness, min brightness, minimum brightness, darkest

# ── words e knows: a typo of one of these is fixed (most used first) ────────
= show turn open git screen make list disk restart down computer installed get file window status drive
= which night install files all reboot folder find enable app name light have from disable config version
= sound set running network cpu word volume theme switch stop remove out last usb trigger start packages
= named move mode memory iso internet img configuration close clean changes change called apps whats
= updates system size search package new many laptop info image glass free directory code boot background
= with where update uninstall today sudo storage shutdown shut reload ram processor now minutes mins linux
= hours help flash edit eating desktop day clear check brightness who wallpaper using use ultra ssd shot
= shortcuts seconds remind put push pull programs program power path past much logs log kernel empty date
= current create copy connection clipboard bin biggest bigger big available add write workspace working
= wifi why usage top time text take speed software shift service run quieter purge process poweroff ports
= port picture onto louder look listening like largest large inside here grab full float filter exit
= drives download distro delete center cache burn break bluetooth active work wireless windows week
= upload upgrade unfloat undo under trash toggle tile terminal taking table sync stick since sign settings
= services send selection resolution rename reinstall region reduce record recently raise quit plugged
= please pictures photos photo performance percent people password partition online next newest networks
= nearby message messages machine mount month modify modified locate load lines line left launch latest
= larger kill keyboard keybinds keybindings into increase images hotkeys hot host highest hardware hard
= graphics force folders focus floating first examples errors end duplicate display diff devices decrease
= days dark crash count continue containing connect commits centre card capture cancel caches bootable
= block audio area android about yourself yesterday weather waydroid video user uptime unzip unused untar
= unpack unneeded tomorrow timer tiled thumbnails threads things thermal temperature task suspend stuff
= sort speakers smaller slowing slow sleep sized signed shell server screenshot script restore responding
= release refresh recycle recording recent reachable public processors problems ping picker pick paste
= partitions panel overheating outside orphan older old mute mounts mounted more monitor model maximize
= manager login logged lock level less leftover lagging installer interfaces interface hung history hidden
= hibernate healthy health gpu fullscreen frozen freezing freeze flatpak flathub fix fetch extract
= external erase error everything environment dying duplicated disks directories dimmer dim device
= dependencies decompress darker created crashed crank cpus cores contents connected command cleanup chip
= charging changed calendar cards browse bring brighter breakdown blur bindings below battery bar
= autoremove application address adapters abort what how this that there much many more
= firefox chromium chrome brave vlc mpv gimp krita inkscape blender kdenlive shotcut openshot audacity
= obs steam lutris heroic discord spotify telegram signal thunderbird libreoffice onlyoffice vscode
= neovim vim nano emacs gedit kate htop btop neofetch fastfetch python nodejs java rust golang docker
= podman distrobox snap curl wget ffmpeg zoom slack teams whatsapp skype nautilus dolphin thunar nemo
= konsole kitty alacritty wezterm ghostty calculator gparted timeshift gnome plasma xfce cinnamon lxqt
= cosmic wayland waybar wofi rofi dunst mako hyprland sway notepad
'

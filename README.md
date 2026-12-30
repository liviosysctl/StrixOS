![Strix, nocte vigilat](docs/images/banner.jpg)

Strix is a NixOS-based desktop distribution: Hyprland with a shell of its own in Quickshell, own services in Rust, and one theme that reaches every part of the system, from the boot splash to the terminal. The machine is described in `/etc/nixos`, three commands rebuild, update and add apps, and files and code have a window of their own in the same look.

```
Version :: 0.12.0
Base :: NixOS unstable
Desktop :: Hyprland, the shell in Quickshell
Themes :: albums of pictures from StrixUI, each dark and light, Nocturne first
State :: work in progress, tested on an old laptop
```

## The look

![Desktop](docs/images/desktop.jpg)

The look comes from [StrixUI](https://github.com/liviosysctl/StrixUI), the design system of Strix. A theme is an album of plates: Nocturne, twelve prints of dusk and weather, is the first; Alpenglow shows the Alps, Tides the sea and Firmament the night sky. Every plate has two colours of its own, and the whole desktop takes them on: windows, terminal, editor, browser, folders. Each album has a dark and a light variant. Another plate of the album comes every 10 minutes unless you keep the one you have. The lock screen and the login show the first plate of the machine's album. Widgets stand on a grid on the desktop, on every screen its own, each drawn for what it shows and laid out for its size; a drag moves one, pulling an edge or a corner sizes it. Super Shift W, or a right click on the desktop, opens the shelf with all of them: clocks and a calendar, the weather, notes, music and sound, the system, devices, apps, games and files, pictures. Each shows itself live in the size it will have, and can be searched for, dragged out and set up. The weather asks [Open-Meteo](https://open-meteo.com) only once it is on the desktop and you have set a place. A new widget is one file in `shell/qml/widgets` and one entry in `Kinds.qml` beside it.

The desktop stands in the light of the hour. On a plate with a sky the sun and the moon stand where they stand over your place (that of the time zone, nothing is asked over the network), the moon in its phase, and their light falls on the picture and on everything that lies on it.

| | |
|---|---|
| ![Lock screen](docs/images/lock-screen.jpg) | ![Theme picker](docs/images/theme-picker.jpg) |
| ![Search](docs/images/search.jpg) | ![The pictures of an album](docs/images/albums.jpg) |
| ![Dock](docs/images/dock.jpg) | ![Cheat sheet](docs/images/cheat-sheet.jpg) |
| ![Settings](docs/images/settings.jpg) | ![Boot splash](docs/images/boot-splash.jpg) |

Sources and licences of every picture are in [docs/images/README.md](docs/images/README.md).

## Branches

| Branch | Content |
|---|---|
| `main` | The distribution. Releases come from here. |
| `m245-poc` | The proof of concept for the school module M245, based on 0.2.0. Its ISOs are built from the branch, not released. |

## What is in the repository

| Path | Content |
|---|---|
| `branding.nix` | The only place the distro name appears. Everything else derives from it. |
| `lib/mk-system.nix` | `lib.mkSystem`: builds a machine from the files in `/etc/nixos`. |
| `lib/mk-server.nix` | `lib.mkServer`: builds a server without a screen, on a machine of its own (`bare-metal`), as a system container (`incus-container`) or as a VM in Incus (`incus-vm`). |
| `modules/` | The distro modules, a folder per area and a `default.nix` in each that lists its files: `core` (what every machine has: os-release, base system, the binary cache, the tools), `boot`, `hardware` (what nixos-facter found and the drivers that follow from it, NVIDIA's among them; firmware, the newest kernel, memory, heat), `storage`, `desktop` (the session of a user), `apps` (the terminal's tools, Neovim for servers, the packages of `apps.json`, nix-ld for programs built for other systems), `server` (what a server has instead of the desktop: SSH with keys only, systemd-networkd, nftables, `strix-activate`, the targets of `lib.mkServer`, Incus on a bare-metal host). |
| `modules/storage/btrfs.nix` | Disk layout with disko: GPT, ESP, optional LUKS, btrfs with flat subvolumes, Snapper for `/home`, hibernation. |
| `modules/storage/backup.nix` | Backups away from the machine with restic: the home folders and what Clean Root keeps, to a server over SSH, Proton Drive, a disk or any restic repository. Set up in Settings › Backup or with `sudo strix-backup setup`; then about once a day while on power, and old ones thin out (`strix.backup`). |
| `modules/storage/impermanence.nix`, `packages/persist/` | Clean Root: `/` starts empty at every boot and only what the module lists survives, from the `@persist` subvolume (with [impermanence](https://github.com/nix-community/impermanence)). `strix-persist` (Rust) makes the new root in the initrd, keeps the password and the time zone, copies what is kept into `/persist` (`keep-all`) and lists what the next boot would take (`lost`). |
| `modules/boot/loader.nix` | GRUB as the boot loader: hidden menu, shown for a few seconds when Windows or another system is found; drawn in the selected theme. A new version has two starts to reach the login screen (`strix.boot.tries`); when they are used up GRUB starts the last version that came up, which becomes the default again, and the desktop says so once. |
| `modules/boot/splash.nix` | Graphical boot with Plymouth: the owl, which goes from points to whole as far as the start is and shuts its eyes when the machine goes off, the word under it, a styled passphrase field. |
| `modules/boot/login.nix` | The login screen as soon as the graphics card has its driver, instead of after the six seconds systemd holds such a service back. |
| `modules/hardware/usb.nix` | A USB device that does not answer no longer holds up the keyboard for a minute: the start goes round the ports quickly first and patiently afterwards. `strix.hardware.usb.ignorePorts` keeps a broken port switched off. |
| `modules/desktop/theme.nix` | The theme engine on the system: the `strix-theme` command, the service that applies the theme at boot, the boot splash that follows it. |
| `modules/server/incus.nix` | A bare-metal server as the host of Incus: Incus LTS with its web UI, a ZFS pool on the rest of the disk, a macvlan network and a profile per VLAN. |
| `modules/server/targets/` | What only one target has: `bare-metal.nix` (systemd-boot, the disk layout without swap), `secure-boot.nix` (lanzaboote with the machine's own keys, enrolled by itself), `unlock.nix` (the encrypted disk opened by the TPM or over SSH into the initrd), `power.nix` (little power when idle: the energy preference of the CPU, no radios, no sleep, the lid ignored), `container.nix` and `vm.nix` (Incus, with `system.build.incusImage` for `incus image import`). |
| `modules/server/efficiency.nix` | What keeps every server cheap when idle and fair under load: no oomd, the Nix daemon behind the services, none of the tools of `/etc/nixos`, fair queueing and BBR. |
| `packages/deploy/` | `strix-deploy` (Rust) on the machine that deploys: builds a server's system from its flake, copies it over SSH and switches; the server goes back by itself unless it is reached again (`strix-activate`). Also the first install with nixos-anywhere, the passphrase into the initrd, Wake-on-LAN. `nix run .#deploy` works on any NixOS. |
| `themes/` | `default.nix`, the theme a new installation starts with (`nocturne`). The themes are the albums of [StrixUI](https://github.com/liviosysctl/StrixUI), a flake input, each in a dark and a light variant. [themes/README.md](themes/README.md) describes the format and the theme repositories. |
| `packages/theme-engine/` | The theme engine in Rust: reads and checks themes, switches them at runtime, fetches and checks theme repositories, writes the colours for Hyprland, Ghostty and GTK, the light in the terminal, and the pointer of every album. `terminal.rs` says what each number of the terminal's palette means. |
| `shell/terminal/`, `modules/apps/terminal.nix`, `modules/apps/prompt.nix` | The terminal: the prompt of zsh and bash (one round pill with the command behind it, in zsh only at the newest prompt), the completion and what is lit while typing, the greeting of the first window, the colours of code. Every tool takes its colours by number from the palette, so open windows and servers behind SSH follow the theme. |
| `packages/search/`, `modules/desktop/search.nix` | The search service behind Search and the cheat sheet: apps, the actions of `menu.toml`, every row of Settings; it also makes the Hyprland keys and keeps the user's own keys. |
| `packages/desk/` | The commands of the desktop in Rust: `strix-capture` (screenshots, recordings, the colour picker), `strix-idle` (what happens when nobody is at the machine), `strix-monitor` (btop in the colors of the theme), for Settings `strix-defaults` (which app opens what), `strix-storage` (the disks and what fills them), `strix-printers`, `strix-history` (every change made in Settings, and undo) and `strix-battery` (the charge limit), `strix-automount` (sticks and cards mount by themselves), `strix-clipboard` (the clipboard history and its pins), `strix-session` (the apps of the last session open again after logging in), `strix-instances` (the containers of the owner's Incus servers, in the terminal) and `strix-nightlight` (how warm the evening is and from when to when). |
| `packages/link/`, `modules/desktop/link.nix` | The link to the phone in Rust: the protocol both ends speak (the Strix app on Android takes the library from here) and `strix-link`, the service of the desktop. While the desktop is locked the phone gets no files, clipboard, windows or macro keys. In the evening it asks the phone once whether to turn off, and does so when the backup, the update and the terminals are done. |
| `packages/lab/`, `modules/desktop/lab.nix` | The homelab on the desktop: `strix-lab` holds the sign-in to the service behind documents and bills (sealed with a key in the keyring), keeps a line open to it and tells the shell and the app what changes. `~/.config/strix/lab.toml` says which homelab (`issuer`, `app`); without it nothing runs. `strix-lab` in a terminal shows the open bills. The library is also the phone's. |
| `packages/sounds/` | The sounds of the desktop, made while building, a set in the key of each album: calm ones for locking, a message, a capture, a recording, a wrong password, the timer, a switch, a panel, the volume, a device that comes or goes, something added, removed or copied and another theme. Where `~/.local/share/strix/sounds` holds the sound of an event cut from your own Portal 2 (`sounds.sh` of ApertureAssets: every event the game has a sound for), the shell plays that in its place; these sounds are the fallback on a machine without the game. |
| `packages/tools/`, `modules/core/tools.nix` | The tools around `/etc/nixos` in Rust, one program under eight names: `strix-rebuild`, `strix-update`, `strix-apps`, `strix-store`, `strix-generations`, `strix-doctor`, `strix-backup` and `strix-hardware`. An update, an app that comes or goes and going back to another version also run as services (`lib/job.nix`): the window Strix starts them after the password, the phone two of its own without one (`strix.link.update`). Each writes how far it is to `/run/strix`. |
| `packages/dev/` | The commands for working on the distribution in Rust (`dev` in the dev shell): the commit-message hook, the system a commit builds, the pages of the installer as pictures, the release files of an ISO, the check of the tab completion, the screenshots of the desktop test against their references (`dev shots`). |
| `packages/ui/`, `modules/desktop/ui.nix` | The design system of StrixUI on the machine: the QML module for Quickshell, the wallpapers, the fonts. |
| `modules/desktop/` | The desktop, one file per part (`hyprland.nix`, `login.nix`, `shell.nix`, `look.nix`, `theme-session.nix`, `power.nix`, `files.nix` and so on): Hyprland as a UWSM session, the login of Strix under greetd (or tuigreet), PipeWire, the apps of the cheat sheet, the shell as a user service, hypridle, and the session's theme service: another plate every 10 minutes unless kept, Hyprland, Ghostty, the folders and the pointer follow. |
| `shell/hypr/hyprland.lua` | The Hyprland configuration (Lua, Hyprland 0.55 and later): measures and motion of StrixUI; it requires `machine.lua`, `theme.lua` and `bindings.lua`, which Nix and the theme engine write. |
| `shell/qml/` | The shell in Quickshell from StrixUI's QML module: wallpaper with the clock of the desktop and the frame around the picture (`Frame.qml`), top bar (its upper side), dock (tools with the key each has, a right click for the panel of a tool, what is playing with its sound as bars), lock screen, Search, cheat sheet, overview of the workspaces, notifications, volume and brightness growing out of the frame at the right, clipboard history, theme picker, Settings, the password window of polkit, the welcome at the first login, what an update brought, the sounds of the desktop and the frame times. Everything that opens leaves by one rule: `WayOut.qml` (Escape, a click outside, one at a time, the focus), `StepBack.qml` (what Escape takes back first), `UndoLine.qml` (bringing back what was removed); `Front.qml` knows them all, and `qs -c strix ipc call front surfaces` names them for the test. `qs -c strix ipc show` lists what Hyprland can call. |
| `packages/shell/` | The same with its shaders compiled, as the desktop runs it: `sky.frag` lets the light of the hour fall on the plate, `edge.frag` draws what grows out of the frame and the bar, `filesglass.frag` and `filescard.frag` the smoked glass of Files. |
| `shell/qml/Updater.qml`, `shell/qml/JobWatch.qml` | The jobs of the machine as the shell sees them: starting the update from the bar, the widget and Settings, and one notification when an update or an app is done, also when the window it was started in is closed. |
| `packages/files/`, `shell/qml/Files*.qml`, `modules/desktop/files.nix` | Files, the file window: `strix-files [FOLDER\|FILE\|ADDRESS...]` opens it (Super E), `--show PATH...` shows things in their folder. It is also the dialog of every other app that opens or saves something, and what a browser means by "show in folder": `strix-files-portal` answers for both on the session bus. Two crates in Rust, `helper/` (folders, copies, the trash, archives, phones and network shares) and `portal/` (the command and the service). |
| `packages/workshop/`, `shell/qml/Workshop*.qml`, `modules/desktop/workshop.nix` | Workshop, the window for the tests of a repository (`strix.desktop.workshop.enable`, off by default). `strix-workshop` opens it, `strix-workshop run KIND` runs the steps a repository names in its `workshop.toml` one after the other and keeps what they said, `strix-workshop ask` puts a card on the screen and waits for the answer. It also shows the sessions of Claude Code and how much of its subscription is used. |
| `packages/butler/`, `shell/qml/Butler*.qml`, `modules/desktop/butler.nix` | The assistant as one sees him: his head in the bar with a panel, his widget, his page in Settings. `Butler.qml` knows what he does and tells every face of him the same, in short lines without a name or a title. `core/` (Rust) draws him, `face/` and `qml/` make a module for QML of it, `firmware/` puts the same drawing on a small display on the desk (an ESP32-S3 with 456 x 280 pixels, `firmware/flash.sh`), and `line/` is `strix-taby`, which the shell speaks to it through. He needs no chat, no service and no network. Super A opens the chat, where the window for it is installed. |
| `packages/code/`, `modules/desktop/code.nix` | The editor, `strix-code [--wait] [--goto FILE:LINE] [PATH...]` (Super Shift E): VSCodium in the look of the shell, in the colours of the plate while it runs, with the languages of this repository set up. |
| `modules/desktop/default-apps.nix` | Which app opens what, and `strix-edit`, the `EDITOR` of the terminal: the editor in the desktop, until its tab is closed, and micro over SSH, on a tty and behind `sudo`. Neovim (`modules/apps/neovim.nix`) is what a server has; `strix.neovim.enable` brings it to a desktop as well. |
| `shell/greeter/` | The login screen in Quickshell, run by greetd in cage; it starts the same UWSM session. |
| `modules/desktop/browser.nix`, `shell/browser.toml` | Zen, the browser, in the colors of the theme and the shape of the shell. With a start page of one's own (`"browser.startup.homepage"` under `[prefs]` in `~/.config/strix/browser.toml`) a new tab shows that page, with an empty address bar to type into. |
| `modules/desktop/chat.nix` | Strix, the window of the desktop (`strix-app-pc [home\|chat\|ask [--file PATH] [WORDS]\|store [APP]\|update\|settings]`): Home, the chat, the store and the update. Its source is the flake input `strix-app-pc`. That repository is private, and so is the one it takes its core from, so the window is off (`strix.desktop.chat.enable`) and Nix does not look at the input unless a machine turns it on; building it then needs a key that may read both. `strix-app [store [APP]\|update]` opens the store and the update everywhere: in the window, or without it in a terminal (`strix-store`, `strix-update`). |
| `modules/desktop/office.nix`, `packages/office/` | ONLYOFFICE for `.xlsx`, `.pptx` and `.docx`, with the typefaces of the design system, Liberation and a Noto Serif it can read, in its dark look. It asks for its help pages with every file; that is off, so Help inside it is empty. `strix.desktop.office.enable = false` leaves it out. |
| `shell/settings.toml` | The pages and rows of Settings as Search and the search inside Settings find them; each `id` is the `row` of a `SettingsRow` on its page. |
| `shell/menu.toml` | The system menu of Search and every key of the cheat sheet; `strix-search bindings` makes the Hyprland keybindings from it. |
| `lib/themes.nix` | Themes at build time: the checked themes folder, a Plymouth and a GRUB theme per variant, the owl of the distribution in every variant and its icons. |
| `packages/logo/` | The owl and its signs outside of the shell: the picture of `fastfetch`, and the icons. `signs/` holds the drawing of each sign, the owl half turned into a thing (backup, update, files and so on); every one is an icon called `strix-NAME`, and a notification sent with it has the owl turn into that sign. |
| `packages/plymouth-theme/` | Builds the Plymouth theme of one theme variant. |
| `packages/grub-theme/` | Builds the GRUB theme of one theme variant: the first plate of its album, the owl, the word and the motto, the menu in the look of StrixUI. |
| `templates/machine/` | Template for `/etc/nixos` that the installer fills in. |
| `hosts/` | Made-up machines for CI and testing: `reference` (the desktop), `server-reference` (a host of Incus), `container-reference` (a container in it). |
| `iso/default.nix` | The installer ISO, built on the minimal NixOS installer. |
| `iso/live.nix` | The live session of the ISO: a slim Strix desktop, logged in at once, the graphical installer in front. |
| `installer/` | `strix-install` (Rust): the back end of the graphical installer (`--serve`), which knows the computer, and the core that partitions, encrypts and installs from an answers file (`--core --answers FILE`). |
| `installer/gui/` | The window of the graphical installer, built like Fedora's: Quickshell with StrixUI, it only asks. |
| `tests/` | Checks for `nix flake check`, the tests that boot VMs, and in `shots/` the references of the desktop test's screenshots. |
| `flake.nix` | Version, modules, machines, the ISO, checks and a dev shell. |

## On an installed machine

`/etc/nixos` holds `flake.nix`, `flake.lock`, `hardware.nix` with `facter.json`, `machine.nix` and `apps.json`, and once a theme repository is connected `themes.json` and `themes/`. These commands work with it:

| Command | Does |
|---|---|
| `sudo strix-rebuild [switch\|boot\|test\|build]` | Rebuilds from `/etc/nixos`. In a terminal it shows the build as a tree and then what changes against the running system, package by package |
| `sudo strix-update` | Fetches the newest version and every connected theme repository and switches to them, keeps the old version if the build fails. Search "Update Strix" opens the page for it (`strix-app update`) |
| `sudo strix-update --themes [REPO]` | Only the theme repositories, or the one named |
| `strix-generations [list\|diff [N]]`, `sudo strix-generations switch N\|clean` | The versions of the system still installed, what one changed against the one before it, going back to one, tidying up |
| `strix-doctor [--report]` | Looks the system over (services, disk space, updates and caches, whether the report of the hardware still has the graphics cards, a new version that did not start, the backups, the shell, Hyprland's configuration, portal, sound) and says what is wrong; `--report` packs the checks and the logs of this start into one archive to send along with a question |
| `strix-backup [status]`, `sudo strix-backup setup\|run\|restore\|off` | Where the backups go and how the last one went; setting up the place and the key; one backup now; bringing files of a backup back into `~/Restored`; stopping |
| `strix-hardware`, `sudo strix-hardware scan` | The graphics cards in the report of nixos-facter (`facter.json`), which the drivers follow; a new look at the machine after new hardware, then a rebuild for the next start. A `hardware.nix` of `nixos-generate-config`, from an installation before the report, is replaced by the one that reads it |
| `strix-keys list\|get NAME\|set NAME [NOTE]\|delete NAME`, `strix-keys ssh new\|keep\|delete NAME` | Tokens and SSH keys in the keyring (oo7, which opens with the login), behind Settings › Keys: an app asks for a token by its name; the passphrase of an SSH key stays in the keyring and the agent gets the key after the login. A value or a passphrase comes on stdin, never as an argument. The keys of the machine (tokens Nix sends to a host, for a private repository in `/etc/nixos`) are root's, encrypted with systemd-creds, and open in Settings with the password |
| `strix-history list`, `strix-history undo ID` | What was changed in Settings, in words; the newest change of a page undone |
| `, <command>` | Runs a program that is not installed, once (comma); a command that is not there names the package that has it |
| `sudo strix-apps add\|remove <package>`, `strix-apps list` | Installs or removes a package from nixpkgs (kept in `/etc/nixos/apps.json`) and rebuilds. |
| `strix-store`, `strix-store search TEXT`, `strix-store index` | Finds an app in nixpkgs: in a terminal a search field, the packages that fit and their details, and Enter installs or removes the selected one with `strix-apps` (asks for the password). Without a search it lists what `strix-apps` installed. `search` prints the hits as lines, `index` fetches the package list of the channel anew; a service keeps it fresh by itself after an update to another nixpkgs and every week. Search "store" opens the page for it (`strix-app store`) |
| `sudo strix-theme set <theme>`, `strix-theme list` | Switches the theme without a rebuild, see [themes/README.md](themes/README.md). |
| `sudo strix-theme repos add <owner/repo>`, `strix-theme repos list` | Connects a theme repository; `strix-rebuild switch` builds its themes in, every `strix-update` brings new versions |
| `strix-settings [PAGE [ROW]]` | Opens Settings at its first page, at a page, or at a row, which lights up: `network`, `bluetooth`, `phone`, `printers`, `themes`, `display`, `sound`, `hotkeys`, `input`, `apps`, `account`, `keys`, `power`, `time`, `storage`, `backup`, `versions`, `history`, `about`. Inside, typing searches, the arrows walk and Escape goes one step back. |
| `strix-capture region\|window\|screen\|annotate\|text\|record\|colour` | What is on the screen. `region`, `annotate`, `text`, `colour` and `record` freeze every screen and ask there: a click takes a window, a drag a region, Enter the whole screen, Tab changes what it becomes. Screenshots go to `~/Pictures/Screenshots` and the clipboard, one can be drawn on first (Satty), text and QR codes go to the clipboard, recordings with the sound of the PC, the microphone or none to `~/Videos/Recordings`, colours as HEX, RGB, HSL or OKLCH; Print and its modifiers and the dock call it, `draw`, `read`, `copy` and `trash` with a file or `last` work on a picture that is there |
| Super Space | Search: apps, actions, settings and commands in one field |
| Super K | The cheat sheet with every key; change them, or add your own, in Settings › Hotkeys |
| Super V | The clipboard history, with a preview of what is marked. Tab walks through text, links, pictures and colours, Shift Return copies without line breaks, Ctrl P pins, Ctrl O opens a link, Ctrl D draws on a picture, Ctrl T copies the text in it, Ctrl S saves it. Pins outlive the history and lie in `~/.local/state/strix/clipboard`. What a password manager marks is never kept |
| Super G | The theme picker: the albums and their plates; K keeps what is shown, otherwise another plate of the album comes every 10 minutes |
| Super L | Light or dark: the other variant of the theme, kept for every plate after it |
| Super O | The overview: every workspace with its windows; drag a window onto another workspace |
| Escape, in anything the shell opens | One step back (the typed text, an open menu, a question), then closed, and the keys are in the window from before. The key that opened something closes it again, so does a click beside what floats, and what opens takes the place of what was there |
| The arrows, Tab, Return, Delete and Ctrl Z, in a panel | The arrows move through what it lists, Tab goes to the next field or button, Return does what is selected. Delete removes an entry of the clipboard history or a notification. An entry that was removed, or the cleared notifications, can be brought back for seven seconds, with Undo or Ctrl Z |
| Super Drag, Super RightDrag | Move or resize a window with the mouse; Super and the wheel go through the workspaces |

The first login opens the welcome: the network, the picture, the phone, Tailscale and the first keys, each step skippable (Search "Welcome" brings it back; `strix.desktop.welcome = false;` leaves it out). After an update the desktop shows once what it brought (Search "What changed"). The apps of the last session open again after logging in, each on its workspace and a terminal in its folder (Settings › Power). The desktop has quiet sounds in the key of the album (Settings › Sound), one at a time. Logging out, restarting and shutting down ask once more, from the session panel and from Search; the lock screen and the login ask too. On a laptop whose firmware has one, Settings › Power switches the charge limit of the battery. Search "Frame times" shows how long each frame of the shell takes, to find what stutters; on a desktop the processor is shared out by `scx_lavd` (`strix.hardware.scheduler`).

The installer has nixos-facter look at the machine, and the drivers follow from its report. A card of NVIDIA's from the RTX 20 on gets the newest driver with the open kernel modules, an older one the 580 series; on a laptop the processor's graphics draw the desktop and `nvidia-offload <program>` runs a program on the NVIDIA card. The fingerprint reader and the IPU6 cameras of Intel laptops stay off until they work without trouble (`modules/hardware/detect.nix` says how to turn them on).

SSH is on: `ssh <user>@<address>` with a key the machine knows (`~/.ssh/authorized_keys`). The password works only over Tailscale, from a machine in your tailnet; `ssh-copy-id <user>@<tailscale address>` puts a key there once. Root cannot log in. To turn SSH off, add `services.openssh.enable = false;` to `machine.nix` and rebuild; `services.openssh.settings.PasswordAuthentication = true;` allows the password from every network again.

## Planned

- Nothing open right now; see the plan.

## Building the ISO

Needs Nix with flakes on Linux (NixOS-WSL works) and about 20 GB of free disk.

```sh
nix build .#iso-dev -L    # faster compression, for testing
nix build .#iso -L        # release compression
ls -lh result/iso/
```

Machines installed from `iso` and from `iso-dev` both follow `main` and get every commit with `strix-update`. A machine can follow a Git server of its own instead of GitHub: in its `/etc/nixos/flake.nix` the input `strix` becomes `git+ssh://<user>@<host>/<owner>/StrixOS.git?ref=main`, root needs a key that may read the repository, and `strix.update.mirror = "github:liviosysctl/StrixOS";` in `machine.nix` names the copy on GitHub that `strix-update` falls back on when the server cannot be reached. CI builds an `iso-dev` on every push to `main` (Actions, the run, "Artifacts").

The ISO starts into a slim Strix desktop with the installer's window in front. Closing the window only hides it: the card in the middle of the desktop, or Search ("Install"), opens it again.

The ISO boots on UEFI with Secure Boot off: nothing on it or on the installed system is signed, so switch Secure Boot off in the firmware first. Write it to a USB stick as a raw image (`dd`), not by copying files onto a FAT32 stick.

Commit and push before building a release ISO. Only an ISO from a clean tree with a `flake.lock` pins the installed system to its own commit; from a dirty tree the installer locks during the install and needs the network for it.

## Installing

Boot the ISO: the installer's window opens by itself. Language and keyboard, the network (Wi-Fi right there if there is no cable), time zone, disk, encryption, hibernation and Clean Root, you and the computer, a summary; it only starts after you tick what will be erased. The window shows each step.

Strix takes the whole disk, or one partition or free space on it, next to Windows: shrink C: in Windows first (Disk Management), leave the space free or make it a D:, then pick that in the installer. Only the chosen partition is deleted; Strix makes its own ESP and system partition there, and Windows keeps its own ESP. Windows itself, its ESP, recovery and reserved partitions, BitLocker volumes and anything in use show in the list but cannot be picked. GRUB finds Windows and shows its menu for a few seconds at every start.

The window speaks German, French, Italian and English. Underneath it runs `strix-install --core`, which installs from an answers file without asking; the log ends up in `/var/log/strix-install.log` on the installed system.

Without a screen, over SSH (set a password with `passwd`, find the address with `ip -4 addr`, connect with `ssh nixos@<address>`), the core runs on its own. The answers are the window's, the password goes into `/run/strix-install/user.pass` and, with encryption, the passphrase into `/tmp/strix-luks.key`:

```sh
sudo strix-install --facts                  # the disks with their partitions, memory
sudo strix-install --core --answers answers.json
```

```json
{
  "hostName": "laptop", "timeZone": "Europe/Zurich", "locale": "de_CH.UTF-8", "keyboard": "ch",
  "user": { "name": "livio", "fullName": "Livio" },
  "disk": "/dev/disk/by-id/nvme-...", "encrypt": true, "hibernation": false, "cleanRoot": true
}
```

Without `space` the whole disk is used, without `cleanRoot` the machine has no Clean Root. Next to Windows, `"space": { "start": ..., "end": ... }` names a partition or free space by its first and last sector, as `--facts` lists them under the disk's `spaces`.

### Clean Root

With Clean Root, `/` starts empty at every boot. The root of the last boot is kept aside in `@old-roots` for 30 days (`strix.impermanence.keepDays`), and only what `modules/storage/impermanence.nix` lists comes back, bind-mounted from `/persist`: the configuration in `/etc/nixos`, Wi-Fi and Bluetooth, the state of systemd and of Strix, the SSH host keys, the time zone. `/home`, `/nix`, `/var/log` and the swap are subvolumes of their own and are never touched. More paths go into `strix.impermanence.directories` and `files` in `machine.nix`; `strix-persist lost` lists what the next boot would take.

The password is read from `/persist/secrets` at every boot, users are fixed by the configuration. `passwd` works as before: a path unit copies the new hash there.

A machine that already runs Strix switches like this (the device is the one `/` is mounted from, `/dev/mapper/cryptsystem` with encryption):

```sh
dev=$(findmnt -no SOURCE / | sed 's/\[.*//')
sudo mount -o subvolid=5 "$dev" /mnt && sudo btrfs subvolume create /mnt/@persist && sudo umount /mnt
sudo mkdir -p /persist && sudo mount -o subvol=@persist "$dev" /persist
# in /etc/nixos/machine.nix: strix.impermanence.enable = true;
sudo strix-rebuild boot
sudo /nix/var/nix/profiles/system/sw/bin/strix-persist keep-all \
  --list /nix/var/nix/profiles/system/etc/strix/persist.list
reboot
```

`keep-all` copies everything that is kept into `/persist` as it is now, the password too; the installer does the same before the first boot.

## Development

```sh
nix develop
```

The dev shell activates the commit hook and has the Rust tools for the crates and `dev`, the commands for working on the distribution (`dev help`). Commit and release rules are in [CONTRIBUTING.md](CONTRIBUTING.md).

After a change to the look, `dev shots accept result tests/shots/desktop NAME...` makes the screenshots of the last desktop test the new references ([tests/shots/README.md](tests/shots/README.md)).

```sh
nix flake check                                       # fast checks, also run by CI on every push
(cd packages/theme-engine && cargo test && cargo clippy --all-targets -- -D warnings)
(cd packages/persist && cargo test && cargo clippy --all-targets -- -D warnings)
nix build .#tests.theme -L                            # the theme engine in a VM, needs KVM
nix build .#tests.desktop -L                          # the desktop in a VM, its screenshots against tests/shots, needs KVM
nix build .#tests.install -L                          # install on an empty disk and boot it, needs KVM
nix build .#tests.install-clean-root -L               # the same with Clean Root, and a reboot that forgets, needs KVM
nix build .#tests.server -L                           # a server: networkd, SSH with keys only, the terminal, rollback, needs KVM
nix build .#tests.incus -L                            # a host of Incus with a container of the distribution, needs KVM
```

### Releasing

Same flow as the other repositories (CONTRIBUTING.md): bump the version in `flake.nix`, commit `chore(release): vX.Y.Z`, push an annotated tag. The release workflow then creates the release with the notes, builds and signs the ISO and attaches it with `SHA256SUMS`. The ISO stays below 2 GiB, the most GitHub takes per file, because it does not carry the installed system: the installer downloads it. Should it ever grow past that, the workflow attaches it in parts; join them with `cat strix-*.iso.part* > strix.iso` and check with `sha256sum -c SHA256SUMS`.

Before tagging, try the packaging without a release: Actions, "Release", "Run workflow". The files land in the run as an artifact.

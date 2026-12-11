# Themes

The themes of Strix are the eight Roman gods and the two owls of the design system [StrixUI](https://github.com/liviosysctl/StrixUI). They come in as the flake input `strixui` (`design-system/themes/<id>/theme.toml`), so a new version of StrixUI reaches every machine with the weekly update. The theme engine (`packages/theme-engine`) reads them, checks them while the system is built, and applies the chosen one at runtime. More themes come from theme repositories, see below.

`default.nix` names the theme a new installation starts with: `saturnus`. The installer on the ISO and the boot splash use it too.

| Theme | Variant | Look |
|---|---|---|
| `saturnus` | `dark`, `light` | Strix red. Saturn, lord of time and of the night hours; the default |
| `janus` | `dark`, `light` | Patina, the green of old bronze doors and keys |
| `apollo` | `dark`, `light` | Antique gold, worn brass |
| `mars` | `dark`, `light` | Rust, iron and burnt sienna |
| `vulcanus` | `dark`, `light` | Olive, the patina on old bronze from the forge |
| `neptunus` | `dark`, `light` | Deep water, slate and ink blue |
| `pluto` | `dark`, `light` | Heather, faded plum |
| `bacchus` | `dark`, `light` | Claret, old wine |
| `bubo` | `dark`, `light` | Amber, the eyes of the great horned owl; it flies in dots across the desktop |
| `nebulosa` | `dark`, `light` | Lemon, the eyes of the great grey owl; it turns its head to you in dots |

`strix-theme list` shows each with its name and description. Every god has two variants: `dark`, the plate almost black with a glow around the ring on the head of the god, and `light`, the same colours on dark grey grounds with the plate lit from the middle (`strix-theme set janus:light`). The owls have no still plate on the desktop: there the owl moves, drawn in dots on the graphics card (`DotOwl` of StrixUI, `shell/qml/Background.qml`); the picker, the lock screen and the boot menu show a still of it. Bubo flies on and on; Nebulosa turns its head to the pointer while it moves and looks away when it rests. To change a god theme, change it in StrixUI (`src/design/gods.json`, then `cargo strixui build`).

## The guest theme of Desktop 0

Aperture is no theme of the catalog: it is in no picker and no cycle, and it cannot be `set`. The session shows it as its guest while Desktop 0 is in front, the desktop left of the first one that is kept for the assistant (`shell/qml/Desks.qml`), and goes back to the god when another desktop comes to the front; the clock of the gods stands still meanwhile. It is the theme of the design system of that desktop, [strix-aperture](https://github.com/liviosysctl/strix-aperture), and comes in as the flake input `strix-aperture` (`design-system/themes/aperture/`), like the gods from StrixUI: a wall of pale panels, a blue and an orange, light only. It brings a layout of its own (`layout.toml`): the bar lifts away and comes back as a rail of single pieces at the left, and Search opens beside it. The same input brings the QML module the shell draws that desktop with (`import Aperture`) and its typeface, Archivo. The session takes the theme from `GUEST_THEME` (`modules/desktop/theme-session.nix`).

## Switching

```sh
strix-theme list                 # themes and variants, the current one marked with *
strix-theme current              # e.g. janus:dark
strix-theme show janus:dark      # all colors of a variant as JSON
sudo strix-theme set janus       # the default variant of janus
sudo strix-theme set janus:dark
strix-theme status               # whether every part shows the current theme
```

The command carries the distro's id (`strix-theme`). Tab completes the commands and, after `set` and `show`, every theme and variant, also behind `sudo`. bash does it out of the box, zsh and fish once they are enabled (`programs.zsh.enable`, `programs.fish.enable`). `strix-theme list --names` prints the same list for scripts.

The desktop session shows its own theme on top of the machine's: every 10 minutes another god, unless the theme is kept in the theme picker (Super G, then K). Super L, or the switch in the picker, changes between the dark and the light variant; the choice stays for every god after it and for the next login. That change stays in the session (`$XDG_RUNTIME_DIR/strix/theme`) and never touches the stored choice, the EFI variable or the boot splash. A theme chosen in the picker is the machine's choice, as `set`; polkit lets the active local session do that without a password. `strix-theme session call state` shows the session's side.

`set` works at once, without a rebuild:

| Part | When |
|---|---|
| `/run/strix/theme/tokens.json` for programs that read the colors directly (Quickshell) | right away |
| Palette of the virtual consoles | right away |
| Plymouth splash at shutdown and reboot | right away |
| Plymouth splash at boot | from the next boot |

The choice is stored in `/var/lib/strix/theme/selection`. At every boot the `strix-theme` service applies it again. If the stored theme no longer exists, the default is used and `status` says so.

The boot splash runs in the initrd, before the root file system is there. `set` therefore also writes the theme into an EFI variable (`Theme-595702b9-5e56-4cc8-9b1a-d145cfd71953`), and a unit in the initrd reads it before Plymouth starts. The initrd holds the splash of every variant. Nothing in the initrd can fail the boot: on any problem the default splash stays.

## The format

```toml
format = 1                      # the format this file is written in
name = "Janus"                  # shown to people, at most 40 characters
description = "Patina, the green of old bronze doors and keys."
default-variant = "dark"        # used for "janus" without a variant

[variants.dark]
name = "Dark"
appearance = "dark"             # "light" or "dark"

[variants.dark.colors]
background = "#070c09"
# ... the ten required colors, then any extra colors

[variants.dark.terminal]
background = "#070c09"
# ... foreground, cursor, selection and the 16 terminal colors
```

Ids of themes and variants: lowercase letters, digits and single hyphens, starting with a letter, at most 32 characters. Colors are `#rrggbb`, extra colors may also be `#rrggbbaa`. Short forms like `#fff` are not accepted, so every value is exact. Unknown keys are errors, so a typo does not go unnoticed.

### Required colors

| Name | Use | Rule |
|---|---|---|
| `background` | Desktop, behind everything; the boot splash | |
| `surface` | Cards, bars, windows, dialogs | |
| `border` | Lines and frames on `surface` | |
| `text` | Text on `background` and `surface`; the wordmark of the splash | 4.5:1 on both |
| `text-muted` | Secondary text | 4.5:1 on `surface` |
| `accent` | The one highlight: main action, running progress, the installer's color | |
| `on-accent` | Text on `accent` | 4.5:1 on `accent` |
| `focus` | Focus rings | 3:1 on `background` and `surface` |
| `error` | Error text | 4.5:1 on `surface` |
| `warning` | Warnings, as a fill | |

The contrast rules follow WCAG 2.x: 4.5:1 for text, 3:1 for parts of the interface. `appearance` must match the colors: a dark variant has text lighter than its background.

Every other key under `colors` is an extra color. Extra colors are passed on unchanged in `tokens.json`. The gods use them to carry every token of StrixUI under its own name (`accent-soft`, `border-active`, ...).

### Terminal colors

`background`, `foreground`, `cursor`, `selection` and the 16 ANSI colors `black`, `red`, `green`, `yellow`, `blue`, `magenta`, `cyan`, `white` and their `bright-` forms. `foreground` needs 4.5:1 on `background`.

The virtual consoles take the 16 colors, with two changes: color 0 becomes `background` and color 7 becomes `foreground`, because the console draws its text in color 7 on color 0.

## What follows the theme

| Part | Reads | Where |
|---|---|---|
| Quickshell and other programs | `tokens.json`: every color, the terminal colors, `appearance`, the theme folder | at runtime |
| Virtual consoles | the 16 terminal colors | at runtime |
| Plymouth | `background`, `text`, `accent`; one Plymouth theme per variant | built per variant, picked at boot |
| Console installer on the ISO | `accent`, `text-muted`, terminal colors | built from the default theme |

## Theme repositories

Anyone can make themes for Strix: a theme repository is a Git repository with a fixed layout (layout 1). Start from [strix-theme-template](https://github.com/liviosysctl/strix-theme-template); [strix-theme-lucifer](https://github.com/liviosysctl/strix-theme-lucifer) is the first one.

```
strix-themes.toml          # layout = 1, name, description, author
themes/<id>/theme.toml     # this format, as much of it as the theme wants
themes/<id>/wallpaper.jpg  # optional: JPEG, 2560 by 1440, at most 4 MiB
themes/<id>/wallpaper.toml # with the picture: caption, credit, licence ("public domain" or "CC0")
themes/<id>/layout.toml    # optional: where the shell puts its parts, see below
```

A theme may arrange the shell its own way with a `layout.toml`: `bar = "left"` stands the bar on end as a rail down the left side (`"top"` is the default), `shape = "cut"` takes the rounding from the windows (`"round"`), `search = "side"` opens Search beside the rail (`"middle"`). It is data like the colours, never code: every other key or value fails `repos check`. The arrangements are provisional, made for the guest theme of Desktop 0, and the design system will name them for good.

A theme from a repository may leave out anything below `format`, `name`, `description`, `default-variant` and its variant ids: every color, the terminal, a variant's name and appearance, and the picture. What it leaves out is the default theme's (Saturnus): `strix-theme complete` fills it in while the system is built, so the bar, the terminal and every other part always have a value. The checks run on the finished theme. The smallest theme is `[variants.dark.colors]` with `accent = "#984742"`.

```sh
sudo strix-theme repos add someone/strix-theme-x   # owner/repo means GitHub; else an https:// address
sudo strix-rebuild switch                          # builds its themes in
strix-theme repos list                             # address, commit, themes, last problem
sudo strix-update --themes                         # fetch them all now and switch
sudo strix-update --themes Lucifer                 # only one, by name or address
sudo strix-theme repos remove Lucifer && sudo strix-rebuild switch
sudo strix-theme repos cycle Lucifer on            # let its themes into the change of gods
strix-theme repos check ./my-checkout              # for theme authors: the same rules on a checkout
```

`repos add` and `repos update` fetch the newest commit of the default branch (HTTPS only, one commit, no submodules, no LFS, at most 50 MiB) and check it: the layout, at most the three files per theme and nothing else, the wallpaper and its licence if there is one, this format with the default theme filled in, and that no id is a god's or another repository's. Only a commit that passes is taken. Its themes are copied into `/etc/nixos/themes/<id>/` and the commit is written into `/etc/nixos/themes.json`. A repository whose newest commit fails keeps the one it has, and `repos list` says why.

`strix-update` does this for every repository before it fetches the new release, and rebuilds when either changed. A theme repository never stops an update. The rebuild reads only the copies in `/etc/nixos`, so it needs no network for them, and a repository that disappears from the net keeps its themes. `lib.mkSystem` finds `themes.json` beside `apps.json`, so machines installed before it existed need no change.

Connecting, updating and removing is for administrators (Settings › Themes shows the buttons only to them). Connected themes appear in `strix-theme list` after the gods and switch like them; they stay out of the change of gods every 10 minutes until it is turned on for their repository. Their wallpaper travels in `tokens.json` as the theme folder (`dir`), the QML module of StrixUI shows it.

## Adding a theme without a repository

1. Make a folder `<id>/` with a `theme.toml`. Copy a god's `theme.toml` from StrixUI as a start.
2. Check it: `strix-theme check <folder with the theme folder>`.
3. Add it in `machine.nix`:

   ```nix
   strix.theme.extraThemes.my-theme = ./my-theme;   # a folder next to machine.nix
   strix.theme.default = "my-theme";                # optional: start with it
   ```

   Then `sudo strix-rebuild switch` and `sudo strix-theme set my-theme`.

## Not in format 1 yet

Fonts, radii, spacing and motion. They are the same for every theme and live in the design system (`packages/ui`). Wallpapers are not in `theme.toml` either: the gods' are in StrixUI, a theme repository's sit next to its `theme.toml`. New optional keys keep `format = 1`; a change that breaks existing themes raises the number, and the engine refuses formats it does not know.

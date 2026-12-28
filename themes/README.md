# Themes

A theme of Strix is an album of the design system [StrixUI](https://github.com/liviosysctl/StrixUI): a set of pictures, called plates, with their colours. The albums come in as the flake input `strixui` (`design-system/themes/<id>/theme.toml` and `design-system/albums.json`), so a new version of StrixUI reaches every machine with the weekly update. The theme engine (`packages/theme-engine`) reads them, checks them while the system is built, and applies the chosen one at runtime. More themes come from theme repositories, see below.

`default.nix` names the theme a new installation starts with: `nocturne`. The installer on the ISO, the boot menu and the boot splash use it too.

An album has two colours, `accent` and `second`, and each of its plates may have its own two: a sunset is not a moonlit river. Everything else is computed from them (hover, pressed, soft, the text on it, focus, cursor, selection, the terminal, charts, code) and checked for contrast, so the whole desktop takes the colours of the picture it shows. Text stays the colour of text. The red for what is wrong, dangerous or recorded is the same in every album.

Every album has two variants: `dark`, and `light`, the same colours on dark grey grounds (`strix-theme set nocturne:light`). `strix-theme list` shows each album with its name and description. To change one, change it in StrixUI (`src/design/albums.json`, then `cargo strixui build`).

**A theme that is gone means the default.** A machine whose configuration names a theme there is no more gets the default album, light or dark as it was written, and the build says so in one warning. The same goes for a choice stored in `/var/lib/strix/theme/selection` and for the one a session remembers. Only a name that cannot be read (`My Theme!`) or a variant that never existed is an error. `strix-theme set` refuses a name it does not know, because there someone reads the answer.

| Album | Pictures |
|---|---|
| `nocturne` | Nocturne: dusk and weather in etching, lithotint and mezzotint; the default |
| `alps` | Alpenglow: mountains in the last and the first light |
| `tides` | Tides: the sea in paint and print, from a flat calm to a storm |
| `sky` | Firmament: auroras, comets and eclipses, drawn at the telescope |

A new album in StrixUI is a theme here without a change: the picker, Settings, the boot splash, the pointer, the sounds and Search take the albums from `design-system/albums.json`.

## Switching

```sh
strix-theme list                 # themes and variants, the current one marked with *
strix-theme current              # e.g. nocturne:dark
strix-theme show nocturne:dark      # all colors of a variant as JSON
sudo strix-theme set nocturne    # the default variant of nocturne
sudo strix-theme set nocturne:light
strix-theme status               # whether every part shows the current theme
```

The command carries the distro's id (`strix-theme`). Tab completes the commands and, after `set` and `show`, every theme and variant, also behind `sudo`. bash does it out of the box, zsh and fish once they are enabled (`programs.zsh.enable`, `programs.fish.enable`). `strix-theme list --names` prints the same list for scripts.

The desktop session shows its own plate on top of the machine's choice: every 10 minutes another one of its album, unless it is kept in the theme picker (Super G, then K). The session takes up the plate it last showed at the next login, unless the machine's theme was chosen anew since. Super L, or the switch in the picker, changes between the dark and the light variant; the choice stays for every plate after it and for the next login. That change stays in the session (`$XDG_RUNTIME_DIR/strix/theme`) and never touches the stored choice, the EFI variable or the boot splash. An album chosen in the picker is the machine's choice, as `set`; polkit lets the active local session do that without a password. `strix-theme session call state` shows the session's side.

A change of plate writes only the files that became different and tells only the programs that read them. The shell turns its colours over in about a second; open terminals, btop, GTK and Qt apps, the editor and the browser follow without a restart. Hyprland is reloaded only when the album or the variant changes, because the plates of an album share its frame.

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
name = "Harbour"                # shown to people, at most 40 characters
description = "Ships at anchor, in blue and brass."
default-variant = "dark"        # used for "harbour" without a variant

[variants.dark]
name = "Dark"
appearance = "dark"             # "light" or "dark"

[variants.dark.colors]
background = "#070c09"
# ... the ten required colors, then any extra colors

[variants.dark.terminal]
background = "#070c09"
# ... foreground, cursor, selection and the 16 terminal colors

[plates.lighthouse.dark.colors]  # optional: what one plate has in other colors than its album
accent = "#d98854"
```

A plate says only what differs from the album; the rest is the album's. Its colors go through the same checks. A theme without `plates` looks the same with every picture.

Ids of themes and variants: lowercase letters, digits and single hyphens, starting with a letter, at most 32 characters. Colors are `#rrggbb`, extra colors may also be `#rrggbbaa`. Short forms like `#fff` are not accepted, so every value is exact. Unknown keys are errors, so a typo does not go unnoticed.

### Required colors

| Name | Use | Rule |
|---|---|---|
| `background` | Desktop, behind everything; the boot splash | |
| `surface` | Cards, bars, windows, dialogs | |
| `border` | Lines and frames on `surface` | |
| `text` | Text on `background` and `surface`; the owl and the word of the splash | 4.5:1 on both |
| `text-muted` | Secondary text | 4.5:1 on `surface` |
| `accent` | The one highlight: main action, running progress, the installer's color | |
| `on-accent` | Text on `accent` | 4.5:1 on `accent` |
| `focus` | Focus rings | 3:1 on `background` and `surface` |
| `error` | Error text | 4.5:1 on `surface` |
| `warning` | Warnings, as a fill | |

The contrast rules follow WCAG 2.x: 4.5:1 for text, 3:1 for parts of the interface. `appearance` must match the colors: a dark variant has text lighter than its background.

Every other key under `colors` is an extra color. Extra colors are passed on unchanged in `tokens.json`. The albums use them to carry every token of StrixUI under its own name (`accent-soft`, `border-active`, ...).

### Terminal colors

`background`, `foreground`, `cursor`, `selection` and the 16 ANSI colors `black`, `red`, `green`, `yellow`, `blue`, `magenta`, `cyan`, `white` and their `bright-` forms. `foreground` needs 4.5:1 on `background`.

In the terminal a color is a role, so the engine takes some of the 16 from the colors above and leaves the rest as the theme has them (`packages/theme-engine/src/terminal.rs`):

| Number | Role | From |
|---|---|---|
| 1 | wrong | `alert-text`, as far towards `alert` as it can be read, else `error` |
| 2, 3 | well done, look here | `green`, `yellow` |
| 4 | the partner of the accent: branches, switches, links | `second-text`, else `info`, else `blue` |
| 5 | the color of the picture: commands, folders, what is chosen | `accent-text`, else `accent` |
| 8 | what may be overlooked | `text-faint`, else `text-muted` |
| 22, 28, 52, 124 | the ground of what a diff adds and takes away, quiet and strong | mixed from the ground with 2 and 1 |
| 232 to 255 | a ramp from the ground to the text; 236 is the ground of a chosen row | mixed |

The cursor is the light of the theme (`light-moon`) with a little of the accent; the light in the corner of the window has the same color.

The virtual consoles take the 16 colors, with two changes: color 0 becomes `background` and color 7 becomes `foreground`, because the console draws its text in color 7 on color 0.

## What follows the theme

| Part | Reads | Where |
|---|---|---|
| Quickshell and other programs | `tokens.json`: every color, the terminal colors, `appearance`, the theme folder | at runtime |
| Ghostty, open windows too, and everything in it: the prompt, the completion, `ls`, `cat`, `git`, `less`, `man`, `fzf` | the terminal colors by their number, the cursor, the selection, the tabs, the light | at runtime |
| Virtual consoles | the 16 terminal colors | at runtime |
| Folders in other apps | the colour of Papirus nearest to the `accent` | at runtime, per plate |
| Pointer, sounds of the desktop | the album: a pointer in its colours, a key for its sounds | built per album |
| Boot menu, login | the first plate of the default theme | built |
| Plymouth | `background`, `text`, `accent`; one Plymouth theme per variant | built per variant, picked at boot |
| Console installer on the ISO | `accent`, `text-muted`, terminal colors | built from the default theme |

## Theme repositories

Anyone can make themes for Strix: a theme repository is a Git repository with a fixed layout (layout 1):

```
strix-themes.toml          # layout = 1, name, description, author
themes/<id>/theme.toml     # this format, as much of it as the theme wants
themes/<id>/wallpaper.jpg  # optional: JPEG, 2560 by 1440, at most 4 MiB
themes/<id>/wallpaper.toml # with the picture: caption, credit, licence ("public domain" or "CC0")
```

A theme from a repository may leave out anything below `format`, `name`, `description`, `default-variant` and its variant ids: every color, the terminal, a variant's name and appearance, and the picture. What it leaves out is the default theme's (Nocturne): `strix-theme complete` fills it in while the system is built, so the bar, the terminal and every other part always have a value. The checks run on the finished theme. The smallest theme is `[variants.dark.colors]` with `accent = "#984742"`.

```sh
sudo strix-theme repos add someone/strix-theme-x   # owner/repo means GitHub; else an https:// address
sudo strix-rebuild switch                          # builds its themes in
strix-theme repos list                             # address, commit, themes, last problem
sudo strix-update --themes                         # fetch them all now and switch
sudo strix-update --themes Lucifer                 # only one, by name or address
sudo strix-theme repos remove Lucifer && sudo strix-rebuild switch
sudo strix-theme repos cycle Lucifer on            # let its themes change among themselves
strix-theme repos check ./my-checkout              # for theme authors: the same rules on a checkout
```

`repos add` and `repos update` fetch the newest commit of the default branch (HTTPS only, one commit, no submodules, no LFS, at most 50 MiB) and check it: the layout, at most the three files per theme and nothing else, the wallpaper and its licence if there is one, this format with the default theme filled in, and that no id is an album's or another repository's. Only a commit that passes is taken. Its themes are copied into `/etc/nixos/themes/<id>/` and the commit is written into `/etc/nixos/themes.json`. A repository whose newest commit fails keeps the one it has, and `repos list` says why.

`strix-update` does this for every repository before it fetches the new release, and rebuilds when either changed. A theme repository never stops an update. The rebuild reads only the copies in `/etc/nixos`, so it needs no network for them, and a repository that disappears from the net keeps its themes. `lib.mkSystem` finds `themes.json` beside `apps.json`, so machines installed before it existed need no change.

Connecting, updating and removing is for administrators (Settings › Themes shows the buttons only to them). Connected themes appear in `strix-theme list` after the albums and switch like them; the picker shows them together, as one more album. A theme from a repository stays until another one is chosen; with `repos cycle` on, the themes of the repositories that have it on change among themselves every 10 minutes. Their wallpaper travels in `tokens.json` as the theme folder (`dir`), the QML module of StrixUI shows it.

## Adding a theme without a repository

1. Make a folder `<id>/` with a `theme.toml`. Copy the `theme.toml` of an album from StrixUI as a start.
2. Check it: `strix-theme check <folder with the theme folder>`.
3. Add it in `machine.nix`:

   ```nix
   strix.theme.extraThemes.my-theme = ./my-theme;   # a folder next to machine.nix
   strix.theme.default = "my-theme";                # optional: start with it
   ```

   Then `sudo strix-rebuild switch` and `sudo strix-theme set my-theme`.

## Not in format 1 yet

Fonts, radii, spacing and motion. They are the same for every theme and live in the design system (`packages/ui`). Wallpapers are not in `theme.toml` either: those of the albums are in StrixUI, a theme repository's sit next to its `theme.toml`. New optional keys keep `format = 1`; a change that breaks existing themes raises the number, and the engine refuses formats it does not know.

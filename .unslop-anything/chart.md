# Chart

Stack: QML on Qt 6 and Quickshell, with the design system StrixUI (`import Strix`, a flake input)
Platforms: a Linux desktop, 1366x768 to 2560x1440 at 100 % to 200 %, by keyboard and by pointer. No phone, no web
Visits: off (what was found and fixed stands in the commits)

## Top tasks
1. Find and start something: Search (Super Space), the dock, the overview
2. See how things are and change one: the bar and its panels, Settings
3. Go through the day and the homelab: the Strix app

## Users and context
One person, all day, on two large screens, who knows every key. The desktop is behind the work: it
says what is so and gets out of the way.

## Direction
- Product: a desktop of its own that looks like one hand made it, from the boot menu to the last panel.
- Use: hundreds of short looks a day. Dense, still, readable from an arm's length.
- Character: engraved, quiet, exact.
- The bright spot: the print on the desktop, and the one large serif figure of a view.
- Signature: smoked glass over a print of an old master, with hair lines like those of the engraving.

## Brand
- Color: one accent, that of the plate or the god on the desktop (`Theme.accent`). It marks what is chosen, the one main button of a view, and what waits for the person. Status has its own colours and always a word.
- Type: Hanken Grotesk for the interface, Cormorant Garamond for figures and names, IBM Plex Mono for what is typed. The styles of `Label`, no sizes of its own.
- Keep: the prints, the glass, the serif, the owl.
- Style: none. StrixUI is the system.

## Rules
- One plate per window or panel. Inside it space and hair lines set things apart, and rows are a list.
- A second, grey line only where it says something the first does not. A state stands at the right, where the control stands.
- Two facts get two places. No middle dots.
- Fields are as wide as what goes into them. Numbers stand under each other.
- Every view has its empty, loading, failed and offline state, in a plain sentence that says what to do.
- Everything can be reached and pressed by keyboard, with the focus to be seen. Motion takes 140 ms and answers something.
- English, sentence case, plain words. A button says what happens ("Delete them", not "Confirm").

`tests/look.js` checks what a program can see of this (`nix build .#checks.x86_64-linux.look`). What stood when it came is in `tests/look-baseline.txt`, which may only get shorter. An exception stands beside its line: `// look: gradient because the end of a list fades where it goes on`.

## Accepted
- glass-everywhere: smoked glass is the material of every plate. It is one plate deep, dark enough to read on, and the print behind it is the point of the desktop. (Livio, the brand)
- default-font, a serif beside the sans: Cormorant carries figures, names and the title of a view, nothing else. (Livio, the brand)
- Prints under content: the desktop, the lock screen, the greeter and the pictures of the themes show an old print. Everywhere else a print is out of place. (Livio, the brand)
- The light on the upper edge of a plate, its grain and its shadow: StrixUI draws them in `Surface`. No file here adds light of its own.
- status-dot in the bar: the marks of the workspaces are the control itself, not a decoration.
- Two plates over each other where one is a thing that is picked up: a widget on its shelf, the preview of a window.
- `fixed-text-size`: the desktop is scaled as a whole (Settings, Display), so text has fixed steps.

## Off limits
- Aperture (`Ap*.qml`, `Aperture.qml`, `Staff*.qml`, `GladosCursor.qml`, `mount/`, `eye/`): the look of the investment slides of Portal 2, on purpose. Nothing of it is used outside, and nothing here is applied to it.
- StrixUI: changed in its own repository. A part that has to differ gets a sibling in `shell/qml`.

# Chart

Stack: QML on Qt 6 and Quickshell, with the design system StrixUI (`import Strix`, a flake input)
Platforms: a Linux desktop, 1366x768 to 2560x1440 at 100 % to 200 %, by keyboard and by pointer. No phone, no web
Visits: off (what was found and fixed stands in the commits)

## Top tasks
1. Find and start something: Search (Super Space), the dock, the overview
2. See how things are and change one: the bar and its panels, Settings
3. Install an app and update the system: the window Strix, or a terminal

## Users and context
One person, all day, on two large screens, who knows every key. The desktop is behind the work: it
says what is so and gets out of the way.

## Direction
- Product: a desktop of its own that looks like one hand made it, from the boot menu to the last panel.
- Use: hundreds of short looks a day. Dense, still, readable from an arm's length.
- Character: engraved, quiet, soft at the corners.
- The bright spot: the print on the desktop in the light of the hour, and the one large figure of a view.
- Signature: one light for everything. The sun and the moon stand in the sky of the print where they stand outside, and every plate catches their light on the edge that looks at them.

## Brand
- Color: one accent, that of the picture on the desktop (`Theme.accent`). It marks what is wrong or waits for the person. What is chosen or on lies in the light (`Theme.light`, `Lit`). Status has its own colours and always a word.
- Type: Barlow for the interface, Big Shoulders for figures and names, IBM Plex Mono for what is typed in the shell, JetBrains Mono in the terminal. The styles of `Label`, no sizes of its own.
- Keep: the prints, the light, the tall letters, the owl.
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
- One dark sheet: the frame, the bar and the panels that hang from it are one piece in one colour. The frame goes all around the picture, round in its corners, with the bar as its upper side (`Frame`); what comes out of it and what hangs from it is one with it (`EdgeForm`). (Livio, the brand)
- default-font, a condensed face beside the sans: Big Shoulders carries figures, names and the title of a view, nothing else. (Livio, the brand)
- Prints under content: the desktop, the lock screen, the greeter and the pictures of the themes show an old print. Everywhere else a print is out of place. (Livio, the brand)
- The light on the edge of a plate, the dots in it and its shadow: StrixUI draws them in `Surface` and `Lit`. A file here gives its rows and wells that same light, never one of its own.
- The sky at the head of Settings and of the Strix app: the print of the desktop, running out into the ground of the window. (Livio, the brand)
- status-dot in the bar: the marks of the workspaces are the control itself, not a decoration.
- Two plates over each other where one is a thing that is picked up: a widget on its shelf, the preview of a window.
- `fixed-text-size`: the desktop is scaled as a whole (Settings, Display), so text has fixed steps.

## Off limits
- StrixUI: changed in its own repository. A part that has to differ gets a sibling in `shell/qml`.

# Screenshots of the tests

The desktop test (`nix build .#tests.desktop -L`) takes a screenshot at every step and at its
end compares each one with the picture of the same name in `desktop/`. A shot that looks
different fails the test, and the result holds `<name>-diff.png` with the differences in red
over the reference. A shot without a reference is only listed, so a new step never fails.

Make shots of a run the references, once they look as they should:

```sh
nix build .#tests.desktop -L
dev shots accept result tests/shots/desktop NAME...
```

None has one now. `search`, `cheatsheet` and `settings-hotkeys` change with every new key or word in
`shell/menu.toml`. For `settings-themes` one was tried and taken out again: a new row broke it, and
the words of one row came out a little different from one opening of the page to the next. What is
open and which row is in sight, the test asks the shell itself.

`desktop/masks.txt` lists the parts left out because they change from run to run, like the
clock in the bar. The lock screen shows another god at every lock, and the desktop its clock:
those shots are better left without a reference.

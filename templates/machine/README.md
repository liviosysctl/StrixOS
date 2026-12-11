# Template for /etc/nixos

The installer copies these files to `/etc/nixos`. Placeholders:

- `@distroId@` and `@distroUrl@` are filled in by the build (`packages.machine-template`), so the name only lives in `branding.nix` and the update source only in `flake.nix`.
- The installer fills in every other `@...@` with the answers.

`facter.json` and `flake.lock` are not here: nixos-facter writes the first on the machine, the ISO build the second. Should nixos-facter fail, the installer writes a `hardware.nix` of `nixos-generate-config` in place of this one, without the report.

# Checks of Clean Root (modules/storage/impermanence.nix) that only evaluate.
# Run with: nix flake check
{ self, pkgs }:

let
  inherit (pkgs) lib;
  branding = import ../branding.nix;
  inherit (branding) id;
  reference = self.nixosConfigurations."${id}-reference";
  clean = (reference.extendModules { modules = [ { ${id}.impermanence.enable = true; } ]; }).config;
  plain = reference.config;
  user = clean.${id}.user.name;
  wipe = clean.boot.initrd.systemd.services."${id}-wipe-root";
  kept = map (d: d.directory) clean.environment.persistence."/persist".directories;
  keptFiles = map (f: f.file) clean.environment.persistence."/persist".files;
  subvolumes = clean.disko.devices.disk.main.content.partitions.system.content.content.subvolumes;
  ok = name: pkgs.runCommand "check-${name}" { } "touch $out";
in
{
  # Off unless a machine turns it on: nothing wiped, users as before
  impermanence-off =
    assert !(plain.boot.initrd.systemd.services ? "${id}-wipe-root");
    assert plain.users.mutableUsers;
    assert !(plain.fileSystems ? "/persist");
    ok "impermanence-off";

  # The new root is made before it is mounted, after LUKS and after a resume could have happened
  impermanence-wipe =
    assert lib.elem "initrd.target" wipe.wantedBy;
    assert lib.elem "sysroot.mount" wipe.before;
    assert lib.elem "systemd-hibernate-resume.service" wipe.after;
    assert lib.elem "systemd-cryptsetup@cryptsystem.service" wipe.after;
    assert lib.hasInfix "wipe-root --device /dev/mapper/cryptsystem --keep-days 30"
      wipe.serviceConfig.ExecStart;
    assert !wipe.unitConfig.DefaultDependencies;
    assert lib.any (p: lib.hasInfix "persist" (toString p.source)) clean.boot.initrd.systemd.storePaths;
    ok "impermanence-wipe";

  # What must survive, and where it lives
  impermanence-kept =
    assert subvolumes ? "@persist" && subvolumes."@persist".mountpoint == "/persist";
    assert clean.fileSystems."/persist".neededForBoot;
    assert lib.all (d: lib.elem d kept) [
      "/etc/nixos"
      "/var/lib/nixos"
      "/var/lib/systemd"
      "/var/lib/${id}"
      "/etc/NetworkManager/system-connections"
      "/var/lib/bluetooth"
    ];
    assert lib.elem "/etc/machine-id" keptFiles;
    assert lib.all (k: lib.hasPrefix "/persist/etc/ssh/" k.path) clean.services.openssh.hostKeys;
    ok "impermanence-kept";

  # The password comes from /persist at every boot, root has none
  impermanence-users =
    assert !clean.users.mutableUsers;
    assert clean.users.users.${user}.hashedPasswordFile == "/persist/secrets/passwd-${user}";
    assert clean.users.users.root.hashedPassword == "!";
    assert lib.any (p: lib.getName p == "${id}-persist") clean.environment.systemPackages;
    assert clean.systemd.paths."${id}-keep-password".pathConfig.PathChanged == "/etc/shadow";
    assert lib.hasInfix "keep-password --user ${user} --dir /persist/secrets"
      clean.systemd.services."${id}-keep-password".serviceConfig.ExecStart;
    ok "impermanence-users";

  # The time zone link is saved when it changes and made again at boot; the installer copies
  # everything on the kept list into /persist before the first boot
  impermanence-links =
    let
      unit = "${id}-keep-link-etc-localtime";
      list = clean.environment.etc."${id}/persist.list".text;
    in
    # Watched through /etc: on the link itself systemd only sees the file it points to
    assert clean.systemd.paths.${unit}.pathConfig.PathChanged == "/etc";
    assert lib.hasInfix "keep-link --path /etc/localtime"
      clean.systemd.services.${unit}.serviceConfig.ExecStart;
    assert lib.hasInfix "--link /etc/localtime" wipe.serviceConfig.ExecStart;
    assert lib.all (line: lib.hasInfix "${line}\n" list) [
      "dir /etc/nixos"
      "dir /var/lib/${id}"
      "file /etc/machine-id"
      "link /etc/localtime"
      "user ${user}"
    ];
    ok "impermanence-links";

  # It needs the disk layout of the distribution
  impermanence-needs-storage =
    let
      broken = reference.extendModules {
        modules = [
          {
            ${id} = {
              impermanence.enable = true;
              storage.enable = lib.mkForce false;
            };
          }
        ];
      };
      failed = lib.filter (a: !a.assertion) broken.config.assertions;
    in
    assert lib.any (a: lib.hasInfix "impermanence needs the disk layout" a.message) failed;
    ok "impermanence-needs-storage";
}

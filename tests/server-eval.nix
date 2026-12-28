# Checks of the server (lib.mkServer) that only evaluate and build nothing big.
# Run with: nix flake check
{ self, pkgs }:

let
  inherit (pkgs) lib;
  branding = import ../branding.nix;
  inherit (branding) id;
  configs = self.nixosConfigurations;
  server = configs."${id}-server-reference";
  container = configs."${id}-container-reference";

  ok = name: pkgs.runCommand "check-${name}" { } "touch $out";
  mustFail =
    name: expr:
    assert !(builtins.tryEval (builtins.deepSeq expr expr)).success;
    ok name;

  # The bare-metal server with one extra module, as drvPath
  serverWith =
    module: (server.extendModules { modules = [ module ]; }).config.system.build.toplevel.drvPath;
in
{
  eval-server = builtins.seq server.config.system.build.toplevel.drvPath (ok "eval-server");
  eval-container = builtins.seq container.config.system.build.toplevel.drvPath (ok "eval-container");

  # Without a screen: no desktop, no splash, no NetworkManager, no swap; SSH only with a key
  server =
    let
      cfg = server.config;
    in
    assert !cfg.networking.networkmanager.enable;
    assert cfg.networking.useNetworkd && cfg.networking.nftables.enable;
    assert !cfg.services.openssh.settings.PasswordAuthentication;
    assert cfg.services.openssh.settings.PermitRootLogin == "prohibit-password";
    assert cfg.users.users.root.openssh.authorizedKeys.keys != [ ];
    assert !cfg.users.mutableUsers;
    assert (cfg.boot.loader.systemd-boot.enable || cfg.boot.lanzaboote.enable);
    assert !cfg.boot.loader.grub.enable;
    assert !cfg.boot.plymouth.enable;
    assert !(cfg.programs.hyprland.enable or false) && !cfg.services.greetd.enable;
    assert cfg.${id}.storage.swapSize == null && !cfg.${id}.storage.homeSnapshots;
    assert !cfg.documentation.enable;
    ok "server";

  # The terminal of the desktop, without the theme engine: the same prompt (shell/terminal),
  # fastfetch without the mark
  server-terminal =
    let
      cfg = server.config;
      fastfetch = cfg.environment.etc."xdg/fastfetch/config.jsonc".text;
    in
    assert cfg.programs.zsh.enable && lib.getName cfg.users.defaultUserShell == "zsh";
    assert !(cfg.${id} ? theme) && !(cfg.systemd.services ? "${id}-theme");
    assert lib.hasInfix "prompt.zsh" cfg.programs.zsh.promptInit;
    assert (builtins.fromJSON fastfetch).logo.type == "none" && lib.hasInfix ''"modules"'' fastfetch;
    # Neovim is the editor of a server; the one of the desktop is not there
    assert cfg.programs.neovim.enable && cfg.environment.variables.EDITOR == "nvim";
    assert !(cfg.${id} ? code) && !(cfg.${id} ? files);
    ok "server-terminal";

  # Cheap when idle, fair under load: no oomd, deploys behind the services, nothing of
  # /etc/nixos; the power of the hardware on bare metal only, the kernel of the host left alone
  # in a container
  server-efficiency =
    let
      cfg = server.config;
      ctr = container.config;
      sysctl = cfg.boot.kernel.sysctl;
    in
    assert !cfg.systemd.oomd.enable && !ctr.systemd.oomd.enable;
    assert cfg.nix.daemonCPUSchedPolicy == "batch" && cfg.nix.daemonIOSchedClass == "idle";
    assert !cfg.system.tools.nixos-rebuild.enable && !cfg.system.tools.nixos-generate-config.enable;
    assert !cfg.${id}.tools.enable && !cfg.${id}.neovim.languageServers;
    assert sysctl."net.ipv4.tcp_congestion_control" == "bbr" && sysctl."kernel.nmi_watchdog" == 0;
    assert lib.any (lib.hasInfix "energy_performance_preference") cfg.systemd.tmpfiles.rules;
    assert cfg.services.logind.settings.Login.HandleLidSwitch == "ignore";
    assert cfg.systemd.sleep.settings.Sleep.AllowSuspend == "no";
    assert lib.hasInfix ''SUBSYSTEM=="rfkill"'' cfg.services.udev.extraRules;
    assert cfg.hardware.ksm.enable && cfg.systemd.services ? incus-pool-properties;
    assert !(ctr.boot.kernel.sysctl ? "net.core.default_qdisc");
    assert !(lib.hasInfix "rfkill" ctr.services.udev.extraRules);
    assert ctr.services.journald.settings.Journal.SystemMaxUse == "100M";
    # Nobody works in a container: no terminal of the desktop, no editor, no console login
    assert lib.getName ctr.users.defaultUserShell == "bash-interactive";
    assert !ctr.programs.neovim.enable && !ctr.programs.nix-index.enable;
    assert !(lib.hasInfix "prompt.bash" ctr.programs.bash.promptInit);
    assert !ctr.systemd.services.console-getty.enable;
    ok "server-efficiency";

  # Incus: the pool on the rest of the disk, a macvlan network and a profile per VLAN
  server-incus =
    let
      cfg = server.config;
      inherit (cfg.virtualisation.incus) preseed;
      pool = cfg.systemd.services.incus-pool;
      partitions = cfg.disko.devices.disk.main.content.partitions;
      names = list: lib.sort lib.lessThan (map (entry: entry.name) list);
    in
    assert cfg.virtualisation.incus.enable;
    # The pool is made by its own unit before the preseed, which is applied at every start
    assert !(preseed ? storage_pools);
    assert lib.hasInfix "zfs source=/dev/disk/by-partlabel/${partitions.incus.label} " pool.script;
    assert lib.elem "incus-preseed.service" pool.before;
    assert lib.elem "incus-preseed.service" pool.requiredBy;
    assert partitions.incus.priority > partitions.system.priority;
    assert cfg.boot.supportedFilesystems.zfs;
    assert lib.all (network: network.type == "macvlan") preseed.networks;
    assert names preseed.profiles == names preseed.networks;
    assert lib.elem "incus-admin" cfg.users.users.${id}.extraGroups;
    ok "server-incus";

  # Secure Boot and the disk opened by the TPM (measured boot) or over SSH into the initrd
  server-unlock =
    let
      cfg = server.config;
      lanza = cfg.boot.lanzaboote;
    in
    assert lanza.enable && !cfg.boot.loader.systemd-boot.enable;
    assert lanza.autoGenerateKeys.enable && lanza.autoEnrollKeys.enable;
    assert lanza.measuredBoot.enable && lanza.measuredBoot.autoCryptenroll.enable;
    assert lanza.configurationLimit <= 4;
    assert lib.elem "tpm2-device=auto" cfg.boot.initrd.luks.devices.cryptsystem.crypttabExtraOpts;
    assert cfg.boot.initrd.network.ssh.enable && cfg.boot.initrd.network.ssh.port == 2222;
    assert cfg.boot.initrd.network.ssh.authorizedKeys == cfg.${id}.server.authorizedKeys;
    assert lib.elem "r8169" cfg.boot.initrd.availableKernelModules;
    ok "server-unlock";

  # A host with NVIDIA's cards for the models: the driver keeps them ready, without the settings
  # app and the variables of a desktop session
  server-nvidia =
    let
      cfg =
        (server.extendModules {
          modules = [ { hardware.facter.reportPath = ./fixtures/facter-desktop-nvidia.json; } ];
        }).config;
    in
    assert cfg.${id}.hardware.nvidia.enable && cfg.hardware.nvidia.open;
    assert cfg.hardware.nvidia.nvidiaPersistenced && !cfg.hardware.nvidia.nvidiaSettings;
    assert !(cfg.environment.sessionVariables ? LIBVA_DRIVER_NAME);
    assert !(cfg.networking.interfaces ? enp5s0);
    assert lib.all (a: a.assertion) cfg.assertions;
    builtins.deepSeq (map (p: p.drvPath) (
      [ cfg.hardware.nvidia.package ] ++ cfg.boot.extraModulePackages
    )) (ok "server-nvidia");

  tpm-needs-secure-boot = mustFail "tpm-needs-secure-boot" (serverWith {
    ${id}.server.secureBoot.enable = lib.mkForce false;
  });
  unlock-needs-encryption = mustFail "unlock-needs-encryption" (serverWith {
    ${id}.storage.encrypt = lib.mkForce false;
  });
  server-needs-keys = mustFail "server-needs-keys" (serverWith {
    ${id}.server.authorizedKeys = lib.mkForce [ ];
  });
  incus-needs-room = mustFail "incus-needs-room" (serverWith {
    ${id}.storage.systemSize = lib.mkForce null;
  });
  incus-needs-host-id = mustFail "incus-needs-host-id" (serverWith {
    networking.hostId = lib.mkForce null;
  });
  server-unknown-target =
    mustFail "server-unknown-target"
      (self.lib.mkServer {
        target = "cloud";
      }).config.system.build.toplevel.drvPath;

  # A container: no boot loader, no hardware, root only with a key, nothing to rebuild itself
  container =
    let
      cfg = container.config;
    in
    assert cfg.boot.isContainer;
    assert !cfg.system.installer.channel.enable && !cfg.installer.cloneConfig;
    assert cfg.users.users.root.hashedPassword == "!";
    assert cfg.system.extraDependencies == [ ];
    assert !cfg.services.fwupd.enable && !cfg.zramSwap.enable;
    assert !cfg.documentation.enable;
    ok "container";

  # A VM in Incus: its own kernel and boot loader, the agent of Incus, root only with a key
  vm =
    let
      cfg =
        (self.lib.mkServer {
          target = "incus-vm";
          modules = [ ../hosts/container-reference ];
        }).config;
    in
    assert !cfg.boot.isContainer;
    assert cfg.virtualisation.incus.agent.enable;
    assert cfg.boot.loader.systemd-boot.enable && !cfg.boot.loader.systemd-boot.editor;
    assert cfg.users.users.root.hashedPassword == "!";
    assert !cfg.system.installer.channel.enable;
    builtins.seq cfg.system.build.toplevel.drvPath (ok "vm");

  # The desktop keeps what a server turns off
  desktop-defaults =
    let
      cfg = configs."${id}-reference".config;
    in
    assert cfg.networking.networkmanager.enable;
    assert lib.elem "networkmanager" cfg.users.users.${id}.extraGroups;
    assert cfg.security.sudo.wheelNeedsPassword;
    assert cfg.system.extraDependencies != [ ] && cfg.${id}.offlineSources;
    assert cfg.systemd.oomd.enable && cfg.${id}.tools.enable && cfg.${id}.neovim.languageServers;
    assert cfg.systemd.services ? "${id}-theme";
    assert lib.hasInfix ''"logo"'' cfg.environment.etc."xdg/fastfetch/config.jsonc".text;
    ok "desktop-defaults";
}

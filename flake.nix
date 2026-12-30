{
  description = "A NixOS-based distribution";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The design system: the albums and their colors, the QML module, wallpapers and
    # fonts. Only data, so not read as a flake. Moves with every update (update.yml). Follows the
    # branch nocturne while the new look (rounder glass with grain, albums, the lens) is tried.
    strixui = {
      url = "github:liviosysctl/StrixUI/nocturne";
      flake = false;
    };
    # Which package holds a command, looked up without building the index on the machine: it
    # is built every week upstream. Behind `, command` (comma) and the hint for a command that
    # is not installed.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Secure Boot for servers: systemd-boot with signed images, keys made and enrolled on the
    # machine, the TPM policy kept up to date (modules/server/boot.nix). The newest release.
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.pre-commit.follows = "";
    };
    # Bind mounts for what survives a root that is new on every boot (Clean Root,
    # modules/storage/impermanence.nix). Not read as a flake: that would bring Home Manager
    # along, and nixos.nix alone does not need it.
    impermanence = {
      url = "github:nix-community/impermanence";
      flake = false;
    };
    # Strix on the PC (modules/desktop/chat.nix): the window with Home, the chat, the store and the
    # update. Private, unlike everything else here, and so is the repository of the phone app it takes
    # its core from: Nix fetches both only for a machine that turns the chat on. Nothing that builds
    # without a key for them may look into this input, and update.yml leaves it out.
    strix-app-pc = {
      url = "git+ssh://forgejo@deg-git-01.strix-lab.ch/Livio/strix-app-pc.git?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.strixui.follows = "strixui";
    };
    # Zen, the browser of Strix (not in nixpkgs). Its Home Manager module is not used, so that
    # input points nowhere.
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      disko,
      strixui,
      impermanence,
      ...
    }:
    let
      # The version of the distribution. A release commit changes it here and in every
      # Cargo.toml together (CONTRIBUTING.md).
      version = "0.12.0";

      # Where installed machines get updates from. Machines installed from a
      # release ISO follow ref, the dev ISO from every push follows devRef.
      # Both are main, so every machine gets every commit. The branch m245-poc
      # (school proof of concept) follows itself.
      upstream = {
        owner = "liviosysctl";
        repo = "strixos";
        ref = "main";
        devRef = "main";
      };

      branding = import ./branding.nix;
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      formatter = pkgs.treefmt.withConfig ./treefmt.nix;
      inherit (nixpkgs) lib;

      mkSystem = import ./lib/mk-system.nix { inherit self nixpkgs version; };
      mkServer = import ./lib/mk-server.nix { inherit self nixpkgs version; };

      # Template for /etc/nixos with the distro name and the branch to follow
      # filled in, for the installer
      machineTemplate =
        ref:
        pkgs.runCommand "${branding.id}-machine-template" { } ''
          cp -r ${./templates/machine} $out
          chmod -R u+w $out
          substituteInPlace $out/flake.nix $out/machine.nix $out/hardware.nix \
            --replace-fail @distroId@ ${branding.id}
          substituteInPlace $out/flake.nix \
            --replace-fail @distroUrl@ github:${upstream.owner}/${upstream.repo}/${ref}
        '';

      # A finished flake.lock for /etc/nixos that points at exactly this commit,
      # so the installed system matches the ISO and needs no download to lock.
      # Only possible from a clean, committed tree with a flake.lock (null
      # otherwise). Then the installer runs nix flake lock itself, which needs
      # a network.
      machineLock =
        ref:
        if builtins.pathExists ./flake.lock && self ? rev then
          let
            own = builtins.fromJSON (builtins.readFile ./flake.lock);
            github = {
              type = "github";
              inherit (upstream) owner repo;
            };
            prefixFollows =
              node:
              node
              // lib.optionalAttrs (node ? inputs) {
                inputs = lib.mapAttrs (
                  _: target: if builtins.isList target then [ branding.id ] ++ target else target
                ) node.inputs;
              };
          in
          pkgs.writeText "flake.lock" (
            builtins.toJSON {
              inherit (own) version;
              root = "root";
              # "follows" entries are paths from the root of the lock file.
              # Here the distro is no longer the root but one input below it,
              # so every such path gets its name in front.
              nodes = (lib.mapAttrs (_: prefixFollows) (removeAttrs own.nodes [ "root" ])) // {
                root.inputs.${branding.id} = branding.id;
                ${branding.id} = {
                  inputs = own.nodes.root.inputs;
                  locked = github // {
                    inherit (self) rev narHash lastModified;
                  };
                  original = github // {
                    inherit ref;
                  };
                };
              };
            }
          )
        else
          null;

      mkInstaller =
        ref:
        pkgs.callPackage ./installer/package.nix {
          inherit version;
          inherit (disko.packages.${system}) disko;
          machineTemplate = machineTemplate ref;
          machineLock = machineLock ref;
        };

      iso = self.nixosConfigurations."${branding.id}-iso";

      # The themes of StrixUI with the default from themes/default.nix
      themes = import ./lib/themes.nix {
        inherit pkgs;
        builtin = builtins.path {
          name = "${branding.id}-themes-builtin";
          path = "${strixui}/design-system/themes";
        };
        inherit strixui;
      };
    in
    {
      lib = { inherit version mkSystem mkServer; };

      # All distro modules together. Meant to be used through lib.mkSystem.
      nixosModules.default = {
        imports = [
          disko.nixosModules.disko
          "${impermanence}/nixos.nix"
          ./modules
        ];
      };

      # The modules of a server: what every machine has and the terminal, without the desktop,
      # its theme engine and its boot loader. Meant to be used through lib.mkServer, which adds
      # the modules of the target.
      nixosModules.server = {
        imports = [
          disko.nixosModules.disko
          "${impermanence}/nixos.nix"
          ./modules/core
          ./modules/hardware
          ./modules/storage
          ./modules/apps
          ./modules/server
        ];
      };

      # Distro modules. Every module reads the name from branding.nix itself.
      nixosModules.storage = {
        imports = [
          disko.nixosModules.disko
          "${impermanence}/nixos.nix"
          ./modules/storage
        ];
      };

      nixosConfigurations = {
        # Installer medium
        "${branding.id}-iso" = nixpkgs.lib.nixosSystem {
          specialArgs = {
            distroFlake = self;
            inherit version;
          };
          modules = [
            ./iso
            { nixpkgs.hostPlatform = system; }
          ];
        };

        # Made-up machine for CI, the binary cache and the formatting tools of the ISO
        "${branding.id}-reference" = mkSystem {
          modules = [ ./hosts/reference ];
          apps = ./templates/machine/apps.json;
        };

        # Made-up servers for CI and the binary cache: a host of Incus on its own machine, and
        # a container in it
        "${branding.id}-server-reference" = mkServer {
          modules = [ ./hosts/server-reference ];
        };
        "${branding.id}-container-reference" = mkServer {
          target = "incus-container";
          modules = [ ./hosts/container-reference ];
        };
      };

      packages.${system} = {
        # nix build .#iso
        iso = iso.config.system.build.isoImage;

        # For testing: faster compression (the ISO gets slightly larger), and
        # machines installed from it follow devRef
        iso-dev =
          (iso.extendModules {
            modules = [
              {
                isoImage.squashfsCompression = "zstd -Xcompression-level 3";
                ${branding.id}.iso.dev = true;
              }
            ];
          }).config.system.build.isoImage;

        # Installed machines follow ref (release ISO) or devRef (dev ISO)
        installer = mkInstaller upstream.ref;
        installer-dev = mkInstaller upstream.devRef;

        # The theme engine and the checked themes folder
        theme-engine = themes.engine;
        themes = themes.dir;

        # The design system: QML module, wallpapers, fonts
        ui = pkgs.callPackage ./packages/ui { src = strixui; };

        # The search service, with the system menu and the command files (10-search in the plan)
        search = pkgs.callPackage ./packages/search { inherit (themes) albums; };
        desk = pkgs.callPackage ./packages/desk { };

        # The link to the phone (the Strix app on Android): its protocol and the desktop's service
        link = pkgs.callPackage ./packages/link { };

        # The homelab on the desktop: the sign-in, documents and bills; the phone has the library
        lab = pkgs.callPackage ./packages/lab { };

        # The keys of a person and of the machine, behind Settings › Keys
        keys = pkgs.callPackage ./packages/keys { };

        # The file window with its helper and the dialogs of other apps
        files = pkgs.callPackage ./packages/files { };

        # The butler as a module for QML, with everything he does
        butler = pkgs.callPackage ./packages/butler { };

        # The window for the tests of a repository, with the program that runs them
        workshop = pkgs.callPackage ./packages/workshop { };

        # The editor, as the reference machine has it: one of its extensions is unfree, and that is allowed there
        code = self.nixosConfigurations."${branding.id}-reference".config.${branding.id}.code.package;

        # The SSH client Termphin (not in nixpkgs), built from source: modules/apps/termphin.nix
        termphin = pkgs.callPackage ./packages/termphin { };

        # Deploying servers, also from a machine that does not run the distribution:
        # nix run github:liviosysctl/strixos#deploy -- switch HOST --target root@ADDRESS
        deploy = (pkgs.callPackage ./packages/deploy { }).command "deploy" [
          pkgs.nix
          pkgs.openssh
          pkgs.nixos-anywhere
        ];

        # Working on the distribution: the commit-message hook, the system a commit builds, the
        # release files of an ISO: nix run .#dev -- help
        dev = pkgs.callPackage ./packages/dev { };

        machine-template = machineTemplate upstream.ref;

        # What CI pushes to the binary cache (modules/core/cache.nix): everything
        # an install or an update would otherwise compile. Pushing takes the
        # closure; Cachix leaves out what cache.nixos.org already has.
        cache-roots = pkgs.linkFarm "${branding.id}-cache-roots" {
          inherit (self.packages.${system})
            installer
            installer-dev
            theme-engine
            search
            link
            ui
            deploy
            ;
          reference = self.nixosConfigurations."${branding.id}-reference".config.system.build.toplevel;
          server-reference =
            self.nixosConfigurations."${branding.id}-server-reference".config.system.build.toplevel;
          container-reference =
            self.nixosConfigurations."${branding.id}-container-reference".config.system.build.toplevel;
        };

        default = self.packages.${system}.iso;
      }
      // lib.optionalAttrs (machineLock upstream.ref != null) {
        machine-lock = machineLock upstream.ref;
      };

      # `nix fmt` formats everything (treefmt.nix)
      formatter.${system} = formatter;

      checks.${system} =
        import ./tests/eval.nix { inherit self pkgs; }
        // import ./tests/server-eval.nix { inherit self pkgs; }
        // import ./tests/impermanence-eval.nix { inherit self pkgs; }
        // import ./tests/office-eval.nix { inherit self pkgs; }
        // import ./tests/style.nix { inherit self pkgs formatter; };

      # Tests that boot VMs, too slow for every push: nix build .#tests.theme -L
      legacyPackages.${system}.tests = {
        theme = import ./tests/theme-vm.nix { inherit self pkgs; };
        # Hyprland after the login, a window in the theme's colors, a switch while it runs; and beside it, on a machine of its
        # own, everything that opens left with Escape. Both of them, or one alone: tests.desktop-escape
        desktop = pkgs.symlinkJoin {
          name = "strix-desktop-tests";
          paths = with self.legacyPackages.${system}.tests; [
            desktop-look
            desktop-escape
          ];
        };
        desktop-look = import ./tests/desktop-vm.nix {
          inherit self pkgs;
          part = "desktop";
        };
        desktop-escape = import ./tests/desktop-vm.nix {
          inherit self pkgs;
          part = "escape";
        };
        # A phone at the other end of the link: the desktop turns off after a yes in the evening
        phone = import ./tests/phone-vm.nix { inherit self pkgs; };
        # The homelab service with a real keyring, against a homelab that stands in
        lab = import ./tests/lab-vm.nix { inherit self pkgs; };
        live = import ./tests/live-vm.nix { inherit self pkgs; };
        # A USB device that never answers, and how soon the keyboard comes in spite of it
        usb = import ./tests/usb-vm.nix { inherit self pkgs; };
        # The installer on an empty disk, then the installed disk booted.
        # Needs a clean, committed tree. nix build .#tests.install -L
        install = import ./tests/install.nix { inherit self pkgs; };
        # The same with Clean Root: what /persist keeps, a reboot that forgets the rest
        install-clean-root = import ./tests/install.nix {
          inherit self pkgs;
          cleanRoot = true;
        };
        # A server: networkd, SSH with keys only, the terminal in the colors of its theme
        server = import ./tests/server-vm.nix { inherit self pkgs; };
        # What the Strix app starts: installing, removing, going back, and an update that is killed
        jobs = import ./tests/jobs-vm.nix { inherit self pkgs; };
        # A host of Incus: pool, network, profile and a container of the distribution
        incus = import ./tests/incus-vm.nix { inherit self pkgs; };
      };

      # `nix develop`, or direnv (.envrc): what working on the distribution needs
      devShells.${system}.default = pkgs.mkShell {
        packages = [
          pkgs.git-cliff
          # Nix: the formatter of `nix fmt`, the linters of the check, the language server
          formatter
          pkgs.deadnix
          pkgs.statix
          pkgs.nixd
          # Builds that show what they do, and what differs between two systems
          pkgs.nix-output-monitor
          pkgs.dix
          # The theme engine, the search service, the installer, the tools
          pkgs.cargo
          pkgs.rustc
          pkgs.clippy
          pkgs.rustfmt
          pkgs.pkg-config
          # What the tests of packages/files/helper pack and unpack with
          pkgs.libarchive
          pkgs._7zz
          # The commands of packages/dev, among them the commit-message hook
          self.packages.${system}.dev
        ];
        # What the crates that speak on the bus link against
        buildInputs = [ pkgs.dbus ];
        shellHook = ''
          git config core.hooksPath ${self.packages.${system}.dev}/share/git-hooks
          git config blame.ignoreRevsFile .git-blame-ignore-revs
        '';
      };
    };
}

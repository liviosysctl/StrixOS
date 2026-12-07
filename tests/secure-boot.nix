# Secure Boot in VMs: OVMF with Secure Boot on, Microsoft's keys in the
# firmware (only the 2011 CAs, like an older PC) and the SbatLevel of
# November 2026, the newest revocations shim knows of.
#
#   nix build .#tests.secure-boot-iso -L   the signed ISO boots from a stick
#   nix build .#tests.secure-boot -L       an installed machine boots through
#                                          shim and GRUB (with the signature
#                                          CI made) in its theme, keeps
#                                          booting after a new boot loader
#                                          install, and refuses an unsigned
#                                          GRUB
#   nix build .#tests.boot-menu -L         on a disk like a laptop with
#                                          Windows, what runs after a boot
#                                          loader install puts Windows into
#                                          the menu; the menu shows, starts
#                                          Windows when picked and the system
#                                          itself when left alone, with
#                                          Secure Boot on and off
#
# The test key is made in the Nix store, so it is only good for tests. The
# keys are already in shim's MOK list here; enrolling with MokManager is a
# step at the keyboard, tested by hand on a real laptop.
#
# Not part of nix flake check: the firmware with Secure Boot needs SMM, and
# without KVM every boot takes minutes.
{ self, pkgs }:

let
  inherit (pkgs) lib;
  branding = import ../branding.nix;
  id = branding.id;
  system = pkgs.stdenv.hostPlatform.system;
  qemu-common = import "${pkgs.path}/nixos/lib/qemu-common.nix" { inherit lib; inherit (pkgs) stdenv; };

  # shim's owner GUID for MOK list entries
  shimLock = "605dab50-e046-4300-abb6-3dd810dd8b23";

  testKey = pkgs.runCommand "${id}-secure-boot-test-key" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    mkdir $out
    openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 36500 \
      -subj "/CN=${branding.name} Secure Boot test key" \
      -keyout $out/key.pem -out $out/cert.pem
  '';

  # Built with Secure Boot and SMM, and on cache.nixos.org
  ovmf = pkgs.OVMFFull;

  # The revocation list shim 16.1 does not even carry yet: GRUB has to be
  # generation 7 to pass it
  sbatLevel = pkgs.writeText "sbat-level" ''
    sbat,1,2026102600
    shim,4
    grub,7
    fwupd-efi,2
  '';

  # Firmware variables: Secure Boot on, Microsoft's KEK of 2011 and in db
  # only the third-party CA of 2011, the one older PCs have (shim is signed
  # with it); the given certificates in the MOK list
  microsoft = "77fa9abd-0359-4d32-bd60-28f4e78f784b";
  msCerts = "${pkgs.python3Packages.virt-firmware}/${pkgs.python3.sitePackages}/virt/firmware/certs/microsoft.com";
  variables =
    name: certs:
    pkgs.runCommand "${id}-ovmf-vars-${name}" { nativeBuildInputs = [ pkgs.python3Packages.virt-firmware ]; } ''
      virt-fw-vars --input ${ovmf.variables} --output $out \
        --enroll-redhat --microsoft-db none --microsoft-kek 2011 --secure-boot \
        --add-db ${microsoft} ${msCerts}/ms-uefi-2011.pem \
        --set-sbat-level ${sbatLevel} \
        ${lib.concatMapStringsSep " " (cert: "--add-mok ${shimLock} ${cert}") certs}
    '';

  # The real ISO configuration, small: nothing preloaded in its store, fast
  # compression, the test driver's backdoor
  iso =
    (self.nixosConfigurations."${id}-iso".extendModules {
      modules = [
        (
          { config, modulesPath, ... }:
          {
            imports = [ "${modulesPath}/testing/test-instrumentation.nix" ];
            isoImage.storeContents = lib.mkForce [ config.system.build.toplevel ];
            isoImage.squashfsCompression = "zstd -Xcompression-level 1";
          }
        )
      ];
    }).config.system.build.isoImage;

  signedIso =
    pkgs.runCommand "${id}-signed-test.iso"
      {
        nativeBuildInputs = [ self.packages.${system}.sign-iso pkgs.xorriso pkgs.mtools ];
      }
      ''
        export SECURE_BOOT_KEY=${testKey}/key.pem SECURE_BOOT_CERT=${testKey}/cert.pem
        sign-iso ${iso}/iso/*.iso $out

        # The layout the bootstick writes and the firmware reads
        xorriso -osirrox on -indev $out -extract /boot/efi.img efi.img
        mdir -i efi.img ::/EFI/BOOT | tee listing
        for f in BOOTX64 grubx64 mmx64; do grep -qi "^$f *efi" listing; done
        mdir -i efi.img ::/ | grep -qi "^${id} *cer"
      '';

  qemuFlags =
    vars:
    lib.concatStringsSep " " [
      (qemu-common.qemuBinary pkgs.qemu_test)
      "-m 2048"
      "-machine q35,smm=on"
      "-global driver=cfi.pflash01,property=secure,value=on"
      "-drive if=pflash,format=raw,unit=0,readonly=on,file=${ovmf.firmware}"
      "-drive if=pflash,format=raw,unit=1,file=${vars}"
    ];

  # The boot menu on a disk with Windows (boot-menu below). The reference
  # system, but a GRUB image CI has not signed yet gets the test key, which
  # the firmware of the test knows, instead of a key made on the spot.
  reference =
    (self.nixosConfigurations."${id}-reference".extendModules {
      modules = [ { ${id}.secureBoot.testKey = testKey; } ];
    }).config;
  grub = reference.boot.loader.grub;

  # grub.cfg as install-grub.pl of NixOS lays it out, with the settings of the
  # reference system. The kernel is not what is tested: its entry only says
  # that it was started.
  grubCfg = pkgs.writeText "${id}-test-grub.cfg" ''
    if [ -s $prefix/grubenv ]; then
      load_env
    fi
    if [ "''${next_entry}" ]; then
      set default="''${next_entry}"
      set next_entry=
      save_env next_entry
      set timeout=1
      set boot_once=true
    else
      set default=${toString grub.default}
      set timeout=${toString reference.boot.loader.timeout}
    fi
    set timeout_style=${grub.timeoutStyle}

    if [ "''${grub_platform}" = "efi" ]; then
      insmod efi_gop
      insmod efi_uga
    fi
    ${grub.extraConfig}

    menuentry "${branding.name}" --class ${id} --unrestricted {
      terminal_output console
      echo "DEFAULT-ENTRY: the system itself starts"
      sleep 600
    }

    ${grub.extraEntries}
    submenu "${branding.name} - All configurations" --class submenu {
      menuentry "${branding.name} - Configuration 1" --unrestricted {
        true
      }
    }
  '';

  # What grub.cfg cannot hold: the commands after every boot loader install
  # (boot-menu, the theme, the signatures), exactly as the reference system runs them
  installCommands = pkgs.writeText "${id}-test-install-commands" grub.extraInstallCommands;

  # In place of Windows' boot manager: an EFI program that says it was
  # started and from where. Like the real one it has no SBAT section and a
  # signature shim knows (here the test key in the MOK list, there
  # Microsoft's in db), and like the real one it reads the file path of its
  # loaded image: $cmdpath is the device and the folder taken from that
  # path. Without the path Windows' boot manager hangs (packages/grub-sb).
  windows =
    pkgs.runCommand "${id}-test-windows" { nativeBuildInputs = [ pkgs.sbsigntool ]; }
      ''
        mkdir $out
        cat > early.cfg <<'EOF'
        echo "WINDOWS-STAND-IN: started from $cmdpath"
        sleep 600
        EOF
        ${pkgs.grub2_efi}/bin/grub-mkimage --directory ${pkgs.grub2_efi}/lib/grub/x86_64-efi \
          --format x86_64-efi --prefix / --config early.cfg --output unsigned.efi echo sleep part_gpt
        sbsign --key ${testKey}/key.pem --cert ${testKey}/cert.pem --output $out/bootmgfw.efi unsigned.efi
      '';
in
{
  secure-boot-iso = pkgs.testers.runNixOSTest {
    name = "${id}-secure-boot-iso";
    nodes = { };
    testScript = ''
      import os
      import shutil

      # A writable copy: shim writes MokListRT and SbatLevel
      vars = os.path.abspath("vars.fd")
      shutil.copy("${variables "iso" [ "${testKey}/cert.pem" ]}", vars)
      os.chmod(vars, 0o644)

      stick = create_machine(
          "${qemuFlags "VARS"}".replace("VARS", vars)
          + " -device qemu-xhci -drive id=stick,file=${signedIso},if=none,format=raw,readonly=on"
          + " -device usb-storage,drive=stick",
          name="stick",
      )
      stick.start()
      stick.wait_for_unit("multi-user.target")

      with subtest("the stick booted with Secure Boot on, through shim"):
          stick.succeed("mokutil --sb-state | grep -x 'SecureBoot enabled'")
          # shim leaves its MOK list for the kernel, with the test key in it
          stick.succeed("mokutil --list-enrolled | grep -F '${branding.name} Secure Boot test key'")
          # The firmware's SbatLevel is the November 2026 one, GRUB passed it
          stick.succeed("mokutil --list-sbat-revocations | grep -x 'grub,7'")
      stick.shutdown()

      with subtest("without the key in the MOK list, shim refuses GRUB"):
          vars = os.path.abspath("vars-empty.fd")
          shutil.copy("${variables "iso-no-key" [ ]}", vars)
          os.chmod(vars, 0o644)
          refused = create_machine(
              "${qemuFlags "VARS"}".replace("VARS", vars)
              + " -device qemu-xhci -drive id=stick,file=${signedIso},if=none,format=raw,readonly=on"
              + " -device usb-storage,drive=stick",
              name="refused",
          )
          refused.start()
          refused.wait_for_console_text("BdsDxe: starting")
          # shim draws its refusal and MokManager without line ends, so check
          # the other way round: the kernel never starts. With the key it
          # prints its version a few seconds after the firmware.
          try:
              refused.wait_for_console_text("Linux version", timeout=180)
          except Exception:
              pass
          else:
              raise AssertionError("GRUB and the kernel started without the key in the MOK list")
          refused.crash()
    '';
  };

  secure-boot = pkgs.testers.runNixOSTest {
    name = "${id}-secure-boot";

    node.specialArgs.distroFlake = self;

    nodes.machine =
      { lib, ... }:
      {
        imports = [
          ../modules/boot-loader.nix
          ../modules/theme.nix
          ../modules/secure-boot.nix
        ];

        ${id}.secureBoot.testKey = testKey;

        virtualisation.useBootLoader = true;
        virtualisation.useEFIBoot = true;
        virtualisation.efi = {
          OVMF = ovmf;
          # The distro key from the stick, the test key for kernels CI has not signed
          variables = variables "machine" [
            "${../secure-boot}/${id}.crt"
            "${testKey}/cert.pem"
          ];
          keepVariables = false;
        };
        boot.consoleLogLevel = lib.mkForce 7;
      };

    testScript = ''
      machine.start(allow_reboot=True)
      machine.wait_for_unit("multi-user.target")

      with subtest("booted through shim with Secure Boot on"):
          machine.succeed("mokutil --sb-state | grep -x 'SecureBoot enabled'")
          print(machine.succeed("${id}-secure-boot status"))
          # GRUB with the signature CI made, the kernel with that or the machine key
          machine.succeed("${id}-secure-boot status | grep -x '${branding.name} key: EFI/BOOT/grubx64.efi'")
          machine.succeed("${id}-secure-boot status | grep -E '^(${branding.name}|machine) key: kernels/'")
          machine.succeed("cmp /boot/EFI/BOOT/BOOTX64.EFI ${self.packages.${system}.shim}/share/shim/shimx64.efi")
          machine.fail("${id}-secure-boot status | grep '^unsigned'")
          machine.succeed("test -s /boot/${id}.cer")

      with subtest("GRUB in the theme, the menu hidden with no other system"):
          machine.succeed("test -s /boot/grub/${id}/theme/theme.txt")
          machine.succeed("test -s /boot/grub/${id}/theme/background.png")
          machine.succeed("grep -q 'theme/theme.txt' /boot/grub/grub.cfg")
          machine.fail("test -e /boot/grub/${id}/menu.cfg")

      with subtest("a new boot loader install keeps everything signed"):
          machine.succeed("/run/current-system/bin/switch-to-configuration boot")
          machine.fail("${id}-secure-boot status | grep '^unsigned'")
          machine.reboot()
          machine.wait_for_unit("multi-user.target")
          machine.succeed("mokutil --sb-state | grep -x 'SecureBoot enabled'")

      with subtest("an unsigned GRUB does not start"):
          machine.succeed(
              "cp /var/lib/${id}/secure-boot/grubx64.unsigned /boot/EFI/BOOT/grubx64.efi && sync"
          )
          machine.reboot()
          # shim refuses it and starts MokManager instead
          machine.wait_for_console_text("Security Violation|Verification failed|MOK management")
          machine.crash()
    '';
  };

  boot-menu = pkgs.testers.runNixOSTest {
    name = "${id}-boot-menu";

    # Only prepares the disk; the disk is then started by a firmware of its own
    nodes.machine = {
      virtualisation.emptyDiskImages = [ 1024 ];
      environment.systemPackages = [
        pkgs.gptfdisk
        pkgs.dosfstools
      ];
    };

    testScript = ''
      import glob
      import os
      import shutil
      import time

      machine.wait_for_unit("multi-user.target")

      with subtest("a disk like a laptop with Windows, the system on its own ESP"):
          machine.succeed(
              "sgdisk -n1:1M:+100M -t1:ef00 -c1:'EFI system partition'"
              " -n2:0:+16M -t2:0c01 -c2:'Microsoft reserved partition'"
              " -n3:0:+200M -t3:0700 -c3:'Basic data partition'"
              " -n4:0:+300M -t4:ef00 -c4:'${id}-esp-9c1f'"
              " -n5:0:0 -t5:8300 -c5:'${id}-root-9c1f' /dev/vdb",
              "udevadm settle",
              "mkfs.vfat -F 32 -n SYSTEM /dev/vdb1",
              "mkfs.vfat -F 32 -n DATA /dev/vdb3",
              "mkfs.vfat -F 32 -n ESP /dev/vdb4",
              "mkdir -p /mnt /boot",
              "mount /dev/vdb1 /mnt",
              "install -D ${windows}/bootmgfw.efi /mnt/EFI/Microsoft/Boot/bootmgfw.efi",
              "install -D /dev/null /mnt/EFI/HP/BIOSUpdate/HpBiosUpdate.efi",
              "umount /mnt",
              # FAT with the same file, but not an ESP: no system
              "mount /dev/vdb3 /mnt",
              "install -D /dev/null /mnt/EFI/Microsoft/Boot/bootmgfw.efi",
              "umount /mnt",
              "mount /dev/vdb4 /boot",
              "mkdir -p /boot/EFI /boot/grub",
              "cp ${grubCfg} /boot/grub/grub.cfg",
          )

      with subtest("after a boot loader install Windows is in the menu"):
          # As in the chroot of the installer: no udev database, no PATH
          print(
              machine.succeed(
                  "unshare -m sh -c 'mount -t tmpfs tmpfs /run/udev"
                  " && exec env -i ${pkgs.runtimeShell} -e ${installCommands}'"
              )
          )
          others = machine.succeed("cat /boot/grub/${id}/others.cfg")
          print(others)
          assert others.count("menuentry ") == 1, "one other system, not the data partition"
          assert "menuentry 'Windows' --class windows {" in others
          assert "gpt1" in others
          assert "chainloader /EFI/Microsoft/Boot/bootmgfw.efi" in others
          machine.succeed(
              "grep -x 'set timeout=${toString reference.${id}.boot.menuTimeout}' /boot/grub/${id}/menu.cfg",
              "grep -x 'set timeout_style=menu' /boot/grub/${id}/menu.cfg",
              "grep -x '${branding.name} ${reference.system.image.version}' /boot/grub/${id}/name",
              "test -s /boot/grub/${id}/theme/theme.txt",
              "cmp /boot/EFI/BOOT/BOOTX64.EFI ${self.packages.${system}.shim}/share/shim/shimx64.efi",
              "test -s /boot/EFI/BOOT/grubx64.efi",
          )
          print(machine.succeed("find /boot -type f | sort"))
          machine.succeed("umount /boot", "sync")

      machine.shutdown()
      disk = glob.glob(os.path.join(str(machine.state_dir), "empty0.*"))[0]

      def laptop(name, variables):
          """The disk in a machine with a firmware of its own"""
          own_vars = os.path.abspath(f"vars-{name}.fd")
          shutil.copy(variables, own_vars)
          os.chmod(own_vars, 0o644)
          own_disk = os.path.abspath(f"disk-{name}.qcow2")
          shutil.copy(disk, own_disk)
          os.chmod(own_disk, 0o644)
          return create_machine(
              "${qemuFlags "VARS"}".replace("VARS", own_vars)
              + f" -drive file={own_disk},format=qcow2,if=virtio",
              name=name,
          )

      def pick_windows(laptop):
          laptop.start()
          laptop.wait_for_console_text("BdsDxe: starting")
          # The menu counts down; any key stops that, and x does nothing else
          for _ in range(45):
              laptop.send_key("x")
              time.sleep(1)
          laptop.screenshot(f"menu-{laptop.name}")
          laptop.send_key("down")
          time.sleep(3)
          laptop.screenshot(f"menu-{laptop.name}-windows")
          laptop.send_key("ret")
          # From the first partition, with the path of the file it is
          laptop.wait_for_console_text(
              r"WINDOWS-STAND-IN: started from \(hd0,gpt1\)/EFI/Microsoft/Boot", timeout=300
          )
          laptop.crash()

      on = "${
        variables "boot-menu" [
          "${../secure-boot}/${id}.crt"
          "${testKey}/cert.pem"
        ]
      }"

      with subtest("Secure Boot on: the menu shows, Windows starts when picked"):
          pick_windows(laptop("secure", on))

      with subtest("Secure Boot on: left alone, the system itself starts"):
          alone = laptop("alone", on)
          alone.start()
          alone.wait_for_console_text("DEFAULT-ENTRY", timeout=300)
          alone.crash()

      with subtest("Secure Boot off: the menu shows, Windows starts when picked"):
          pick_windows(laptop("open", "${ovmf.variables}"))
    '';
  };
}

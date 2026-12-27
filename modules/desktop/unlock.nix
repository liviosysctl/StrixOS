# The finger on the phone opens the lock screen. Off until Settings › Phone sets a phone up, with
# the password; without one this service answers "no" and nothing else changes.
#
# <id>-unlock keeps the public half of a key that lives in the secure part of the phone, writes
# what is to be signed, checks the signature and counts (packages/unlock). The link carries the
# question to the phone, and only to one at home (packages/link/src/service/daemon/unlock.rs).
#
# Where it goes: the PAM service <id>-lock-phone, which the lock screen asks beside <id>-lock, and
# a line at the login that tells of the password. Nowhere else, and tests/eval.nix holds that:
# not the login, not sudo, not the password window, not SSH.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.unlock;
  greetd = config.services.greetd;
  unlock = pkgs.callPackage ../../packages/unlock { };
  exec = "${config.security.pam.package}/lib/security/pam_exec.so";
  # somebody is logged in without a password: then "since the password" means nothing
  automatic = greetd.settings ? initial_session;
in
{
  options.${id}.unlock.enable = lib.mkOption {
    type = lib.types.bool;
    default = config.${id}.link.enable && greetd.enable && !automatic;
    defaultText = lib.literalExpression "with the link, where the login asks for the password";
    description = ''
      Whether the paired phone can be set up (Settings › Phone) to open the lock screen with its
      owner's finger. It works only at home, and only after the password was typed since the start
      and within the last 24 hours.
    '';
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !automatic;
        message = "${id}.unlock needs a login that asks for the password: a phone may only open what the password opened before.";
      }
    ];

    environment.systemPackages = [ unlock ];

    systemd.sockets."${id}-unlock" = {
      description = "Questions of the lock screen for the phone's signature";
      wantedBy = [ "sockets.target" ];
      # Everybody may ask; the service looks who it is
      listenStreams = [ "/run/${id}/unlock.sock" ];
      socketConfig.SocketMode = "0666";
    };

    systemd.services."${id}-unlock" = {
      description = "Check the phone's signature for the lock screen";
      requires = [ "${id}-unlock.socket" ];
      after = [ "${id}-unlock.socket" ];
      serviceConfig = {
        ExecStart = "${lib.getExe unlock} serve";
        StateDirectory = "${id}/unlock";
        StateDirectoryMode = "0700";
        UMask = "0077";
        # It needs its folder, logind over D-Bus and nothing else
        CapabilityBoundingSet = "";
        DeviceAllow = "";
        DevicePolicy = "closed";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateNetwork = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectSystem = "strict";
        RestrictAddressFamilies = [ "AF_UNIX" ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
      };
    };

    # The lock screen's second question (shell/qml/Lock.qml). It asks for "auth" alone; the rest
    # denies, so that this service is good for nothing else
    security.pam.services."${id}-lock-phone".text = ''
      auth required ${exec} quiet quiet_log ${lib.getExe unlock} ask
      account required ${config.security.pam.package}/lib/security/pam_deny.so
      password required ${config.security.pam.package}/lib/security/pam_deny.so
      session required ${config.security.pam.package}/lib/security/pam_deny.so
    '';

    # The login tells that the password was typed since the start; "optional", so it never stands
    # in the way
    security.pam.services.greetd.rules.session."${id}-unlock" = {
      order = config.security.pam.services.greetd.rules.session.login.order + 50;
      control = "optional";
      modulePath = exec;
      args = [
        "quiet"
        "quiet_log"
        (lib.getExe unlock)
        "login"
      ];
    };
  };
}

# The service of the Strix app (packages/assistant): <id>-assistant as a user service that answers
# on $XDG_RUNTIME_DIR/<id>/assistant.sock (one JSON object per line) and shows the messages of the
# homelab. Where the homelab is stands in ~/.config/<id>/assistant.toml, not here: StrixOS knows no
# homelab. The sign-in, made in the Strix app, is kept in ~/.local/state/<id>/assistant.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.assistant;
in
{
  options.${branding.id}.assistant = {
    enable = lib.mkEnableOption "the service of the Strix app: its sign-in, its data and the messages of the homelab";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../../packages/assistant { };
      readOnly = true;
      description = "The service of the Strix app.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    systemd.user.services."${branding.id}-assistant" = {
      description = "The service of the Strix app: its data and the messages of the homelab";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        ExecStart = "${lib.getExe cfg.package} serve";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}

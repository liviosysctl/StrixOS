# The assistant (StrixPlan, strix/assistant.md): <id>-assistant as a user service that answers on
# $XDG_RUNTIME_DIR/<id>/assistant.sock (one JSON object per line), and `glados` in the terminal.
# Where the homelab is stands in ~/.config/<id>/assistant.toml, not here: StrixOS knows no homelab.
# The sign-in (`glados login`) is kept in ~/.local/state/<id>/assistant.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.assistant;
  assistant = pkgs.callPackage ../../packages/assistant { };
in
{
  options.${branding.id}.assistant = {
    enable = lib.mkEnableOption "the assistant: GLaDOS in the terminal and under Super A, and the messages of the staff";
    package = lib.mkOption {
      type = lib.types.package;
      default = assistant;
      readOnly = true;
      description = "The assistant with the command glados.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    systemd.user.services."${branding.id}-assistant" = {
      description = "The assistant: GLaDOS, the Strix app and the messages of the staff";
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

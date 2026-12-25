# The service of a job that changes the system (packages/tools, job.rs): as root, and it tells how
# it goes in /run. The switch it does never restarts it. Used by modules/core/tools.nix and, for
# what a phone may start, by modules/desktop/link.nix.
{ config, lib }:

description: tool: arguments: {
  inherit description;
  restartIfChanged = false;
  environment = config.nix.envVars // config.networking.proxy.envVars // { HOME = "/root"; };
  serviceConfig = {
    Type = "oneshot";
    ExecStart = "${lib.getExe tool} ${arguments}";
    # One that was killed could not say how it ended
    ExecStopPost = "${lib.getExe tool} --ended";
  };
}

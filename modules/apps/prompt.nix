# The prompt of zsh and bash, own ones (shell/terminal): one round pill with the name, the folder, what
# matters now (the branch, a shell inside another one, a failure on red) and the time, and the command
# behind it on the same line. In zsh the pill stands only at the newest prompt; one that is done shrinks
# to a small sign and its command. In bash the old pills stay. They take the colors of the terminal by
# number, so they follow the theme in shells that are open, over SSH too. The signs and the round ends
# need a Nerd Font, which Ghostty has; the text console gets plain words. A prompt set in ~/.zshrc or
# ~/.bashrc wins.
{
  config,
  lib,
  ...
}:

let
  inherit ((import ../../branding.nix)) id;
  init = prompt: ''
    if [[ $TERM != dumb ]]; then source ${prompt}; fi
  '';
in
# The ISO takes this file alone, without the switch of terminal.nix
lib.mkIf (config.${id}.apps.terminal.enable or true) {
  programs.bash.promptInit = lib.mkAfter (init ../../shell/terminal/prompt.bash);
  programs.zsh.promptInit = lib.mkIf config.programs.zsh.enable (
    lib.mkAfter (init ../../shell/terminal/prompt.zsh)
  );
}

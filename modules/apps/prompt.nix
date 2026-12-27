# The prompt of zsh and bash, own ones (shell/terminal): one filled bar with the time, the user, what
# matters now and the folder, and under it a small moon that shows how the last command went. In zsh
# the bar stands only at the newest prompt; one that is done shrinks to a stroke. They take the
# colors of the terminal by number, so they follow the theme in shells that are open, over SSH too.
# The signs in the bar need a Nerd Font, which Ghostty has; the text console gets a plain line.
# A prompt set in ~/.zshrc or ~/.bashrc wins.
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

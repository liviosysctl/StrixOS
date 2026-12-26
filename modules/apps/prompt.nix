# The prompt of zsh and bash, own ones (shell/terminal): the place, what matters around it, and a
# small moon that shows how the last command went. In zsh a prompt that is done shrinks to a stroke.
# They take the colors of the terminal by number, so they follow the theme in shells that are open,
# over SSH too, and need no font with symbols. A prompt set in ~/.zshrc or ~/.bashrc wins.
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

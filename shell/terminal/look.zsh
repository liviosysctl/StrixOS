# What one types in zsh and what the completion shows (modules/apps/terminal.nix). Colours go by number, as everywhere
# in the terminal (packages/theme-engine/src/terminal.rs): 5 is the colour of the picture, 4 its partner, 1 wrong,
# 2 what can be run, 3 text in quotes, 6 a switch, 8 what may be overlooked, 236 the ground of a chosen row.

# ---- while typing

# A command in green, its switches in cyan, red for what does not exist. Nothing is
# underlined: that a path is there shows when it completes.
typeset -gA ZSH_HIGHLIGHT_STYLES
ZSH_HIGHLIGHT_STYLES+=(
  default none
  unknown-token fg=1
  reserved-word fg=4
  command fg=2
  builtin fg=2
  function fg=2
  alias fg=2
  suffix-alias fg=2
  global-alias fg=2
  hashed-command fg=2
  precommand fg=2
  autodirectory fg=2
  arg0 fg=2
  path none
  path_prefix none
  single-hyphen-option fg=6
  double-hyphen-option fg=6
  single-quoted-argument fg=3
  double-quoted-argument fg=3
  dollar-quoted-argument fg=3
  back-quoted-argument none
  dollar-double-quoted-argument fg=6
  back-double-quoted-argument fg=6
  back-dollar-quoted-argument fg=6
  assign fg=4
  globbing fg=6
  history-expansion fg=6
  redirection fg=8
  commandseparator fg=8
  comment fg=8
)
# The part looked for with Up, a marked piece and what was just pasted
zle_highlight=(region:bg=236 isearch:fg=5,bold suffix:none paste:none special:fg=6)

[[ -n $NO_COLOR ]] && zle_highlight=(paste:none)

# ---- the completion

zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
# Kinds apart, each under its name
zstyle ':completion:*' group-name ''
zstyle ':completion:*' verbose yes
zstyle ':completion:*' list-dirs-first yes
zstyle ':completion:*' squeeze-slashes yes
if [[ -z $NO_COLOR ]]; then
  zstyle ':completion:*' list-separator '│'
  zstyle ':completion:*:descriptions' format '%F{4}%d%f'
  zstyle ':completion:*:corrections' format '%F{4}%d%f %F{8}%e wrong%f'
  zstyle ':completion:*:messages' format '%F{8}%d%f'
  zstyle ':completion:*:warnings' format '%F{8}Nothing fits%f'
  zstyle ':completion:*:default' select-prompt '%F{8}%p%f'
  zstyle ':completion:*:default' list-prompt '%F{8}%p%f'
  # Files as ls shows them, what a word means after it in the quiet grey, the chosen one lit
  zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS} '=(#b)([^│]#)│*=90=39' 'ma=48;5;236;1;35'
fi

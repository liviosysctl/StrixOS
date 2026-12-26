# The prompt of zsh (modules/apps/prompt.nix).
#
#   ~/projects/observatory/src  feat/rise ↑2  3 changed
#   ● git push
#
# The place comes first, with the project in the colour of the picture. Beside it stands only what matters now: the
# branch and how far it is from the remote, what is changed, a merge under way, an environment, a stopped job, and
# over SSH the name of the machine. The moon in front of the command is full when the last one went well and only a
# ring when it failed.
#
# What is over becomes a stroke: once Enter is pressed the prompt shrinks to "│ git push". A command that failed or
# took long leaves one line of its own under its output: "○ 101  12 s".
#
# Nothing on the way to the prompt starts a program: the branch is read from .git, and git counts the changes in the
# background and adds them when it is done. Colours go by number (packages/theme-engine/src/terminal.rs), so what is
# on the screen follows the theme, here and over SSH. NO_COLOR leaves them out; on the text console and without
# UTF-8 the signs are plain ones.
#
# A prompt set in ~/.zshrc wins: as soon as PROMPT is no longer this one, all of it steps aside.

# Without the line editor loaded, add-zle-hook-widget says nothing and does nothing
zmodload zsh/datetime zsh/system zsh/zle
autoload -Uz add-zsh-hook add-zle-hook-widget

typeset -gA _moon
# An invisible sign to know the own prompt by; Ghostty puts its marks around it
_moon[mark]='%{%}%{%}'

_moon_setup() {
  emulate -L zsh
  # Longer than this many seconds is worth a line
  _moon[slow]=5
  local charset=${${LC_ALL:-${LC_CTYPE:-$LANG}}:l}
  if [[ $TERM == linux || $charset != *utf*8* ]]; then
    _moon+=(full '*' new 'o' half '*' stroke '|' up '+' down '-' more '..')
  else
    _moon+=(full '●' new '○' half '◐' stroke '│' up '↑' down '↓' more '…')
  fi
  if [[ -z $NO_COLOR ]]; then
    _moon+=(accent '%F{5}' second '%F{4}' alert '%F{1}' faint '%F{8}' off '%f')
  else
    _moon+=(accent '' second '' alert '' faint '' off '')
  fi
  # Where this is, when it is not the machine in front of one: over SSH and in a container
  _moon[host]=
  [[ -n $SSH_CONNECTION || -e /run/systemd/container ]] && _moon[host]=${HOST%%.*}
}

# ---- git

# Sets root and dir, the folder of the working tree and that of git, or neither
_moon_find() {
  root=$PWD dir=
  while [[ ! -e $root/.git ]]; do
    [[ $root == (/|//) ]] && { root=; return 1 }
    root=${root:h}
  done
  dir=$root/.git
  if [[ -f $dir ]]; then
    dir=${${"$(<$dir)"#gitdir: }%%$'\n'*}
    [[ $dir == /* ]] || dir=$root/$dir
  fi
}

# What .git tells without git: the branch, and whether something is under way
_moon_head() {
  local head step
  [[ -r $1/HEAD ]] && head=$(<$1/HEAD)
  case $head in
    'ref: refs/heads/.invalid') _moon[branch]= ;;
    'ref: refs/heads/'*) _moon[branch]=${head#ref: refs/heads/} ;;
    ?*) _moon[branch]="at ${head[1,8]}" ;;
    *) _moon[branch]= ;;
  esac
  _moon[doing]=
  if [[ -d $1/rebase-merge ]]; then
    [[ -r $1/rebase-merge/end ]] && step=" $(<$1/rebase-merge/msgnum) of $(<$1/rebase-merge/end)"
    _moon[doing]=rebasing$step
    # HEAD hangs loose during a rebase; its name is written down
    [[ -r $1/rebase-merge/head-name ]] && _moon[branch]=${"$(<$1/rebase-merge/head-name)"#refs/heads/}
  elif [[ -d $1/rebase-apply ]]; then _moon[doing]=rebasing
  elif [[ -e $1/MERGE_HEAD ]]; then _moon[doing]=merging
  elif [[ -e $1/CHERRY_PICK_HEAD ]]; then _moon[doing]=picking
  elif [[ -e $1/REVERT_HEAD ]]; then _moon[doing]=reverting
  elif [[ -e $1/BISECT_LOG ]]; then _moon[doing]=bisecting
  fi
}

# Ends a count that still runs
_moon_drop() {
  local fd=$_moon[fd]
  [[ -n $fd ]] || return 0
  zle -F $fd 2>/dev/null
  exec {fd}<&-
  [[ -n $_moon[pid] ]] && kill $_moon[pid] 2>/dev/null
  _moon[fd]= _moon[pid]=
}

_moon_git() {
  local root dir
  _moon_drop
  if ! _moon_find; then
    _moon+=(root '' branch '' doing '' counts '')
    return
  fi
  # The counts of the last time stay until the new ones are there
  [[ $root == $_moon[root] ]] || _moon[counts]=
  _moon[root]=$root
  _moon_head $dir
  (( $+commands[git] )) || return
  # Read only, and nothing a repository brings along may run (core.fsmonitor)
  local fd
  exec {fd}< <(
    exec git --no-optional-locks -c core.fsmonitor=false -C $root status \
      --porcelain=v2 --branch --ignore-submodules=dirty 2>/dev/null
  )
  _moon[fd]=$fd _moon[pid]=$sysparams[procsubstpid] _moon[read]=
  zle -F $fd _moon_counted
}

# git wrote something, or is done
_moon_counted() {
  local part
  if sysread -i $1 part; then
    _moon[read]+=$part
    return
  fi
  local read=$_moon[read]
  _moon[pid]=
  _moon_drop
  _moon_count $read
  _moon_draw
  zle && zle .reset-prompt
}

_moon_count() {
  emulate -L zsh -o extended_glob
  local -a lines=(${(f)1}) match mbegin mend
  local -i ahead=0 behind=0
  local line out=
  for line in ${(M)lines:#\# *}; do
    case $line in
      '# branch.ab '*) ahead=${${line##*+}%% *} behind=${line##*-} ;;
      '# branch.head (detached)') ;;
      '# branch.head '*) [[ -z $_moon[doing] ]] && _moon[branch]=${line#\# branch.head } ;;
    esac
  done
  local -i clash=${#${(M)lines:#u *}} changed=${#${(M)lines:#[12] *}} new=${#${(M)lines:#\? *}}
  (( ahead )) && out+=" $_moon[up]$ahead"
  (( behind )) && out+=" $_moon[down]$behind"
  _moon[apart]=${out# }
  out=
  (( clash )) && out+="  $_moon[alert]$clash in conflict$_moon[off]"
  (( changed )) && out+="  $_moon[faint]$changed changed$_moon[off]"
  (( new )) && out+="  $_moon[faint]$new new$_moon[off]"
  _moon[counts]=${out#  }
}

# ---- the line

# Sets place: the folder with the project in it lit, short enough for $1 cells
_moon_place() {
  emulate -L zsh -o extended_glob
  local -i room=$1
  local full=$PWD before name after
  [[ $PWD == $HOME || $PWD == $HOME/* ]] && full="~${PWD#$HOME}"
  if [[ -n $_moon[root] && $_moon[root] != $HOME ]]; then
    after=${PWD#$_moon[root]}
    name=${_moon[root]:t}
    before=${full%/$name$after}/
    [[ $_moon[root] == / ]] && before= name=/ after=${PWD#/}
  else
    name=${full:t} after=
    before=${full%$name}
    [[ $full == / ]] && before= name=/
  fi
  # Too long: first the way to the project goes, then the middle of the way in it
  if (( ${#before} + ${#name} + ${#after} > room )) && [[ $before == */*/* ]]; then
    before=$_moon[more]/
  fi
  if (( ${#before} + ${#name} + ${#after} > room )) && [[ $after == /*/*/* ]]; then
    after=/$_moon[more]/${${after:h}:t}/${after:t}
    (( ${#before} + ${#name} + ${#after} > room )) && after=/$_moon[more]/${after:t}
  fi
  if (( ${#before} + ${#name} + ${#after} > room )); then
    before=
    (( ${#name} + ${#after} > room )) && name=${name[1,room-${#after}-1]}$_moon[more]
  fi
  place="$_moon[faint]${before//\%/%%}$_moon[off]"
  place+="%B$_moon[accent]${name//\%/%%}$_moon[off]%b${after//\%/%%}"
}

# Sets env: the environment that runs, by its name
_moon_env() {
  env=
  if [[ -n $VIRTUAL_ENV ]]; then
    env=${VIRTUAL_ENV_PROMPT:-${VIRTUAL_ENV:t}}
    [[ $env == .venv ]] && env=${VIRTUAL_ENV:h:t}
  elif [[ -n $CONDA_DEFAULT_ENV ]]; then env=$CONDA_DEFAULT_ENV
  elif [[ -n $IN_NIX_SHELL ]]; then
    env=${name:-nix}
    [[ $env == (nix-shell|nix-shell-env|shell) ]] && env=nix
    env=${env%-env}
  # `nix shell` says nothing but puts its programs first; an app that starts a terminal may do that too
  elif [[ $PATH == /nix/store/* ]] && (( SHLVL > 1 )); then env=nix
  fi
}

# Builds the prompt from what is known
_moon_draw() {
  emulate -L zsh -o extended_glob
  local -i room=$(( COLUMNS - 1 ))
  local env place line gap='  '
  local -a left right
  _moon_env
  (( EUID == 0 )) && left+=("%B$_moon[alert]root$_moon[off]%b")
  [[ -n $_moon[host] ]] && left+=("%B$_moon[second]${_moon[host]//\%/%%}$_moon[off]%b")
  if [[ -n $_moon[branch] ]]; then
    local branch=$_moon[branch]
    local -i most=$(( COLUMNS / 3 ))
    (( ${#branch} > most )) && branch=${branch[1,most-1]}$_moon[more]
    right+=("$_moon[second]${branch//\%/%%}$_moon[off]${_moon[apart]:+ $_moon[accent]$_moon[apart]$_moon[off]}")
  fi
  [[ -n $_moon[doing] ]] && right+=("$_moon[alert]$_moon[doing]$_moon[off]")
  [[ -n $_moon[counts] ]] && right+=("$_moon[counts]")
  [[ -n $env ]] && right+=("$_moon[faint]in$_moon[off] ${env//\%/%%}")
  (( $#jobstates == 1 )) && right+=("$_moon[faint]1 job$_moon[off]")
  (( $#jobstates > 1 )) && right+=("$_moon[faint]$#jobstates jobs$_moon[off]")
  [[ -w $PWD ]] || right+=("$_moon[faint]read only$_moon[off]")
  # What does not fit goes, from the right; the place keeps at least a third
  local -i used
  while true; do
    # What it looks like, without the colours
    line=${(%):-${(j:  :)left}${(j:  :)right}}
    line=${line//$'\e'\[[0-9;]#m}
    used=$(( ${(m)#line} + 2 * (($#left > 0) + ($#right > 0)) ))
    (( used <= room * 2 / 3 || $#right <= 1 )) && break
    right[-1]=()
  done
  _moon_place $(( room - used > 12 ? room - used : 12 ))
  local moon="$_moon[accent]$_moon[full]$_moon[off]"
  case $_moon[went] in
    failed) moon="$_moon[alert]$_moon[new]$_moon[off]" ;;
    stopped) moon="$_moon[accent]$_moon[half]$_moon[off]" ;;
  esac
  local -a parts=(${(j:  :)left} $place ${(j:  :)right})
  PROMPT="$_moon[mark]$_moon[air]${(j:  :)parts}"$'\n'"$moon "
  # Where the prompt is expanded, the name of a branch or a folder must not run as a command
  [[ -n $_moon[subst] ]] && PROMPT=${PROMPT//(#m)[\$\`\\]/\\$MATCH}
  PROMPT2="$_moon[faint]$_moon[stroke]$_moon[off] "
}

# ---- before and after a command

_moon_preexec() {
  emulate -L zsh -o extended_glob
  _moon[began]=$EPOCHREALTIME
  # Not the time one spent reading, writing or in another shell
  local -a words=(${(z)3})
  while [[ $words[1] == (sudo|env|command|exec|noglob|nice|-*|*=*) ]]; do shift words || break; done
  case ${words[1]:t} in
    man|less|more|bat|cat|vi|vim|nvim|nano|hx|emacs|ssh|mosh|su|sudo|*sh|tmux|screen|top|htop|btop|watch|fzf|lazygit|\
    python*|node|gdb|claude|tail|journalctl|*-monitor|*-store) _moon[reads]=1 ;;
    git) [[ $words[2] == (log|diff|show|blame|reflog|add|commit|rebase|help) ]] && _moon[reads]=1 ;;
    nix) [[ $words[2] == (shell|develop|repl) ]] && _moon[reads]=1 ;;
    systemctl) [[ $words[2] == (status|cat|list*|show) ]] && _moon[reads]=1 ;;
  esac
}

# Sets word and went for the way a command ended
_moon_word() {
  went=failed word=$1
  case $1 in
    0 | 141) went= word= ;;              # 141: a pager was left before the end
    126) word='126 not allowed' ;;
    127) word='127 not found' ;;
    130) went=stopped word=stopped ;;
    146 | 147 | 148) went= word= ;;      # put aside with Ctrl Z; the prompt counts it
    <129-192>) word="$1 ${signals[$1-127]:l}" ;;
  esac
}

# Sets lasted: 4.2 s, 3 min 12 s, 2 h 04 min
_moon_lasted() {
  local -i tenths=$(( $1 * 10 )) whole=$(( $1 ))
  if (( whole < 10 )); then lasted="$whole.$(( tenths % 10 )) s"
  elif (( whole < 60 )); then lasted="$whole s"
  elif (( whole < 3600 )); then lasted="$(( whole / 60 )) min $(( whole % 60 )) s"
  else lasted="$(( whole / 3600 )) h ${(l:2::0:)$(( whole % 3600 / 60 ))} min"
  fi
}

_moon_precmd() {
  local -i code=$?
  [[ -o prompt_subst ]] && _moon[subst]=1 || _moon[subst]=
  emulate -L zsh -o extended_glob
  if [[ -n $_moon[shown] && $PROMPT != *$_moon[mark]* ]]; then
    # Somebody set a prompt of their own
    add-zsh-hook -d precmd _moon_precmd
    add-zsh-hook -d preexec _moon_preexec
    _moon_drop
    unset '_moon[shown]'
    return
  fi
  local went word lasted line
  if [[ -n $_moon[began] ]]; then
    _moon_word $code
    local -F took=$(( EPOCHREALTIME - _moon[began] ))
    [[ -z $_moon[reads] ]] && (( took >= _moon[slow] )) && _moon_lasted $took
    if [[ -n $word || -n $lasted ]]; then
      line="$_moon[second]$_moon[full]$_moon[off]"
      [[ $went == failed ]] && line="$_moon[alert]$_moon[new] $word$_moon[off]"
      [[ $went == stopped ]] && line="$_moon[second]$_moon[half]$_moon[off] $_moon[faint]$word$_moon[off]"
      [[ -n $lasted ]] && line+="${word:+ } $_moon[faint]$lasted$_moon[off]"
      # zsh filled the line with spaces before (PROMPT_SP), which would break it when the window gets narrower
      print -rP -- $'\r\e[K'$line
    fi
  fi
  _moon[began]= _moon[reads]= _moon[shrunk]= _moon[went]=$went
  _moon_git
  # A line of air above, but not at the top of a new window
  _moon[air]=${_moon[shown]:+$'\n'}
  _moon[shown]=1
  _moon_draw
}

# The prompt that is done becomes a stroke
_moon_shrink() {
  [[ $PROMPT == *$_moon[mark]* ]] || return 0
  _moon[shrunk]=1
  # What was only suggested was not typed
  [[ -n $WIDGET ]] && POSTDISPLAY=
  local start= end=
  # The marks of Ghostty, so that its keys still jump from prompt to prompt
  (( $+_ghostty_state )) && start=$'%{\e]133;A;cl=line\a%}' end=$'%{\e]133;B\a%}'
  PROMPT="$start$_moon[mark]$_moon[air]$_moon[accent]$_moon[stroke]$_moon[off] $end"
  zle .reset-prompt
}

_moon_finish() { [[ $CONTEXT == start ]] && _moon_shrink }

# After Ctrl C zsh calls no precmd: the prompt is still the stroke when the next line begins
_moon_begin() {
  [[ $CONTEXT == start && -n $_moon[shrunk] ]] || return 0
  _moon_precmd
  (( $+_ghostty_state )) && PROMPT=$'%{\e]133;A;cl=line\a%}'$PROMPT$'%{\e]133;B\a%}'
  zle .reset-prompt
}

_moon_setup
add-zsh-hook preexec _moon_preexec
add-zsh-hook precmd _moon_precmd
# First, so that it sees how the command ended whatever other hooks do
precmd_functions=(_moon_precmd ${precmd_functions:#_moon_precmd})
add-zle-hook-widget line-init _moon_begin
add-zle-hook-widget line-finish _moon_finish
zle -N _moon_shrink
# Ctrl C on a half written line leaves a stroke as well, unless somebody has a trap of their own
if (( ! $+functions[TRAPINT] )); then
  TRAPINT() {
    zle && zle _moon_shrink
    return $(( 128 + $1 ))
  }
fi

# The prompt of zsh (modules/apps/prompt.nix).
#
#   ( ada ▶ ~/projects/observatory ▶▶▶ feat/rise ↑2  3  14:32 ) git push
#
# One pill, and the command behind it on the same line: the name on the colour of the picture (over SSH with the
# machine), the folder on the colour of the text, three narrow points, and on a dark plate what matters now: a shell
# inside another one, an environment, a stopped job, the branch with how far it is from the remote and how many files
# are changed, how long the last command took, the time. What went wrong stands at the end, on red. Where the command
# would have too little room, the pill gets shorter, and at last the command goes to a line of its own.
#
# There is one pill, at the lowest place. Once Enter is pressed the prompt shrinks to "❯ git push", and an empty line
# leaves nothing. No line is left empty.
#
# Nothing on the way to the prompt starts a program: the branch is read from .git, and git counts the changes in the
# background and adds them when it is done. Colours go by number (packages/theme-engine/src/terminal.rs), so what is
# on the screen follows the theme, here and over SSH. The signs are those of a Nerd Font. With NO_COLOR, on the text
# console and without UTF-8 there is no pill: the same parts stand there in plain signs.
#
# A prompt set in ~/.zshrc wins: as soon as PROMPT is no longer this one, all of it steps aside.

# Without the line editor loaded, add-zle-hook-widget says nothing and does nothing
zmodload zsh/datetime zsh/system zsh/zle
autoload -Uz add-zsh-hook add-zle-hook-widget

typeset -gA _moon

_moon_setup() {
  emulate -L zsh
  # Longer than this many seconds is worth telling
  _moon[slow]=3
  # So many cells the command has at least behind the pill
  _moon[space]=36
  local charset=${${LC_ALL:-${LC_CTYPE:-$LANG}}:l}
  if [[ $TERM == linux || $charset != *utf*8* ]]; then
    _moon+=(small '>' stroke '|' up '+' down '-' more '..' bar '')
  else
    _moon+=(small '❯' stroke '│' up '↑' down '↓' more '…' bar 1)
  fi
  if [[ -z $NO_COLOR ]]; then
    _moon+=(accent '%F{5}' second '%F{4}' alert '%F{1}' faint '%F{8}' off '%f')
  else
    _moon+=(accent '' second '' alert '' faint '' off '' bar '')
  fi
  # Where this is, when it is not the machine in front of one: over SSH and in a container
  _moon[host]=
  [[ -n $SSH_CONNECTION || -e /run/systemd/container ]] && _moon[host]=${HOST%%.*}
  _moon[user]=$USERNAME
  if [[ -n $_moon[bar] ]]; then
    # The round ends and the point, and what stands in front of a part: the system or a machine far away, a shell,
    # stopped jobs, a branch, a pen, an hourglass, a clock, a lock, two ways that meet, a cross
    _moon+=(
      points '4 6 5' begin $'' joint $'' end $'' sign $'\U000f1105' locked $'  '
      .level $'  ' .jobs $'  ' .branch $'  ' .changed $'  ' .lasted $'  '
      .time $'  ' .clash $'  ' .failed $'  '
    )
    [[ -n $_moon[host] ]] && _moon[sign]=$'\U000f048b'
  else
    _moon+=(
      locked 'read only ' .level 'shell ' .jobs 'jobs ' .branch '' .changed 'changed ' .lasted '' .time ''
      .clash 'in conflict ' .failed 'failed '
    )
  fi

  # The prompt itself never changes: it names what _moon_draw has made, and _moon_turn looks at the window before zsh
  # does. Ghostty and kitty find a prompt by its marks (OSC 133). Over SSH and in a shell inside another one nobody else
  # sets them.
  local begin= end= more=
  _moon[marks]= _moon[newline]=$'\n'
  if [[ $TERM == xterm-(ghostty|kitty) ]]; then
    _moon[newline]=$'\n%{\e]133;P;k=s\a%}'
    if (( ! $+_ghostty_state && ! $+_ksi_state )); then
      _moon[marks]=1
      begin=$'%{\e]133;A;cl=line\a%}' more=$'%{\e]133;P;k=s\a%}' end=$'%{\e]133;B\a%}'
    fi
    # Ghostty would blank the prompt by itself when the window changes, and with a command that goes over several lines
    # it takes the prompt above for a part of it. _moon_turn clears what is ours, so Ghostty is told not to.
    [[ $TERM == xterm-ghostty ]] && begin=$'%{\e]133;A;redraw=0;cl=line\a%}'
  fi
  # Whether the terminal breaks its lines anew when the window gets another width
  _moon[flows]=
  if [[ -n $TMUX || $TERM == tmux* ]]; then _moon[flows]=tmux
  elif [[ $TERM == xterm-ghostty ]]; then _moon[flows]=ghostty
  fi
  PROMPT=$begin'${_moon[$((_moon_turn()))]-}${_moon[prompt]}'$end
  PROMPT2=$more'${_moon[$((_moon_turn()))]-}${_moon[next]}'$end
  _moon[next]="$_moon[faint]$_moon[stroke]$_moon[off] "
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
    _moon+=(root '' branch '' doing '' apart '' changed '' clash '')
    return
  fi
  # The counts of the last time stay until the new ones are there
  [[ $root == $_moon[root] ]] || _moon+=(apart '' changed '' clash '')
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
  # Under a command of several lines the pill is gone already. And what somebody is typing must not jump aside: then
  # the next prompt has it.
  [[ -n $_moon[shrunk] || -n $_moon[left] ]] && return
  local before=$_moon[prompt]
  _moon_draw
  [[ $_moon[prompt] == $before ]] || { zle && zle _moon_again }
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
  local -i clash=${#${(M)lines:#u *}} changed=${#${(M)lines:#[12\?] *}}
  (( ahead )) && out+=" $_moon[up]$ahead"
  (( behind )) && out+=" $_moon[down]$behind"
  _moon[apart]=$out _moon[changed]=${changed:#0} _moon[clash]=${clash:#0}
}

# ---- the pill

# Sets before, name and after: the folder in three, with the project in the middle
_moon_place() {
  emulate -L zsh -o extended_glob
  local full=$PWD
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
}

# Makes them fit into $1 cells
_moon_shorten() {
  emulate -L zsh -o extended_glob
  local -i room=$1
  # First the way to the project goes, then the middle of the way in it
  if (( ${(m)#before} + ${(m)#name} + ${(m)#after} > room )) && [[ $before == */*/* ]]; then
    before=$_moon[more]/
  fi
  if (( ${(m)#before} + ${(m)#name} + ${(m)#after} > room )) && [[ $after == /*/*/* ]]; then
    after=/$_moon[more]/${${after:h}:t}/${after:t}
    (( ${(m)#before} + ${(m)#name} + ${(m)#after} > room )) && after=/$_moon[more]/${after:t}
  fi
  (( ${(m)#before} + ${(m)#name} + ${(m)#after} > room )) && before=
  # At last only the folder one is in, as much of it as there is room for
  (( ${(m)#name} + ${(m)#after} > room )) && [[ -n $after ]] && name=${after:t} after=
  if (( ${(m)#name} > room )); then
    while (( ${(m)#name} > room - $#_moon[more] )); do name=${name[1,-2]}; done
    name+=$_moon[more]
  fi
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

# Leaves of part what fits into $1 cells and sets room, what is left of them for the folder. It fails when the folder
# or the branch would get too short, and with $2 it takes them as short as they have to be.
_moon_fit() {
  local -i wide=$(( ${(m)#before} + ${(m)#name} + ${(m)#after} + ${(m)#lock} )) used=7 plate=0 least
  local key
  local -A cells
  [[ -n $_moon[bar] ]] || used=2
  for key in ${(k)part}; do
    [[ -n $part[$key] ]] || continue
    # The gap beside it; behind the pill what went wrong has a joint too
    cells[$key]=$(( ${(m)#part[$key]} + 2 ))
    [[ -n $_moon[bar] && $key == red ]] && (( cells[$key] += 1 ))
    (( used += cells[$key] ))
    [[ $key == (name|red|user) ]] || (( plate++ ))
  done
  # The three points, and the joint to the plate
  points=
  [[ -n $_moon[bar] ]] && (( plate )) && points=3 && (( used += 4 ))
  # The folder keeps a third, or its last part
  least=$(( $1 / 3 > 14 ? $1 / 3 : 14 ))
  (( wide > least )) && wide=least
  for key in changed lasted name time points jobs level env user doing; do
    (( used + wide <= $1 )) && break
    if [[ $key == points ]]; then
      [[ -n $points ]] && points= && (( used -= 3 ))
      continue
    fi
    [[ -n $part[$key] ]] || continue
    (( used -= cells[$key] ))
    part[$key]=
    [[ $key == (name|user) ]] || (( plate-- ))
    (( plate == 0 )) && [[ -n $_moon[bar] ]] && (( used -= ${points:-0} + 1 )) && points=
  done
  (( used + wide > $1 && wide > 14 )) && wide=$(( $1 - used > 14 ? $1 - used : 14 ))
  if (( used + wide > $1 )) && [[ -n $part[branch] ]]; then
    # Of the name of the branch at least eight cells, and how far it is from the remote
    local -i less=$(( used + wide - $1 + ${(m)#_moon[more]} ))
    local branch=${part[branch]%"$_moon[apart]"}
    if (( ${(m)#branch} - less >= ${(m)#_moon[.branch]} + 8 )); then
      part[branch]=${branch[1,-less-1]}$_moon[more]$_moon[apart]
      (( used -= less - ${(m)#_moon[more]} ))
    elif [[ -z $2 ]]; then return 1
    else
      (( used -= cells[branch] ))
      part[branch]=
      [[ -n $_moon[bar] ]] && (( used -= 1 ))
    fi
  fi
  if (( used + wide > $1 )); then
    [[ -n $2 ]] || return 1
    for key in red host; do
      (( used + 3 <= $1 )) && break
      [[ -n $part[$key] ]] && (( used -= cells[$key] )) && part[$key]=
    done
  fi
  room=$(( $1 - used - ${(m)#lock} ))
  (( room > 0 )) || room=1
}

# Builds the prompt from what is known
_moon_draw() {
  emulate -L zsh -o extended_glob
  local -A part all
  local -i room columns=$COLUMNS
  local env before name after now points lock red line key small="$_moon[accent]$_moon[small]$_moon[off] "
  strftime -s now %H:%M $EPOCHSECONDS
  _moon_env
  _moon_place
  part=(
    time $now env "$env" doing "$_moon[doing]" changed "$_moon[changed]" lasted "$_moon[lasted]"
    clash "$_moon[clash]" failed "$_moon[failed]"
  )
  [[ -n $_moon[branch] ]] && part[branch]=$_moon[branch]$_moon[apart]
  (( SHLVL > 1 )) && part[level]=$SHLVL
  (( $#jobstates )) && part[jobs]=$#jobstates
  # A name may hold anything; what would steer the terminal is left out
  for key in ${(k)part}; do
    [[ -n $part[$key] ]] && part[$key]=$_moon[.$key]${part[$key]//[[:cntrl:]]}
  done
  before=${before//[[:cntrl:]]} name=${name//[[:cntrl:]]} after=${after//[[:cntrl:]]}
  # Both stand on red, as one
  part[red]=${part[clash]}${${part[clash]:+${part[failed]:+  }}}$part[failed]
  unset 'part[clash]' 'part[failed]'
  # The name goes first where there is little room, but not over SSH, and not that of the one who may do everything
  if [[ -n $_moon[host] ]]; then part+=(host "$_moon[host]" user "$_moon[user]@")
  elif (( EUID == 0 )); then part[host]=$_moon[user]
  else part[name]=$_moon[user]
  fi
  [[ -w $PWD ]] || lock=$_moon[locked]

  # Beside the command, or over it when that would leave too little of both
  all=("${(@kv)part}")
  _moon[over]=0
  if ! _moon_fit $(( columns - _moon[space] - 1 )); then
    part=("${(@kv)all}") _moon[over]=1
    _moon_fit $(( columns - 1 )) 1
  fi
  _moon_shorten $room
  # For a prompt a % is the beginning of something
  part=("${(@kv)part//\%/%%}")
  before=${before//\%/%%} name=${name//\%/%%} after=${after//\%/%%}

  local who=$part[user]$part[host]$part[name]
  local -a plate
  for key in level env jobs branch doing changed lasted time; do
    [[ -n $part[$key] ]] && plate+=("$part[$key]")
  done
  if [[ -n $_moon[bar] ]]; then
    local joint=$_moon[joint] last=255
    line="%F{5}$_moon[begin]%K{5}%F{16}%B$_moon[sign] ${who:+ $who }%b%F{5}%K{255}$joint"
    line+="%F{16} $lock$before%B$name%b$after "
    if (( $#plate )); then
      for key in ${points:+${=_moon[points]}}; do
        line+="%F{$last}%K{$key}$joint" last=$key
      done
      line+="%F{$last}%K{17}$joint%F{255} ${(j:  :)plate} " last=17
    fi
    [[ -n $part[red] ]] && line+="%F{$last}%K{160}$joint%F{255}%B $part[red] %b" last=160
    line+="%k%F{$last}$_moon[end]%f "
  else
    line=${who:+$who  }$_moon[accent]%B$lock$before$name$after%b$_moon[off]
    (( $#plate )) && line+="  ${(j:  :)plate}"
    [[ -n $part[red] ]] && line+="  $_moon[alert]$part[red]$_moon[off]"
    line+=' '
    (( _moon[over] )) || line+=$small
  fi

  # How many cells stand in front of the command, and in the line over it
  _moon[wide]=${(m)#${${(%)line}//$'\e'(\[[0-9;]#[a-zA-Z]|\(B)}//$'\x0f'}
  if (( _moon[over] )); then
    _moon+=(over $(( _moon[wide] - 1 )) wide 2)
    line=${line% }$_moon[newline]$small
  fi
  _moon[prompt]=$line _moon[drawn]=$columns
}

# ---- another width of the window

# Sets rows: how many lines there are above the cursor in a window of $1 columns, and cells: where it stands in the
# text of its own line
_moon_rows() {
  local -a lines=("${(@f)_moon[left]}")
  local -i wide=$_moon[wide] index
  local row
  rows=0
  if [[ -n $_moon[within] ]]; then wide=2
  elif (( _moon[over] )); then rows=$(( (_moon[over] - 1) / $1 + 1 ))
  fi
  for (( index = 1; index <= $#lines; index++ )); do
    row=${(l:$wide:)}$lines[index] wide=0
    while [[ $row == *$'\t'* ]]; do
      row=${row/$'\t'/${(l:8 - ${(m)#row%%$'\t'*} % 8:)}}
    done
    if (( index < $#lines )); then (( rows += (${(m)#row} ? ${(m)#row} - 1 : 0) / $1 + 1 ))
    else (( rows += (cells = ${(m)#row}) / $1 ))
    fi
  done
}

# zsh asks for this whenever it is about to show the prompt. When the window has another width it goes up as many lines
# as there were before and clears what follows. But the terminal has broken the lines anew by then: a narrower window
# would keep a rest of the pill, and a wider one would lose lines that are not ours. So what is ours is cleared here,
# the cursor goes where zsh believes it to be, and the pill is made for the new width.
_moon_turn() {
  emulate -L zsh -o extended_glob
  # While somebody drags the window the next width may come at any point in here
  local -i columns=$COLUMNS
  if [[ -n $_moon[live] ]] && (( columns != _moon[cols] )); then
    if [[ -n $_moon[flows] ]]; then
      local -i rows was cells
      _moon_rows $_moon[cols]
      was=rows
      _moon_rows $columns
      # In tmux it stays behind the last cell of a line that is full, where others go to the next one
      if [[ $_moon[flows] == tmux && $_moon[right] == (|$'\n') ]] &&
        (( cells && cells % columns == 0 && cells % _moon[cols] )); then
        (( rows -= 1 ))
      fi
      # If it did, zsh has shown the prompt anew already
      (( COLUMNS == columns )) && print -rn -- ${${rows:#0}:+$'\e['${rows}A}$'\r\e[J'${(pl:$was::\n:)}
    fi
    _moon[cols]=$COLUMNS
  fi
  [[ -z $_moon[shrunk] ]] && (( COLUMNS != _moon[drawn] )) && _moon_draw
  (( 0 ))
}
functions -M _moon_turn 0 0

# What stands around the cursor, for the day the window changes
_moon_typed() {
  local right=$RBUFFER$POSTDISPLAY
  _moon+=(left "$LBUFFER" right "${right[1]}")
}

_moon_again() {
  emulate -L zsh -o prompt_subst
  zle .reset-prompt
}

# ---- before and after a command

_moon_preexec() {
  emulate -L zsh -o extended_glob
  _moon[began]=$EPOCHREALTIME
  [[ -n $_moon[marks] ]] && print -n '\e]133;C\a'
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

# Sets failed for the way a command ended
_moon_failed() {
  case $1 in
    # 130: Ctrl C, 141: a pager was left before the end, 146 to 148: put aside with Ctrl Z, which counts as a job
    0 | 130 | 141 | 146 | 147 | 148) _moon[failed]= ;;
    <129-192>) _moon[failed]=${signals[$1-127]:l} ;;
    *) _moon[failed]=$1 ;;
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
  if [[ $PROMPT != *_moon_turn* ]]; then
    # Somebody set a prompt of their own
    add-zsh-hook -d precmd _moon_precmd
    add-zsh-hook -d preexec _moon_preexec
    add-zsh-hook -d zshexit _moon_leave
    _moon_drop
    _moon[live]=
    [[ $PROMPT == *['$`']* ]] || unsetopt prompt_subst
    return
  fi
  setopt prompt_subst
  _moon_next $code
}

_moon_next() {
  emulate -L zsh -o extended_glob
  local lasted
  _moon[failed]= _moon[lasted]=
  if [[ -n $_moon[began] ]]; then
    _moon_failed $1
    local -F took=$(( EPOCHREALTIME - _moon[began] ))
    [[ -z $_moon[reads] ]] && (( took >= _moon[slow] )) && _moon_lasted $took
    _moon[lasted]=$lasted
    [[ -n $_moon[marks] ]] && print -n "\e]133;D;$1\a"
  fi
  # Ctrl D with a job that is stopped: zsh stays, and says so on the line under the pill
  if [[ -n $_moon[live] ]] && (( COLUMNS > 40 )) && ! zle; then
    print -n "\e[$(( _moon[over] ? 3 : 2 ))A\e[$(( _moon[over] ? 2 : 1 ))M\e[B"
  fi
  _moon+=(began '' reads '' shrunk '' live '' left '')
  _moon_git
  _moon_draw
}

# The prompt that is done becomes a small sign
_moon_shrink() {
  emulate -L zsh -o prompt_subst
  [[ $PROMPT == *_moon_turn* ]] || return 0
  _moon+=(shrunk 1 live '')
  # What was only suggested was not typed
  [[ -n $WIDGET ]] && POSTDISPLAY=
  if [[ $CONTEXT == start && $BUFFER != *[^[:space:]]* ]]; then
    # Nothing was typed, so nothing stays: the next pill comes where this one was. After Enter both reach the screen as
    # one picture (mode 2026).
    [[ $KEYS == [$'\r\n'] ]] && _moon[held]=1 && print -n '\e[?2026h'
    # With a blank in the line zsh has nothing left to clear
    BUFFER=' ' _moon[prompt]=
    zle .reset-prompt
    zle -R
    # zsh goes to the next line now, which is one too far. It does not know about this way back.
    print -n '\e[A'
    return
  fi
  _moon[prompt]="$_moon[accent]$_moon[small]$_moon[off] "
  zle .reset-prompt
}

_moon_finish() {
  if [[ $CONTEXT == start ]]; then _moon_shrink
  else _moon[live]=
  fi
}

_moon_begin() {
  _moon[within]=
  [[ $CONTEXT == cont ]] && _moon[within]=1
  # After Ctrl C zsh calls no precmd: the prompt is still the small sign when the next line begins
  if [[ $CONTEXT == start && -n $_moon[shrunk] ]]; then
    _moon_precmd
    zle _moon_again
  fi
  [[ $CONTEXT == (start|cont) ]] && _moon+=(live 1 cols $COLUMNS left "$LBUFFER" right '')
  if [[ -n $_moon[held] ]]; then
    _moon[held]=
    zle -R
    print -n '\e[?2026l'
  fi
}

# Ctrl D ends the line without a word to the line editor, so the pill is still there: over it when the shell ends
_moon_leave() {
  [[ $PROMPT == *_moon_turn* && -n $_moon[live] && -z $_moon[within] ]] || return 0
  print -n "\e[$(( _moon[over] ? 2 : 1 ))A\e[J"
}

setopt prompt_subst
_moon_setup
add-zsh-hook preexec _moon_preexec
add-zsh-hook precmd _moon_precmd
add-zsh-hook zshexit _moon_leave
# First, so that it sees how the command ended whatever other hooks do
precmd_functions=(_moon_precmd ${precmd_functions:#_moon_precmd})
add-zle-hook-widget line-init _moon_begin
add-zle-hook-widget line-finish _moon_finish
add-zle-hook-widget line-pre-redraw _moon_typed
zle -N _moon_shrink
zle -N _moon_again
# Ctrl C on a half written line leaves the small sign as well, unless somebody has a trap of their own
if (( ! $+functions[TRAPINT] )); then
  TRAPINT() {
    zle && zle _moon_shrink
    return $(( 128 + $1 ))
  }
fi

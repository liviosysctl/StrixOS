# The prompt of zsh (modules/apps/prompt.nix).
#
#   ░▒▓ 14:32 ▶ ada ▶▶ feat/rise ↑2  3 changed ▶ ~/projects/observatory/src ▶
#   ● git push
#
# One filled bar with pointed joints: the time, over SSH the machine, the user, then what matters now (a shell inside
# another one, an environment, a stopped job, the branch and how far it is from the remote, what is changed, the
# version of the project, a conflict) and at the end the folder, on the colour of the picture. The moon in front of the
# command is full when the last one went well and only a ring when it failed.
#
# There is one bar, at the lowest place. Once Enter is pressed the prompt shrinks to "│ git push", and an empty line
# leaves nothing. A command that failed or took long leaves one line of its own under its output: "○ 101  12 s".
#
# Nothing on the way to the prompt starts a program: the branch is read from .git, and git counts the changes in the
# background and adds them when it is done. Colours go by number (packages/theme-engine/src/terminal.rs), so what is
# on the screen follows the theme, here and over SSH. The signs are those of a Nerd Font. With NO_COLOR, on the text
# console and without UTF-8 there is no bar: the same parts stand in one line, in plain signs.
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
  _moon[slow]=3
  local charset=${${LC_ALL:-${LC_CTYPE:-$LANG}}:l}
  if [[ $TERM == linux || $charset != *utf*8* ]]; then
    _moon+=(full '*' new 'o' half '*' stroke '|' up '+' down '-' more '..' bar '')
  else
    _moon+=(full '●' new '○' half '◐' stroke '│' up '↑' down '↓' more '…' bar 1)
  fi
  if [[ -z $NO_COLOR ]]; then
    _moon+=(accent '%F{5}' second '%F{4}' alert '%F{1}' faint '%F{8}' off '%f')
  else
    _moon+=(accent '' second '' alert '' faint '' off '' bar '')
  fi
  if [[ -n $_moon[bar] ]]; then
    # The joints, and what stands in front of a part: the system and a clock, a way out and a screen, an address,
    # a person, a shell, a branch, a parcel, a lock
    _moon+=(
      fade '░▒▓' joint $'\ue0b0' thin $'\ue0b1'
      .time $'\U000f1105  \uf017  ' .host $'\U000f1616  \U000f0379  ' .address $'\U000f0a5f  '
      .user $'\uf2bd  ' .level $'\uf489  ' .branch $'\uf126  ' .version $'\uf487  ' .env '' locked $'\ue672  '
    )
  else
    _moon+=(.time '' .host '' .address '' .user '' .level 'shell ' .branch '' .version '' .env 'in ' locked 'read only')
  fi
  # Ghostty and kitty find a prompt by its marks (OSC 133) and take it away before a window that gets narrower breaks
  # it. Over SSH and in a shell inside another one nobody else sets them.
  _moon[marks]=
  [[ $TERM == xterm-(ghostty|kitty) ]] && (( ! $+_ghostty_state && ! $+_ksi_state )) && _moon[marks]=1
  # Where this is, when it is not the machine in front of one: over SSH and in a container
  _moon[host]= _moon[address]=
  [[ -n $SSH_CONNECTION || -e /run/systemd/container ]] && _moon[host]=${HOST%%.*}
  local -a ends=(${=SSH_CONNECTION})
  [[ $ends[3] == <->.<->.<->.<-> ]] && _moon[address]=$ends[3]
  _moon[user]=$USERNAME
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
    _moon+=(root '' branch '' doing '' apart '' changed '' new_files '' clash '')
    return
  fi
  # The counts of the last time stay until the new ones are there
  [[ $root == $_moon[root] ]] || _moon+=(apart '' changed '' new_files '' clash '')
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
  local before=$_moon[line]
  _moon_count $read
  # Under a command of several lines the bar is gone already
  [[ -n $_moon[shrunk] ]] && return
  local shown=$PROMPT
  _moon_draw
  # Nothing new: what stands there stays, with the marks it has
  [[ $_moon[line] == $before ]] && { PROMPT=$shown; return }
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
  _moon[apart]=$out _moon[changed]= _moon[new_files]= _moon[clash]=
  (( changed )) && _moon[changed]="$changed changed"
  (( new )) && _moon[new_files]="$new new"
  (( clash )) && _moon[clash]="$clash in conflict"
}

# ---- the bar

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

# Sets version: what the project in this folder says of itself. Only the beginning of the file is read.
_moon_version() {
  emulate -L zsh -o extended_glob
  local file text rest
  version=
  for file in $PWD/{Cargo.toml,package.json,pyproject.toml}; do
    [[ -f $file && -r $file ]] || continue
    sysread -s 8192 text < $file || return 0
    if [[ $file == *.json ]]; then
      rest=${text#*\"version\"[[:space:]]#:[[:space:]]#\"}
    else
      text=${${text#*\[(package|project)\]}%%$'\n'\[*}
      rest=${text#*$'\n'version[[:space:]]#=[[:space:]]#\"}
    fi
    [[ $rest != $text && ${rest%%\"*} == [0-9A-Za-z.+-]## ]] && version=v${rest%%\"*}
    return 0
  done
}

# Adds the texts $3... to line, on the ground $1 in the ink $2. last is the ground before.
_moon_fill() {
  local -a texts=(${@[3,-1]})
  (( $#texts )) || return 0
  if [[ -n $last ]]; then line+="%F{$last}%K{$1}$_moon[joint]"
  else line="%F{$1}$fade%K{$1}"
  fi
  line+="%F{$2} ${(j:  :)texts} "
  last=$1
}

# Builds the prompt from what is known
_moon_draw() {
  emulate -L zsh -o extended_glob
  local -i room=$(( COLUMNS - 1 )) used need
  local -A part
  local env version before name after now key line last fade=$_moon[fade]
  strftime -s now %H:%M $EPOCHSECONDS
  _moon_env
  _moon_version
  _moon_place
  part=(
    time $now host "$_moon[host]" address "$_moon[address]" user "$_moon[user]" env "$env" version "$version"
    branch "$_moon[branch]" doing "$_moon[doing]" changed "$_moon[changed]" new "$_moon[new_files]" clash "$_moon[clash]"
  )
  (( SHLVL > 1 )) && part[level]=$SHLVL
  (( $#jobstates == 1 )) && part[jobs]='1 job'
  (( $#jobstates > 1 )) && part[jobs]="$#jobstates jobs"
  if [[ -n $_moon[branch] ]]; then
    local -i most=$(( COLUMNS / 3 ))
    (( ${#_moon[branch]} > most )) && part[branch]=${_moon[branch][1,most-1]}$_moon[more]
    part[branch]+=$_moon[apart]
  fi
  [[ -w $PWD ]] || part[locked]=$_moon[locked]

  # How many cells it takes: each part and the gap beside it, a joint for what stands on a ground of its own
  local -A cells
  for key in ${(k)part}; do
    [[ -n $part[$key] ]] || continue
    # A name may hold anything; what would steer the terminal is left out
    part[$key]=${_moon[.$key]}${part[$key]//[[:cntrl:]]}
    cells[$key]=$(( ${(m)#part[$key]} + 2 ))
    [[ -n $_moon[bar] && $key == (time|host|user|clash) ]] && (( cells[$key] += 1 ))
    (( used += cells[$key] ))
  done
  before=${before//[[:cntrl:]]} name=${name//[[:cntrl:]]} after=${after//[[:cntrl:]]}
  # The fade at the beginning, the folder without its name, and the joints in between
  [[ -n $_moon[bar] ]] && (( used += 3 + 3 + 3 ))
  # What does not fit goes, one after the other; the folder keeps at least a third
  need=$(( ${(m)#before} + ${(m)#name} + ${(m)#after} ))
  (( need > room / 3 )) && need=$(( room / 3 ))
  for key in address version user time jobs new fade changed env level doing branch clash locked host; do
    (( used + need <= room )) && break
    if [[ $key == fade ]]; then
      [[ -n $_moon[bar] ]] && fade= && (( used -= 3 ))
    elif [[ -n $part[$key] && ! ( $key == user && EUID -eq 0 ) ]]; then
      (( used -= cells[$key] ))
      part[$key]=
    fi
  done
  _moon_shorten $(( room - used > 6 ? room - used : 6 ))
  # For a prompt a % is the beginning of something
  part=("${(@kv)part//\%/%%}")
  before=${before//\%/%%} name=${name//\%/%%} after=${after//\%/%%}

  if [[ -n $_moon[bar] ]]; then
    _moon_fill 234 250 $part[time]
    _moon_fill 238 255 ${part[host]:+%B$part[host]%b} $part[address]
    # The one who may do everything stands on the colour of the picture
    if (( EUID == 0 )); then _moon_fill 5 232 ${part[user]:+%B$part[user]%b}
    else _moon_fill 53 255 $part[user]
    fi
    # A narrow point in the second colour
    [[ -n $last ]] && line+="%F{$last}%K{4}$_moon[joint]" last=4
    local -a shell=($part[level] $part[env] $part[jobs])
    local -a tree=($part[branch] ${part[doing]:+%B$part[doing]%b} $part[changed] $part[new] $part[version])
    if (( $#shell && $#tree )); then
      _moon_fill 17 255 "${(j:  :)shell} %F{4}$_moon[thin]%F{255} ${(j:  :)tree}"
    else
      _moon_fill 17 255 $shell $tree
    fi
    _moon_fill 1 232 ${part[clash]:+%B$part[clash]%b}
    _moon_fill 5 232 "$part[locked]$before%B$name%b$after"
    line+="%k%F{5}$_moon[joint]%f"
  else
    local -A ink=(time "$_moon[faint]" host "%B$_moon[second]" branch "$_moon[second]" clash "$_moon[alert]")
    for key in address env jobs changed new version locked; do ink[$key]=$_moon[faint]; done
    local -a parts
    for key in time host address user level env jobs branch doing changed new version clash locked; do
      [[ -n $part[$key] ]] && parts+=("$ink[$key]$part[$key]${ink[$key]:+$_moon[off]%b}")
    done
    parts+=("$_moon[faint]$before$_moon[off]%B$_moon[accent]$name$_moon[off]%b$after")
    line=${(j:  :)parts}
  fi

  _moon[line]=$line
  local moon="$_moon[accent]$_moon[full]$_moon[off]"
  case $_moon[went] in
    failed) moon="$_moon[alert]$_moon[new]$_moon[off]" ;;
    stopped) moon="$_moon[accent]$_moon[half]$_moon[off]" ;;
  esac
  line=$_moon[air]$line$'\n'"$moon "
  # Where the prompt is expanded, the name of a branch or a folder must not run as a command
  [[ -n $_moon[subst] ]] && line=${line//(#m)[\$\`\\]/\\$MATCH}
  _moon_put $line
}

# Sets the prompt to $1, with its marks. Ghostty puts its own there, but only before the line editor starts: what is
# drawn later brings them along.
_moon_put() {
  local begin= more= end=
  if [[ -n $_moon[marks] ]] || { (( $+_ghostty_state )) && zle }; then
    begin=$'%{\e]133;A;cl=line\a%}' more=$'%{\e]133;P;k=s\a%}' end=$'%{\e]133;B\a%}'
  fi
  PROMPT=$begin$_moon[mark]${1//$'\n'/$'\n'$more}$end
  PROMPT2="$more$_moon[faint]$_moon[stroke]$_moon[off] $end"
}

# ---- before and after a command

_moon_preexec() {
  emulate -L zsh -o extended_glob
  _moon[began]=$EPOCHREALTIME
  [[ -n $_moon[marks] ]] && print -n '\e]133;C\a'
  # Not the time one spent reading, writing or in another shell
  local -a words=(${(z)3})
  [[ $words[-1] == (clear|reset) && $words[-2] == (|\;|'&&'|'||') ]] && _moon[wiped]=1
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
    add-zsh-hook -d zshexit _moon_leave
    _moon_drop
    unset '_moon[shown]'
    return
  fi
  local went word lasted line
  if [[ -n $_moon[began] ]]; then
    _moon_word $code
    # A `clear` that failed has cleared nothing
    (( code )) && _moon[wiped]=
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
  [[ -n $_moon[marks] && -n $_moon[began] ]] && print -n "\e]133;D;$code\a"
  # Ctrl D with a job that is stopped: zsh stays, and says so on the line under the bar
  if [[ -n $_moon[live] ]] && (( COLUMNS > 40 )) && ! zle; then
    print -n '\e[3A\e[2M\e[B'
  fi
  _moon[began]= _moon[reads]= _moon[shrunk]= _moon[live]= _moon[went]=$went
  _moon_git
  # A line of air above, but not at the top of the window: when it is new, and after `clear`
  [[ -n $_moon[gone] ]] || _moon[top]=$_moon[wiped]
  _moon[gone]= _moon[wiped]= _moon[shown]=1
  [[ -n $_moon[top] ]] && _moon[air]= || _moon[air]=$'\n'
  _moon_draw
}

# The prompt that is done becomes a stroke
_moon_shrink() {
  emulate -L zsh
  [[ $PROMPT == *$_moon[mark]* ]] || return 0
  _moon[shrunk]=1 _moon[live]=
  # What was only suggested was not typed
  [[ -n $WIDGET ]] && POSTDISPLAY=
  if [[ $CONTEXT == start && $BUFFER != *[^[:space:]]* ]]; then
    # Nothing was typed, so nothing stays: the next bar comes where this one was. After Enter both reach the screen as
    # one picture (mode 2026).
    [[ $KEYS == [$'\r\n'] ]] && _moon[held]=1 && print -n '\e[?2026h'
    _moon[gone]=1
    # With a blank in the line zsh has nothing left to clear
    BUFFER=' ' PROMPT=$_moon[mark]
    zle .reset-prompt
    zle -R
    # zsh goes to the next line now, which is one too far. It does not know about this way back.
    print -n '\e[A'
    return
  fi
  _moon_put "$_moon[air]$_moon[accent]$_moon[stroke]$_moon[off] "
  zle .reset-prompt
}

_moon_finish() { [[ $CONTEXT == start ]] && _moon_shrink }

_moon_begin() {
  [[ $CONTEXT == start ]] || return 0
  # After Ctrl C zsh calls no precmd: the prompt is still the stroke when the next line begins
  if [[ -n $_moon[shrunk] ]]; then
    _moon_precmd
    zle .reset-prompt
  fi
  _moon[live]=1
  if [[ -n $_moon[held] ]]; then
    _moon[held]=
    zle -R
    print -n '\e[?2026l'
  fi
}

# The window has another width: the bar is made anew for it
_moon_fit() {
  [[ $PROMPT == *$_moon[mark]* && -z $_moon[shrunk] && $CONTEXT == start ]] || return 0
  emulate -L zsh -o extended_glob
  local -i wide=${(m)#${${(%)_moon[line]}//$'\e'\[[0-9;]#m}}
  _moon_draw
  # tmux breaks the old bar into rows of the new width, and Ghostty does so with the place where it was. zsh does not
  # know of these rows, and they would stay as empty lines.
  if (( wide > COLUMNS )) && [[ -n $TMUX || $TERM == xterm-ghostty ]]; then
    print -n "\e[$(( (wide - 1) / COLUMNS ))A"
  fi
  zle .reset-prompt
}

# Ctrl D ends the line without a word to the line editor, so the bar is still there: over it when the shell ends
_moon_leave() {
  [[ $PROMPT == *$_moon[mark]* && -n $_moon[live] ]] || return 0
  print -n "\e[$(( ${#_moon[air]} + 2 ))A\e[J"
}

# Ctrl L: the bar at the very top, without the line of air
_moon_wipe() {
  if [[ $PROMPT == *$_moon[mark]* && $CONTEXT == start ]]; then
    _moon[top]=1 _moon[air]=
    _moon_draw
  fi
  zle .clear-screen
}

_moon_setup
# The first prompt of a window stands at its top; in a shell inside another one something is above
[[ $SHLVL == 1 && -z $SSH_CONNECTION ]] && _moon[wiped]=1
add-zsh-hook preexec _moon_preexec
add-zsh-hook precmd _moon_precmd
add-zsh-hook zshexit _moon_leave
# First, so that it sees how the command ended whatever other hooks do
precmd_functions=(_moon_precmd ${precmd_functions:#_moon_precmd})
add-zle-hook-widget line-init _moon_begin
add-zle-hook-widget line-finish _moon_finish
zle -N _moon_shrink
zle -N _moon_fit
zle -N clear-screen _moon_wipe
# Ctrl C on a half written line leaves a stroke as well, unless somebody has a trap of their own
if (( ! $+functions[TRAPINT] )); then
  TRAPINT() {
    zle && zle _moon_shrink
    return $(( 128 + $1 ))
  }
fi
if (( ! $+functions[TRAPWINCH] )); then
  TRAPWINCH() {
    zle && zle _moon_fit
    return 0
  }
fi

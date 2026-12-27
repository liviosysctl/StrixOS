# The prompt of bash (modules/apps/prompt.nix): the pill of zsh (prompt.zsh beside it) with less in it, for the shells
# that are not zsh, as in `nix develop`: the name (over SSH with the machine), the folder, a shell inside another one,
# the environment, the branch and what is under way, the time, and on red the code of a command that failed. The
# command stands behind it on the same line. It does not count changes, and the pill stays when Enter is pressed: bash
# does not tell where on the screen a line began, so taking it away could take lines that are not its own. A PS1 set in
# ~/.bashrc wins.

_moon_find() {
  local root=$PWD dir head
  while [[ ! -e $root/.git ]]; do
    [[ $root == / || -z $root ]] && return 1
    root=${root%/*}
    [[ -n $root ]] || root=/
  done
  _moon_root=$root dir=$root/.git
  if [[ -f $dir ]]; then
    read -r head < "$dir"
    dir=${head#gitdir: }
    [[ $dir == /* ]] || dir=$root/$dir
  fi
  [[ -r $dir/HEAD ]] && read -r head < "$dir/HEAD"
  case $head in
    'ref: refs/heads/.invalid') _moon_branch= ;;
    'ref: refs/heads/'*) _moon_branch=${head#ref: refs/heads/} ;;
    *) _moon_branch="at ${head:0:8}" ;;
  esac
  if [[ -d $dir/rebase-merge || -d $dir/rebase-apply ]]; then _moon_doing=rebasing
  elif [[ -e $dir/MERGE_HEAD ]]; then _moon_doing=merging
  elif [[ -e $dir/CHERRY_PICK_HEAD ]]; then _moon_doing=picking
  elif [[ -e $dir/REVERT_HEAD ]]; then _moon_doing=reverting
  fi
}

# Sets used: how many cells the pill takes beside the folder
_moon_width() {
  local who=$user$host plate=0
  used=$((bar ? 7 : 2))
  ((${#who})) && ((used += ${#who} + 2))
  ((${#level})) && ((used += ${#level} + (bar ? 5 : 8), plate++))
  ((${#env})) && ((used += ${#env} + 2, plate++))
  ((${#branch})) && ((used += ${#branch} + (bar ? 5 : 2), plate++))
  ((${#doing})) && ((used += ${#doing} + 2, plate++))
  ((${#time})) && ((used += ${#time} + (bar ? 5 : 2), plate++))
  ((bar && plate)) && ((used += points ? 4 : 1))
  ((${#failed})) && ((used += ${#failed} + (bar ? 6 : 9)))
  return 0
}

# Takes away what does not fit into $1 cells, beginning with what matters least. It fails when the branch would get too
# short; with $2 the branch goes as well.
_moon_fit() {
  local part want=$((${#before} + ${#name} + ${#after})) least=$(($1 / 3 > 14 ? $1 / 3 : 14))
  ((want > least)) && want=$least
  for part in none user time points level env doing; do
    case $part in
      none) ;;
      points) points=0 ;;
      *) printf -v "$part" '' ;;
    esac
    _moon_width
    ((used + want <= $1)) && break
  done
  if ((used + want > $1 && want > 14)); then want=$(($1 - used > 14 ? $1 - used : 14)); fi
  if ((used + want > $1 && ${#branch})); then
    local keep=$((${#branch} - (used + want - $1) - ${#more}))
    if ((keep >= 8)); then branch=${branch:0:keep}$more
    elif [[ -z ${2-} ]]; then return 1
    else branch=
    fi
    _moon_width
  fi
  if ((used + want > $1)); then
    [[ -n ${2-} ]] || return 1
    for part in failed host; do
      ((used + 3 <= $1)) && break
      printf -v "$part" ''
      _moon_width
    done
  fi
  room=$(($1 - used > 0 ? $1 - used : 1))
}

_moon_precmd() {
  local code=$?
  [[ -n ${_moon_ps1-} && $PS1 != "$_moon_ps1" ]] && return $code
  local accent='\[\e[35m\]' alert='\[\e[31m\]' faint='\[\e[90m\]' off='\[\e[0m\]' bold='\[\e[1m\]' thin='\[\e[22m\]'
  local small='❯' stroke='│' more='…' bar=1 charset=${LC_ALL:-${LC_CTYPE:-${LANG-}}}
  [[ -n ${NO_COLOR-} ]] && accent= alert= faint= bar=0
  [[ $TERM == linux || ${charset,,} != *utf*8* ]] && small='>' stroke='|' more='..' bar=0
  local _moon_root= _moon_branch= _moon_doing= path=$PWD before name after= time failed= env= host= level= points=1
  _moon_find
  printf -v time '%(%H:%M)T' -1
  # 130: Ctrl C, 141: a pager was left before the end, 146 to 148: put aside with Ctrl Z
  case $code in
    0 | 130 | 141 | 146 | 147 | 148) ;;
    *) failed=$code ;;
  esac
  [[ $path == "$HOME" || $path == "$HOME"/* ]] && path="~${path#"$HOME"}"
  if [[ -n $_moon_root && $_moon_root != "$HOME" && $_moon_root != / ]]; then
    after=${PWD#"$_moon_root"}
    path=${path%"$after"}
  fi
  name=${path##*/} before=${path%"${path##*/}"}
  [[ $path == / ]] && name=/ before=
  # What would steer the terminal is left out
  before=${before//[[:cntrl:]]} name=${name//[[:cntrl:]]} after=${after//[[:cntrl:]]}
  ((SHLVL > 1)) && level=$SHLVL
  if [[ -n ${VIRTUAL_ENV-} ]]; then env=${VIRTUAL_ENV##*/}
  elif [[ -n ${IN_NIX_SHELL-} || ($PATH == /nix/store/* && $SHLVL -gt 1) ]]; then env=nix
  fi
  env=${env//[^[:alnum:]._-]/}
  local user=${USER:-${LOGNAME-}} branch=${_moon_branch//[[:cntrl:]]} doing=$_moon_doing sign=$'\U000f1105'
  # The name goes first where there is little room, but not over SSH, and not that of the one who may do everything
  ((EUID == 0)) && user=root
  if [[ -n ${SSH_CONNECTION-} || -e /run/systemd/container ]]; then
    host=${HOSTNAME%%.*} user+=@ sign=$'\U000f048b'
  elif ((EUID == 0)); then host=root user=
  fi

  # Beside the command, which gets 36 cells at least, or over it when that would leave too little of both
  local -i wide=${COLUMNS:-80} used room over=0
  local all=("$user" "$host" "$level" "$env" "$branch" "$doing" "$time" "$failed")
  if ! _moon_fit $((wide - 37)); then
    user=${all[0]} host=${all[1]} level=${all[2]} env=${all[3]} branch=${all[4]} doing=${all[5]} time=${all[6]}
    failed=${all[7]} points=1 over=1
    _moon_fit $((wide - 1)) 1
  fi
  # The folder in what is left: first the way to the project goes, then the way in it, then the project
  ((${#before} + ${#name} + ${#after} > room)) && [[ $before == */*/* ]] && before=$more/
  ((${#before} + ${#name} + ${#after} > room)) && [[ $after == /*/* ]] && after=/$more/${after##*/}
  ((${#before} + ${#name} + ${#after} > room)) && before=
  ((${#name} + ${#after} > room)) && [[ -n $after ]] && name=${after##*/} after=
  ((${#name} > room)) && name=${name:0:room-1}$more

  # What stands in variables is shown and never run: PS1 names them
  _moon_who=$user$host _moon_before=$before _moon_name=$name _moon_after=$after _moon_head=$branch
  local plate= line
  if ((bar)); then
    [[ -n $level ]] && plate+="  "$'\uf489'"  $level"
    [[ -n $env ]] && plate+="  $env"
    [[ -n $branch ]] && plate+="  "$'\uf126'"  \${_moon_head}"
    [[ -n $doing ]] && plate+="  $doing"
    [[ -n $time ]] && plate+="  "$'\uf017'"  $time"
    # The colours go by number: 5 and 4 those of the picture, 6 cyan, 255 the text, 16 black, 17 the plate, 160 red
    local joint=$'\ue0b0' last=255 ground
    line="\[\e[38;5;5m\]"$'\ue0b6'"\[\e[48;5;5;38;5;16;1m\]$sign ${_moon_who:+ \${_moon_who\} }"
    line+="\[\e[22;38;5;5;48;5;255m\]$joint\[\e[38;5;16m\] \${_moon_before}$bold\${_moon_name}$thin\${_moon_after} "
    if [[ -n $plate ]]; then
      if ((points)); then
        for ground in 4 6 5; do
          line+="\[\e[38;5;$last;48;5;${ground}m\]$joint" last=$ground
        done
      fi
      line+="\[\e[38;5;$last;48;5;17m\]$joint\[\e[38;5;255m\]${plate# } " last=17
    fi
    [[ -n $failed ]] &&
      line+="\[\e[38;5;$last;48;5;160m\]$joint\[\e[38;5;255;1m\] "$'\uf00d'"  $failed \[\e[22m\]" last=160
    line+="$off\[\e[38;5;${last}m\]"$'\ue0b4'"$off"
  else
    [[ -n $level ]] && plate+="  shell $level"
    [[ -n $env ]] && plate+="  $env"
    [[ -n $branch ]] && plate+="  \${_moon_head}"
    [[ -n $doing ]] && plate+="  $doing"
    [[ -n $time ]] && plate+="  $time"
    line="${_moon_who:+\${_moon_who\}  }$accent$bold\${_moon_before}\${_moon_name}\${_moon_after}$off$plate"
    [[ -n $failed ]] && line+="  ${alert}failed $failed$off"
    ((over)) || line+=" $accent$small$off"
  fi
  ((over)) && line+="\\n$accent$small$off"
  PS1="$line " PS2="$faint$stroke$off "
  _moon_ps1=$PS1
  return $code
}
PROMPT_COMMAND="_moon_precmd${PROMPT_COMMAND:+;$PROMPT_COMMAND}"

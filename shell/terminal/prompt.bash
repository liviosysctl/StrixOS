# The prompt of bash (modules/apps/prompt.nix): the bar of zsh (prompt.zsh beside it) with less in it, for the shells
# that are not zsh, as in `nix develop`: the time, the machine over SSH, the user, a shell inside another one, the
# environment, the branch, what is under way, the folder, and the moon under it. It does not count changes, and it
# stays when Enter is pressed: bash cannot take it away cleanly. A PS1 set in ~/.bashrc wins.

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

# Adds the text $3 to line, on the ground $1 in the ink $2. last is the ground before.
_moon_fill() {
  if [[ -n $last ]]; then line+="\[\e[38;5;${last}m\e[48;5;$1m\]"$''
  else line+="\[\e[38;5;$1m\]$fade\[\e[48;5;$1m\]"
  fi
  [[ -n $3 ]] && line+="\[\e[38;5;$2m\] $3 "
  last=$1
}

_moon_precmd() {
  local code=$?
  [[ -n ${_moon_ps1-} && $PS1 != "$_moon_ps1" ]] && return $code
  local accent='\[\e[35m\]' second='\[\e[34m\]' alert='\[\e[31m\]' faint='\[\e[90m\]' off='\[\e[0m\]' bold='\[\e[1m\]'
  local full='●' new='○' more='…' bar=1 fade='░▒▓' charset=${LC_ALL:-${LC_CTYPE:-${LANG-}}}
  [[ -n ${NO_COLOR-} ]] && accent= second= alert= faint= bar=
  [[ $TERM == linux || ${charset,,} != *utf*8* ]] && full='*' new='o' more='..' bar=
  local _moon_root= _moon_branch= _moon_doing= line= last= env= host= level= time path=$PWD before name after=
  _moon_find
  printf -v time '%(%H:%M)T' -1
  [[ $path == "$HOME" || $path == "$HOME"/* ]] && path="~${path#"$HOME"}"
  if [[ -n $_moon_root && $_moon_root != "$HOME" && $_moon_root != / ]]; then
    after=${PWD#"$_moon_root"}
    path=${path%"$after"}
  fi
  name=${path##*/} before=${path%"${path##*/}"}
  [[ $path == / ]] && name=/ before=
  [[ -n ${SSH_CONNECTION-} || -e /run/systemd/container ]] && host=${HOSTNAME%%.*}
  ((SHLVL > 1)) && level=$SHLVL
  if [[ -n ${VIRTUAL_ENV-} ]]; then env=${VIRTUAL_ENV##*/}
  elif [[ -n ${IN_NIX_SHELL-} || ($PATH == /nix/store/* && $SHLVL -gt 1) ]]; then env=nix
  fi
  env=${env//[^[:alnum:]._-]/}

  # What does not fit goes, one after the other: each part with the gap and the signs beside it
  local user=${USER:-${LOGNAME-}} branch=$_moon_branch doing=$_moon_doing wide=${COLUMNS:-80} most used want part
  most=$((wide / 3))
  ((EUID == 0)) && user=root
  ((${#branch} > most)) && branch=${branch:0:most-1}$more
  want=$((${#before} + ${#name} + ${#after}))
  ((want > most)) && want=$most
  for part in none user time fade env level doing branch host; do
    [[ $part == none ]] || printf -v "$part" ''
    used=$((${#fade} + 7 + (${#time} ? ${#time} + 9 : 0) + (${#host} ? ${#host} + 9 : 0) + (${#user} ? ${#user} + 6 : 0)))
    ((used += (${#level} ? ${#level} + 5 : 0) + (${#env} ? ${#env} + 2 : 0)))
    ((used += (${#branch} ? ${#branch} + 6 : 0) + (${#doing} ? ${#doing} + 2 : 0)))
    ((used + want < wide)) && break
  done
  # The folder in what is left: first the way to the project goes, then the way in it, then the project
  local -i room=$((wide - 1 - used))
  ((${#before} + ${#name} + ${#after} > room)) && [[ $before == */*/* ]] && before=$more/
  ((${#before} + ${#name} + ${#after} > room)) && [[ $after == /*/* ]] && after=/$more/${after##*/}
  ((${#before} + ${#name} + ${#after} > room)) && before=
  ((${#name} + ${#after} > room)) && [[ -n $after ]] && name=${after##*/} after=
  ((${#name} > room && room > 0)) && name=${name:0:room-1}$more

  # What stands in variables is shown and never run: PS1 names them. What would steer the terminal is left out.
  _moon_before=${before//[[:cntrl:]]} _moon_name=${name//[[:cntrl:]]} _moon_after=${after//[[:cntrl:]]}
  _moon_head=${branch//[[:cntrl:]]}
  if [[ -n $bar ]]; then
    [[ -n $time ]] && _moon_fill 234 250 $'\U000f1105    '"$time"
    [[ -n $host ]] && _moon_fill 238 255 $'\U000f1616  \U000f0379  '"$bold$host$off\[\e[48;5;238m\]"
    # The one who may do everything stands on the colour of the picture
    if ((EUID == 0)); then _moon_fill 5 232 $'  '"$bold\\u$off\[\e[48;5;5m\]"
    elif [[ -n $user ]]; then _moon_fill 53 255 $'  \\u'
    fi
    # A narrow point in the second colour
    [[ -n $last ]] && _moon_fill 4 4 ''
    local shell=${level:+$'  '$level} tree=${branch:+$'  ${_moon_head}'}
    [[ -n $env ]] && shell+=${shell:+  }$env
    [[ -n $doing ]] && tree+="  $bold$doing$off\[\e[48;5;17m\]"
    [[ -n $shell && -n $tree ]] && shell+=" \[\e[38;5;4m\]"$''"\[\e[38;5;255m\] "
    [[ -n $shell$tree ]] && _moon_fill 17 255 "$shell$tree"
    _moon_fill 5 232 "\${_moon_before}$bold\${_moon_name}\[\e[22m\]\${_moon_after}"
    line+="$off\[\e[38;5;5m\]"$''"$off"
  else
    line=$faint$time$off
    [[ -n $host ]] && line+="  $bold$second$host$off"
    [[ -n $user ]] && line+='  \u'
    [[ -n $level ]] && line+="  ${faint}shell$off $level"
    [[ -n $env ]] && line+="  ${faint}in$off $env"
    [[ -n $branch ]] && line+="  $second\${_moon_head}$off"
    [[ -n $doing ]] && line+="  $doing"
    line+="  $faint\${_moon_before}$off$bold$accent\${_moon_name}$off\${_moon_after}"
  fi
  # 141: a pager was left before the end
  case $code in
    0 | 141) PS1="\\n$line\\n$accent$full$off " ;;
    *) PS1="$alert$new $code$off\\n\\n$line\\n$alert$new$off " ;;
  esac
  PS2="$faint│$off "
  _moon_ps1=$PS1
  return $code
}
PROMPT_COMMAND="_moon_precmd${PROMPT_COMMAND:+;$PROMPT_COMMAND}"

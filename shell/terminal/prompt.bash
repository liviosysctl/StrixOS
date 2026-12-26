# The prompt of bash (modules/apps/prompt.nix): the one of zsh (prompt.zsh beside it) with less in it, for the shells
# that are not zsh, as in `nix develop`: the place, the branch, what is under way, the environment, and the moon.
# It does not shrink and does not count changes. A PS1 set in ~/.bashrc wins.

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

_moon_precmd() {
  local code=$?
  [[ -n ${_moon_ps1-} && $PS1 != "$_moon_ps1" ]] && return $code
  local accent='\[\e[35m\]' second='\[\e[34m\]' alert='\[\e[31m\]' faint='\[\e[90m\]' off='\[\e[0m\]' bold='\[\e[1m\]'
  [[ -n ${NO_COLOR-} ]] && accent= second= alert= faint=
  local full='●' new='○' charset=${LC_ALL:-${LC_CTYPE:-${LANG-}}}
  [[ $TERM == linux || ${charset,,} != *utf*8* ]] && full='*' new='o'
  local _moon_root= _moon_branch= _moon_doing= line= env= path=$PWD before name after=
  _moon_find
  [[ $path == "$HOME" || $path == "$HOME"/* ]] && path="~${path#"$HOME"}"
  if [[ -n $_moon_root && $_moon_root != "$HOME" && $_moon_root != / ]]; then
    after=${PWD#"$_moon_root"}
    path=${path%"$after"}
  fi
  name=${path##*/} before=${path%"${path##*/}"}
  [[ $path == / ]] && name=/ before=
  ((EUID == 0)) && line+="$bold${alert}root$off  "
  [[ -n ${SSH_CONNECTION-} || -e /run/systemd/container ]] && line+="$bold$second\\h$off  "
  # What stands in variables is shown and never run: PS1 names them
  _moon_before=$before _moon_name=$name _moon_after=$after _moon_head=$_moon_branch
  line+="$faint\${_moon_before}$off$bold$accent\${_moon_name}$off\${_moon_after}"
  [[ -n $_moon_branch ]] && line+="  $second\${_moon_head}$off"
  [[ -n $_moon_doing ]] && line+="  $alert$_moon_doing$off"
  if [[ -n ${VIRTUAL_ENV-} ]]; then env=${VIRTUAL_ENV##*/}
  elif [[ -n ${IN_NIX_SHELL-} || ($PATH == /nix/store/* && $SHLVL -gt 1) ]]; then env=nix
  fi
  [[ -n $env ]] && line+="  ${faint}in$off ${env//[^[:alnum:]._-]/}"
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

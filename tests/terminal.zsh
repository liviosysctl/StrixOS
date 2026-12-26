# terminal.zsh SHELL/TERMINAL: what the terminal shows, tried in a made-up repository (checks.terminal-look)
setopt err_exit pipe_fail no_unset
dir=$1
export LANG=C.UTF-8 LC_ALL=C.UTF-8 TERM=xterm-256color PAGER=cat
export GIT_AUTHOR_NAME=Ada GIT_AUTHOR_EMAIL=ada@example.org GIT_COMMITTER_NAME=Ada GIT_COMMITTER_EMAIL=ada@example.org

# want NAME TEXT PATTERN: TEXT has to look like PATTERN
want() {
  if [[ $2 == ${~3} ]]; then print -r -- "ok: $1"
  else print -r -- "wrong: $1, wanted $3, got:"; print -r -- "${(V)2}"; exit 1
  fi
}

for file in $dir/*.zsh; do zsh -n $file; done
bash -n $dir/prompt.bash

repo=$HOME/projects/observatory
mkdir -p $repo/src/instruments; cd $repo
git init -q -b main
print 'fn moon() { 29 }' > src/moon.rs
git add .; git commit -qm 'feat: count the days'

# ---- the tools know the colours they are given
want 'fzf takes its options' "$(print -l moon sun | fzf --filter=moon)" moon
want 'bat has the colours of code' "$(bat --color=always --paging=never --style=plain src/moon.rs)" $'*\e\\[35mfn\e*'
print 'fn moon() { 30 }' > src/moon.rs
want 'delta lays them on the ground of the theme' "$(git diff --color=always | delta --paging=never)" $'*48;5;22*'
want 'less knows its options' "$(print sun | less)" sun
want 'eza colours folders' "$(eza --color=always .)" $'*1;35msrc*'

# ---- the prompt of zsh
unsetopt err_exit no_unset
source $dir/prompt.zsh
COLUMNS=100 SHLVL=1
# ended CODE [SECONDS]: a command is over. said is what it leaves, line the prompt after it, both without colours
ended() {
  _moon_preexec x x ${3:-make}
  _moon[began]=$(( EPOCHREALTIME - ${2:-0} ))
  (exit $1)
  _moon_precmd > $HOME/said
  _moon_drop
  _moon_count "$(git status --porcelain=v2 --branch 2>/dev/null)"
  _moon_draw
  said=${"$(<$HOME/said)"//$'\e'\[[0-9;]#[mK]} line=${${(%)PROMPT}//$'\e'\[[0-9;]#m}
  said=${said//$'\r'} line=${line#$'\n'}
}
setopt extended_glob

ended 0
want 'the place, the branch, the changes' "$line" $'\\~/projects/observatory  main  1 changed\n● '
want 'a good end leaves nothing' "<$said>" '<>'
ended 1
want 'a failure leaves its code and a ring' "$said|$line" $'○ 1|*\n○ '
ended 127
want 'and says what it means' "$said" '○ 127 not found'
ended 0 75
want 'a slow command leaves its time' "$said" '● 1 min 15 s'
ended 0 75 'sudo man zsh'
want 'reading is not slow' "<$said>" '<>'
ended 130
want 'stopped is not failed' "$said" '◐ stopped'

git commit -qam 'fix: another day'
git checkout -qb side HEAD~1; print 'fn moon() { 31 }' > src/moon.rs; git commit -qam 'feat: one more'
git merge main >/dev/null 2>&1
ended 1
want 'a merge in conflict' "$line" '*  side  merging  1 in conflict*'
git merge --abort

cd src/instruments; ended 0
want 'a folder in the project' "$line" '\~/projects/observatory/src/instruments  side*'
COLUMNS=30; ended 0
want 'fits a narrow window' "${#${line%%$'\n'*}}" '<1-29>'
COLUMNS=100
SSH_CONNECTION=x HOST=mercury.lan; _moon_setup; ended 0
want 'the machine, over SSH' "$line" 'mercury  \~/*'
unset SSH_CONNECTION
TERM=linux; _moon_setup; ended 1
want 'plain signs on the text console' "$said|$line" $'o 1|*\no '
TERM=xterm-256color NO_COLOR=1; _moon_setup; _moon_draw
want 'NO_COLOR' "${${(%)PROMPT}//$'\e'\[(0|1|22)#m}" $'[^\e]#'
unset NO_COLOR; _moon_setup

# After Ctrl C zsh calls no hook before the next prompt; it has to be whole all the same
zmodload zsh/zpty
print -r -- "source $dir/prompt.zsh
probe() { print -r -- \$PROMPT > \$HOME/shown }
zle -N probe; bindkey '^X' probe" > $HOME/.zshrc
zpty typed 'TERM=xterm-256color zsh -i'
sleep 1
zpty -w -n typed 'half a line'; sleep 0.3
zpty -w -n typed $'\x03'; sleep 0.5
zpty -w -n typed $'\x18'; sleep 0.5
zpty -d typed
want 'the prompt after Ctrl C' "$(<$HOME/shown)" $'*observatory*●*'

# A name with a command in it stays a name
cd $repo; git checkout -qb '$(touch${IFS}'$HOME'/ran)`touch${IFS}'$HOME'/ran`%n'
for opt in no_prompt_subst prompt_subst; do
  setopt $opt; ended 0; print -rP -- $PROMPT > $HOME/shown
  want "a branch runs nothing ($opt)" "$(ls $HOME)|$(<$HOME/shown)" $'*projects*|*\\$\\(touch\\$\\{IFS\\}*\\`touch*%n*'
  [[ -e $HOME/ran ]] && { print "wrong: the name of a branch ran"; exit 1 }
done
PS1=mine bash --norc --noprofile -c 'source '$dir'/prompt.bash; _moon_precmd; printf "%s\n" "${PS1@P}"' > $HOME/shown 2>&1
[[ -e $HOME/ran ]] && { print "wrong: the name of a branch ran in bash"; exit 1 }
unsetopt prompt_subst
git checkout -q main

# ---- the prompt of bash
want 'bash' "$(bash --norc --noprofile -c 'SHLVL=1; source '$dir'/prompt.bash; false; _moon_precmd; printf "%s\n" "${PS1@P}"' | sed $'s/\e\\[[0-9;]*m//g; s/[\001\002]//g')" \
  $'○ 1\n\n\\~/projects/observatory  main\n○ '

# ---- fast: nothing on the way to the prompt starts a program
local -F began=$EPOCHREALTIME
repeat 50 { _moon_preexec x x make; _moon_precmd >/dev/null }
local -F each=$(( (EPOCHREALTIME - began) * 1000 / 50 ))
printf 'the prompt takes %.2f ms\n' $each
(( each < 15 )) || { print 'wrong: slower than 15 ms'; exit 1 }

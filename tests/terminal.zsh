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
COLUMNS=130 SHLVL=1
# ended CODE [SECONDS] [COMMAND]: a command is over. said is what it leaves, line the prompt after it, without colours
ended() {
  _moon_preexec x x ${3:-make}
  _moon[began]=$(( EPOCHREALTIME - ${2:-0} ))
  (exit $1)
  _moon_precmd > $HOME/said
  _moon_drop
  _moon_count "$(git status --porcelain=v2 --branch 2>/dev/null)"
  _moon_draw
  # The text console ends a colour with a Ctrl O as well
  said=$(<$HOME/said) line=${${${(%)_moon[prompt]}//$'\e'(\[[0-9;]#m|\(B)}//$'\x0f'}
}
setopt extended_glob

ended 0
want 'the pill: name, folder, branch, changes, time' "$line" \
  $'\ue0b6\U000f1105  *\ue0b0 \\~/projects/observatory \ue0b0\ue0b0\ue0b0\ue0b0 \uf126  main  \uf040  1  \uf017  [0-9][0-9]:[0-9][0-9] \ue0b4 '
want 'the folder stands on the colour of the text' "$_moon[prompt]" '*%K{255}*%F{16} \~/projects/%Bobservatory%b %F{255}*'
want 'a command leaves nothing but what it writes' "<$said>" '<>'
ended 1
want 'a failure is in the pill' "$line" $'*:[0-9][0-9] \ue0b0 \uf00d  1 \ue0b4 '
want 'on red' "$_moon[prompt]" $'*%K{160}\ue0b0%F{255}%B \uf00d  1 %b%k%F{160}\ue0b4%f '
ended 139
want 'and says what it means' "$line" $'* \ue0b0 \uf00d  segv \ue0b4 '
ended 0 75
want 'and how long it took' "$line" $'*  \uf252  1 min 15 s  \uf017*'
ended 0
want 'both only once' "$line" $'*\uf040  1  \uf017  [0-9][0-9]:[0-9][0-9] \ue0b4 '
ended 0 75 'sudo man zsh'
want 'reading is not slow' "$line" $'*\uf040  1  \uf017*'
ended 130
want 'stopped is not failed' "$line" $'*:[0-9][0-9] \ue0b4 '

git commit -qam 'fix: another day'
git checkout -qb side HEAD~1; print 'fn moon() { 31 }' > src/moon.rs; git commit -qam 'feat: one more'
git merge main >/dev/null 2>&1
ended 1
want 'a merge in conflict' "$line" $'*  side  merging  * \ue0b0 \uf419  1  \uf00d  1 \ue0b4 '
git merge --abort

cd src/instruments; COLUMNS=120; ended 0
want 'a folder in the project' "$line" $'* \\~/projects/observatory/src/instruments \ue0b0* side *'
COLUMNS=160 SSH_CONNECTION='192.0.2.1 5 192.0.2.9 22' HOST=mercury.lan; _moon_setup; ended 1
want 'the machine, over SSH' "$line" $'\ue0b6\U000f048b  *@mercury \ue0b0 \\~*'
for COLUMNS in {10..160}; do
  ended 1
  # Beside the command there is room for it, and a line of its own is no wider than the window
  if [[ $line == *$'\n'* ]]; then most=$COLUMNS; else most=$(( COLUMNS - 36 )); fi
  (( ${#${line%%$'\n'*}} <= most )) || { print -r -- "wrong: too wide for $COLUMNS: $line"; exit 1 }
  (( COLUMNS < 75 )) || [[ $line == *$'\uf126  side '* ]] || { print -r -- "wrong: no branch in $COLUMNS: $line"; exit 1 }
done
print 'ok: fits every window'
unset SSH_CONNECTION; _moon_setup
SHLVL=2 COLUMNS=130; ended 0
want 'a shell inside another one, with an environment' "$line" $'*\ue0b0 \uf489  2  nix  \uf126  side *'
SHLVL=1
(
  TERM=xterm-ghostty; _moon_setup; COLUMNS=40; _moon_draw
  want 'the marks of Ghostty, where nobody else sets them' "$PROMPT$_moon[prompt]" $'*133;A;redraw=0;cl=line*133;B\a%}*133;P;k=s*'
) || exit 1
TERM=linux; _moon_setup; ended 1
want 'no pill on the text console' "$line" $'*  \\~/projects/observatory/src/instruments  side  [0-9][0-9]:[0-9][0-9]  failed 1 > '
TERM=xterm-256color NO_COLOR=1; _moon_setup; _moon_draw
want 'NO_COLOR' "${${(%)_moon[prompt]}//$'\e'\[(0|1|22)#m}" $'[^\e]#'
unset NO_COLOR; _moon_setup

# ---- on a screen: one pill, at the lowest place, and no empty line
cd $repo
print -r -- "autoload -U compinit; compinit -u; bindkey -e; setopt hist_ignore_space
source $dir/prompt.zsh
later() { print -n \$? > \$HOME/later }; add-zsh-hook precmd later
listens() { print -n . >> \$HOME/listens }; add-zle-hook-widget line-init listens
TRAPWINCH() { print -n \$COLUMNS > \$HOME/width }" > $HOME/.zshrc
print -n > $HOME/listens; print -n > $HOME/width
screen() { tmux -L test -f /dev/null "$@" }
typed() { screen send-keys -t 0 "$@" }
# soon COMMAND...: waits until COMMAND is true, six seconds at most
soon() { repeat 60; do "$@" && return; sleep 0.1; done; return 1 }
# The shell writes a dot whenever it begins to listen. What is typed before that the terminal shows on its own, in
# the middle of the output, as it does with every prompt.
listened() { (( $(wc -c < $HOME/listens) > $1 )) }
runs() { [[ $(screen display-message -p '#{pane_current_command}') == $1 ]] }
# All that is on the screen and above it. The pill stands there as "pill".
shown() { screen capture-pane -p -S - | sed $'s/^\ue0b6.*\ue0b4/pill/' }
shows() { [[ $(shown) == ${~1} ]] }
# enter KEYS...: types a line and Enter, and waits until the shell listens again
enter() { answered "$@" Enter }
answered() {
  local -i dots=$(wc -c < $HOME/listens)
  typed "$@"
  soon listened $dots || { print -r -- "wrong: no prompt after $*"; screen kill-server; exit 1 }
}
# sees NAME TEXT: the window shows TEXT, or does so soon
same() { [[ $(shown) == $1 ]] }
sees() {
  soon same $2 && { print -r -- "ok: $1"; return }
  print -r -- "wrong: $1, wanted:"; print -r -- "$2"; print 'got:'; shown
  screen kill-server; exit 1
}
# After another width tmux may count what it had on the screen as history
empty() { [[ $(screen capture-pane -p) == $'\ue0b6'*$'\ue0b4' ]] }
fresh() { enter; typed C-l; soon empty || :; screen clear-history; sees 'Ctrl L: the pill at the very top' pill }

screen new-session -d -x 120 -y 24 'sleep 0.5; exec env SHLVL=0 zsh -i'
# An empty screen that is cleared is no history
screen set -g scroll-on-clear off
soon listened 0
sees 'a new window' pill
typed 'echo one'; sees 'the command stands behind the pill' 'pill echo one'
enter; sees 'after Return the command alone stays' $'❯ echo one\none\npill'
enter; enter; enter '  '; enter 'echo two'
sees 'an empty line leaves nothing' $'❯ echo one\none\n❯ echo two\ntwo\npill'
fresh
typed 'half a line'; sees 'a line half written' 'pill half a line'
answered C-c; sees 'Ctrl C' $'❯ half a line\npill'
answered C-c; answered C-c; enter false
sees 'a failure, after Ctrl C on nothing' $'❯ half a line\n❯ false\npill'
want 'it is in the pill' "$(screen capture-pane -p)" $'*\uf00d  1 \ue0b4'
want 'the hooks of others get the code' "$(<$HOME/later)" 1
fresh
enter 'for i in 1 2; do'; enter 'echo $i'; sees 'a command of several lines, half way' $'❯ for i in 1 2; do\n│ echo $i\n│'
enter done; sees 'and at its end' $'❯ for i in 1 2; do\n│ echo $i\n│ done\n1\n2\npill'
fresh
long=": ${(l:200::0123456789:)}"
goes_on() { [[ ${$(shown)//$'\n'} == "pill $long" ]] }
typed $long; soon goes_on || :
want 'a long command goes on in the next line' "${$(shown)//$'\n'}" "pill $long"
enter; sees 'and stays whole' "❯ ${long[1,118]}"$'\n'${long[119,-1]}$'\npill'
fresh
screen set-buffer $'echo a\necho b'; screen paste-buffer -p; sees 'several lines pasted' $'pill echo a\necho b'
enter; sees 'and run' $'❯ echo a\necho b\na\nb\npill'
fresh
typed 'echo src/m' Tab; soon shows '*echo src/moon.rs*'
typed C-u 'ls src/' Tab; sees 'the completion' $'pill ls src/\ninstruments/  moon.rs'
enter; sees 'Return while it is open' $'❯ ls src/\ninstruments  moon.rs\npill'
typed C-r 'echo tw'; soon shows '*pill echo two*echo tw_*'; enter
sees 'Return in the search of the history' $'❯ ls src/\ninstruments  moon.rs\n❯ echo two\ntwo\npill'
enter clear; sees clear pill
enter zsh; sees 'a shell in the shell' $'❯ zsh\npill'
typed 'sleep 60' Enter; soon runs sleep; answered C-z
sees 'a job put aside' $'❯ zsh\n❯ sleep 60\n^Z\nzsh: suspended  sleep 60\npill'
answered C-d
sees 'Ctrl D while a job waits' $'❯ zsh\n❯ sleep 60\n^Z\nzsh: suspended  sleep 60\nzsh: you have suspended jobs.\npill'
answered C-d; enter 'echo out'
sees 'Ctrl D' $'❯ zsh\n❯ sleep 60\n^Z\nzsh: suspended  sleep 60\nzsh: you have suspended jobs.\n❯ echo out\nout\npill'

# ---- the window gets another width, with a short command, a long one and one of several lines
# becomes WIDTH TYPED: what was there before stays, and the prompt and what is typed follow, once and without a rest
becomes() {
  local -a rows
  local rest
  screen resize-window -x $1 -y 24
  soon fits $1 "$2" && return
  print -r -- "wrong: a window of $1 columns, with $2, got:"; shown
  screen kill-server; exit 1
}
fits() {
  # tmux takes its time to tell the shell
  [[ $(<$HOME/width) == $1 ]] || return
  rest=$(shown)
  [[ $rest == "$above"pill* ]] || return
  rest=${rest#*pill}
  # In a narrow window the command has a line of its own
  if [[ $rest == $'\n❯'* ]]; then (( $1 < 100 )) || return; rest=${rest#$'\n❯'}; fi
  [[ ${rest//[$'\n' ]} == ${2//[$'\n' ]} ]]
}
# tmux puts lines into its history when it breaks others, and there no shell reaches them: some have to stand above
above=$'❯ seq 14\n'${(F)${:-{1..14}}}$'\n❯ echo two\ntwo\n'
for line in '' 'echo here' "$long" $'echo a\necho b' "echo a"$'\n'"$long"; do
  fresh; enter 'seq 14'; enter 'echo two'
  [[ -z $line ]] || { screen set-buffer -- "$line"; screen paste-buffer -p }
  for wide in 100 60 61 44 130 38 120 85 200 47 46 45 160 30 120; do becomes $wide "$line"; done
  print -r -- "ok: other widths, with ${${line//$'\n'/ and }[1,24]:-nothing} typed"
  answered C-c
done
fresh
enter 'echo one'; enter 'echo two'; enter 'seq 40'; enter; enter; enter
sees 'at the bottom of the window' $'❯ echo one\none\n❯ echo two\ntwo\n❯ seq 40\n'${(F)${:-{1..40}}}$'\npill'
screen kill-server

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
# bashed WIDTH CODE [TERM]: its prompt in a window of WIDTH columns after a command that ended with CODE, without colours
bashed() {
  TERM=${3:-$TERM} COLUMNS=$1 bash --norc --noprofile -c 'SHLVL=1 COLUMNS='$1'; source '$dir'/prompt.bash
    (exit '$2'); _moon_precmd; printf "%s\n" "${PS1@P}"' | sed $'s/\e\\[[0-9;]*m//g; s/[\001\002]//g'
}
want 'bash' "$(bashed 120 0)" \
  $'\ue0b6\U000f1105  *\ue0b0 \\~/projects/observatory \ue0b0\ue0b0\ue0b0\ue0b0 \uf126  main  \uf017  [0-9][0-9]:[0-9][0-9] \ue0b4 '
want 'bash after a failure' "$(bashed 120 7)" $'* \ue0b0 \uf00d  7 \ue0b4 '
want 'bash in a narrow window' "$(bashed 50 0)" $'\ue0b6*observatory * main *\ue0b4\n❯ '
want 'bash on the text console' "$(bashed 120 1 linux)" \
  $'*  \\~/projects/observatory  main  [0-9][0-9]:[0-9][0-9]  failed 1 > '
for wide in 12 20 30 37 45 60 73 80 95 110 140; do
  shown=$(bashed $wide 1)
  if [[ $shown == *$'\n'* ]]; then most=$(( wide - 1 )); else most=$(( wide - 36 )); fi
  (( ${#${shown%%$'\n'*}} <= most )) || { print -r -- "wrong: bash too wide for $wide: $shown"; exit 1 }
done
print 'ok: bash fits every window'

# ---- fast: nothing on the way to the prompt starts a program
local -F began=$EPOCHREALTIME
repeat 50 { _moon_preexec x x make; _moon_precmd >/dev/null }
local -F each=$(( (EPOCHREALTIME - began) * 1000 / 50 ))
printf 'the prompt takes %.2f ms\n' $each
(( each < 15 )) || { print 'wrong: slower than 15 ms'; exit 1 }

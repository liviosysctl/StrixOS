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
  # The text console ends a colour with a Ctrl O as well
  said=${said//[$'\r\x0f']} line=${${line#$'\n'}//$'\x0f'}
}
setopt extended_glob

ended 0
want 'the bar: time, user, branch, changes, folder' "$line" \
  $'░▒▓ \U000f1105  \uf017  [0-9][0-9]:[0-9][0-9] \ue0b0 \uf2bd  *\ue0b0\ue0b0 \uf126  main  1 changed \ue0b0 \\~/projects/observatory \ue0b0\n● '
want 'the folder stands on the colour of the picture' "$PROMPT" '*%K{5}*%F{232} \~/projects/%Bobservatory%b %k%F{5}*'
want 'a good end leaves nothing' "<$said>" '<>'
ended 1
want 'a failure leaves its code and a ring' "$said / $line" $'○ 1 / *\n○ '
ended 127
want 'and says what it means' "$said" '○ 127 not found'
ended 0 75
want 'a slow command leaves its time' "$said" '● 1 min 15 s'
print '[package]\nname = "observatory"\nversion = "0.3.0"' > Cargo.toml; ended 0
want 'the version of the project' "$line" $'*1 new  \uf487  v0.3.0 \ue0b0*'
print '{ "name": "x", "version": "$(touch ran)" }' > package.json; rm Cargo.toml; ended 0
want 'a version is a number' "$line" $'*2 new|*1 new \ue0b0 \\~*'
rm package.json
ended 0 75 'sudo man zsh'
want 'reading is not slow' "<$said>" '<>'
ended 130
want 'stopped is not failed' "$said" '◐ stopped'

git commit -qam 'fix: another day'
git checkout -qb side HEAD~1; print 'fn moon() { 31 }' > src/moon.rs; git commit -qam 'feat: one more'
git merge main >/dev/null 2>&1
ended 1
want 'a merge in conflict' "$line" $'*  side  merging \ue0b0 1 in conflict \ue0b0*'
git merge --abort

cd src/instruments; ended 0
want 'a folder in the project' "$line" $'*side \ue0b0 \\~/projects/observatory/src/instruments \ue0b0*'
COLUMNS=160 SSH_CONNECTION='192.0.2.1 5 192.0.2.9 22' HOST=mercury.lan; _moon_setup; ended 0
want 'the machine, over SSH' "$line" $'*\ue0b0 \U000f1616  \U000f0379  mercury  \U000f0a5f  192.0.2.9 \ue0b0*'
for COLUMNS in {10..160}; do
  ended 0
  (( ${#${line%%$'\n'*}} < COLUMNS )) || { print -r -- "wrong: too wide for $COLUMNS: $line"; exit 1 }
done
print 'ok: fits every window'
unset SSH_CONNECTION; _moon_setup
SHLVL=2 COLUMNS=100; ended 0
want 'a shell inside another one, with an environment' "$line" $'*\uf489  2  nix \ue0b1 \uf126  side*'
SHLVL=1
(
  TERM=xterm-ghostty; _moon_setup; _moon_draw
  want 'the marks of Ghostty, where nobody else sets them' "$PROMPT" $'*133;A;cl=line*133;P;k=s*133;P;k=s*133;B\a%}'
) || exit 1
TERM=linux; _moon_setup; ended 1
want 'no bar on the text console' "$said / $line" $'o 1 / [0-9][0-9]:[0-9][0-9]  *  side  \\~/projects/observatory/src/instruments\no '
TERM=xterm-256color NO_COLOR=1; _moon_setup; _moon_draw
want 'NO_COLOR' "${${(%)PROMPT}//$'\e'\[(0|1|22)#m}" $'[^\e]#'
unset NO_COLOR; _moon_setup

# ---- on a screen: one bar, at the lowest place
cd $repo
print -r -- "autoload -U compinit; compinit -u; bindkey -e; setopt hist_ignore_space
source $dir/prompt.zsh
later() { print -n \$? > \$HOME/later }; add-zsh-hook precmd later
listens() { print -n . >> \$HOME/listens }; add-zle-hook-widget line-init listens" > $HOME/.zshrc
print -n > $HOME/listens
screen() { tmux -L test -f /dev/null "$@" }
typed() { screen send-keys -t 0 "$@" }
# soon COMMAND...: waits until COMMAND is true, six seconds at most
soon() { repeat 60; do "$@" && return; sleep 0.1; done; return 1 }
# The shell writes a dot whenever it begins to listen. What is typed before that the terminal shows on its own, in
# the middle of the output, as it does with every prompt.
listened() { (( $(wc -c < $HOME/listens) > $1 )) }
runs() { [[ $(screen display-message -p '#{pane_current_command}') == $1 ]] }
shows() { [[ $(screen capture-pane -p) == ${~1} ]] }
# enter KEYS...: types a line and Enter, and waits until the shell listens again
enter() { answered "$@" Enter }
answered() {
  local -i dots=$(wc -c < $HOME/listens)
  typed "$@"
  soon listened $dots || { print -r -- "wrong: no prompt after $*"; screen kill-server; exit 1 }
}
# sees NAME TEXT: the window shows TEXT, or does so soon. The line of the bar stands there as "bar".
sees() {
  local shown i
  for i in {1..60}; do
    shown=$(screen capture-pane -p -S - | sed $'s/^.*\ue0b0.*$/bar/')
    [[ $shown == $2 ]] && { print -r -- "ok: $1"; return }
    sleep 0.1
  done
  print -r -- "wrong: $1, wanted:"; print -r -- "$2"; print 'got:'; print -r -- "$shown"
  screen kill-server; exit 1
}
fresh() { enter; typed C-l; sees 'Ctrl L: the bar at the very top' $'bar\n●' }

screen new-session -d -x 100 -y 24 'sleep 0.5; exec env SHLVL=0 zsh -i'
# An empty screen that is cleared is no history
screen set -g scroll-on-clear off
soon listened 0
sees 'a new window' $'bar\n●'
enter 'echo one'
sees 'after Return the command alone stays' $'│ echo one\none\n\nbar\n●'
enter; enter; enter '  '; enter 'echo two'
sees 'an empty line leaves nothing' $'│ echo one\none\n\n│ echo two\ntwo\n\nbar\n●'
fresh
typed 'half a line'; sees 'a line half written' $'bar\n● half a line'
answered C-c; sees 'Ctrl C' $'│ half a line\n\nbar\n●'
answered C-c; answered C-c; enter false
sees 'a failure, after Ctrl C on nothing' $'│ half a line\n\n│ false\n○ 1\n\nbar\n○'
want 'the hooks of others get the code' "$(<$HOME/later)" 1
fresh
enter 'for i in 1 2; do'; enter 'echo $i'; sees 'a command of several lines, half way' $'│ for i in 1 2; do\n│ echo $i\n│'
enter done; sees 'and at its end' $'│ for i in 1 2; do\n│ echo $i\n│ done\n1\n2\n\nbar\n●'
fresh
long=${(l:120::x:)}
enter ": $long"; sees 'a command longer than the window' $'│ : '${long[1,96]}$'\n'${long[97,-1]}$'\n\nbar\n●'
fresh
screen set-buffer $'echo a\necho b'; screen paste-buffer -p; sees 'several lines pasted' $'bar\n● echo a\necho b'
enter; sees 'and run' $'│ echo a\necho b\na\nb\n\nbar\n●'
fresh
typed 'echo src/m' Tab; soon shows '*echo src/moon.rs*'; typed C-u 'ls src/' Tab; sees 'the completion' $'bar\n● ls src/\ninstruments/  moon.rs'
enter; sees 'Return while it is open' $'│ ls src/\ninstruments  moon.rs\n\nbar\n●'
typed C-r 'echo tw'; soon shows '*● echo two*echo tw_*'; enter
sees 'Return in the search of the history' $'│ ls src/\ninstruments  moon.rs\n\n│ echo two\ntwo\n\nbar\n●'
enter clear; sees clear $'bar\n●'
enter 'clear() { false }; clear'; sees 'a clear that fails' $'│ clear() { false }; clear\n○ 1\n\nbar\n○'
enter 'unfunction clear; clear'; sees 'clear, once more' $'bar\n●'
enter zsh; sees 'a shell in the shell' $'│ zsh\n\nbar\n●'
typed 'sleep 60' Enter; soon runs sleep; answered C-z
sees 'a job put aside' $'│ zsh\n\n│ sleep 60\n^Z\nzsh: suspended  sleep 60\n\nbar\n●'
answered C-d; sees 'Ctrl D while a job waits' $'│ zsh\n\n│ sleep 60\n^Z\nzsh: suspended  sleep 60\n\nzsh: you have suspended jobs.\n\nbar\n●'
answered C-d; enter 'echo out'
sees 'Ctrl D' $'│ zsh\n\n│ sleep 60\n^Z\nzsh: suspended  sleep 60\n\nzsh: you have suspended jobs.\n\n│ echo out\nout\n\nbar\n●'
fresh
enter 'echo one'; enter 'echo two'; typed 'echo here'
sees 'before the window changes' $'│ echo one\none\n\n│ echo two\ntwo\n\nbar\n● echo here'
for wide in 60 40 100 30 120; do
  screen resize-window -x $wide -y 24; sleep 0.4
  sees "a window of $wide columns" $'│ echo one\none\n\n│ echo two\ntwo\n\nbar\n● echo here'
done
typed C-u; enter 'seq 40'; enter; enter; enter
sees 'at the bottom of the window' $'│ echo one\none\n\n│ echo two\ntwo\n\n│ seq 40\n'${(F)${:-{1..40}}}$'\n\nbar\n●'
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
want 'bash' "$(bash --norc --noprofile -c 'SHLVL=1; source '$dir'/prompt.bash; false; _moon_precmd; printf "%s\n" "${PS1@P}"' | sed $'s/\e\\[[0-9;]*m//g; s/[\001\002]//g')" \
  $'○ 1\n\n░▒▓ \U000f1105  \uf017  [0-9][0-9]:[0-9][0-9] \ue0b0*\ue0b0 \uf126  main \ue0b0 \\~/projects/observatory \ue0b0\n○ '
want 'bash on the text console' "$(TERM=linux bash --norc --noprofile -c 'SHLVL=1; source '$dir'/prompt.bash; _moon_precmd; printf "%s\n" "${PS1@P}"' | sed $'s/\e\\[[0-9;]*m//g; s/[\001\002]//g')" \
  $'\n[0-9][0-9]:[0-9][0-9]  *  main  \\~/projects/observatory\n\\* '

# ---- fast: nothing on the way to the prompt starts a program
local -F began=$EPOCHREALTIME
repeat 50 { _moon_preexec x x make; _moon_precmd >/dev/null }
local -F each=$(( (EPOCHREALTIME - began) * 1000 / 50 ))
printf 'the prompt takes %.2f ms\n' $each
(( each < 15 )) || { print 'wrong: slower than 15 ms'; exit 1 }

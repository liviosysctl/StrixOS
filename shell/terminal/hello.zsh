# What the first terminal of a session shows (modules/apps/terminal.nix): the moon as it stands tonight, the day, the
# room on the disk as strokes of a ruler, and below what waits for somebody, if anything does. Everything is read from
# files; only df is started. MOONS is the folder with the pictures (packages/moon), empty on a machine without them.
#
# `hello` shows it again. $1 is the id of the distribution, for the names of its files and commands.

_moon_hello() {
  emulate -L zsh -o extended_glob
  zmodload zsh/datetime zsh/mathfunc
  local accent='%F{5}' second='%F{4}' alert='%F{1}' faint='%F{8}' off='%f'
  [[ -n $NO_COLOR ]] && accent= second= alert= faint= off=
  local full='╷' rest='╷' picture= gap='  '
  # The strokes differ by their colour; where there is none, by their height
  [[ -n $NO_COLOR ]] && full='│'
  [[ $TERM == linux || ${${LC_ALL:-${LC_CTYPE:-$LANG}}:l} != *utf*8* ]] && full='|' rest='.'

  # Days since a new moon; the month of the moon has 29.53 of them
  local -F month=29.530588853
  local -F age=$(( fmod(EPOCHREALTIME / 86400.0 - 10962.6, month) ))
  local -i lit=$(( (1 - cos(2 * 3.14159265358979 * age / month)) * 50 + 0.5 )) day=$(( age / month * 30 + 0.5 ))
  local -a names=('New moon' 'Waxing crescent' 'First quarter' 'Waxing moon' 'Full moon' 'Waning moon' 'Last quarter' 'Waning crescent')
  # The four that are a moment last two days here, what lies between them the rest
  local -i eighth=$(( age / month * 4 ))
  local -F into=$(( age - eighth * month / 4 ))
  local -i which=$(( into < 1 ? eighth * 2 : into > month / 4 - 1 ? (eighth * 2 + 2) % 8 : eighth * 2 + 1 ))
  local moon=$names[which+1]
  (( which % 4 )) && moon+=", $lit % lit"

  local date
  strftime -s date '%A %-d %B' $EPOCHSECONDS
  local -a lines=("%B${date//\%/%%}%b" "$faint${moon//\%/%%}$off")

  local -a disk=(${=${(f)"$(command df --output=size,avail -B1000000 -- $HOME 2>/dev/null)"}[2]})
  if (( $#disk == 2 && disk[1] )); then
    local -i many=24
    local -i used=$(( many - many * disk[2] / disk[1] )) free=$(( disk[2] / 1000 ))
    local ink=$accent
    (( disk[2] * 10 < disk[1] )) && ink=$alert
    local bar="$ink${(pl:used::$full:)}$off$faint${(pl:many-used::$rest:)}$off"
    (( free >= 1000 )) && free=$(( free / 1000 )) bar+="  $free TB free" || bar+="  $free GB free"
    lines+=('' $bar)
  fi

  # What waits. Every one of these is a file that something else keeps up to date.
  local -a waits
  local file=$XDG_RUNTIME_DIR/$1/update.json
  [[ -r $file && "$(<$file)" == *'"available":'[[:space:]]#true* ]] && waits+=("${second}An update is ready$off  $1-update")
  file=/var/lib/$1/backup/status.json
  [[ -r $file && "$(<$file)" == *'"ok":'[[:space:]]#false* ]] && waits+=("${alert}The last backup failed$off  $1-backup")
  if [[ -e /run/booted-system/kernel && ${:-/run/booted-system/kernel}:A != ${:-/run/current-system/kernel}:A ]]; then
    waits+=("${second}The new kernel starts with the next restart$off")
  fi
  lines+=($waits)

  # Over SSH the picture lies on the wrong machine: there the lines stand alone
  if [[ $TERM == (xterm-ghostty|xterm-kitty) && -z $SSH_CONNECTION && -r $MOONS/$(( day % 30 )).png ]] && (( COLUMNS >= 60 )); then
    picture=$MOONS/$(( day % 30 )).png gap=${(l:15:)}
  fi
  print
  if [[ -n $picture ]]; then
    # Five lines of room first, so that nothing scrolls under it; then back, and the picture beside the text
    while (( $#lines < 4 )); do lines+=(''); done
    print -n $'\n\n\n\n\n\e[5A'
    print -rn -- $'\e_Ga=T,f=100,t=f,r=5,C=1,q=2;'"$(print -rn -- $picture | command base64 -w0)"$'\e\\'
    print
  fi
  local line
  for line in $lines; do print -rP -- "$gap$line"; done
  print
}

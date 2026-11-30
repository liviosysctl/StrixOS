# <name>-update [--themes [REPO]]: fetch the new version of the distro and of
# every connected theme repository, and switch to it.
#   --themes [REPO]  only the theme repositories, or the one named (address or
#                    name), as "Update now" in Settings › Themes
#   --watch SINCE    not as root: the update the shell started as a service
#                    (<name>-update.service, after the password in its own window)
#                    since SINCE (seconds since 1970), shown as it runs, in the
#                    terminal the shell opens; ends with the update's exit status
# If the build fails, the old flake.lock stays, and with it the old version. The same when the
# desktop does not come up with the new version: the system goes back by itself (exit 7).
# At the end it says whether there is new firmware (fwupd).
# A theme repository that fails keeps its commit and never stops the update.
usage() {
  echo "Usage: $(basename "$0") [--themes [REPO] | --watch SINCE]"
}

# The service is running from the moment it leaves inactive until it is inactive or failed again
service_running() {
  case $(systemctl show -P ActiveState "$UPDATE_UNIT") in
    activating | active | deactivating | reloading) return 0 ;;
    *) return 1 ;;
  esac
}

# The service was started at SINCE or later
service_started() {
  local left
  left=$(systemctl show -P InactiveExitTimestamp --timestamp=unix "$UPDATE_UNIT")
  [ -n "$left" ] && [ "${left#@}" -ge "$1" ]
}

watch_service() {
  local since=$1 follower status
  journalctl --follow --output=cat --since "@$since" --unit "$UPDATE_UNIT" &
  follower=$!
  for _ in $(seq 50); do
    service_started "$since" && break
    sleep 0.2
  done
  while service_running; do
    sleep 1
  done
  # The last lines reach the journal a moment after the service ends
  sleep 1
  kill "$follower" 2>/dev/null || true
  wait "$follower" 2>/dev/null || true
  status=$(systemctl show -P ExecMainStatus "$UPDATE_UNIT")
  systemctl --user start "$UPDATE_CHECK_UNIT" 2>/dev/null || true
  exit "${status:-1}"
}

themes_only=false
only=""
case "${1:-}" in
  "") ;;
  --themes)
    themes_only=true
    only="${2:-}"
    ;;
  --watch)
    [[ ${2:-} =~ ^[0-9]+$ ]] || {
      usage >&2
      exit 64
    }
    watch_service "$2"
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 64
    ;;
esac

require_root
take_lock

lock="$config_dir/flake.lock"
repos="$config_dir/themes.json"

# The commits of the theme repositories, without the problem notes: only a new
# commit needs a rebuild.
pins() {
  if [ -e "$repos" ]; then
    jq -c '[.repos[]? | {url, rev, themes}]' "$repos" 2>/dev/null || echo broken
  fi
}

# Theme repositories first; their themes come with the same rebuild.
themes_changed=false
themes_failed=false
if [ -n "${THEME_COMMAND:-}" ] && { $themes_only || [ -e "$repos" ]; }; then
  before=$(pins)
  echo "Theme repositories:"
  if ! REPOS_FILE="$repos" "$THEME_COMMAND" repos update ${only:+"$only"}; then
    themes_failed=true
    echo "Not every theme repository could be updated, those keep their commit." >&2
  fi
  if [ "$(pins)" != "$before" ]; then
    themes_changed=true
  fi
elif $themes_only; then
  echo "Themes are switched off on this system." >&2
  exit 64
fi

if $themes_only; then
  if ! $themes_changed; then
    echo "The themes are already up to date."
    if $themes_failed; then exit 6; fi
    exit 0
  fi
  if ! "$REBUILD" switch; then
    echo "Rebuild failed, the new themes come with the next one." >&2
    exit 3
  fi
  if $themes_failed; then exit 6; fi
  exit 0
fi

# New firmware for the machine and its devices (fwupd) is only announced: installing it wants
# a restart, which is the person's to decide.
firmware() {
  [ -n "${FWUPDMGR:-}" ] || return 0
  "$FWUPDMGR" refresh >/dev/null 2>&1 || return 0
  if "$FWUPDMGR" get-updates >/dev/null 2>&1; then
    echo "New firmware is available: fwupdmgr update installs it."
  fi
}

# What the shell of USER (with the id UID) says to "is the screen locked": true, false, or nothing
# when it does not run or does not work
shell_says() {
  runuser -u "$1" -- env XDG_RUNTIME_DIR="/run/user/$2" \
    "$SHELL_QS" -c "$SHELL_CONFIG" ipc call lock locked 2>/dev/null || true
}

# The desktop must come up with the new version. For everyone at the desktop the shell is started
# again, which also shows the new version at once, and has to answer within 20 seconds. A locked
# screen is left alone: its lock cannot be started again under it.
restarted=()
shell_works() {
  [ -n "${SHELL_UNIT:-}" ] || return 0
  local uid user answer
  while read -r uid user _; do
    [ "$(shell_says "$user" "$uid")" = false ] || continue
    restarted+=("$user")
    systemctl --machine="$user@.host" --user restart "$SHELL_UNIT" || return 1
    answer=""
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      sleep 2
      answer=$(shell_says "$user" "$uid")
      [ -z "$answer" ] || break
    done
    [ -n "$answer" ] || return 1
  done < <(loginctl list-users --no-legend)
}

# An interrupted run left flake.lock.prev behind: the state before it counts.
if [ -e "$lock.prev" ]; then
  mv -f "$lock.prev" "$lock"
  echo "Restored $lock from an interrupted update." >&2
fi

cp -p "$lock" "$lock.prev"
trap 'mv -f "$lock.prev" "$lock"; exit 130' INT TERM

# The commit the branch stands at, asked from the Git server of GitHub and handed to Nix. By itself
# Nix asks the API of GitHub, which answers one address only 60 times an hour (a school or an
# office shares one), and takes its last answer for the newest when it gets none.
override=()
key=$(jq -r --arg id "${CONFIG_ATTR:-}" '.nodes.root.inputs[$id] // empty' "$lock" 2>/dev/null || true)
if [ -n "$key" ]; then
  read -r kind owner repo ref < <(jq -r --arg key "$key" \
    '.nodes[$key].original | [.type, .owner, .repo, .ref] | map(. // "-") | join(" ")' "$lock") || true
  # The branch flake.nix names counts: after its url changed (stable to main), flake.lock still
  # names the old one until the next update
  declared=$(nix eval --raw --impure --expr "(import $config_dir/flake.nix).inputs.$CONFIG_ATTR.url" \
    2>/dev/null || true)
  if [[ $declared =~ ^github:([^/]+)/([^/?]+)/([^/?]+)$ ]]; then
    kind=github owner=${BASH_REMATCH[1]} repo=${BASH_REMATCH[2]} ref=${BASH_REMATCH[3]}
  fi
  if [ "${kind:-}" = github ] && [ "${ref:--}" != - ]; then
    rev=$(git ls-remote "https://github.com/$owner/$repo" "refs/heads/$ref" "refs/tags/$ref" 2>/dev/null \
      | head -n 1 | cut -f 1 || true)
    if [ -z "$rev" ]; then
      mv -f "$lock.prev" "$lock"
      echo "Could not reach GitHub. Check the network." >&2
      exit 5
    fi
    override=(--override-input "$CONFIG_ATTR" "github:$owner/$repo/$rev")
  fi
fi

# --refresh: Nix remembers for an hour what it fetched
if ! nix flake update --refresh --flake "$config_dir" "${override[@]}"; then
  mv -f "$lock.prev" "$lock"
  echo "Could not fetch the update. Check the network." >&2
  exit 5
fi

if cmp -s "$lock" "$lock.prev" && ! $themes_changed; then
  rm -f "$lock.prev"
  echo "Already up to date."
  firmware
  exit 0
fi

if ! "$REBUILD" switch; then
  mv -f "$lock.prev" "$lock"
  echo "Update failed, the previous version stays active." >&2
  exit 3
fi

if ! shell_works; then
  echo "The desktop does not come up with the new version: going back to the previous one." >&2
  mv -f "$lock.prev" "$lock"
  "$REBUILD" switch --rollback || echo "Could not go back. Start the previous version from the boot menu." >&2
  for user in "${restarted[@]}"; do
    systemctl --machine="$user@.host" --user restart "$SHELL_UNIT" || true
  done
  exit 7
fi

rm -f "$lock.prev"
firmware

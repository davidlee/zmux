#!/bin/sh
# Writes state $1 on the zmx session around it, and prints that session's labels: the
# one command a harness calls. Always exits 0, and prints nothing when nothing was
# written, so a harness needs no test of its own for a session. A jail has its own
# zmx-state, with this contract, which relays to the host (flakes:IMP-070).
#
# What it writes on the session it also writes on each orrery window that shows the
# session, as the attributes zmux/project and zmux/state, with the session's name as
# zmx/session: a rule in orrery reads only what the window holds (IMP-021, IMP-023).
#   --window NAME  does that alone for session NAME, and writes no label: for a caller
#                  that knows the window is new or the labels changed.
#   --sweep        does it for every session a window shows, and clears the three
#                  attributes from a window that no longer shows its session: for a
#                  caller about to read them, such as orrery's picker.

# $ZMX_ORRERY names the program; empty turns the windows off.
orrery=${ZMX_ORRERY-orrery}

has_orrery() {
  [ -n "$orrery" ] && command -v "$orrery" >/dev/null 2>&1
}

# Orrery's client bounds its own wait, so a hook can't hang on it.
orrery_call() {
  ORRERY_TIMEOUT=1 "$orrery" "$@" </dev/null 2>/dev/null
}

# A row of `pid ppid args` for each process.
processes() {
  ps -eo pid=,ppid=,args= 2>/dev/null
}

# For awk, on such a row: the session its process attaches to, else "". The process is
# `zmx attach [--labels KEY=VALUE…] NAME [COMMAND…]`, as the wrapper and `zmx-new`
# spell it. A session's server has its creating client's arguments, so it answers too.
# shellcheck disable=SC2016 # awk's fields, not the shell's
attached_session='function attached_session(  field) {
  if ($3 !~ /(^|\/)zmx$/ || $4 != "attach") return ""
  for (field = 5; field <= NF; field++)
    if ($field != "--labels" && $field !~ /=/) return $field
  return ""
}'

# The pids of the clients of session $1. A process whose parent is one too is the
# server under its creating client, which is in the same window.
clients() {
  processes | awk -v session="$1" "$attached_session"'
    attached_session() == session { parent[$1] = $2; pids[++count] = $1 }
    END { for (i = 1; i <= count; i++) if (!(parent[pids[i]] in parent)) print pids[i] }'
}

# Writes session $1, and the project and state among labels $2, onto the window of
# each of its clients. A client in no window, no client and no orrery are nothing to
# report.
window_attributes() {
  has_orrery || return 0

  # A label is a token of [a-zA-Z0-9._-], so it is a JSON string as it stands; a
  # session's name must be one to be written. The last of a key wins.
  case $1 in
    '' | *[!a-zA-Z0-9._-]*) return 0 ;;
  esac
  project=''
  state=''
  for pair in $2; do
    case $pair in
      project=*) project=${pair#*=} ;;
      state=*) state=${pair#*=} ;;
    esac
  done
  attributes="{\"zmx/session\":\"$1\"${project:+,\"zmux/project\":\"$project\"}${state:+,\"zmux/state\":\"$state\"}}"

  # In the foreground, so that two reports land in order.
  written=''
  for pid in $(clients "$1"); do
    orrery_call set-window-attributes "process=$pid" "$attributes" >/dev/null && written=1
  done
  # An orrery that knows no `process=PID` (before its IMP-244) has the command of the
  # user's config, or failing that the one window its launcher tagged.
  [ -n "$written" ] ||
    orrery_call set-zmx-session-attributes "$1" "$attributes" >/dev/null ||
    orrery_call set-window-attributes "zmx/session=$1" "$attributes" >/dev/null || :
}

# What `zmx get` says of session $1, on its windows.
window_labels() {
  labels=$(zmx get "$1" </dev/null 2>/dev/null) || return 0
  window_attributes "$1" "$labels"
}

# A window shows a session when it is the nearest window around one of the session's
# clients, as orrery resolves `process=PID`. A window tagged with a session it does not
# show loses what zmux wrote; then every session shown is written again, which covers a
# window opened since its session last reported. A window with no pid, or a tag that is
# not zmux's, is left alone.
sweep() {
  has_orrery || return 0
  # `id pid session` for each window, on one line; `/` where there is no session.
  windows=$(orrery_call --json windows | jq -r '
    [.[] | select(.pid) | .id, .pid,
      (.attributes["zmx/session"] | if type == "string" and test("^[a-zA-Z0-9._-]+$") then . else "/" end)]
    | join(" ")' 2>/dev/null) || return 0

  processes | awk -v windows="$windows" "$attached_session"'
    BEGIN {
      fields = split(windows, window, " ")
      for (i = 2; i <= fields; i += 3) has_window[window[i]] = 1
    }
    { parent[$1] = $2 }
    (session = attached_session()) != "" { pids[++count] = $1; attached[$1] = session }
    END {
      for (i = 1; i <= count; i++) {
        session = attached[pids[i]]
        for (pid = pids[i]; pid in parent && !(pid in has_window); pid = parent[pid]);
        if (!(pid in has_window)) continue
        shown[pid, session] = 1
        if (!(session in listed)) { listed[session] = 1; sessions[++shows] = session }
      }
      for (i = 1; i <= fields; i += 3)
        if (window[i + 2] != "/" && !((window[i + 1], window[i + 2]) in shown)) print "clear", window[i]
      for (i = 1; i <= shows; i++) print "show", sessions[i]
    }' |
    while read -r verb subject; do
      case $verb in
        clear)
          orrery_call set-window-attributes "@$subject" \
            '{"zmx/session":null,"zmux/project":null,"zmux/state":null}' >/dev/null
          ;;
        show) window_labels "$subject" ;;
      esac
    done
}

case ${1:-} in
  --window)
    [ -z "${2:-}" ] || window_labels "$2"
    exit 0
    ;;
  --sweep)
    sweep
    exit 0
    ;;
esac

[ -n "${ZMX_SESSION:-}" ] || exit 0

# `done` and `failed` are a dispatcher's (ADR-002).
case ${1:-} in
  working | blocked) ;;
  *) exit 0 ;;
esac

zmx set . "state=$1" </dev/null >/dev/null 2>&1 || exit 0

# The write stood, so a title still has something to show.
labels=$(zmx get . </dev/null 2>/dev/null) || :
window_attributes "$ZMX_SESSION" "$labels state=$1"
printf '%s' "${labels:-state=$1}"

#!/bin/sh
# Writes state $1 on the zmx session around it, and prints that session's labels: the
# one command a harness calls. Always exits 0, and prints nothing when nothing was
# written, so a harness needs no test of its own for a session. A jail has its own
# zmx-state, with this contract, which relays to the host (flakes:IMP-070).
#
# What it writes on the session it also writes on the session's orrery window, as the
# attributes zmux/project and zmux/state, since a rule in orrery reads only what the
# window holds (IMP-021). `--window NAME` does that alone, for session NAME, and
# writes no label: for a caller that knows the window is new or the labels changed.

# Writes the project and state among labels $2 onto the windows that show session $1,
# as orrery finds them; failing that, onto the one its launcher tagged zmx/session. No
# such window or no orrery is nothing to report. $ZMX_ORRERY names the program; empty turns this off.
window_attributes() {
  orrery=${ZMX_ORRERY-orrery}
  [ -n "$orrery" ] && command -v "$orrery" >/dev/null 2>&1 || return 0

  # A label is a token of [a-zA-Z0-9._-], so it is a JSON string as it stands. The
  # last of a key wins.
  project=''
  state=''
  for pair in $2; do
    case $pair in
      project=*) project=${pair#*=} ;;
      state=*) state=${pair#*=} ;;
    esac
  done
  attributes=${project:+\"zmux/project\":\"$project\"}
  attributes=$attributes${state:+${attributes:+,}\"zmux/state\":\"$state\"}
  [ -n "$attributes" ] || return 0

  # In the foreground, so that two reports land in order; orrery's client bounds its
  # own wait, so a hook can't hang on it.
  # By session, so that every window showing it is written, however it was opened
  # (orrery IMP-244); an orrery without that command writes the tagged window.
  ORRERY_TIMEOUT=1 "$orrery" set-zmx-session-attributes "$1" "{$attributes}" \
    </dev/null >/dev/null 2>&1 ||
    ORRERY_TIMEOUT=1 "$orrery" set-window-attributes "zmx/session=$1" "{$attributes}" \
      </dev/null >/dev/null 2>&1 || :
}

if [ "${1:-}" = --window ]; then
  [ -n "${2:-}" ] || exit 0
  labels=$(zmx get "$2" </dev/null 2>/dev/null) || exit 0
  window_attributes "$2" "$labels"
  exit 0
fi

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

#!/bin/sh
# Run a command in a new `<identifier>.<nn>` session, or a shell with no command.
#
# A caller of the wrapper, not part of it (ADR-003): it composes the name and
# the `project` and `id` labels, and leaves the scope to `zmx attach`. A command
# that a session would harm runs directly. A session swallows the command's exit
# status, and loses the output of one that exits at once, so a wrong guess errs
# towards running directly, which is what the caller would have got without this
# script. A command someone stays to talk to gets ZMX_NEW_RUNNER, a word-split
# argv prefix, both in its new session and, inside a session already, in place
# of this script.
#
# The name says where the session belongs. The project is the repository, so
# every worktree of a repo shares one `project` label; the identifier adds the
# worktree when there is one. git answers that, and `--identity` prints it.
# Where the shared project registry declares the repository, the project is the
# name declared there (IMP-020).
#
# `--detach` and `--close` are a dispatcher's contract, not an interactive
# caller's: the first starts a session it can prove it created and prints a handle
# naming that one instance, the second ends exactly the instance the handle names.
#
# `zmx`, `git`, `flock`, `date` and `sleep` are addressed by absolute path,
# substituted at build time. Everything else is shell builtins: the user's PATH
# stays the user's. The one program looked up on it is the registry's, which is
# optional and not ours to carry.
set -u

ZMX='@zmx@'
GIT='@git@'
FLOCK='@flock@'
DATE='@date@'
SLEEP='@sleep@'

tab=$(printf '\t')
newline='
'

# Reads the harness's argv, not its name: a subcommand, a prompt or a one-shot
# flag means nobody is staying to talk to it.
is_one_shot() {
  case ${1-} in
    '' | -*) ;;
    *) return 0 ;;
  esac
  for arg; do
    case $arg in
      -p | --print | -v | --version | -h | --help) return 0 ;;
    esac
  done
  return 1
}

# Someone is staying to talk to an argv when there is a terminal on both ends
# and it is not one-shot. Being in a session is another question, asked later,
# and only chooses between exec and attach.
is_interactive() {
  [ -t 0 ] && [ -t 1 ] || return 1
  shift
  ! is_one_shot "$@"
}

# The nearest directory that is a project, by active-projects' markers, or the
# working directory. $HOME is never one, even when it is a repository.
project_dir() {
  dir=$PWD
  while [ -n "$dir" ] && [ "$dir" != "${HOME:-}" ]; do
    if [ -e "$dir/.git" ] || [ -e "$dir/.jj" ] || [ -e "$dir/.project" ]; then
      printf '%s' "$dir"
      return
    fi
    dir=${dir%/*}
  done
  printf '%s' "$PWD"
}

# A name holds one dot, so the project can't hold any.
fold_dots() {
  rest=$1
  while [ "${rest#*.}" != "$rest" ]; do
    rest=${rest%%.*}_${rest#*.}
  done
  printf '%s' "$rest"
}

# A project, a worktree or a part of one as both a name and a label can hold it:
# the dot folded above, then every character the wrapper's label rule would
# rewrite replaced with `-`. The name and its `project` label are one rule, so a
# repository called `my project` names and labels as `my-project`.
name_part() {
  rest=$(fold_dots "$1")
  out=
  while [ -n "$rest" ]; do
    char=${rest%"${rest#?}"}
    rest=${rest#?}
    case $char in
      [a-zA-Z0-9_-]) out=$out$char ;;
      *) out=$out- ;;
    esac
  done
  printf '%s' "$out"
}

# Whether a directory is $HOME, however $HOME is spelled: through a symlink, or
# with a trailing slash. No $HOME, or one that cannot be entered, matches none.
is_home() {
  [ -n "${HOME:-}" ] || return 1
  [ "$1" = "$HOME" ] && return 0
  physical=$(cd "$HOME" 2>/dev/null && pwd -P) || return 1
  [ "$1" = "$physical" ]
}

# git's two absolute paths for $PWD, one per line: the repository's common dir
# and this worktree's git dir. Nothing when git cannot answer.
git_layout() {
  "$GIT" rev-parse --path-format=absolute --git-common-dir --git-dir 2>/dev/null
}

# Whether a worktree other than the one named has an admin name that folds to
# the given part.
folds_like_another() {
  for other in "$1"/worktrees/*; do
    [ -e "$other" ] || continue
    [ "${other##*/}" = "$2" ] && continue
    if [ "$(name_part "${other##*/}")" = "$3" ]; then
      return 0
    fi
  done
  return 1
}

# A linked worktree's part of the identifier: its admin name, the name git keeps
# unique under `<common dir>/worktrees/`, less a leading `<project ID>-`, then
# made a name part. The stripping is skipped when it would leave nothing or name
# a second worktree the same; only admin names that sanitise alike themselves
# leave two worktrees sharing an identifier, and those then share a number
# sequence too.
worktree_part() {
  stripped=$(name_part "${3#"$1"-}")
  if [ -n "$stripped" ] && ! folds_like_another "$2" "$3" "$stripped"; then
    printf '%s' "$stripped"
    return
  fi
  name_part "$3"
}

# The name the shared project registry declares for $PWD; fails when it has
# none. The registry is asked through ZMX_PROJECT_FOR, by default
# `orrery-project-for` on PATH, which also reads a linked worktree back to its
# repository; empty asks nothing. It is optional, so a program that is missing,
# fails, or answers with what is not a name part as it stands, is no answer, and
# says nothing.
registry_project() {
  [ -n "${ZMX_PROJECT_FOR-orrery-project-for}" ] || return 1
  declared=$("${ZMX_PROJECT_FOR-orrery-project-for}" --field name "$PWD" 2>/dev/null) || return 1
  [ -n "$declared" ] && [ "$(name_part "$declared")" = "$declared" ] || return 1
  printf '%s' "$declared"
}

# Sets `project` and `identifier` from git, the project being $1 when that is
# not empty, failing where git cannot name an
# ordinary repository: none above $PWD, two lines that do not name a common dir
# and a git dir, a common dir not named `.git` (a bare or separate git dir), or a
# main dir that is $HOME, however $HOME is spelled.
git_identity() {
  layout=$(git_layout) || return 1
  common_dir=''
  git_dir=''
  { IFS= read -r common_dir; IFS= read -r git_dir; } <<EOF
$layout
EOF
  if [ -z "$common_dir" ] || [ -z "$git_dir" ]; then
    return 1
  fi
  main_dir=${common_dir%/.git}
  [ "$main_dir" != "$common_dir" ] || return 1
  if is_home "$main_dir"; then
    return 1
  fi
  project=${1:-$(name_part "${main_dir##*/}")}
  identifier=$project
  [ "$git_dir" = "$common_dir" ] && return 0
  identifier="$project-$(worktree_part "$project" "$common_dir" "${git_dir##*/}")"
}

# Sets `project` and `identifier` for $PWD. The project is the registry's where
# it declares one. Otherwise, and for the worktree in either case, git answers
# where it can name the repository; the markers do where it cannot, and there
# the two are equal.
identity() {
  declared=$(registry_project) || declared=
  if ! git_identity "$declared"; then
    dir=$(project_dir)
    project=${declared:-$(name_part "${dir##*/}")}
    identifier=$project
  fi
}

# One above the highest number in use. A name is never reused: attaching to a
# live session joins it, and the command is dropped without a word.
next_number() {
  "$ZMX" ls --short 2>/dev/null | {
    highest=0
    while IFS= read -r name; do
      number=${name#"$1".}
      case $number in
        "$name" | '' | 0* | *[!0-9]*) continue ;;
      esac
      [ "$number" -le "$highest" ] || highest=$number
    done
    printf '%s' $((highest + 1))
  }
}

# One line on stderr and exit 2: the caller wrote something the contract does not
# have a meaning for, so nothing here reaches zmx or takes the lock.
usage() {
  printf 'zmx-new: %s\n' "$1" >&2
  exit 2
}

# One line on stderr and exit 1: the call cannot go on, and nothing it does to zmx
# may happen unaudited.
fail() {
  printf 'zmx-new: %s\n' "$1" >&2
  exit 1
}

# Whether a field is a number a handle can carry: `--close` parses digits only, so
# a session whose pid or created is anything else has no handle to print.
is_number() {
  case ${1-} in
    '' | *[!0-9]*) return 1 ;;
  esac
  return 0
}

# The lock that serialises the launchers: `--detach` holds it from the number it
# picks to the session it proves, `--close` from the handle it parses to the kill
# it makes. $ZMX_DIR when the caller has one, else the runtime dir. Any background
# child must close fd 9, or the session it creates would hold the lock forever. A
# lock that cannot be opened or taken stops the call: what it would do to zmx,
# another launcher could be doing at the same time.
take_lock() {
  lock_file=${ZMX_DIR:-${XDG_RUNTIME_DIR:-/tmp}}/zmx-new.lock
  # `exec` is a special builtin, so a failed redirection can end the shell without
  # a word (dash does, bash does not): the open that reports it is the one in a
  # subshell. Append, so a taken lock is never truncated under its holder.
  (exec 9>>"$lock_file") 2>/dev/null || fail "cannot open the lock: $lock_file"
  exec 9>>"$lock_file"
  "$FLOCK" 9 || fail "cannot take the lock: $lock_file"
}

# One session's pid, created and cmd from one full-form `zmx list`, in
# $session_pid, $session_created and $session_cmd; fails when NAME is not there.
# A list call that failed is not an answer either, so it sets $list_failed too: a
# caller that must not confuse "cannot ask" with "not there" can tell the two
# apart. The lead differs — two spaces, or an arrow for the caller's own session — so
# nothing here reads it: the first tab field is stripped through `name=`, and the
# fields after it are matched by key. The first `cmd=` only, because labels follow
# it and a caller's argv may hold anything, `cmd=` and tabs included.
list_session() {
  session_pid=''
  session_created=''
  session_cmd=''
  list_failed=''
  listing=$("$ZMX" list 2>/dev/null) || {
    list_failed=1
    return 1
  }
  while IFS= read -r s_line; do
    case $s_line in
      *"$tab"*) ;;
      *) continue ;;
    esac
    s_first=${s_line%%"$tab"*}
    s_rest=${s_line#*"$tab"}
    s_name=${s_first##*name=}
    [ "$s_name" = "$1" ] || continue
    s_pid_seen=''
    s_created_seen=''
    s_cmd_seen=''
    while :; do
      case $s_rest in
        *"$tab"*) s_field=${s_rest%%"$tab"*} s_rest=${s_rest#*"$tab"} s_more=1 ;;
        *) s_field=$s_rest s_rest='' s_more='' ;;
      esac
      case $s_field in
        pid=*)
          [ -n "$s_pid_seen" ] || { session_pid=${s_field#pid=} s_pid_seen=1; }
          ;;
        created=*)
          [ -n "$s_created_seen" ] || { session_created=${s_field#created=} s_created_seen=1; }
          ;;
        cmd=*)
          [ -n "$s_cmd_seen" ] || { session_cmd=${s_field#cmd=} s_cmd_seen=1; }
          ;;
      esac
      [ -n "$s_more" ] || break
    done
    return 0
  done <<EOF
$listing
EOF
  return 1
}

# Stops this launch's own background client, by the pid `$!` gave, and reaps it.
# Only the client: a session is zmx's to end, and only with proof. The wait is
# bounded, because the lock and the caller wait with it: a client that does not
# die is left to the shell to reap rather than holding the launch forever.
stop_client() {
  kill "$1" 2>/dev/null
  ( "$SLEEP" 1; kill -s ALRM $$ 2>/dev/null ) 9>&- >/dev/null 2>&1 &
  n_timer=$!
  # The trap stays installed: a timer that fires just after the reap must not end
  # the shell by default action.
  trap 'kill "$n_timer" 2>/dev/null' ALRM
  wait "$1" 2>/dev/null
  kill "$n_timer" 2>/dev/null
  wait "$n_timer" 2>/dev/null
  return 0
}

# Polls the full-form list for TARGET to carry LAUNCH as its cmd, spending at
# most $n_polls calls: about five seconds for the whole call, retries included, so
# a session that never appears cannot hold the lock and the caller for longer. A
# session with another cmd is a peer's — this call's client joined it and its argv
# was dropped — so that answer is no at once, not after the timeout. Returns 0 for
# this launch's session, 1 for a peer's, 2 for a spent budget and 3 for a session
# whose cmd is this launch's but whose pid or created is no handle's: this call
# created it, so it is this call's to end, and nothing here may print it.
await_launch() {
  while [ "$n_polls" -gt 0 ]; do
    n_polls=$((n_polls - 1))
    if list_session "$1"; then
      [ "$session_cmd" = "$2" ] || return 1
      if is_number "$session_pid" && is_number "$session_created"; then
        return 0
      fi
      return 3
    fi
    "$SLEEP" 0.1
  done
  return 2
}

# `--detach CMD...`: the ordinary wrapped attach, started in the background and
# detached from the caller, returning NAME@PID-CREATED only once the session's
# cmd proves this call created it. The nonce is what makes that proof possible:
# no other launcher produces `env ZMX_NEW_LAUNCH=<nonce> CMD...`, whatever argv
# the caller passed. ZMX_NEW_RUNNER is never applied — the runner belongs to an
# interactive caller — and an inherited ZMX_SESSION is dropped, because it would
# stop zmx from creating at all.
new_detach() {
  [ $# -gt 0 ] || usage '--detach needs a command'
  # A tab or a newline cannot survive `zmx list`, so the cmd could never prove the
  # session and three would be started: refuse before the lock and before zmx.
  for arg; do
    case $arg in
      *"$tab"* | *"$newline"*) usage 'a --detach command cannot hold a tab or a newline' ;;
    esac
  done
  unset ZMX_SESSION
  nonce="$$-$("$DATE" +%s%N)"
  launch="env ZMX_NEW_LAUNCH=$nonce"
  for arg; do launch="$launch $arg"; done
  identity
  take_lock
  n_polls=50
  n_attempt=0
  while [ "$n_attempt" -lt 3 ]; do
    n_attempt=$((n_attempt + 1))
    number=$(next_number "$identifier")
    target=$identifier.$number
    "$ZMX" attach --labels "project=$project id=$number" "$target" \
      env "ZMX_NEW_LAUNCH=$nonce" "$@" </dev/null >/dev/null 2>&1 9>&- &
    client=$!
    await_launch "$target" "$launch"
    case $? in
      0)
        printf '%s@%s-%s\n' "$target" "$session_pid" "$session_created"
        exit 0
        ;;
      3)
        # Its cmd is this call's, so it is this call's to end; the failure path
        # below is where the kill happens, once, with nothing on stdout.
        stop_client "$client"
        break
        ;;
    esac
    stop_client "$client"
    [ "$n_polls" -gt 0 ] || break
  done
  # A session that appeared after the last poll is still this call's own late
  # creation if its cmd says so, and only then is it this call's to kill.
  if list_session "$target" && [ "$session_cmd" = "$launch" ]; then
    "$ZMX" kill "$target"
  fi
  printf 'zmx-new: no session %s carried this launch\n' "$target" >&2
  exit 1
}

# `--close NAME@PID-CREATED`: end the one session instance the handle names, and
# no other. The name alone would not do: numbers are reused, so a stale handle
# would close whatever took the name. An instance that is already gone is nothing
# to close, and one whose pid or created differs is someone else's.
new_close() {
  [ $# -eq 1 ] || usage '--close takes one handle'
  handle=$1
  case $handle in
    *@*) ;;
    *) usage "not a handle: $handle" ;;
  esac
  target=${handle%@*}
  handle_tail=${handle##*@}
  case $handle_tail in
    *-*-*) usage "not a handle: $handle" ;;
    *-*) p_pid=${handle_tail%-*} p_created=${handle_tail#*-} ;;
    *) usage "not a handle: $handle" ;;
  esac
  case $target in
    '') usage "not a handle: $handle" ;;
  esac
  case $p_pid in
    '' | *[!0-9]*) usage "not a handle: $handle" ;;
  esac
  case $p_created in
    '' | *[!0-9]*) usage "not a handle: $handle" ;;
  esac
  take_lock
  if ! list_session "$target"; then
    # A list that failed is not an absent session: nothing here can say what holds
    # the name, so nothing is closed and the caller is told.
    [ -z "$list_failed" ] || fail "cannot read the session list"
    exit 0
  fi
  if [ "$session_pid" = "$p_pid" ] && [ "$session_created" = "$p_created" ]; then
    "$ZMX" kill "$target"
    exit $?
  fi
  printf 'zmx-new: %s is another instance now; left it alone\n' "$target" >&2
  exit 0
}

# The dispatcher's two verbs, ahead of every rule about terminals, argv and
# sessions: hcom calls `--detach` off a terminal and from inside a session, which
# is exactly what those rules would otherwise annex.
case ${1-} in
  --detach)
    shift
    new_detach "$@"
    ;;
  --close)
    shift
    new_close "$@"
    ;;
esac

# A shell session can't nest, and a failed attach leaves the caller in the outer
# session, where an `exit` meant for the new one ends it.
if [ $# -eq 0 ] && [ -n "${ZMX_SESSION:-}" ]; then
  printf 'zmx-new: already in session %s\n' "$ZMX_SESSION" >&2
  exit 1
fi

# The one implementation of the naming rule, for other tools to call: two lines
# and an exit, with no session to join, no command to run and nothing asked of
# zmx — so it answers inside a session and off a terminal too.
if [ "${1-}" = --identity ]; then
  identity
  printf 'project=%s\nidentifier=%s\n' "$project" "$identifier"
  exit 0
fi

# A one-shot, or a run with no terminal, is what the caller would have got
# without this script: no runner, and no zmx call.
if [ $# -gt 0 ] && ! is_interactive "$@"; then
  exec "$@"
fi

# The runner is data, an argv prefix word-split on purpose, and only an
# interactive command sees it. Inside a session it runs in place of this
# script, because zmx can't nest.
if [ $# -gt 0 ]; then
  # shellcheck disable=SC2086 # the runner is argv in a variable; the split is the point
  set -- ${ZMX_NEW_RUNNER:-} "$@"
  if [ -n "${ZMX_SESSION:-}" ]; then
    exec "$@"
  fi
fi

identity
number=$(next_number "$identifier")
exec "$ZMX" attach --labels "project=$project id=$number" "$identifier.$number" "$@"

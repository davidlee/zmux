#!/usr/bin/env bash
# argv assertions for the zmx wrapper.
#
# A stub `zmx` and a stub `systemd-run` record their argv, and the wrapper is
# built with the stub's path substituted for the real binary, exactly as the
# derivation does. Nothing here runs a real zmx or a real systemd, and nothing
# outlives a case (CON-004): what is asserted is the argv a caller builds.
set -uo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$here/.." && pwd)
wrapper_src=$root/pkgs/zmx/wrapper.sh
launcher_src=$root/pkgs/zmx-new/zmx-new.sh

if [ ! -f "$wrapper_src" ]; then
  printf 'FAIL no wrapper to test: %s\n' "$wrapper_src" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
work=$tmp/work

# --- fixture ---------------------------------------------------------------

# One directory per concern, reset before every case. `bin` holds the built
# wrapper, the zmx stub and the systemd-run stub; `bare` is an empty PATH, for
# the machine with no usable user systemd. The stubs are pure shell, so an
# empty PATH is enough to run them.
setup() {
  # git, resolved once here, before any PATH narrows, and substituted into the
  # launcher exactly as the derivation substitutes @git@.
  GIT=$(command -v git) || {
    printf 'no git on PATH\n' >&2
    return 1
  }
  # flock, date and sleep likewise: the launcher is builtins-only and its tests
  # run with an empty PATH, so each is substituted as @flock@/@date@/@sleep@.
  FLOCK=$(command -v flock) || {
    printf 'no flock on PATH\n' >&2
    return 1
  }
  DATE=$(command -v date) || {
    printf 'no date on PATH\n' >&2
    return 1
  }
  SLEEP=$(command -v sleep) || {
    printf 'no sleep on PATH\n' >&2
    return 1
  }
  # timeout likewise: a launcher call a case makes is bounded, so one that waits
  # forever fails its case instead of hanging the suite.
  TIMEOUT=$(command -v timeout) || {
    printf 'no timeout on PATH\n' >&2
    return 1
  }
  call_timeout=30
  rm -rf -- "$work"
  mkdir -p "$work/bin" "$work/bare" "$work/home" "$work/zmx-dir" "$work/zmx-argv" "$work/sd-argv" "$work/harness-argv"
  : > "$work/sessions"
  printf '0\n' > "$work/zmx-seq"
  # The stub's full-form list counter: which list call a record first shows on.
  printf '0\n' > "$work/list-seq"
  printf '0\n' > "$work/sd-seq"
  export ZMX_STUB_SESSIONS=$work/sessions \
    ZMX_STUB_SEQ=$work/zmx-seq \
    ZMX_STUB_LOG=$work/zmx-argv \
    SD_STUB_SEQ=$work/sd-seq \
    SD_STUB_LOG=$work/sd-argv \
    HARNESS_STUB_LOG=$work/harness-argv \
    ZMX_STUB_LIST_SEQ=$work/list-seq \
    ZMX_DIR=$work/zmx-dir
  unset ZMX_RAW ZMX_LAUNCHER ZMX_SESSION ZMX_NEW_RUNNER ZMX_PROJECT_FOR ZMX_STUB_RUN_EXIT ZMX_STUB_RUN_HOLD ZMX_STUB_WAIT_EXIT ZMX_STUB_SET_FAIL SD_STUB_FAIL HARNESS_STUB_EXIT
  unset ZMX_STUB_ATTACH_FROM ZMX_STUB_ATTACH_HOLD ZMX_STUB_KILL_EXIT
  unset ZMX_STUB_LABELS ZMX_STUB_LIST_FAIL ZMX_STUB_LIST_PID
  install -m 0755 "$here/stubs/zmx" "$work/bin/zmx-stub" || return 1
  install -m 0755 "$here/stubs/systemd-run" "$work/bin/systemd-run" || return 1
  sed "s|@zmx@|$work/bin/zmx-stub|" "$wrapper_src" > "$work/bin/zmx" || return 1
  chmod 0755 "$work/bin/zmx"
  install -m 0755 "$here/stubs/harness" "$work/bin/harness" || return 1
  sed "s|@zmx@|$work/bin/zmx|; s|@git@|$GIT|; s|@flock@|$FLOCK|; s|@date@|$DATE|; s|@sleep@|$SLEEP|" \
    "$launcher_src" > "$work/bin/zmx-new" || return 1
  chmod 0755 "$work/bin/zmx-new"
}

# The wrapper, with the systemd-run stub on PATH and without it.
zmx_on_path() { PATH=$work/bin "$work/bin/zmx" "$@"; }
zmx_bare() { PATH=$work/bare "$work/bin/zmx" "$@"; }

# The launcher, from a directory, with and without a terminal. on-a-tty.exp gives
# it a pty, and carries the launcher's status out.
# GIT_CEILING_DIRECTORIES=$work keeps the launcher's own git discovery inside
# the fixture, so a repository enclosing $tmp can never leak in.
launcher_argv() {
  printf 'cd %q && PATH=%q HOME=%q GIT_CEILING_DIRECTORIES=%q' \
    "$1" "$work/bare" "$work/home" "$work"
  shift
  printf ' %q' "$work/bin/zmx-new" "$@"
}
on_a_tty() { expect -f "$here/on-a-tty.exp" sh -c "$1" > /dev/null; }
new_on_a_tty() { on_a_tty "$(launcher_argv "$@")"; }
# A call off a terminal is bounded, so a launcher that waits forever fails a case
# (status 124) rather than hanging the suite.
new_off_a_tty() {
  (cd "$1" && shift && PATH=$work/bare HOME=$work/home \
    GIT_CEILING_DIRECTORIES=$work "$TIMEOUT" "$call_timeout" "$work/bin/zmx-new" "$@")
}

# A directory under the fixture's $HOME, holding the given project markers.
project_dir() {
  local dir=$work/home/$1 marker
  shift
  mkdir -p "$dir"
  for marker; do mkdir -p "$dir/$marker"; done
  printf '%s' "$dir"
}

# Seed an existing session, as another zmx already created it.
have_session() { printf '%s\n' "$1" >> "$work/sessions"; }

# The same, with the pid, created and cmd a full-form list reports (and the
# list call that first shows it).
have_record() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$work/sessions"; }

# Fixture git: hermetic (its own HOME, no system or user config, a fixed
# identity), so no host configuration reaches a repository the cases assert on.
fixture_git() {
  env -u XDG_CONFIG_HOME HOME="$work/home" GIT_CONFIG_NOSYSTEM=1 \
    "$GIT" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"
}

# A fixture repository with one commit: prints its path. Extra arguments go to
# `git init` (a separate git dir, say).
fixture_repo() {
  local dir=$work/home/$1
  shift
  mkdir -p "$dir" || return 1
  fixture_git init -q "$@" "$dir" || return 1
  : > "$dir/f" || return 1
  fixture_git -C "$dir" add f || return 1
  fixture_git -C "$dir" commit -qm one || return 1
  printf '%s' "$dir"
}

# A launcher whose git answers with a single line, as one that names a common
# dir but no git dir would: the pair is no answer, so the markers decide.
launcher_with_git_saying() {
  printf '#!/bin/sh\nprintf "%%s\\n" %q\n' "$1" > "$work/bin/git-stub" || return 1
  chmod 0755 "$work/bin/git-stub" || return 1
  sed "s|@zmx@|$work/bin/zmx|; s|@git@|$work/bin/git-stub|; s|@flock@|$FLOCK|; s|@date@|$DATE|; s|@sleep@|$SLEEP|" \
    "$launcher_src" > "$work/bin/zmx-new" || return 1
  chmod 0755 "$work/bin/zmx-new"
}

# A launcher whose flock cannot take the lock, substituted as @flock@ is.
launcher_with_a_failing_flock() {
  printf '#!/bin/sh\nexit 1\n' > "$work/bin/flock-stub" || return 1
  chmod 0755 "$work/bin/flock-stub" || return 1
  sed "s|@zmx@|$work/bin/zmx|; s|@git@|$GIT|; s|@flock@|$work/bin/flock-stub|; s|@date@|$DATE|; s|@sleep@|$SLEEP|" \
    "$launcher_src" > "$work/bin/zmx-new" || return 1
  chmod 0755 "$work/bin/zmx-new"
}

# A bare fixture repository, which needs no commit: prints its path.
fixture_bare_repo() {
  local dir=$work/home/$1
  mkdir -p "$dir" || return 1
  fixture_git init -q --bare "$dir" || return 1
  printf '%s' "$dir"
}

# A linked worktree of REPO at $work/home/NAME, on its own branch: prints its
# path. Extra arguments go to `git worktree add` (`--relative-paths`).
fixture_worktree() {
  local repo=$1 name=$2
  shift 2
  fixture_git -C "$repo" worktree add -q -b "$name" "$@" "$work/home/$name" || return 1
  printf '%s' "$work/home/$name"
}

# --- assertions ------------------------------------------------------------

dump() {
  local f
  for f in "$1"/*; do
    [ -e "$f" ] && printf '    %s: %s\n' "${f##*/}" "$(tr '\0' '|' < "$f")"
  done
  return 0
}

assert_calls() {
  local got
  got=$(find "$1" -type f | wc -l)
  if [ "$got" -ne "$2" ]; then
    printf '  %s: expected %s calls, got %s\n' "${1##*/}" "$2" "$got"
    dump "$1"
    return 1
  fi
}

# assert_argv LOGDIR INDEX ARG... — one recorded call, arg for arg.
assert_argv() {
  local dir=$1 idx=$2 arg
  shift 2
  if [ ! -f "$(printf '%s/%03d' "$dir" "$idx")" ]; then
    printf '  no call %s in %s\n' "$idx" "${dir##*/}"
    dump "$dir"
    return 1
  fi
  : > "$tmp/want"
  for arg in "$@"; do printf '%s\0' "$arg" >> "$tmp/want"; done
  if ! cmp -s "$(printf '%s/%03d' "$dir" "$idx")" "$tmp/want"; then
    printf '  argv[%s] got:  %s\n' "$idx" "$(tr '\0' '|' < "$(printf '%s/%03d' "$dir" "$idx")")"
    printf '  argv[%s] want: %s\n' "$idx" "$(tr '\0' '|' < "$tmp/want")"
    return 1
  fi
}

# await_call LOGDIR INDEX — a call made by a process the case does not wait on.
await_call() {
  local tries=100
  while [ ! -f "$(printf '%s/%03d' "$1" "$2")" ]; do
    tries=$((tries - 1))
    if [ "$tries" -eq 0 ]; then
      printf '  no call %s in %s after 5s\n' "$2" "${1##*/}"
      dump "$1"
      return 1
    fi
    sleep 0.05
  done
}

assert_status() {
  if [ "$1" -ne "$2" ]; then
    printf '  exit status: expected %s, got %s\n' "$2" "$1"
    return 1
  fi
}

assert_stderr() {
  if ! grep -q -- "$1" "$tmp/err"; then
    printf '  stderr: wanted "%s", got "%s"\n' "$1" "$(cat "$tmp/err")"
    return 1
  fi
}

assert_no_session() {
  if cut -f1 -- "$work/sessions" | grep -qxF -- "$1"; then
    printf '  session "%s" exists\n' "$1"
    return 1
  fi
}

# assert_no_dispatch NAME COMMAND — `run NAME COMMAND` was never called.
assert_no_dispatch() {
  local want calls
  want=$(printf 'run|%s|%s|' "$1" "$2")
  calls=$(dump "$ZMX_STUB_LOG")
  case $calls in
    *"$want"*)
      printf '  dispatched: %s\n' "$want"
      return 1
      ;;
  esac
}

# --- attach ----------------------------------------------------------------

attach_names_and_labels_at_creation() {
  zmx_bare attach p.i nu
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 1 ls --short
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=p id=i' p.i nu
}

attach_leaves_an_undotted_name_alone() {
  zmx_bare attach dev nu
  assert_calls "$ZMX_STUB_LOG" 1
  assert_argv "$ZMX_STUB_LOG" 1 attach dev nu
}

attach_never_relabels_an_existing_session() {
  have_session p.i
  zmx_bare attach p.i nu
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 1 ls --short
  assert_argv "$ZMX_STUB_LOG" 2 attach p.i nu
}

attach_keeps_a_callers_labels_and_adds_its_own() {
  zmx_bare attach --labels role=worker p.i
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'role=worker project=p id=i' p.i
}

attach_caller_given_labels_win() {
  zmx_bare attach --labels 'project=zmux id=3' p.i
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=zmux id=3' p.i
}

attach_derives_only_the_missing_project() {
  zmx_bare attach --labels project=zmux p.i
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=zmux id=i' p.i
}

attach_derives_only_the_missing_id() {
  zmx_bare attach --labels 'id=7 role=w' p.i
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'id=7 role=w project=p' p.i
}

attach_keeps_the_callers_word_order() {
  zmx_bare attach --labels 'role=w id=9 project=q' p.i
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'role=w id=9 project=q' p.i
}

attach_a_look_alike_key_is_not_the_key() {
  zmx_bare attach --labels 'myproject=x xid=1' p.i
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'myproject=x xid=1 project=p id=i' p.i
}

attach_passes_a_callers_labels_through_on_an_undotted_name() {
  zmx_bare attach --labels role=worker dev
  assert_calls "$ZMX_STUB_LOG" 1
  assert_argv "$ZMX_STUB_LOG" 1 attach --labels role=worker dev
}

attach_births_the_session_in_its_own_scope() {
  zmx_on_path attach p.i nu
  assert_calls "$SD_STUB_LOG" 2
  assert_argv "$SD_STUB_LOG" 1 --user --scope --collect --quiet /bin/sh -c :
  assert_argv "$SD_STUB_LOG" 2 --user --scope --collect --quiet \
    "$work/bin/zmx-stub" attach --labels 'project=p id=i' p.i nu
}

attach_settles_for_bare_zmx_when_no_launcher_is_usable() {
  zmx_bare attach p.i nu
  assert_calls "$SD_STUB_LOG" 0
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=p id=i' p.i nu
}

attach_settles_for_bare_zmx_when_the_user_manager_is_unreachable() {
  SD_STUB_FAIL=1 zmx_on_path attach p.i nu
  assert_status $? 0
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=p id=i' p.i nu
}

attach_shows_a_failing_explicit_launcher() {
  local status=0
  SD_STUB_FAIL=1 ZMX_LAUNCHER=systemd-run zmx_on_path attach p.i nu 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_stderr 'Failed to connect'
  assert_no_session p.i
}

attach_with_no_name_is_zmxs_to_refuse() {
  local status=0
  zmx_bare attach 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_calls "$ZMX_STUB_LOG" 1
  assert_argv "$ZMX_STUB_LOG" 1 attach
  [ ! -s "$tmp/err" ]
}

attach_with_a_bare_labels_flag_is_zmxs_to_refuse() {
  local status=0
  zmx_bare attach --labels 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_calls "$ZMX_STUB_LOG" 1
  assert_argv "$ZMX_STUB_LOG" 1 attach --labels
  [ ! -s "$tmp/err" ]
}

attach_launcher_can_be_switched_off_explicitly() {
  ZMX_LAUNCHER='' zmx_on_path attach p.i nu
  assert_calls "$SD_STUB_LOG" 0
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=p id=i' p.i nu
}

attach_launcher_is_data() {
  ZMX_LAUNCHER='systemd-run --user' zmx_on_path attach p.i nu
  assert_argv "$SD_STUB_LOG" 1 --user \
    "$work/bin/zmx-stub" attach --labels 'project=p id=i' p.i nu
}

attach_folds_an_unsafe_character_into_the_label() {
  zmx_bare attach 'p.a b'
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=p id=a-b' 'p.a b'
}

attach_keeps_the_case_of_the_name() {
  zmx_bare attach Zmux.Tests
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=Zmux id=Tests' Zmux.Tests
}

attach_refuses_a_name_with_an_empty_part() {
  local status=0
  zmx_bare attach p. 2>/dev/null || status=$?
  assert_status "$status" 2
  zmx_bare attach .hidden 2>/dev/null || status=$?
  assert_status "$status" 2
  assert_no_session p.
  assert_no_session .hidden
}

attach_refuses_a_name_with_two_dots() {
  local status=0
  zmx_bare attach my.repo.1 2>"$tmp/err" || status=$?
  assert_status "$status" 2
  assert_stderr 'my.repo.1'
  assert_no_session my.repo.1
}

attach_reaches_an_existing_session_it_would_not_create() {
  have_session my.repo.1
  zmx_bare attach my.repo.1 nu
  assert_argv "$ZMX_STUB_LOG" 2 attach my.repo.1 nu
}

# --- run -------------------------------------------------------------------

run_brackets_the_dispatch_with_state() {
  have_session p.i
  zmx_bare run p.i make test
  assert_calls "$ZMX_STUB_LOG" 4
  assert_argv "$ZMX_STUB_LOG" 1 ls --short
  assert_argv "$ZMX_STUB_LOG" 2 set p.i state=working
  assert_argv "$ZMX_STUB_LOG" 3 run p.i make test
  assert_argv "$ZMX_STUB_LOG" 4 set p.i state=done
}

run_exits_with_the_task_code_and_records_failure() {
  have_session p.i
  export ZMX_STUB_RUN_EXIT=7
  local status=0
  zmx_bare run p.i false >/dev/null || status=$?
  assert_status "$status" 7
  assert_argv "$ZMX_STUB_LOG" 4 set p.i state=failed
}

# pi's exec timeout signals the direct child alone, then closes its pipes: the
# caller is released, the task runs on, and the client's status means nothing.
terminate_the_caller_mid_run() {
  have_session p.i
  mkfifo "$work/hold"
  export ZMX_STUB_RUN_HOLD=$work/hold ZMX_STUB_RUN_EXIT=141
  PATH=$work/bare "$work/bin/zmx" run p.i make test >/dev/null &
  local pid=$! status=0
  await_call "$ZMX_STUB_LOG" 3
  kill -TERM "$pid"
  wait "$pid" || status=$?
  assert_status "$status" 143
  assert_calls "$ZMX_STUB_LOG" 3
  printf 'go\n' > "$work/hold"
  await_call "$ZMX_STUB_LOG" 5
  assert_argv "$ZMX_STUB_LOG" 4 wait p.i
}

run_records_the_task_result_after_the_caller_is_terminated() {
  terminate_the_caller_mid_run
  assert_argv "$ZMX_STUB_LOG" 5 set p.i state=done
}

run_records_a_task_failure_after_the_caller_is_terminated() {
  export ZMX_STUB_WAIT_EXIT=7
  terminate_the_caller_mid_run
  assert_argv "$ZMX_STUB_LOG" 5 set p.i state=failed
}

# A `zmx-state` on the bare PATH, exiting $1, that records each call as one line:
# its arguments, then what it could read of its stdin. Pure shell, as the stubs are.
have_zmx_state() {
  printf '%s\n' '#!/bin/sh' "stdin=''" 'read -r stdin' \
    "printf '%s|%s\n' \"\$*\" \"\$stdin\" >> '$work/state-calls'" "exit ${1:-0}" \
    > "$work/bare/zmx-state"
  chmod 0755 "$work/bare/zmx-state"
}

assert_state_calls() {
  local got want
  got=$(cat "$work/state-calls" 2> /dev/null)
  want=$(printf '%s\n' "$@")
  if [ "$got" != "$want" ]; then
    printf '  zmx-state calls got:  %s\n  zmx-state calls want: %s\n' "${got//$'\n'/ }" "$*"
    return 1
  fi
}

run_has_zmx_state_show_each_state_on_the_sessions_window() {
  have_session p.i
  have_zmx_state
  zmx_bare run p.i make test > /dev/null
  assert_state_calls '--window p.i|' '--window p.i|'
}

run_shows_a_detached_dispatch_once() {
  have_session p.i
  have_zmx_state
  zmx_bare run p.i -d sleep 9 > /dev/null
  assert_state_calls '--window p.i|'
}

run_keeps_a_piped_command_from_zmx_state() {
  have_session p.i
  have_zmx_state
  printf 'make test\n' | zmx_bare run p.i > /dev/null
  assert_state_calls '--window p.i|' '--window p.i|'
}

run_is_unchanged_by_a_failing_zmx_state() {
  have_session p.i
  have_zmx_state 1
  local out status=0
  out=$(zmx_bare run p.i make 2> "$tmp/err") || status=$?
  assert_status "$status" 0 || return 1
  if [ "$out" != task-output ] || [ -s "$tmp/err" ]; then
    printf '  stdout "%s", stderr "%s"\n' "$out" "$(cat "$tmp/err")"
    return 1
  fi
  assert_calls "$ZMX_STUB_LOG" 4
}

run_leaves_working_in_place_when_it_detaches() {
  have_session p.i
  zmx_bare run p.i -d sleep 9
  assert_calls "$ZMX_STUB_LOG" 3
  assert_argv "$ZMX_STUB_LOG" 2 set p.i state=working
  assert_argv "$ZMX_STUB_LOG" 3 run p.i -d sleep 9
}

run_creates_a_labelled_session_and_keeps_the_output_clean() {
  local out
  : > "$tmp/err"
  out=$(zmx_bare run p.i make 2> "$tmp/err")
  [ "$out" = task-output ] || {
    printf '  stdout: wanted "task-output", got "%s"\n' "$out"
    return 1
  }
  if [ -s "$tmp/err" ]; then
    printf '  stderr: %s\n' "$(cat "$tmp/err")"
    return 1
  fi
  assert_calls "$ZMX_STUB_LOG" 6
  assert_argv "$ZMX_STUB_LOG" 2 run p.i true
  assert_argv "$ZMX_STUB_LOG" 3 set p.i 'project=p id=i'
  assert_argv "$ZMX_STUB_LOG" 4 set p.i state=working
  assert_argv "$ZMX_STUB_LOG" 5 run p.i make
  assert_argv "$ZMX_STUB_LOG" 6 set p.i state=done
}

run_creates_an_undotted_session_without_labels() {
  zmx_bare run dev make
  assert_calls "$ZMX_STUB_LOG" 5
  assert_argv "$ZMX_STUB_LOG" 2 run dev true
  assert_argv "$ZMX_STUB_LOG" 3 set dev state=working
  assert_argv "$ZMX_STUB_LOG" 4 run dev make
  assert_argv "$ZMX_STUB_LOG" 5 set dev state=done
}

run_sees_detach_anywhere_in_the_command() {
  have_session p.i
  zmx_bare run p.i make -d > /dev/null
  assert_calls "$ZMX_STUB_LOG" 3
  assert_argv "$ZMX_STUB_LOG" 2 set p.i state=working
  assert_argv "$ZMX_STUB_LOG" 3 run p.i make -d
}

run_writes_no_state_on_a_usage_error() {
  local status=0
  have_session p.i
  zmx_bare run p.i 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_stderr 'requires a command'
  assert_calls "$ZMX_STUB_LOG" 2
  assert_argv "$ZMX_STUB_LOG" 2 run p.i
}

run_labels_a_session_even_on_a_usage_error() {
  local status=0
  zmx_bare run p.i 2> /dev/null || status=$?
  assert_status "$status" 1
  assert_argv "$ZMX_STUB_LOG" 3 set p.i 'project=p id=i'
}

run_brackets_a_command_piped_on_stdin() {
  have_session p.i
  printf 'make\n' | zmx_bare run p.i > /dev/null
  assert_calls "$ZMX_STUB_LOG" 4
  assert_argv "$ZMX_STUB_LOG" 2 set p.i state=working
  assert_argv "$ZMX_STUB_LOG" 4 set p.i state=done
}

run_with_no_name_is_zmxs_to_refuse() {
  zmx_bare run > /dev/null 2>&1 || true
  assert_calls "$ZMX_STUB_LOG" 1
  assert_argv "$ZMX_STUB_LOG" 1 run
}

run_creates_a_labelled_session_when_the_user_manager_is_unreachable() {
  SD_STUB_FAIL=1 zmx_on_path run p.i make > /dev/null
  assert_status $? 0
  assert_argv "$ZMX_STUB_LOG" 2 run p.i true
  assert_argv "$ZMX_STUB_LOG" 3 set p.i 'project=p id=i'
}

run_refuses_to_dispatch_when_creation_fails() {
  local status=0
  SD_STUB_FAIL=1 ZMX_LAUNCHER=systemd-run zmx_on_path run p.i make 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_stderr 'Failed to connect'
  assert_no_session p.i
}

run_refuses_to_dispatch_when_labelling_fails() {
  local status=0
  ZMX_STUB_SET_FAIL=1 zmx_bare run p.i make 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_stderr 'p.i'
  assert_no_dispatch p.i make
}

run_resolves_a_dot_to_the_current_session() {
  have_session p.i
  export ZMX_SESSION=p.i
  zmx_bare run . make
  assert_calls "$ZMX_STUB_LOG" 4
  assert_argv "$ZMX_STUB_LOG" 2 set p.i state=working
  assert_argv "$ZMX_STUB_LOG" 3 run p.i make
}

run_refuses_a_name_with_two_dots() {
  local status=0
  zmx_bare run my.repo.1 make 2>/dev/null || status=$?
  assert_status "$status" 2
  assert_no_session my.repo.1
  assert_no_dispatch my.repo.1 make
}

run_reaches_an_existing_session_it_would_not_create() {
  have_session my.repo.1
  zmx_bare run my.repo.1 make
  assert_argv "$ZMX_STUB_LOG" 3 set my.repo.1 state=working
  assert_argv "$ZMX_STUB_LOG" 4 run my.repo.1 make
}

run_refuses_a_dot_outside_a_session() {
  local status=0
  zmx_bare run . make 2>/dev/null || status=$?
  assert_status "$status" 2
  assert_calls "$ZMX_STUB_LOG" 0
}

# --- zmx-new ---------------------------------------------------------------

# The launcher's own listing, then the wrapper's, then the attach: reaching
# `attach --labels` proves it went through the wrapper.
assert_attached() {
  assert_calls "$ZMX_STUB_LOG" 3
  assert_argv "$ZMX_STUB_LOG" 1 ls --short
  assert_argv "$ZMX_STUB_LOG" 3 "$@"
  assert_calls "$HARNESS_STUB_LOG" 0
}

assert_ran_directly() {
  assert_calls "$ZMX_STUB_LOG" 0
  assert_argv "$HARNESS_STUB_LOG" 1 "$@"
}

# assert_identity DIR PROJECT IDENTIFIER — `--identity` prints the two derived
# values, one per line, exits 0, and runs no zmx command.
assert_identity() {
  local out want
  if ! out=$(new_off_a_tty "$1" --identity 2> "$tmp/err"); then
    printf '  --identity failed: %s\n' "$(tr '\n' '|' < "$tmp/err")"
    return 1
  fi
  want=$(printf 'project=%s\nidentifier=%s' "$2" "$3")
  if [ "$out" != "$want" ]; then
    printf '  --identity got:  %s\n' "$(printf '%s' "$out" | tr '\n' '|')"
    printf '  --identity want: %s\n' "$(printf '%s' "$want" | tr '\n' '|')"
    return 1
  fi
  assert_calls "$ZMX_STUB_LOG" 0
}

new_starts_the_first_session_of_a_project() {
  new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness"
  assert_attached attach --labels 'project=zmux id=1' zmux.1 "$work/bin/harness"
}

new_numbers_one_above_the_highest() {
  have_session zmux.1
  have_session zmux.4
  have_session zmux.2
  new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness"
  assert_attached attach --labels 'project=zmux id=5' zmux.5 "$work/bin/harness"
}

new_counts_only_this_projects_numbers() {
  have_session zmux.tests
  have_session zmux2.9
  have_session other.7
  new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness"
  assert_attached attach --labels 'project=zmux id=1' zmux.1 "$work/bin/harness"
}

new_folds_dots_in_the_project() {
  have_session www_example.2
  new_on_a_tty "$(project_dir www.example .git)" "$work/bin/harness"
  assert_attached attach --labels 'project=www_example id=3' www_example.3 "$work/bin/harness"
}

new_names_the_project_from_a_subdirectory() {
  local dir
  dir=$(project_dir zmux .git)
  mkdir -p "$dir/pkgs/zmx"
  new_on_a_tty "$dir/pkgs/zmx" "$work/bin/harness"
  assert_attached attach --labels 'project=zmux id=1' zmux.1 "$work/bin/harness"
}

new_takes_every_marker_of_a_project() {
  local dir
  dir=$(project_dir flakes .project)
  mkdir -p "$dir/agents"
  new_on_a_tty "$dir/agents" "$work/bin/harness"
  assert_argv "$ZMX_STUB_LOG" 3 attach --labels 'project=flakes id=1' flakes.1 "$work/bin/harness"
}

new_treats_a_home_repository_as_no_project() {
  local dir
  dir=$(project_dir notes/daily)
  mkdir -p "$work/home/.git"
  new_on_a_tty "$dir" "$work/bin/harness"
  assert_attached attach --labels 'project=daily id=1' daily.1 "$work/bin/harness"
}

new_with_no_command_starts_a_shell_session() {
  new_off_a_tty "$(project_dir zmux .git)"
  assert_attached attach --labels 'project=zmux id=1' zmux.1
}

new_keeps_flags_for_the_harness() {
  new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness" --resume 'two words'
  assert_attached attach --labels 'project=zmux id=1' zmux.1 "$work/bin/harness" --resume 'two words'
}

new_runs_directly_inside_a_session() {
  ZMX_SESSION=zmux.1 new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness"
  assert_ran_directly
}

new_refuses_a_shell_session_inside_a_session() {
  local status=0
  ZMX_SESSION=zmux.1 new_off_a_tty "$(project_dir zmux .git)" 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_stderr 'already in session zmux.1'
  assert_calls "$ZMX_STUB_LOG" 0
}

new_runs_directly_without_a_terminal() {
  new_off_a_tty "$(project_dir zmux .git)" "$work/bin/harness" --resume
  assert_ran_directly --resume
}

new_runs_a_subcommand_directly() {
  new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness" mcp list
  assert_ran_directly mcp list
}

new_runs_a_one_shot_flag_directly() {
  local flag dir
  dir=$(project_dir zmux .git)
  for flag in -p --print -v --version -h --help; do
    new_on_a_tty "$dir" "$work/bin/harness" --model opus "$flag"
    assert_ran_directly --model opus "$flag"
  done
}

new_keeps_the_status_of_a_direct_run() {
  local status=0
  HARNESS_STUB_EXIT=7 new_off_a_tty "$(project_dir zmux .git)" "$work/bin/harness" || status=$?
  assert_status "$status" 7
}

# --- zmx-new: the runner (ZMX_NEW_RUNNER) ---

# An argv prefix, word-split on purpose: the runner's two words prove the split,
# and the caller's argv follows them.
new_runner_precedes_an_interactive_argv() {
  ZMX_NEW_RUNNER="$work/bin/harness --runner" new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness" --resume 'two words'
  assert_attached attach --labels 'project=zmux id=1' zmux.1 "$work/bin/harness" --runner "$work/bin/harness" --resume 'two words'
}

# Inside a session an interactive argv runs directly, with the runner prefix and
# not a single zmx call.
new_runner_runs_directly_in_a_session() {
  ZMX_SESSION=zmux.1 ZMX_NEW_RUNNER="$work/bin/harness --runner" new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness" --resume
  assert_ran_directly --runner "$work/bin/harness" --resume
}

# A one-shot argv runs directly, with no runner and no zmx call, inside a
# session or out: the runner is decided after the one-shot question.
new_runner_leaves_a_one_shot_argv_alone() {
  local arg dir session
  dir=$(project_dir zmux .git)
  for session in '' zmux.1; do
    for arg in exec -p --help --version; do
      rm -f -- "$HARNESS_STUB_LOG"/*
      ZMX_SESSION=$session ZMX_NEW_RUNNER="$work/bin/harness --runner" new_on_a_tty "$dir" "$work/bin/harness" "$arg"
      assert_ran_directly "$arg"
    done
  done
}

new_runner_leaves_a_non_terminal_argv_alone() {
  local dir session
  dir=$(project_dir zmux .git)
  for session in '' zmux.1; do
    rm -f -- "$HARNESS_STUB_LOG"/*
    ZMX_SESSION=$session ZMX_NEW_RUNNER="$work/bin/harness --runner" new_off_a_tty "$dir" "$work/bin/harness" --resume
    assert_ran_directly --resume
  done
}

# A terminal on one end is not enough: stdin or stdout alone off it runs the
# argv directly, with no runner.
new_runner_needs_a_terminal_on_both_ends() {
  local dir redirect
  dir=$(project_dir zmux .git)
  for redirect in '< /dev/null' '> /dev/null'; do
    rm -f -- "$HARNESS_STUB_LOG"/*
    ZMX_NEW_RUNNER="$work/bin/harness --runner" \
      on_a_tty "$(launcher_argv "$dir" "$work/bin/harness" --resume) $redirect"
    assert_ran_directly --resume
  done
}

new_runner_leaves_a_shell_session_alone() {
  ZMX_NEW_RUNNER="$work/bin/harness --runner" new_off_a_tty "$(project_dir zmux .git)"
  assert_attached attach --labels 'project=zmux id=1' zmux.1
}

new_runner_leaves_the_shell_session_error_alone() {
  local status=0
  ZMX_SESSION=zmux.1 ZMX_NEW_RUNNER="$work/bin/harness --runner" new_off_a_tty "$(project_dir zmux .git)" 2> "$tmp/err" || status=$?
  assert_status "$status" 1
  assert_stderr 'already in session zmux.1'
  assert_calls "$ZMX_STUB_LOG" 0
}

# Set but empty is no runner: an interactive argv attaches exactly as today.
new_empty_runner_attaches_an_interactive_argv() {
  ZMX_NEW_RUNNER='' new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness" --resume
  assert_attached attach --labels 'project=zmux id=1' zmux.1 "$work/bin/harness" --resume
}

new_empty_runner_runs_directly_in_a_session() {
  ZMX_SESSION=zmux.1 ZMX_NEW_RUNNER='' new_on_a_tty "$(project_dir zmux .git)" "$work/bin/harness" --resume
  assert_ran_directly --resume
}

# --- zmx-new: project identity through git --------------------------------

new_identity_in_a_repository() {
  assert_identity "$(fixture_repo repo)" repo repo
}

new_identity_from_a_subdirectory() {
  local dir
  dir=$(fixture_repo repo)
  mkdir -p "$dir/pkgs/zmx"
  assert_identity "$dir/pkgs/zmx" repo repo
}

new_identity_in_a_worktree() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" docs > /dev/null
  assert_identity "$work/home/docs" repo repo-docs
}

# git records the gitdir of a linked worktree either absolute or, from git
# 2.48 with --relative-paths, relative to the worktree.
new_identity_in_a_worktree_with_a_relative_gitdir() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" docs --relative-paths > /dev/null
  assert_identity "$work/home/docs" repo repo-docs
}

new_strips_a_project_prefixed_worktree_name() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" fix > /dev/null
  fixture_worktree "$repo" repo-fix > /dev/null
  assert_identity "$work/home/fix" repo repo-fix
  assert_identity "$work/home/repo-fix" repo repo-repo-fix
}

new_keeps_a_worktree_part_that_collides_with_no_other() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" fix > /dev/null
  fixture_worktree "$repo" repo-fix > /dev/null
  fixture_worktree "$repo" repo-docs > /dev/null
  assert_identity "$work/home/repo-docs" repo repo-docs
}

new_folds_worktree_names_before_comparing_them() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" fix_v2 > /dev/null
  fixture_worktree "$repo" repo-fix.v2 > /dev/null
  assert_identity "$work/home/fix_v2" repo repo-fix_v2
  assert_identity "$work/home/repo-fix.v2" repo repo-repo-fix_v2
}

# The other side of the comparison is folded too: repo-fix_v2 strips to fix_v2,
# which is what fix.v2 folds to.
new_folds_the_other_worktree_names_too() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" fix.v2 > /dev/null
  fixture_worktree "$repo" repo-fix_v2 > /dev/null
  assert_identity "$work/home/fix.v2" repo repo-fix_v2
  assert_identity "$work/home/repo-fix_v2" repo repo-repo-fix_v2
}

# The name and the label are one rule: a project or worktree part is folded
# then sanitised the way the wrapper sanitises a name's parts, so real zmx takes
# the labels it is given.
new_sanitises_a_project_like_a_label() {
  local dir
  dir=$(fixture_repo 'my project')
  assert_identity "$dir" my-project my-project
  new_on_a_tty "$dir" "$work/bin/harness"
  assert_attached attach --labels 'project=my-project id=1' my-project.1 "$work/bin/harness"
}

new_sanitises_a_marker_project_like_a_label() {
  assert_identity "$(project_dir 'c++')" c-- c--
}

new_sanitises_a_worktree_like_a_label() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" 'docs+v2' > /dev/null
  assert_identity "$work/home/docs+v2" repo repo-docs-v2
}

# Folding can merge names git keeps apart: both are repo-fix_v2, and their
# sessions share one number sequence.
new_accepts_worktree_names_that_fold_together() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" fix.v2 > /dev/null
  fixture_worktree "$repo" fix_v2 > /dev/null
  assert_identity "$work/home/fix.v2" repo repo-fix_v2
  assert_identity "$work/home/fix_v2" repo repo-fix_v2
  have_session repo-fix_v2.1
  new_on_a_tty "$work/home/fix_v2" "$work/bin/harness"
  assert_attached attach --labels 'project=repo id=2' repo-fix_v2.2 "$work/bin/harness"
}

new_falls_back_for_a_separate_git_dir() {
  assert_identity "$(fixture_repo sep --separate-git-dir="$work/sep-store")" sep sep
}

new_falls_back_in_a_bare_repository() {
  assert_identity "$(fixture_bare_repo bare)" bare bare
}

new_identity_needs_no_marker() {
  assert_identity "$(project_dir plain)" plain plain
}

new_identity_takes_a_jj_marker() {
  assert_identity "$(project_dir jjproj .jj)" jjproj jjproj
}

new_identity_takes_a_project_marker() {
  local dir
  dir=$(project_dir flakes .project)
  mkdir -p "$dir/agents"
  assert_identity "$dir/agents" flakes flakes
}

# $HOME is never a project, even a real git repository: a directory under it is
# named by today's rule, after its own basename.
new_identity_never_names_the_home_repository() {
  local dir=$work/home/notes/daily
  fixture_git init -q "$work/home" || return 1
  fixture_git -C "$work/home" commit -q --allow-empty -m one || return 1
  mkdir -p "$dir"
  assert_identity "$dir" daily daily
  new_on_a_tty "$dir" "$work/bin/harness"
  assert_attached attach --labels 'project=daily id=1' daily.1 "$work/bin/harness"
}

# $HOME through a symlink is still $HOME: its physical path is the one that
# must never name a project.
new_identity_never_names_a_symlinked_home() {
  local dir=$work/home/notes/daily
  fixture_git init -q "$work/realhome" || return 1
  fixture_git -C "$work/realhome" commit -q --allow-empty -m one || return 1
  rm -rf -- "${work:?}/home" || return 1
  ln -s realhome "$work/home" || return 1
  mkdir -p "$dir" || return 1
  assert_identity "$dir" daily daily
}

# A git that names one directory has not named a repository here.
new_falls_back_when_git_names_no_git_dir() {
  launcher_with_git_saying "$work/elsewhere/.git"
  assert_identity "$(project_dir plain)" plain plain
}

new_names_a_worktree_session() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" docs > /dev/null
  new_on_a_tty "$work/home/docs" "$work/bin/harness"
  assert_attached attach --labels 'project=repo id=1' repo-docs.1 "$work/bin/harness"
}

new_numbers_a_worktree_separately() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" docs > /dev/null
  have_session repo.1
  have_session repo.3
  new_on_a_tty "$work/home/docs" "$work/bin/harness"
  assert_attached attach --labels 'project=repo id=1' repo-docs.1 "$work/bin/harness"
}

new_identity_ignores_a_session() {
  ZMX_SESSION=repo-docs.2 assert_identity "$(fixture_repo repo)" repo repo
}

# --- zmx-new: the project the shared registry declares (IMP-020) -----------

# A program at PATH that answers as orrery-project-for does: it records its
# argv, prints ANSWER and a newline when there is one, and exits STATUS.
registry_at() {
  # shellcheck disable=SC2016 # the stub's own expansions, written literally
  printf '#!/bin/sh\nfor arg; do printf "%%s\\n" "$arg"; done > %q\n[ -z %q ] || printf "%%s\\n" %q\nexit %s\n' \
    "$work/registry-argv" "$2" "$2" "${3:-0}" > "$1" || return 1
  chmod 0755 "$1"
}

# The same, named by ZMX_PROJECT_FOR for the rest of the case.
registry_saying() {
  registry_at "$work/bin/project-for" "$@" || return 1
  export ZMX_PROJECT_FOR=$work/bin/project-for
}

new_identity_takes_the_registrys_name() {
  local dir
  dir=$(fixture_repo repo)
  registry_saying declared
  assert_identity "$dir" declared declared
}

new_asks_the_registry_for_the_name_of_the_working_directory() {
  local dir
  dir=$(fixture_repo repo)
  mkdir -p "$dir/pkgs"
  registry_saying declared
  assert_identity "$dir/pkgs" declared declared
  [ "$(cat "$work/registry-argv")" = "$(printf -- '--field\nname\n%s' "$dir/pkgs")" ]
}

new_finds_the_registry_on_path() {
  local dir
  dir=$(fixture_repo repo)
  registry_at "$work/bare/orrery-project-for" declared
  assert_identity "$dir" declared declared
}

new_an_empty_registry_setting_asks_nothing() {
  local dir
  dir=$(fixture_repo repo)
  registry_at "$work/bare/orrery-project-for" declared
  ZMX_PROJECT_FOR='' assert_identity "$dir" repo repo
  [ ! -e "$work/registry-argv" ]
}

# The registry names the project; the worktree is still git's to name.
new_registry_project_keeps_gits_worktree_part() {
  local repo
  repo=$(fixture_repo repo)
  fixture_worktree "$repo" docs > /dev/null
  fixture_worktree "$repo" declared-fix > /dev/null
  registry_saying declared
  assert_identity "$work/home/docs" declared declared-docs
  assert_identity "$work/home/declared-fix" declared declared-fix
  new_on_a_tty "$work/home/docs" "$work/bin/harness"
  assert_attached attach --labels 'project=declared id=1' declared-docs.1 "$work/bin/harness"
}

new_registry_names_a_directory_git_does_not() {
  registry_saying declared
  assert_identity "$(project_dir plain)" declared declared
}

new_falls_back_when_the_registry_has_no_project() {
  local dir
  dir=$(fixture_repo repo)
  registry_saying '' 1
  assert_identity "$dir" repo repo
  # An answer beside a failure is no answer.
  registry_saying declared 1
  assert_identity "$dir" repo repo
}

new_falls_back_when_the_registry_is_missing() {
  local dir
  dir=$(fixture_repo repo)
  export ZMX_PROJECT_FOR=$work/bin/no-such-program
  assert_identity "$dir" repo repo
  [ ! -s "$tmp/err" ]
}

# Only what a name and a label can hold as it stands is taken.
new_falls_back_when_the_registrys_answer_is_no_name_part() {
  local dir answer
  dir=$(fixture_repo repo)
  for answer in '' 'my.project' 'two words' 'a/b'; do
    registry_saying "$answer"
    assert_identity "$dir" repo repo
  done
  registry_saying "$(printf 'one\ntwo')"
  assert_identity "$dir" repo repo
}

# --- zmx-new --detach / --close ---

# hcom's argv, and the cmd `zmx list` reports for a session created with it: the
# argv joined by single spaces.
caller_argv=("$work/bin/harness" --resume 'two words')
caller_cmd="$work/bin/harness --resume two words"

# detach [CMD...] — `zmx-new --detach`, called as hcom calls it: off a terminal,
# from inside a session, with a runner set. Sets $out (stdout) and $status;
# stderr lands in $tmp/err.
detach() {
  status=0
  out=$(ZMX_SESSION=hcom.9 ZMX_NEW_RUNNER="$work/bin/harness --runner" \
    new_off_a_tty "$(project_dir zmux .git)" --detach "$@" 2> "$tmp/err") || status=$?
}

# close_handle [HANDLE...] — `zmx-new --close`, called from a session too.
close_handle() {
  status=0
  out=$(ZMX_SESSION=hcom.9 new_off_a_tty "$(project_dir zmux .git)" --close "$@" 2> "$tmp/err") || status=$?
}

# close_as SESSION [HANDLE...] — `zmx-new --close` called from SESSION, so the stub
# marks that session's line as the caller's own, the way real zmx does when
# ZMX_SESSION is set.
close_as() {
  local session=$1
  shift
  status=0
  out=$(ZMX_SESSION=$session new_off_a_tty "$(project_dir zmux .git)" --close "$@" 2> "$tmp/err") || status=$?
}

# detach_background [CMD...] — as detach, in the background, so a case can watch a
# call that waits (on the lock) and read its answer once it may finish: its stdout
# lands in $work/out, its status in $work/status, its pid in $launcher.
detach_background() {
  (
    detach "$@"
    printf '%s\n' "$status" > "$work/status"
    printf '%s\n' "$out" > "$work/out"
  ) &
  launcher=$!
}

# record_field NAME COLUMN — a record's field in the sessions file (2 pid,
# 3 created, 4 cmd): what the stub holds, not what the stub's arithmetic implies.
record_field() { awk -F'\t' -v n="$1" -v c="$2" '$1 == n { print $c; exit }' "$work/sessions"; }

# logged_calls VERB — the argv of each stub call to VERB, one `|`-terminated line each.
logged_calls() {
  local f verb
  for f in "$ZMX_STUB_LOG"/*; do
    [ -f "$f" ] || continue
    verb=''
    read -r -d '' verb < "$f" || true
    if [ "$verb" = "$1" ]; then
      tr '\0' '|' < "$f"
      printf '\n'
    fi
  done
}

assert_stdout() {
  if [ "$out" != "$1" ]; then
    printf '  stdout got:  %s\n  stdout want: %s\n' "$out" "$1"
    return 1
  fi
}

assert_one_stderr_line() {
  local lines
  lines=$(grep -c '' "$tmp/err" || true)
  if [ "$lines" -ne 1 ]; then
    printf '  stderr: wanted one line, got %s: "%s"\n' "$lines" "$(tr '\n' '|' < "$tmp/err")"
    return 1
  fi
}

# No `zmx kill`, whatever it named: the launcher proved nothing it could kill.
assert_no_kill() {
  local kills
  kills=$(logged_calls kill)
  if [ -n "$kills" ]; then
    printf '  zmx kill was called: %s\n' "$(printf '%s' "$kills" | tr '\n' ' ')"
    return 1
  fi
}

# assert_killed_only NAME — one `zmx kill`, of NAME alone.
assert_killed_only() {
  local kills
  kills=$(logged_calls kill)
  if [ "$kills" != "kill|$1|" ]; then
    printf '  kill calls got:  "%s"\n  kill calls want: "kill|%s|"\n' "$(printf '%s' "$kills" | tr '\n' ' ')" "$1"
    return 1
  fi
}

# assert_record_kept NAME PID CREATED CMD FROM — the record, exactly as seeded.
assert_record_kept() {
  local want
  want=$(printf '%s\t%s\t%s\t%s\t%s' "$1" "$2" "$3" "$4" "$5")
  if ! grep -qxF -- "$want" "$work/sessions"; then
    printf '  record gone or changed: %s\n  sessions now: %s\n' "$(printf '%s' "$want" | tr '\t' '^')" \
      "$(tr '\t\n' '^|' < "$work/sessions")"
    return 1
  fi
}

# Clients that stay attached, so that "stopped its own client" is observable: the
# stub names each one's pid in $work/hold.pids and blocks until killed.
hold_clients() {
  mkfifo "$work/hold" || return 1
  export ZMX_STUB_ATTACH_HOLD=$work/hold
  trap reap_clients EXIT
}

client_pids() { cat "$work/hold.pids" 2> /dev/null || true; }

is_running() {
  case $(ps -o stat= -p "$1") in
    '' | Z*) return 1 ;;
  esac
}

# Nothing a case started outlives it (CON-004): stops the clients still held.
reap_clients() {
  local pid
  for pid in $(client_pids); do
    if is_running "$pid"; then kill "$pid" 2> /dev/null; fi
  done
  return 0
}

# assert_live_clients_at_most N — of the clients that reached the stub, no more
# than N are still attached. A launcher that creates its session leaves its own
# client (N=1); one that stops them all leaves none. Waits for every attach the
# stub saw to name its pid, and for the launcher's kills to land.
assert_live_clients_at_most() {
  local attached pids live tries=40 pid
  attached=$(logged_calls attach | grep -c . || true)
  while :; do
    pids=$(client_pids)
    live=0
    for pid in $pids; do
      if is_running "$pid"; then live=$((live + 1)); fi
    done
    if [ "$live" -le "$1" ] && [ "$(printf '%s' "$pids" | grep -c . || true)" -ge "$attached" ]; then
      return 0
    fi
    tries=$((tries - 1))
    if [ "$tries" -eq 0 ]; then break; fi
    sleep 0.05
  done
  printf '  clients: %s attach calls, %s named (%s), %s still running, at most %s allowed\n' \
    "$attached" "$(printf '%s' "$pids" | grep -c . || true)" "$(printf '%s' "$pids" | tr '\n' ' ')" "$live" "$1"
  return 1
}

# assert_launched NAME ID — a creation proven: the attach for NAME is
# `attach --labels 'project=zmux id=ID' NAME env ZMX_NEW_LAUNCH=<nonce> CMD…`,
# with a nonce of the form <pid>-<time>; the session reports that very argv as
# its cmd; stdout is exactly NAME@PID-CREATED from that session's record; and the
# runner is nowhere.
assert_launched() {
  local name=$1 id=$2 argv prefix suffix want
  argv=$(logged_calls attach | grep -F -- "|$name|" | tail -n 1 || true)
  prefix="attach|--labels|project=zmux id=$id|$name|env|ZMX_NEW_LAUNCH="
  suffix="|$work/bin/harness|--resume|two words|"
  case $argv in
    "$prefix"*"$suffix") ;;
    *)
      printf '  attach argv got:  %s\n  attach argv want: %s<nonce>%s\n' "$argv" "$prefix" "$suffix"
      return 1
      ;;
  esac
  nonce=${argv#"$prefix"}
  nonce=${nonce%"$suffix"}
  if ! [[ $nonce =~ ^[0-9]+-[0-9]+$ ]]; then
    printf '  nonce: wanted <digits>-<digits>, got "%s"\n' "$nonce"
    return 1
  fi
  want="env ZMX_NEW_LAUNCH=$nonce $caller_cmd"
  if [ "$(record_field "$name" 4)" != "$want" ]; then
    printf '  %s cmd=%s, want %s\n' "$name" "$(record_field "$name" 4)" "$want"
    return 1
  fi
  assert_stdout "$name@$(record_field "$name" 2)-$(record_field "$name" 3)"
  if grep -rqa -- '--runner' "$ZMX_STUB_LOG"; then
    printf '  the runner reached zmx: %s\n' "$(dump "$ZMX_STUB_LOG" | grep -- '--runner')"
    return 1
  fi
  assert_calls "$HARNESS_STUB_LOG" 0
}

detach_prints_the_handle_of_the_session_it_created() {
  have_record zmux.2 7 8 claude 0
  detach "${caller_argv[@]}"
  assert_status "$status" 0
  assert_launched zmux.3 3
  # The foreign session is no handle's source.
  assert_record_kept zmux.2 7 8 claude 0
  assert_no_kill
}

# NAME already holds a session another launch created, with cmd $1: this call's
# client joined it, its argv dropped. --detach returns nothing of that session,
# stops its own client, and takes the next number.
detach_moves_past_a_session_with_cmd() {
  have_record zmux.1 7 8 "$1" 1
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 0
  assert_launched zmux.2 2
  assert_record_kept zmux.1 7 8 "$1" 1
  assert_no_kill
  assert_live_clients_at_most 1
}

detach_stops_its_client_when_the_name_holds_the_callers_argv_without_its_nonce() {
  detach_moves_past_a_session_with_cmd "$caller_cmd"
}

detach_stops_its_client_when_the_name_holds_a_human_launch() {
  detach_moves_past_a_session_with_cmd claude
}

detach_stops_its_client_when_the_name_holds_another_calls_nonce() {
  detach_moves_past_a_session_with_cmd "env ZMX_NEW_LAUNCH=1-1 $caller_cmd"
}

# A session with no cmd at all is still not this launch's: a proof that reads an
# empty cmd as agreement would print that session's handle and kill nothing.
detach_moves_past_a_session_with_no_cmd() {
  have_record zmux.1 7 8 '' 1
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 0
  assert_launched zmux.2 2
  assert_record_kept zmux.1 7 8 '' 1
  assert_no_kill
  assert_live_clients_at_most 1
}

# NAME's cmd is the front of this launch's — `env`, or the launch prefix with no
# cmd after it — but not the whole of it, so it is another session's.
detach_moves_past_a_prefix_of_its_launch() {
  have_record zmux.1 7 8 "$1" 1
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 0
  assert_launched zmux.2 2
  assert_record_kept zmux.1 7 8 "$1" 1
  assert_no_kill
  assert_live_clients_at_most 1
}

detach_moves_past_a_bare_env() {
  detach_moves_past_a_prefix_of_its_launch env
}

detach_moves_past_a_bare_launch_prefix() {
  detach_moves_past_a_prefix_of_its_launch 'env ZMX_NEW_LAUNCH='
}

detach_gives_up_after_three_attempts_and_kills_nothing() {
  have_record zmux.1 7 8 "$caller_cmd" 1
  have_record zmux.2 9 10 claude 2
  have_record zmux.3 11 12 "env ZMX_NEW_LAUNCH=1-1 $caller_cmd" 3
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_no_kill
  assert_record_kept zmux.1 7 8 "$caller_cmd" 1
  assert_record_kept zmux.2 9 10 claude 2
  assert_record_kept zmux.3 11 12 "env ZMX_NEW_LAUNCH=1-1 $caller_cmd" 3
  assert_live_clients_at_most 0
}

# About 5 s of polling, in real time (the stub models creation by call count).
detach_times_out_when_the_session_never_appears() {
  export ZMX_STUB_ATTACH_FROM=none
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_no_kill
  assert_no_session zmux.1
  assert_live_clients_at_most 0
}

# The session appears on the list after the 50 polls: this launch's late
# creation, which it alone kills.
detach_kills_its_own_late_creation() {
  export ZMX_STUB_ATTACH_FROM=51
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_killed_only zmux.1
  assert_no_session zmux.1
  assert_live_clients_at_most 0
}

# The same timeout, but the late session is someone else's, with the caller's
# argv and no nonce: left alone.
detach_leaves_a_late_session_that_is_not_its_own() {
  export ZMX_STUB_ATTACH_FROM=none
  have_record zmux.1 7 8 "$caller_cmd" 51
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_no_kill
  assert_record_kept zmux.1 7 8 "$caller_cmd" 51
  assert_live_clients_at_most 0
}

# The same timeout, with the late session holding no cmd: nothing it says is
# proof of this launch either.
detach_leaves_a_late_empty_cmd_session_alone() {
  export ZMX_STUB_ATTACH_FROM=none
  have_record zmux.1 7 8 '' 51
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_no_kill
  assert_record_kept zmux.1 7 8 '' 51
  assert_live_clients_at_most 0
}

# A peer holds the first number, and this launch's own session appears only after
# the last poll: the late check must look at the name this call last tried, which
# is the one only this call's cmd can vouch for.
detach_kills_the_late_session_of_its_second_attempt() {
  export ZMX_STUB_ATTACH_FROM=51
  have_record zmux.1 7 8 claude 1
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_killed_only zmux.2
  assert_record_kept zmux.1 7 8 claude 1
  assert_no_session zmux.2
  assert_live_clients_at_most 0
}

# This launch's cmd, but no pid a handle could carry: the session is this call's
# to end, and no handle for it may be printed.
detach_kills_a_session_whose_handle_would_be_malformed() {
  export ZMX_STUB_LIST_PID=abc
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_killed_only zmux.1
  assert_no_session zmux.1
  assert_live_clients_at_most 0
}

detach_with_no_command_is_a_usage_error() {
  detach
  assert_status "$status" 2
  assert_stdout ''
  assert_one_stderr_line
  assert_calls "$ZMX_STUB_LOG" 0
}

# A tab or a newline in the argv cannot survive `zmx list`, so this call could
# never prove the session it started: refused before the lock and before zmx, not
# three sessions later.
detach_refuses_a_cmd_with_a_tab() {
  detach "$(printf 'a\tb')"
  assert_status "$status" 2
  assert_stdout ''
  assert_one_stderr_line
  assert_calls "$ZMX_STUB_LOG" 0
}

detach_refuses_a_cmd_with_a_newline() {
  detach "$(printf 'a\nb')"
  assert_status "$status" 2
  assert_stdout ''
  assert_one_stderr_line
  assert_calls "$ZMX_STUB_LOG" 0
}

close_refuses_a_malformed_handle() {
  local handle
  for handle in zmux.1 @7-8 zmux.1@-8 zmux.1@x-8 zmux.1@7- zmux.1@7-y zmux.1@78 zmux.1@7-8-9 ''; do
    have_record zmux.1 7 8 "$caller_cmd" 0
    close_handle "$handle"
    assert_status "$status" 2 || { printf '  handle: "%s"\n' "$handle"; return 1; }
    assert_one_stderr_line || { printf '  handle: "%s"\n' "$handle"; return 1; }
    assert_calls "$ZMX_STUB_LOG" 0 || { printf '  handle: "%s"\n' "$handle"; return 1; }
  done
  close_handle
  assert_status "$status" 2
  assert_calls "$ZMX_STUB_LOG" 0
}

close_of_an_absent_name_does_nothing() {
  have_record zmux.2 9 10 "$caller_cmd" 0
  close_handle zmux.1@7-8
  assert_status "$status" 0
  assert_no_kill
  assert_record_kept zmux.2 9 10 "$caller_cmd" 0
}

close_kills_the_instance_whose_pid_and_created_match() {
  have_record zmux.3 4242 1797000123 claude 0
  have_record zmux.4 4243 1797000124 claude 0
  close_handle zmux.3@4242-1797000123
  assert_status "$status" 0
  assert_killed_only zmux.3
  assert_no_session zmux.3
  assert_record_kept zmux.4 4243 1797000124 claude 0
}

close_exits_with_the_status_of_the_kill() {
  have_record zmux.3 4242 1797000123 claude 0
  ZMX_STUB_KILL_EXIT=3 close_handle zmux.3@4242-1797000123
  assert_status "$status" 3
  assert_killed_only zmux.3
}

# close_leaves_a_reused_name RECORD_PID RECORD_CREATED RECORD_CMD HANDLE — NAME now
# belongs to another instance (a record with its own pid= and created=), not the
# one HANDLE names.
close_leaves_a_reused_name() {
  have_record zmux.3 "$1" "$2" "$3" 0
  close_handle "$4"
  assert_status "$status" 0
  assert_one_stderr_line
  assert_no_kill
  assert_record_kept zmux.3 "$1" "$2" "$3" 0
}

close_leaves_a_reused_name_with_the_same_cmd_and_another_pid() {
  close_leaves_a_reused_name 5555 1797000123 "$caller_cmd" zmux.3@4242-1797000123
}

close_leaves_a_reused_name_with_the_same_cmd_and_another_created() {
  close_leaves_a_reused_name 4242 1797000999 "$caller_cmd" zmux.3@4242-1797000123
}

close_leaves_a_reused_name_held_by_a_human_launch() {
  close_leaves_a_reused_name 5555 1797000999 claude zmux.3@4242-1797000123
}

# zmux.1 is gone, and names that start with it hold an instance with the very pid
# and created the handle names: a name match that is a prefix match would close
# one of those.
close_ignores_a_longer_name_with_the_same_instance() {
  have_record zmux.10 4242 1797000123 "$caller_cmd" 0
  have_record zmux.1x 4242 1797000123 "$caller_cmd" 0
  close_handle zmux.1@4242-1797000123
  assert_status "$status" 0
  assert_no_kill
  assert_record_kept zmux.10 4242 1797000123 "$caller_cmd" 0
  assert_record_kept zmux.1x 4242 1797000123 "$caller_cmd" 0
}

# The caller's own line leads with an arrow, and a label after cmd repeats the
# fields a parser might read: the handle names the instance, so it is closed.
close_reads_its_own_line_past_an_arrow_and_a_decoy_label() {
  local decoy
  decoy=$(printf 'cmd=x\tpid=1\tcreated=1')
  have_record zmux.1 4242 1797000123 "$caller_cmd" 0
  ZMX_STUB_LABELS=$decoy close_as zmux.1 zmux.1@4242-1797000123
  assert_status "$status" 0
  assert_killed_only zmux.1
  assert_no_session zmux.1
}

# The same decoy, and a handle for another instance: the real fields say it is
# not this one, so nothing is closed.
close_keeps_an_instance_the_decoy_label_does_not_name() {
  local decoy
  decoy=$(printf 'cmd=x\tpid=1\tcreated=1')
  have_record zmux.1 4242 1797000123 "$caller_cmd" 0
  ZMX_STUB_LABELS=$decoy close_handle zmux.1@4242-1797000999
  assert_status "$status" 0
  assert_one_stderr_line
  assert_no_kill
  assert_record_kept zmux.1 4242 1797000123 "$caller_cmd" 0
}

# A list that failed says nothing about who holds the name, so nothing is closed
# and the caller is told: an absent session is a different answer.
close_stops_when_the_list_fails() {
  have_record zmux.3 4242 1797000123 claude 0
  ZMX_STUB_LIST_FAIL=1 close_handle zmux.3@4242-1797000123
  assert_status "$status" 1
  assert_one_stderr_line
  assert_no_kill
  assert_record_kept zmux.3 4242 1797000123 claude 0
}

# --- the lock --------------------------------------------------------------

# detach_bounded [CMD...] — as detach, but the call cannot hang: a lock an earlier
# call's client kept would show up here as status 124, not as a suite that never
# ends.
detach_bounded() {
  local dir timeout_bin
  dir=$(project_dir zmux .git)
  # Resolved before PATH narrows, as `script` and the stubs' tools are.
  timeout_bin=$(command -v timeout) || {
    printf 'no timeout on PATH\n' >&2
    return 1
  }
  status=0
  out=$(
    cd "$dir" && PATH=$work/bare HOME=$work/home GIT_CEILING_DIRECTORIES=$work \
      ZMX_SESSION=hcom.9 ZMX_NEW_RUNNER="$work/bin/harness --runner" \
      "$timeout_bin" 15 "$work/bin/zmx-new" --detach "$@" 2> "$tmp/err"
  ) || status=$?
}

# assert_lock_at PATH — a lock file, where the launcher's $ZMX_DIR or runtime dir
# says it should be.
assert_lock_at() {
  if [ ! -f "$1/zmx-new.lock" ]; then
    printf '  no lock file at %s\n' "$1/zmx-new.lock"
    return 1
  fi
}

# The lock lives beside the sessions a caller could close: in $ZMX_DIR when the
# caller has one.
lock_file_lands_in_zmx_dir() {
  have_record zmux.2 9 10 "$caller_cmd" 0
  close_handle zmux.1@7-8
  assert_status "$status" 0
  assert_lock_at "$ZMX_DIR"
  assert_record_kept zmux.2 9 10 "$caller_cmd" 0
}

# And in the runtime dir when $ZMX_DIR is unset, the way a caller who gives no
# sessions directory runs.
lock_file_lands_in_the_runtime_dir() {
  mkdir -p "$work/runtime" || return 1
  unset ZMX_DIR
  export XDG_RUNTIME_DIR=$work/runtime
  close_handle zmux.1@7-8
  assert_status "$status" 0
  assert_lock_at "$work/runtime"
}

# A successful --detach leaves its client attached, so that client must not hold
# the lock (fd 9 closed before the attach): the next call takes it and the next
# number. Bounded, because a client that kept the lock hangs this rather than
# failing it.
detach_leaves_the_lock_free_for_the_next_call() {
  hold_clients
  detach "${caller_argv[@]}"
  assert_status "$status" 0
  assert_launched zmux.1 1
  detach_bounded "${caller_argv[@]}"
  assert_status "$status" 0
  assert_launched zmux.2 2
}

# --close takes the same lock, so while another process holds it no kill can
# happen; the record stays exactly as seeded until the holder releases.
close_waits_for_a_held_lock() {
  local lock=$work/zmx-dir/zmx-new.lock holder closer tries=100 killed_before=0
  have_record zmux.3 4242 1797000123 claude 0
  mkfifo "$work/lock-hold" || return 1
  # The holder: flock on the lock file, as the launcher takes it, then blocking on
  # a FIFO no one has written yet so the lock is held until this case releases it.
  (exec 8> "$lock" && "$FLOCK" 8 && read -r _ < "$work/lock-hold") &
  holder=$!
  # Until flock cannot take the lock for us, the holder is holding it.
  while "$FLOCK" -n "$lock" true 2> /dev/null; do
    tries=$((tries - 1))
    if [ "$tries" -eq 0 ]; then
      printf '  the holder never took the lock\n'
      kill "$holder" 2> /dev/null
      return 1
    fi
    sleep 0.05
  done
  close_handle zmux.3@4242-1797000123 &
  closer=$!
  sleep 1
  assert_no_kill || killed_before=1
  printf 'go\n' > "$work/lock-hold"
  wait "$holder" || true
  wait "$closer" || true
  if [ "$killed_before" -ne 0 ]; then
    printf '  the kill came while the lock was held\n'
    return 1
  fi
  assert_killed_only zmux.3
  assert_no_session zmux.3
}

# hold_the_lock — takes the launcher's lock in a background process, held until
# release_the_lock writes to $work/lock-hold. Sets $holder; fails if the holder
# never gets the lock, so a case that waits on it starts from a known state.
hold_the_lock() {
  local lock=$work/zmx-dir/zmx-new.lock tries=100
  mkfifo "$work/lock-hold" || return 1
  (exec 8> "$lock" && "$FLOCK" 8 && read -r _ < "$work/lock-hold") &
  holder=$!
  while "$FLOCK" -n "$lock" true 2> /dev/null; do
    tries=$((tries - 1))
    if [ "$tries" -eq 0 ]; then
      printf '  the holder never took the lock\n'
      kill "$holder" 2> /dev/null
      return 1
    fi
    sleep 0.05
  done
}

release_the_lock() {
  printf 'go\n' > "$work/lock-hold"
  wait "$holder" || true
}

# --detach takes the same lock, so while another process holds it no zmx call is
# made at all; the launch waits, then picks its number and goes ahead.
detach_waits_for_a_held_lock() {
  local early=0
  hold_the_lock
  hold_clients
  detach_background "${caller_argv[@]}"
  sleep 1
  assert_calls "$ZMX_STUB_LOG" 0 || early=1
  release_the_lock
  wait "$launcher" || true
  if [ "$early" -ne 0 ]; then
    printf '  a zmx call came while the lock was held\n'
    return 1
  fi
  status=$(cat "$work/status")
  out=$(cat "$work/out")
  assert_status "$status" 0
  assert_launched zmux.1 1
  assert_live_clients_at_most 1
}

# A lock that cannot be taken stops the call: one line on stderr, exit 1, and no
# zmx call — a kill or a launch nobody could serialise is what it refuses.
lock_dir_missing_stops_close() {
  ZMX_DIR=$work/no-such-dir close_handle zmux.3@4242-1797000123
  assert_status "$status" 1
  assert_one_stderr_line
  assert_calls "$ZMX_STUB_LOG" 0
}

lock_dir_missing_stops_detach() {
  ZMX_DIR=$work/no-such-dir detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_calls "$ZMX_STUB_LOG" 0
}

lock_take_failure_stops_close() {
  launcher_with_a_failing_flock
  close_handle zmux.3@4242-1797000123
  assert_status "$status" 1
  assert_one_stderr_line
  assert_calls "$ZMX_STUB_LOG" 0
}

lock_take_failure_stops_detach() {
  launcher_with_a_failing_flock
  detach "${caller_argv[@]}"
  assert_status "$status" 1
  assert_stdout ''
  assert_one_stderr_line
  assert_calls "$ZMX_STUB_LOG" 0
}

# --- escape hatches, aliases, pass-through ---------------------------------

raw_disables_every_rewrite() {
  ZMX_RAW=1 zmx_bare attach p.i nu
  assert_argv "$ZMX_STUB_LOG" 1 attach p.i nu
  ZMX_RAW=1 zmx_bare run p.i make
  assert_argv "$ZMX_STUB_LOG" 2 run p.i make
  assert_calls "$ZMX_STUB_LOG" 2
}

the_alias_attaches_with_labels() {
  zmx_bare a p.i nu
  assert_argv "$ZMX_STUB_LOG" 2 attach --labels 'project=p id=i' p.i nu
}

the_alias_dispatches_with_state() {
  have_session p.i
  zmx_bare r p.i make
  assert_argv "$ZMX_STUB_LOG" 2 set p.i state=working
  assert_argv "$ZMX_STUB_LOG" 3 run p.i make
}

every_other_verb_passes_through_byte_for_byte() {
  zmx_bare ls --short
  assert_argv "$ZMX_STUB_LOG" 1 ls --short
  zmx_bare kill a b --force
  assert_argv "$ZMX_STUB_LOG" 2 kill a b --force
  zmx_bare detach
  assert_argv "$ZMX_STUB_LOG" 3 detach
  zmx_bare
  assert_argv "$ZMX_STUB_LOG" 4
  assert_calls "$ZMX_STUB_LOG" 4
}

# --- runner ----------------------------------------------------------------

run_case() {
  local name=$1 case=$2
  : > "$tmp/log"
  if ! setup >> "$tmp/log" 2>&1; then
    printf 'FAIL %s (fixture)\n' "$name"
    sed 's/^/  /' "$tmp/log"
    failed=$((failed + 1))
    return
  fi
  # A plain statement: inside `if` or beside `||`, bash ignores set -e, and only
  # a case's last assertion would count.
  (set -e; "$case") < /dev/null >> "$tmp/log" 2>&1
  local status=$?
  if [ "$status" -eq 0 ]; then
    printf 'ok   %s\n' "$name"
    passed=$((passed + 1))
  else
    printf 'FAIL %s\n' "$name"
    sed 's/^/  /' "$tmp/log"
    failed=$((failed + 1))
  fi
}

passed=0
failed=0

run_case attach-names-and-labels attach_names_and_labels_at_creation
run_case attach-undotted attach_leaves_an_undotted_name_alone
run_case attach-existing attach_never_relabels_an_existing_session
run_case attach-caller-labels attach_keeps_a_callers_labels_and_adds_its_own
run_case attach-caller-wins attach_caller_given_labels_win
run_case attach-caller-wins-project attach_derives_only_the_missing_project
run_case attach-caller-wins-id attach_derives_only_the_missing_id
run_case attach-caller-wins-order attach_keeps_the_callers_word_order
run_case attach-caller-lookalike attach_a_look_alike_key_is_not_the_key
run_case attach-caller-labels-undotted attach_passes_a_callers_labels_through_on_an_undotted_name
run_case attach-scope attach_births_the_session_in_its_own_scope
run_case attach-bare-fallback attach_settles_for_bare_zmx_when_no_launcher_is_usable
run_case attach-no-user-manager attach_settles_for_bare_zmx_when_the_user_manager_is_unreachable
run_case attach-launcher-fails attach_shows_a_failing_explicit_launcher
run_case attach-no-name attach_with_no_name_is_zmxs_to_refuse
run_case attach-bare-labels attach_with_a_bare_labels_flag_is_zmxs_to_refuse
run_case attach-launcher-empty attach_launcher_can_be_switched_off_explicitly
run_case attach-launcher-data attach_launcher_is_data
run_case attach-sanitise-char attach_folds_an_unsafe_character_into_the_label
run_case attach-keeps-case attach_keeps_the_case_of_the_name
run_case attach-empty-part attach_refuses_a_name_with_an_empty_part
run_case attach-two-dots attach_refuses_a_name_with_two_dots
run_case attach-two-dots-existing attach_reaches_an_existing_session_it_would_not_create
run_case run-brackets run_brackets_the_dispatch_with_state
run_case run-failure run_exits_with_the_task_code_and_records_failure
run_case run-terminated run_records_the_task_result_after_the_caller_is_terminated
run_case run-terminated-failure run_records_a_task_failure_after_the_caller_is_terminated
run_case run-window run_has_zmx_state_show_each_state_on_the_sessions_window
run_case run-window-detached run_shows_a_detached_dispatch_once
run_case run-window-stdin run_keeps_a_piped_command_from_zmx_state
run_case run-window-failing run_is_unchanged_by_a_failing_zmx_state
run_case run-detached run_leaves_working_in_place_when_it_detaches
run_case run-creates run_creates_a_labelled_session_and_keeps_the_output_clean
run_case run-creates-undotted run_creates_an_undotted_session_without_labels
run_case run-detach-anywhere run_sees_detach_anywhere_in_the_command
run_case run-usage-error run_writes_no_state_on_a_usage_error
run_case run-usage-error-labels run_labels_a_session_even_on_a_usage_error
run_case run-piped run_brackets_a_command_piped_on_stdin
run_case run-no-name run_with_no_name_is_zmxs_to_refuse
run_case run-no-user-manager run_creates_a_labelled_session_when_the_user_manager_is_unreachable
run_case run-creation-fails run_refuses_to_dispatch_when_creation_fails
run_case run-labelling-fails run_refuses_to_dispatch_when_labelling_fails
run_case run-dot run_resolves_a_dot_to_the_current_session
run_case run-two-dots run_refuses_a_name_with_two_dots
run_case run-two-dots-existing run_reaches_an_existing_session_it_would_not_create
run_case run-dot-refused run_refuses_a_dot_outside_a_session
run_case new-first new_starts_the_first_session_of_a_project
run_case new-highest new_numbers_one_above_the_highest
run_case new-this-project new_counts_only_this_projects_numbers
run_case new-folds-dots new_folds_dots_in_the_project
run_case new-subdirectory new_names_the_project_from_a_subdirectory
run_case new-markers new_takes_every_marker_of_a_project
run_case new-home-repo new_treats_a_home_repository_as_no_project
run_case new-no-command new_with_no_command_starts_a_shell_session
run_case new-flags new_keeps_flags_for_the_harness
run_case new-in-session new_runs_directly_inside_a_session
run_case new-shell-in-session new_refuses_a_shell_session_inside_a_session
run_case new-no-terminal new_runs_directly_without_a_terminal
run_case new-subcommand new_runs_a_subcommand_directly
run_case new-one-shot new_runs_a_one_shot_flag_directly
run_case new-direct-status new_keeps_the_status_of_a_direct_run
run_case new-runner-attach new_runner_precedes_an_interactive_argv
run_case new-runner-in-session new_runner_runs_directly_in_a_session
run_case new-runner-one-shot new_runner_leaves_a_one_shot_argv_alone
run_case new-runner-no-terminal new_runner_leaves_a_non_terminal_argv_alone
run_case new-runner-one-end new_runner_needs_a_terminal_on_both_ends
run_case new-runner-no-command new_runner_leaves_a_shell_session_alone
run_case new-runner-shell-in-session new_runner_leaves_the_shell_session_error_alone
run_case new-runner-empty new_empty_runner_attaches_an_interactive_argv
run_case new-runner-empty-in-session new_empty_runner_runs_directly_in_a_session
run_case new-identity new_identity_in_a_repository
run_case new-identity-subdir new_identity_from_a_subdirectory
run_case new-identity-worktree new_identity_in_a_worktree
run_case new-identity-worktree-relative new_identity_in_a_worktree_with_a_relative_gitdir
run_case new-worktree-strip new_strips_a_project_prefixed_worktree_name
run_case new-worktree-part-free new_keeps_a_worktree_part_that_collides_with_no_other
run_case new-worktree-fold-compare new_folds_worktree_names_before_comparing_them
run_case new-worktree-fold-compare-other new_folds_the_other_worktree_names_too
run_case new-worktree-fold-collision new_accepts_worktree_names_that_fold_together
run_case new-worktree-sanitise new_sanitises_a_project_like_a_label
run_case new-marker-sanitise new_sanitises_a_marker_project_like_a_label
run_case new-worktree-sanitise-part new_sanitises_a_worktree_like_a_label
run_case new-identity-separate-git-dir new_falls_back_for_a_separate_git_dir
run_case new-identity-bare new_falls_back_in_a_bare_repository
run_case new-identity-no-marker new_identity_needs_no_marker
run_case new-identity-jj new_identity_takes_a_jj_marker
run_case new-identity-project-marker new_identity_takes_a_project_marker
run_case new-identity-home-repo new_identity_never_names_the_home_repository
run_case new-identity-home-symlink new_identity_never_names_a_symlinked_home
run_case new-identity-git-dir-empty new_falls_back_when_git_names_no_git_dir
run_case new-worktree-session new_names_a_worktree_session
run_case new-worktree-numbering new_numbers_a_worktree_separately
run_case new-identity-in-session new_identity_ignores_a_session
run_case new-registry-name new_identity_takes_the_registrys_name
run_case new-registry-argv new_asks_the_registry_for_the_name_of_the_working_directory
run_case new-registry-on-path new_finds_the_registry_on_path
run_case new-registry-off new_an_empty_registry_setting_asks_nothing
run_case new-registry-worktree new_registry_project_keeps_gits_worktree_part
run_case new-registry-no-git new_registry_names_a_directory_git_does_not
run_case new-registry-no-project new_falls_back_when_the_registry_has_no_project
run_case new-registry-missing new_falls_back_when_the_registry_is_missing
run_case new-registry-bad-answer new_falls_back_when_the_registrys_answer_is_no_name_part
run_case detach-handle detach_prints_the_handle_of_the_session_it_created
run_case detach-same-argv detach_stops_its_client_when_the_name_holds_the_callers_argv_without_its_nonce
run_case detach-human-launch detach_stops_its_client_when_the_name_holds_a_human_launch
run_case detach-other-nonce detach_stops_its_client_when_the_name_holds_another_calls_nonce
run_case detach-empty-cmd detach_moves_past_a_session_with_no_cmd
run_case detach-bare-env detach_moves_past_a_bare_env
run_case detach-launch-prefix detach_moves_past_a_bare_launch_prefix
run_case detach-three-attempts detach_gives_up_after_three_attempts_and_kills_nothing
run_case detach-timeout detach_times_out_when_the_session_never_appears
run_case detach-late-creation detach_kills_its_own_late_creation
run_case detach-late-foreign detach_leaves_a_late_session_that_is_not_its_own
run_case detach-timeout-empty-cmd detach_leaves_a_late_empty_cmd_session_alone
run_case detach-late-second-attempt detach_kills_the_late_session_of_its_second_attempt
run_case detach-malformed-pid detach_kills_a_session_whose_handle_would_be_malformed
run_case detach-no-command detach_with_no_command_is_a_usage_error
run_case detach-cmd-tab detach_refuses_a_cmd_with_a_tab
run_case detach-cmd-newline detach_refuses_a_cmd_with_a_newline
run_case close-malformed close_refuses_a_malformed_handle
run_case close-absent close_of_an_absent_name_does_nothing
run_case close-match close_kills_the_instance_whose_pid_and_created_match
run_case close-status close_exits_with_the_status_of_the_kill
run_case close-reuse-pid close_leaves_a_reused_name_with_the_same_cmd_and_another_pid
run_case close-reuse-created close_leaves_a_reused_name_with_the_same_cmd_and_another_created
run_case close-reuse-human close_leaves_a_reused_name_held_by_a_human_launch
run_case close-name-prefix close_ignores_a_longer_name_with_the_same_instance
run_case close-own-line close_reads_its_own_line_past_an_arrow_and_a_decoy_label
run_case close-decoy-label close_keeps_an_instance_the_decoy_label_does_not_name
run_case close-list-failure close_stops_when_the_list_fails
run_case lock-in-zmx-dir lock_file_lands_in_zmx_dir
run_case lock-in-runtime-dir lock_file_lands_in_the_runtime_dir
run_case detach-lock-free detach_leaves_the_lock_free_for_the_next_call
run_case close-waits-for-lock close_waits_for_a_held_lock
run_case detach-lock-wait detach_waits_for_a_held_lock
run_case lock-dir-missing-close lock_dir_missing_stops_close
run_case lock-dir-missing-detach lock_dir_missing_stops_detach
run_case lock-take-failure-close lock_take_failure_stops_close
run_case lock-take-failure-detach lock_take_failure_stops_detach
run_case raw raw_disables_every_rewrite
run_case alias-attach the_alias_attaches_with_labels
run_case alias-run the_alias_dispatches_with_state
run_case pass-through every_other_verb_passes_through_byte_for_byte

printf '\n%s passed, %s failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]

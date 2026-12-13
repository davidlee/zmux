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
#
# `zmx` and `git` are addressed by absolute path, substituted at build time.
# Everything else is shell builtins: the user's PATH stays the user's.
set -u

ZMX='@zmx@'
GIT='@git@'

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

# Sets `project` and `identifier` from git, failing where git cannot name an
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
  project=$(name_part "${main_dir##*/}")
  identifier=$project
  [ "$git_dir" = "$common_dir" ] && return 0
  identifier="$project-$(worktree_part "$project" "$common_dir" "${git_dir##*/}")"
}

# Sets `project` and `identifier` for $PWD: from git where it can name the
# repository, by the markers otherwise, where the two are equal.
identity() {
  if ! git_identity; then
    dir=$(project_dir)
    project=$(name_part "${dir##*/}")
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

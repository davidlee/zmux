# The launcher: a caller of the wrapper, so the wrapper it reaches is whichever
# this package set calls zmx, addressed by absolute path. It asks git for the
# repository's identity, at an absolute path too, so neither is a PATH search.
# The lock that serialises `--detach` and `--close`, and the clock and pause its
# poll uses, are absolute paths for the same reason. As for the wrapper, the
# script keeps its own `#!/bin/sh` and adds nothing to the caller's PATH.
{
  coreutils,
  git,
  runCommand,
  util-linux,
  zmx,
}:
runCommand "zmx-new" {meta.mainProgram = "zmx-new";} ''
  mkdir -p "$out/bin"
  substitute ${./zmx-new.sh} "$out/bin/zmx-new" \
    --replace-fail '@zmx@' '${zmx}/bin/zmx' \
    --replace-fail '@git@' '${git}/bin/git' \
    --replace-fail '@flock@' '${util-linux}/bin/flock' \
    --replace-fail '@date@' '${coreutils}/bin/date' \
    --replace-fail '@sleep@' '${coreutils}/bin/sleep'
  chmod +x "$out/bin/zmx-new"
''

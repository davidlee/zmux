# The launcher: a caller of the wrapper, so the wrapper it reaches is whichever
# this package set calls zmx, addressed by absolute path. It asks git for the
# repository's identity, at an absolute path too, so neither is a PATH search.
# As for the wrapper, the script keeps its own `#!/bin/sh` and adds nothing to
# the caller's PATH.
{
  git,
  runCommand,
  zmx,
}:
runCommand "zmx-new" {meta.mainProgram = "zmx-new";} ''
  mkdir -p "$out/bin"
  substitute ${./zmx-new.sh} "$out/bin/zmx-new" \
    --replace-fail '@zmx@' '${zmx}/bin/zmx' \
    --replace-fail '@git@' '${git}/bin/git'
  chmod +x "$out/bin/zmx-new"
''

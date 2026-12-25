# A host's `zmx-state`. Separate from the wrapper, and out of `dev-tools`, because a
# jail carries both and its own `zmx-state` must not be shadowed (flakes:IMP-070). It
# finds `zmx` on the caller's PATH, as the session's daemon is whatever that `zmx` is.
# `jq` it carries: orrery's picker calls `--sweep` from a PATH that may hold none.
{
  runCommand,
  jq,
}:
runCommand "zmx-state" {meta.mainProgram = "zmx-state";} ''
  install -Dm755 ${./zmx-state.sh} "$out/bin/zmx-state"
  substituteInPlace "$out/bin/zmx-state" --replace-fail '| jq -r' '| ${jq}/bin/jq -r'
''

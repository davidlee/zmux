// A scratch HOME for testing a harness's state hook: the script installed as its
// fragment expects, the real `zmx-state`, fakes of `zmx` and `orrery` that record
// their argv, and a fake `ps`. Nothing here runs a harness, zmx or orrery, or reads the
// real process table.
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

export const harnessDir = (name: string) => resolve(import.meta.dirname, "../harness", name);

// The hook commands a fragment registers for an event, which read the same in
// Claude Code's settings.json and Codex's hooks.json.
export const registered = (fragment: string) => JSON.parse(readFileSync(fragment, "utf8")).hooks;

// `zmx-state` on PATH in front of a fake `zmx` and a fake `orrery`, which shadows a
// real one: no case can reach a real window.
export function scratchZmx() {
  // Resolved, as a real HOME is: macOS puts tmpdir() behind a symlink, and a hook's
  // $PWD never matches an unresolved one.
  const home = realpathSync(mkdtempSync(join(tmpdir(), "zmx-state-")));
  const bin = join(home, "bin");
  const stateCommand = join(bin, "zmx-state");
  mkdirSync(bin);
  symlinkSync(resolve(import.meta.dirname, "../pkgs/zmx-state/zmx-state.sh"), stateCommand);

  const log = join(home, "calls");
  const script = (path: string, body: string) => {
    rmSync(path, { force: true });
    writeFileSync(path, `#!/bin/sh\n${body}\n`);
    chmodSync(path, 0o755);
  };
  const fakeZmx = (body: string) => script(join(bin, "zmx"), `echo "$*" >> "${log}"\n${body}`);
  const labels = (line: string) => fakeZmx(`[ "$1" = get ] && echo '${line}'\nexit 0`);
  // As a jail has it: no `zmx` of any use, and a relay's reply, without a newline.
  const relayed = (reply: string) => script(stateCommand, `echo "zmx-state $*" >> "${log}"\nprintf '%s' '${reply}'`);
  const lines = (path: string) => (existsSync(path) ? readFileSync(path, "utf8").trim().split("\n") : []);
  const calls = () => lines(log);
  const writes = () => calls().filter((call) => call.startsWith("set "));
  // Each call's wait bound, then its argv.
  const windowLog = join(home, "window-calls");
  const fakeOrrery = (body: string) =>
    script(join(bin, "orrery"), `echo "\${ORRERY_TIMEOUT:-unbounded} $*" >> "${windowLog}"\n${body}`);
  const windowCalls = () => lines(windowLog);
  // What the `windows` query serves; every other call succeeds in silence.
  const windows = (items: object[]) => fakeOrrery(`[ "$1" != --json ] || cat <<'EOF'\n${JSON.stringify(items)}\nEOF`);
  // The process table, a row of `pid ppid args` each: `zmx-state` finds a session's
  // clients there.
  const processes = (...rows: string[]) => script(join(bin, "ps"), `cat <<'EOF'\n${rows.join("\n")}\nEOF`);

  labels("id=1 project=docs");
  fakeOrrery("exit 0");
  processes();
  return { home, bin, fakeZmx, labels, relayed, calls, writes, fakeOrrery, windowCalls, windows, processes, dispose: () => rmSync(home, { recursive: true }) };
}

export function scratchHome(harness: string, configDir: string) {
  const scratch = scratchZmx();
  mkdirSync(join(scratch.home, configDir, "hooks"), { recursive: true });
  symlinkSync(join(harnessDir(harness), "zmx-state.sh"), join(scratch.home, configDir, "hooks/zmx-state.sh"));
  return scratch;
}

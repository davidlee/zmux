// Behaviour of the host's `zmx-state`, against a fake `zmx`. The jail's has the same
// contract, and lives with the relay in ~/flakes (flakes:IMP-070).
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { join } from "node:path";
import { afterEach, beforeEach, test } from "node:test";
import { scratchZmx } from "./hook-fixture.ts";

let scratch: ReturnType<typeof scratchZmx>;

const run = (args: string[], session = "docs.1", env: Record<string, string> = {}) =>
  spawnSync("zmx-state", args, {
    encoding: "utf8",
    input: "the hook's own input",
    env: { PATH: `${scratch.bin}:${process.env.PATH}`, ZMX_SESSION: session, ...env },
  });

// What a write says of a session: its tag, then the labels a window carries.
const said = (session: string, labels: Record<string, string> = {}) =>
  JSON.stringify({
    "zmx/session": session,
    ...Object.fromEntries(Object.entries(labels).map(([key, value]) => [`zmux/${key}`, value])),
  });

// One write, bounded to a second, to the window that process $1 is in.
const clientWrite = (pid: number, session: string, labels?: Record<string, string>) =>
  `1 set-window-attributes process=${pid} ${said(session, labels)}`;

// The same by session, for an orrery that finds no client's window: the command of
// the user's config that IMP-023 replaces.
const windowWrite = (session: string, labels?: Record<string, string>) =>
  `1 set-zmx-session-attributes ${session} ${said(session, labels)}`;

// And to the one window orrery's launcher tagged, for an orrery with neither.
const taggedWindowWrite = (session: string, labels?: Record<string, string>) =>
  `1 set-window-attributes zmx/session=${session} ${said(session, labels)}`;

beforeEach(() => {
  scratch = scratchZmx();
});

afterEach(() => scratch.dispose());

for (const value of ["working", "blocked"]) {
  test(`${value} is written on the session around it, and its labels are printed`, () => {
    const { status, stdout } = run([value]);
    assert.equal(status, 0);
    assert.equal(stdout, "id=1 project=docs");
    assert.deepEqual(scratch.calls(), [`set . state=${value}`, "get ."]);
  });
}

test("outside a session it does nothing, and succeeds", () => {
  const { status, stdout } = run(["blocked"], "");
  assert.equal(status, 0);
  assert.equal(stdout, "");
  assert.deepEqual(scratch.calls(), []);
});

for (const args of [["done"], ["failed"], ["blocked; rm"], []]) {
  test(`a harness can't write ${JSON.stringify(args)}`, () => {
    const { status, stdout } = run(args);
    assert.equal(status, 0);
    assert.equal(stdout, "");
    assert.deepEqual(scratch.calls(), []);
  });
}

test("a refused write prints nothing and succeeds", () => {
  scratch.fakeZmx("echo refused >&2\nexit 1");
  const { status, stdout, stderr } = run(["blocked"]);
  assert.equal(status, 0);
  assert.equal(stdout, "");
  assert.equal(stderr, "");
});

test("labels that can't be read leave the one just written", () => {
  scratch.fakeZmx('[ "$1" = set ]');
  const { status, stdout } = run(["blocked"]);
  assert.equal(status, 0);
  assert.equal(stdout, "state=blocked");
});

test("zmx gets none of the caller's stdin", () => {
  const seen = join(scratch.home, "stdin");
  scratch.fakeZmx(`cat >> "${seen}"`);
  run(["blocked"]);
  assert.equal(spawnSync("cat", [seen], { encoding: "utf8" }).stdout, "");
});

// --- the session's window (IMP-021) ------------------------------------------

test("a report writes the session's project and state on its window", () => {
  run(["blocked"]);
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", { project: "docs", state: "blocked" })]);
});

test("a session with no project writes its state alone", () => {
  scratch.labels("role=notes");
  run(["working"], "scratch");
  assert.deepEqual(scratch.windowCalls(), [windowWrite("scratch", { state: "working" })]);
});

test("the state on the window is the one just written, whatever the labels say", () => {
  scratch.labels("id=1 project=docs state=working");
  run(["blocked"]);
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", { project: "docs", state: "blocked" })]);
});

test("nothing written on the session is nothing written on its window", () => {
  run(["blocked"], "");
  run(["done"]);
  scratch.fakeZmx("exit 1");
  run(["blocked"]);
  assert.deepEqual(scratch.windowCalls(), []);
});

const unusable: [string, () => Record<string, string>][] = [
  ["absent", () => ({ ZMX_ORRERY: "no-such-orrery" })],
  ["turned off", () => ({ ZMX_ORRERY: "" })],
  ["failing", () => (scratch.fakeOrrery("echo refused\necho refused >&2\nexit 1"), {})],
];
for (const [what, arrange] of unusable) {
  test(`an orrery that is ${what} changes nothing a harness sees`, () => {
    const { status, stdout, stderr } = run(["blocked"], "docs.1", arrange());
    assert.equal(status, 0);
    assert.equal(stdout, "id=1 project=docs");
    assert.equal(stderr, "");
  });
}

test("an orrery that refuses the write by session is asked for the tagged window", () => {
  scratch.fakeOrrery('[ "$1" != set-zmx-session-attributes ]');
  run(["blocked"]);
  const labels = { project: "docs", state: "blocked" };
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", labels), taggedWindowWrite("docs.1", labels)]);
});

test("orrery turned off is not called", () => {
  run(["blocked"], "docs.1", { ZMX_ORRERY: "" });
  assert.deepEqual(scratch.windowCalls(), []);
});

test("ZMX_ORRERY names another program", () => {
  scratch.fakeOrrery("exit 0");
  spawnSync("mv", [join(scratch.bin, "orrery"), join(scratch.bin, "other")]);
  run(["blocked"], "docs.1", { ZMX_ORRERY: "other" });
  assert.equal(scratch.windowCalls().length, 1);
});

test("orrery gets none of the caller's stdin", () => {
  const seen = join(scratch.home, "orrery-stdin");
  scratch.fakeOrrery(`cat >> "${seen}"`);
  run(["blocked"]);
  assert.equal(spawnSync("cat", [seen], { encoding: "utf8" }).stdout, "");
});

// --window NAME: what a session's labels say, on its window, for a caller outside it.

test("--window writes a named session's labels on its window, and no label", () => {
  scratch.labels("id=2 project=docs role=tests state=blocked");
  const { status, stdout } = run(["--window", "docs.2"], "");
  assert.equal(status, 0);
  assert.equal(stdout, "");
  assert.deepEqual(scratch.calls(), ["get docs.2"]);
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.2", { project: "docs", state: "blocked" })]);
});

test("--window on a session with no state writes its project alone", () => {
  run(["--window", "docs.1"], "");
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", { project: "docs" })]);
});

test("--window on a session that can't be read writes nothing, and succeeds", () => {
  scratch.fakeZmx("exit 1");
  const { status, stdout, stderr } = run(["--window", "scratch"], "");
  assert.equal(status, 0);
  assert.equal(stdout + stderr, "");
  assert.deepEqual(scratch.windowCalls(), []);
});

test("--window on a session with neither label writes its tag alone", () => {
  scratch.labels("role=notes");
  run(["--window", "scratch"], "");
  assert.deepEqual(scratch.windowCalls(), [windowWrite("scratch")]);
});

test("--window with no name does nothing, and succeeds", () => {
  const { status } = run(["--window"], "docs.1");
  assert.equal(status, 0);
  assert.deepEqual([scratch.calls(), scratch.windowCalls()], [[], []]);
});

// --- a session's clients (IMP-023) -------------------------------------------

// A terminal, its shell, and what the shell runs: three rows of the process table.
const terminal = (pid: number, ...commands: string[]) => [
  `${pid} 1 ghostty`,
  `${pid + 1} ${pid} zsh`,
  ...commands.map((command, index) => `${pid + 2 + index} ${pid + 1} ${command}`),
];

test("a report is written to the window of each client of the session", () => {
  scratch.processes(
    ...terminal(100, "/nix/store/x-zmx-1.0.2/bin/zmx attach --labels project=docs id=1 docs.1 claude --resume"),
    ...terminal(200, "zmx attach docs.1"),
    ...terminal(300, "zmx attach docs.10", "zmx list docs.1", "vim attach docs.1"),
  );
  run(["blocked"]);
  const labels = { project: "docs", state: "blocked" };
  assert.deepEqual(scratch.windowCalls(), [clientWrite(102, "docs.1", labels), clientWrite(202, "docs.1", labels)]);
});

test("a session's server, which its creating client forked, is not a second client", () => {
  const attach = "zmx attach --labels project=docs id=1 docs.1 claude";
  scratch.processes(...terminal(100, attach), `150 102 ${attach}`);
  run(["blocked"]);
  assert.deepEqual(scratch.windowCalls(), [clientWrite(102, "docs.1", { project: "docs", state: "blocked" })]);
});

test("a client in no window is nothing to report while another's is written", () => {
  scratch.processes("50 1 zmx attach docs.1", ...terminal(100, "zmx attach docs.1"));
  scratch.fakeOrrery('[ "$2" != process=50 ]');
  run(["blocked"]);
  const labels = { project: "docs", state: "blocked" };
  assert.deepEqual(scratch.windowCalls(), [clientWrite(50, "docs.1", labels), clientWrite(102, "docs.1", labels)]);
});

test("an orrery that writes no client's window is asked by session", () => {
  scratch.processes(...terminal(100, "zmx attach docs.1"));
  scratch.fakeOrrery('[ "$1" = set-zmx-session-attributes ]');
  run(["blocked"]);
  const labels = { project: "docs", state: "blocked" };
  assert.deepEqual(scratch.windowCalls(), [clientWrite(102, "docs.1", labels), windowWrite("docs.1", labels)]);
});

test("--window writes to each client's window too", () => {
  scratch.processes(...terminal(100, "zmx attach docs.2"));
  scratch.labels("id=2 project=docs state=blocked");
  run(["--window", "docs.2"], "");
  assert.deepEqual(scratch.windowCalls(), [clientWrite(102, "docs.2", { project: "docs", state: "blocked" })]);
});

test("a session whose name is no token is written on no window", () => {
  run(["blocked"], 'docs"1');
  assert.deepEqual(scratch.windowCalls(), []);
});

// --sweep: every window's attributes brought up to date, for orrery's picker.

const forgotten = (id: string) =>
  `1 set-window-attributes @${id} {"zmx/session":null,"zmux/project":null,"zmux/state":null}`;
const window = (id: string, pid: number | null, session?: string) => ({
  id,
  pid,
  attributes: session ? { "zmx/session": session, "zmux/state": "blocked", role: "kept" } : {},
});

test("--sweep clears a window that no client of its session is in, and rewrites the rest", () => {
  scratch.processes(
    ...terminal(100, "zmx attach docs.1"),
    ...terminal(200),
    ...terminal(300, "zmx attach docs.1"),
    // A terminal started from a terminal's shell: its client is in the nearer one.
    ...terminal(400),
    "410 401 ghostty",
    "411 410 zmx attach docs.4",
  );
  scratch.windows([
    window("shown", 100, "docs.1"),
    window("detached", 200, "docs.2"),
    window("untagged", 300),
    window("retagged", 300, "docs.3"),
    window("outer", 400, "docs.4"),
    window("inner", 410),
    window("pidless", null, "docs.5"),
    { id: "foreign", pid: 200, attributes: { "zmx/session": ["a", "b"] } },
  ]);
  const { status, stdout, stderr } = run(["--sweep"], "");
  assert.equal(status, 0);
  assert.equal(stdout + stderr, "");
  assert.deepEqual(scratch.calls(), ["get docs.1", "get docs.4"]);
  const labels = { project: "docs" };
  assert.deepEqual(scratch.windowCalls(), [
    "1 --json windows",
    forgotten("detached"),
    forgotten("retagged"),
    forgotten("outer"),
    clientWrite(102, "docs.1", labels),
    clientWrite(302, "docs.1", labels),
    clientWrite(411, "docs.4", labels),
  ]);
});

for (const [what, arrange] of unusable) {
  test(`--sweep with an orrery that is ${what} writes nothing, and succeeds`, () => {
    const { status, stdout, stderr } = run(["--sweep"], "", arrange());
    assert.equal(status, 0);
    assert.equal(stdout + stderr, "");
    assert.deepEqual(scratch.calls(), []);
  });
}

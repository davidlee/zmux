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

// One write to the windows that show session $1, bounded to a second.
const windowWrite = (session: string, attributes: Record<string, string>) =>
  `1 set-zmx-session-attributes ${session} ${JSON.stringify(attributes)}`;

// The same to the one window orrery's launcher tagged, for an orrery without that command.
const taggedWindowWrite = (session: string, attributes: Record<string, string>) =>
  `1 set-window-attributes zmx/session=${session} ${JSON.stringify(attributes)}`;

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
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", { "zmux/project": "docs", "zmux/state": "blocked" })]);
});

test("a session with no project writes its state alone", () => {
  scratch.labels("role=notes");
  run(["working"], "scratch");
  assert.deepEqual(scratch.windowCalls(), [windowWrite("scratch", { "zmux/state": "working" })]);
});

test("the state on the window is the one just written, whatever the labels say", () => {
  scratch.labels("id=1 project=docs state=working");
  run(["blocked"]);
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", { "zmux/project": "docs", "zmux/state": "blocked" })]);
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
  const attributes = { "zmux/project": "docs", "zmux/state": "blocked" };
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", attributes), taggedWindowWrite("docs.1", attributes)]);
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
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.2", { "zmux/project": "docs", "zmux/state": "blocked" })]);
});

test("--window on a session with no state writes its project alone", () => {
  run(["--window", "docs.1"], "");
  assert.deepEqual(scratch.windowCalls(), [windowWrite("docs.1", { "zmux/project": "docs" })]);
});

for (const [what, zmx] of [
  ["that can't be read", "exit 1"],
  ["with neither label", "echo role=notes"],
]) {
  test(`--window on a session ${what} writes nothing, and succeeds`, () => {
    scratch.fakeZmx(zmx);
    const { status, stdout, stderr } = run(["--window", "scratch"], "");
    assert.equal(status, 0);
    assert.equal(stdout + stderr, "");
    assert.deepEqual(scratch.windowCalls(), []);
  });
}

test("--window with no name does nothing, and succeeds", () => {
  const { status } = run(["--window"], "docs.1");
  assert.equal(status, 0);
  assert.deepEqual([scratch.calls(), scratch.windowCalls()], [[], []]);
});

# Working in This Repository

This guide is for anyone, human or agent, changing this repository. Read `ROADMAP.md` and `STATUS.md` first.

## Working Across Long Sessions

The agent that builds this runs on a model with a large context window, but its sessions are compressed and restarted, and detail is lost each time. Work so that never matters:

- Do one milestone at a time, and inside it one step at a time that ends in a commit with `scripts/check.sh` green.
- Keep every source file under about 600 lines; split before it grows past that.
- Never print a whole data file (the vendored test files, the generated corpora, and the fixtures are large). Use `head`, `tail`, `grep`, and `sed -n` to read the part you need.
- Keep `STATUS.md` short (under 60 lines): current milestone, last done, next step, blocked on, and a dated log of one line per push. Move older log lines to `docs/LOG.md`.
- Write down anything you will need later in `STATUS.md` or `docs/`, not in your head: the next session starts from those files.

## Rules

- Run `scripts/check.sh` before every push. It must pass. CI runs the same thing.
- Tests always run with a time limit. `scripts/check.sh` runs `swift test` as `python3 scripts/run-bounded.py "${TEST_TIMEOUT:-600}" swift test`; the script stops the whole run after `TEST_TIMEOUT` seconds, names the tests still running, and leaves no test process behind. Run single tests the same way, for example `python3 scripts/run-bounded.py 300 swift test --filter SomeTests`, never bare. A timeout is a bug: find the loop, never raise the limit to get green.
- Every loop that walks input must consume at least one unit of input or stop on each pass. Where that can't be seen at a glance (retries, backtracking, fix-point passes), give the loop a step budget that throws or fails when it runs out, and add a test for the input that would have spun.
- Measure performance in release mode (`swift build -c release`, `swift test -c release`); debug numbers don't count toward any milestone.
- CI also builds on Linux, which you can't run here. Use only the Swift standard library and the Foundation APIs that exist on Linux: never CoreFoundation (`CF…` functions and types), `Darwin`, or Objective-C bridging. CI uses the Swift preinstalled on the runner images; don't add a setup action or pin a Swift version.
- CI is the gate. A red run is a failure of this repository unless its log shows a cause outside it. Exit 143 or a kill in the middle of a build means the compiler ran out of memory, so generate data tables as string literals decoded at first use, never as large typed array or dictionary literals. Never tag a commit whose CI is red.
- Every change in behavior comes with tests. Every bug fix starts with a test that fails without the fix.
- Never skip, disable, or loosen a test or check to get green. Never edit the vendored conformance data except to update it from upstream, and say so in the commit.
- Commit in small steps with clear messages. Never force-push or rewrite pushed history, and never delete `main`.
- Add a dependency only when the gain is clear, from a well-known, maintained project with a permissive license, and record it in `docs/decisions/`.
- Record each significant decision in `docs/decisions/NNNN-<slug>.md` (Context, Decision, Consequences).
- When something needs a person (an account, a key, a judgment call), list it under "Needs the Maintainer" in `STATUS.md` and keep going with the next thing you can do. Never stop to ask.

## Public Repository

Everything here is public. Never commit secrets of any kind, email addresses, hostnames, IP addresses, local paths outside the repository, or anything about the machines or services used to develop it. Test data uses obviously fake values (`alice`, `example.com`). Commit messages describe the code only.

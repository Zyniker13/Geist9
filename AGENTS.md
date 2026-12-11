# Working in This Repository

This guide is for anyone, human or agent, changing this repository. Read `ROADMAP.md` and `STATUS.md` first.

## Working With a Small Context Window

The agent that builds this runs on a model that reads about 65,000 tokens at a time. Work so that never matters:

- Do one milestone at a time, and inside it one small step at a time. Read only the files that step needs.
- Keep every source file under about 400 lines; split before it grows past that.
- Never print a whole large file, log, or test output. Use `head`, `tail`, `grep` and `sed -n` to read just the part you need, and pipe long command output through `tail -40`.
- Keep `STATUS.md` short (under 60 lines): current milestone, last done, next step, blocked on, and a dated log of one line per push. Move older log lines to `docs/LOG.md`.
- Write down anything you will need later in `STATUS.md` or `docs/`, not in your head: the next conversation starts from those files.

## Rules

- Run `scripts/check.sh` before every push. It must pass. CI runs the same thing.
- Tests always run with a time limit. `scripts/check.sh` runs `swift test` through `scripts/run-bounded.py`, which stops the whole run after `TEST_TIMEOUT` seconds (1800 by default, about two and a half times the longest CI test run), names the tests still running, and leaves no test process behind. Run single tests the same way, for example `python3 scripts/run-bounded.py 300 swift test --filter SomeTests`, never bare. A timeout is a bug: find the loop, never raise the limit to get green.
- Every loop that walks input must consume at least one unit of input or stop on each pass. Where that can't be seen at a glance (retries, backtracking, fix-point passes), give the loop a step budget that throws or fails when it runs out, and add a test for the input that would have spun.
- CI also builds on Linux, which you can't run here. Use only the Swift standard library and the Foundation APIs that exist on Linux: never CoreFoundation (`CF…` functions and types), `Darwin`, or Objective-C bridging. CI uses the Swift preinstalled on the runner images; don't add a setup action or pin a Swift version.
- Every change in behavior comes with tests. Every bug fix starts with a test that fails without the fix.
- Never skip, disable, or loosen a test or check to get green. Never edit the vendored conformance data except to update it from upstream, and say so in the commit.
- Commit in small steps with clear messages. Never force-push or rewrite pushed history, and never delete `main`.
- Add a dependency only when the gain is clear, from a well-known, maintained project with a permissive license, and record it in `docs/decisions/`.
- Record each significant decision in `docs/decisions/NNNN-<slug>.md` (Context, Decision, Consequences).
- When something needs a person (an account, a key, a judgment call), list it under "Needs the Maintainer" in `STATUS.md` and keep going with the next thing you can do. Never stop to ask.

## Public Repository

Everything here is public. Never commit secrets of any kind, email addresses, hostnames, IP addresses, local paths outside the repository, or anything about the machines or services used to develop it. Test data uses obviously fake values (`alice`, `example.com`). Commit messages describe the code only.

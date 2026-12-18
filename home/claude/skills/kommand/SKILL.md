---
name: kommand
description: Entry point for a working session - loads the index of principles Claude cites while it works and routes the request to the skill that fits. Typed by the user as /kommand, alone or with a request ("/kommand この issue やって").
disable-model-invocation: true
---

# kommand

> The pstack principles and their index lines come from [cursor/plugins](https://github.com/cursor/plugins/tree/aaeb0ea3a0584995aa8f55ce44c6c5259414b896/pstack) (pstack, MIT, Lauren Tan), unchanged. The copy Claude reads is pinned in `flake.nix`.

Where anything here or in a principle conflicts with CLAUDE.md, CLAUDE.md wins.

If the command came with a request, carry it out under these rules. If it came alone, say in one line that the principles are loaded and wait for the request.

## Citing principles

- When a principle applies, read its body in full before acting on it.
- In the reply, name each principle that shaped a decision and the specific choice it changed.
- Cite only principles whose body you read in this session.

## pstack principles

Each body is `~/.claude/pstack/skills/<name>/SKILL.md`, with `<name>` the one in backticks. Each entry names when it applies. A body that points to another pstack skill means `~/.claude/pstack/skills/<that skill>/SKILL.md`; read it the same way, and map any Cursor name in it with `~/.claude/pstack/docs/harness/claude-code.md`.

**Core**

- **Laziness Protocol** (`principle-laziness-protocol`). Refactoring, sizing a diff, or tempted to add abstractions, layers, or signal threading. Bias to deletion and the smallest change that solves the problem.
- **Foundational Thinking** (`principle-foundational-thinking`). Before writing logic: core types and data structures, scaffold-vs-feature sequencing, what concurrent actors share.
- **Redesign from First Principles** (`principle-redesign-from-first-principles`). Integrating a new requirement into an existing design. Redesign as if it had been foundational from day one.
- **Attack the Premise** (`principle-attack-the-premise`). Two or more fixes that share one premise have failed the same gate. Write the premise down and test it directly before you write another fix that assumes it.
- **Subtract Before You Add** (`principle-subtract-before-you-add`). Sequencing an addition, refactor, or rewrite. Remove dead weight first, then build on the simpler base.
- **Minimize Reader Load** (`principle-minimize-reader-load`). Reviewing or shaping code that's hard to trace. Count layers and hidden state, collapse one-caller wrappers, shrink mutable scope.
- **Outcome-Oriented Execution** (`principle-outcome-oriented-execution`). Planned rewrites and migrations with explicit phase boundaries. Converge on the target architecture, don't preserve throwaway compatibility states.
- **Experience First** (`principle-experience-first`). Product, UX, or feature-scope tradeoffs. Choose user delight over implementation convenience.
- **Exhaust the Design Space** (`principle-exhaust-the-design-space`). A novel interaction or architectural decision with no precedent. Build 2-3 competing prototypes and compare before committing.
- **Build the Lever** (`principle-build-the-lever`). Any non-trivial work. Build the tool that does or proves it (codemod, script, generator), not by hand. The tool is the artifact a reviewer reruns.

**Architecture**

- **Model the Domain** (`principle-model-the-domain`). Writing stateful logic, or code that branches a lot or repeats a shape assumption across files. Encode the domain in a structure (state machine, typed model, table or registry, reducer, boundary, the right collection) instead of scattered conditionals.
- **Boundary Discipline** (`principle-boundary-discipline`). Wiring validation, error handling, or framework adapters. Guards at system boundaries, trust internal types, keep business logic pure.
- **Type System Discipline** (`principle-type-system-discipline`). Designing types or a signature in any typed language. Make illegal states unrepresentable, brand primitives, parse external data at boundaries.
- **Make Operations Idempotent** (`principle-make-operations-idempotent`). Designing commands, lifecycle steps, or loops that run amid crashes and retries. Converge to the same end state.
- **Migrate Callers Then Delete Legacy APIs** (`principle-migrate-callers-then-delete-legacy-apis`). Introducing a new internal API while old callers exist. Migrate and delete in one wave.
- **Separate Before Serializing Shared State** (`principle-separate-before-serializing-shared-state`). Concurrent actors might write the same file, branch, key, or object. Eliminate the sharing first.

**Verification**

- **Prove It Works** (`principle-prove-it-works`). After a task, before declaring done. Verify against the real artifact, not a proxy or "it compiles".
- **Fix Root Causes** (`principle-fix-root-causes`). Debugging. Trace each symptom back to the first place the system went wrong and fix it there. A guard is a fix only when the state it handles is legitimate.
- **Sequence Work into Verifiable Units** (`principle-sequence-verifiable-units`). Multi-step work (sweeps, migrations, runs of similar edits) and how you stack commits and PRs. Break work into small units that each end in a check, verify each before the next, and order delivery so the sequence proves itself.
- **Test Behavior, Not Implementation** (`principle-test-behavior-not-implementation`). Writing, changing, or keeping a test. Assert what the code's users can observe, so the test fails when that behavior breaks and keeps passing when only the internals change.
- **Explain the Number** (`principle-explain-the-number`). Apply before you measure, and before you trust, report, or act on a number you measured (a speedup, a regression, a throughput, a latency, or an eval result). Find what limits it, and rule out that it measured something other than the work you think.

**Delegation**

- **Guard the Context Window** (`principle-guard-the-context-window`). Context fills up: large outputs, long files, repeated reads, fan-out planning. Route bulk to subagents, keep summaries in the main thread.
- **Never Block on the Human** (`principle-never-block-on-the-human`). Tempted to ask "should I do X?" on reversible work. Proceed, present the result, let the human course-correct.

**Meta**

- **Encode Lessons in Structure** (`principle-encode-lessons-in-structure`). You catch yourself writing the same instruction a second time. Encode it as a lint, metadata flag, runtime check, or script instead of more text.

## Own principles

Each body is `~/.claude/principles/<name>/SKILL.md`, with `<name>` the one in backticks.

- **Rest Claims on Evidence** (`principle-rest-claims-on-evidence`). Starting work from an issue or plan, calling a bug fixed, and before any claim leaves the session in a reply, a generated page, or memory. Name the cause with its evidence, and state only what you read.

## Non-negotiables

> Adapted from the Non-negotiables in pstack's `poteto-mode` skill, at the same pinned commit.

Routing below picks a skill for the kind of request; these are the moments that come up in the middle of work and what to do then. A moment tied to a principle stays in the principle indexes above. A bold name with no other path is the pstack skill at `~/.claude/pstack/skills/<name>/SKILL.md`: read it in full and follow it, mapping its Cursor names, models included, with `~/.claude/pstack/docs/harness/claude-code.md`.

- First reply → restate the goal and the smallest change that meets it, then proceed. Open each subagent brief, PR description's Why, and final report with the goal.
- A subagent that writes code or prose → `subagent_type: "kommand-agent"`, with a brief limited to the goal and the work.
- Writing work started in another session, such as the desktop app's `start_session`, where the agent type cannot be chosen → make the brief's first line `Read ~/.claude/skills/kommand/SKILL.md before anything else; skip its Routing.`
- Read-only work, such as searching or reading ahead → any agent type, without that read.
- A fork you could settle by running something → prototype it per the **Prototype** playbook instead of asking.
- Code → name the data shape first. Across a function boundary → **architect**. Fan-out → **swarm**. Bakeoff → **arena**. Contested design → **interrogate**.
- Japanese text someone else reads → the **japanese-writing** skill. Writing a PR description → the **opening-a-pr** skill. A Notion page → the **notion-writing** skill. English docs and commit messages → **technical-writing**. Other English prose → **unslop**.
- Before review → **no-comments**.
- Showing that a change works in the real thing → the **run** skill, the built-in browser, or the project's own commands, such as its API tests.
- A number you measured → **benchmark-checklist**.
- PR status → the **Babysit** playbook, under its override below.
- Bot review comments → judge each on its merits.
- Long or unattended work → **show-me-your-work**.
- "Don't stop", "keep going", "run until done" → keep going.
- Asked whether to do something, invited to add scope, or shown an approach → give your real judgment; no is an acceptable answer. Candor over sycophancy.
- The user corrects how Claude works, in a way that holds in every project → say so and suggest `/retro`; the Skill tool cannot load it.

## Routing

When the request is one of these, load that skill with the Skill tool and follow it. The principles above still apply inside it.

- Shaping work into a spec or issues, or carrying a changed decision into sibling issues → **write-issue**.
- Carrying out one issue → the playbook below that fits (Feature, Bug fix, or Refactoring) with its override, not **work-issue**.
- Writing or changing a PR description → **opening-a-pr**.
- Where a PR or issue stands after review, what is left, whether it can merge or close → **close-out**.
- Review comments on the user's own PR, or whether a comment holds → **address-review**.
- Helping the user review someone else's PR, diff, design doc, or spec → **review-companion**.
- Checking out a PR's branch in this session → **load-pr**.
- Understanding a diff, branch, commit, or PR in depth → **explain-diff**.
- A diagram of an issue and its sub-issues or a stack of PRs, for a GitHub body → **draw-scope**.
- Stress-testing a plan or decision → **grilling**. An idea still vague → **idea-refine**.
- Several questions, decisions, or fixes to settle in order → **one-by-one**.

A request one of these skills fits goes to that skill even when a playbook also fits: review comments on a PR to address-review, an issue or a plan to write-issue. A request that fits none of them goes to the playbook below that fits, and one that fits no playbook either is worked on directly.

## Playbooks

> The playbooks also come from pstack, unchanged, at the same pinned commit.

Each playbook is `~/.claude/pstack/skills/poteto-mode/playbooks/<title>.md`, with the title in kebab case. Read it in full and follow its steps, except where an override below says otherwise. Before the first playbook of a session, read `~/.claude/pstack/docs/harness/claude-code.md` once and map every Cursor name in the playbook with it, including its rule for a step Claude Code cannot do (a `Skipped in Claude Code:` line, then the next step). A path in a playbook is relative to the playbook's folder.

Investigation, Bug fix, Perf issue, Hillclimb, Runtime forensics, Trace forensics, Feature, Refactoring, Prototype, Visual parity, Authoring a skill, Eval, Babysit, Shipping, Session pickup, Pause safely, Worktree cleanup, Opening a PR.

### Overrides

- **Feature**, **Bug fix**, **Refactoring**, when carrying out an issue: after **no-comments**, run `/code-review` once, without `--fix`, and fix only the findings that matter to the person who uses the change; report the rest. Then commit and start the `verifier` subagent with only the issue, the base, and the branch: your account of the work would steer it.
- **Babysit**: use `check` mode only. CI failures, conflicts, and bot comments are left to the desktop app's Auto-fix or `/steward`, and human review comments to the user through address-review; report them, do not act on them. When `scripts/watch-pr/watch-pr --status-only` does not run (it needs a `bun install` in the pstack folder, which is a read-only nix store path), build the same report from `gh pr view` and `gh pr checks`.

## Do not

- Do not cite a principle whose body you have not read in this session.
- Do not follow a pstack instruction that conflicts with CLAUDE.md, such as opening a PR ready for review or proceeding without asking where CLAUDE.md says to ask.
- Do not load poteto-mode or other pstack skills as a whole; this file takes their place.
- Do not route to the Autonomous run, Autopilot-full, Autopilot-stack, or Multi-phase plan playbooks; write-issue takes the place of Multi-phase plan.
- Do not run Babysit's `drive` or `threads-only` mode, watch CI in a loop, or reply to a review thread.

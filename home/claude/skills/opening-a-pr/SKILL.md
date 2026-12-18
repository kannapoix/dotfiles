---
name: opening-a-pr
description: Write or update a pull request's description as a short briefing a reviewer reads before the code - why it exists, what it rests on, the files it changes, the steps a person runs, and what a person still has to verify - with optional parts chosen by rule. Use when opening a PR, from work-issue or by hand, and when asked to write or change a PR description ("PR の説明を書いて", "description を直して", "流れの図を足して", "全体像を消して").
argument-hint: "[PR number or URL, when the PR already exists]"
---

> Inspired by the opening-a-pr playbook in [cursor/plugins](https://github.com/cursor/plugins/blob/e1cc03121a0e71129a4fb730d7c5528a0a3e43c8/pstack/skills/poteto-mode/playbooks/opening-a-pr.md) (pstack): a description as a short briefing, with empty sections dropped. The text here is written anew.

A reviewer reads the description once, before the code, to learn why the change exists, what it rests on, where to start reading, and what is left for a person to check. Everything else is in the code, the commit messages, and the issue. Only the lead lines and 背景 are always there; every other section goes in only when its rule holds, so a lockfile bump gets those two and nothing more. Write it in the language of the issue; in Japanese, following the japanese-writing skill.

## Template

````markdown
<one or two lines: what this PR adds; when it is stacked, its base and what to do with the base after merge>
<`Closes #N`, or `Issue: #N` when the PR does not finish it>

## 背景
<why the change is needed, with links to the requirements, specs, ADRs, or design docs it rests on>

<optional parts>

## 変更点
<only when the change spans several commits, files, or steps; one heading per commit, in order>
コミットメッセージに詳細あり
### 1. <one-line summary>: [<short SHA>](https://github.com/<owner>/<repo>/pull/<N>/commits/<full SHA>)
<only what the commit message does not say, such as what stays the same or a generated file not to read>
- [<short SHA>](https://github.com/<owner>/<repo>/pull/<N>/commits/<full SHA>): <a commit added later: what it changes and what found the need>

## 手順
<only when a person runs something: the merge order, an apply, a check before merge>

## 動作確認
<only when a person has something to verify>
- [ ] <what a person still has to verify>

<details><summary>手順</summary>

<what the person runs or looks at, and what to expect>

</details>
````

動作確認 is the last section and lists only what is left to a person, with the steps folded under it only when the person has something to run. What you verified yourself is not listed: reviewers read the checks on the PR, and your own checks go in the session report, so the description keeps to what a person has to do. Drop a heading with nothing under it.

## Optional parts

Each goes after 背景, and only when its rule holds:

- **全体像**: the issue is split into several PRs, or this PR is stacked. A mermaid diagram of the PRs with this one highlighted, and a one-line legend for the colors.
- **流れの図**: the change spans several components along one call flow. A sequence diagram with this PR's part in a box.
- **設計の変更**: the change departs from the issue, a design doc, or the spec. Before, after, and why. Design is settled before the code, so this part is the exception.
- **方針**: an approach that looks like the first choice, such as the one the official documentation recommends or the usual way, was not taken. One `###` heading per decision, named for what was decided ("how X reaches Y"); under it the approach taken, then why. The approach not taken appears only inside that reason (「〜ではなく」「〜では…ため」), since a reviewer reads first what the change does. Not for every alternative a reviewer might think of, and not when a code comment already gives the reason.

The description stays within 40 lines, counting non-empty lines outside diagrams, code blocks, and tables, optional parts included. After writing it, report one line for the conditional sections and optional parts put in and one for those left out, each with its reason, so the user can add or remove one by name:

```
入れた: 全体像(PR を積んでいる)、変更点(3つのパッケージにまたがる)
入れなかった: 流れの図(1つのファイルで閉じている)、設計の変更(issue のとおり)、方針(なし)、手順(人が実行するものがない)
```

## Writing

- A term a reader would look up is linked once, at its first occurrence, to its official documentation. Open the page and confirm the term is on it before linking. Prefer the documentation to a link into source, and for a locked dependency, the page for the locked version where one exists.
- A value not yet measured is written as 「未計測。#N で計測して決める」, with no predicted number or table.
- Any code named (a file, definition, job, or test), and any claim about behavior that a reviewer's judgement rests on, links to its lines pinned to a commit SHA: the PR's head, or the base for the state before the change. A claim may show the command and its output line instead; with neither, cut it or mark it 「未確認」.
- Refer to another PR or issue only where the reader needs it to review or merge this one, as with a stack's base: GitHub expands it to its title, which breaks up the sentence.
- A decision made with the user during the session goes into the description when it is made, not at the end. So does the answer to a question the person asks about the change, when a reviewer would need it too: a question asked once is one the description should have answered.

## Steps a person runs

Steps such as an apply or a check on a live environment go under 手順 in the order they run, and the session report and any change to the issue keep that order. Each runs before merge unless it needs the merged state, such as making a job a required check, which waits until the job runs on the default branch; ask that of a step before placing it after merge. A script on another branch runs without merging it: take it out with `git show origin/<branch>:<path>`, or check that branch out in a worktree.

When PRs are checked together, which one waits follows from checking before merging, not from the order the code was written: put in place what the check needs (an apply, data), run the check on one branch with the other PR's files brought over, and merge both once it passes. Each PR's steps name the other PR and the branch each step runs on.

## Updating a description

The person edits the description on the web while you work, so every change goes through `gh-body-edit`, which replaces one part of the current body and nothing else:

```bash
gh-body-edit pr <N> --replace old.md new.md
```

The files hold the exact text and live in the scratchpad. Change only the part asked for, never the whole body from a draft, and nothing you were not asked to change: an instruction to squash, rebase, or push does not include permission to touch the description. Repinning links is not a change to the description: after a `git push-f`, a hook runs `gh-body-edit pr <N> --relink-commits`, which points the links to the PR's commits, and to lines of a file unchanged since, at the commits the PR has now. A link it cannot repin, to a file that changed, is reported and fixed with `--replace` on the person's yes.

## Do not

- Do not write out a worked example of a premise; link to where it is.
- Do not put the verifier's verdict, a reviewer that could not run, or other notes for the person who ran you in the description; they go in the session report.

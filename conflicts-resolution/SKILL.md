---
name: conflicts-resolution
description: Resolve git merge and rebase conflicts using semantic understanding
---

When invoked, resolve git merge/rebase conflicts in the current repository. Read conflicted files, gather context on each side's intent, classify each conflict, resolve, and verify. The goal is correct semantic resolution, not textual patching.

**Conflicts are information problems.** Each side of a conflict represents a developer's intent — a feature, a fix, a refactor. The merge marker is just a symptom; the real question is "what did each side mean to do, and how do those intents compose?" Sometimes they compose cleanly. Sometimes they're incompatible. When the right resolution is ambiguous — when you can't confidently determine both sides' intent or how they interact — ask the user rather than guessing.

For conflict type taxonomy and judgment call patterns, see [reference.md](reference.md).

## Initial questions

Before starting resolution, ask the user:

- **Staging workflow**: "Should I handle staging (`git add`) and `git rebase --continue` / `git merge --continue` automatically, or do you want to stage files yourself?"
  - **Fully automatic**: stage resolved files and run `rebase --continue`/`merge --continue` between steps without waiting for user
  - **I stage myself**: resolve conflicts only, let the user stage and continue in their editor

## Setup

### Tool detection

**Always** check for AST-aware tools on PATH first, regardless of how they were installed:

```bash
which mergiraf difft 2>/dev/null
```

- **Mergiraf**: AST-aware 3-way merge driver (33+ languages), non-interactive CLI — primary tool for auto-resolution
- **Difftastic**: AST-aware structural diff — shows what actually changed, ignoring formatting noise

Only if neither is found AND nix is available, install via `nix shell nixpkgs#mergiraf nixpkgs#difftastic --command bash`.

Don't block on missing tools. Git + Claude reasoning is sufficient for all conflict types.

### Git config

Configure git for better conflict information. Enhancements, not requirements — don't block on any of them.

```bash
git config merge.conflictStyle zdiff3      # shows base + ours + theirs
git config diff.algorithm histogram        # reduces spurious conflicts from moved code
git config rerere.enabled true             # records resolutions for replay
```

## Context gathering

Before looking at conflict details, understand what each side was trying to do:

1. **Identify the operation**: merge vs rebase, which branches, which direction
2. **Read commit messages** for both sides since divergence: `git log --oneline HEAD...MERGE_HEAD` (merge) or inspect the rebase todo
3. **Read PR/MR descriptions** via `gh pr view` (GitHub) or `glab mr view` (GitLab) if available
4. **Summarize each side's intent** — e.g. "left side added pagination to the API; right side refactored the query layer"

This context is critical. A conflict between two variable renames resolves very differently if both sides were renaming the same thing (take either) vs renaming for different reasons (ask user).

## Resolution strategies — by priority

Use the simplest strategy that fits. Do not reach for manual editing when a git command suffices.

### 1. `git checkout --ours` / `git checkout --theirs`
**When**: one side entirely supersedes the other. No combining needed.
This is the fastest and least error-prone approach. Use it whenever the analysis shows one side's version is strictly better or more complete.

### 2. Mergiraf AST-aware merge
**When**: both sides have meaningful changes that need combining, and mergiraf is available.

```bash
git show :1:<file> > /tmp/base
git show :2:<file> > /tmp/ours
git show :3:<file> > /tmp/theirs
mergiraf merge /tmp/base /tmp/ours /tmp/theirs -s <language>
```

If mergiraf resolves cleanly, accept and move on.

### 3. Difftastic structural diff + manual reasoning
**When**: mergiraf didn't fully resolve, or isn't available. Use difftastic to understand what each side actually changed:

```bash
difft /tmp/base /tmp/ours    # what "ours" changed
difft /tmp/base /tmp/theirs  # what "theirs" changed
```

Then apply three-way semantic reasoning per hunk.

### 4. Manual edit
**When**: the conflict requires combining changes in a way no tool can automate. Read base/ours/theirs, classify the conflict (see [reference.md](reference.md)), and edit the file directly.

## Superseded branch pattern (rebase fast path)

For rebases, **analyze the full commit list being replayed against HEAD before resolving individual files**. If the commits are an older version of work HEAD already contains, the resolution strategy applies uniformly to all steps.

**Detection**: after analyzing the first 1-2 conflicts, if all conflicts show that HEAD already contains a more complete version of the rebased commits' changes, declare this pattern.

**Resolution**: use `git checkout --ours` for all remaining conflicts across all rebase steps. Don't re-analyze each round — the same logic applies. State the finding once and apply it systematically.

**In fully automatic mode**: run `git checkout --ours <files> && git add <files> && git rebase --continue` in a loop until the rebase completes or a genuinely new conflict appears.

## File categories

Different file types require different strategies. Identify the category before resolving.

### Source code
Semantic reasoning, AST tools, three-way analysis. This is where the full conflict taxonomy applies (see [reference.md](reference.md)).

### Generated files (lock files, schemas, snapshots)
Don't line-merge these. Accept one side, then regenerate:
- Lock files (`package-lock.json`, `yarn.lock`, `Cargo.lock`, `poetry.lock`): accept either side, re-run the package manager
- Snapshots: accept the side with the newer feature, re-run snapshot tests
- Generated schemas: accept either side, re-run the generator

### Configuration files (YAML, JSON, TOML)
Mergeable by key. Check for duplicate keys, conflicting values (ask user), and structural validity.

### Documentation and prose
Prefer the more recent or more complete version. If both sides edited different sections, combine them. Ask user if unclear.

## Rebase-specific handling

Rebase conflicts are sequential — earlier resolutions propagate to later commits:

- **Batch diagnosis**: analyze all commits being replayed upfront. If they represent an older version of the same work HEAD already has, apply `checkout --ours` uniformly instead of analyzing each step individually.
- **Maintain a resolution log**: if commit N renamed `foo` to `bar`, commit N+2's conflicts should use `bar`
- **Skip duplicate changes**: if commit N already incorporated a change, and commit N+2 conflicts on the same region, the conflict may be a no-op
- **Re-resolve forward**: when a resolution in commit N changes the expected base for commit N+1, account for that shift

## Verification

After resolving all conflicts in a file:

1. **No remaining conflict markers**: grep for `<<<<<<<`, `=======`, `>>>>>>>` — zero matches required
2. **Syntax check**: parse the file (language-specific — `python -c "compile(open(f).read(), f, 'exec')"`, `node --check`, etc.)
3. **Type checker**: run the project's type checker if available
4. **Linter and formatter**: run the project's linter/formatter to catch style drift from the merge
5. **Tests**: at minimum, run tests related to modified files. Ideally run the full suite.

When you're unsure whether a resolution preserves both sides' intent, **ask the user**. A wrong merge that passes CI is worse than pausing to confirm — it silently loses someone's work.

# Conflict Resolution Reference

## Conflict types

Classify each conflict hunk before resolving it.

### 1. Orthogonal
Both sides changed the same region for independent reasons.
- Example: left added a null check, right changed the return value
- Resolution: combine both changes

### 2. Compatible additions
Both sides added new content at the same location.
- Example: both added new imports, both added new test cases
- Resolution: keep both, order sensibly (alphabetical for imports, logical for tests)

### 3. Mutually exclusive
Incompatible changes to the same thing.
- Example: left renamed `foo` to `bar`, right renamed `foo` to `baz`
- Resolution: ask user if intent isn't clear from context

### 4. Delete vs modify
One side deleted code the other side modified.
- Example: left deleted a function, right added a parameter to it
- Resolution: understand why the deletion happened (was it a refactor? was the code moved?). Check if the modified version exists elsewhere. Ask user if unclear.

### 5. Surrounding context shift
Conflict caused by context movement, not actual content conflict.
- Example: both sides added different things nearby, git couldn't match the context
- Resolution: apply each change to its correct location in the updated context

### 6. Superseded
One side is a strictly older version of the other side's changes.
- Example: rebasing old refactoring commits onto a branch that already has the completed refactor
- Resolution: take the more complete side entirely via `git checkout --ours` or `--theirs`

## Judgment calls

Not every conflict needs deep analysis. Common patterns:

- **Import conflicts**: almost always orthogonal — combine, deduplicate, sort per project convention
- **Adjacent-line conflicts**: usually compatible additions — combine both
- **Whitespace/formatting conflicts**: accept either side, re-run the project's formatter
- **Version bumps**: take the higher version
- **Test files**: keep both sides' tests — more coverage is better
- **Migration files**: keep both but they may need renumbering — ask user about ordering
- **Changelog entries**: keep both, order chronologically
- **Baked-in conflict markers**: if a commit was recorded with unresolved conflict markers already in it, the conflict markers are data, not structure — resolve by taking the correct clean version

---
name: code-readability
description: Improve the readability of a code structure
---

When invoked, analyze the provided code for readability issues and propose refactored code. Read the target file(s) first, identify problems from the list below, then output the improved code with explanations for each change. The refactoring must be strictly semantic-preserving — do not change behavior, only restructure. The scope is file-level: file names can be flagged, but file architecture and cross-file organization are out of scope.

All principles below are conditioned by the idiomatic conventions and best practices of the target language. When a language has an established way of doing something (e.g. list comprehensions in Python, pattern matching in Rust, guard clauses in Elixir), prefer that idiomatic form even if it diverges from the general guidance here.

## Common readability problems

1. **Scattered concerns, overly long functions, and mixed abstraction levels**: in a block where instructions are commutative (i.e. their order doesn't affect behavior), instructions solving a related problem should be grouped together. Functions or blocks that grow too long should be split — excessive length is usually a sign of multiple concerns interleaved. Each function should operate at a single level of abstraction: don't mix high-level orchestration with low-level detail in the same body.
2. **Overly complex, non-linear branching or wrong branching construct**: deeply nested conditionals, convoluted control flow, or use of a branching construct that doesn't fit the situation. Choose the right construct:
   - **Ternary** (`x ? a : b` / `a if cond else b`): for simple value selection — one condition, two short expressions, no side effects. Never nest ternaries.
   - **If/else if/else**: when branches contain statements or side effects, when conditions are heterogeneous (testing different things), or when there are only 2–3 branches.
   - **Switch/match**: when branching on a single value against multiple discrete cases. Especially valuable in typed languages for exhaustiveness checking. Prefer over long if/else if chains testing the same variable. For types constructed through direct or indirect structural induction (ASTs, tree structures, recursive data types), introducing a `kind` discriminant field and switching on it is often cleaner than checking structural properties.
   - A long switch/match or if/else if chain on a type or category may indicate that polymorphism or a lookup table would be cleaner.
3. **Complex unnamed conditions**: e.g. `if (!selection?.anchorNode || (forceWholeBody && !!childNodes.length))`.
4. **Ambiguous or vague names**: e.g. `doThing`, `data`, `tmp`, `val`.
5. **Structural naming where functional naming fits better**: often (but not always) functional naming (the why, the intention) should be preferred, e.g. `ensureExerciseIsComplete` over structural naming (the what/how) e.g. `addAllTags`.
6. **Magic values**: unexplained literal numbers or strings, e.g. `if (retries > 3)`.
7. **Dead or unreachable code**: leftover branches, unused variables, unreachable returns, commented-out code.
8. **Useless comments**: the code should be self-documenting. Comments should only be used when they bring real value (explaining *why*, not *what*). Stale, redundant, or obvious comments are noise. When comments are warranted, prefer the idiomatic form for the language (JSDoc for JavaScript/TypeScript, docstrings for Python, `///` for Rust, Javadoc for Java, etc.).
9. **Import clarity**: some imports are clearer when qualified by module, e.g. in Python `import typing` then `typing.TYPE_CHECKING` rather than `from typing import TYPE_CHECKING`. This applies when the package name is short (or can be aliased), there are several imports from it, and the origin should be obvious in context. Analyze case-by-case.
10. **Complex unnamed types** (typed languages): complex inline types should be given a meaningful name via a type alias, just like complex conditions. e.g. `Map<string, Array<{id: number, name: string}>>` should become `type UserDirectoryByRole = ...`.
11. **Redundant type annotations** (typed languages): in languages with good inference (TypeScript, Kotlin, Rust), don't annotate what the compiler already knows — `const count: number = 5` is noise. However, always annotate function signatures and public APIs where the type serves as documentation.
12. **Boolean and parameter blindness**: calls like `createUser("admin", true, false, 3)` where the meaning of positional arguments is opaque. Use named arguments, option objects, or builder patterns to make intent explicit.
13. **Negative and double-negative conditions**: `if (!isNotReady)` or `if (!disabled)` where a positive name would be clearer. Prefer `isReady` over `!isNotReady`, `enabled` over `!disabled`.
14. **Bottom-up file ordering**: in languages where declaration order doesn't matter (or can be rearranged), the file should be structured top-down — the most important, most-read, or highest-level definitions first, and local utilities and helpers last. A reader opening the file should encounter the public API and main logic before internal details.

## Solutions

- **For 1 and 3**: extract new functions or introduce local variables with descriptive names. For mixed abstraction levels, extract the low-level detail into helper functions so the parent reads as a high-level summary.

  Before:
  ```js
  if (!selection?.anchorNode || (forceWholeBody && !!childNodes.length)) {
  ```
  After:
  ```js
  const hasNoAnchor = !selection?.anchorNode;
  const shouldReplaceAllChildren = forceWholeBody && childNodes.length > 0;
  if (hasNoAnchor || shouldReplaceAllChildren) {
  ```

- **For 1 and 2**: linearize code paths — use early returns, extract helpers, simplify conditions.

  Before:
  ```python
  def process(item):
      if item is not None:
          if item.is_valid():
              if item.category == "A":
                  return handle_a(item)
              else:
                  return handle_other(item)
          else:
              raise ValueError("invalid")
      else:
          raise ValueError("missing")
  ```
  After:
  ```python
  def process(item):
      if item is None:
          raise ValueError("missing")
      if not item.is_valid():
          raise ValueError("invalid")
      if item.category == "A":
          return handle_a(item)
      return handle_other(item)
  ```

- **For 4 and 5**: lean on the "too long" side rather than "too short". Names should be understandable, easily grep-able, conflict-free, and precise. Standard prefixes are welcomed:
  - `is` for essential properties, `has` for incidental ones.
  - `do` for actions, `get`/`set` (when strictly necessary) for accessors.
  - `typeAToTypeB` for morphisms when intentional naming doesn't apply.
  - `byY` for dict-like access.

- **For 6**: extract magic values into named constants.

  Before:
  ```js
  if (retries > 3) { setTimeout(fn, 5000); }
  ```
  After:
  ```js
  const MAX_RETRIES = 3;
  const RETRY_DELAY_MS = 5000;
  if (retries > MAX_RETRIES) { setTimeout(fn, RETRY_DELAY_MS); }
  ```

- **For 7**: delete dead code. Don't comment it out, don't keep it behind a flag — remove it.
- **For 8**: delete useless comments. Replace with better naming or structure if the comment was compensating for unclear code.
- **For 9**: adjust imports for clarity; this is a case-by-case judgment.
- **For 12**: replace positional booleans/magic arguments with named arguments, option objects, or enums. e.g. `createUser({ role: "admin", notify: true, retries: 3 })`.
- **For 13**: flip negative names to positive ones. Rename `disabled` to `enabled`, `isNotReady` to `isReady`, and adjust call sites accordingly.

## Workflow

For each prioritization phase below, work **recursively from global to local**: start at file level, then drill into functions, then into blocks within functions.

Within each phase:
1. **List** all issues of that category across the file.
2. **Think systemically** — look for patterns and root causes rather than fixing symptoms one by one. Several scattered issues may share a single structural fix (e.g. extracting a helper resolves both a long function and a complex condition).
3. **Proceed** with the changes, explaining each one.

## Prioritization

Apply changes in this order — each pass stabilizes the structure for the next:

1. **Linearize and extract** (problems 1, 2, 3, 12, 14): flatten nesting, early returns, split long functions, group concerns, separate abstraction levels, reorder definitions top-down, replace blind positional arguments with named ones or option objects (this changes signatures so it must happen early).
2. **Name well** (problems 4, 5, 10, 13): rename variables, functions, parameters, and types. Flip negative names to positive ones. Easier to do once the structure is settled.
3. **Clean up** (problems 6, 7, 8, 9, 11): remove dead code, extract magic values, strip useless comments, adjust imports, remove redundant type annotations.

After each phase, when the project setup supports it, run the type checker, linter, and formatter to catch regressions before moving on.

After extraction and renaming, revisit early-return `if` blocks: when the condition and return expression are both short, consider inlining them on a single line — `if (condition) return value;`. Decide case-by-case based on the total line length, and whether the block is likely to stay a single statement (usually the case for guard clauses) or might grow in the future.

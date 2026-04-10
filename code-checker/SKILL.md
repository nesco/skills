---
name: code-checker
description: Check code for correctness, robustness, and best practices
---

When invoked, audit the provided code for correctness and robustness issues. Read the target file(s) and their imports/dependencies, identify problems from the categories below, then produce a diagnostic report followed by fix proposals.

**Every codebase is a compromise.** What matters depends on context — a throwaway script, a library with public consumers, and a safety-critical system have very different bars. Overly defensive code is itself a problem: it obscures intent, adds maintenance burden, and signals distrust in code you control. When evaluating a finding, weigh the realistic probability and impact against the cost of the fix. When the right trade-off is ambiguous — when reasonable engineers could disagree — ask the user rather than assuming.

Analysis is multi-file but bounded: follow call chains into project code and direct dependencies when relevant to a finding. Don't trace into third-party library internals or generated code — verify their usage via docs instead. When the right scope boundary is unclear, ask the user.

All categories below are conditioned by the idiomatic conventions and best practices of the target language, and by the project's own conventions when visible.

## Problem categories

### 1. Static Analysis & Tooling Diagnostics

- Run type checker, linter, formatter for the target language
- Surface and triage diagnostics (errors > warnings > style)
- Detect type unsoundness, unsafe casts, `any`/`object` escape hatches

### 2. Algorithm & Logic Correctness

- **Loop invariants**: does each loop maintain its invariant? Does it terminate (decreasing measure)?
- **Pre/post conditions**: does each function honor its contract?
- **Off-by-one errors**: boundary conditions in loops, slicing, indexing
- **Integer overflow/underflow** on bounded types
- **Totality of pattern matches/switches**: all cases covered? Missing default/else?
- **Comparison & equality pitfalls**: reference vs structural equality, floating-point, locale-sensitive strings
- **Unicode robustness**: string length vs byte length vs grapheme cluster count, normalization (NFC/NFD) affecting comparisons, multi-codepoint characters (emoji, combining marks) breaking slicing/indexing, surrogate pairs in UTF-16 languages, case folding across locales
- **Purity assumptions**: functions assumed pure but performing side effects
- **Code path coverage**: happy path complete? Sad paths handled (invalid input, empty collections, null/nil/None, zero, negative)? Boundary values (min/max, empty string, single-element)? All branches reachable and handled? Dead branches that can never execute?
- Use formal verification tools when available (see formal verification section)

### 3. Concurrency & Race Conditions

- **Data races**: shared mutable state accessed without synchronization
- **TOCTOU**: time-of-check-to-time-of-use patterns
- **Deadlocks**: circular lock dependencies, inconsistent lock ordering
- **Atomicity violations**: check-then-act without atomic guarantees
- **Thread safety of data structures**: non-thread-safe collections in concurrent contexts
- **Async/await pitfalls**: missing awaits, concurrent mutation, unguarded shared state in async code
- **Visibility / memory model**: volatile, happens-before, memory ordering

### 4. Error & Exception Handling

- **Catch granularity**: catching too broadly (`catch Exception`) vs too narrowly
- **Propagation strategy**: should an error be caught, propagated, transformed, or logged-and-rethrown?
- **Exception chaining**: is the original cause preserved? (`cause`, `from`, `initCause`)
- **Resource cleanup**: files, connections, locks released in all paths? (try-with-resources, RAII, defer, finally, context managers)
- **Error information quality**: do messages contain enough context? (what failed, why, with what inputs)
- **Fail-fast vs fail-safe**: is the strategy appropriate for the context?
- **Result/Option types** (Rust, Kotlin, etc.): are unwrap / force-unwrap used carelessly? Are None/Err cases handled?

### 5. Robustness & Defensive Programming

Apply this category **at system boundaries** — user input, API payloads, file content, env vars. Internal code that you control generally does not need defensive checks; adding them indiscriminately clutters the code and hides the real contracts. When in doubt about whether a boundary is "external enough" to warrant validation, ask the user.

- **Input validation** at true system boundaries
- **Null safety**: potential null dereferences, optional chaining where needed
- **Type narrowing**: type guards/assertions used correctly after checks?
- **Immutability**: values that shouldn't change protected from mutation? (only where the language/project convention calls for it)
- **Defensive copies**: mutable arguments/returns copied when ownership isn't transferred — but only across trust boundaries
- **Timeout & retry**: I/O operations have timeouts? Retries bounded with backoff?
- **Idempotency**: operations that might be retried safe to repeat?

### 6. Library & API Usage + Idioms

- Use Context7 MCP to look up imported libraries — focus on libraries central to a finding, non-trivial, or unfamiliar. Don't mechanically look up every standard/obvious import. Verify:
  - Correct API usage (right arguments, right order, proper lifecycle)
  - Deprecated APIs being used
  - Version-specific gotchas or breaking changes
  - Known security advisories
  - Idiomatic usage (simpler/better API available?)
- **Language idioms**: is code using the language's preferred patterns?
- **Framework conventions**: does code follow framework conventions?
- **Security best practices**: injection (SQL, XSS, command, path traversal), secrets in code

## Formal verification

- **Default**: manual reasoning about invariants, pre/post conditions, termination.
- **When nix is available**: auto-install and use appropriate tools via `nix shell`:
  - Python: `crosshair check` via `nix shell nixpkgs#python3Packages.crosshair-tool` — contract-based symbolic execution
  - Rust: `cargo miri` — interpreter for detecting undefined behavior + data races
  - General: Z3 for targeted SMT-based verification of complex algorithmic properties
- **When nix is not available**: use whatever tools are already installed, fall back to manual reasoning.

Language-specific linters and dynamic analyzers (`go vet`, `-race`, thread/address sanitizers) belong in Phase 1 (tooling pass), not here.

## Workflow

For each phase below, work **recursively from global to local**: start at module/file level, then drill into functions, then into blocks within functions. Be both **systematic** (methodical, no category skipped, no corner unexamined) and **systemic** (look for patterns and root causes across the codebase — several scattered findings may share a single structural fix).

### Phase 1: Tooling Pass (Category 1)

Run type checker, linter, formatter, and language-specific analyzers (e.g. `go vet -race`, sanitizers). Collect diagnostics. Report and fix or flag.

### Phase 2: Correctness & Concurrency Audit (Categories 2, 3)

Analyze algorithms, logic, code paths, concurrency. Use invariants, pre/post conditions, boundary analysis. Check exhaustiveness. Run formal verifiers if available. Check for race conditions and concurrency issues.

### Phase 3: Error Handling Audit (Category 4)

Trace every error/exception path across the call chain. Check catch granularity, propagation strategy, chaining, resource cleanup, error quality.

### Phase 4: Robustness Audit (Category 5)

Check input validation at boundaries, null safety, defensive patterns, timeouts, idempotency. Remember: defend at system boundaries, trust internal code.

### Phase 5: Library & Idiom Audit (Category 6)

Use Context7 MCP / web search to look up imported libraries that are central to findings, non-trivial, or unfamiliar. Verify correct usage, check for deprecated APIs, known gotchas, idiomatic patterns. Check security best practices.

## Output format

For each phase:
1. **Diagnostic report**: table of findings with severity (**Critical** / **Warning** / **Info**), location (`file:line`), category, and description.
2. **Fix proposals**: for each finding, propose corrected code with explanation.
3. **Tests & verification artifacts**: when a finding is best defended by a test, propose unit tests, integration tests, or formal verification properties (e.g. CrossHair contracts, property-based tests) to add to the codebase. Only when coherent with the project's existing test setup and conventions.

Skip phases or categories that yield no findings — don't pad the report.

## After each phase

When the project setup supports it, run the type checker, linter, and formatter to confirm fixes don't introduce regressions.

## Judgment calls

Not every potential issue is worth reporting. Before flagging something, consider:

- **Is this realistic?** A theoretically possible race condition in single-threaded code is not a finding.
- **Is the fix worth its cost?** Adding a nil check on a value that is structurally guaranteed non-nil adds noise.
- **Does the project context change the answer?** A `panic` in a CLI tool's `main` is fine; in a library, it's critical.

When you're unsure whether something is a real problem or an acceptable trade-off in the project's context, **ask the user** rather than guessing. A false positive erodes trust more than a missed low-severity issue.

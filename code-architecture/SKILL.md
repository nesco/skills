---
name: code-architecture
description: Audit and improve the structural organization of a codebase
---

When invoked, analyze the provided codebase (or specified subset) for architectural issues at the multi-file and module level. Map dependencies, identify structural problems, and propose refactoring with explanations. Scope is module boundaries, dependency direction, layering, cohesion, coupling, and public surface area. When the right decomposition is ambiguous or involves significant trade-offs, ask the user.

Analysis covers project code and its internal module boundaries. Don't map dependencies into third-party libraries (`node_modules`, vendored code, generated files) — treat them as opaque leaves in the dependency graph. When the right scope boundary is unclear, ask the user.

All categories below are conditioned by the module system, conventions, and idioms of the target language (Go packages, Rust crates, JS/TS modules, Python packages, etc.) and by the project's own conventions when visible. What counts as a "module" varies by language.

**Architecture is about managing change.** Good architecture means changes are local — modifying one feature doesn't ripple across unrelated modules. But over-engineering is its own architecture problem: premature abstraction, unnecessary layers, speculative generality. The goal is the *minimum* structure that keeps change local and intent clear. Context matters — a 500-line script doesn't need hexagonal architecture, and a monorepo serving 50 teams doesn't work without clear module boundaries. When evaluating a finding, weigh the realistic cost of the current structure against the cost of the proposed change. When reasonable engineers could disagree, ask the user.

## Analysis categories

### 1. Dependency Graph & Direction

- Map import/require/use relationships across the codebase
- Detect circular dependencies (direct and transitive)
- Identify layering violations: lower layers importing upper layers (e.g. data layer importing UI, utility importing business logic)
- Check dependency direction: dependencies should point from volatile (features, UI) toward stable (domain, utilities)
- Flag god modules that everything depends on

### 2. Module Cohesion & Coupling

- Does each module have one reason to change? (single responsibility at module level)
- Are things that change together located together?
- Shotgun surgery: does a single feature change require touching many modules?
- Feature envy: does a module spend most of its time using another module's data?
- Inappropriate intimacy: modules reaching into each other's internals

### 3. Public API Surface

- What's exported/exposed vs what should be internal?
- Are internal implementation details leaking through the public interface?
- Is the API minimal? (expose only what consumers need)
- Are there barrel files / index files re-exporting too much?
- Consistency: similar modules should expose similar shapes

### 4. Abstraction & Layering

- Dependency inversion: do high-level modules depend on low-level ones directly, or through abstractions?
- Are abstraction layers earning their keep, or are they pass-through ceremony?
- Leaky abstractions: does a consumer need to know implementation details to use an API correctly?
- Missing abstractions: repeated patterns across modules that should be unified
- Speculative generality: abstractions built for hypothetical future needs with only one current consumer

### 5. Cross-Cutting Concerns

- Logging, auth, error handling, metrics, caching — scattered or centralized?
- Are these handled via consistent patterns (middleware, decorators, aspects) or ad-hoc in every call site?
- Configuration management: how is config accessed? Scattered env reads vs centralized config?

### 6. Folder Structure & Organization

- Does the folder tree reflect the logical architecture?
- Feature-based vs layer-based vs hybrid organization — is the choice consistent?
- Are related files co-located or scattered?
- Naming conventions for directories: consistent and discoverable?
- Dead modules / orphan files that nothing imports

### 7. Shared & Global State

- Map mutable state shared across modules (singletons, global variables, module-level state)
- Identify implicit coupling through shared state
- Are there hidden communication channels (global event buses, shared caches) that create invisible dependencies?

## Tooling

- **When nix is available**: install tools via `nix shell`:
  - `nix shell nixpkgs#nodePackages.madge` — dependency graphs for JS/TS, circular dependency detection
  - `nix shell nixpkgs#nodePackages.dependency-cruiser` — dependency validation and visualization for JS/TS
  - `nix shell nixpkgs#graphviz` — render dependency graphs via `dot`
- **Language-specific tools** (use when already installed or installable):
  - Go: `go mod graph`
  - Rust: `cargo tree`
  - Python: `pipdeptree`
  - Elixir: `mix xref graph`
- **When nix is not available**: check PATH for tools, fall back to manual import tracing.
- Don't block on missing tools — manual `grep`/`glob` for import statements works. Tooling is an enhancement, not a prerequisite.

## Workflow

### Phase 1: Map (Categories 1, 6, 7)

Build the dependency graph. Trace imports across the codebase using tooling if available, otherwise read files and trace manually. Map folder structure. Identify shared/global state. Output: a mental model of the architecture — modules, their dependencies, and their organization.

### Phase 2: Evaluate (Categories 2, 3, 4, 5)

With the map in hand, evaluate cohesion, coupling, API surfaces, abstraction fitness, and cross-cutting concerns. Work recursively from the highest-level module boundaries down to individual modules. Look for patterns — several scattered findings may share a single structural root cause.

### Phase 3: Propose

For each finding, propose a concrete refactoring with:
- What to move, split, merge, or extract
- The dependency direction after the change
- Migration path (can it be done incrementally?)
- What breaks and how to fix it

## Output format

1. **Architecture map**: high-level description of the module graph and layers.
2. **Findings table**: severity (**Critical** / **Warning** / **Info**), location (`file:line` or module path), category, and description.
3. **Refactoring proposals**: for each finding, concrete steps with before/after module structure.

Skip categories that yield no findings — don't pad the report.

## After each phase

When the project setup supports it, run the type checker, linter, and build to confirm refactoring proposals don't introduce regressions.

## Judgment calls

Not every structural concern is worth fixing. Before flagging something, consider:

- **A cycle between two tightly-related modules may be acceptable** — ask the user before proposing a split.
- **Small projects don't need formal layering** — don't recommend hexagonal architecture for a CLI tool.
- **Some coupling is natural**: a feature module importing the shared domain model is not a violation.
- **Re-exports / barrel files**: useful for clean public APIs, harmful when they re-export everything.
- **When recommending splitting a module**, consider whether the split creates more complexity than it solves.
- **When unsure whether a structural choice is intentional or accidental**, ask the user.

A false positive erodes trust more than a missed low-severity issue.

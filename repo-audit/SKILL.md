---
name: repo-audit
description: Use when exploring, auditing, or picking up a new codebase — examines repo structure and git history to extract non-obvious insights before reading code
---

Audit the current repo in three phases — landscape scan, baseline git data, then targeted investigation. Output tables first, then a blunt verdict.

**Philosophy.** Read git history the way Fat Tony reads a room. Commit count is the map, diffs are the territory — run both, flag divergences. But first, know what you're measuring. Phase 0 maps the landscape. Phase 1 collects baseline. Phase 2 follows the threads. The verdict is blunt, no hedging.

**Tooling:** All commands live in [audit.nu](audit.nu). Run via `nu audit.nu <subcommand>`. If `nu` is not on PATH: `nix shell nixpkgs#nushell --command nu audit.nu <subcommand>`. The script handles tool detection and nix fallbacks internally.

Start with `nu audit.nu tools` to see what's available.

## Phase 0: The Landscape

`nu audit.nu landscape`

Run before any git history analysis. Answers: "What is this repo actually made of?"

| Check | Tool (preferred → fallback) | Key question |
|---|---|---|
| **0a. Language breakdown** | `scc` → `tokei` → `cloc` | What % is code vs generated/config/data? |
| **0b. Repo structure health** | `git-sizer` → git object queries | Oversized blobs? Deep trees? Should this use LFS? |
| **0c. Large file / binary detection** | `dust` + git queries | What's inflating the repo? |
| **0d. Quick summary** | `onefetch` (optional) | Overview table: languages, license, contributors |
| **0e. Secrets scan** | `gitleaks` (optional) | Any leaked credentials in history? |
| **0f. Tooling infrastructure** | `git` queries + `glob` | Package managers? Dev-env tools? CI/CD? Who set it up? |

**Phase 0 → Phase 1 calibration:**
- If `git-sizer` flags large blobs → velocity/churn numbers include non-code; caveat all metrics
- If language breakdown shows >30% generated/data files → filter queries to source dirs only
- If large binaries not in LFS → flag as architectural hygiene issue in verdict
- If multiple package managers detected → lockfile churn in Phase 1 is tooling inconsistency, not code velocity
- If no CI detected → crisis clustering is worse than it looks (no automated gates)
- If tooling config files appear in churn hotspots → call out separately (infra churn ≠ code churn)
- If infra bus factor = 1 and that person is gone → amplifies knowledge island findings

## Phase 1: The Baseline

`nu audit.nu baseline` (default: 1 year window)

Run all eight. Output each as a table.

1. **Churn Hotspots** — files that change most
2. **Who Built This** — commit count vs diff size; flag divergence. If Phase 0 flagged large binary imports, exclude binary extensions from lines-changed.
3. **Who's Still Here** — #2 windowed to 6 months. Authors in #2 but absent here = knowledge risk.
4. **Author Levels** — street-smart technical level estimate per author. Four signals:
   - *Commit hygiene* — atomic and focused vs messy sprawl
   - *Code survival* — how much of their code is still in HEAD (git blame sampling)
   - *Self-sufficiency* — do they fix their own bugs or does someone else
   - *Complexity appetite* — do they work in hard files or easy ones
   Outputs: Senior / Mid / Junior / Uncertain + role label (Architect, Core Builder, Specialist, Firefighter, Drive-by, Bot)
5. **Commit Message Style** — repo-wide and per-author commit convention analysis:
   - *Convention detection* — Conventional Commits, Gitmoji, or freeform
   - *Grammar signals* — casing (uppercase/lowercase/mixed), mood (imperative vs past tense)
   - *Length analysis* — average length, too-short (<10), too-long (>72)
   - Per-author breakdown showing who follows what style
6. **Trouble Hotspots** — multi-signal detection replacing message-based bug/crisis greps. Five structural signals scored and ranked per file:
   - *Thrashing* (3x) — same file changed repeatedly within 7-day windows
   - *Micro-commits* (2x) — commits touching ≤2 files, <10 lines (likely hotfixes)
   - *Churn ratio* (1x) — high rewrite ratio = code being replaced, not added
   - *Crisis clustering* (5x) — 3+ commits within 24h on same file, bonus for multiple authors
   - *Keywords* (1x) — expanded message grep (fix, bug, revert, try, wip, oops, hack, temp...)
7. **Velocity** — commits per month. If a spike coincides with large binary additions (Phase 0), annotate as "bulk import, not development velocity."
8. **Risk Crosswalk** — join churn + trouble. Files on both lists = highest risk. Start reading there.

## Phase 2: The Investigation

Based on Phase 0+1 results, pick **2-4** investigations. Do NOT run all. Each: `nu audit.nu investigate <name> [args]`

See [investigations.md](investigations.md) for triggers, interpretation, and Fat Tony quotes.

```
Signal                           → Investigation
─────────────────────────────────────────────────────────
Top churn = top trouble file      → fix-chains <file>
Author >60% + vanished           → knowledge-islands <dir>
Commit count ≠ diff size         → commit-culture
High churn files                  → temporal-coupling
Trouble hotspot area              → test-cochange <src> <test>
Velocity declining                → time-shift
Many crisis clusters              → commit-size
Old file in churn list            → sleeping-dragons <file>
git-sizer flags large blobs       → binary-archaeology
High complexity in hot files      → complexity <dir>
Secrets found by gitleaks         → (immediate action — not an investigation)
Dependency files in churn         → dep-health
Large generated/data dirs         → generated-ratio
Author left + replacement arrived → author-dynamics [since]
High fan-in + low recent churn    → frozen-deps [months]
Inconsistent/fragmented tooling    → tooling-archaeology
Infra bus factor = 1 + person gone → tooling-archaeology
Abandoned CI/tooling configs       → tooling-archaeology
Tooling config in churn hotspots   → tooling-archaeology
```

## Output Format

```
## Phase 0: The Landscape
[Language breakdown, repo health, large files, secrets. Calibration notes for Phase 1.]

## Phase 1: The Numbers
[Table per baseline. Flag map/territory divergences inline. Caveat metrics if Phase 0 flagged non-code bulk.]

## Phase 2: Following the Threads
[Per investigation: trigger → finding → table]

## The Verdict
[3-5 blunt observations. No hedging.]
```

Tone: blunt, no hedging. "Nobody owns this file — they just keep taping it together." "Your module boundaries are a fiction."

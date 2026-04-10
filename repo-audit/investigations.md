# Investigations Reference

Triggers, interpretation, and Fat Tony quotes for each investigation. Commands live in [audit.nu](audit.nu).

---

# Phase 0: The Landscape

`nu audit.nu landscape` — runs all six checks below.

### 0a. Language Breakdown
`scc` → `tokei` → `cloc`. What % is actual source code vs generated files, config, data, vendored deps? Languages you didn't expect?

**Fat Tony:** "If 40% of your repo is JSON and 30% is YAML, you don't have a codebase — you have a config management problem that someone wrote some code around."

### 0b. Repo Structure Health
`git-sizer` → git object queries. Items flagged at concern levels (`*`, `**`, `***`). Large blobs = binaries in history. Deep/wide trees = structural issues.

**Fat Tony:** "git-sizer tells you what git is struggling to carry. If your biggest blob is 200MB, every `git clone` downloads that — even if you deleted the file years ago. The repo remembers everything."

### 0c. Large File / Binary Detection
`dust` + git queries. Large binaries tracked in git but not in LFS. Directories disproportionately large vs their code content.

**Fat Tony:** "If your git history is 2GB and your code is 50MB, someone committed the training data. Every clone pays for that mistake forever."

### 0d. Quick Summary
`onefetch` (optional). Quick overview — languages, license, LOC, contributors, last change, repo size.

### 0e. Secrets Scan
`gitleaks` (optional). Any findings are critical — API keys, tokens, passwords, private keys in history.

**Fat Tony:** "A leaked API key in git history isn't a finding — it's a fire alarm. Everything else in this audit is academic until you know whether someone's credentials are sitting in a public commit."

### 0f. Tooling Infrastructure
`landscape-tooling`. What package managers, dev-env tools, git config, CI/CD, and deployment systems exist? Who set them up, when, and are they still maintained?

**Fat Tony:** "You've got three package managers, two CI systems, and a Dockerfile that references a base image from 2021. That's not infrastructure — that's a geological record. Each layer was someone's bright idea, and nobody cleaned up the last one."

---

# Phase 2: Investigations

Each: `nu audit.nu investigate <name> [args]`

## 1. Fix-the-Fix Chains
`investigate fix-chains <file>`

**Trigger:** A file appears in both churn (#1) and bug clusters (#4).

**Look for:** Same function/region appearing in multiple fix commits. Timestamps clustered within days.

**Fat Tony:** If the same 20 lines got patched 5 times, nobody understands them. The fix isn't wrong — the abstraction is wrong. This code needs a rewrite, not another patch.

## 2. Knowledge Islands
`investigate knowledge-islands <directory>`

**Trigger:** An author wrote >60% of commits in a module and is absent from last 6 months.

**Look for:** Functions or files where one author wrote 70%+ and hasn't committed in months. Cross-reference with churn — if it's also high-churn, the knowledge island is actively dangerous.

**Fat Tony:** Nobody who understands this code is still here. Everyone touching it is guessing. The next bug here will take 3x longer to fix than it should.

## 3. Commit Culture Analysis
`investigate commit-culture`

**Trigger:** Commit count and diff size diverge significantly for one or more authors.

**Look for:**
- High commits, low lines = micro-commits or churn theater
- Low commits, high lines = big-bang commits (risky, hard to review)
- Compare team median to outliers

**Fat Tony:** Someone committing 50 times a week with 3 lines each is performing productivity, not producing it. Someone committing once a week with 2000 lines is hiding complexity in unreviewable dumps. Both are problems.

## 4. Temporal Coupling
`investigate temporal-coupling`

**Trigger:** High churn files that seem unrelated by name/path.

**Look for:** Files in different modules/directories that always change together. Especially: source file + unrelated source file (not source + its test).

**Fat Tony:** If `auth/login.ts` and `payments/checkout.ts` always change together, your module boundary between auth and payments is a fiction. The real dependency exists — you just haven't drawn it on the diagram.

## 5. Test Co-Change
`investigate test-cochange <source-file> <test-file>`

**Trigger:** A file appears in bug clusters but rarely changes alongside its test file.

**Look for:** Source file changes where the test file is NOT in the same commit.

**Fat Tony:** If a file gets patched 30 times and its test changed 4 times, those patches aren't tested. This is a dormant bug factory — the tests pass because they test the old behavior, not the current one.

## 6. Time-of-Day Shift
`investigate time-shift`

**Trigger:** Velocity declining over recent months.

**Look for:** Commits migrating from business hours (9-17) to nights/weekends (21-03). Peak hour shifting later.

**Fat Tony:** When people stop working at 2pm and start working at 11pm, that's not dedication — that's a team underwater. Declining velocity + late-night shifts = burnout.

## 7. Commit Size Anomalies
`investigate commit-size`

**Trigger:** Many crisis/revert/hotfix commits in Phase 1.

**Look for:** Crisis commits that are very small (single-line patches) vs very large (panic dumps).

**Fat Tony:** If crisis commits average 3 lines, your bugs are stupid — missing null checks, typos, off-by-ones. Your review process is broken. If crisis commits average 500 lines, you're fixing emergencies by throwing code at them. Your architecture is broken.

## 8. Sleeping Dragons
`investigate sleeping-dragons <file>`

**Trigger:** A file that's been in the codebase for years suddenly appears in recent churn.

**Look for:** Long period of zero/minimal changes, then sudden burst. What triggered it — dependency upgrade? new feature touching old code? security fix?

**Fat Tony:** Code that was stable for 3 years and suddenly needs monthly patches means something changed in its environment. Either a dependency shifted under it, or a new feature is abusing an interface it was never designed for. The file isn't broken — its assumptions are.

## 9. Binary Archaeology
`investigate binary-archaeology`

**Trigger:** `git-sizer` flags large blobs or Phase 0 detects large tracked binaries not in LFS.

**Look for:** Blobs >10MB in history. Binary files added then deleted (still in history). `.git` directory much larger than working tree. LFS configured but empty.

**Fat Tony:** "Every binary committed to git is a tax on every developer who ever clones this repo. If you have 500MB of model weights in git history, that's not a repo — that's a tarball with version control delusions."

## 10. Complexity Hotspots
`investigate complexity <directory>`

**Trigger:** Files appear in both churn and bug clusters AND language has complexity support in `scc`.

**Look for:** Files with both high cyclomatic complexity AND high churn rate. Functions with complexity >15 that get patched frequently = highest risk.

**Fat Tony:** "A function with cyclomatic complexity 47 that gets patched monthly isn't a function — it's a decision tree that nobody can hold in their head. The bugs aren't bugs; they're the inevitable result of code that exceeds human working memory."

## 11. Dependency Health
`investigate dep-health`

**Trigger:** Package manager files (`requirements.txt`, `package.json`, `Cargo.toml`, `go.mod`) appear in the repo.

**Look for:** Known CVEs in dependencies. Lockfiles not updated in months. Pinned versions multiple majors behind.

**Fat Tony:** "Known vulnerabilities in your dependency tree are the simplest risk to quantify. If you have 12 high-severity CVEs in your lockfile, everything else in this audit is academic until those are fixed."

## 12. Generated Code Ratio
`investigate generated-ratio`

**Trigger:** Phase 0 language breakdown shows significant non-source content, or velocity spikes don't match commit patterns.

**Look for:** Large gap between `scc` with and without exclusions. High % of recent changes touching non-source files. Velocity inflated by config/data churn.

**Fat Tony:** "If 60% of your churn is JSON prompt files, your 'code velocity' is actually 'prompt editing velocity.' Not wrong, but don't confuse the two."

## 13. Author Dynamics
`investigate author-dynamics [since]` (default: 2 years)

**Trigger:** "Who's Still Here" shows departed authors with high commit counts. Knowledge islands detected. Team composition visibly changed over the audit window.

**Four sections:**

### 13a. Succession Map
Who replaced whom in each directory? Detects dominant-author transitions: Author A was dominant for months M1-M3, Author B took over from M4+, A's activity drops to zero.

**Look for:** Zero-overlap successions (cold handoffs — the replacement learned everything by reading code). Short runs before another transition (revolving door). Directories with no successor (orphaned code).

**Fat Tony:** "Nicolas was doing 74 commits/month in September. By December he's gone and Thierry's doing 66. That's not a transition — that's a replacement. If there was no overlap, everything Thierry learned about that code, he learned by reading it cold."

### 13b. Collaboration Clusters
Who works together? Built from co-occurrence in the same directory during the same month. High shared-dir-months = tight collaboration (or stepping on toes).

**Look for:** Pairs with high co-occurrence but no temporal coupling in their files (working in the same area but not the same files = parallel development). Pairs with high co-occurrence AND temporal coupling (either great coordination or painful merge conflicts). Isolates — authors who never co-occur with anyone.

**Fat Tony:** "Huot, Becart, and Moussa are all in server/service-front every month. Either they're collaborating, or they're stepping on each other's toes. Check the commit timing — hours apart is coordination, minutes apart is merge conflicts."

### 13c. Territorial Splits
Who works on completely independent parts? Uses Jaccard index of directory sets. Low overlap = territorial isolation = knowledge silos.

**Look for:** Authors with Jaccard < 10% — they share almost no directories. Cross-reference with "Who's Still Here" — if a territorial author leaves, their entire area becomes an orphan.

**Fat Tony:** "Huot owns training/corpus — nobody else touches it. If Huot leaves, that's not a knowledge island, it's a knowledge continent."

### 13d. Ramp-Up Curves
How fast do new authors expand their footprint? Tracks cumulative unique directories, files, and commits per month from each author's first commit.

**Look for:** Fast-expand authors (many dirs quickly) vs deep-focus authors (few dirs, many commits). Fast-expand with high thrashing score = moving fast and breaking things. Deep-focus with low thrashing = genuine expertise building.

**Fat Tony:** "Huot went from zero to 100+ commits/month in 6 months, touching 8 directories. Check his thrashing score — if it's low, he's the real deal. If it's high, he's moving fast and breaking things."

## 14. Frozen Dependencies (Load-Bearing Walls)
`investigate frozen-deps [months]` (default: 12 months)

**Trigger:** Large codebase with deep history. Churn-based metrics only see what moves — this investigation finds what holds the building up. Run it on any repo older than 3 years with >100 files.

**What it detects:** Files with high fan-in (many other files import/depend on them) that haven't been touched recently. These are the invisible load-bearing walls: everyone depends on them, nobody maintains them, and when they break, the blast radius is enormous.

**Three outputs:**
- **Frozen high fan-in files** — imported by many files, not touched in N months. Stable-by-fear, not stable-by-design.
- **Active load-bearing files** — high fan-in AND recent commits. These are the god-objects: ServerConfig.java with 1,477 lines and 328 dependents.
- **Ancient files still in HEAD** — files born before 2016 that still exist. Not deprecated stubs — live production code.

**Look for:** Utility packages with hundreds of imports and zero recent commits. Core model classes that predate everyone on the team. Infrastructure code (transaction managers, connection pools, auth layers) whose last author has departed.

**Cross-reference with:** Knowledge Islands (departed author owned the frozen code), Author Dynamics (who replaced the person who understood it — anyone?), Trouble Hotspots (if a frozen dep starts appearing in trouble signals, that's the earthquake).

**Fat Tony:** "You're staring at the files that move. The dangerous ones are the ones that can't. com.broceliand.util.base has 696 imports and nobody's touched it since 2023. That's not stable — that's a load-bearing wall in a building where nobody has the blueprints. When it cracks, 696 files find out at the same time."

## 15. Tooling Archaeology
`investigate tooling-archaeology`

**Trigger:** Inconsistent tooling detected in Phase 0f, abandoned configs, infra bus factor = 1 with that person gone, tooling config files appearing in churn hotspots.

**Four sub-analyses:**
- **Timeline reconstruction** — chronological history of all tooling config file additions, modifications, and deletions
- **Migration detection** — old system's config going stale near the same time a new system's config was added (e.g., `yarn.lock` → `pnpm-lock.yaml`, Jenkinsfile → GitHub Actions)
- **Version drift** — mismatches between version declarations across config files (`.tool-versions` vs Dockerfile vs `pyproject.toml`)
- **Infra ownership map** — per category (deps, dev-env, git-config, CI/CD, deploy), who are the experts and are they still active?

**Look for:** Migration patterns where the old system was abandoned but never removed. Version drift between config files that should agree. Orphaned infrastructure where the only expert left the team. Tooling config in churn hotspots (infra churn masquerading as code churn).

**Cross-reference with:** Knowledge Islands (departed author owned the infra), Author Dynamics (did anyone replace the infra expert?), Churn Hotspots (tooling files in the churn list = infra instability).

**Fat Tony:** "You've got a Jenkinsfile from 2021, GitHub Actions from 2023, and a `.travis.yml` that hasn't been touched since Obama was president. That's not CI/CD — that's an archaeological dig site. Somewhere in these layers is the one pipeline that actually runs."

#!/usr/bin/env nu

# repo-audit: structured git archaeology in nushell
# Usage: nu audit.nu <subcommand> [args]
#   Subcommands: tools, landscape, baseline, investigate <name> [args]

# ── Tool detection ──────────────────────────────────────────────

# Try tool on PATH, then nix shell, return null if neither works
def try-tool [name: string, nix_pkg: string]: nothing -> bool {
  if (which $name | is-not-empty) { return true }
  if (which nix | is-not-empty) {
    # test that nix can provide it
    try { run-external "nix" "shell" $"nixpkgs#($nix_pkg)" "--command" $name "--version" | complete; return true } catch { return false }
  }
  false
}

# Run a command, preferring PATH then nix shell fallback
def run-tool [name: string, nix_pkg: string, ...args: string]: nothing -> string {
  if (which $name | is-not-empty) {
    run-external $name ...$args | complete | get stdout
  } else if (which nix | is-not-empty) {
    run-external "nix" "shell" $"nixpkgs#($nix_pkg)" "--command" $name ...$args | complete | get stdout
  } else {
    $"⚠ ($name) not available \(install: nix shell nixpkgs#($nix_pkg))"
  }
}

# ── Subcommand: tools ──────────────────────────────────────────

def "main tools" [] {
  print "## Tool Availability"
  let tools = [
    [name nix_pkg purpose];
    ["scc" "scc" "LOC + complexity + COCOMO"]
    ["tokei" "tokei" "Fast LOC counting"]
    ["git-sizer" "git-sizer" "Repo structure health"]
    ["gitleaks" "gitleaks" "Secrets scanning"]
    ["onefetch" "onefetch" "Quick repo summary"]
    ["dust" "dust" "Disk usage visualization"]
    ["difft" "difftastic" "Syntax-aware diff"]
    ["semgrep" "semgrep" "Static analysis"]
    ["ast-grep" "ast-grep" "Structural code search"]
  ]
  print ($tools | each {|t|
    let on_path = (which $t.name | is-not-empty)
    let status = if $on_path { "✓ PATH" } else if (which nix | is-not-empty) { "○ nix" } else { "✗ missing" }
    { tool: $t.name, status: $status, purpose: $t.purpose }
  } | table -e)
}

# ── Phase 0: The Landscape ─────────────────────────────────────

def "main landscape" [] {
  print "## Phase 0: The Landscape\n"
  try { landscape-languages } catch { }
  print ""
  try { landscape-repo-health } catch { }
  print ""
  try { landscape-large-files } catch { }
  print ""
  try { landscape-summary } catch { }
  print ""
  try { landscape-secrets } catch { }
  print ""
  try { landscape-tooling } catch { }
}

def landscape-languages [] {
  print "### 0a. Language Breakdown"
  if (which scc | is-not-empty) {
    run-external "scc" "--no-cocomo"
  } else if (which tokei | is-not-empty) {
    run-external "tokei"
  } else if (which nix | is-not-empty) {
    run-external "nix" "shell" "nixpkgs#scc" "--command" "scc" "--no-cocomo"
  } else {
    print "⚠ No LOC tool available (install: nix shell nixpkgs#scc)"
  }
}

def landscape-repo-health [] {
  print "### 0b. Repo Structure Health"
  if (which git-sizer | is-not-empty) {
    run-external "git-sizer" "--verbose"
  } else if (which nix | is-not-empty) {
    print "(using nix for git-sizer)"
    run-external "nix" "shell" "nixpkgs#git-sizer" "--command" "git-sizer" "--verbose"
  } else {
    print "⚠ git-sizer not available — falling back to git object query"
    print "Largest blobs in history:"
    let blobs = (git rev-list --objects --all
      | git cat-file --batch-check='%(objecttype) %(objectname) %(objectsize) %(rest)'
      | lines
      | where ($it | str starts-with "blob")
      | parse "{type} {hash} {size} {path}"
      | into int size
      | sort-by size --reverse
      | first 20)
    print ($blobs | select size path | table -e)
  }
}

def landscape-large-files [] {
  print "### 0c. Large Files / Binaries"

  # Working tree sizes
  if (which dust | is-not-empty) {
    run-external "dust" "-d" "2"
  } else if (which nix | is-not-empty) {
    run-external "nix" "shell" "nixpkgs#dust" "--command" "dust" "-d" "2"
  } else {
    print "⚠ dust not available — using du"
    print (du . --max-depth 2 | sort-by apparent --reverse | first 15 | table -e)
  }

  print "\nLargest tracked files:"
  let files = (git ls-files | lines | each {|f|
    let size = (try { ls -l $f | get 0.size } catch { 0 })
    { file: $f, size: $size }
  } | sort-by size --reverse | first 20 | where size > 0)
  print ($files | table -e)

  print "\nBinary extensions ever added:"
  let bins = (git log --all --diff-filter=A --format="" --name-only -- '*.bin' '*.pdf' '*.zip' '*.tar.*' '*.pkl' '*.h5' '*.model' '*.weights' '*.parquet' '*.sqlite' '*.db' '*.wasm' '*.so' '*.dylib' | lines | where ($it | str trim) != "" | uniq | sort)
  if ($bins | is-empty) { print "  None found." } else { $bins | each {|b| print $"  ($b)" } }

  print "\nLFS status:"
  let lfs_count = (try { git lfs ls-files | lines | length } catch { 0 })
  if $lfs_count > 0 {
    print $"  ($lfs_count) files tracked by LFS"
  } else {
    print "  LFS not in use"
    if ($bins | is-not-empty) {
      print "  ⚠ Binaries exist but LFS is not configured"
    }
  }
}

def landscape-summary [] {
  print "### 0d. Quick Summary"
  if (which onefetch | is-not-empty) {
    run-external "onefetch"
  } else if (which nix | is-not-empty) {
    run-external "nix" "shell" "nixpkgs#onefetch" "--command" "onefetch"
  } else {
    print "⚠ onefetch not available (optional — skipping)"
  }
}

def landscape-secrets [] {
  print "### 0e. Secrets Scan"
  if (which gitleaks | is-not-empty) {
    print "(scanning with gitleaks...)"
    let result = (run-external "gitleaks" "detect" "--no-banner" "-v" | complete)
    if $result.exit_code == 0 {
      print "✓ No secrets found."
    } else {
      print "⚠ SECRETS DETECTED:"
      print $result.stdout
      print $result.stderr
    }
  } else if (which nix | is-not-empty) {
    print "(using nix for gitleaks...)"
    let result = (run-external "nix" "shell" "nixpkgs#gitleaks" "--command" "gitleaks" "detect" "--no-banner" "-v" | complete)
    if $result.exit_code == 0 {
      print "✓ No secrets found."
    } else {
      print "⚠ SECRETS DETECTED:"
      print $result.stdout
      print $result.stderr
    }
  } else {
    print "⚠ gitleaks not available (install: nix shell nixpkgs#gitleaks) — skipping secrets scan"
  }
}

def landscape-tooling [] {
  print "### 0f. Tooling Infrastructure"

  # ── Section 1: Language & Dependency Config ──
  print "\n**Language & Dependency Config:**"
  let ecosystems = [
    ["ecosystem" "defs" "locks" "manager_hint"];
    ["Python" "pyproject.toml,setup.py,setup.cfg,requirements*.txt,Pipfile" "poetry.lock,Pipfile.lock,uv.lock,pdm.lock" "lockfile"]
    ["Node.js" "package.json" "package-lock.json,yarn.lock,pnpm-lock.yaml,bun.lockb" "lockfile"]
    ["Rust" "Cargo.toml" "Cargo.lock" "cargo"]
    ["Go" "go.mod" "go.sum" "go"]
    ["Ruby" "Gemfile" "Gemfile.lock" "bundler"]
    ["JVM" "pom.xml,build.gradle,build.gradle.kts,build.sbt" "gradle.lockfile" "filename"]
    [".NET" "*.csproj,*.sln" "packages.lock.json" "nuget"]
    ["PHP" "composer.json" "composer.lock" "composer"]
    ["Elixir" "mix.exs" "mix.lock" "mix"]
  ]

  mut dep_results: list<record<ecosystem: string, definition: string, lockfile: string, manager: string, lockfile_age: string>> = []
  mut all_tooling_files: list<string> = []
  mut dep_flags: list<string> = []

  for eco in $ecosystems {
    let def_patterns = ($eco.defs | split row ",")
    let lock_patterns = ($eco.locks | split row ",")

    let found_defs = ($def_patterns | each {|p| try { glob $p } catch { [] } } | flatten)
    let found_locks = ($lock_patterns | each {|p| try { glob $p } catch { [] } } | flatten)

    if ($found_defs | is-not-empty) or ($found_locks | is-not-empty) {
      let manager = if $eco.manager_hint == "lockfile" {
        if ($found_locks | is-not-empty) {
          let lname = ($found_locks | first | path basename)
          if ($lname =~ "poetry") { "poetry" }
          else if ($lname =~ "Pipfile") { "pipenv" }
          else if ($lname =~ "uv") { "uv" }
          else if ($lname =~ "pdm") { "pdm" }
          else if ($lname =~ "yarn") { "yarn" }
          else if ($lname =~ "pnpm") { "pnpm" }
          else if ($lname =~ "bun") { "bun" }
          else if ($lname =~ "package-lock") { "npm" }
          else { "unknown" }
        } else { "unknown (no lockfile)" }
      } else if $eco.manager_hint == "filename" {
        let dname = ($found_defs | first | path basename)
        if ($dname =~ "pom") { "maven" }
        else if ($dname =~ "gradle") { "gradle" }
        else if ($dname =~ "sbt") { "sbt" }
        else { "unknown" }
      } else {
        $eco.manager_hint
      }

      let lock_age = if ($found_locks | is-not-empty) {
        try { git log -1 --format="%ar" -- ($found_locks | first) | str trim } catch { "unknown" }
      } else { "no lockfile" }

      $dep_results = ($dep_results | append {
        ecosystem: $eco.ecosystem,
        definition: ($found_defs | each {|f| $f | path basename } | str join ", "),
        lockfile: ($found_locks | each {|f| $f | path basename } | str join ", "),
        manager: $manager,
        lockfile_age: $lock_age
      })

      $all_tooling_files = ($all_tooling_files | append $found_defs | append $found_locks)

      # Flags
      if ($found_locks | length) > 1 {
        $dep_flags = ($dep_flags | append $"⚠ ($eco.ecosystem): multiple lockfiles detected")
      }
      if ($found_defs | is-not-empty) and ($found_locks | is-empty) {
        $dep_flags = ($dep_flags | append $"⚠ ($eco.ecosystem): definition without lockfile")
      }
    }
  }

  # Check Python coexistence
  let has_setup_py = ("setup.py" | path exists)
  let has_pyproject = ("pyproject.toml" | path exists)
  if $has_setup_py and $has_pyproject {
    $dep_flags = ($dep_flags | append "⚠ Python: setup.py + pyproject.toml coexistence (migration in progress?)")
  }

  if ($dep_results | is-not-empty) {
    print ($dep_results | table -e)
  } else {
    print "  No recognized package manager files found."
  }
  for flag in $dep_flags { print $flag }

  # ── Section 2: Dev Environment Tools ──
  print "\n**Dev Environment Tools:**"
  let dev_checks = [
    ["system" "patterns"];
    ["mise" ".mise.toml,.mise/*.toml"]
    ["asdf" ".tool-versions"]
    ["nix" "flake.nix,shell.nix"]
    ["direnv" ".envrc"]
    ["dotenv" ".env,.env.*,.env.example,.env.local"]
    ["Docker dev" "Dockerfile,docker-compose.yml,docker-compose.yaml,compose.yml,compose.yaml"]
    ["devcontainer" ".devcontainer/devcontainer.json,.devcontainer/Dockerfile"]
    ["editorconfig" ".editorconfig"]
    ["VS Code" ".vscode/settings.json,.vscode/extensions.json"]
    ["Makefile" "Makefile,makefile"]
    ["justfile" "justfile,Justfile,.justfile"]
    ["Taskfile" "Taskfile.yml,Taskfile.yaml"]
  ]

  mut dev_results: list<record<system: string, files: string, tracked: string, last_touched: string>> = []
  mut dev_flags: list<string> = []
  mut dev_count = 0

  for check in $dev_checks {
    let patterns = ($check.patterns | split row ",")
    let found = ($patterns | each {|p| try { glob $p } catch { [] } } | flatten)
    if ($found | is-not-empty) {
      $dev_count += 1
      let tracked = ($found | each {|f|
        let in_git = (try { git ls-files $f | str trim } catch { "" })
        if $in_git != "" { "yes" } else { "no" }
      } | str join ", ")
      let age = (try { git log -1 --format="%ar" -- ...$found | str trim } catch { "untracked" })
      $dev_results = ($dev_results | append {
        system: $check.system,
        files: ($found | each {|f| $f | path basename } | str join ", "),
        tracked: $tracked,
        last_touched: $age
      })
      $all_tooling_files = ($all_tooling_files | append $found)

      # .env tracked = secrets risk
      if $check.system == "dotenv" {
        let tracked_envs = ($found | where {|f|
          let base = ($f | path basename)
          $base != ".env.example" and (try { git ls-files $f | str trim } catch { "" }) != ""
        })
        if ($tracked_envs | is-not-empty) {
          $dev_flags = ($dev_flags | append $"🔴 .env file tracked in git — potential secrets risk: ($tracked_envs | str join ', ')")
        }
      }
    }
  }

  if ($dev_results | is-not-empty) {
    print ($dev_results | table -e)
  } else {
    print "  No dev environment tools detected."
  }
  if $dev_count == 0 { $dev_flags = ($dev_flags | append "⚠ No dev-env tools — 'clone and pray' setup") }
  if $dev_count >= 3 { $dev_flags = ($dev_flags | append $"⚠ ($dev_count) dev-env systems — possibly over-engineered") }
  for flag in $dev_flags { print $flag }

  # ── Section 3: Git Configuration ──
  print "\n**Git Configuration:**"
  let git_checks = [
    ["system" "patterns"];
    ["mailmap" ".mailmap"]
    ["gitignore" ".gitignore"]
    ["gitattributes" ".gitattributes"]
    ["LFS" ".gitattributes,.lfsconfig"]
    ["husky" ".husky/_/husky.sh,.husky/pre-commit"]
    ["pre-commit" ".pre-commit-config.yaml"]
    ["lefthook" "lefthook.yml,lefthook.yaml"]
    ["githooks" ".githooks/*"]
    ["lint-staged" ".lintstagedrc,.lintstagedrc.json,.lintstagedrc.yaml,package.json"]
  ]

  mut git_results: list<record<system: string, config_file: string, last_touched: string, notes: string>> = []
  mut git_flags: list<string> = []
  mut has_hook_system = false

  for check in $git_checks {
    let patterns = ($check.patterns | split row ",")
    let found = ($patterns | each {|p| try { glob $p } catch { [] } } | flatten)
    if ($found | is-not-empty) {
      let age = (try { git log -1 --format="%ar" -- ...$found | str trim } catch { "untracked" })
      mut notes = ""

      if $check.system == "gitignore" {
        let nested = (try { glob "**/.gitignore" | length } catch { 0 })
        $notes = $"root + ($nested - 1) nested"
      }
      if $check.system == "LFS" {
        let lfs_count = (try { git lfs ls-files 2>/dev/null | lines | length } catch { 0 })
        $notes = if $lfs_count > 0 { $"($lfs_count) LFS-tracked files" } else { "configured but no files tracked" }
      }
      if $check.system in ["husky" "pre-commit" "lefthook" "githooks"] {
        $has_hook_system = true
      }
      if $check.system == "lint-staged" {
        # Only count if package.json actually contains lint-staged config
        if ($found | any {|f| ($f | path basename) == "package.json" }) {
          let has_ls = (try { open package.json | get lint-staged? } catch { null })
          if $has_ls == null {
            continue  # package.json without lint-staged config — skip
          }
        }
      }

      $git_results = ($git_results | append {
        system: $check.system,
        config_file: ($found | each {|f| $f | path basename } | str join ", "),
        last_touched: $age,
        notes: $notes
      })
      $all_tooling_files = ($all_tooling_files | append $found)
    }
  }

  # Author identity duplicates
  let author_lines = (try { git log --format="%aN <%aE>" | lines | sort | uniq } catch { [] })
  let author_names = ($author_lines | each {|a| $a | parse -r "^(?P<name>.+) <" | get 0?.name? | default "" } | where $it != "")
  let dup_names = ($author_names | sort | uniq --count | where count > 1)
  let dup_count = ($dup_names | length)
  if $dup_count > 0 {
    $git_flags = ($git_flags | append $"⚠ ($dup_count) author names with multiple emails \(consider .mailmap)")
  }

  # Branch naming convention
  let branches = (try { git branch -r --format="%(refname:short)" | lines | where {|b| not ($b =~ "HEAD")} } catch { [] })
  if ($branches | is-not-empty) {
    let prefixed = ($branches | each {|b|
      let parts = ($b | split row "/")
      if ($parts | length) >= 3 { $parts | get 1 } else { "unprefixed" }
    } | sort | uniq --count | sort-by count --reverse)
    let branch_note = ($prefixed | first 5 | each {|r| $"($r.value):($r.count)" } | str join ", ")
    $git_results = ($git_results | append {
      system: "branch naming",
      config_file: "(convention)",
      last_touched: "-",
      notes: $branch_note
    })
  }

  if not $has_hook_system {
    $git_flags = ($git_flags | append "⚠ No git hook system (husky/pre-commit/lefthook)")
  }
  if $dup_count > 0 and not (".mailmap" | path exists) {
    $git_flags = ($git_flags | append "⚠ No .mailmap but duplicate author identities exist")
  }

  if ($git_results | is-not-empty) {
    print ($git_results | table -e)
  } else {
    print "  No git configuration beyond defaults."
  }
  for flag in $git_flags { print $flag }

  # ── Section 4: CI/CD & Deployment ──
  print "\n**CI/CD & Deployment:**"
  let ci_checks = [
    ["category" "system" "patterns"];
    ["CI" "GitHub Actions" ".github/workflows/*.yml,.github/workflows/*.yaml"]
    ["CI" "GitLab CI" ".gitlab-ci.yml"]
    ["CI" "Jenkins" "Jenkinsfile"]
    ["CI" "CircleCI" ".circleci/config.yml"]
    ["CI" "Travis" ".travis.yml"]
    ["CI" "Azure Pipelines" "azure-pipelines.yml"]
    ["CI" "Buildkite" ".buildkite/pipeline.yml,.buildkite/pipeline.yaml"]
    ["CI" "Drone" ".drone.yml"]
    ["Container" "Docker" "Dockerfile,Dockerfile.*"]
    ["Container" "Compose" "docker-compose.yml,docker-compose.yaml,compose.yml,compose.yaml"]
    ["Orchestration" "Kubernetes" "k8s/*.yml,k8s/*.yaml,kubernetes/*.yml,kubernetes/*.yaml"]
    ["Orchestration" "Helm" "Chart.yaml,charts/*/Chart.yaml"]
    ["IaC" "Terraform" "*.tf,terraform/*.tf"]
    ["IaC" "Pulumi" "Pulumi.yaml,Pulumi.yml"]
    ["IaC" "Ansible" "ansible.cfg,playbooks/*.yml"]
    ["IaC" "CloudFormation" "template.yaml,template.json,cloudformation/*.yaml"]
    ["Platform" "Heroku" "Procfile"]
    ["Platform" "Vercel" "vercel.json"]
    ["Platform" "Netlify" "netlify.toml"]
    ["Platform" "Fly.io" "fly.toml"]
    ["Platform" "Serverless" "serverless.yml,serverless.yaml"]
  ]

  mut ci_results: list<record<category: string, system: string, config_files: string, last_touched: string>> = []
  mut ci_flags: list<string> = []
  mut ci_systems: list<string> = []

  for check in $ci_checks {
    let patterns = ($check.patterns | split row ",")
    let found = ($patterns | each {|p| try { glob $p } catch { [] } } | flatten)
    if ($found | is-not-empty) {
      let age = (try { git log -1 --format="%ar" -- ...$found | str trim } catch { "untracked" })
      $ci_results = ($ci_results | append {
        category: $check.category,
        system: $check.system,
        config_files: ($found | each {|f| $f | str replace "./" "" } | str join ", "),
        last_touched: $age
      })
      $all_tooling_files = ($all_tooling_files | append $found)
      if $check.category == "CI" { $ci_systems = ($ci_systems | append $check.system) }
    }
  }

  if ($ci_results | is-not-empty) {
    print ($ci_results | table -e)
  } else {
    print "  No CI/CD or deployment configuration detected."
  }

  if ($ci_systems | length) > 1 { $ci_flags = ($ci_flags | append $"⚠ Multiple CI systems: ($ci_systems | str join ', ')") }
  if ($ci_systems | is-empty) { $ci_flags = ($ci_flags | append "⚠ No CI system detected") }

  # Check for stale CI (>6 months)
  for r in $ci_results {
    if $r.category == "CI" and ($r.last_touched =~ "year|months" and not ($r.last_touched =~ "^[1-5] months")) {
      $ci_flags = ($ci_flags | append $"⚠ ($r.system) config possibly stale \(last touched ($r.last_touched))")
    }
  }
  for flag in $ci_flags { print $flag }

  # ── Section 5: Provenance ──
  print "\n**Provenance — Who Built What & When:**"
  let unique_files = ($all_tooling_files | uniq)
  mut provenance: list<record<system: string, setup_by: string, setup_date: string, last_touched_by: string, last_touched_date: string, total_changes: int, authors: int>> = []

  # Group files by system heuristic (by directory or extension pattern)
  for f in $unique_files {
    let setup = (try {
      git log --diff-filter=A --format="%aI|%aN" -- $f | lines | last | split row "|"
    } catch { ["unknown" "unknown"] })
    let latest = (try {
      git log -1 --format="%aI|%aN" -- $f | lines | first | split row "|"
    } catch { ["unknown" "unknown"] })
    let total = (try { git log --oneline -- $f | lines | length } catch { 0 })
    let n_authors = (try { git log --format="%aN" -- $f | lines | sort | uniq | length } catch { 0 })

    $provenance = ($provenance | append {
      system: ($f | str replace "./" ""),
      setup_by: ($setup | get 1? | default "unknown"),
      setup_date: ($setup | get 0? | default "unknown" | str substring 0..10),
      last_touched_by: ($latest | get 1? | default "unknown"),
      last_touched_date: ($latest | get 0? | default "unknown" | str substring 0..10),
      total_changes: $total,
      authors: $n_authors
    })
  }

  if ($provenance | is-not-empty) {
    print ($provenance | sort-by total_changes --reverse | table -e)
  } else {
    print "  No provenance data (no tooling files tracked in git)."
  }

  # Provenance flags
  let active_authors = (try { git log --format="%aN" --since="6 months ago" | lines | sort | uniq } catch { [] })
  mut prov_flags: list<string> = []
  for p in $provenance {
    if $p.authors == 1 {
      $prov_flags = ($prov_flags | append $"⚠ ($p.system): single author \(($p.setup_by)) — bus factor = 1")
    }
    if ($p.setup_by not-in $active_authors) and $p.setup_by != "unknown" {
      $prov_flags = ($prov_flags | append $"⚠ ($p.system): setup author ($p.setup_by) not active in last 6 months — infrastructure orphan")
    }
  }
  for flag in ($prov_flags | uniq) { print $flag }

  # ── Section 6: Synthesis ──
  print "\n**Synthesis:**"
  let eco_count = ($dep_results | length)
  let eco_verdict = if $eco_count == 0 { "no recognized ecosystems" } else if $eco_count == 1 { "focused (single ecosystem)" } else if $eco_count <= 2 { "normal polyglot" } else { "conference-driven development" }
  print $"  Ecosystems: ($eco_count) — ($eco_verdict)"

  let dev_verdict = if $dev_count == 0 { "'clone and pray'" } else if $dev_count <= 2 { "pragmatic" } else { "over-engineered" }
  print $"  Dev-env coherence: ($dev_count) systems — ($dev_verdict)"

  let ci_verdict = if ($ci_systems | is-empty) { "none" } else if ($ci_systems | length) == 1 { "basic" } else { "fragmented" }
  print $"  CI: ($ci_verdict)"

  let single_author_infra = ($provenance | where authors == 1 | length)
  let total_infra = ($provenance | length)
  let bus_factor_pct = if $total_infra > 0 { ($single_author_infra * 100) / $total_infra } else { 0 }
  print $"  Infra bus factor: ($single_author_infra)/($total_infra) files single-author \(($bus_factor_pct)%)"

  # Pick a Fat Tony quote
  if ($ci_systems | is-empty) {
    print "\n  Fat Tony: \"No CI? Every merge is a trust fall. You're not deploying software — you're deploying hope.\""
  } else if ($ci_systems | length) > 1 {
    print "\n  Fat Tony: \"Multiple CI systems means nobody finished the migration. One of these pipelines actually runs. The rest are archaeological layers.\""
  } else if $eco_count >= 4 {
    print "\n  Fat Tony: \"Four ecosystems in one repo. Someone went to a conference every quarter and came back with a new language. That's not polyglot — that's a petting zoo.\""
  } else if $bus_factor_pct > 60 {
    print "\n  Fat Tony: \"Most of your infrastructure was set up by one person. If they get hit by a bus, you don't lose a colleague — you lose the blueprints.\""
  } else if $dev_count == 0 {
    print "\n  Fat Tony: \"No dev-env setup? Every new hire clones the repo and prays. The onboarding doc is a Slack thread from 2022 that starts with 'I think you need to...'\""
  } else {
    print "\n  Fat Tony: \"The plumbing looks maintained. That's rarer than you'd think.\""
  }
}

# ── Shared Data Layer ─────────────────────────────────────────

# Single git log call, parsed once, reused by all signals.
# Returns table of {hash, date, author, subject, file, added, removed}
def extract-commit-file-records [since: string]: nothing -> table {
  let raw = (git log --format="COMMIT:%H %aI %aN%nSUBJECT:%s" --numstat --no-merges $"--since=($since)" | lines)
  mut hash = ""
  mut date = ""
  mut author = ""
  mut subject = ""
  mut records: list<record<hash: string, date: string, author: string, subject: string, file: string, added: int, removed: int>> = []
  for line in $raw {
    if ($line | str starts-with "COMMIT:") {
      let rest = ($line | str substring 7..)
      let parts = ($rest | split row " ")
      $hash = ($parts | get 0)
      $date = ($parts | get 1)
      $author = ($parts | skip 2 | str join " ")
    } else if ($line | str starts-with "SUBJECT:") {
      $subject = ($line | str substring 8..)
    } else if ($line | str trim) != "" {
      let parts = ($line | split row "\t")
      if ($parts | length) >= 3 {
        let added = (try { $parts.0 | into int } catch { 0 })
        let removed = (try { $parts.1 | into int } catch { 0 })
        $records = ($records | append {
          hash: $hash,
          date: $date,
          author: $author,
          subject: $subject,
          file: $parts.2,
          added: $added,
          removed: $removed
        })
      }
    }
  }
  $records
}

# ── Structural Signals ────────────────────────────────────────

# Thrashing: file changed N+ times within 7-day windows
def signal-thrashing [records: table]: nothing -> table {
  let file_dates = ($records | select file date | uniq-by file date | sort-by file date)
  let files = ($file_dates | get file | uniq)
  mut results: list<record<file: string, thrash_count: int>> = []
  for f in $files {
    let dates = ($file_dates | where file == $f | get date | each {|d| $d | into datetime })
    if ($dates | length) < 2 { continue }
    let pairs = ($dates | window 2)
    mut thrash = 0
    for pair in $pairs {
      let gap = ($pair | get 1) - ($pair | get 0)
      if $gap < 7day {
        $thrash += 1
      }
    }
    if $thrash > 0 {
      $results = ($results | append { file: $f, thrash_count: $thrash })
    }
  }
  $results | sort-by thrash_count --reverse
}

# Micro-commits: commits touching ≤2 files, <10 lines total
def signal-micro-commits [records: table]: nothing -> table {
  let by_hash = ($records | group-by hash)
  mut micro_files: list<record<file: string, micro_count: int>> = []
  let commit_groups = ($by_hash | items {|h, rows| { hash: $h, files: ($rows | get file), total_lines: ($rows | each {|r| $r.added + $r.removed } | math sum), file_count: ($rows | length) } })
  let micro_commits = ($commit_groups | where file_count <= 2 and total_lines < 10)
  let all_micro_files = ($micro_commits | each {|c| $c.files } | flatten)
  if ($all_micro_files | is-empty) { return [] }
  $all_micro_files | sort | uniq --count | each {|r| { file: $r.value, micro_count: $r.count }} | sort-by micro_count --reverse
}

# Churn ratio: code being rewritten, not added. min(added,removed)*2 / (added+removed)
def signal-churn-ratio [records: table]: nothing -> table {
  $records
    | group-by file
    | items {|f, rows|
      let total_added = ($rows | get added | math sum)
      let total_removed = ($rows | get removed | math sum)
      let total = $total_added + $total_removed
      let rewrite = if $total > 0 { (([($total_added) ($total_removed)] | math min) * 200) / $total } else { 0 }
      { file: $f, rewrite_pct: $rewrite, total_lines: $total }
    }
    | where total_lines > 20
    | sort-by rewrite_pct --reverse
}

# Crisis clustering: 3+ commits within 24h on same file, bonus for multiple authors
def signal-crisis-clustering [records: table]: nothing -> table {
  let files = ($records | get file | uniq)
  mut results: list<record<file: string, crisis_score: int, cluster_count: int>> = []
  for f in $files {
    let file_records = ($records | where file == $f | sort-by date)
    if ($file_records | length) < 3 { continue }
    let dates = ($file_records | get date | each {|d| $d | into datetime })
    let authors = ($file_records | get author)
    mut clusters = 0
    mut i = 0
    let n = ($dates | length)
    while $i < ($n - 2) {
      let window_end = ($dates | get $i) + 1day
      mut j = $i + 1
      while $j < $n and ($dates | get $j) < $window_end {
        $j += 1
      }
      let window_size = $j - $i
      if $window_size >= 3 {
        let window_authors = ($authors | skip $i | first $window_size | uniq | length)
        let bonus = if $window_authors > 1 { $window_authors } else { 1 }
        $clusters += $bonus
        $i = $j
      } else {
        $i += 1
      }
    }
    if $clusters > 0 {
      $results = ($results | append { file: $f, crisis_score: $clusters, cluster_count: $clusters })
    }
  }
  $results | sort-by crisis_score --reverse
}

# Keywords: expanded message-based detection (low weight)
def signal-keywords [records: table]: nothing -> table {
  let kw_records = ($records | where {|r| $r.subject =~ '(?i)(fix|bug|broken|patch|hotfix|revert|rollback|try|wip|oops|typo|hack|temp)' })
  if ($kw_records | is-empty) { return [] }
  $kw_records | get file | sort | uniq --count | each {|r| { file: $r.value, keyword_count: $r.count }} | sort-by keyword_count --reverse
}

# ── Phase 1: The Baseline ──────────────────────────────────────

def "main baseline" [--since: string = "1 year ago"] {
  print "## Phase 1: The Baseline\n"
  baseline-churn $since
  print ""
  baseline-authors $since
  print ""
  baseline-active
  print ""
  # Extract records once, reuse for trouble + crosswalk + author levels
  let records = (extract-commit-file-records $since)
  baseline-author-levels $records $since
  print ""
  baseline-commit-style $records
  print ""
  baseline-trouble $records
  print ""
  baseline-velocity
  print ""
  baseline-crosswalk $since $records
}

def baseline-churn [since: string] {
  print "### 1. Churn Hotspots"
  print (git log --format="" --name-only $"--since=($since)"
    | lines
    | where ($it | str trim) != ""
    | sort
    | uniq --count
    | sort-by count --reverse
    | first 20
    | table -e)
}

def baseline-authors [since: string] {
  print "### 2. Who Built This"
  print "By commits (all time):"
  print (git log --format="%aN" --no-merges
    | lines
    | sort
    | uniq --count
    | sort-by count --reverse
    | table -e)

  print $"\nBy lines changed \(since ($since)):"
  # Parse numstat output: accumulate added+removed per author
  let raw = (git log --format="AUTHOR:%aN" --numstat --no-merges $"--since=($since)" | lines)
  mut author = ""
  mut data: list<record<author: string, lines: int>> = []
  for line in $raw {
    if ($line | str starts-with "AUTHOR:") {
      $author = ($line | str substring 7..)
    } else if ($line | str trim) != "" {
      let parts = ($line | split row "\t")
      if ($parts | length) >= 3 {
        let added = (try { $parts.0 | into int } catch { 0 })
        let removed = (try { $parts.1 | into int } catch { 0 })
        $data = ($data | append { author: $author, lines: ($added + $removed) })
      }
    }
  }
  print ($data | group-by author | items {|name, rows| { author: $name, lines: ($rows | get lines | math sum) } } | sort-by lines --reverse | table -e)
}

def baseline-active [] {
  print "### 3. Who's Still Here (last 6 months)"
  print (git log --format="%aN" --no-merges --since="6 months ago"
    | lines
    | sort
    | uniq --count
    | sort-by count --reverse
    | table -e)
}

def baseline-author-levels [records: table, since: string] {
  print "### 4. Author Levels"
  print "(signals: commit hygiene, code survival, self-sufficiency, complexity appetite)"
  if ($records | is-empty) { print "  No commit data found."; return }

  # Known bot patterns
  let bot_patterns = ["dependabot" "renovate" "greenkeeper" "snyk-bot" "github-actions" "codecov" "mergify" "semantic-release-bot" "depfu" "imgbot"]

  let authors = ($records | get author | uniq)

  # ── Per-author commit stats from records ──
  let author_stats = ($authors | each {|a|
    let a_records = ($records | where author == $a)
    let hashes = ($a_records | get hash | uniq)
    let commit_count = ($hashes | length)
    let files_per_commit = ($hashes | each {|h| $a_records | where hash == $h | get file | uniq | length } )
    let avg_files = if ($files_per_commit | is-empty) { 0.0 } else { ($files_per_commit | math avg) }
    let lines_per_commit = ($hashes | each {|h|
      let rows = ($a_records | where hash == $h)
      ($rows | get added | math sum) + ($rows | get removed | math sum)
    })
    let avg_lines = if ($lines_per_commit | is-empty) { 0.0 } else { ($lines_per_commit | math avg) }
    # Breadth: unique directories at depth 2
    let dirs = ($a_records | get file | each {|f| $f | path dirname } | where $it != "" | uniq | length)
    # Active months
    let months = (try { $a_records | get date | each {|d| $d | str substring 0..7 } | uniq | length } catch { 0 })
    { author: $a, commits: $commit_count, avg_files: $avg_files, avg_lines: $avg_lines, dirs: $dirs, active_months: $months }
  })

  # ── Signal 1: Commit Hygiene (clean_score 0-2) ──
  # Ideal: 1-5 files, 20-200 lines per commit
  let with_hygiene = ($author_stats | each {|s|
    mut score = 0
    # Files: 1-5 ideal (2pts), 6-10 ok (1pt), >10 or 0 (0pts)
    if $s.avg_files >= 1 and $s.avg_files <= 5 { $score = $score + 2 } else if $s.avg_files > 5 and $s.avg_files <= 10 { $score = $score + 1 }
    # Lines: 20-200 ideal (2pts), 10-500 ok (1pt)
    let line_score = if $s.avg_lines >= 20 and $s.avg_lines <= 200 { 2 } else if $s.avg_lines >= 10 and $s.avg_lines <= 500 { 1 } else { 0 }
    # Combine: avg the two, round to 0-2
    let combined = (($score + $line_score) / 2)
    { author: $s.author, commits: $s.commits, avg_files: $s.avg_files, avg_lines: $s.avg_lines, dirs: $s.dirs, active_months: $s.active_months, hygiene: $combined }
  })

  # ── Signal 2: Code Survival via git blame sampling ──
  # For top 10 authors by commits, sample their top 3 files
  let top_authors = ($with_hygiene | sort-by commits --reverse | first ([($with_hygiene | length), 10] | math min))
  # Precompute per-author top files
  let author_top_files = ($top_authors | each {|a|
    let a_files = ($records | where author == $a.author | get file | sort | uniq --count | sort-by count --reverse)
    let take_n = [($a_files | length), 3] | math min
    let files = ($a_files | first $take_n | get value)
    { author: $a.author, files: $files }
  })
  let files_to_blame = ($author_top_files | get files | flatten | uniq)
  # Blame each file once, skip large/missing files
  let blame_cache = ($files_to_blame | each {|f|
    if not ($f | path exists) { return [] }
    let line_count = (try { git blame --line-porcelain $f | lines | where ($it | str starts-with "author ") | length } catch { 0 })
    # Actually: run blame and extract authors in one pass (cheaper than wc + blame)
    let blame_raw = (try { git blame --porcelain $f | lines } catch { [] })
    if ($blame_raw | is-empty) { return [] }
    let blame_authors = ($blame_raw | where ($it | str starts-with "author ") | each {|l| $l | str substring 7.. })
    if ($blame_authors | length) > 5000 { return [] }  # skip huge files
    $blame_authors | sort | uniq --count | each {|r| { file: $f, blame_author: $r.value, blamed_lines: $r.count }}
  } | flatten)

  # Compute survival per author
  let with_survival = ($with_hygiene | each {|s|
    let atf = ($author_top_files | where author == $s.author)
    let surv = if ($atf | is-empty) { "n/a" } else {
      let my_files = ($atf | get 0.files)
      let added = ($records | where author == $s.author and file in $my_files | get added | math sum)
      if $added == 0 { "n/a" } else {
        let matched = ($blame_cache | where blame_author == $s.author and file in $my_files)
        let blamed = if ($matched | is-empty) { 0 } else { $matched | get blamed_lines | math sum }
        let raw_pct = ($blamed * 100) / $added
        if $raw_pct > 100 { 100 } else { $raw_pct }
      }
    }
    { author: $s.author, commits: $s.commits, avg_files: $s.avg_files, avg_lines: $s.avg_lines, dirs: $s.dirs, active_months: $s.active_months, hygiene: $s.hygiene, survival: $surv }
  })

  # ── Signal 3: Self-fix rate ──
  # Fix commits: keyword match on subject
  let fix_records = ($records | where {|r| $r.subject =~ '(?i)(fix|bug|broken|patch|hotfix|revert|rollback)' })
  let fix_hashes = (if ($fix_records | is-empty) { [] } else { $fix_records | get hash | uniq })
  # Precompute top contributor only for files touched by fix commits
  let fix_touched_files = (if ($fix_records | is-empty) { [] } else { $fix_records | get file | uniq })
  let file_top_contrib = ($fix_touched_files | each {|f|
    let top = (try { $records | where file == $f | get author | sort | uniq --count | sort-by count --reverse | get 0.value } catch { "" })
    { file: $f, top_author: $top }
  })
  # Build fix events: {file, fix_author, owner} — one pass
  let fix_events = ($fix_hashes | each {|fh|
    let fix_author = (try { $fix_records | where hash == $fh | get 0.author } catch { "" })
    let fix_files = ($fix_records | where hash == $fh | get file | uniq)
    $fix_files | each {|ff|
      let owner = (try { $file_top_contrib | where file == $ff | get 0.top_author } catch { "" })
      { file: $ff, fix_author: $fix_author, owner: $owner }
    }
  } | flatten)
  # Compute per-author self-fix rate from precomputed events
  let with_selffix = ($with_survival | each {|s|
    let owned_fixes = ($fix_events | where owner == $s.author)
    let total_fixes = ($owned_fixes | length)
    let self_fixes = ($owned_fixes | where fix_author == $s.author | length)
    let sf_pct = if $total_fixes > 0 { ($self_fixes * 100) / $total_fixes } else { -1 }
    { author: $s.author, commits: $s.commits, avg_files: $s.avg_files, avg_lines: $s.avg_lines, dirs: $s.dirs, active_months: $s.active_months, hygiene: $s.hygiene, survival: $s.survival, self_fix: $sf_pct }
  })

  # ── Signal 4: Complexity appetite (trouble score proxy) ──
  let thrash = (signal-thrashing $records)
  let crisis = (signal-crisis-clustering $records)
  let thrash_files = (if ($thrash | is-empty) { [] } else { $thrash | get file })
  let crisis_files = (if ($crisis | is-empty) { [] } else { $crisis | get file })
  let all_trouble_files = ([$thrash_files $crisis_files] | flatten | uniq)

  # Precompute per-author trouble % and median (once, outside the loop)
  let author_trouble_pcts = if ($all_trouble_files | is-empty) { [] } else {
    $authors | each {|a2|
      let f2 = ($records | where author == $a2 | get file | uniq)
      let t2 = ($f2 | where $it in $all_trouble_files | length)
      let a_pct = if ($f2 | length) > 0 { ($t2 * 100) / ($f2 | length) } else { 0 }
      { author: $a2, trouble_pct: $a_pct }
    }
  }
  let median_trouble_pct = if ($author_trouble_pcts | is-empty) { 0 } else {
    let sorted = ($author_trouble_pcts | get trouble_pct | sort)
    let mid_idx = (($sorted | length) / 2 | into int)
    try { $sorted | skip $mid_idx | first } catch { 0 }
  }

  let with_complexity = ($with_selffix | each {|s|
    let tier = if ($all_trouble_files | is-empty) { "n/a" } else {
      let my_pct = (try { $author_trouble_pcts | where author == $s.author | get 0.trouble_pct } catch { 0 })
      if $my_pct > ($median_trouble_pct + 5) { "above" } else if $my_pct < ($median_trouble_pct - 5) { "below" } else { "median" }
    }
    { author: $s.author, commits: $s.commits, avg_files: $s.avg_files, avg_lines: $s.avg_lines, dirs: $s.dirs, active_months: $s.active_months, hygiene: $s.hygiene, survival: $s.survival, self_fix: $s.self_fix, complexity: $tier }
  })

  # ── Role Label ──
  let with_role = ($with_complexity | each {|s|
    let a_lower = ($s.author | str downcase)
    let is_bot = ($bot_patterns | any {|p| $a_lower =~ $p })
    let role = if $is_bot { "Bot"
    } else if $s.commits < 10 { "Drive-by"
    } else if $s.self_fix != -1 and $s.self_fix < 30 and $s.commits > 20 { "Firefighter"
    } else if $s.dirs >= 5 and $s.avg_lines > 100 and $s.active_months >= 4 { "Architect"
    } else if $s.dirs <= 2 and $s.commits >= 20 { "Specialist"
    } else if $s.active_months >= 3 and $s.commits >= 15 { "Core Builder"
    } else { "Contributor" }
    { author: $s.author, commits: $s.commits, avg_files: $s.avg_files, avg_lines: $s.avg_lines, dirs: $s.dirs, active_months: $s.active_months, hygiene: $s.hygiene, survival: $s.survival, self_fix: $s.self_fix, complexity: $s.complexity, role: $role }
  })

  # ── Level Assignment ──
  # Each signal scored 0-2, summed, then mapped
  let final = ($with_role | each {|s|
    let level = if $s.role == "Bot" { "Bot"
    } else if $s.commits < 10 { "Uncertain"
    } else {
      mut total = $s.hygiene  # already 0-2

      # Survival: >60% = 2, >30% = 1, else 0
      let surv_score = if $s.survival == "n/a" { 1 } else if $s.survival > 60 { 2 } else if $s.survival > 30 { 1 } else { 0 }
      $total = $total + $surv_score

      # Self-fix: >60% = 2, >30% = 1, else 0
      let sf_score = if $s.self_fix == -1 { 1 } else if $s.self_fix > 60 { 2 } else if $s.self_fix > 30 { 1 } else { 0 }
      $total = $total + $sf_score

      # Complexity: above = 2, median = 1, below = 0
      let cx_score = if $s.complexity == "above" { 2 } else if $s.complexity == "median" { 1 } else if $s.complexity == "n/a" { 1 } else { 0 }
      $total = $total + $cx_score

      if $total >= 6 { "Senior" } else if $total >= 3 { "Mid" } else { "Junior" }
    }
    { author: $s.author, commits: $s.commits, hygiene: $s.hygiene, survival: $s.survival, self_fix: $s.self_fix, complexity: $s.complexity, role: $s.role, level: $level }
  })

  # ── Output ──
  let output = ($final | sort-by commits --reverse | select author level role hygiene survival self_fix complexity commits)
  print ($output | table -e)

  # Fat Tony quote
  let seniors = ($final | where level == "Senior" | length)
  let juniors = ($final | where level == "Junior" | length)
  let bots = ($final | where role == "Bot" | length)
  let uncertain = ($final | where level == "Uncertain" | length)
  if $bots > 2 {
    print $"\n  Fat Tony: \"($bots) bots. That's not automation — that's a robot union.\""
  } else if $juniors > $seniors and $seniors > 0 {
    print "\n  Fat Tony: \"More juniors than seniors. Someone's doing a lot of code review — or nobody is.\""
  } else if $uncertain > ($final | length) / 2 {
    print "\n  Fat Tony: \"Half these people barely showed up. Hard to judge someone from the doorway.\""
  } else if $seniors >= 3 {
    print "\n  Fat Tony: \"Three seniors or more. Either the talent's real, or everyone's been around long enough that survival looks like skill.\""
  }
}

def baseline-commit-style [records: table] {
  print "### 5. Commit Message Style"
  print "(patterns: conventional commits, gitmoji, casing, length)"
  if ($records | is-empty) { print "  No commit data found."; return }

  # Get unique commit subjects (one per hash)
  let subjects = ($records | uniq-by hash | select hash author subject)
  let total = ($subjects | length)

  # ── Conventional Commits detection ──
  # Pattern: type(scope): description  OR  type: description
  let conventional = ($subjects | where {|r| $r.subject =~ '^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\(.+\))?!?:\s' })
  let conv_count = ($conventional | length)
  let conv_pct = if $total > 0 { ($conv_count * 100) / $total } else { 0 }

  # ── Gitmoji detection ──
  # Common gitmoji patterns: emoji at start (unicode or :shortcode:)
  let gitmoji = ($subjects | where {|r| $r.subject =~ '^\p{Emoji_Presentation}' or $r.subject =~ '^:[a-z_]+:\s' })
  let gitmoji_count = ($gitmoji | length)
  let gitmoji_pct = if $total > 0 { ($gitmoji_count * 100) / $total } else { 0 }

  # ── Casing analysis ──
  let lowercase_start = ($subjects | where {|r| $r.subject =~ '^[a-z]' } | length)
  let uppercase_start = ($subjects | where {|r| $r.subject =~ '^[A-Z]' } | length)
  let casing = if $uppercase_start > ($total * 3 / 4) { "Uppercase" } else if $lowercase_start > ($total * 3 / 4) { "lowercase" } else { "Mixed" }

  # ── Length analysis ──
  let lengths = ($subjects | each {|r| $r.subject | str length })
  let avg_len = if ($lengths | is-empty) { 0 } else { $lengths | math avg | math round }
  let too_short = ($lengths | where $it < 10 | length)
  let too_long = ($lengths | where $it > 72 | length)

  # ── Imperative mood check (heuristic: starts with past tense -ed) ──
  let past_tense = ($subjects | where {|r| $r.subject =~ '(?i)^(added|fixed|updated|removed|changed|created|implemented|deleted|moved|renamed|merged|resolved|improved|refactored|cleaned)\b' } | length)
  let imperative = ($subjects | where {|r| $r.subject =~ '(?i)^(add|fix|update|remove|change|create|implement|delete|move|rename|merge|resolve|improve|refactor|clean)\b' } | length)
  let mood = if $imperative > ($past_tense * 2) { "Imperative ✓" } else if $past_tense > ($imperative * 2) { "Past tense" } else { "Mixed" }

  # ── Repo-level summary ──
  let style = if $conv_pct > 60 { "Conventional Commits"
  } else if $gitmoji_pct > 30 { "Gitmoji"
  } else if $conv_pct > 20 { "Partial Conventional Commits"
  } else { "Freeform" }

  let conv_pct_r = ($conv_pct | math round)
  let gitmoji_pct_r = ($gitmoji_pct | math round)
  print $"\n  Dominant style: ($style)"
  print $"  Conventional Commits: ($conv_count)/($total) \(($conv_pct_r)%\)"
  print $"  Gitmoji: ($gitmoji_count)/($total) \(($gitmoji_pct_r)%\)"
  print $"  Casing: ($casing) | Mood: ($mood)"
  let short_label = "Too short (<10)"
  let long_label = "Too long (>72)"
  print $"  Avg length: ($avg_len) chars | ($short_label): ($too_short) | ($long_label): ($too_long)"

  # ── Per-author breakdown (top 15 by commits) ──
  let author_styles = ($subjects | group-by author | items {|name, rows|
    let n = ($rows | length)
    let cc = ($rows | where {|r| $r.subject =~ '^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\(.+\))?!?:\s' } | length)
    let gm = ($rows | where {|r| $r.subject =~ '^\p{Emoji_Presentation}' or $r.subject =~ '^:[a-z_]+:\s' } | length)
    let al = ($rows | each {|r| $r.subject | str length } | math avg | math round)
    let author_style = if $n < 5 { "too few" } else if ($cc * 100 / $n) > 60 { "conventional" } else if ($gm * 100 / $n) > 30 { "gitmoji" } else { "freeform" }
    { author: $name, commits: $n, style: $author_style, conv_pct: (if $n > 0 { $cc * 100 / $n } else { 0 }), avg_len: $al }
  } | sort-by commits --reverse | first ([$subjects | get author | uniq | length, 15] | math min))

  print "\n  Per-author:"
  print ($author_styles | table -e)

  # Fat Tony quote
  if $conv_pct > 80 {
    print "\n  Fat Tony: \"Conventional commits at 80%+. Someone enforced discipline. I respect that — it's like a well-run book.\""
  } else if $style == "Freeform" and $casing == "Mixed" {
    print "\n  Fat Tony: \"No convention, mixed casing, every commit message is a snowflake. This team communicates through vibes.\""
  } else if $too_long > ($total / 4) {
    print "\n  Fat Tony: \"A quarter of your commits read like diary entries. Subject line, not a memoir.\""
  } else if $gitmoji_pct > 50 {
    print "\n  Fat Tony: \"Half your commits start with emoji. Either this team is very organized about it, or someone discovered the emoji keyboard.\""
  }
}

def baseline-trouble [records: table] {
  print "### 6. Trouble Hotspots"
  print "(multi-signal: thrashing, micro-commits, rewrite churn, crisis clustering, keywords)"
  if ($records | is-empty) { print "  No commit data found."; return }

  let thrash = (signal-thrashing $records)
  let micro = (signal-micro-commits $records)
  let rewrite = (signal-churn-ratio $records)
  let crisis = (signal-crisis-clustering $records)
  let keywords = (signal-keywords $records)

  # Collect all files seen by any signal
  let all_files = ([$thrash.file $micro.file $rewrite.file $crisis.file $keywords.file] | flatten | uniq)

  # Build composite score per file
  let scored = ($all_files | each {|f|
    let t = (try { $thrash | where file == $f | get 0.thrash_count } catch { 0 })
    let m = (try { $micro | where file == $f | get 0.micro_count } catch { 0 })
    let r_pct = (try { $rewrite | where file == $f | get 0.rewrite_pct } catch { 0 })
    let r = if $r_pct > 50 { ($r_pct / 25) } else { 0 }
    let c = (try { $crisis | where file == $f | get 0.crisis_score } catch { 0 })
    let k = (try { $keywords | where file == $f | get 0.keyword_count } catch { 0 })
    let score = ($t * 3) + ($m * 2) + ($r * 1) + ($c * 5) + ($k * 1)
    { file: $f, trouble_score: $score, thrash: $t, micro: $m, rewrite: $r, crisis: $c, keyword: $k }
  } | where trouble_score > 0 | sort-by trouble_score --reverse)

  if ($scored | is-empty) {
    print "  No trouble hotspots detected."
  } else {
    # Add top authors per file
    let top = ($scored | first 20 | each {|row|
      let authors = ($records | where file == $row.file | get author | sort | uniq --count | sort-by count --reverse | first 3 | get value | str join ", ")
      $row | insert top_authors $authors
    })
    print ($top | table -e)
  }
}

def baseline-velocity [] {
  print "### 7. Velocity (commits per month, all time)"
  print (git log --format="%ad" --date=format:"%Y-%m" --no-merges
    | lines
    | sort
    | uniq --count
    | rename count month
    | table -e)
}

def baseline-crosswalk [since: string, records: table] {
  print "### 8. Risk Crosswalk (churn ∩ trouble)"
  let churn = (git log --format="" --name-only $"--since=($since)"
    | lines | where ($it | str trim) != "" | sort | uniq --count | sort-by count --reverse | first 40)
  let churn_files = ($churn | get value)

  if ($records | is-empty) { print "  No data."; return }
  let thrash = (signal-thrashing $records)
  let micro = (signal-micro-commits $records)
  let crisis = (signal-crisis-clustering $records)
  let keywords = (signal-keywords $records)
  let trouble_files = ([$thrash.file $micro.file $crisis.file $keywords.file] | flatten | uniq)

  let overlap = ($churn | where {|r| $r.value in $trouble_files })
  if ($overlap | is-empty) {
    print "  No overlap between top churn and trouble-flagged files."
  } else {
    print "  Files in BOTH top churn and trouble signals = highest risk:"
    print ($overlap | table -e)
  }
}

# ── Phase 2: Investigations ───────────────────────────────────

def "main investigate" [name: string, ...args: string] {
  match $name {
    "fix-chains" => { inv-fix-chains ($args | get 0? | default "") },
    "knowledge-islands" => { inv-knowledge-islands ($args | get 0? | default "") },
    "commit-culture" => { inv-commit-culture },
    "temporal-coupling" => { inv-temporal-coupling },
    "test-cochange" => { inv-test-cochange ($args | get 0? | default "") ($args | get 1? | default "") },
    "time-shift" => { inv-time-shift },
    "commit-size" => { inv-commit-size },
    "sleeping-dragons" => { inv-sleeping-dragons ($args | get 0? | default "") },
    "binary-archaeology" => { inv-binary-archaeology },
    "complexity" => { inv-complexity ($args | get 0? | default ".") },
    "dep-health" => { inv-dep-health },
    "generated-ratio" => { inv-generated-ratio },
    "author-dynamics" => { inv-author-dynamics ($args | get 0? | default "2 years ago") },
    "frozen-deps" => { inv-frozen-deps ($args | get 0? | default "12") },
    "tooling-archaeology" => { inv-tooling-archaeology },
    _ => { print $"Unknown investigation: ($name). Available: fix-chains, knowledge-islands, commit-culture, temporal-coupling, test-cochange, time-shift, commit-size, sleeping-dragons, binary-archaeology, complexity, dep-health, generated-ratio, author-dynamics, frozen-deps, tooling-archaeology" }
  }
}

def inv-fix-chains [file: string] {
  print $"### Fix-the-Fix Chains: ($file)"
  if $file == "" { print "Usage: investigate fix-chains <file>"; return }
  print "Fix commits touching this file:"
  git log -i -E --grep="fix|bug|broken|patch" --format="%H %ad %s" --date=short -- $file | lines | each {|l| print $"  ($l)" }
}

def inv-knowledge-islands [dir: string] {
  print $"### Knowledge Islands: ($dir)"
  if $dir == "" { print "Usage: investigate knowledge-islands <directory>"; return }
  print "Author concentration:"
  print (git log --format="%aN" -- $"($dir)/"
    | lines | sort | uniq --count | sort-by count --reverse | table -e)
  print "\nStill active (last 6 months)?"
  let all_authors = (git log --format="%aN" -- $"($dir)/" | lines | uniq)
  let active = (git log --format="%aN" --since="6 months ago" | lines | uniq)
  print ($all_authors | each {|a|
    let status = if ($a in $active) { "✓ active" } else { "✗ gone" }
    { author: $a, status: $status }
  } | table -e)
}

def inv-commit-culture [] {
  print "### Commit Culture Analysis"
  # Parse numstat: collect {author, added, removed} rows, then aggregate
  let raw = (git log --format="AUTHOR:%aN" --numstat --no-merges --since="1 year ago" | lines)
  mut author = ""
  mut rows: list<record<author: string, added: int, removed: int, is_commit: bool>> = []
  for line in $raw {
    if ($line | str starts-with "AUTHOR:") {
      $author = ($line | str substring 7..)
      $rows = ($rows | append { author: $author, added: 0, removed: 0, is_commit: true })
    } else if ($line | str trim) != "" {
      let parts = ($line | split row "\t")
      if ($parts | length) >= 3 {
        let added = (try { $parts.0 | into int } catch { 0 })
        let removed = (try { $parts.1 | into int } catch { 0 })
        $rows = ($rows | append { author: $author, added: $added, removed: $removed, is_commit: false })
      }
    }
  }
  # Aggregate: commits = count of is_commit rows, lines = sum of added+removed
  let commit_counts = ($rows | where is_commit | group-by author | items {|name, r| { author: $name, commits: ($r | length) }} )
  let line_sums = ($rows | where (not $it.is_commit) | each {|r| { author: $r.author, lines: ($r.added + $r.removed) }} | group-by author | items {|name, r| { author: $name, lines: ($r | get lines | math sum) }})
  print ($commit_counts | each {|c|
    let l = ($line_sums | where author == $c.author | get -o 0.lines | default 0)
    let avg = if $c.commits > 0 { ($l / $c.commits) } else { 0 }
    { author: $c.author, commits: $c.commits, lines: $l, avg_per_commit: $avg }
  } | sort-by avg_per_commit --reverse | table -e)
}

def inv-temporal-coupling [] {
  print "### Temporal Coupling"
  print "Files that change together (co-change > 3 times, last year):"
  # Use git log to get commit file groups, then find pairs
  # This is expensive — we do it in a simplified way
  let commit_files = (git log --pretty="format:COMMIT" --name-only --no-merges --since="1 year ago"
    | lines
    | reduce --fold { current: [], groups: [] } {|line, acc|
      if $line == "COMMIT" {
        if ($acc.current | is-not-empty) {
          { current: [], groups: ($acc.groups | append [$acc.current]) }
        } else {
          { current: [], groups: $acc.groups }
        }
      } else if ($line | str trim) != "" {
        { current: ($acc.current | append $line), groups: $acc.groups }
      } else {
        $acc
      }
    })
  # Collect final group
  let groups = if ($commit_files.current | is-not-empty) {
    $commit_files.groups | append [$commit_files.current]
  } else {
    $commit_files.groups
  }
  # Count pairs (limit to commits with ≤ 10 files to avoid noise)
  # Flatten all pairs into a list, then group-count
  let all_pairs = ($groups
    | where {|g| ($g | length) <= 10 and ($g | length) >= 2 }
    | each {|group|
      let files = ($group | sort)
      let n = ($files | length)
      0..($n - 2) | each {|i|
        ($i + 1)..($n - 1) | each {|j|
          $"($files | get $i)|($files | get $j)"
        }
      } | flatten
    }
    | flatten)
  print ($all_pairs | sort | uniq --count | sort-by count --reverse | where count > 3 | first 20 | each {|r|
    let parts = ($r.value | split row "|")
    { count: $r.count, file_a: ($parts | get 0), file_b: ($parts | get 1) }
  } | table -e)
}

def inv-test-cochange [source: string, test: string] {
  print "### Test Co-Change"
  if $source == "" or $test == "" { print "Usage: investigate test-cochange <source-file> <test-file>"; return }
  let hashes = (git log --format="%H" -- $source | lines)
  mut with_test = 0
  mut without_test = 0
  for hash in $hashes {
    let files = (git diff-tree --no-commit-id --name-only -r $hash | lines)
    if ($test in $files) { $with_test += 1 } else { $without_test += 1 }
  }
  print $"  Source changes with test:    ($with_test)"
  print $"  Source changes without test: ($without_test)"
  let total = $with_test + $without_test
  if $total > 0 {
    let pct = (($with_test * 100) / $total)
    print $"  Test co-change rate: ($pct)%"
  }
}

def inv-time-shift [] {
  print "### Time-of-Day Shift"
  print "Last 3 months:"
  print (git log --format="%ad" --date=format:"%H" --since="3 months ago" --no-merges
    | lines | sort | uniq --count | rename count hour | sort-by hour | table -e)

  print "\n6-12 months ago:"
  print (git log --format="%ad" --date=format:"%H" --after="12 months ago" --before="6 months ago" --no-merges
    | lines | sort | uniq --count | rename count hour | sort-by hour | table -e)
}

def inv-commit-size [] {
  print "### Commit Size Anomalies"
  let crisis_raw = (git log -i -E --grep="fix|hotfix|revert|emergency|urgent" --format="" --numstat --no-merges | lines)
  let normal_raw = (git log -i -Ev --grep="fix|hotfix|revert|emergency|urgent" --format="" --numstat --no-merges | lines)

  let crisis_lines = ($crisis_raw | where ($it | str trim) != "" | each {|l|
    let parts = ($l | split row "\t")
    if ($parts | length) >= 3 { (try { $parts.0 | into int } catch { 0 }) + (try { $parts.1 | into int } catch { 0 }) } else { 0 }
  } | where $it > 0)

  let normal_lines = ($normal_raw | where ($it | str trim) != "" | each {|l|
    let parts = ($l | split row "\t")
    if ($parts | length) >= 3 { (try { $parts.0 | into int } catch { 0 }) + (try { $parts.1 | into int } catch { 0 }) } else { 0 }
  } | where $it > 0)

  print $"  Crisis commits: avg ($crisis_lines | math avg | math round) lines \(n=($crisis_lines | length))"
  print $"  Normal commits: avg ($normal_lines | math avg | math round) lines \(n=($normal_lines | length))"
}

def inv-sleeping-dragons [file: string] {
  print $"### Sleeping Dragons: ($file)"
  if $file == "" { print "Usage: investigate sleeping-dragons <file>"; return }
  print "Modification timeline:"
  print (git log --format="%ad" --date=format:"%Y-%m" -- $file
    | lines | sort | uniq --count | rename count month | table -e)
  print "\nRecent activity:"
  git log --format="%aN %ad %s" --date=short -- $file | lines | first 10 | each {|l| print $"  ($l)" }
}

def inv-binary-archaeology [] {
  print "### Binary Archaeology"
  print "Largest blobs in git history:"
  let blobs = (git rev-list --objects --all
    | git cat-file --batch-check='%(objecttype) %(objectname) %(objectsize) %(rest)'
    | lines
    | where ($it | str starts-with "blob")
    | parse "{type} {hash} {size} {path}"
    | into int size
    | sort-by size --reverse
    | first 20)
  print ($blobs | select path size | each {|r| { path: $r.path, size_mb: (($r.size / 1048576.0) | math round --precision 2) }} | table -e)

  print "\n.git vs working tree:"
  let git_size = (du .git | get 0.apparent)
  let total_size = (du . | get 0.apparent)
  print $"  .git:         ($git_size)"
  print $"  working tree: ($total_size)"

  let lfs_count = (try { git lfs ls-files | lines | length } catch { 0 })
  print $"\nLFS files: ($lfs_count)"
}

def inv-complexity [dir: string] {
  print $"### Complexity Hotspots: ($dir)"
  if (which scc | is-not-empty) {
    run-external "scc" "--by-file" "--sort-by" "complexity" $dir
  } else if (which nix | is-not-empty) {
    run-external "nix" "shell" "nixpkgs#scc" "--command" "scc" "--by-file" "--sort-by" "complexity" $dir
  } else {
    print "⚠ scc not available (install: nix shell nixpkgs#scc)"
  }
}

def inv-dep-health [] {
  print "### Dependency Health"
  # Detect ecosystems
  if ("requirements.txt" | path exists) or ("pyproject.toml" | path exists) or ("setup.py" | path exists) {
    print "\n**Python:**"
    if (which pip-audit | is-not-empty) {
      run-external "pip-audit"
    } else if (which nix | is-not-empty) {
      if ("requirements.txt" | path exists) {
        run-external "nix" "shell" "nixpkgs#pip-audit" "--command" "pip-audit" "-r" "requirements.txt"
      } else {
        print "  pip-audit available via nix but no requirements.txt found"
      }
    } else {
      print "  ⚠ pip-audit not available"
    }
  }
  if ("package.json" | path exists) {
    print "\n**Node.js:**"
    if (which npm | is-not-empty) {
      print (run-external "npm" "audit" "--json" | from json | get -o metadata | table -e)
    } else {
      print "  ⚠ npm not available"
    }
  }
  if ("Cargo.toml" | path exists) {
    print "\n**Rust:**"
    if (which cargo-audit | is-not-empty) {
      run-external "cargo-audit" "audit"
    } else if (which nix | is-not-empty) {
      run-external "nix" "shell" "nixpkgs#cargo-audit" "--command" "cargo-audit" "audit"
    } else {
      print "  ⚠ cargo-audit not available"
    }
  }
  if ("go.mod" | path exists) {
    print "\n**Go:**"
    if (which govulncheck | is-not-empty) {
      run-external "govulncheck" "./..."
    } else {
      print "  ⚠ govulncheck not available"
    }
  }

  print "\nLockfile ages:"
  for lockfile in ["package-lock.json" "yarn.lock" "Cargo.lock" "poetry.lock" "requirements.txt" "go.sum" "pnpm-lock.yaml"] {
    if ($lockfile | path exists) {
      let age = (git log -1 --format="%ar" -- $lockfile | str trim)
      print $"  ($lockfile): last updated ($age)"
    }
  }
}

def inv-generated-ratio [] {
  print "### Generated Code Ratio"
  print "\nFull repo:"
  if (which scc | is-not-empty) {
    run-external "scc" "--no-cocomo"
    print "\nCode only (excluding vendor/node_modules/dist/.venv/build/generated):"
    run-external "scc" "--no-cocomo" "--exclude-dir=vendor,node_modules,dist,.venv,__pycache__,build,generated"
  } else if (which nix | is-not-empty) {
    run-external "nix" "shell" "nixpkgs#scc" "--command" "scc" "--no-cocomo"
    print "\nCode only:"
    run-external "nix" "shell" "nixpkgs#scc" "--command" "scc" "--no-cocomo" "--exclude-dir=vendor,node_modules,dist,.venv,__pycache__,build,generated"
  } else {
    print "⚠ scc not available"
  }

  print "\nNon-source file changes (last year):"
  let total = (git log --format="" --name-only --since="1 year ago" | lines | where ($it | str trim) != "" | length)
  let nonsrc = (git log --format="" --name-only --since="1 year ago" | lines | where {|l| $l =~ '\.(json|xml|csv|sql|lock)$'} | length)
  print $"  ($nonsrc) / ($total) file changes are non-source \(($nonsrc * 100 / ([$total 1] | math max))%)"
}

# Helper: aggregate commit-file-records to author/directory/month level
# dir_depth controls directory extraction depth (default 3)
def author-dir-monthly [records: table, dir_depth: int = 3]: nothing -> table {
  let min_commits = 5
  # Filter to authors with >= min_commits
  let author_counts = ($records | get author | sort | uniq --count | where count >= $min_commits)
  let active_authors = ($author_counts | get value)
  let filtered = ($records | where {|r| $r.author in $active_authors })

  $filtered | each {|r|
    let parts = ($r.file | split row "/")
    let dir = if ($parts | length) > $dir_depth {
      $parts | first $dir_depth | str join "/"
    } else if ($parts | length) > 1 {
      $parts | first (($parts | length) - 1) | str join "/"
    } else {
      "."
    }
    let month = ($r.date | str substring 0..7)
    { author: $r.author, dir: $dir, month: $month, file: $r.file, lines: ($r.added + $r.removed) }
  } | group-by {|r| $"($r.author)|($r.dir)|($r.month)" }
    | items {|key, rows|
      let parts = ($key | split row "|")
      {
        author: ($parts | get 0),
        dir: ($parts | get 1),
        month: ($parts | get 2),
        commits: ($rows | length),
        files_touched: ($rows | get file | uniq | length),
        lines: ($rows | get lines | math sum)
      }
    }
}

def inv-author-dynamics [since: string = "2 years ago"] {
  print "### Author Dynamics\n"
  let records = (extract-commit-file-records $since)
  if ($records | is-empty) { print "  No commit data found."; return }
  let adm = (author-dir-monthly $records)
  if ($adm | is-empty) { print "  No data after aggregation."; return }

  # ── Section 1: Succession Map ──
  print "**1. Succession Map** — Who replaced whom?\n"
  # For each directory, find dominant author per month
  let dir_months = ($adm | group-by {|r| $"($r.dir)|($r.month)" }
    | items {|key, rows|
      let parts = ($key | split row "|")
      let sorted = ($rows | sort-by commits --reverse)
      { dir: ($parts | get 0), month: ($parts | get 1), dominant: ($sorted | get 0.author), commits: ($sorted | get 0.commits) }
    } | sort-by dir month)

  let dirs = ($dir_months | get dir | uniq)
  mut successions: list<record<directory: string, from_author: string, last_active: string, to_author: string, first_active: string, overlap_months: int>> = []
  for d in $dirs {
    let timeline = ($dir_months | where dir == $d | sort-by month)
    if ($timeline | length) < 3 { continue }
    # Detect dominance transitions: consecutive runs of the same author
    mut runs: list<record<author: string, start: string, end: string, months: int>> = []
    mut cur_author = ($timeline | get 0.dominant)
    mut cur_start = ($timeline | get 0.month)
    mut cur_count = 1
    for entry in ($timeline | skip 1) {
      if $entry.dominant == $cur_author {
        $cur_count += 1
      } else {
        $runs = ($runs | append { author: $cur_author, start: $cur_start, end: $entry.month, months: $cur_count })
        $cur_author = $entry.dominant
        $cur_start = $entry.month
        $cur_count = 1
      }
    }
    let last_month = ($timeline | last | get month)
    $runs = ($runs | append { author: $cur_author, start: $cur_start, end: $last_month, months: $cur_count })

    # Find succession pairs (runs of 2+ months each)
    if ($runs | length) >= 2 {
      let run_pairs = ($runs | where months >= 2 | window 2)
      for pair in $run_pairs {
        let from = ($pair | get 0)
        let to = ($pair | get 1)
        if $from.author != $to.author {
          # Check if from_author is still active in the dir after transition
          let from_after = ($adm | where dir == $d and author == $from.author and month >= $to.start | length)
          $successions = ($successions | append {
            directory: $d,
            from_author: $from.author,
            last_active: $from.end,
            to_author: $to.author,
            first_active: $to.start,
            overlap_months: $from_after
          })
        }
      }
    }
  }
  if ($successions | is-empty) {
    print "  No clear successions detected."
  } else {
    print ($successions | sort-by directory | table -e)
  }

  # ── Section 2: Collaboration Clusters ──
  print "\n**2. Collaboration Clusters** — Who works together?\n"
  # For each (dir, month), collect active authors, build co-occurrence pairs
  let dir_month_authors = ($adm | group-by {|r| $"($r.dir)|($r.month)" }
    | items {|key, rows| { key: $key, authors: ($rows | get author | uniq | sort) } }
    | where {|r| ($r.authors | length) >= 2 })

  mut pair_counts: list<record<pair: string, count: int, dirs: string>> = []
  mut pair_map: list<record<pair: string, dir: string>> = []
  for entry in $dir_month_authors {
    let auths = $entry.authors
    let n = ($auths | length)
    let dir = ($entry.key | split row "|" | get 0)
    for i in 0..($n - 2) {
      for j in ($i + 1)..($n - 1) {
        let pair_key = $"($auths | get $i)|($auths | get $j)"
        $pair_map = ($pair_map | append { pair: $pair_key, dir: $dir })
      }
    }
  }
  if ($pair_map | is-not-empty) {
    let collab = ($pair_map | group-by pair | items {|p, rows|
      let parts = ($p | split row "|")
      let top_dirs = ($rows | get dir | sort | uniq --count | sort-by count --reverse | first 3 | get value | str join ", ")
      { author_a: ($parts | get 0), author_b: ($parts | get 1), shared_dir_months: ($rows | length), top_directories: $top_dirs }
    } | sort-by shared_dir_months --reverse | first 15)
    print ($collab | table -e)
  } else {
    print "  No collaboration clusters detected."
  }

  # ── Section 3: Territorial Splits ──
  print "\n**3. Territorial Splits** — Who works on independent parts?\n"
  let author_dirs = ($adm | group-by author | items {|a, rows| { author: $a, dirs: ($rows | get dir | uniq) } })
  let authors = ($author_dirs | get author)
  let n_auth = ($authors | length)
  mut territories: list<record<author_a: string, author_b: string, overlap: float, a_exclusive: string, b_exclusive: string>> = []
  if $n_auth >= 2 {
    for i in 0..($n_auth - 2) {
      for j in ($i + 1)..($n_auth - 1) {
        let a = ($author_dirs | get $i)
        let b = ($author_dirs | get $j)
        let a_set = $a.dirs
        let b_set = $b.dirs
        let intersection = ($a_set | where {|d| $d in $b_set } | length)
        let union = ($a_set | append $b_set | uniq | length)
        let jaccard = if $union > 0 { ($intersection * 100) / $union } else { 0 }
        if $jaccard < 15 {
          let a_excl = ($a_set | where {|d| $d not-in $b_set } | first 3 | str join ", ")
          let b_excl = ($b_set | where {|d| $d not-in $a_set } | first 3 | str join ", ")
          $territories = ($territories | append {
            author_a: $a.author,
            author_b: $b.author,
            overlap: $jaccard,
            a_exclusive: $a_excl,
            b_exclusive: $b_excl
          })
        }
      }
    }
  }
  if ($territories | is-empty) {
    print "  No strong territorial splits detected."
  } else {
    print ($territories | sort-by overlap | first 15 | table -e)
  }

  # ── Section 4: Ramp-Up Curves ──
  print "\n**4. Ramp-Up Curves** — How fast do new authors expand?\n"
  let author_first = ($adm | group-by author | items {|a, rows| { author: $a, first_month: ($rows | get month | sort | first) } })
  let ramp = ($adm | each {|r|
    let first = ($author_first | where author == $r.author | get 0.first_month)
    { author: $r.author, month: $r.month, first_month: $first, dir: $r.dir, commits: $r.commits, files_touched: $r.files_touched }
  })
  # Per author: monthly cumulative stats from their first month
  let authors_to_show = ($author_first | sort-by first_month --reverse | first 10 | get author)
  mut curves: list<record<author: string, first_month: string, month: string, cum_dirs: int, cum_commits: int, cum_files: int>> = []
  for a in $authors_to_show {
    let author_data = ($ramp | where author == $a | sort-by month)
    let months = ($author_data | get month | uniq | sort)
    mut cum_dirs: list<string> = []
    mut cum_commits = 0
    mut cum_files = 0
    for m in $months {
      let month_data = ($author_data | where month == $m)
      let new_dirs = ($month_data | get dir | uniq)
      for d in $new_dirs {
        if $d not-in $cum_dirs { $cum_dirs = ($cum_dirs | append $d) }
      }
      $cum_commits += ($month_data | get commits | math sum)
      $cum_files += ($month_data | get files_touched | math sum)
      let first = ($author_first | where author == $a | get 0.first_month)
      $curves = ($curves | append {
        author: $a,
        first_month: $first,
        month: $m,
        cum_dirs: ($cum_dirs | length),
        cum_commits: $cum_commits,
        cum_files: $cum_files
      })
    }
  }
  if ($curves | is-empty) {
    print "  No ramp-up data available."
  } else {
    print ($curves | table -e)
  }
}

def inv-frozen-deps [stale_months: string = "12"] {
  print "### Frozen Dependencies — Load-Bearing Walls\n"
  let months = (try { $stale_months | into int } catch { 12 })
  let cutoff_date = ((date now) - ($months * 30day) | format date "%Y-%m-%d")

  # Detect language by file extensions present
  let java_count = (try { glob "**/*.java" | length } catch { 0 })
  let ts_count = (try { glob "**/*.ts" | length } catch { 0 })
  let py_count = (try { glob "**/*.py" | length } catch { 0 })
  let js_count = (try { glob "**/*.js" | length } catch { 0 })

  print $"Scanning for high fan-in files not touched since ($cutoff_date)...\n"

  # Build import counts per file using grep across the dominant language
  mut import_data: list<record<file: string, fan_in: int>> = []

  if $java_count > 20 {
    print "**Java imports:**"
    # Count how many files import each package
    let raw = (git grep -h "^import " -- "*.java" | lines
      | where ($it | str trim) != ""
      | each {|l| $l | str replace "import " "" | str replace "static " "" | str replace ";" "" | str trim }
      | each {|imp|
        # Extract the class path (everything up to the last dot = package, but keep full path)
        $imp
      })
    # Group by imported class, count occurrences
    let counts = ($raw | sort | uniq --count | sort-by count --reverse | first 100)

    # For each top import, find the actual file and check its last commit
    mut results: list<record<imported_as: string, fan_in: int, file: string, last_commit: string, born: string, lines: int>> = []
    for entry in ($counts | first 40) {
      let imp = $entry.value
      let count = $entry.count
      # Convert import path to file path: com.foo.Bar -> com/foo/Bar.java
      let fpath = ($imp | str replace --all "." "/") + ".java"
      # Check if file exists
      let found = (glob $"**/$fpath" | first)
      if $found != null {
        let last = (try { git log -1 --format="%Y-%m-%d" -- $found | str trim } catch { "unknown" })
        let born = (try { git log --diff-filter=A --format="%Y-%m-%d" -- $found | lines | last | str trim } catch { "unknown" })
        let loc = (try { open $found | lines | length } catch { 0 })
        $results = ($results | append { imported_as: $imp, fan_in: $count, file: $found, last_commit: $last, born: $born, lines: $loc })
      }
    }
    # Filter to stale files (not touched since cutoff)
    let stale = ($results | where {|r| $r.last_commit < $cutoff_date and $r.fan_in >= 5 })
    let active = ($results | where {|r| $r.last_commit >= $cutoff_date and $r.fan_in >= 20 })

    if ($stale | is-not-empty) {
      print $"\nFrozen high fan-in files \(not touched since ($cutoff_date)):"
      print ($stale | sort-by fan_in --reverse | first 20 | table -e)
    } else {
      print "\n  No frozen high fan-in Java files found."
    }

    if ($active | is-not-empty) {
      print $"\nActive load-bearing files \(still maintained, fan-in >= 20):"
      print ($active | sort-by fan_in --reverse | first 15 | table -e)
    }
  }

  if $ts_count > 20 or $js_count > 20 {
    print "\n**TypeScript/JavaScript imports:**"
    let exts = if $ts_count > $js_count { "*.ts" } else { "*.js" }
    # Count from/require patterns
    let raw_imports = (try {
      git grep -h "from ['\"]" -- $exts | lines
        | each {|l| $l | parse -r "from ['\"](?P<path>[^'\"]+)['\"]" | get 0?.path? | default "" }
        | where $it != "" and ($it | str starts-with ".")  # only relative imports
    } catch { [] })

    if ($raw_imports | is-not-empty) {
      let counts = ($raw_imports | sort | uniq --count | sort-by count --reverse | first 30)
      print ($counts | each {|r| { import_path: $r.value, fan_in: $r.count }} | table -e)
    } else {
      print "  No relative imports found."
    }
  }

  if $py_count > 20 {
    print "\n**Python imports:**"
    let raw_imports = (try {
      git grep -h "^from " -- "*.py" | lines
        | each {|l| $l | parse -r "^from (?P<mod>[^ ]+) import" | get 0?.mod? | default "" }
        | where $it != "" and not ($it | str starts-with ".")
    } catch { [] })

    if ($raw_imports | is-not-empty) {
      let counts = ($raw_imports | sort | uniq --count | sort-by count --reverse | first 30)
      print ($counts | each {|r| { module: $r.value, fan_in: $r.count }} | table -e)
    } else {
      print "  No imports found."
    }
  }

  # Section 2: Ancient files still alive
  print "\n**Ancient files still in HEAD:**"
  let old_files_raw = (git log --diff-filter=A --format="%ad %s" --date=format:"%Y" --name-only --all | lines)
  mut current_year = ""
  mut ancient: list<record<file: string, born_year: string>> = []
  for line in $old_files_raw {
    if ($line =~ '^\d{4} ') {
      $current_year = ($line | str substring 0..4)
    } else if ($line | str trim) != "" and $current_year != "" {
      let yr = (try { $current_year | into int } catch { 9999 })
      if $yr <= 2015 {
        let f = ($line | str trim)
        if ($f | path exists) {
          $ancient = ($ancient | append { file: $f, born_year: $current_year })
        }
      }
    }
  }
  if ($ancient | is-not-empty) {
    let by_year = ($ancient | get born_year | sort | uniq --count | sort-by value)
    print "Files born before 2016 still in HEAD:"
    print ($by_year | each {|r| { year: $r.value, files_alive: $r.count }} | table -e)
  } else {
    print "  No ancient files found (repo may be younger than 2016)."
  }
}

def inv-tooling-archaeology [] {
  print "### Tooling Archaeology\n"

  # Gather all tooling config files
  let tooling_patterns = [
    "pyproject.toml" "setup.py" "setup.cfg" "requirements*.txt" "Pipfile" "poetry.lock" "Pipfile.lock" "uv.lock" "pdm.lock"
    "package.json" "package-lock.json" "yarn.lock" "pnpm-lock.yaml" "bun.lockb"
    "Cargo.toml" "Cargo.lock" "go.mod" "go.sum" "Gemfile" "Gemfile.lock"
    "pom.xml" "build.gradle" "build.gradle.kts" "build.sbt" "gradle.lockfile"
    "*.csproj" "*.sln" "packages.lock.json" "composer.json" "composer.lock" "mix.exs" "mix.lock"
    ".mise.toml" ".tool-versions" "flake.nix" "shell.nix" ".envrc"
    "Dockerfile" "Dockerfile.*" "docker-compose.yml" "docker-compose.yaml" "compose.yml" "compose.yaml"
    ".devcontainer/devcontainer.json" ".editorconfig" "Makefile" "justfile" "Taskfile.yml"
    ".mailmap" ".gitattributes" ".pre-commit-config.yaml" "lefthook.yml"
    ".github/workflows/*.yml" ".github/workflows/*.yaml" ".gitlab-ci.yml" "Jenkinsfile"
    ".circleci/config.yml" ".travis.yml" "azure-pipelines.yml" ".buildkite/pipeline.yml"
    "*.tf" "Pulumi.yaml" "Procfile" "vercel.json" "netlify.toml" "fly.toml" "serverless.yml"
    "Chart.yaml" ".drone.yml"
  ]

  let all_files = ($tooling_patterns | each {|p| try { glob $p } catch { [] } } | flatten | uniq)
  if ($all_files | is-empty) { print "  No tooling config files found."; return }

  # ── Sub-analysis 1: Timeline Reconstruction ──
  print "**1. Timeline Reconstruction** — chronological tooling changes\n"
  mut timeline: list<record<date: string, author: string, action: string, file: string, subject: string>> = []

  for f in $all_files {
    let log_lines = (try {
      git log --format="%aI|%aN|%s" --diff-filter=ADRC -- $f | lines
    } catch { [] })
    for line in $log_lines {
      let parts = ($line | split row "|")
      if ($parts | length) >= 3 {
        # Detect action from diff-filter by checking if file existed before
        let action = "modified"
        $timeline = ($timeline | append {
          date: ($parts | get 0 | str substring 0..10),
          author: ($parts | get 1),
          action: $action,
          file: ($f | str replace "./" ""),
          subject: ($parts | skip 2 | str join "|")
        })
      }
    }
  }

  # Enrich with add/delete detection
  for f in $all_files {
    let added = (try { git log --diff-filter=A --format="%aI|%aN|%s" -- $f | lines } catch { [] })
    for line in $added {
      let parts = ($line | split row "|")
      if ($parts | length) >= 3 {
        let d = ($parts | get 0 | str substring 0..10)
        # Mark the matching timeline entry as "added"
        $timeline = ($timeline | each {|t|
          if $t.file == ($f | str replace "./" "") and $t.date == $d and $t.author == ($parts | get 1) {
            { date: $t.date, author: $t.author, action: "added", file: $t.file, subject: $t.subject }
          } else { $t }
        })
      }
    }
    let deleted = (try { git log --diff-filter=D --format="%aI|%aN|%s" -- $f | lines } catch { [] })
    for line in $deleted {
      let parts = ($line | split row "|")
      if ($parts | length) >= 3 {
        $timeline = ($timeline | append {
          date: ($parts | get 0 | str substring 0..10),
          author: ($parts | get 1),
          action: "deleted",
          file: ($f | str replace "./" ""),
          subject: ($parts | skip 2 | str join "|")
        })
      }
    }
  }

  let sorted_timeline = ($timeline | sort-by date | uniq-by date file action)
  if ($sorted_timeline | is-not-empty) {
    print ($sorted_timeline | first 40 | table -e)
  } else {
    print "  No timeline data."
  }

  # ── Sub-analysis 2: Migration Detection ──
  print "\n**2. Migration Detection** — old system replaced by new?\n"
  mut migrations: list<record<old_system: string, old_last_modified: string, new_system: string, new_first_added: string, gap_days: string>> = []

  # Known migration pairs: [old, new]
  let migration_pairs = [
    ["yarn.lock" "pnpm-lock.yaml"]
    ["package-lock.json" "pnpm-lock.yaml"]
    ["yarn.lock" "bun.lockb"]
    ["package-lock.json" "yarn.lock"]
    ["Pipfile.lock" "poetry.lock"]
    ["Pipfile.lock" "uv.lock"]
    ["poetry.lock" "uv.lock"]
    ["setup.py" "pyproject.toml"]
    ["Jenkinsfile" ".github/workflows/*.yml"]
    ["Jenkinsfile" ".github/workflows/*.yaml"]
    [".travis.yml" ".github/workflows/*.yml"]
    [".travis.yml" ".github/workflows/*.yaml"]
    [".circleci/config.yml" ".github/workflows/*.yml"]
    ["docker-compose.yml" "compose.yml"]
    ["docker-compose.yaml" "compose.yaml"]
    [".tool-versions" ".mise.toml"]
  ]

  for pair in $migration_pairs {
    let old_file = $pair.0
    let new_pattern = $pair.1
    let old_exists = (try { glob $old_file | is-not-empty } catch { false })
    let new_files = (try { glob $new_pattern } catch { [] })
    let new_exists = ($new_files | is-not-empty)

    # Check if old was ever in repo (even if deleted)
    let old_ever = (try { git log --all --format="%H" -- $old_file | lines | is-not-empty } catch { false })

    if ($old_exists or $old_ever) and $new_exists {
      let old_last = (try { git log -1 --format="%aI" -- $old_file | str trim | str substring 0..10 } catch { "unknown" })
      let new_first = (try { git log --diff-filter=A --format="%aI" -- ($new_files | first) | lines | last | str trim | str substring 0..10 } catch { "unknown" })
      $migrations = ($migrations | append {
        old_system: $old_file,
        old_last_modified: $old_last,
        new_system: ($new_files | first | str replace "./" ""),
        new_first_added: $new_first,
        gap_days: (if $old_last != "unknown" and $new_first != "unknown" {
          try {
            let diff = ($new_first | into datetime) - ($old_last | into datetime)
            $"($diff / 1day | math round)d"
          } catch { "?" }
        } else { "?" })
      })
    }
  }

  # Also detect coexistence (both old and new still present)
  if ($migrations | is-not-empty) {
    print ($migrations | table -e)
    for m in $migrations {
      if (try { glob $m.old_system | is-not-empty } catch { false }) {
        print $"  ⚠ ($m.old_system) still exists alongside ($m.new_system) — migration incomplete?"
      }
    }
  } else {
    print "  No migration patterns detected."
  }

  # ── Sub-analysis 3: Version Drift Detection ──
  print "\n**3. Version Drift** — do config files agree on versions?\n"
  mut version_findings: list<record<tool: string, source: string, version: string>> = []

  # Python version
  if ("pyproject.toml" | path exists) {
    let py_ver = (try { open pyproject.toml | get project.requires-python? | default "" } catch { "" })
    if $py_ver != "" { $version_findings = ($version_findings | append { tool: "Python", source: "pyproject.toml", version: $py_ver }) }
  }
  if (".tool-versions" | path exists) {
    let tv = (try { open .tool-versions | lines | where ($it =~ "python") | first } catch { "" })
    if $tv != "" {
      let ver = ($tv | split row " " | last | str trim)
      $version_findings = ($version_findings | append { tool: "Python", source: ".tool-versions", version: $ver })
    }
  }
  if (".mise.toml" | path exists) {
    let mise_py = (try { open .mise.toml | get tools.python? | default "" } catch { "" })
    if $mise_py != "" { $version_findings = ($version_findings | append { tool: "Python", source: ".mise.toml", version: ($mise_py | into string) }) }
  }

  # Node version
  if (".nvmrc" | path exists) {
    let nv = (try { open .nvmrc | str trim } catch { "" })
    if $nv != "" { $version_findings = ($version_findings | append { tool: "Node", source: ".nvmrc", version: $nv }) }
  }
  if (".node-version" | path exists) {
    let nv = (try { open .node-version | str trim } catch { "" })
    if $nv != "" { $version_findings = ($version_findings | append { tool: "Node", source: ".node-version", version: $nv }) }
  }
  if ("package.json" | path exists) {
    let eng = (try { open package.json | get engines.node? | default "" } catch { "" })
    if $eng != "" { $version_findings = ($version_findings | append { tool: "Node", source: "package.json engines", version: $eng }) }
  }
  if (".tool-versions" | path exists) {
    let tv = (try { open .tool-versions | lines | where ($it =~ "nodejs") | first } catch { "" })
    if $tv != "" {
      let ver = ($tv | split row " " | last | str trim)
      $version_findings = ($version_findings | append { tool: "Node", source: ".tool-versions", version: $ver })
    }
  }

  # Dockerfile FROM versions
  let dockerfiles = (try { glob "Dockerfile*" } catch { [] })
  for df in $dockerfiles {
    let from_lines = (try { open $df | lines | where ($it =~ "^FROM ") } catch { [] })
    for fl in $from_lines {
      if ($fl =~ "python") {
        let ver = ($fl | parse -r "python:(?P<v>[\\d.]+)" | get 0?.v? | default "")
        if $ver != "" { $version_findings = ($version_findings | append { tool: "Python", source: ($df | path basename), version: $ver }) }
      }
      if ($fl =~ "node") {
        let ver = ($fl | parse -r "node:(?P<v>[\\d.]+)" | get 0?.v? | default "")
        if $ver != "" { $version_findings = ($version_findings | append { tool: "Node", source: ($df | path basename), version: $ver }) }
      }
    }
  }

  if ($version_findings | is-not-empty) {
    print ($version_findings | table -e)
    # Flag mismatches per tool
    let tools = ($version_findings | get tool | uniq)
    for t in $tools {
      let versions = ($version_findings | where tool == $t | get version | uniq)
      if ($versions | length) > 1 {
        print $"  ⚠ ($t) version mismatch: ($versions | str join ' vs ')"
      }
    }
  } else {
    print "  No version declarations found to compare."
  }

  # ── Sub-analysis 4: Infra Ownership Map ──
  print "\n**4. Infra Ownership Map** — who maintains the plumbing?\n"
  let active_authors = (try { git log --format="%aN" --since="6 months ago" | lines | sort | uniq } catch { [] })

  let categories = [
    ["category" "patterns"];
    ["deps" "pyproject.toml,setup.py,requirements*.txt,Pipfile,package.json,Cargo.toml,go.mod,Gemfile,pom.xml,build.gradle,composer.json,mix.exs,poetry.lock,Pipfile.lock,uv.lock,package-lock.json,yarn.lock,pnpm-lock.yaml,Cargo.lock,go.sum,Gemfile.lock,composer.lock,mix.lock"]
    ["dev-env" ".mise.toml,.tool-versions,flake.nix,shell.nix,.envrc,Dockerfile,docker-compose.yml,compose.yml,.devcontainer/devcontainer.json,.editorconfig,Makefile,justfile,Taskfile.yml"]
    ["git-config" ".mailmap,.gitattributes,.pre-commit-config.yaml,lefthook.yml,.husky/pre-commit"]
    ["CI/CD" ".github/workflows/*.yml,.github/workflows/*.yaml,.gitlab-ci.yml,Jenkinsfile,.circleci/config.yml,.travis.yml,azure-pipelines.yml,.buildkite/pipeline.yml,.drone.yml"]
    ["deploy" "*.tf,Pulumi.yaml,Procfile,vercel.json,netlify.toml,fly.toml,serverless.yml,Chart.yaml,k8s/*.yml"]
  ]

  mut ownership: list<record<category: string, expert: string, commits: int, status: string>> = []

  for cat in $categories {
    let patterns = ($cat.patterns | split row ",")
    let found = ($patterns | each {|p| try { glob $p } catch { [] } } | flatten)
    if ($found | is-not-empty) {
      let authors = (try {
        git log --format="%aN" -- ...$found | lines | sort | uniq --count | sort-by count --reverse | first 3
      } catch { [] })
      for a in $authors {
        let status = if ($a.value in $active_authors) { "active" } else { "gone" }
        $ownership = ($ownership | append {
          category: $cat.category,
          expert: $a.value,
          commits: $a.count,
          status: $status
        })
      }
    }
  }

  if ($ownership | is-not-empty) {
    print ($ownership | table -e)
    # Flag categories where top expert is gone
    let gone_experts = ($ownership | group-by category | items {|cat, rows|
      let top = ($rows | sort-by commits --reverse | first)
      if $top.status == "gone" { $cat } else { null }
    } | where $it != null)
    for cat in $gone_experts {
      print $"  ⚠ ($cat): top expert has left — infrastructure orphan risk"
    }
  } else {
    print "  No ownership data."
  }

  print "\n  Fat Tony: \"You've got config files from three different eras and two different philosophies. Somewhere in here is the one setup that actually works — the rest is scar tissue from migrations nobody finished.\""
}

# ── Main dispatch ──────────────────────────────────────────────

def main [] {
  print "repo-audit — structured git archaeology"
  print ""
  print "Usage: nu audit.nu <subcommand>"
  print ""
  print "Subcommands:"
  print "  tools                    Check tool availability"
  print "  landscape                Phase 0: what is this repo made of?"
  print "  baseline [--since]       Phase 1: the numbers (default: 1 year)"
  print "                           Includes: churn, authors, active, author levels,"
  print "                           commit style, trouble hotspots, velocity, crosswalk"
  print "  investigate <name> [...] Phase 2: targeted follow-ups"
  print ""
  print "Investigations:"
  print "  fix-chains <file>        Fix-the-fix chains"
  print "  knowledge-islands <dir>  Knowledge island detection"
  print "  commit-culture           Commit count vs diff size per author"
  print "  temporal-coupling        Files that change together"
  print "  test-cochange <src> <tst> Test co-change frequency"
  print "  time-shift               Commit hour distribution shift"
  print "  commit-size              Crisis vs normal commit sizes"
  print "  sleeping-dragons <file>  Dormant file awakening"
  print "  binary-archaeology       Large blobs in git history"
  print "  complexity <dir>         Complexity hotspots (scc)"
  print "  dep-health               Dependency vulnerability scan"
  print "  generated-ratio          Generated vs source code ratio"
  print "  author-dynamics [since]  Succession, collaboration, territory, ramp-up"
  print "  frozen-deps [months]     High fan-in files nobody touches (default: 12mo)"
  print "  tooling-archaeology      CI/CD, package managers, dev-env forensics"
}

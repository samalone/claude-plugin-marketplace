# Stuart A. Malone's Claude Code Plugin Marketplace

A collection of Claude Code plugins for developer productivity and security.

## Installation

Add this marketplace to Claude Code:

```
/plugin marketplace add samalone/claude-plugin-marketplace
```

Then install any plugin:

```
/plugin install <plugin-name>@samalone-plugins
```

Installing is a per-machine step, and it is separate from enabling. A plugin
that a project opts into via `enabledPlugins` but that has never been installed
on this machine simply does nothing — the entry alone does not fetch the plugin
files into the cache.

From a shell rather than a session, the same two steps are `claude plugin
marketplace add samalone/claude-plugin-marketplace` and `claude plugin install
<plugin-name>@samalone-plugins`; add `--scope project` to install for one
project rather than globally.

## Available Plugins

### 1Password

Securely work with 1Password through the `op` CLI. Manage vaults, items, and secrets without exposing plaintext values to Claude.

- **Category:** Security
- **Repository:** [samalone/claude-1password-plugin](https://github.com/samalone/claude-1password-plugin)
- **Install:** `/plugin install 1password@samalone-plugins`

**Features:**
- List accounts, vaults, and items
- Create, edit, and delete items
- Read secrets via `op://` references
- Inject secrets into template files
- Multi-account support

### personal-project

Workflow profile for single-maintainer personal projects: temporary branches instead of PRs, automatic code-review and simplification passes, and merge/cleanup conventions.

- **Category:** Workflow
- **Source:** embedded — [`plugins/personal-project`](plugins/personal-project)
- **Install:** `/plugin install personal-project@samalone-plugins`

Enable it per project, in that project's `.claude/settings.json`:

```json
{ "enabledPlugins": { "personal-project@samalone-plugins": true } }
```

That file is tracked in git, so the choice travels with the repository.

### xcode-project

Workflow profile for Xcode projects: conventions for building, testing, and working with Xcode and Apple platform targets, plus automatic setup of the Xcode MCP server.

- **Category:** Workflow
- **Source:** embedded — [`plugins/xcode-project`](plugins/xcode-project)
- **Install:** `/plugin install xcode-project@samalone-plugins`

Self-gating: it looks for a `*.xcodeproj` or `*.xcworkspace` bundle — scanning down from the project directory to a bounded depth, and up through its parents — and emits nothing when there is none, so it is safe to install once at the user level.

Two things keep that from over-matching:

- **The upward walk stops at the project boundary**, a directory holding `.git` or `.claude` (`.git` may be a file, as it is in a linked worktree). Otherwise it would run to `/`, and one stray workspace in a shared parent such as `~/Projects` would match every project beneath it.
- **Derived bundles are pruned**, `.swiftpm` above all: Xcode writes `.swiftpm/xcode/package.xcworkspace` into any SwiftPM package it has opened, so without that every such package would read as an Xcode project. `DerivedData`, `.build`, `Carthage`, `build`, and `node_modules` are pruned too.

The signal is deliberately narrower than "Swift": a SwiftPM package or a server-side Swift repo has no hand-authored `.xcodeproj` and stays silent.

**Xcode MCP tools.** In an Xcode project with no `xcode` MCP server configured, the plugin runs Apple's documented setup for you:

```
claude mcp add --transport stdio xcode -- xcrun mcpbridge
```

at local scope, so nothing is written into the repository. Two things are worth knowing:

- **The tools are not live in the session that adds them.** MCP servers connect before `SessionStart` hooks run, so they appear on the next session in that project. The hook says so in its output, so the session doesn't plan around tools it doesn't have.
- **The Xcode side is manual.** Xcode > Settings > Intelligence > "Allow external agents to use Xcode tools" must be on, with the project open in Xcode. It is a GUI toggle that writes no readable defaults key, so the plugin reports it as a prerequisite rather than checking it.

See [Giving external agents access to Xcode](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode). `xcrun mcpbridge` ships with Xcode 26.1 and later; without it the hook says so instead of adding anything.

### bd

Additions to the **public** beads plugin (`beads@beads-marketplace`), not a replacement for it: PR-workflow guidance injected at session start, plus three skills the public plugin does not provide. Install both — the public plugin supplies `bd prime` at SessionStart and PreCompact plus an MCP server; this one adds personal policy and tooling on top.

- **Category:** Workflow
- **Source:** embedded — [`plugins/bd`](plugins/bd)
- **Install:** `/plugin install bd@samalone-plugins` (alongside `/plugin install beads@beads-marketplace`)

**Workflow guidance (self-gating).** A `SessionStart` hook walks up from the session directory looking for `.beads/` and emits nothing when there is none, so the plugin is safe to install once at the user level. The injected guidance covers claiming, closing vs. merging, gates, discovered work, multi-worktree rules, and syncing beads after every `git push` through `scripts/bd-sync.sh` — `bd sync` under a lock in the git common dir (`scripts/with-sync-lock.sh`), so parallel worktree sessions never push to the Dolt remote at once. `change-mode.sh` and the audit's repairs push under the same lock.

**`/bd:plan <bead-id>`.** Runs a full plan-mode session against one bead and writes the approved plan into that bead's `design` field, for a different session in a different worktree to execute. It never implements. Two frontmatter settings shape how it runs:

- `model: fable` — planning runs on Fable even when the surrounding session is on Opus, with no manual `/model` switch. The override covers the whole skill run, tool-calling turns included. If Fable is not in the account's available models, Claude Code warns and keeps the session model rather than failing.
- `disable-model-invocation: true` — the skill is slash-only. The model cannot pull it in on its own, which matters for a skill that redirects the session into plan mode on another model.

**`/bd:config-audit`.** A deliberate maintenance operation, not a session-time behaviour — invoke it per project, after a `bd` upgrade, or when you suspect config drift. It checks:

- `issues.jsonl` export off, file untracked and gitignored; `interactions.jsonl` kept but untracked
- a Dolt remote on `refs/dolt/data`, with the first push actually done, and its
  URL on HTTPS rather than SSH — SSH keys held by 1Password make background
  auto-push succeed or fail according to whether 1Password is unlocked
- that the Dolt remote is **current**, not merely present (`remote.fresh`, server
  mode). Local commits ahead of `remotes/origin/main` for days are a durability
  gap. So is a remote head that still tracks a table local has since moved into
  `dolt_ignore`: `dolt pull` then refuses ("local changes would be stomped by
  merge"), so `bd sync` can never push. `--apply` fast-forwards an ancestor
  remote with a plain push under the lock, and reports a diverged one instead.
  `bd-sync.sh` makes the same fast-forward push when it meets that pull error,
  in either mode
- `dolt.auto-push` off on **every** project, set explicitly rather than left to
  the default — git-protocol Dolt remotes have no chunk-level upload atomicity,
  and the debounce is an unlocked read-modify-write, so even one machine running
  parallel agent sessions is a multi-writer setup. Off-machine sync is
  `scripts/bd-sync.sh`, which agents run after each `git push`.
- `backup.git-push` off; `dolt.auto-commit` left at bd's default
- schema matched to the installed `bd`, and mode-appropriate health checks. A
  store bd refuses until an operator consents to a one-way migration (such
  as bd 1.5 on a 1.4 store), or one a newer bd already migrated, is a single STOP: the
  audit and `--apply` never migrate, and `bd-sync.sh` tells agents not to

The checks are performed by `scripts/config-audit.sh`. Without `--apply` it is
**read-only**: it never runs `bd config set`, touches `.beads/`, stages,
commits, or starts a server, so it is safe to sweep across every project before
deciding anything. The one write is in server mode: a `dolt_fetch` that moves
only the remote-tracking ref, as every `bd sync` does. `--json` emits the
findings machine-readably and `--no-network` skips the `ls-remote` probe and
that fetch. Exit codes: 0 clean, 1 drift, 2 a
condition needing your decision (a pre-Dolt layout, a real pending migration),
3 script error.

`--apply` prints a repair plan and changes nothing; `--apply --yes` performs the
repairs and re-audits. It acts only on `FAIL` findings, only when no `STOP` is
present, and never on a `WARN` — those are the judgement calls. The order is a
safety property rather than a convenience: the remote must exist, be on HTTPS,
and have taken a real push before anything deletes `issues.jsonl`, and that step
re-runs its own `ls-remote` instead of trusting an earlier repair in the same run,
because it is the one step that destroys data. It makes no git commit — the
working tree is left for review — but it does push `refs/dolt/data`, since that
is what establishes the durability the ordering depends on.

It needs **bd 1.3.0 or newer** (`--check-version` asserts that on its own, no
project required) and **mikefarah/yq v4** alongside `git` and `jq`, and refuses
to run against kislyuk/yq — the unrelated Python tool of the same name that `apt install
yq` provides. yq is there because grep cannot do this job: on bd's stock
`config.yaml`, which is ~95% commented-out documentation, a leaf-name grep for
`git-push:` matches bd's own commented example and *misses* the live
`backup.git-push:` whose leaf is preceded by a dot. To YAML the flat dotted key
and the nested child are genuinely different keys, so `has()` on each answers
exactly. A round-trip yq edit of a real config produces a one-line diff with
every comment byte-identical.

**`/bd:change-mode [embedded|server]`.** Switches the project's Dolt database between embedded mode (`.beads/embeddeddolt/`) and project-server mode (`.beads/dolt/`). The modes are not interchangeable — server mode is noticeably faster, embedded mode has no server process to manage — so this is a deliberate choice, and `disable-model-invocation: true` keeps the skill slash-only so the model can never switch modes on its own initiative. `/bd:config-audit` treats either mode as acceptable precisely so it never second-guesses that choice.

Because the two modes keep their database in different directories, a switch is a physical transfer rather than a config flag. `scripts/change-mode.sh` pushes `refs/dolt/data` first so an off-machine copy exists, backs the database up to a temp directory, copies it across (falling back to `bd bootstrap` from the remote), normalizes `dolt.auto-push` to false in both modes (see the audit above for why it is not mode-dependent), and verifies a per-issue `{id, status, updated_at}` fingerprint against the pre-switch value. Any failure rolls back the mode, config, and data, and restarts a server it had stopped. It never commits: `metadata.json` and `config.yaml` are left modified for you to review.

Git hooks are out of scope by design. `bd init` and `bd hooks install` own the beads git hooks, and the plugin defers to them rather than writing sync sections of its own.

With no argument the skill reports the current mode and changes nothing.

Skills cannot self-gate the way the hook does: a plugin's `skills/` directory is scanned when the plugin loads, so the skill descriptions enter every session's context, beads project or not. That cost is small — the bodies stay lazy, and `/bd:plan` and `/bd:change-mode` are hidden from the model entirely — and it buys zero per-project setup.

### vigilant

Cross-project dependency, container-image and end-of-life tracking. [Vigilant](https://github.com/samalone/vigilant) scans every registered project on a schedule (lockfiles with osv-scanner, deployed images with trivy, end of life with endoflife.date, third-party apt repositories for staleness) and pushes critical findings to Pushover; this plugin connects Claude Code to it.

- **Category:** Security
- **Source:** external, a subdirectory — [`samalone/vigilant/plugin`](https://github.com/samalone/vigilant/tree/main/plugin) (`git-subdir`)
- **Install:** `/plugin install vigilant@samalone-plugins`, after `uv tool install` of the `vigilant` command itself

**Components:**
- **MCP server** (`vigilant mcp`): `project_status` and `list_findings` by repo or working directory, `list_projects`, `find_dependents`, `record_resolution`, `register_project`, `scan_project`.
- **SessionStart hook** (`vigilant brief`): one line when the session's project has critical or high findings; silent otherwise, and silent if `vigilant` is not installed, so it is safe to enable globally.
- **Skill** `updating-dependencies`: check status first, fix by group (lockfile, image, end of life, apt repository), confirm with `scan_project` after pushing, and record only decisions the user agrees with.

It lives in the Vigilant repo rather than here because the skill's instructions must change in the same commit as the MCP tools they describe, and Vigilant carries its own tests and beads database.

### pqc

Shared guidance and decisions for migrating my projects off classical public-key cryptography (RSA, elliptic curves, Diffie-Hellman) to the NIST post-quantum standards. It was written after the December 2026 disclosures, by Anthropic, OpenAI, NSA and CISA, of AI-found weaknesses in that cryptography, which postdate the model's training data.

- **Category:** Security
- **Source:** embedded — [`plugins/pqc`](plugins/pqc)
- **Install:** `/plugin install pqc@samalone-plugins`

**Components:**
- **Skill** `migration` (`/pqc:migration`): `SKILL.md` is the core every client reads: what changed, the current policy, the priority order, and the rules for editing crypto code. A routing table then sends each client only to the references its task needs, in `skills/migration/references/`:
  - `audit.md`, which leads to `checklist.md` (findings from real audits of my projects) and the NSA advisory;
  - `signing-rules.md`, for code that signs or verifies;
  - `tracking.md`, covering Vigilant and Claude Duet for blocked dependencies;
  - `platforms.md`, `decisions.md` and `sources.md`.
- **PreToolUse hook** (`pqc-gate.sh`, on Edit/Write): denies the first edit in a session that touches public-key material, with a reason telling the agent to load the skill and retry. The retry and later edits pass. A hook's `additionalContext` would arrive next to the tool result, after the edit, which is too late. Silent on non-crypto edits, so it is safe to enable globally. `PQC_GATE=off` disables it.
- **Scanner** (`pqc-scan.sh [dir]`): the audit's inventory step, grepping with the same pattern list as the hook.

- **Windows probes** (`schannel-probe.ps1`, `cng-pqc.ps1`): read-only PowerShell checks of whether the machine's own TLS client (SChannel) offers the hybrid group, and which post-quantum algorithms CNG has. They run under Windows PowerShell 5.1 and pwsh 7.

**Windows:** the hook and scanner are POSIX shell scripts, so they need Git for Windows. Claude Code runs hook commands in Git Bash when it's installed. Without it, hooks fall back to PowerShell, where these scripts can't run. The skill itself works everywhere.

**Maintenance.** The skill changes as the strategy does. One session, in this repo, is its only editor. Other projects' sessions send it findings instead of editing the plugin. Every change bumps the plugin version, so installed copies pick it up.

### plugin-advisor

Audits how plugins and skills are actually used across every project on this machine, and recommends changes to what is installed and enabled. Built-in `/doctor` already disables unused extensions, but only in user and local settings and one project at a time. This plugin covers what that leaves out:

- **narrow:** a plugin enabled at user scope but used in only a few projects is enabled in those projects' checked-in `.claude/settings.json` and disabled at user scope;
- **uninstall:** plugins installed but enabled nowhere, including project-scope installs left behind by a rename;
- **hook cost:** context a plugin's hooks inject every session, attributed to that plugin;
- **name-only:** unused user skills stay invocable without their descriptions (`skillOverrides`). Plugin skills can't be made name-only; for those it reports an advisory instead.

- **Category:** Productivity
- **Source:** embedded — [`plugins/plugin-advisor`](plugins/plugin-advisor)
- **Install:** `/plugin install plugin-advisor@samalone-plugins`

**Components:**
- **Skill** `advise` (`/plugin-advisor:advise [days]`): runs the advisor, reports, asks before changing anything (a separate question for checked-in edits, which it leaves uncommitted), applies, and says how to undo each change. `disable-model-invocation: true`, so it costs no context until typed.
- **Script** `advisor.py` (Python 3.8+, standard library only): `scan` prints the usage matrix and `advise` the recommendations, both read-only; `set` changes one `enabledPlugins` or `skillOverrides` entry in one settings file through the `json` module, refusing suspicious names and files that don't parse.

**Data sources:** settings files (user, project, local), `plugins/installed_plugins.json`, the lifetime counters in `.claude.json`, and session transcripts. All are read from `CLAUDE_CONFIG_DIR` (default `~/.claude`). The transcript format is internal to Claude Code and changes between releases, so the advisor counts each record type it relies on (`format_check`) and says so when one disappears, rather than reporting everything as unused. Token figures are estimates (characters / 4).

**Keeping things on purpose:** list them under `keep` in `~/.claude/plugin-advisor.json` (for example `{"keep": ["pqc@samalone-plugins"]}`) and they are never recommended.

## License

MIT

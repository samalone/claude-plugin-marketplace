# plugin-advisor spike — findings (cpm-4qs, 2026-12-15)

> Superseded by [`plugins/plugin-advisor`](../../plugins/plugin-advisor) (cpm-njn).
> The spike's `scan.py` became `scripts/advisor.py` there. Its skill-listing
> parser undercounted namespaced plugin skills (it stopped at the first `:`),
> which the plugin fixes, so per-plugin listing figures below are low;
> `superpowers`, for one, is ~578 est. tokens, not 138.

**Verdict: go, with a narrower scope than first proposed.** The data is there
and cheap to read (`scan.py`: 3 s over 195 sessions, 44 projects, 90 days).
Built-in `/doctor` already does most of "unused → disable". What it can't do is
the part of the idea that's actually new: decisions that span projects.

## What already exists

| Tool | Covers | Doesn't cover |
|---|---|---|
| `/doctor` check 1 (`/skill-doctor` forwards to `/plugin stats`, an interactive view; not compared in this spike) | Unused skills, plugins and MCP servers → disable. Uses `skillUsage`/`pluginUsage` in `~/.claude.json` plus a scan of the last ~50 transcripts. Proposes, confirms, applies. | Writes **only** user/local settings. It never edits a checked-in `.claude/settings.json`, and it works one project at a time. Disables rather than uninstalls. Proposes `off`, never `name-only`. |
| `skillstat` (no7z, MIT, TS) | Trigger counts per skill, and listing cost. | Doesn't match namespaced plugin skills to their installs: `pqc:migration` shows as "unknown, not installed", so `cost` calls all 129 installed skills idle. No notion of plugins, scopes or hooks. Its project names are basenames only. **Not worth depending on.** |

## The gap plugin-advisor fills

1. **Scope narrowing across projects.** "Enabled at user scope, used in 3 of
   44 projects → enable in those 3 projects' `.claude/settings.json` and
   disable globally." This needs the cross-project usage matrix and writes to
   checked-in files, which `/doctor` refuses to touch by design. It also fits
   this marketplace's convention that the choice travels with the repo.
2. **Uninstall what's installed but enabled nowhere.** That includes
   project-scope installs left behind when a plugin was renamed.
3. **Hook-injected cost, attributed to plugins.** The `hook_success` records,
   matched by `statusMessage`, show what each plugin adds every session. On
   this machine, hook output in a beads project (~5k) is about two-thirds the
   size of the whole skill listing (~7.5k).
4. **`name-only` as the middle option** for user skills that are rarely used
   but wanted. `skillOverrides` doesn't apply to plugin skills, so for those the
   levers are scope, disable, uninstall, or (for plugins in this marketplace)
   `disable-model-invocation` in the source.

## Hand-written recommendations for this machine

Initial skill listing now: about **7.5k est. tokens per session**. Hook output
in a beads project: about **5k est. tokens per session** (bd 1.8k, beads `bd prime` 1.8k,
xcode-project 1.3k where it fires, personal-project 0.5k).

| # | Item | Evidence (90 d) | Recommendation | Would `/doctor` do it? |
|---|---|---|---|---|
| 1 | `apple-hig-skills` | User scope. 0 uses ever (lifetime counter 0). ~1.3k tok in every session. | Disable at user scope. If you want it in Apple UI projects, enable it in those projects' `.claude/settings.json`. **Largest single win (~17% of the listing).** | Disable yes; per-project re-enable no |
| 2 | 9 Cloudflare user skills, `email-management`, `hf-cli`, `app-intents-adoption-plan` | 0 uses, ~1.3k tok combined | `skillOverrides: name-only` in `~/.claude/settings.json`. Keeps them reachable. `hf-cli` is a symlink into `~/.agents/skills`, shared with other agents, so never delete it. | Would say `off` |
| 3 | `import-to-claude-code` | 1 lifetime use; one-time migration helper | `off`, or delete | Yes |
| 4 | Installed but enabled nowhere: `notion-workspace-plugin`, `claude-code-setup`, `code-simplifier`, `plugin-dev`, `1Password`, `frontend-design`, `github`, `commit-commands` | 0–1 lifetime uses | Uninstall | No (already disabled, so nothing to flag) |
| 5 | `beads-workflow`, `beads-config-audit` | Project installs in `mixmaster3` that its settings no longer enable; superseded by `bd` | Uninstall (`--scope project` in `mixmaster3`) | No |
| 6 | `superpowers` | Enabled only in `life-balance`'s checked-in settings; 0 uses in 90 d (9 lifetime); 138 tok | Disable in `life-balance/.claude/settings.json` (a checked-in edit) | **No (checked-in file)** |
| 7 | `beads@beads-marketplace` skills | 21 `beads:*` skills, ~445 tok in **every** session (31 of 195 sessions are in projects without beads); 1 use in 90 d | Design question, not a toggle: the hook self-gates but the skill listing can't. One option is for `bd@samalone-plugins` to run `bd prime` itself, so the upstream plugin can be disabled. That reverses a deliberate choice in your global CLAUDE.md, so it's yours to make. | No |
| 8 | `claude-md-management` | User scope, 0 uses, 21 tok | Disable (cheap either way) | Yes |
| — | `vigilant`, `pqc`, `bd`, `xcode-project`, `personal-project`, `swift-lsp` | Used (vigilant 255 MCP calls / 14 projects; pqc 45 / 20) or self-gating hooks; swift-lsp's lifetime counter is 1246 | Keep. `pqc` is intentionally rare *per project*, but the data already shows it's in use. | — |

Items 1, 4, 5, 6 and 7 are the ones `/doctor` misses or can only half-do. That's
the case for building the plugin.

## Design notes for the real plugin

- **Data sources, in order of trust:** settings files (user / project / local,
  key by key), `installed_plugins.json` (records `scope` and `projectPath` per
  install, so the list of projects comes from it as well as from transcripts),
  `~/.claude.json` counters (lifetime; plugin `lastUsedAt` is seeded on
  install, so it's no evidence alone), transcripts (window signal).
- **Transcript shapes used:** `cwd`, `attachment.type` ∈ {`skill_listing` (has
  `names` and per-skill `content` lines → cost), `invoked_skills`,
  `hook_success` (`command` = statusMessage or command, `content` → cost)},
  `Skill` tool_use `input.skill`, `<command-name>` in user text,
  `mcp__plugin_<plugin>_<server>__*`. All are internal. `scan.py` counts each
  in `format_check` so a format change reads as zeros there, not as "unused".
- **Attribution traps hit in the spike:**
  - A `statusMessage` shared by a renamed plugin and its successor gets
    credited to both. Resolve to whichever is enabled in that session's project.
  - Hook runs after compaction are labelled `command hook N`. Attribute them by
    matching the output prefix against labelled runs.
  - LSP-only plugins leave nothing in transcripts. Use the counter.
  - Hooks that only gate (pqc's PreToolUse) produce no `hook_success` content,
    so their cost is zero and their use shows only as skill loads.
- **Worktrees** under `.claude/worktrees/` roll up to the main checkout, which
  owns the `.claude/settings.json`.
- **Apply step:** `claude plugin enable/disable/uninstall --scope … --json` for
  plugins. JSON edits for `skillOverrides`, done through a temp file and
  `jq --slurpfile` (the `/doctor` prompt's injection rules are worth copying).
  Checked-in edits are left as working-tree changes for you to review. Never
  commit them.
- **Packaging:** one skill with `disable-model-invocation: true` (zero context
  cost until typed) plus `scan.py`. Python stdlib is fine on macOS. The repo's
  scripts are otherwise bash + jq, so decide whether to port.
- **Allow-list:** a small config of "intentionally rare, keep" items, so
  re-runs stop re-recommending the same thing.

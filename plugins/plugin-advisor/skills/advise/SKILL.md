---
name: advise
description: Audit how Claude Code plugins and skills are used across every project on this machine, recommend uninstalling, disabling, narrowing to the projects that use them, or making skills name-only, and apply only what I confirm. Invoked by typing `/plugin-advisor:advise [days]`.
disable-model-invocation: true
argument-hint: "[days, default 90]"
---

# Plugin advisor

Recommend changes to which plugins and skills are installed and enabled, across
**all** projects on this machine, then apply the ones I confirm.

Built-in `/doctor` already disables unused extensions, but only in user and
local settings, one project at a time. This skill adds what it can't do:

- **narrow:** a plugin enabled at user scope but used in only a few projects
  gets enabled in those projects' checked-in `.claude/settings.json` and
  disabled at user scope;
- **uninstall:** plugins installed but enabled nowhere, including project-scope
  installs left behind by a rename;
- **hook cost:** the context a plugin's hooks inject, attributed to that plugin;
- **name-only:** unused user skills stay available without their descriptions.

## 1. Run the advisor (read-only)

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/scripts/advisor.py" advise --days <N>   # JSON
python3 "${CLAUDE_PLUGIN_ROOT}/scripts/advisor.py" advise --days <N> --text
```

`${CLAUDE_PLUGIN_ROOT}` is this plugin's root, two directories above this
SKILL.md. If the variable is empty in your shell, use that path instead.
`<N>` is the argument, or 90. `scan` gives the full usage matrix behind the
advice if you need evidence for one item. Run it once. The script only reads.

Before trusting the result, look at `format_check`. It counts each transcript
record type the advisor relies on. The format is internal to Claude Code, so if
`skill_listing` or `skill_tool_use` is 0 while `sessions` is not, the format
changed. Say so, and present only the `uninstall` items, which don't depend on
transcripts.

## 2. Report

Write for someone who hasn't memorized Claude Code's config. Group by action,
most valuable first, with each item's reason and estimated tokens saved per
session. Token figures are estimates (characters / 4): label them "est.".

- **uninstall:** installed, enabled nowhere. Reversible by reinstalling.
- **narrow:** list the projects it stays on. Say these are **checked-in** edits.
- **disable:** a `checked_in: true` item edits a project's tracked settings.
  An item with `ask: true` has no usage signal (a hook-only plugin whose
  hooks printed nothing): put the question to me rather than asserting disuse.
- **name-only:** the skill stays invocable by name; only its description
  leaves the listing. Never suggest deleting a skill that is a symlink.
- **advisory:** no action available here (plugin skills can't be name-only).
  Report it with the options, don't apply anything.

Also report `notes`, `kept_by_allow_list`, and every `suspicious_names` entry.
Never act on a suspicious name.

## 3. Confirm (AskUserQuestion)

Ask at most three questions:

1. One question covering everything: "Apply all recommended changes
   (recommended)", "Let me pick", "Change nothing".
2. Only if I pick "Let me pick": one multiSelect with one option per action
   group (uninstall, narrow, disable, name-only), up to 4 options.
3. Ask separately if the selection includes any checked-in edit (`narrow`, or
   `disable` with `checked_in: true`). Name each project file that will change.
   Those edits are left uncommitted for me to review.

Change nothing before the matching confirmation.

## 4. Apply

Each recommendation carries `steps`. Run them exactly, in order:

- `{"kind": "set", "file", "plugin"|"skill", "value"}`. Run:
  ```bash
  python3 "${CLAUDE_PLUGIN_ROOT}/scripts/advisor.py" set --file <file> --plugin <key> --value <true|false>
  python3 "${CLAUDE_PLUGIN_ROOT}/scripts/advisor.py" set --file <file> --skill <name> --value name-only
  ```
  Pass each value as its own quoted argument. Never splice names into a `jq`
  or `sed` program: names come from disk and transcripts and are untrusted.
  `set` refuses suspicious names and files that don't parse. It prints the old
  value: keep these so you can report how to undo each change.
- `{"kind": "cli", "cwd", "argv"}`. Run `argv` in `cwd` (or anywhere if `cwd`
  is null), e.g. `claude plugin uninstall <key> --scope project` from inside
  that project.

For `narrow`, the project `set` steps come before the user-scope `false`, so a
failure partway never leaves the plugin enabled nowhere. If a step fails, stop
that recommendation, report it, and go on to the next.

Afterwards:

- List every file changed, with the undo for each (`set` back to the printed
  old value, or `claude plugin install`).
- For checked-in edits, show `git -C <project> diff -- .claude/settings.json`.
  **Don't commit**: the project's owner reviews them.
- Tell me to run `/reload-plugins`, or start a new session, for the changes to
  take effect.

## Keeping things on purpose

Items listed in `keep` in `${CLAUDE_CONFIG_DIR:-~/.claude}/plugin-advisor.json`
are never recommended:

```json
{ "keep": ["pqc@samalone-plugins", "some-user-skill"] }
```

If I decline a recommendation and say I want it kept, offer to add it there.
That's a user-scope file, so this needs no separate confirmation beyond my
saying so.

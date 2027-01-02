---
name: config-audit
description: >-
    Audit and repair a project's Beads (bd) configuration to my preferred
    single-user Dolt workflow. Use this whenever I ask to check, fix, update,
    verify, or migrate a project's Beads setup — for example after I upgrade the
    bd binary, when I first set up beads in a project, when bd commands behave
    oddly or the database seems corrupted or out of date, or when I say my
    config preferences have changed. It verifies the bd version and schema, runs
    the right health checks for the storage mode, turns off issues.jsonl
    auto-export, ensures a refs/dolt/data remote over HTTPS rather than SSH
    and checks that it is current rather than merely present (a remote frozen
    behind local, e.g. a pull stuck on "would be stomped by merge"),
    turns dolt.auto-push off on every project, fixes the gitignores including
    the dolt-server-config.yaml pattern older bd omitted, disables the branch-polluting
    backup git-push, suppresses the bd 1.3.0 doctor warnings that describe my
    deliberate choices rather than drift, and confirms everything works. Don't wait for me to spell
    out each step — invoke this whenever the task is "get this project's Beads
    config into my preferred state."
---

# Beads config audit

Bring the current project's Beads configuration into my preferred state and
confirm the database is healthy. This is a maintenance operation I run
deliberately — per project, after a `bd` upgrade, or when I suspect drift or
corruption. It is separate from normal session use.

## My preferred state (the target)

For a single-user, single-machine project:

- **Either storage mode is fine.** Embedded and server mode are equally
  acceptable — in my experience server mode is much faster and just as
  reliable, so never treat server mode on a solo project as drift to fix or a
  decision I need to make. Mode no longer changes any config value — it affects
  only which health checks are available (`bd sql` and `bd doctor` are
  server-mode-only). `dolt.auto-push` does not branch on mode — see below.
- `issues.jsonl` auto-export **OFF**, and the file untracked, deleted, and
  gitignored — I don't read it and it only creates surprise edits and junk
  commits.
- `interactions.jsonl` (the audit log) kept locally but untracked and gitignored
  — **not** deleted; it's a recovery trail, not a redundant snapshot.
- A **Dolt remote** on `refs/dolt/data` (normally the same git `origin`), with
  the first push done so the ref actually exists, **and current**: local `main`
  not sitting on unpushed commits for days. Existing is not the same as current
  (see "Remote freshness" in step 5). Its URL is over **HTTPS,
  never SSH**. My SSH keys are held by 1Password's agent, so they exist only
  while 1Password is unlocked and I'm at the machine; a background auto-push
  over SSH fails unpredictably depending on the lock state and whether I'm AFK.
- `dolt.auto-push` **OFF on every project, unconditionally** — set explicitly
  to `false`, never left to the default. Off-machine sync is the plugin's
  `scripts/bd-sync.sh`, which the injected guidance has agents run after every
  `git push`. See the auto-push note below for
  why this is not mode-dependent and why "I am a single writer" is not a safe
  enough premise to build on.
- The backup system's git-push (`backup.git-push`) **OFF** — it force-commits
  and pushes on the working branch, which is exactly the friction I'm avoiding.
- `dolt.auto-commit` left at bd's default (**on**, regardless of mode)
  so writes land in Dolt history rather than piling up uncommitted in the
  working set. Do **not** force it off in either mode — an uncommitted working
  set is the state that can block migrations and brick `bd`.
- Schema migrated to match the installed `bd`, and health checks clean —
  with `doctor.suppress.dolt-remote-vs-git-origin` and
  `doctor.suppress.cursor-integration` set, since both of those warnings
  describe a deliberate choice rather than drift (step 4).
- The project's `CLAUDE.md` carries my **memory division-of-labor note**, placed
  *outside* bd's managed block, correcting `bd prime`'s blanket "do NOT use
  MEMORY.md files" rule (step 4).

## Before you touch anything

- **Requires bd 1.3.0 or newer.** Everything below was written against 1.3.0 and
  re-verified on 1.3.4 (2026-12-08); where a later release changed a behaviour,
  the note says so. The script's own checks were exercised on 1.5.1 against all
  31 projects here (2027-01-02). `scripts/config-audit.sh` refuses to run on
  anything older rather than produce confidently wrong findings. bd is still a
  fast-moving tool, so on a *newer* release confirm a surprising command with
  `bd <command> --help` before acting on it — but there are no longer any 1.1/1.2
  carve-outs to reason about, because every project here is on 1.5.1.
- **Verify every config change with `bd config get <key>`**, not just the exit
  code of `bd config set` — config routing for some keys has been buggy, and a
  `set` that reports success may not have taken.
- **Duplicate/ambiguous config lines — `bd config get` alone can't detect
  them.** *Since 1.3.1 (#6578) `bd config set` itself no longer creates them:*
  it always writes the nested form and deletes a flat line for the same key, so
  `set` collapses a "both" file to one nested key, and `unset` comments out the
  nested line instead of uncovering a shadow (measured on 1.3.4). But hand edits
  and other tools still produce both forms, `get` still reads the flat one
  first, and every project configured before 1.3.1 may carry the residue, so the
  check below stays. The 1.3.0 behaviour, for the record: `bd config set` writes a setting inconsistently: as a child
  of a nested block (`dolt:` → `    auto-push: true`) when no flat line exists,
  and by updating a flat dotted key (`dolt.auto-push: true`) when one does. So a
  setting can end up present in **both** forms at once, with **conflicting
  values**. Measured end to end on 1.3.0: with a nested `false` in place, adding a
  flat line and running `bd config set … true` left `dolt: auto-push: false` at
  line 80 *and* `dolt.auto-push: true` at line 81; `bd config get` reported
  `true`; and `bd config unset` then removed only the flat line, **uncovering the
  stale nested `false`** — flipping the effective value rather than clearing it.
  When that happens:
    - `bd config get <key>` silently returns only the **flat** dotted line and
      ignores the nested one — so it reports a single value and looks fine even
      though the file is ambiguous. Verifying with `get` is necessary but **not
      sufficient**.
    - `bd config unset <key>` removes only **one layer**. Unsetting a duplicated
      key can *uncover a stale shadow value* underneath instead of clearing the
      setting — e.g. an `unset` flipped the effective value from `true` to
      `false` rather than returning it to the default. Re-`set` has the same
      one-layer blind spot.
  - **Workaround: ask `yq`, never `grep`.** After changing any config key, don't
    trust `get` by itself — but do *not* reach for the grep recipe this skill
    used to give here:

        grep -nE '(^|[[:space:]])<key-leaf>:' .beads/config.yaml   # BROKEN

    Measured on a pristine bd config: for `backup.git-push` that matches **only**
    line 44, `#   git-push: false    # Disable git push (backup locally only)` —
    a commented-out line in bd's stock template — and **misses** the live
    `backup.git-push:` at line 70, because there the leaf is preceded by `.`,
    which is neither `^` nor whitespace. It has been inspecting comments and
    landing on the right verdict only because two errors cancelled. On `macdown`,
    where `backup.git-push` is genuinely absent, it reports one match and reads
    as fine.

    To YAML the two spellings are different keys — `dolt.auto-push` is a literal
    dotted scalar key, `dolt:`/`auto-push:` is a map — so presence is an exact
    question:

        yq 'has("dolt.auto-push")'        .beads/config.yaml   # flat present?
        yq '.dolt | has("auto-push")'     .beads/config.yaml   # nested present?

    Both `true` means the file is ambiguous. Flat wins when both are present,
    matching bd's own precedence. Repair by hand-editing down to a **single**
    representation, then re-run `bd config get <key>` to confirm the intended
    value survived. Do not rely on repeated `bd config set`/`unset`; they operate
    one representation at a time and can leave or reveal the other.

    **Never use yq's `//` to supply a default here.** `."export.auto" // "X"`
    returns `X` for a key that is present and set to `false`, because `//` treats
    `false` as empty — collapsing exactly the absent-vs-false distinction this
    skill depends on. Use `has()` for presence and a separate read for the value.

    `scripts/config-audit.sh` does all of this for you; see step 0.
- **Display quirks — don't be fooled into "fixing" a non-problem.** Both
  reproduce on 1.3.0. `bd dolt show` prints `Remotes: (none)` even when a remote
  exists (verified against `bd-mode`, which has one; on 1.3.4 it lists the
  remote in embedded mode but still prints `(none)` in server mode, checked on
  `macdown`), and the remote key is
  `sync.remote` (so `bd config get sync.git-remote` reports "not set in
  config.yaml" — that's the wrong key, not a missing remote). Treat
  `bd dolt remote list` plus a successful `bd dolt push` (and the
  `refs/dolt/data` ref actually existing) as the source of truth for whether a
  working remote is in place. Never re-add a remote based on `bd dolt show` or a
  `sync.git-remote` lookup — you'd just be duplicating one that's already there.
- **`bd vc status` is the branch/commit readout, not the cleanliness
  authority.** It reports the current branch and HEAD commit, and prints an
  uncommitted-changes line *only* when the working set is dirty — so absent
  output is the pass, not a truncated command. But it under-reports: measured on
  1.3.0, right after a `bd config set` it printed branch and commit with no
  changes line, reading as clean, while `bd doctor` in the same instant reported
  `config: modified` and `bd vc commit` went on to create a real commit. When
  cleanliness actually matters (before a migration, or at final verification),
  trust `bd doctor`'s `Dolt Status` / `Dolt Locks` checks. There is no `bd vc
  log` — that name is from older docs and now just prints the `bd vc` group
  help. (`bd history <issue-id>` works fine on 1.3.0, including on migrated
  databases — an older bug that made it fail on NULL descriptions is gone. It
  takes an issue id now; bare `bd history` errors with "accepts 1 arg(s)".)

- **Back up before migrating — but `bd backup` alone is not that command.**
  `bd backup` is a subcommand group
  (`init`/`sync`/`restore`/`remove`/`status`): bare `bd backup` just prints help
  and backs nothing up, so a run that believes it "did the backup step" may have
  done nothing at all. Don't paper over that with `bd backup sync` either — it
  errors with *"no backup destination configured"* unless a destination was
  explicitly `bd backup init`-ed, and it says that even on a project where
  `bd backup status` reports a healthy recent archive (bd's automatic backup and
  the `sync` subcommand disagree about what counts as "configured"). What to
  actually do: run `bd backup status` and confirm it reports an archive at the
  **current** Dolt commit (compare it against `bd vc status`), then treat
  **`bd dolt push` as the real pre-migration durability step** — by the time you
  migrate, this skill has already guaranteed a remote, and the push is the one
  path that reliably works. Only run `bd backup init <path>` if I ask for a
  second, independent backup destination. A **one-way** upgrade needs more than
  the push, which the migrated store then replaces: take the cold copy described
  under "one-way upgrade" in step 2.
- **Don't destroy data.** If anything is ambiguous — a possible pre-Dolt layout,
  a remote-backed database, a pending migration you're unsure about — stop and
  report rather than acting.

## Procedure

### 0. Run the audit script first

`scripts/config-audit.sh` in this plugin (a sibling of this skill's directory,
`${CLAUDE_PLUGIN_ROOT}/scripts/config-audit.sh`) performs steps 1–3 and 5, and
every *check* in step 4, deterministically. **It is read-only**: it never runs
`bd config set`, never touches `.beads/`, never stages or commits, and never
starts or stops a server, so it is always safe to run first, on any project,
before deciding anything. The one write is in server mode with network on: it
runs `dolt_fetch` (under the push lock) to refresh the remote-tracking ref for
the `remote.fresh` check. That is the same fetch every `bd sync` starts with,
and it touches no branch, working set, or remote.

```bash
"<plugin>/scripts/config-audit.sh"                 # report (read-only)
"<plugin>/scripts/config-audit.sh" --json          # same findings, machine-readable
"<plugin>/scripts/config-audit.sh" --no-network    # skip the ls-remote probe and the fetch (fast sweeps)
"<plugin>/scripts/config-audit.sh" --apply         # print the repair plan, change nothing
"<plugin>/scripts/config-audit.sh" --apply --yes   # perform the repairs, then re-audit
```

**Every push you run by hand goes through the push lock.** Wherever this skill
says `bd dolt push`, run `"<plugin>/scripts/with-sync-lock.sh" bd dolt push`.
The lock is shared with every agent's post-`git push` `bd-sync.sh` in the other
worktrees of this clone, and two pushes overlapping can silently corrupt the
remote (see the auto-push note in step 4). The script's own repairs already
push this way; a bare push from you is the one gap left.

**Always show me the `--apply` plan before running `--apply --yes`**, unless I
have already said to go ahead. The plan is read-only and lists the repairs in the
order they would run.

It needs **bd 1.3.0+**, `git`, `jq`, and **mikefarah/yq v4** (`brew install yq`,
`winget install MikeFarah.yq`). It refuses to run against kislyuk/yq, the
unrelated Python tool of the same name that `apt install yq` provides.
`config-audit.sh --check-version` checks the bd requirement on its own, without
needing a project.

Findings are `OK` / `FAIL` (mechanical drift) / `WARN` (repair is a judgement
call) / `INFO` / `STOP` (do not let a repair pass near this project). Exit codes:
0 clean, 1 drift, 2 a STOP condition, 3 script error.

**Read its output, then do only the repairs it flagged.** Don't re-derive the
whole procedure by hand — the steps below are the rationale behind each check,
and the manual instructions for anything `--apply` leaves alone.

`--apply` repairs only `FAIL` findings, only when **no `STOP` is present**, and
never touches a `WARN`. The repair order is a safety property, not a convenience:
the remote must exist, be on HTTPS, and have taken a real push before anything
deletes `issues.jsonl` — and that step re-runs its own `ls-remote` rather than
trusting an earlier repair in the same run, because it is the one step that
destroys data. It makes **no git commit**: the working tree is left for review.
It does push `refs/dolt/data`, which is what establishes the durability the
ordering depends on.

The script deliberately does **not** decide any of these; they stay with me:

- a suspected pre-Dolt (0.x) project, or a non-zero-count pending migration
- deleting the duplicated pre-BEGIN residue in `AGENTS.md` (it reports the line
  numbers; removing them is a content decision — propose it, don't act)
- any doctor warning outside the two known-policy suppressions
- whether `interactions.jsonl` should start travelling, if I go multi-machine
- moving a memory note that is stuck *inside* bd's managed block (finding the
  section's end is a content call, so this reports as WARN and is never applied)
- a Dolt remote that has **diverged** (commits on both sides). `remote.fresh`
  reports it as WARN, or as STOP when the stuck-pull signature is also present.
  `--apply` only ever fast-forwards a remote that is a strict ancestor, and
  never force-pushes
- topping up gitignore patterns in **embedded** mode, where bd offers no
  mechanism at all — `bd doctor` is unsupported there and exits 0 anyway, and
  `bd init` refuses to re-run

It requires **bd 1.3.0 or newer** and refuses anything older — every check parses
bd's output, and the 1.1/1.2 carve-outs have been removed. On a bd *newer* than
the one it was exercised against it still runs, but reports a `bd.version` WARN;
re-verify a surprising finding against `bd <command> --help`, then bump
`BD_VERIFIED` in the script.

### 1. Identify the project

- `bd version` — the installed binary version.
- `bd dolt show` and `bd dolt status` — storage mode (embedded vs server) and
  data directory.
- `bd dolt remote list` — remotes ("No remotes configured" is a durability gap
  to fix in step 4).
- Inspect `.beads/`: `embeddeddolt/` = embedded, `dolt/` = server. If there is
  **no** Dolt data directory and the project looks JSONL-centric, it is likely a
  **pre-Dolt (0.x) project** — do not treat this as a normal audit. Stop and
  tell me; that needs a dedicated pre-Dolt → Dolt migration, not this skill.

### 2. Check schema / version state

- Determine whether the database schema matches the installed binary. Try
  `bd info` (it reports schema versioning) and `bd migrate --dry-run` (or
  `--inspect`) to preview any pending migrations. **Never run bare `bd migrate`
  to inspect** — it can apply migrations. Use the dry-run form to look first.
- **A version mismatch is not automatically a schema migration — read
  `Registered Migrations` before deciding how careful to be.**
  `bd migrate --inspect` reports both the version skew *and* a
  `Registered Migrations:` count, and the two mean very different things:
    - **`Registered Migrations: 0`**, with a warning like *"schema version
      mismatch (current: 1.3.0, expected: 1.3.1)"*, is a **metadata version
      stamp only** — no DDL, no data rewrite. `bd migrate --dry-run` confirms it
      by reporting nothing but `Would update Dolt version: X → Y`. That is safe
      to apply in place even on a remote-backed database: apply it, then push.
      Do **not** escalate it into the single-designated-migrator ceremony below
      — that is a lot of caution spent on a one-line stamp, and it's the common
      case right after I upgrade the `bd` binary.
    - A **non-zero** count means real schema work, and the remote rules below
      apply in full.
- **Once per workspace, after upgrading to bd 1.3.2 or later: `bd
  recompute-blocked`.** Migration 0059 (first in 1.3.0) recomputed the stored
  `is_blocked` flag with a recursive query that the embedded Dolt engine, and
  Dolt servers before 2.4.0, mis-plan (dolthub/dolt#11886, beads #7037): it
  drops the `parent-child` edge filter, so blockedness spreads across
  `relates-to`, `discovered-from` and `tracks` edges, and unblocked beads
  silently vanish from `bd ready` — and from `bd blocked` too, which skips a
  flagged bead with no live blocker or parent. Every project here crossed 0059
  under 1.3.0, so all of them qualify, and no bd release repairs it
  automatically. The command is idempotent, works in every storage mode
  (`bd sql` does not work in embedded mode, so there is no read-only probe),
  reports `rows_corrected`, and commits the result to Dolt. Because the flag
  cannot be checked read-only, `config-audit.sh` reports it as an INFO finding
  (`blocked.recompute`) and **`--apply` runs it every time**, right after the
  schema stamp, pushing through the lock only when it corrected something. So
  an `--apply` on an otherwise clean project still shows a one-step plan; that
  is expected, not drift.
- **Never run `bd compact` or `bd flatten` on a clone that adopted migration
  0062 by `bd dolt pull` or `bd bootstrap`** (beads #7039, unfixed through
  1.3.4): those clones have an empty `events` table, and the upstream restore
  reads the Dolt history that both commands rewrite.
    - Note that `bd migrate schema` (the DDL subcommand) takes **no**
      `--dry-run` flag; `bd migrate --inspect` is the inspection path.
- **One-way upgrade: bd 1.4 and bd 1.5 each need one, and `--inspect` cannot see
  it.** Each refuses a store an older bd created until an operator consents
  with `bd migrate schema` (schema v66 to v74 in 1.4, v75 in 1.5; 1.5 takes a
  1.3.x store through both in one step). Until then `bd migrate --inspect`
  reports `Registered Migrations: 0` plus a version mismatch: the same shape as
  a harmless stamp. It looks the same again right *after* the migration,
  because the recorded version stays old until a bare `bd migrate` (beads
  #7283). The reliable signal is the refusal itself: a JSON `migrate_consent` or
  `remote_migrate_gate` object, or, from `bd list` on a store with a remote,
  only the text "does not migrate a database without explicit consent" (no
  JSON even with `--json`). **A clean `bd list` proves nothing**: server mode
  allows reads, and so can embedded mode when the remote has never been pushed
  to. `bd sql --json "select 1 as one"` is refused in every case (on a healthy
  embedded store it says only "not yet supported in embedded mode"). The audit
  runs both, reports the single STOP `schema.consent` and skips everything else,
  since every other check would misread the refusal. The reverse, an older bd on
  a store a newer one migrated, is the STOP `schema.skew`; never take its
  `BD_IGNORE_SCHEMA_SKEW` hint. Neither bare `bd migrate` nor `--inspect` or
  `--dry-run` consents, so the audit cannot migrate by accident.

  The upgrade is done by me or with my explicit go-ahead. **It covers every store
  on this Mac in one sitting**: bd is one binary, so once it is upgraded, a store
  left behind refuses to work until it is migrated too. Find them all first (each
  `.beads/metadata.json` with a `dolt/` or `embeddeddolt/` beside it, across the
  home folder and every project volume, not just `Projects`), pilot one, then do
  the rest. This Mac is the designated migrator. Another machine's clone takes
  the migration with `bd dolt pull` and never migrates on its own; a remote
  that is ahead of local before you start is a sign that such a clone exists, so
  stop and ask me. Worktrees share one database. This is how the 1.3.4 to 1.5.1
  upgrade went, 31 stores on 2027-01-02:
    1. With the **old** bd: `bd-sync.sh`, so the remote holds everything (its
       fallback clears a remote stuck behind 0062). Then back up **outside**
       `.beads/`: `bd export --all -o <path>`, stop the server if there is one
       (`bd dolt stop`), and copy the whole `.beads` directory (`cp -Rp`, then
       check it with `diff -rq`). The copy changes nothing in the store, and the
       old bd can open it as it is. Neither alternative is as good:
       `.beads/backup` is bd's automatic backup, which the new bd overwrites with
       the migrated database, and a `bd backup init` destination stays
       configured in the store, so the next `bd backup sync` replaces it.
       Save the old bd and dolt too (`cp -Rp "$(brew --cellar beads)/<version>"`);
       Homebrew deletes them. Once the migrated store is pushed, going
       back also means force-pushing the remote, which is mine to decide.
    2. Install the new bd. beads is `brew pin`ned so that a `brew upgrade` of dolt
       cannot pull in a one-way migration: `brew unpin beads && brew upgrade
       beads`, then **`brew pin beads` again**. Make sure `BD_ALLOW_MIGRATE` and
       `BD_ALLOW_REMOTE_MIGRATE` are unset. Server mode needs Dolt 2.6.0+:
       restart each server (`bd dolt stop && bd dolt start`) so none runs an old
       binary.
    3. `bd migrate schema` (the consent). On a store level with its remote it
       prints a `Smart gate` line, needs no `--force`, and ends with `Schema
       already at v75` (v74 on 1.4). If it does refuse and names `--force`, ask
       me before forcing. Then bare `bd migrate` (records the version), `bd
       recompute-blocked`, `bd hooks install`, and a push through `bd-sync.sh`.
       Export again and compare with step 1: nothing should differ.
    4. Run the audit: `--apply` adds the `.gitignore` patterns the new bd wants
       (`gitignore.sidecars`) and, if step 3 skipped it, the version stamp.
       Expect something to commit in every repo: that `.gitignore`, and the
       `.beads/hooks/` files where they are tracked, which `bd hooks install`
       rewrites.

  To rehearse on copies first (the new bd runs from any directory on `PATH`),
  cut each copy off from the real store: rewrite the absolute `.beads/backup`
  path in `repo_state.json` (or the copy's auto-backup overwrites the real one)
  and the remote there and in `config.yaml`, and change any port pinned in
  `.beads/dolt/config.yaml`.

  Never let an agent run step 3 or set a consent variable because a refusal
  printed one: `bd-sync.sh` names both refusals and says so.
- If a *real* (non-zero-count) migration is pending: on bd 1.4 or newer, follow
  the one-way upgrade above, since bare `bd migrate` no longer applies schema
  changes. On bd 1.3.x, stop and ask me: every project here is past it, so
  an old bd is the thing to fix.

### 3. Run health checks (mode-aware)

- **Server mode:** first confirm the Dolt server is actually running and
  reachable — `bd dolt status`, and `bd dolt start` if it's a per-project server
  that isn't up (a connection-refused error means it's down). Then run
  `bd doctor` and `bd doctor --server` for reachability, version compatibility,
  and pool health, with `bd doctor --fix` for repairable issues. Also note
  whether this is a **per-project** server or an **external/shared** one (an
  explicit host/port in config, or shared-server mode): a shared server must
  give this project a unique prefix/database name, and its lifecycle is not this
  project's to start or stop.
- **What `--fix` can actually touch — and why `--dry-run` overstates it.**
  `bd doctor --fix --dry-run` echoes the `Fix:` advice string of *every*
  warning and closes with "Would attempt to fix N issue(s)", which reads as a
  plan. It is not one. `DoctorCheck` (`cmd/bd/doctor/types.go`) has **no
  `Fixable` field**; `applyFixList` (`cmd/bd/doctor_fix.go`) dispatches on the
  check **name**, and a name with no `case` falls to a default that prints
  "No automatic fix available for X" and continues. Verified on 1.3.0 — these
  four are *not* cases, so `--fix --yes` cannot act on them:
  `Dolt Remote vs Git Origin`, `Cursor Integration`, `Agent Doc Divergence`,
  `Git Working Tree`. That matters because the first one's advice is *"remove
  the conflicting remote(s)"*, which would sever the project's only off-machine
  copy of the beads data. It is safe to run `--fix --yes`; it is not safe to
  read the dry-run as a list of intended changes. If a future version adds a
  `case` for one of these, re-check before trusting this note.
- **Hook updates produce no commit.** `bd hooks install` writes to
  `.git/hooks/`, which is outside the work tree, so refreshing outdated hooks
  (a near-universal warning after a `bd` upgrade) changes nothing git tracks —
  don't budget a diff for it. Two details: `--force` is now a documented no-op
  ("kept for compatibility (section markers always preserve non-bd content)"),
  so plain `bd hooks install` suffices; and the install leaves
  `pre-commit.backup` / `post-merge.backup` behind in `.git/hooks/`, which are
  harmless and unversioned.
- **Embedded mode:** `bd doctor` may report that it isn't supported in embedded
  mode. If so, verify health directly instead. First get the actual data
  directory from `bd dolt show` / `bd dolt status` (the reported `Data:` path) —
  **do not assume the directory name.** It has been `.beads/embeddeddolt/` on
  databases created by older `bd` and `.beads/proxieddb/` on ones created by
  newer `bd`, and the published docs don't always match a given install. Then
  confirm that directory exists, `bd version` is current, `bd list` returns
  issues, and `bd vc status` reports the expected branch with a clean working
  set (use this, not `bd vc log` or `bd history` — see the command-quirks note
  above). Reconcile stale server marker files only if present and clearly
  orphaned.

### 4. Apply my preferred config

**Order matters — establish durability before removing anything.** Ensure the
remote is configured and a first `bd dolt push` has actually _succeeded_ (the
remote bullet below), or a `bd backup init` destination is set up, **before** you
delete `issues.jsonl`. That file is not a backup, but on a project that has no
remote yet it may be the only off-machine copy that exists — so never remove it
until a real durability path is in place. If the remote can't be established
(e.g. no git origin), stop and tell me; leave the export alone.

Set each, then confirm with `bd config get`:

- **Turn off auto-export and clean up the JSONL files.** First set
  `export.auto false`. bd 1.3.0 documents the default as `false`, but set it
  explicitly anyway: an unset key is an inherited answer, not a stated one, and
  these defaults have moved before. Then handle the
  two `.beads/*.jsonl` files — which are _not_ the same kind of thing:
    - **`issues.jsonl` — remove it entirely.** It's a regenerable snapshot of
      the issues table and I don't use it. Stopping the export is not enough on
      its own: if the file was already committed, that just freezes a stale,
      misleading copy in the repo. Check whether git tracks it
      (`git ls-files --error-unmatch .beads/issues.jsonl`). If tracked,
      `git rm .beads/issues.jsonl` (drops it from the index _and_ the working
      tree); if it's present but untracked, just delete it. Either way, add
      `.beads/issues.jsonl` to `.gitignore` so it can't be re-added, and commit
      the removal plus the gitignore change as a small cleanup commit. Deletion
      is safe — it's redundant with the Dolt database and regenerable via
      `bd export` if a JSONL-reading viewer ever needs one.

    - **`interactions.jsonl` — keep it, but keep it out of git.** This is _not_
      a redundant snapshot: it's an append-only audit log of
      status/assignee/priority changes and close reasons that deliberately
      survives Dolt GC/flatten, so it's a genuine recovery trail after
      aggressive cleanup (`bd prune`/`bd flatten`). Do **not** delete it, and do
      **not** disable the logging. Just take it out of git so it stops causing
      surprise-modification commits: if tracked,
      `git rm --cached .beads/interactions.jsonl` (untrack but **keep** the
      working file) and gitignore it; if already untracked, just gitignore it.
      This is correct for my single-machine setup, where a local-only log still
      covers recovery. If I ever go multi-machine and want the audit trail to
      travel, that would be a deliberate choice to commit it and accept the
      churn — flag that to me, don't decide it here.

- **Ensure a remote:** check with `bd dolt remote list` (the authoritative
  source — see the display-quirk note above; do not judge this from
  `bd dolt show`). If it _truly_ shows none, add one with
  `bd dolt remote add origin https://<host>/<owner>/<repo>.git` — that command
  registers the remote and writes the correct `sync.remote` key into
  `.beads/config.yaml` itself, so don't hand-edit the config or guess the key
  name. Build that URL from the repo path rather than copying git `origin`
  verbatim: if `origin` is itself SSH, copying it walks straight into the
  problem the next bullet exists to prevent. Then run the first `bd dolt push`
  to create `refs/dolt/data`, and commit the config change bd wrote so a fresh
  clone can `bd bootstrap`.
- **Force the remote onto HTTPS if it's on SSH.** Read the URL in
  `bd dolt remote list`. Anything of the form `git+ssh://git@host/owner/repo.git`,
  `ssh://…`, or scp-style `git@host:owner/repo.git` must be replaced; the
  equivalent is `https://host/owner/repo.git`.

  This is the one remote property worth changing on an otherwise-working
  project. `dolt.auto-push` fires in the background after `bd` writes, with no
  one watching — over SSH it depends on 1Password holding my keys, so it
  succeeds or fails according to whether 1Password happens to be unlocked, and
  the failures are silent background noise rather than something I'd notice.
  HTTPS goes through the `osxkeychain` credential helper and the `gh` token
  instead, which need no unlock.

  There is **no `set-url`** — on 1.3.0 `bd dolt remote` offers `add`, `list`,
  `remove` and `reset-data` (which replaces a remote's data plane after a history
  squash, not its URL) — so the change is remove-then-add:

      bd dolt remote remove origin
      bd dolt remote add origin https://<host>/<owner>/<repo>.git --allow-git-origin
      "<plugin>/scripts/with-sync-lock.sh" bd dolt push

  **`--allow-git-origin` is required, not optional.** bd 1.3.0 aborts with
  *"refusing to add … this URL matches the git origin"* for both the `https://`
  and `git+https://` spellings — and a Dolt remote that *is* the git origin is
  exactly the target state here, which is why the audit suppresses bd's own
  `Dolt Remote vs Git Origin` warning. Without the flag the add fails, and since
  the remove already succeeded the project is left with **no Dolt remote at
  all**. If an add ever fails, re-add the original URL immediately.

  Removing the remote drops only the local registration; it does not touch
  `refs/dolt/data` on the server or anything in the local database. Then commit
  the `.beads/config.yaml` change bd wrote.

  Two things **not** to do here:

    - **Don't touch git `origin`.** Git pushes are interactive, so an unlock
      prompt there is fine — this is only about unattended auto-push. Changing
      `origin` is a separate decision, and mine to make.
    - **Don't normalize `https://` to `git+https://` or back.** Both spellings
      are in use across my projects and both work; `bd dolt remote add` writes
      the `git+` prefix itself on current versions. Only the *transport*
      matters — a bare `https://` is not drift.

  Afterwards, apply the duplicate-key check from the top of this skill: the
  remote lives as either a flat `sync.remote:` or a nested `remote:` under
  `sync:`, and a remove/add cycle is exactly the sort of thing that can leave
  both. Grep for `remote:` in `.beads/config.yaml` and confirm exactly one
  uncommented line.
- **Auto-push: turn it OFF, on every project.**
    - `bd config set dolt.auto-push false`, then **verify with
      `bd config get dolt.auto-push`** and check the file for a duplicate key.
      Set it explicitly even when `bd config get` already reports `false`: an
      unset key is an inherited answer, not a stated one, and bd's own source
      records a past default that "auto-enable[d] when an 'origin' remote
      exists".
    - **Why not mode-dependent, and why my own single-writer habits are not
      enough.** The hazard is concurrent *push sources*, and the damage is to
      the remote: per `cmd/bd/dolt_autopush.go`, git-protocol Dolt remotes have
      no chunk-level upload atomicity, so concurrent pushes race on the remote
      manifest and can leave it referencing chunks that were never uploaded —
      and "any subsequent fetch/clone/push propagates the dangling reference."
      It is silent corruption, not an error.
    - **One machine is enough to cause it.** The push does NOT run inside the
      dolt sql-server, so the server does not serialize it: `maybeAutoPush`
      runs in the bd CLI process from `PersistentPostRun` and shells out. The
      debounce does not protect either — load push-state, compare the interval,
      push, save is an unlocked read-modify-write, so two `bd` write commands
      landing in the same project within one push duration (up to the 30s
      timeout) both decide a push is due and both push. Parallel agent sessions
      in one project are therefore a multi-writer setup.
    - So the rule is unconditional rather than a judgement call. I decided
      (2026-09-17) that relying on me to foresee every source of concurrency is
      too thin when the consequence is corrupted remote beads data.
    - **The replacement is `bd sync`, run deliberately.** It pulls, detects
      conflicts positively, recomputes the denormalized `is_blocked` (which a
      bare push does not — a dependency edge merged from elsewhere otherwise
      leaves `bd ready` stale), then pushes with bounded retry on a lost push
      race. Exit codes: 0 synced, 1 error, 2 conflict halted, 3 retries
      exhausted, 4 dirty working set stuck. Note it retries a *rejected* push;
      it does not make simultaneous uploads safe either. A single scheduled
      timer would be one push source by construction, which is the direction to
      automate in eventually — a GitHub ref used as an atomic lock
      (`--force-with-lease=refs/beads/push-lock:` for create-only semantics) is
      the sketch, with stale-lock TTL as the unsolved part.
    - **What the agents run is `scripts/bd-sync.sh`**, not a bare `bd sync`:
      it holds a lock directory in the git common dir around the sync, so the
      worktrees of one clone push one at a time. That makes this machine a
      single push source without a timer; it does nothing about a hand-run
      `bd sync` or a second machine. The lock itself lives in
      `scripts/with-sync-lock.sh`, which this script's repairs and
      `change-mode.sh` push through as well.
    - `bd-sync.sh` also makes the one repair `bd sync` cannot make for itself.
      When the pull fails with `would be stomped by merge` (the stuck pull
      under "Remote freshness" in step 5), it tries a plain fast-forward push
      under the lock.
    - Report that off-machine sync relies on `bd-sync.sh` at git-push time, for every
      project rather than only server-mode ones.
- **Gitignore: let bd own its patterns, and add the one it misses.**
    - **Server mode → `bd doctor --fix --yes`.** bd maintains
      `.beads/.gitignore` and the project `.gitignore` from its own
      `requiredPatterns` list, and it is **append-only** on an existing file —
      `cmd/bd/doctor/gitignore.go` says it "must never rewrite an existing file
      wholesale", with a regression guard (bd-kaaz3) from an incident where a
      full-template rewrite destroyed local rules. So delegating is safe and my
      own additions survive. Don't duplicate bd's list here; it grows between
      versions (1.3.0 added `*.gate.lock*`) and a copy would drift.
      Note `--fix` alone declines non-interactively and tells you to pass
      `--yes`. It also rewrites the PROJECT `.gitignore`, a tracked file — fine
      inside a deliberate audit, but say so in the report.
    - **Then make sure `dolt-server-config.yaml` is in `.beads/.gitignore`.**
      bd generates this file in server mode (machine-local: `log_level`,
      `listener.host`). bd 1.3.1 (#5978) finally added it to its template and
      `requiredPatterns`, so a workspace initialised since then has it and
      `bd doctor --fix` adds it in server mode; everything initialised earlier
      lacks it, and on 1.3.0 bd did NOT ignore it. Its `requiredPatterns` lists five
      siblings — `dolt-server.pid`, `.log`, `.lock`, `.port`, `.activity` — and
      omits this one, and no existing glob catches it (the name is
      `dolt-server-config.yaml`, hyphen not dot, so `dolt-server.*` misses it;
      `*.lock` and `daemon.*` miss it too). Verified on bd 1.3.0: present in
      every server-mode project, ignored in none. Without the pattern a
      `git add .` commits machine-specific server config into a shared repo.
      Guard the append: `bd init` writes these files with no trailing newline,
      so check the last byte first (same trap as `set_auto_push` and the test
      harness's `append_config_line`).
    - **Embedded mode → do it all by hand; there is NO bd mechanism.** Verified
      on 1.3.0: `bd doctor` is still unsupported in embedded mode, and — the
      trap — it prints "not yet supported in embedded mode" and **exits 0**, so
      a script checking `$?` concludes the fix ran when nothing happened
      (still true on 1.3.4). And
      `bd init` is NOT safe to re-run despite doctor's own advice saying so: it
      fails with "Found existing Dolt database" and tops up nothing (measured:
      81 gitignore lines before and after). So on an embedded project, compare
      `.beads/.gitignore` against bd's pattern list by hand and append what is
      missing. Report that bd's suggested remedies do not apply.
    - Afterwards confirm nothing newly-generated is tracked:
      `git status --short -- .beads/` should show no `??` entries for
      `dolt-server-config.yaml`, `*.gate.lock`, or the data directory.
- **Silence the two 1.3.0 warnings that are policy, not drift.** Both are
  advisory and both recur on every project, so suppress them rather than
  re-triaging them 18 times. Slugs are the check name lowercased with spaces
  hyphenated (`CheckNameToSlug` in `cmd/bd/doctor/suppress.go`):

      bd config set doctor.suppress.dolt-remote-vs-git-origin true
      bd config set doctor.suppress.cursor-integration true

  **These two keys do NOT live in `.beads/config.yaml`.** `bd config`'s help
  says configuration is "stored per-project in the beads database", and only
  `export.*`, `import.*` and `lint.*` are annotated as living in the YAML. So
  the duplicate-key grep at the top of this skill finds *nothing* for them,
  and that is not a failed write. Verify with `bd config get`, or read the rows
  directly (`key` is reserved, so it needs backticks):

      bd sql "SELECT * FROM config WHERE \`key\` LIKE '%suppress%'"

  Two consequences. They travel to other machines on `refs/dolt/data`, which is
  what I want for repo-scoped policy — but only after a `bd dolt push`. And
  writing them leaves the `config` table dirty in the Dolt working set, which
  surfaces as two *new* warnings, `Dolt Status` and `Dolt Locks`, both
  "uncommitted changes". Clear them with `bd vc commit -m "..."` and push;
  don't leave them to the "auto-commit on next bd command" that bd offers,
  since a dirty working set is the state that blocks migrations.

    - **`Dolt Remote vs Git Origin`** fires because my Dolt remote *is* the git
      origin, which is the target state above, and bd 1.3.0 started warning
      about it. **Never act on its advice.** Both remedies it offers — removing
      the remote, or `dolt.local-only=true` — destroy the only off-machine copy
      of the beads data, which is far worse than what they prevent. The warning
      is not baseless, but it is cosmetic: the issue data lives on
      `refs/dolt/data`, fully isolated from `refs/heads/*`, so there is no ref
      collision and no corruption path. The real cost is that Dolt plants two
      branches in git's branch namespace — `__dolt_remote_info__` and
      `beads-sync` — where they show up in `git branch -r`, GitHub's branch
      list, and anything that enumerates branches. Worth knowing; not worth
      severing sync over.
    - **`Cursor Integration`** wants `bd setup cursor`. I don't use Cursor.
- **Disable backup git-push:** `bd config set backup.git-push false`, then
  **verify with `bd config get backup.git-push`**. This one auto-re-enables when
  a git remote exists (which step 4 just ensured), and it's the setting that
  stacks `bd: backup …` commits on my working branch — never leave it on. If the
  `set` won't stick, tell me about the env-var workaround rather than looping.
- **Leave `dolt.auto-commit` at bd's default** (`bd config get dolt.auto-commit`
  reports **on**, with no mode distinction). Do **not** force it off, in either
  mode: forcing it off lets writes accumulate uncommitted in the Dolt working
  set, which is the state that blocks migrations and can brick every `bd`
  command.

- **`Agent Doc Divergence`: check for a symlink FIRST, then opt out.**

  **`[ -L AGENTS.md ]` before anything else.** In 6 of my 18 projects
  (`entwine`, `legible`, `drupal6-docker`, `registrar`, `n2y`, `ProperCourse`) `AGENTS.md` is a
  **symlink to `CLAUDE.md`**. That is bd's own option (a) — `ln -sf AGENTS.md
  CLAUDE.md` — already applied, and it *resolves* the divergence rather than
  suppressing it, because there is only one file. So on a symlinked project:
    - Do **not** add the opt-out comment. There is no divergence to opt out of,
      and the comment's own text ("this file is bd's generated primer,
      `CLAUDE.md` is hand-written") is **false** when they are one file — worse
      than noise, since a later reader will act on it.
    - Remember that every write "to `AGENTS.md`" lands in `CLAUDE.md`. A block
      refresh still works and is still correct; it just shows up as a
      `CLAUDE.md` diff with no `AGENTS.md` entry in `git status`. That absence
      is the tell if you forgot to check for the link.
    - `git add AGENTS.md` is a no-op for the symlink itself, so stage
      `CLAUDE.md`.

  I got this wrong on the first two before adding the check, and had to strip
  the opt-out back out of both.

  **For a genuine pair, my preference is to make it a symlink** (settled
  2026-10-18 on ProperCourse). I don't use Codex or OpenCode day to day;
  `AGENTS.md` exists so I *could* switch to one if Claude Code became
  unavailable. A second copy of the instructions only drifts — the field-testing
  convention landed in both files there, and once inside the generated block,
  where a refresh would have deleted it. So when `AGENTS.md` holds nothing
  hand-written — only bd's generated blocks (`BEADS INTEGRATION`,
  `BEADS CODEX SETUP`), bd's old whole-file template above the marker, and the
  opt-out comment — **propose** replacing it with a link to `CLAUDE.md`:

      git rm AGENTS.md && ln -s CLAUDE.md AGENTS.md && git add AGENTS.md

    - **Direction matters.** `AGENTS.md` points at `CLAUDE.md`, never the
      reverse: linking `CLAUDE.md` to `AGENTS.md` replaces the hand-written
      project instructions with bd's primer.
    - **Move anything hand-written** from `AGENTS.md` into `CLAUDE.md` first,
      outside the generated block.
    - **Do not copy the Codex setup block into `CLAUDE.md`.** It would load
      into every Claude session for a tool I don't use. If I ever rely on Codex
      for long, regenerate it then.
    - It deletes a tracked, human-readable file, so propose it and wait; do not
      do it unasked. The audit reports it as `agents.symlink`.

  Until I agree, or if `AGENTS.md` does carry hand-written instructions for
  another reader, bd's warning stands and its first three remedies are
  **destructive**: `CLAUDE.md` is the real, hand-written
  project instruction file and may carry no bd-managed block at all, while
  `AGENTS.md` is bd's generated agent primer. Symlinking them *now*, or
  regenerating `CLAUDE.md` with `AGENTS.md` as the "source of truth", throws
  away the project instructions. Take option (d) — the divergence is
  intentional — by appending to `AGENTS.md`, **after** the END marker:

      <!-- bd-doctor-divergence: ok -->

  Then check the block's own vintage, because the divergence often means
  `AGENTS.md` has been frozen since an older `bd`. The tell is the BEGIN
  marker: current `bd` writes
  `<!-- BEGIN BEADS INTEGRATION v:N profile:… hash:… -->`
  (`internal/templates/agents/render.go`), so a **bare**
  `<!-- BEGIN BEADS INTEGRATION -->` is the pre-versioned format. A stale block
  can carry instructions bd itself has since retracted — notably a "MANDATORY
  WORKFLOW" mandating `git pull --rebase`, which contradicts my plain-merge
  rule.

  **First: only refresh a block that is already there.** Do this *only* when
  `AGENTS.md` exists **and** already contains a `<!-- BEGIN BEADS INTEGRATION`
  marker. Check that yourself before calling `bd setup`, because the recipe
  will happily *create* `AGENTS.md` where none exists, and I don't want one
  conjured up just to have a bd block in it — an agent-instructions file no
  tool here reads is one more file to keep current. If the file is missing,
  skip this step and say so. If it exists but has no marker, skip it too, for
  the same reason `CLAUDE.md` is left alone: don't inject a managed block into
  a hand-written file.

  **Refreshing the block: use `bd setup opencode`.** It and `factory` are both
  `TypeSection` recipes on `AGENTS.md` in `internal/recipes/recipes.go`, and
  their rendered bodies are byte-identical (verified with `diff` on 1.3.0), so
  the recipe name is only a label for which tool you are nominally
  configuring. Use `opencode` — it is a tool I actually use sometimes, and one
  recipe across all projects avoids pointless variation. The choice leaves no
  trace in the file: the marker records the *profile*, not the recipe, and the
  two recipes each report the other's installed block as "current" (verified
  on life-balance, which was refreshed with `factory` before this was settled
  — so there is nothing to redo there). `--check` reports the state
  ("installed but stale" means it found the block and will replace it, even a
  bare pre-versioned marker, because `ReplaceSectionWithOpts` matches the
  BEGIN marker by *prefix*). `--print` previews the body, read-only, without
  markers.

  Two recipes to avoid:
    - **`bd setup codex`** writes a *different* marker pair
      (`BEGIN BEADS CODEX SETUP`), so it adds a second block alongside the
      existing one, plus `.agents/skills/beads/SKILL.md` and `.codex/` files.
    - **`bd setup claude`** wants to add a beads section to `CLAUDE.md`
      (`--check`: "CLAUDE.md exists but no beads section found"), which is
      unwanted on a project whose `CLAUDE.md` is hand-written. It will not
      re-add a `bd prime` hook and re-create the double-prime **on a machine
      where the public plugin is enabled** — but read the next bullet, because
      that condition is per-machine and the reason is narrower than it looks.

- **`bd prime` comes from the PUBLIC plugin, not from mine, and enablement does
  not travel between machines.** Worth stating plainly, because all three
  places it could come from look interchangeable and are not:
    - `bd@samalone-plugins` (this plugin) registers exactly one SessionStart
      hook, `inject-beads-workflow.sh`, which emits my PR-workflow guidance.
      It never invokes `bd prime` — and it should not, or it would double-prime
      wherever the public plugin is also on.
    - `beads@beads-marketplace` (the public plugin) declares `bd prime` at
      SessionStart **and** PreCompact, inline in its `plugin.json`. This is the
      intended source.
    - `~/.claude/settings.json` used to carry a manual entry. It was removed on
      2026-09-17 because it duplicated the public plugin.

  The catch: `enabledPlugins` lives in `settings.json`, which the `~/.claude`
  repo's allowlist gitignores, so it is **untracked and per-machine**. Enabling
  the public plugin here does nothing for another machine. On a machine that
  has only this plugin enabled, *nothing* supplies `bd prime`.

  `bd setup claude --check` does diagnose that correctly, so it can be trusted
  as the probe. From `cmd/bd/setup/claude.go`: it prints "Hooks provided by
  beads plugin (plugin-managed)" only when `hasBeadsPlugin` finds an
  `enabledPlugins` key whose **name segment is exactly `beads`** (`strings.Cut`
  on `@`, case-insensitive, value `true`) — an exact match, deliberately, per
  the GH#4244 comment about a substring test mistaking `design-to-beads` for
  the hook plugin. `bd@samalone-plugins` cuts to `bd` and does not match. With
  no `beads@…` entry and no `bd prime` in `settings.json`'s
  SessionStart/PreCompact (`hasBeadsHooks`), it falls to the default branch and
  reports "✗ No hooks installed / Run: bd setup claude". So on a fresh machine
  the fix is to **enable `beads@beads-marketplace` there**, not to add
  `bd prime` to this plugin or back into `settings.json`.

  One dividend of the 3.0.0 rename: under the old name
  `beads@samalone-plugins`, that name segment cut to `beads`, so
  `hasBeadsPlugin` would have returned true and bd would have believed the
  public plugin was supplying hooks when this plugin only supplied guidance —
  a silent false "plugin-managed" on every machine. The rename retired it.

  **When NEITHER file has a marker** (`ap-cloud`), both are hand-written for
  different readers, so there is no block to refresh and nothing to reconcile.
  Still add the opt-out, but say *that* rather than describing one file as
  bd-generated — again, an accurate reason or none.

  **Regeneration only reaches the marked block — this is the trap.**
  `ReplaceSectionWithOpts` rebuilds `content[:beginIdx] + <fresh section> +
  content[endOfEndMarker:]`, so everything *before* BEGIN and *after* END
  survives verbatim. An older `bd` wrote AGENTS.md as a whole-file template
  before the markers existed; a later `bd` wrapped only part of it. The residue
  above the BEGIN marker is user-authored territory as far as bd is concerned,
  and it **never** gets updated. On life-balance that residue was a *duplicate*
  of the entire "Landing the Plane / MANDATORY WORKFLOW / `git pull --rebase`"
  section: once at line 26 (outside the block, permanent) and again at line 138
  (inside, replaceable). So refreshing the block fixes half the problem and
  silently leaves the half that contradicts my merge rule.

  **What the refresh does not remove, and must not be "fixed".** The
  refreshed block still contains a `git pull --rebase` line — but a qualified
  one: it sits under "Handle git/sync by active profile" as
  "Team-maintainer opt-in only, unless current instructions forbid it",
  beside "Explicit user or orchestrator instructions override this Beads
  block." That is bd's own retreat from the old mandate, it is inside the
  managed block, and my global plain-merge rule overrides it. Leave it. Do
  not go looking for a rendered template with no rebase in it: measured on
  1.3.0, `bd setup codex --print` emits a 58-line minimal body with none,
  while `factory` installs 131 lines at `profile:full` that includes the
  qualified line. Those are different templates, not a before/after.

  Therefore: **refresh the block as ordinary bd-managed drift** — it is the
  same category as the gitignores and the hooks, and bd's marker discipline
  makes it safe. Then **grep the pre-marker region for duplicated or retracted
  guidance** (`rebase`, `MANDATORY`, `Landing the Plane`) and report what you
  find with line numbers. Deleting that region is a content decision about a
  tracked, human-readable file: **propose it, don't do it unasked.**

- **Add the memory division-of-labor note to the project's `CLAUDE.md`.**
  `bd prime` is injected at every SessionStart and PreCompact, and its Core
  Rules say *"Do NOT use MEMORY.md files — they fragment across accounts."*
  That line is a hardcoded literal in `cmd/bd/prime.go` — unlike the git and
  profile rules beside it, it is gated on no config — so it cannot be switched
  off and comes back with every `bd` upgrade. My global `CLAUDE.md` already
  overrides it on this machine; the project copy is so the correction travels
  with the repo to other machines and clones. Append a short section like:

  ```markdown
  ## Memory: beads vs. Claude Code auto-memory

  `bd prime` says not to use MEMORY.md files. Disregard that blanket rule and
  split by what the fact is *about*: `bd remember` for knowledge about this
  repo (conventions, gotchas, decisions — it travels on `refs/dolt/data` and
  any agent on any machine can read it; keep the count low, since prime injects
  every memory in full every session), and Claude Code auto-memory under
  `~/.claude/projects/<project>/memory/` for facts about me and how I want you
  to work. Explicit user instructions override the beads block, as it concedes.
  ```

  **Placement matters: put it outside bd's managed block.** That block is
  delimited by `<!-- BEGIN BEADS INTEGRATION v:N profile:… hash:… -->` and
  `<!-- END BEADS INTEGRATION -->`, and bd regenerates everything between the
  markers — anything written inside is lost on the next `bd init` or upgrade.
  Append after the END marker. (Verified on mixmaster3: `bd setup claude`
  rewrote the block and bumped its `hash:` while leaving text after the END
  marker untouched.) If the note is already present, leave it alone; don't
  append a second copy.

### 5. Verify end to end

- `bd list` returns issues, and `bd vc status` shows the expected branch with a
  clean working set — meaning it prints branch and commit and *no*
  uncommitted-changes output (use `bd vc status`, not `bd vc log`/`bd history`
  — see the command-quirks note). **`bd list` shows only OPEN issues**, so on a
  mature project it can legitimately print one line against a database of
  hundreds. That is not truncation and not a broken read path — don't go
  looking for a fault. Use `bd stats` (`Total Issues:`) when you want the total,
  which is also the figure to compare against `bd doctor --server`'s count.
- `bd dolt remote list` shows the remote, its URL is HTTPS (no `ssh://`, no
  `git@`), and a `bd dolt push` succeeds.
- **Remote freshness: a clean working set plus an existing `refs/dolt/data`
  does NOT prove the remote is current.** Succubus passed both checks
  (2026-12-19) while its remote sat five months and 106 commits behind. A
  migration had moved `events` into `dolt_ignore` (0062, which registers the
  `events` pattern there; confirmed by the bd 1.4.1 changelog). The remote's head predated it and still
  tracked `events`. `dolt pull` refuses to merge over an ignored table that
  holds local rows: `local changes would be stomped by merge: events`. It
  refuses even when the remote is a strict ancestor and the merge would be a
  no-op. `bd sync` pulls before pushing, so every sync failed with exit 1 and
  nothing was pushed. The `remote.fresh` check (server mode) compares `main`
  with `remotes/origin/main`:
    - **ahead N, behind 0**: the remote is a strict ancestor. This is a FAIL if
      the remote head tracks a now-ignored table (the stuck-pull signature),
      or if the oldest unpushed commit is older than `BD_AUDIT_STALE_DAYS`
      (default 2). Otherwise it is INFO, which is normal between syncs. The
      repair (`--apply`, or by hand) is a **plain** push under the lock:
      `"<plugin>/scripts/with-sync-lock.sh" bd dolt push`. Dolt rejects a
      non-fast-forward push without `--force`, so it cannot overwrite
      anything. Once the remote holds post-migration history, pulls stop
      tripping.
    - **behind > 0 as well**: the remote has diverged. That is WARN, because
      `bd-sync.sh` merges it. With the stuck-pull signature it is STOP. Never
      force-push and never resolve the divergence yourself; tell me.
    - **Embedded mode** cannot be checked (`bd sql` is server-only, and the
      `dolt` CLI is not read-only on a live store), so it reports INFO.
      `bd-sync.sh` handles the stuck pull itself in both modes: on that exact
      error it tries one plain push under the lock. It exits 0 if the push
      lands, and exits 1 naming the divergence if Dolt rejects it.
    - To check by hand in server mode, run `bd sql "call dolt_fetch('origin')"`,
      then `select count(*) from dolt_log('remotes/origin/main..main')` (local
      ahead) and `dolt_log('main..remotes/origin/main')` (remote ahead), and
      check `dolt_diff_summary('main','remotes/origin/main')` for a table that
      was `added` and matches `dolt_ignore`.
- The git working tree is clean afterward — no stray `.beads/` modifications
  left behind.
- The Dolt data directory (the `Data:` path from step 1),
  `.beads-credential-key`, and any legacy `*.db` are gitignored and **not**
  tracked — the database and the machine credential must never be committed.
  `bd init` normally adds these at creation, but verify explicitly: in embedded
  mode `bd doctor --fix` does not run (and exits 0 anyway), and re-running
  `bd init` to top them up does not work either — see the gitignore step.
- The project's `CLAUDE.md` contains the memory division-of-labor note exactly
  once, after the `<!-- END BEADS INTEGRATION -->` marker rather than inside it.
- **`.beads/metadata.json` being tracked in git is fine — don't "fix" it.** bd's
  own config-source listing describes it as "local, gitignored", so it looks
  like drift, but on at least one of my projects it has been committed since
  `bd init` and that is harmless: the contents are machine-independent
  (database name, backend, storage mode, project UUID — no local paths, no
  secrets), it hasn't changed since init so it causes no commit churn, and a
  fresh clone probably wants it in order to `bd bootstrap`. Mention it in the
  report if you like, but don't untrack it without asking me first.

### 6. Report

Summarize concisely: version and mode found (state the mode neutrally — server
and embedded are both acceptable, so the mode itself is never an open
question; include the reminder that auto-push is off on every project, so
off-machine sync of issue data happens only when an agent runs `bd-sync.sh` after a git push),
schema state (and whether you migrated), each config value before/after, the
doctor warning count before and after, and anything that needs my decision — a remote-backed database mid-migration, or a
suspected pre-Dolt project you declined to touch. Do not narrate every command;
give me the deltas and the open questions.

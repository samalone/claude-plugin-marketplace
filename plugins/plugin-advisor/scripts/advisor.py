#!/usr/bin/env python3
"""plugin-advisor: cross-project usage audit for Claude Code plugins and skills.

Subcommands
  scan     usage matrix as JSON (read-only)
  advise   recommendations as JSON, or a table with --text (read-only)
  set      change one enabledPlugins or skillOverrides entry in one settings
           file, safely (the only subcommand that writes)

Data sources, most trusted first: settings files (user < project < local, key
by key), installed_plugins.json, the lifetime counters in .claude.json, and
session transcripts. The transcript format is internal to Claude Code and
changes between releases; every record shape relied on is counted in
`format_check`, so a format change reads as zeros there, not as "unused".

Python 3.8+, standard library only.
"""
import argparse
import json
import os
import re
import sys
import tempfile
import time
from collections import defaultdict
from pathlib import Path

CHARS_PER_TOKEN = 4

# Names harvested from disk and transcripts are untrusted. Anything outside
# this set is reported as suspicious and never written anywhere.
SAFE_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:@/ +-]*$")
CMD_RE = re.compile(r"<command-name>/?([^<\s]+)</command-name>")
# "- name: description" or "- dir (frontmatter-name): description"; names
# contain ":" (plugin:skill) but never a space.
LISTING_LINE = re.compile(r"- (\S+?)(?: \([^)]*\))?: ")
SKILL_OVERRIDE_VALUES = ("on", "name-only", "user-invocable-only", "off")


# ------------------------------------------------------------------ paths

def claude_dir():
    return Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")


def claude_json():
    # With CLAUDE_CONFIG_DIR set, Claude Code keeps .claude.json inside it.
    if os.environ.get("CLAUDE_CONFIG_DIR"):
        return claude_dir() / ".claude.json"
    return Path.home() / ".claude.json"


def load_json(p):
    try:
        with open(p) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def tokens(n_chars):
    return int(round(n_chars / CHARS_PER_TOKEN))


def norm_mcp(name):
    return re.sub(r"[^a-zA-Z0-9_-]", "_", name)


# ------------------------------------------------------------------ inventory

def plugin_inventory(cdir):
    data = load_json(cdir / "plugins" / "installed_plugins.json") or {}
    out = {}
    for key, installs in (data.get("plugins") or {}).items():
        name, _, marketplace = key.partition("@")
        info = {
            "key": key, "name": name, "marketplace": marketplace,
            "installs": [{"scope": i.get("scope"), "projectPath": i.get("projectPath"),
                          "version": i.get("version")} for i in installs or []],
            "skills": [], "commands": [], "agents": [], "hook_labels": [],
            "hook_events": [], "mcp_servers": [], "lsp": False,
        }
        path = Path(installs[-1].get("installPath") or "") if installs else None
        if path and path.is_dir():
            sd = path / "skills"
            if sd.is_dir():
                info["skills"] = sorted(p.name for p in sd.iterdir() if (p / "SKILL.md").is_file())
            for sub, field in (("commands", "commands"), ("agents", "agents")):
                d = path / sub
                if d.is_dir():
                    info[field] = sorted(p.stem for p in d.glob("*.md"))
            manifest = load_json(path / ".claude-plugin" / "plugin.json") or {}
            hook_map = dict((load_json(path / "hooks" / "hooks.json") or {}).get("hooks") or {})
            if isinstance(manifest.get("hooks"), dict):
                hook_map.update(manifest["hooks"])
            for event, groups in hook_map.items():
                info["hook_events"].append(event)
                for g in groups or []:
                    for h in (g or {}).get("hooks", []):
                        # A hook_success record's `command` is the hook's
                        # statusMessage when it has one, else its command.
                        label = h.get("statusMessage") or h.get("command")
                        if label:
                            info["hook_labels"].append(label)
            mcp = manifest.get("mcpServers")
            if not isinstance(mcp, dict):
                mcp = (load_json(path / ".mcp.json") or {}).get("mcpServers") or {}
            info["mcp_servers"] = sorted(mcp)
            info["lsp"] = bool(manifest.get("lspServers")) or (path / ".lsp.json").is_file()
        info["invocable"] = bool(info["skills"] or info["commands"] or info["agents"]
                                 or info["mcp_servers"])
        out[key] = info
    return out


def user_skills(cdir):
    d = cdir / "skills"
    if not d.is_dir():
        return {}
    return {p.name: {"symlink": p.is_symlink()} for p in sorted(d.iterdir())
            if (p / "SKILL.md").is_file()}


def settings_entries(path):
    s = load_json(path) or {}
    return dict(s.get("enabledPlugins") or {}), dict(s.get("skillOverrides") or {})


def project_settings(project):
    return {scope: Path(project) / ".claude" / fn
            for scope, fn in (("project", "settings.json"), ("local", "settings.local.json"))}


def is_user_settings(path):
    """True when a project's settings file is the user settings file itself,
    as it is for a session run from $HOME outside any repository."""
    try:
        return os.path.realpath(str(path)) == os.path.realpath(user_settings_path())
    except OSError:
        return False


def effective_enablement(project, user_enabled):
    """Key by key, user < project < local. {key: (value, scope)}."""
    eff = {k: (v, "user") for k, v in user_enabled.items()}
    for scope, path in project_settings(project).items():
        if is_user_settings(path):
            continue
        for k, v in settings_entries(path)[0].items():
            eff[k] = (v, scope)
    return eff


# ------------------------------------------------------------------ transcripts

def project_root(cwd):
    """Worktrees under .claude/worktrees roll up to the main checkout, which
    owns the .claude/settings.json they read."""
    s = str(cwd)
    if "/.claude/worktrees/" in s:
        return s.split("/.claude/worktrees/")[0]
    p = Path(s)
    for q in [p, *p.parents]:
        if (q / ".git").exists():
            return str(q)
    return s


INTERESTING = ('"cwd"', "skill_listing", '"Skill"', '"Agent"', "command-name",
               "invoked_skills", "mcp__plugin_", "hook_success")


def new_session(path):
    return {"file": str(path), "cwd": None, "offered": {},
            "skill_calls": defaultdict(int), "slash": defaultdict(int),
            "invoked": defaultdict(int), "agents": defaultdict(int),
            "mcp_tools": defaultdict(int), "hooks": defaultdict(lambda: [0, 0]),
            "hook_prefix": {}}


def parse_line(e, sess, fmt):
    if sess["cwd"] is None and e.get("cwd"):
        sess["cwd"] = e["cwd"]
        fmt["cwd"] += 1
    a = e.get("attachment") or {}
    at = a.get("type")
    if at == "skill_listing":
        fmt["skill_listing"] += 1
        for ln in (a.get("content") or "").splitlines():
            m = LISTING_LINE.match(ln)
            if m:
                sess["offered"][m.group(1)] = len(ln)
        for n in a.get("names") or []:
            sess["offered"].setdefault(n, len(n) + 4)
    elif at == "invoked_skills":
        fmt["invoked_skills"] += 1
        for s in a.get("skills") or []:
            if isinstance(s, dict) and s.get("name"):
                sess["invoked"][s["name"]] += 1
    elif at == "hook_success":
        fmt["hook_success"] += 1
        lbl = a.get("command") or a.get("hookName") or "?"
        body = a.get("content") or ""
        h = sess["hooks"][lbl]
        h[0] += 1
        h[1] += len(body)
        if body:
            sess["hook_prefix"][lbl] = body[:48]
    content = (e.get("message") or {}).get("content")
    t = e.get("type")
    if t == "assistant" and isinstance(content, list):
        for c in content:
            if not isinstance(c, dict) or c.get("type") != "tool_use":
                continue
            name, inp = c.get("name") or "", c.get("input") or {}
            if name == "Skill":
                fmt["skill_tool_use"] += 1
                sess["skill_calls"][inp.get("skill")] += 1
            elif name == "Agent" and inp.get("subagent_type"):
                fmt["agent_tool_use"] += 1
                sess["agents"][inp["subagent_type"]] += 1
            elif name.startswith("mcp__plugin_"):
                fmt["mcp_plugin_tool_use"] += 1
                sess["mcp_tools"][name] += 1
    elif t == "user":
        texts = [content] if isinstance(content, str) else [
            c.get("text", "") for c in content or [] if isinstance(c, dict)]
        for tx in texts:
            head = (tx or "")[:300]
            if "<command-name>" in head:
                for m in CMD_RE.finditer(head):
                    fmt["slash_command"] += 1
                    sess["slash"][m.group(1)] += 1


def scan_transcripts(cdir, days, now=None):
    cutoff = (now or time.time()) - days * 86400
    sessions, fmt = [], defaultdict(int)
    for f in sorted((cdir / "projects").glob("*/*.jsonl")):
        try:
            if f.stat().st_mtime < cutoff:
                continue
            fh = open(f, errors="replace")
        except OSError:
            continue
        sess = new_session(f)
        with fh:
            for line in fh:
                if not any(m in line for m in INTERESTING):
                    continue
                try:
                    parse_line(json.loads(line), sess, fmt)
                except (ValueError, AttributeError, TypeError):
                    fmt["unparsed"] += 1
        if sess["cwd"]:
            sess["project"] = project_root(sess["cwd"])
            sessions.append(sess)
    return sessions, dict(fmt)


# ------------------------------------------------------------------ matrix

def build_matrix(days=90, now=None):
    cdir = claude_dir()
    plugins = plugin_inventory(cdir)
    uskills = user_skills(cdir)
    user_enabled, user_overrides = settings_entries(cdir / "settings.json")
    sessions, fmt = scan_transcripts(cdir, days, now)
    counters = load_json(claude_json()) or {}
    plugin_usage = counters.get("pluginUsage") or {}
    skill_usage = counters.get("skillUsage") or {}

    sessions_by_project = defaultdict(int)
    for s in sessions:
        sessions_by_project[s["project"]] += 1
    # Projects that matter: any with sessions in the window, plus any an
    # install record names, so a stale project-scope install is still seen.
    # Every project Claude Code has recorded too, so a plugin enabled only in
    # a project with no session in the window is not reported as enabled
    # nowhere (and recommended for uninstall).
    known = set(sessions_by_project) | set((counters.get("projects") or {}))
    for p in plugins.values():
        for i in p["installs"]:
            if i.get("projectPath"):
                known.add(i["projectPath"])
    known = {p for p in known if Path(p).is_dir()}
    eff = {p: effective_enablement(p, user_enabled) for p in known}

    label_owners = defaultdict(set)
    for key, p in plugins.items():
        for lbl in p["hook_labels"]:
            label_owners[lbl].add(key)

    # Hook runs after compaction are labelled "command hook N"; attribute them
    # by matching their output against labelled runs.
    prefix_to_label = {}
    for s in sessions:
        for lbl, pre in s["hook_prefix"].items():
            if lbl in label_owners:
                prefix_to_label.setdefault(pre, lbl)
    for s in sessions:
        for lbl, pre in list(s["hook_prefix"].items()):
            if lbl not in label_owners and pre in prefix_to_label and lbl in s["hooks"]:
                src = s["hooks"].pop(lbl)
                tgt = s["hooks"][prefix_to_label[pre]]
                tgt[0] += src[0]
                tgt[1] += src[1]

    def hook_owner(lbl, proj):
        cands = label_owners.get(lbl, set())
        if len(cands) <= 1:
            return next(iter(cands), None)
        # A label shared by a renamed plugin and its successor belongs to
        # whichever one is enabled in this project.
        on = [k for k in cands if (eff.get(proj, {}).get(k) or (False,))[0]]
        return on[0] if len(on) == 1 else None

    # Skill, command and MCP names carry only the plugin name, not its
    # marketplace. When two installed plugins share a name (a rename across
    # marketplaces), credit whichever one is enabled in the session's project.
    keys_by_name = defaultdict(list)
    for k, p in plugins.items():
        keys_by_name[p["name"]].append(k)

    def owns_name(key, proj):
        cands = keys_by_name[plugins[key]["name"]]
        if len(cands) == 1:
            return True
        on = [k for k in cands if (eff.get(proj, {}).get(k) or (False,))[0] is True]
        return on == [key]

    # MCP tool names carry the normalized plugin name; longest match wins.
    mcp_prefixes = sorted({(f"mcp__plugin_{norm_mcp(p['name'])}_", p["name"]) for p in plugins.values()},
                          key=lambda t: -len(t[0]))

    rep = {"window_days": days, "generated_at": int(now or time.time()),
           "sessions": len(sessions), "format_check": fmt,
           "projects": dict(sorted(sessions_by_project.items(), key=lambda kv: -kv[1])),
           "plugins": {}, "user_skills": {}, "unattributed_hooks": {},
           "user_enabled": user_enabled, "user_overrides": user_overrides}

    for key, p in plugins.items():
        ns = p["name"] + ":"
        r = {k: p[k] for k in ("name", "marketplace", "installs", "skills", "commands",
                                "agents", "mcp_servers", "lsp", "invocable")}
        r["hook_events"] = sorted(set(p["hook_events"]))
        r["enabled_in"] = {proj: e[key][1] for proj, e in eff.items()
                           if e.get(key) and e[key][0] is True}
        r["user_scope"] = user_enabled.get(key)
        loaded = listing_chars = hook_chars = 0
        use = defaultdict(lambda: defaultdict(int))
        hook_fired = defaultdict(int)
        for s in sessions:
            by_name = owns_name(key, s["project"])
            mine = {n: c for n, c in s["offered"].items() if by_name and n.startswith(ns)}
            hooks = {lbl: v for lbl, v in s["hooks"].items()
                     if hook_owner(lbl, s["project"]) == key}
            if mine or hooks:
                loaded += 1
                listing_chars += sum(mine.values())
                for _, chars in hooks.values():
                    if chars:
                        hook_chars += chars
                        hook_fired[s["project"]] += 1
            u = use[s["project"]]
            if not by_name:
                continue
            for src in ("skill_calls", "invoked", "agents"):
                for n, c in s[src].items():
                    if n and n.startswith(ns):
                        u[src] += c
            for n, c in s["slash"].items():
                if n.startswith(ns) or (n in p["commands"] and ":" not in n):
                    u["slash"] += c
            for tool, c in s["mcp_tools"].items():
                for pre, owner in mcp_prefixes:
                    if tool.startswith(pre):
                        if owner == p["name"]:
                            u["mcp"] += c
                        break
        r["loaded_sessions"] = loaded
        r["listing_tokens"] = tokens(listing_chars / loaded) if loaded else 0
        r["hook_tokens"] = tokens(hook_chars / loaded) if loaded else 0
        r["use_by_project"] = {k: dict(v) for k, v in use.items() if v}
        r["hook_fired_in"] = dict(hook_fired)
        r["window_uses"] = sum(sum(v.values()) for v in r["use_by_project"].values())
        r["lifetime_uses"] = (plugin_usage.get(key) or {}).get("usageCount")
        rep["plugins"][key] = r

    for name, meta in uskills.items():
        offered = [s["offered"][name] for s in sessions if name in s["offered"]]
        uses = defaultdict(int)
        for s in sessions:
            c = s["skill_calls"].get(name, 0) + s["slash"].get(name, 0) + s["invoked"].get(name, 0)
            if c:
                uses[s["project"]] += c
        rep["user_skills"][name] = {
            "symlink": meta["symlink"], "override": user_overrides.get(name),
            "offered_sessions": len(offered),
            "listing_tokens": tokens(max(offered)) if offered else 0,
            "window_uses": sum(uses.values()), "used_in": sorted(uses),
            "lifetime_uses": (skill_usage.get(name) or {}).get("usageCount")}

    unattr = defaultdict(lambda: [0, 0])
    for s in sessions:
        for lbl, (cnt, chars) in s["hooks"].items():
            if lbl not in label_owners:
                unattr[lbl][0] += cnt
                unattr[lbl][1] += chars
    rep["unattributed_hooks"] = {k: {"runs": v[0], "avg_tokens": tokens(v[1] / v[0]) if v[0] else 0}
                                 for k, v in unattr.items()}
    return rep


# ------------------------------------------------------------------ advise

DEFAULTS = {
    "min_sessions": 20,          # below this, withhold verdicts
    "narrow_max_fraction": 0.25, # narrow if used in at most this share of projects...
    "narrow_max_projects": 5,    # ...and at most this many
    "narrow_min_tokens": 30,     # and it costs at least this much per session
    "heavy_listing_tokens": 200, # advisory: big listing, little use
}


def load_keep(cdir):
    cfg = load_json(cdir / "plugin-advisor.json") or {}
    return set(cfg.get("keep") or [])


def user_settings_path():
    return str(claude_dir() / "settings.json")


def rec(action, target, reason, saves=0, steps=(), **kw):
    r = {"action": action, "target": target, "reason": reason,
         "est_tokens_saved_per_session": int(saves), "steps": list(steps)}
    r.update(kw)
    return r


def set_step(file, kind, name, value):
    return {"kind": "set", "file": file, kind: name, "value": value}


def advise(m, cfg=None):
    cfg = dict(DEFAULTS, **(cfg or {}))
    keep = load_keep(claude_dir())
    recs, notes, kept, suspicious = [], [], [], []
    active = m["projects"]
    n_active = len(active)
    thin = m["sessions"] < cfg["min_sessions"]
    if thin:
        notes.append(f"Only {m['sessions']} sessions in the {m['window_days']}-day window: "
                     "usage verdicts withheld. Uninstall advice still applies.")

    for key, p in m["plugins"].items():
        if not SAFE_NAME.match(key):
            suspicious.append(key)
            continue
        if key in keep:
            kept.append(key)
            continue
        enabled_anywhere = bool(p["enabled_in"]) or p["user_scope"] is True
        cost = p["listing_tokens"] + p["hook_tokens"]

        # 1. Installed, enabled nowhere: uninstall each install record.
        if not enabled_anywhere:
            for i in p["installs"]:
                scope, proj = i.get("scope") or "user", i.get("projectPath")
                recs.append(rec(
                    "uninstall", key,
                    "installed but not enabled at any scope"
                    + (f" (lifetime uses: {p['lifetime_uses']})" if p["lifetime_uses"] is not None else ""),
                    steps=[{"kind": "cli", "cwd": proj,
                            "argv": ["claude", "plugin", "uninstall", key, "--scope", scope]}],
                    scope=scope, project=proj))
            continue
        if thin:
            continue

        signal = p["invocable"] or p["lsp"]
        used = p["window_uses"] > 0 or (p["lsp"] and (p["lifetime_uses"] or 0) > 0)
        hook_value = bool(p["hook_fired_in"])

        # 2. Passive (hook-only) plugins have no usage signal.
        if not signal:
            if not hook_value:
                steps = ([set_step(user_settings_path(), "plugin", key, False)]
                         if p["user_scope"] is True else [])
                scopes = {"user"} if p["user_scope"] is True else set()
                for proj, scope in p["enabled_in"].items():
                    if scope != "user":
                        scopes.add(scope)
                        steps.append(set_step(str(project_settings(proj)[scope]), "plugin", key, False))
                recs.append(rec("disable", key,
                                "no usage signal, and its hooks produced no output in the window; "
                                "ask whether it is still wanted",
                                steps=steps, scope=", ".join(sorted(scopes)), ask=True,
                                checked_in="project" in scopes))
            continue

        # 3. Enabled at user scope but used in only a few projects: narrow.
        if p["user_scope"] is True and used and not p["lsp"]:
            # Drop projects that no longer exist. A project whose settings file
            # is the user one ($HOME outside a repo) can't be narrowed to.
            targets = sorted(t for t in set(p["use_by_project"]) | set(p["hook_fired_in"])
                             if Path(t).is_dir())
            home_use = any(is_user_settings(project_settings(t)["project"]) for t in targets)
            limit = min(cfg["narrow_max_projects"],
                        max(1, int(cfg["narrow_max_fraction"] * n_active)))
            idle_sessions = sum(n for proj, n in active.items() if proj not in targets)
            if (targets and not home_use and len(targets) <= limit and cost >= cfg["narrow_min_tokens"]
                    and n_active - len(targets) >= 3):
                steps = [set_step(str(project_settings(t)["project"]), "plugin", key, True)
                         for t in targets]
                steps.append(set_step(user_settings_path(), "plugin", key, False))
                recs.append(rec(
                    "narrow", key,
                    f"used in {len(targets)} of {n_active} active projects; ~{cost} est. tokens "
                    f"in every session elsewhere ({idle_sessions} sessions in the window)",
                    saves=cost, steps=steps, projects=targets, checked_in=True))
                continue

        # 4. Enabled but unused in the window. A plugin whose hooks still
        # inject context is delivering value; it falls through to 5 instead.
        if not used and not hook_value:
            if p["user_scope"] is True:
                recs.append(rec(
                    "disable", key,
                    f"0 uses in {m['sessions']} sessions over {m['window_days']} days"
                    + (f" (lifetime {p['lifetime_uses']})" if p["lifetime_uses"] else "")
                    + (f"; ~{cost} est. tokens per session" if cost else ""),
                    saves=cost, steps=[set_step(user_settings_path(), "plugin", key, False)],
                    scope="user"))
            for proj, scope in p["enabled_in"].items():
                if scope == "user" or proj not in active:
                    continue
                recs.append(rec(
                    "disable", key,
                    f"enabled in {scope} settings but 0 uses in {active[proj]} sessions there",
                    saves=cost, steps=[set_step(str(project_settings(proj)[scope]), "plugin", key, False)],
                    scope=scope, project=proj, checked_in=(scope == "project")))
            continue

        # 5. Kept, but its skill listing is large for how little it is used.
        skill_uses = sum(v.get("skill_calls", 0) + v.get("slash", 0) + v.get("invoked", 0)
                         for v in p["use_by_project"].values())
        if (p["listing_tokens"] >= cfg["heavy_listing_tokens"]
                and p["loaded_sessions"] and skill_uses / p["loaded_sessions"] < 0.01):
            recs.append(rec(
                "advisory", key,
                f"its skills cost ~{p['listing_tokens']} est. tokens in each of "
                f"{p['loaded_sessions']} sessions but were used {skill_uses} times. Plugin "
                "skills can't be made name-only; options are the plugin author setting "
                "disable-model-invocation, or replacing what you use it for",
                saves=p["listing_tokens"]))

    for name, s in m["user_skills"].items():
        if not SAFE_NAME.match(name):
            suspicious.append(name)
            continue
        if name in keep:
            kept.append(name)
            continue
        if thin or s["window_uses"] or s["override"] in ("name-only", "off", "user-invocable-only"):
            continue
        if not s["offered_sessions"]:
            continue
        saves = max(0, s["listing_tokens"] - tokens(len(name) + 4))
        recs.append(rec(
            "name-only", name,
            f"0 uses in {m['sessions']} sessions"
            + (f" (lifetime {s['lifetime_uses']})" if s["lifetime_uses"] else "")
            + f"; listing it costs ~{s['listing_tokens']} est. tokens"
            + ("; a symlink, possibly shared with other agents: never delete" if s["symlink"] else ""),
            saves=saves, steps=[set_step(user_settings_path(), "skill", name, "name-only")]))

    order = {"uninstall": 0, "narrow": 1, "disable": 2, "name-only": 3, "advisory": 4}
    recs.sort(key=lambda r: (order[r["action"]], -r["est_tokens_saved_per_session"], r["target"]))
    for i, r in enumerate(recs, 1):
        r["id"] = i
    if m["format_check"].get("skill_listing", 0) == 0 and m["sessions"]:
        notes.append("No skill_listing records found: the transcript format may have changed, "
                     "so listing costs read as zero.")
    if m["unattributed_hooks"]:
        notes.append("Hook output not attributed to any installed plugin: "
                     + ", ".join(f"{k} ({v['runs']} runs)" for k, v in m["unattributed_hooks"].items()))
    return {"window_days": m["window_days"], "sessions": m["sessions"],
            "active_projects": n_active, "format_check": m["format_check"],
            "recommendations": recs, "kept_by_allow_list": sorted(kept),
            "suspicious_names": sorted(suspicious), "notes": notes}


def render_text(a):
    out = [f"plugin-advisor: {a['sessions']} sessions, {a['active_projects']} projects, "
           f"last {a['window_days']} days"]
    if not a["recommendations"]:
        out.append("No recommendations.")
    for r in a["recommendations"]:
        where = r.get("project") or (", ".join(r["projects"]) if r.get("projects") else r.get("scope", ""))
        save = f"  (~{r['est_tokens_saved_per_session']} tok/session)" if r["est_tokens_saved_per_session"] else ""
        out.append(f"{r['id']:>3}. {r['action']:<10} {r['target']}  [{where}]{save}")
        out.append(f"       {r['reason']}")
    for n in a["notes"]:
        out.append(f"note: {n}")
    if a["kept_by_allow_list"]:
        out.append("kept by allow-list: " + ", ".join(a["kept_by_allow_list"]))
    if a["suspicious_names"]:
        out.append("SUSPICIOUS names skipped: " + ", ".join(map(repr, a["suspicious_names"])))
    return "\n".join(out)


# ------------------------------------------------------------------ set

def set_entry(file, kind, name, value):
    """Set enabledPlugins[name] or skillOverrides[name] in one settings file.
    Values go through the json module only, never through a shell."""
    if not SAFE_NAME.match(name):
        raise SystemExit(f"refusing suspicious name {name!r}")
    if kind == "plugin":
        section = "enabledPlugins"
        if value not in ("true", "false"):
            raise SystemExit("plugin value must be true or false")
        val = value == "true"
    else:
        section = "skillOverrides"
        if value not in SKILL_OVERRIDE_VALUES:
            raise SystemExit(f"skill value must be one of {', '.join(SKILL_OVERRIDE_VALUES)}")
        val = value
    # Write through a symlink (settings.json kept in a dotfiles repo) rather
    # than replacing the link with a regular file.
    path = Path(os.path.realpath(file))
    if path.exists():
        try:
            data = json.loads(path.read_text())
        except ValueError as e:
            raise SystemExit(f"{path} does not parse (line {e.lineno}, column {e.colno}); not editing it")
        if not isinstance(data, dict):
            raise SystemExit(f"{path} is not a JSON object; not editing it")
    else:
        data = {}
    sect = data.setdefault(section, {})
    if not isinstance(sect, dict):
        raise SystemExit(f"{section} in {path} is not an object; not editing it")
    old = sect.get(name)
    sect[name] = val
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=".plugin-advisor.")
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    if path.exists():
        os.chmod(tmp, path.stat().st_mode & 0o777)
    os.replace(tmp, path)
    return {"file": str(path), "section": section, "name": name, "old": old, "new": val}


# ------------------------------------------------------------------ main

def main(argv=None):
    ap = argparse.ArgumentParser(prog="advisor.py", description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    for c in ("scan", "advise"):
        sp = sub.add_parser(c)
        sp.add_argument("--days", type=int, default=90)
        if c == "advise":
            sp.add_argument("--text", action="store_true", help="table instead of JSON")
            sp.add_argument("--min-sessions", type=int, default=DEFAULTS["min_sessions"],
                            help="withhold usage verdicts below this many sessions")
    sp = sub.add_parser("set")
    sp.add_argument("--file", required=True)
    g = sp.add_mutually_exclusive_group(required=True)
    g.add_argument("--plugin")
    g.add_argument("--skill")
    sp.add_argument("--value", required=True)
    a = ap.parse_args(argv)

    if a.cmd == "set":
        kind, name = ("plugin", a.plugin) if a.plugin else ("skill", a.skill)
        print(json.dumps(set_entry(a.file, kind, name, a.value)))
        return 0
    m = build_matrix(a.days)
    if a.cmd == "scan":
        print(json.dumps(m, indent=1))
    else:
        adv = advise(m, {"min_sessions": a.min_sessions})
        print(render_text(adv) if a.text else json.dumps(adv, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())

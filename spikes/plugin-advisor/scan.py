#!/usr/bin/env python3
"""plugin-advisor spike (cpm-4qs): read-only usage matrix.

Builds, for every installed plugin and every user skill, a view of
  - where it is enabled (user scope, and per project via settings files),
  - where it is actually used (transcripts: Skill tool calls, slash commands,
    invoked_skills attachments, plugin MCP tool calls, hook output),
  - what it costs per session (skill-listing lines + recurring hook output).

Reads only. Writes JSON to stdout (or --out). Never edits settings.

Transcript entry shapes are internal to Claude Code and change between
releases; every shape this depends on is counted in `format_check`, so a
format change shows up as zeros there rather than as silent "unused".
"""
import argparse
import json
import os
import re
import sys
import time
from collections import defaultdict
from pathlib import Path

HOME = Path.home()
CLAUDE = Path(os.environ.get("CLAUDE_CONFIG_DIR", HOME / ".claude"))
CHARS_PER_TOKEN = 4

CMD_RE = re.compile(r"<command-name>/?([^<\s]+)</command-name>")
MCP_PLUGIN_RE = re.compile(r"^mcp__plugin_(.+?)_([^_].*?)__")


def load_json(p):
    try:
        with open(p) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def tokens(n_chars):
    return round(n_chars / CHARS_PER_TOKEN)


# ---------------------------------------------------------------- inventory

def plugin_inventory():
    """installed_plugins.json + each install's manifest contents."""
    data = load_json(CLAUDE / "plugins" / "installed_plugins.json") or {}
    out = {}
    for key, installs in (data.get("plugins") or {}).items():
        name = key.split("@", 1)[0]
        info = {
            "key": key,
            "name": name,
            "installs": [
                {"scope": i.get("scope"), "projectPath": i.get("projectPath"),
                 "version": i.get("version")} for i in installs
            ],
            "skills": [], "commands": [], "hook_labels": [], "hook_events": [],
            "mcp_servers": [], "lsp": False,
        }
        # Use the newest install path's manifest.
        path = Path(installs[-1].get("installPath", "")) if installs else None
        if path and path.is_dir():
            sd = path / "skills"
            if sd.is_dir():
                info["skills"] = sorted(p.name for p in sd.iterdir()
                                        if (p / "SKILL.md").is_file())
            cd = path / "commands"
            if cd.is_dir():
                info["commands"] = sorted(p.stem for p in cd.glob("*.md"))
            manifest = load_json(path / ".claude-plugin" / "plugin.json") or {}
            hooks = load_json(path / "hooks" / "hooks.json") or {}
            hook_map = dict(hooks.get("hooks") or {})
            if isinstance(manifest.get("hooks"), dict):
                hook_map.update(manifest["hooks"])
            for event, groups in hook_map.items():
                info["hook_events"].append(event)
                for g in groups or []:
                    for h in g.get("hooks", []):
                        # hook_success.command is statusMessage if set, else command
                        label = h.get("statusMessage") or h.get("command")
                        if label:
                            info["hook_labels"].append(label)
            mcp = manifest.get("mcpServers")
            if isinstance(mcp, dict):
                info["mcp_servers"] = sorted(mcp)
            elif (path / ".mcp.json").is_file():
                info["mcp_servers"] = sorted(
                    (load_json(path / ".mcp.json") or {}).get("mcpServers", {}))
            info["lsp"] = bool(manifest.get("lspServers")) or (path / ".lsp.json").is_file()
        out[key] = info
    return out


def user_skills():
    d = CLAUDE / "skills"
    if not d.is_dir():
        return []
    return sorted(p.name for p in d.iterdir() if (p / "SKILL.md").is_file())


def enabled_map(settings_path):
    s = load_json(settings_path) or {}
    return dict(s.get("enabledPlugins") or {}), dict(s.get("skillOverrides") or {})


def effective_enablement(project, user_enabled):
    """user < project < local, key by key. Returns {key: (value, scope)}."""
    eff = {k: (v, "user") for k, v in user_enabled.items()}
    for scope, fn in (("project", "settings.json"), ("local", "settings.local.json")):
        en, _ = enabled_map(Path(project) / ".claude" / fn)
        for k, v in en.items():
            eff[k] = (v, scope)
    return eff


# ---------------------------------------------------------------- transcripts

def project_root(cwd):
    """Collapse a cwd to its repository root (worktrees under .claude/worktrees
    roll up to the main checkout, since they share its .claude/settings.json)."""
    p = Path(cwd)
    s = str(p)
    if "/.claude/worktrees/" in s:
        return s.split("/.claude/worktrees/")[0]
    for q in [p, *p.parents]:
        if (q / ".git").exists():
            return str(q)
    return s


def scan_transcripts(days):
    cutoff = time.time() - days * 86400
    sessions = []
    fmt = defaultdict(int)
    for f in (CLAUDE / "projects").glob("*/*.jsonl"):
        try:
            if f.stat().st_mtime < cutoff:
                continue
        except OSError:
            continue
        sess = {"file": str(f), "cwd": None, "offered": {}, "skill_calls": defaultdict(int),
                "slash": defaultdict(int), "invoked": defaultdict(int),
                "mcp_plugin_calls": defaultdict(int), "hooks": defaultdict(lambda: [0, 0])}
        try:
            fh = open(f, errors="replace")
        except OSError:
            continue
        with fh:
            for line in fh:
                # Cheap prefilter: only parse lines that can matter.
                if not any(m in line for m in ('"cwd"', "skill_listing", '"Skill"',
                                               "command-name", "invoked_skills",
                                               "mcp__plugin_", "hook_success")):
                    continue
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                if sess["cwd"] is None and e.get("cwd"):
                    sess["cwd"] = e["cwd"]
                    fmt["cwd"] += 1
                a = e.get("attachment") or {}
                at = a.get("type")
                if at == "skill_listing":
                    fmt["skill_listing"] += 1
                    # Per-skill listing cost: lines of "- name: description".
                    for ln in (a.get("content") or "").splitlines():
                        m = re.match(r"- ([^:]+?)(?: \([^)]*\))?: ", ln)
                        if m:
                            sess["offered"][m.group(1)] = len(ln)
                    for n in a.get("names") or []:
                        sess["offered"].setdefault(n, len(n) + 4)
                elif at == "invoked_skills":
                    fmt["invoked_skills"] += 1
                    for s in a.get("skills") or []:
                        sess["invoked"][s.get("name")] += 1
                elif at == "hook_success":
                    fmt["hook_success"] += 1
                    lbl = a.get("command") or a.get("hookName")
                    h = sess["hooks"][lbl]
                    h[0] += 1
                    h[1] += len(a.get("content") or "")
                    sess.setdefault("hook_prefix", {})[lbl] = (a.get("content") or "")[:48]
                t = e.get("type")
                msg = e.get("message") or {}
                content = msg.get("content")
                if t == "assistant" and isinstance(content, list):
                    for c in content:
                        if c.get("type") != "tool_use":
                            continue
                        if c.get("name") == "Skill":
                            fmt["skill_tool_use"] += 1
                            sess["skill_calls"][(c.get("input") or {}).get("skill")] += 1
                        else:
                            m = MCP_PLUGIN_RE.match(c.get("name") or "")
                            if m:
                                fmt["mcp_plugin_tool_use"] += 1
                                sess["mcp_plugin_calls"][m.group(1)] += 1
                elif t == "user":
                    texts = [content] if isinstance(content, str) else [
                        c.get("text", "") for c in content or [] if isinstance(c, dict)]
                    for tx in texts:
                        if tx and "<command-name>" in tx[:300]:
                            for m in CMD_RE.finditer(tx[:300]):
                                fmt["slash_command"] += 1
                                sess["slash"][m.group(1)] += 1
        if sess["cwd"]:
            sess["project"] = project_root(sess["cwd"])
            sessions.append(sess)
    return sessions, dict(fmt)


# ---------------------------------------------------------------- matrix

def build(days):
    plugins = plugin_inventory()
    uskills = user_skills()
    user_enabled, user_overrides = enabled_map(CLAUDE / "settings.json")
    sessions, fmt = scan_transcripts(days)

    projects = defaultdict(int)
    for s in sessions:
        projects[s["project"]] += 1

    label_to_plugin = {}
    mcp_prefix_to_plugin = {}
    for key, p in plugins.items():
        for lbl in p["hook_labels"]:
            label_to_plugin.setdefault(lbl, set()).add(key)
        mcp_prefix_to_plugin[p["name"].replace("-", "_")] = key
        mcp_prefix_to_plugin[p["name"]] = key

    # Unlabeled runs: map by output prefix learned from labeled runs.
    prefix_to_label = {}
    for s in sessions:
        for lbl, pre in s.get("hook_prefix", {}).items():
            if lbl in label_to_plugin and pre:
                prefix_to_label.setdefault(pre, lbl)
    for s in sessions:
        for lbl, pre in list(s.get("hook_prefix", {}).items()):
            if lbl not in label_to_plugin and pre in prefix_to_label:
                tgt = s["hooks"][prefix_to_label[pre]]
                src = s["hooks"].pop(lbl)
                tgt[0] += src[0]; tgt[1] += src[1]

    # A label shared by several plugins (a renamed plugin left installed) goes
    # to the one enabled in that session's project.
    eff_cache = {proj: effective_enablement(proj, user_enabled) for proj in projects}

    def hook_owner(lbl, proj):
        cands = label_to_plugin.get(lbl, set())
        if len(cands) <= 1:
            return next(iter(cands), None)
        on = [k for k in cands if (eff_cache[proj].get(k) or (False,))[0]]
        return on[0] if len(on) == 1 else None

    counters = load_json(HOME / ".claude.json") or {}
    plugin_usage = counters.get("pluginUsage") or {}
    skill_usage = counters.get("skillUsage") or {}

    report = {"window_days": days, "sessions": len(sessions),
              "projects_with_sessions": len(projects), "format_check": fmt,
              "plugins": {}, "user_skills": {}, "unattributed_hooks": {}}

    for key, p in plugins.items():
        ns = p["name"] + ":"
        r = {"installs": p["installs"], "skills": p["skills"], "commands": p["commands"],
             "hook_events": sorted(set(p["hook_events"])), "mcp_servers": p["mcp_servers"],
             "lsp": p["lsp"], "enabled_in": {}, "loaded_sessions": 0,
             "listing_tokens_per_loaded_session": 0, "hook_tokens_per_loaded_session": 0,
             "use_by_project": defaultdict(lambda: defaultdict(int)),
             "hook_fired_by_project": defaultdict(int)}
        listing_chars = hook_chars = 0
        for proj, n in projects.items():
            eff = effective_enablement(proj, user_enabled)
            v = eff.get(key)
            if v and v[0]:
                r["enabled_in"][proj] = v[1]
        for s in sessions:
            mine = {n: c for n, c in s["offered"].items() if n.startswith(ns)}
            hook_hits = {lbl: v for lbl, v in s["hooks"].items()
                         if hook_owner(lbl, s["project"]) == key}
            loaded = bool(mine) or bool(hook_hits)
            if loaded:
                r["loaded_sessions"] += 1
                listing_chars += sum(mine.values())
                for lbl, (cnt, chars) in hook_hits.items():
                    if chars:
                        hook_chars += chars
                        r["hook_fired_by_project"][s["project"]] += 1
            u = r["use_by_project"][s["project"]]
            for src in ("skill_calls", "slash", "invoked"):
                for n, c in s[src].items():
                    if n and (n.startswith(ns) or n in p["commands"] and src == "slash"):
                        u[src] += c
            for pref, c in s["mcp_plugin_calls"].items():
                if mcp_prefix_to_plugin.get(pref) == key or pref.startswith(p["name"].replace("-", "_") + "_"):
                    u["mcp"] += c
            if not u:
                del r["use_by_project"][s["project"]]
        if r["loaded_sessions"]:
            r["listing_tokens_per_loaded_session"] = tokens(listing_chars / r["loaded_sessions"])
            r["hook_tokens_per_loaded_session"] = tokens(hook_chars / r["loaded_sessions"])
        r["use_by_project"] = {k: dict(v) for k, v in r["use_by_project"].items()}
        r["hook_fired_by_project"] = dict(r["hook_fired_by_project"])
        r["total_uses"] = sum(sum(v.values()) for v in r["use_by_project"].values())
        r["used_in_projects"] = sorted(r["use_by_project"])
        pu = plugin_usage.get(key) or {}
        r["lifetime_counter"] = pu.get("usageCount")
        r["skill_counters"] = {k: v.get("usageCount") for k, v in skill_usage.items()
                               if k.startswith(ns) or k in p["skills"]}
        report["plugins"][key] = r

    for name in uskills:
        offered = [s for s in sessions if name in s["offered"]]
        uses = defaultdict(int)
        for s in sessions:
            c = s["skill_calls"].get(name, 0) + s["slash"].get(name, 0) + s["invoked"].get(name, 0)
            if c:
                uses[s["project"]] += c
        chars = [s["offered"][name] for s in offered]
        report["user_skills"][name] = {
            "override": user_overrides.get(name),
            "offered_sessions": len(offered),
            "listing_tokens": tokens(max(chars)) if chars else 0,
            "uses": sum(uses.values()), "used_in_projects": sorted(uses),
            "lifetime_counter": (skill_usage.get(name) or {}).get("usageCount")}

    unattr = defaultdict(lambda: [0, 0])
    for s in sessions:
        for lbl, (cnt, chars) in s["hooks"].items():
            if lbl not in label_to_plugin:  # after prefix resolution
                unattr[lbl][0] += cnt
                unattr[lbl][1] += chars
    report["unattributed_hooks"] = {k: {"runs": v[0], "avg_tokens": tokens(v[1] / v[0]) if v[0] else 0}
                                    for k, v in unattr.items()}
    report["projects"] = dict(sorted(projects.items(), key=lambda kv: -kv[1]))
    return report


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=90)
    ap.add_argument("--out")
    a = ap.parse_args()
    rep = build(a.days)
    txt = json.dumps(rep, indent=1, sort_keys=False)
    if a.out:
        Path(a.out).write_text(txt)
    else:
        sys.stdout.write(txt + "\n")


if __name__ == "__main__":
    main()

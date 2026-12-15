#!/usr/bin/env python3
"""Build a fake Claude Code config dir for test/plugin-advisor.bats.

usage: plugin-advisor-fixture.py <root> [--sessions N]

Creates <root>/claude (CLAUDE_CONFIG_DIR) and six projects <root>/p1..p6, each
with a .git directory. Plugins (all from marketplace "m"):

  used@m      user scope; skill used in p1..p4 (too widely to narrow)
  narrow@m    user scope; skill used only in p1; big listing -> narrow
  unused@m    user scope; skill never used -> disable
  orphan@m    installed at user scope, enabled nowhere -> uninstall
  stale@m     project install in p6, p6 settings don't enable it -> uninstall
  hooky@m     hook-only; prints "Loading hooky" output in p2 -> keep
  silent@m    hook-only; hook never prints -> disable, ask
  lsp@m       LSP-only; lifetime counter 12 -> keep
  renamed@m   installed, not enabled; shares hooky's statusMessage
  proj@m      enabled in p5's checked-in settings, never used -> disable there
  heavy@m     user scope; huge listing, never used; kept by its hook -> advisory

User skills: idle (never used), busy (used), linked (symlink, never used).
"""
import json
import os
import sys
import time
from pathlib import Path

root = Path(sys.argv[1])
n_sessions = int(sys.argv[sys.argv.index("--sessions") + 1]) if "--sessions" in sys.argv else 24
cdir = root / "claude"
cache = cdir / "plugins" / "cache" / "m"
projects = [root / f"p{i}" for i in range(1, 7)]
for p in projects:
    (p / ".git").mkdir(parents=True, exist_ok=True)


def write(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(obj if isinstance(obj, str) else json.dumps(obj, indent=2))


def plugin(name, skills=(), hooks=None, lsp=False):
    d = cache / name / "1.0.0"
    write(d / ".claude-plugin" / "plugin.json",
          {"name": name, **({"lspServers": {"x": {"command": "x"}}} if lsp else {})})
    for s in skills:
        write(d / "skills" / s / "SKILL.md", f"---\nname: {s}\ndescription: d\n---\n")
    if hooks:
        write(d / "hooks" / "hooks.json", {"hooks": {"SessionStart": [{"hooks": [
            {"type": "command", "command": f"run-{name}", "statusMessage": hooks}]}]}})
    return str(d)


paths = {
    "used": plugin("used", ["go"]),
    "narrow": plugin("narrow", ["big"]),
    "unused": plugin("unused", ["nope"]),
    "orphan": plugin("orphan", ["x"]),
    "stale": plugin("stale", ["y"]),
    "hooky": plugin("hooky", hooks="Loading hooky"),
    "silent": plugin("silent", hooks="Checking silent"),
    "lsp": plugin("lsp", lsp=True),
    "renamed": plugin("renamed", hooks="Loading hooky"),
    "proj": plugin("proj", ["z"]),
    "heavy": plugin("heavy", ["h1", "h2"], hooks="Loading heavy"),
}


def inst(name, scope="user", project=None):
    return [{"scope": scope, "projectPath": str(project) if project else None,
             "installPath": paths[name], "version": "1.0.0"}]


installed = {f"{n}@m": inst(n) for n in paths}
installed["stale@m"] = inst("stale", "project", projects[5])
installed["proj@m"] = inst("proj", "project", projects[4])
write(cdir / "plugins" / "installed_plugins.json", {"version": 2, "plugins": installed})

write(cdir / "settings.json", {"enabledPlugins": {
    "used@m": True, "narrow@m": True, "unused@m": True, "hooky@m": True,
    "silent@m": True, "lsp@m": True, "heavy@m": True,
    "orphan@m": False, "renamed@m": False}})
write(projects[4] / ".claude" / "settings.json", {"enabledPlugins": {"proj@m": True}})
write(projects[5] / ".claude" / "settings.json", {"enabledPlugins": {}})

for s in ("idle", "busy"):
    write(cdir / "skills" / s / "SKILL.md", f"---\nname: {s}\ndescription: d\n---\n")
write(root / "shared" / "linked" / "SKILL.md", "---\nname: linked\ndescription: d\n---\n")
os.symlink(root / "shared" / "linked", cdir / "skills" / "linked")

write(cdir / ".claude.json", {
    "pluginUsage": {"lsp@m": {"usageCount": 12}, "renamed@m": {"usageCount": 40}},
    "skillUsage": {"busy": {"usageCount": 3}}})

LISTING = "\n".join([
    "- used:go: " + "u" * 100,
    "- narrow:big: " + "n" * 400,
    "- unused:nope: " + "x" * 200,
    "- proj:z: " + "z" * 200,
    "- heavy:h1: " + "h" * 600,
    "- heavy:h2: " + "h" * 600,
    "- idle: " + "i" * 120,
    "- busy: " + "b" * 120,
    "- linked: " + "l" * 120,
])
NAMES = ["used:go", "narrow:big", "unused:nope", "proj:z", "heavy:h1", "heavy:h2",
         "idle", "busy", "linked"]


def entries(cwd, i, actual):
    yield {"type": "user", "cwd": str(actual), "message": {"content": "hi"}}
    yield {"type": "attachment", "attachment": {
        "type": "skill_listing", "isInitial": True, "names": NAMES, "content": LISTING}}
    yield {"type": "attachment", "attachment": {
        "type": "hook_success", "hookEvent": "SessionStart", "hookName": "SessionStart:startup",
        "command": "Loading heavy", "content": "HEAVY " * 20}}
    if cwd == projects[1]:
        yield {"type": "attachment", "attachment": {
            "type": "hook_success", "hookEvent": "SessionStart", "hookName": "SessionStart:startup",
            "command": "Loading hooky", "content": "HOOKY guidance " * 20}}
        # After compaction the label is generic; output prefix identifies it.
        yield {"type": "attachment", "attachment": {
            "type": "hook_success", "hookEvent": "SessionStart", "hookName": "SessionStart:compact",
            "command": "command hook 3", "content": "HOOKY guidance " * 20}}
    if cwd == projects[2]:
        yield {"type": "attachment", "attachment": {
            "type": "hook_success", "hookEvent": "SessionStart", "hookName": "SessionStart:startup",
            "command": "Checking silent", "content": ""}}
    skills = []
    if cwd in projects[:4]:
        skills.append("used:go")
    if cwd == projects[0]:
        skills.append("narrow:big")
    if cwd == projects[3]:
        skills.append("busy")
    if skills:
        yield {"type": "assistant", "message": {"content": [
            {"type": "tool_use", "name": "Skill", "input": {"skill": s}} for s in skills]}}


now = time.time()
for i in range(n_sessions):
    p = projects[i % 6]
    # One p1 session runs in a worktree; it must roll up to p1.
    cwd = p / ".claude" / "worktrees" / "wt" if (p == projects[0] and i == 6) else p
    d = cdir / "projects" / str(cwd).replace("/", "-")
    d.mkdir(parents=True, exist_ok=True)
    f = d / f"s{i}.jsonl"
    f.write_text("\n".join(json.dumps(e) for e in entries(p, i, cwd)) + "\n")
    os.utime(f, (now, now))

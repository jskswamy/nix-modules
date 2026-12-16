#!/usr/bin/env python3
"""Reconciles mutable Skillshare state with Home Manager's declarations.

Usage:
    reconcile.py SKILLSHARE DECLARATIONS.json [--no-sync] [--update]

--update updates plugins and standalone skills whatever the
updateOnActivation policy says; `skillshare-update` runs it on demand.

DECLARATIONS.json holds lists under targets, skills, plugins, mcp and
hooks; `excludes`, a map of target to skill exclude patterns; and
`agents`, the agent CLIs plugin sync drives. Each list entry is
{name, args, dirs?, options?}: `args` is the Skillshare CLI call that adds
it when `name` is absent from that kind's JSON listing, after creating
`dirs`. Existing declared entries are reconciled when their Nix declaration
changes (targets re-added on path/agent/config_dir drift, multi-skill
`--skill` lists install missing entries and store skills restage, plugins
gain missing bindings from their saved source/ref, MCP servers update via
`mcp edit` and `.options` sync, hooks update via `hooks edit`). Undeclared
entries are left alone. A failed add/edit only warns; nothing is explicitly
removed unless a declared target's definition changed. Update/sync failures
make the exit status nonzero, but only after every step has been attempted.
"""

from __future__ import annotations

import filecmp
import json
import os
import shutil
import stat
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

# Skillshare target names whose CLI binary differs from the target name.
AGENT_CLI_BINS: dict[str, str] = {
    "antigravity-cli": "agy",
}


@dataclass
class Action:
    name: str
    verb: str  # "add", "update", "replace", "bind"
    reason: str
    args: list[str]
    dirs: list[str] = field(default_factory=list)
    options: dict[str, Any] = field(default_factory=dict)
    replace_target: bool = False
    options_only: bool = False
    clear_pi_options: bool = False


@dataclass
class Stats:
    added: int = 0
    updated: int = 0
    unchanged: int = 0
    warnings: int = 0
    errors: int = 0


class Reconciler:
    def __init__(self, ss: str, decl_path: Path, *, do_sync: bool, force_update: bool) -> None:
        self.ss = ss
        self.decl = json.loads(decl_path.read_text(encoding="utf-8"))
        self.do_sync = do_sync
        self.force_update = force_update
        xdg_config = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))
        self.cfg_dir = xdg_config / "skillshare"
        self.cfg = self.cfg_dir / "config.yaml"
        self.stats = Stats()
        self.status = 0

    def say(self, msg: str) -> None:
        print(f"skillshare: {msg}", flush=True)

    def warn(self, msg: str) -> None:
        self.stats.warnings += 1
        print(f"skillshare: warning: {msg}", file=sys.stderr, flush=True)

    def run_cmd(
        self,
        cmd: list[str],
        *,
        capture: bool = False,
        env: dict[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        run_env = os.environ.copy()
        if env:
            run_env.update(env)
        if capture:
            return subprocess.run(
                cmd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                env=run_env,
                check=False,
            )
        return subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            text=True,
            env=run_env,
            check=False,
        )

    def ss_json(self, *args: str) -> tuple[bool, Any]:
        # Exit status is ignored: `mcp check` fails whenever a server has
        # findings, yet still prints the full listing.
        proc = self.run_cmd([self.ss, *args, "--json"], capture=True)
        out = proc.stdout.strip()
        if not out:
            return False, None
        try:
            return True, json.loads(out)
        except json.JSONDecodeError:
            return False, None

    def yq_get(self, expr: str, name: str) -> Any:
        if not self.cfg.exists():
            return None
        proc = self.run_cmd(
            ["yq", "-o=json", expr, str(self.cfg)],
            capture=True,
            env={"NAME": name},
        )
        if proc.returncode != 0:
            return None
        out = proc.stdout.strip()
        if not out:
            return None
        try:
            return json.loads(out)
        except json.JSONDecodeError:
            return None

    def yq_edit(self, expr: str, *, env: dict[str, str]) -> bool:
        proc = self.run_cmd(["yq", "-i", expr, str(self.cfg)], env=env)
        return proc.returncode == 0

    def ensure_init(self) -> bool:
        # Skillshare writes resolved versions and bindings back into config.yaml,
        # so it must stay a regular file that Skillshare itself created.
        if self.cfg.exists():
            return True
        self.say(f"initializing config at {self.cfg}")
        proc = self.run_cmd(
            [self.ss, "init", "--no-copy", "--no-git", "--no-skill", "--no-targets"],
            capture=True,
        )
        if proc.returncode != 0:
            self.warn("init failed; nothing reconciled")
            return False
        return True

    def seed_opencode_dirs(self) -> None:
        # OpenCode itself and Aide write `opencode.jsonc`; Skillshare creates
        # `opencode.json` only when `opencode.jsonc` is absent. Seed `opencode.jsonc`
        # in empty OpenCode config directories before Skillshare binds or syncs.
        for raw_dir in self.decl.get("opencodeConfigDirs") or []:
            d = Path(raw_dir)
            d.mkdir(parents=True, exist_ok=True)
            if not (d / "opencode.jsonc").exists() and not (d / "opencode.json").exists():
                (d / "opencode.jsonc").write_text("{}\n", encoding="utf-8")

    # -- Diff helpers per resource kind ---------------------------------------

    @staticmethod
    def _flag_value(args: list[str], flag: str) -> str | None:
        for i, tok in enumerate(args):
            if tok == flag and i + 1 < len(args):
                return args[i + 1]
        return None

    @staticmethod
    def _flag_values(args: list[str], flag: str) -> list[str]:
        return [args[i + 1] for i, tok in enumerate(args) if tok == flag and i + 1 < len(args)]

    def _plan_existing_target(self, entry: dict[str, Any]) -> Action | None:
        name = entry["name"]
        cur = self.yq_get(".targets[strenv(NAME)] // null", name)
        if not isinstance(cur, dict):
            return None
        args: list[str] = list(entry["args"])
        agent = self._flag_value(args, "--agent")
        cdir = self._flag_value(args, "--config-dir")
        diffs: list[str] = []
        if agent is not None or cdir is not None:
            if cur.get("agent") != agent:
                diffs.append("agent")
            if cur.get("config_dir") != cdir:
                diffs.append("config_dir")
        elif len(args) >= 4 and not args[3].startswith("-"):
            skills = cur.get("skills")
            cur_path = cur.get("path") or (skills.get("path") if isinstance(skills, dict) else None)
            if cur_path != args[3]:
                diffs.append("path")
        if not diffs:
            return None
        return Action(
            name=name,
            verb="replace",
            reason=f"{', '.join(diffs)} changed",
            args=args,
            dirs=list(entry.get("dirs") or []),
            replace_target=True,
        )

    def _plan_existing_plugin(self, entry: dict[str, Any], cur_listing: Any) -> Action | None:
        name = entry["name"]
        packages = (cur_listing or {}).get("packages") if isinstance(cur_listing, dict) else {}
        pkg = (packages or {}).get(name)
        if not isinstance(pkg, dict):
            return None
        source = pkg.get("source") or ""
        if not source:
            return None
        bindings = pkg.get("bindings") or {}
        want_targets = self._flag_values(entry["args"], "--target")
        missing = [t for t in want_targets if t not in bindings]
        if not missing:
            return None
        args = [
            "plugin",
            "add",
            source,
            "--plugin",
            pkg.get("plugin") or name,
            "--name",
            name,
        ]
        source_ref = pkg.get("sourceRef") or ""
        if source_ref:
            args += ["--source-ref", source_ref]
        for t in missing:
            args += ["--target", t]
        args.append("--json")
        return Action(
            name=name,
            verb="bind",
            reason=f"missing target(s): {', '.join(missing)}",
            args=args,
        )

    def _plan_existing_mcp(self, entry: dict[str, Any]) -> Action | None:
        name = entry["name"]
        cur = self.yq_get(".mcp.servers[strenv(NAME)] // null", name)
        if not isinstance(cur, dict):
            return None
        args: list[str] = list(entry["args"])
        want_targets = self._flag_values(args, "--target")
        want_url = self._flag_value(args, "--url")
        pi_raw = self._flag_value(args, "--pi-options")
        try:
            want_pi_opts = json.loads(pi_raw) if pi_raw is not None else {}
        except json.JSONDecodeError:
            self.warn(f"invalid --pi-options JSON for mcp {name}")
            return None

        t_allow = self._flag_value(args, "--tools-allow")
        t_deny = self._flag_value(args, "--tools-deny")
        want_tools: dict[str, Any] = {}
        if t_allow:
            want_tools["allow"] = t_allow.split(",")
        if t_deny:
            want_tools["deny"] = t_deny.split(",")

        want_cmd: str | None = None
        want_cmd_args: list[str] = []
        if "--" in args:
            dd = args.index("--")
            if dd + 1 < len(args):
                want_cmd = args[dd + 1]
                want_cmd_args = args[dd + 2 :]

        cli_diffs: list[str] = []
        if sorted(cur.get("targets") or []) != sorted(want_targets):
            cli_diffs.append("targets")
        if cur.get("url") != want_url:
            cli_diffs.append("url")
        if cur.get("command") != want_cmd:
            cli_diffs.append("command")
        if (cur.get("args") or []) != want_cmd_args:
            cli_diffs.append("args")
        if (cur.get("piOptions") or {}) != want_pi_opts:
            cli_diffs.append("piOptions")
        if (cur.get("tools") or {}) != want_tools:
            cli_diffs.append("tools")

        want_options = entry.get("options") or {}
        opts_changed = (cur.get("options") or {}) != want_options
        if not cli_diffs and not opts_changed:
            return None

        reasons = list(cli_diffs)
        if opts_changed:
            reasons.append("options")

        if cli_diffs:
            edit_args = list(args)
            if len(edit_args) > 1:
                edit_args[1] = "edit"
            return Action(
                name=name,
                verb="update",
                reason=f"{', '.join(reasons)} changed",
                args=edit_args,
                options=want_options,
                clear_pi_options=(pi_raw is None and bool(cur.get("piOptions"))),
            )
        return Action(
            name=name,
            verb="update",
            reason="options changed",
            args=args,
            options=want_options,
            options_only=True,
        )

    def _plan_existing_hook(self, entry: dict[str, Any], cur_listing: Any) -> Action | None:
        name = entry["name"]
        hfile = self._flag_value(entry["args"], "--file")
        if not hfile:
            return None
        hp = Path(hfile)
        if not hp.is_file() or hp.stat().st_size == 0:
            return None
        try:
            want = json.loads(hp.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            self.warn(f"could not read hook definition for {name}")
            return None
        entries = ((cur_listing or {}).get("source") or {}).get("entries") if isinstance(cur_listing, dict) else {}
        cur = (entries or {}).get(name) or {}
        if cur == want:
            return None
        edit_args = list(entry["args"])
        if len(edit_args) > 1:
            edit_args[1] = "edit"
        return Action(
            name=name,
            verb="update",
            reason="definition changed",
            args=edit_args,
        )

    @staticmethod
    def _dirs_equal(a: Path, b: Path) -> bool:
        if not a.is_dir() or not b.is_dir():
            return False
        cmp = filecmp.dircmp(a, b)
        if cmp.left_only or cmp.right_only or cmp.funny_files or cmp.diff_files:
            return False
        for common_file in cmp.common_files:
            if not filecmp.cmp(a / common_file, b / common_file, shallow=False):
                return False
        return all(Reconciler._dirs_equal(a / sub, b / sub) for sub in cmp.common_dirs)

    def _plan_existing_skill(self, entry: dict[str, Any], existing_names: set[str]) -> Action | None:
        name = entry["name"]
        args: list[str] = list(entry["args"])
        ssrc = Path(args[1]) if len(args) > 1 else None
        if ssrc and ssrc.is_dir() and not os.access(ssrc, os.W_OK):
            staged = self.cfg_dir / ".nix-sources" / name
            installed = self.cfg_dir / "skills" / name
            staged_same = self._dirs_equal(ssrc, staged)
            installed_same = (not (installed / "SKILL.md").exists()) or self._dirs_equal(ssrc, installed)
            if staged_same and installed_same:
                return None
            new_args = list(args)
            if "--force" not in new_args:
                new_args.append("--force")
            return Action(
                name=name,
                verb="update",
                reason="Nix store source changed",
                args=new_args,
            )

        # Multi-skill `--skill a,b,c` installs: install any skills added to the list.
        for i, tok in enumerate(args):
            if tok == "--skill" and i + 1 < len(args):
                want_skills = [s for s in args[i + 1].split(",") if s]
                missing = [s for s in want_skills if s not in existing_names]
                if not missing:
                    return None
                new_args = list(args)
                new_args[i + 1] = ",".join(missing)
                return Action(
                    name=name,
                    verb="update",
                    reason=f"adding missing skill(s): {', '.join(missing)}",
                    args=new_args,
                )
        return None

    # -- Core reconcile loop --------------------------------------------------

    @staticmethod
    def _extract_names(kind: str, listing: Any) -> set[str]:
        if listing is None:
            return set()
        if kind == "targets" and isinstance(listing, dict):
            return {t["name"] for t in (listing.get("targets") or []) if isinstance(t, dict) and "name" in t}
        if kind == "skills" and isinstance(listing, list):
            return {s["name"] for s in listing if isinstance(s, dict) and "name" in s}
        if kind == "plugins" and isinstance(listing, dict):
            pkgs = listing.get("packages")
            return set(pkgs.keys()) if isinstance(pkgs, dict) else set()
        if kind == "mcp" and isinstance(listing, dict):
            return {s["name"] for s in (listing.get("servers") or []) if isinstance(s, dict) and "name" in s}
        if kind == "hooks" and isinstance(listing, dict):
            entries = (listing.get("source") or {}).get("entries")
            return set(entries.keys()) if isinstance(entries, dict) else set()
        return set()

    @staticmethod
    def _make_tree_writable(root: Path) -> None:
        if not root.exists():
            return
        for path in [root, *root.rglob("*")]:
            try:
                mode = path.stat().st_mode
                path.chmod(mode | stat.S_IWUSR)
            except OSError:
                pass

    def _stage_store_skills(self, name: str, args: list[str]) -> list[str]:
        installed = self.cfg_dir / "skills" / name
        if installed.is_dir():
            self._make_tree_writable(installed)
        out_args = list(args)
        for i, tok in enumerate(out_args):
            p = Path(tok)
            if p.is_dir() and not os.access(p, os.W_OK):
                stage = self.cfg_dir / ".nix-sources" / name
                if stage.exists():
                    self._make_tree_writable(stage)
                    shutil.rmtree(stage)
                stage.parent.mkdir(parents=True, exist_ok=True)
                shutil.copytree(p, stage)
                self._make_tree_writable(stage)
                out_args[i] = str(stage)
        return out_args

    def _sync_mcp_yaml_fields(self, action: Action) -> None:
        if action.options:
            ok = self.yq_edit(
                ".mcp.servers[strenv(NAME)].options = env(OPTS)",
                env={"NAME": action.name, "OPTS": json.dumps(action.options)},
            )
            if not ok:
                self.warn(f"could not set options for mcp {action.name}")
        else:
            cur_opts = self.yq_get(".mcp.servers[strenv(NAME)].options // null", action.name)
            if cur_opts is not None:
                if not self.yq_edit("del(.mcp.servers[strenv(NAME)].options)", env={"NAME": action.name}):
                    self.warn(f"could not clear options for mcp {action.name}")
        if action.clear_pi_options:
            if not self.yq_edit("del(.mcp.servers[strenv(NAME)].piOptions)", env={"NAME": action.name}):
                self.warn(f"could not clear piOptions for mcp {action.name}")

    def ensure(self, kind: str, list_cmd: list[str]) -> None:
        ok, listing = self.ss_json(*list_cmd)
        if not ok:
            self.warn(f"could not list {kind}; skipped reconciling")
            return
        existing = self._extract_names(kind, listing)
        declared: list[dict[str, Any]] = list(self.decl.get(kind) or [])
        actions: list[Action] = []
        unchanged = 0

        for entry in declared:
            name = entry["name"]
            if name not in existing:
                actions.append(
                    Action(
                        name=name,
                        verb="add",
                        reason="missing",
                        args=list(entry["args"]),
                        dirs=list(entry.get("dirs") or []),
                        options=dict(entry.get("options") or {}),
                    )
                )
                continue

            action: Action | None = None
            if kind == "targets":
                action = self._plan_existing_target(entry)
            elif kind == "plugins":
                action = self._plan_existing_plugin(entry, listing)
            elif kind == "mcp":
                action = self._plan_existing_mcp(entry)
            elif kind == "hooks":
                action = self._plan_existing_hook(entry, listing)
            elif kind == "skills":
                action = self._plan_existing_skill(entry, existing)

            if action is not None:
                actions.append(action)
            else:
                unchanged += 1

        self.stats.unchanged += unchanged
        if not actions:
            if declared:
                self.say(f"{kind}: {unchanged} up to date")
            return

        adds = sum(1 for a in actions if a.verb == "add")
        updates = len(actions) - adds
        parts: list[str] = []
        if adds:
            parts.append(f"{adds} to add")
        if updates:
            parts.append(f"{updates} to update")
        suffix = f" ({unchanged} up to date)" if unchanged else ""
        self.say(f"{kind}: {', '.join(parts)}{suffix}")

        total = len(actions)
        for idx, action in enumerate(actions, start=1):
            self.say(f"  [{idx}/{total}] {kind}: {action.verb} {action.name} ({action.reason})")
            for d in action.dirs:
                Path(d).mkdir(parents=True, exist_ok=True)
            if action.replace_target:
                rm = self.run_cmd([self.ss, "target", "remove", action.name])
                if rm.returncode != 0:
                    self.warn(f"could not remove stale target {action.name}; existing state kept")
                    continue
            args = self._stage_store_skills(action.name, action.args) if kind == "skills" else action.args
            if not action.options_only:
                res = self.run_cmd([self.ss, *args])
                if res.returncode != 0:
                    self.warn(f"could not reconcile {kind} {action.name}; existing state kept")
                    continue
            if kind == "mcp":
                self._sync_mcp_yaml_fields(action)
            if action.verb == "add":
                self.stats.added += 1
            else:
                self.stats.updated += 1

    def reconcile_excludes(self) -> None:
        # Missing excludes go in one call per target; each call costs a second or
        # more, and there are dozens of patterns.
        ok, listing = self.ss_json("target", "list")
        if not ok or not isinstance(listing, dict):
            self.warn("could not list targets; skipped checking excludes")
            return
        by_target: dict[str, set[str]] = {}
        for t in listing.get("targets") or []:
            if isinstance(t, dict) and "name" in t:
                by_target.setdefault(t["name"], set()).update(t.get("exclude") or [])

        excludes: dict[str, list[str]] = self.decl.get("excludes") or {}
        changes: list[tuple[str, list[str]]] = []
        for target_name, patterns in excludes.items():
            have = by_target.get(target_name, set())
            missing = [p for p in patterns if p not in have]
            if missing:
                changes.append((target_name, missing))

        if not changes:
            self.say("excludes: up to date")
            return

        self.say(f"excludes: updating {len(changes)} target(s)")
        for target_name, missing in changes:
            self.say(f"  excludes: {target_name} (+{len(missing)} pattern(s))")
            cmd = [self.ss, "target", target_name]
            for p in missing:
                cmd += ["--add-exclude", p]
            if self.run_cmd(cmd).returncode != 0:
                self.warn(f"could not add excludes to target {target_name}; existing state kept")
            else:
                self.stats.updated += 1

    def _run_timed_step(self, label: str, cmd: list[str], fail_msg: str) -> None:
        self.say(label)
        t0 = time.monotonic()
        rc = self.run_cmd(cmd).returncode
        dt = time.monotonic() - t0
        if rc != 0:
            self.warn(f"{fail_msg} ({dt:.1f}s)")
            self.stats.errors += 1
            self.status = 1
        else:
            self.say(f"  done ({dt:.1f}s)")

    def run_updates(self) -> None:
        if not (self.force_update or self.decl.get("updateOnActivation") is True):
            return
        self._run_timed_step(
            "updating managed plugins...",
            [self.ss, "plugin", "update", "--all", "--global", "--json"],
            "plugin update failed",
        )
        self._run_timed_step(
            "updating standalone skills...",
            [self.ss, "update", "--all", "--global", "--json"],
            "skill update failed",
        )

    def _remove_rex_stubs(self) -> None:
        # Remove stub skill directories written imperatively by `rex skill setup`
        # so `sync --all` can replace them with Skillshare symlinks.
        if not any(s.get("name") == "rex" for s in (self.decl.get("skills") or [])):
            return
        skill_dirs: list[Path] = [Path.home() / ".agents" / "skills"]
        for t in self.decl.get("targets") or []:
            for raw_dir in t.get("dirs") or []:
                p = Path(raw_dir)
                skill_dirs.append(p if p.name == "skills" else p / "skills")
        for sdir in skill_dirs:
            rex_dir = sdir / "rex"
            skill_md = rex_dir / "SKILL.md"
            if rex_dir.is_dir() and not rex_dir.is_symlink() and skill_md.is_file():
                try:
                    content = skill_md.read_text(encoding="utf-8", errors="ignore")
                except OSError:
                    continue
                if any(line.startswith("  rex-stub:") for line in content.splitlines()):
                    shutil.rmtree(rex_dir, ignore_errors=True)

    def run_sync(self) -> None:
        if not self.do_sync:
            return
        # A declared hook owns its Agent entries: an identical hook another tool
        # wrote (Aide's RTK hook) is a conflict that blocks every hook write.
        # --replace takes over only that entry's duplicates.
        for hook in self.decl.get("hooks") or []:
            hname = hook["name"]
            if self.run_cmd([self.ss, "hooks", "sync", hname, "--replace"]).returncode != 0:
                self.warn(f"could not take over agent entries for hook {hname}")
                self.stats.errors += 1
                self.status = 1

        self._remove_rex_stubs()

        self._run_timed_step(
            "syncing resources to targets...",
            [self.ss, "sync", "--all"],
            "sync --all failed",
        )

        # Plugin sync installs through each agent's own CLI.
        for agent in self.decl.get("agents") or []:
            cli = AGENT_CLI_BINS.get(agent, agent)
            if shutil.which(cli) is None:
                self.warn(f"plugin sync needs `{cli}` on PATH; its plugins stay pending")

        self._run_timed_step(
            "syncing plugins (each agent CLI installs them; this can take several minutes)...",
            [self.ss, "sync", "plugins"],
            "sync plugins failed",
        )

    def register_opencode_plugins(self) -> None:
        # Skillshare registers OpenCode plugins as a file URL of index.js. OpenCode V2
        # skips that and loads only a directory, so the plugin's skills never appear.
        # Repair after sync, and also when sync is skipped: a previous registration
        # still needs the directory. Skillshare's file URL stays; it is the identity
        # the next sync matches.
        oc_dirs = list(self.decl.get("opencodeConfigDirs") or [])
        if not oc_dirs:
            return
        self.say(f"registering OpenCode plugin directories ({len(oc_dirs)} profile(s))")
        helper = Path(__file__).resolve().parent / "opencode-plugins.py"
        if self.run_cmd([sys.executable, str(helper), *oc_dirs]).returncode != 0:
            self.warn("could not register OpenCode plugin directories")
            self.stats.errors += 1
            self.status = 1

    def run(self) -> int:
        t0 = time.monotonic()
        if not self.ensure_init():
            return 1
        self.seed_opencode_dirs()
        self.ensure("targets", ["target", "list"])
        self.reconcile_excludes()
        self.ensure("skills", ["list"])
        self.ensure("plugins", ["plugin", "list"])
        self.ensure("mcp", ["mcp", "check", "--no-dns"])
        self.ensure("hooks", ["hooks", "list"])
        self.run_updates()
        self.run_sync()
        self.register_opencode_plugins()

        dt = time.monotonic() - t0
        summary = (
            f"done in {dt:.1f}s — "
            f"added {self.stats.added}, updated {self.stats.updated}, "
            f"unchanged {self.stats.unchanged}"
        )
        if self.stats.warnings:
            summary += f", warnings {self.stats.warnings}"
        if self.stats.errors:
            summary += f", errors {self.stats.errors}"
        self.say(summary)
        return self.status


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print("usage: reconcile.py SKILLSHARE DECLARATIONS.json [--no-sync] [--update]", file=sys.stderr)
        return 2
    ss = argv[1]
    decl_path = Path(argv[2])
    do_sync = True
    force_update = False
    for arg in argv[3:]:
        if arg == "--no-sync":
            do_sync = False
        elif arg == "--update":
            force_update = True
        else:
            print(f"skillshare: unknown option {arg}", file=sys.stderr)
            return 2
    return Reconciler(ss, decl_path, do_sync=do_sync, force_update=force_update).run()


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))

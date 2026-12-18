"""Handoff test adapter that executes scenarios inside the Godot GDScript simulation core.

Usage:
    python sanguo-three-kingdoms-research/handoff/tests/run.py --adapter tools/original/godot_sim_adapter.py
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CLIENT = ROOT / "client"
SCENARIOS_DIR = ROOT / "sanguo-three-kingdoms-research/handoff/scenarios"
DEFAULT_GODOT_PATHS = (
    Path(r"D:\Program Files\Godot_v4.7-stable_win64.exe\Godot_v4.7-stable_win64_console.exe"),
    Path(r"D:\Program Files\Godot_v4.7-stable_win64.exe\Godot_v4.7-stable_win64.exe"),
)

_CACHE: dict[str, list] | None = None


def _find_godot() -> str:
    env_bin = os.environ.get("GODOT_BIN")
    if env_bin and Path(env_bin).exists():
        return env_bin
    for name in ("godot_console", "godot", "godot4"):
        found = shutil.which(name)
        if found:
            return found
    for candidate in DEFAULT_GODOT_PATHS:
        if candidate.exists():
            return str(candidate)
    raise RuntimeError("Godot executable not found; set GODOT_BIN or add godot to PATH")


def _invoke_godot(scenarios: list[dict]) -> dict[str, list]:
    godot = _find_godot()
    with tempfile.TemporaryDirectory(prefix="sanguo_sim_") as tmp:
        in_path = Path(tmp) / "scenarios.json"
        out_path = Path(tmp) / "results.json"
        in_path.write_text(json.dumps(scenarios, ensure_ascii=False), encoding="utf-8")
        proc = subprocess.run(
            [
                godot, "--headless", "--path", str(CLIENT),
                "--script", "res://test/sim_handoff_runner.gd",
                "--", str(in_path), str(out_path),
            ],
            capture_output=True, text=True, encoding="utf-8", errors="replace", check=False,
        )
        if proc.returncode != 0 or not out_path.exists():
            raise RuntimeError(
                f"Godot sim runner failed (rc={proc.returncode}):\n{proc.stdout}\n{proc.stderr}"
            )
        return json.loads(out_path.read_text(encoding="utf-8"))


def _warm_cache() -> dict[str, list]:
    global _CACHE
    if _CACHE is not None:
        return _CACHE
    if SCENARIOS_DIR.exists():
        batch = [json.loads(p.read_text(encoding="utf-8")) for p in sorted(SCENARIOS_DIR.glob("*.json"))]
        _CACHE = _invoke_godot(batch)
    else:
        _CACHE = {}
    return _CACHE


def run_scenario(scenario: dict) -> list:
    cache = _warm_cache()
    sid = scenario.get("id", "")
    if sid in cache:
        return cache[sid]
    single = _invoke_godot([scenario])
    return single[sid]

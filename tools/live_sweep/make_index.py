#!/usr/bin/env python3
"""make_index.py - build a markdown contact sheet (index.md) from a sweep out dir.

Usage: python tools/live_sweep/make_index.py <sweep_out_dir> [more dirs...]
Each directory must contain manifest.tsv written by SweepLib.ps1 Shot/Note/Assert/Step.
Rows whose action starts with note:, assert: or sweep: are rendered as text lines;
all other rows are screenshots (shots/<file>).

Also prints a small summary when summary.json (written by run_sweep.ps1) is present.
"""
import json
import os
import sys


def _fmt_assert_bullet(time_s: str, action: str) -> str:
    # action is "assert: PASS message" / "assert: FAIL message" / "assert: SKIP message"
    body = action[len("assert:"):].strip()
    parts = body.split(" ", 1)
    result = parts[0] if parts else ""
    msg = parts[1] if len(parts) > 1 else ""
    if result == "FAIL":
        return f"- **[{time_s}] FAIL** {msg}"
    if result == "SKIP":
        return f"- **[{time_s}] SKIP** {msg}"
    return f"- [{time_s}] PASS {msg}"


def make_index(out_dir: str) -> str:
    manifest = os.path.join(out_dir, "manifest.tsv")
    if not os.path.exists(manifest):
        raise SystemExit(f"no manifest.tsv in {out_dir}")
    lines = []
    with open(manifest, "r", encoding="utf-8-sig") as f:
        rows = [r.rstrip("\r\n").split("\t") for r in f if r.strip()]
    lines.append(f"# Sweep index: {os.path.basename(os.path.abspath(out_dir))}\n")
    lines.append(f"Manifest: `{manifest}`\n")

    summary_path = os.path.join(out_dir, "summary.json")
    if os.path.exists(summary_path):
        try:
            with open(summary_path, "r", encoding="utf-8-sig") as f:
                s = json.load(f)
            a = s.get("assertions", {}) or {}
            lines.append(
                f"**status:** {s.get('status', '?')} | shots: {s.get('shots', '?')} | "
                f"assertions: pass={a.get('pass', 0)} fail={a.get('fail', 0)} skip={a.get('skip', 0)} | "
                f"duration: {s.get('durationSec', '?')} s | pid: {s.get('pid', '?')}\n"
            )
            if s.get("error"):
                lines.append(f"**error:** {s['error']}\n")
            changed = s.get("iniChangedKeys") or []
            if changed:
                lines.append("**INI changed:** " + "; ".join(changed) + "\n")
        except Exception as exc:  # noqa: BLE001 - index must still build
            lines.append(f"_(summary.json unreadable: {exc})_\n")

    run_log = os.path.join(out_dir, "run.log")
    if os.path.exists(run_log):
        lines.append("## run.log (tail)\n")
        with open(run_log, "rb") as f:
            raw = f.read()
        enc = "utf-16" if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8-sig"
        tail = raw.decode(enc, "replace").strip().splitlines()[-25:]
        lines.append("```")
        lines.extend(tail)
        lines.append("```\n")
    lines.append("## Steps\n")
    for r in rows[1:]:
        if len(r) < 7:
            continue
        idx, time_s, pid, shot, action, loglines, logfile = r[:7]
        if action.startswith("note:"):
            lines.append(f"- **[{time_s}]** _{action[5:].strip()}_")
            continue
        if action.startswith("assert:"):
            lines.append(_fmt_assert_bullet(time_s, action))
            continue
        if action.startswith("sweep:"):
            lines.append(f"- **[{time_s}]** {action[6:].strip()}")
            continue
        rel = f"shots/{shot}"
        flag = ""
        if action.startswith("shot:"):
            flag = f", **{action[5:]}**"
        lines.append(f"### {idx}. {shot}  ({time_s}, pid {pid}, log +{loglines} lines{flag})")
        if logfile:
            rel_log = os.path.relpath(logfile, out_dir).replace("\\", "/")
            lines.append(f"log: `{rel_log}`")
        lines.append("")
        if os.path.exists(os.path.join(out_dir, "shots", shot)):
            lines.append(f"![{shot}]({rel})")
        else:
            lines.append(f"_(missing screenshot file: `{rel}`)_")
        lines.append("")
    out = os.path.join(out_dir, "index.md")
    with open(out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    return out


def main() -> int:
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    for d in sys.argv[1:]:
        if not os.path.isdir(d):
            print(f"skip (not a dir): {d}")
            continue
        print(make_index(d))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

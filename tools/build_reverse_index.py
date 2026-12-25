#!/usr/bin/env python3
"""Build a compact, build-bound SQLite reverse index from raw TSV datasets.

Reads functions.tsv, calls.tsv, refs.tsv, imports.tsv and strings.tsv without
modifying them, writes reverse/index.sqlite (or --output), and updates the
companion provenance manifest (reverse/index.manifest.json or --manifest).

Usage:
    python tools/build_reverse_index.py --source-commit <git-sha>
    python tools/build_reverse_index.py --input-dir <dir> --output <db> --manifest <json>
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import sqlite3
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Tuple


SCHEMA_VERSION = 1
DEFAULT_INPUT_DIR = Path(r"D:\sr4-re\work\full_disasm")
DEFAULT_BUILD_ID = "steam-10919019"
DEFAULT_GAME_EXE = "sr_hv.exe"
DEFAULT_GAME_BUILD_LABEL = "Steam buildid 10919019"
DEFAULT_GAME_SHA256 = "3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b"
DEFAULT_IMAGE_BASE = "0x140000000"
INPUT_FILES = ("functions.tsv", "calls.tsv", "refs.tsv", "imports.tsv", "strings.tsv")

# Controlled tag vocabulary from reverse/index.schema.md.
CONTROLLED_TAGS = (
    "display", "focus", "dxgi", "render", "present", "window", "input", "hotplug",
    "steam", "eos", "online", "lobby", "p2p", "social", "callback",
    "lua", "ui", "config", "loc", "subtitle", "caption", "font", "unicode",
    "boot", "loading", "stability", "telemetry",
)

# Conservative keyword hints for auto-tagging functions from referenced strings
# and imports. Auto-tags are always recorded with confidence="partial".
IMPORT_TAG_RULES: Tuple[Tuple[str, Tuple[str, ...]], ...] = (
    ("setfullscreenstate", ("display", "dxgi")),
    ("resizetarget", ("display", "dxgi")),
    ("resizebuffers", ("display", "dxgi")),
    ("createswapchain", ("display", "dxgi", "render")),
    ("getcontainingoutput", ("display", "dxgi", "hotplug")),
    ("enumoutputs", ("display", "dxgi", "hotplug")),
    ("dxgi", ("dxgi", "render")),
    ("d3d11", ("render",)),
    ("present", ("render", "present")),
    ("setwindowpos", ("window", "display")),
    ("showwindow", ("window", "display")),
    ("getforegroundwindow", ("window", "focus")),
    ("setforegroundwindow", ("window", "focus")),
    ("changedisplaysettings", ("display", "hotplug")),
    ("enumdisplaysettings", ("display", "hotplug")),
    ("enumdisplaymonitors", ("display", "hotplug")),
    ("registerdevicenotification", ("hotplug",)),
    ("directinput", ("input",)),
    ("xinput", ("input",)),
    ("steam", ("steam", "online")),
    ("eos_", ("eos", "online")),
    ("eossdk", ("eos", "online")),
    ("lobby", ("lobby", "online")),
    ("p2p", ("p2p", "online")),
)

STRING_TAG_RULES: Tuple[Tuple[str, Tuple[str, ...]], ...] = (
    ("fullscreen", ("display",)),
    ("display.ini", ("display", "config")),
    ("wm_activate", ("focus", "window")),
    ("focus lost", ("focus",)),
    ("hotplug", ("hotplug",)),
    ("eos_", ("eos", "online")),
    ("epic", ("eos", "online")),
    ("steam", ("steam", "online")),
    ("lobby", ("lobby", "online")),
    ("subtitle", ("subtitle", "loc")),
    ("caption", ("caption", "loc")),
    ("vf3", ("font",)),
    ("font", ("font",)),
    ("localize", ("loc",)),
    (".le_strings", ("loc",)),
    ("vint", ("ui",)),
    ("lua_", ("lua",)),
    ("loading", ("loading",)),
    ("telemetry", ("telemetry",)),
)


SCHEMA_SQL = """
CREATE TABLE builds (
    build_id TEXT PRIMARY KEY,
    exe_name TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    image_base TEXT NOT NULL,
    created_utc TEXT NOT NULL
);

CREATE TABLE evidence (
    evidence_id INTEGER PRIMARY KEY AUTOINCREMENT,
    dataset TEXT NOT NULL,
    relative_path TEXT NOT NULL,
    locator TEXT NOT NULL,
    content_sha256 TEXT,
    note TEXT
);

CREATE TABLE functions (
    function_id INTEGER PRIMARY KEY AUTOINCREMENT,
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    rva INTEGER NOT NULL,
    end_rva INTEGER NOT NULL,
    size INTEGER NOT NULL,
    name TEXT,
    confidence TEXT NOT NULL,
    evidence_id INTEGER REFERENCES evidence(evidence_id),
    n_insns INTEGER,
    n_callers INTEGER,
    UNIQUE(build_id, rva)
);

CREATE TABLE strings (
    string_id INTEGER PRIMARY KEY AUTOINCREMENT,
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    rva INTEGER NOT NULL,
    encoding TEXT NOT NULL,
    text TEXT NOT NULL,
    evidence_id INTEGER REFERENCES evidence(evidence_id)
);

CREATE TABLE imports (
    import_id INTEGER PRIMARY KEY AUTOINCREMENT,
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    dll TEXT NOT NULL,
    symbol TEXT,
    ordinal INTEGER,
    iat_rva INTEGER NOT NULL,
    evidence_id INTEGER REFERENCES evidence(evidence_id),
    UNIQUE(build_id, iat_rva)
);

CREATE TABLE xrefs (
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    from_rva INTEGER NOT NULL,
    to_rva INTEGER NOT NULL,
    kind TEXT NOT NULL,
    confidence TEXT NOT NULL,
    evidence_id INTEGER REFERENCES evidence(evidence_id)
);

CREATE TABLE calls (
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    caller_rva INTEGER NOT NULL,
    callee_rva INTEGER NOT NULL,
    kind TEXT NOT NULL,
    confidence TEXT NOT NULL,
    evidence_id INTEGER REFERENCES evidence(evidence_id)
);

CREATE TABLE globals (
    global_id INTEGER PRIMARY KEY AUTOINCREMENT,
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    rva INTEGER NOT NULL,
    size INTEGER,
    name TEXT,
    access_model TEXT,
    evidence_id INTEGER REFERENCES evidence(evidence_id)
);

CREATE TABLE vtables (
    vtable_id INTEGER PRIMARY KEY AUTOINCREMENT,
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    rva INTEGER NOT NULL,
    class_hint TEXT,
    slot INTEGER,
    target_rva INTEGER,
    evidence_id INTEGER REFERENCES evidence(evidence_id)
);

CREATE TABLE patch_sites (
    patch_id INTEGER PRIMARY KEY AUTOINCREMENT,
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    name TEXT NOT NULL,
    signature TEXT,
    expected_bytes TEXT,
    replacement_bytes TEXT,
    source_path TEXT,
    evidence_id INTEGER REFERENCES evidence(evidence_id)
);

CREATE TABLE tags (
    tag_id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE
);

CREATE TABLE function_tags (
    build_id TEXT NOT NULL REFERENCES builds(build_id),
    function_rva INTEGER NOT NULL,
    tag_id INTEGER NOT NULL REFERENCES tags(tag_id),
    confidence TEXT NOT NULL,
    PRIMARY KEY(build_id, function_rva, tag_id)
);

CREATE INDEX idx_functions_build_rva ON functions(build_id, rva);
CREATE INDEX idx_strings_build_rva ON strings(build_id, rva);
CREATE INDEX idx_strings_text ON strings(text);
CREATE INDEX idx_imports_build_iat ON imports(build_id, iat_rva);
CREATE INDEX idx_imports_symbol ON imports(symbol);
CREATE INDEX idx_xrefs_build_from ON xrefs(build_id, from_rva);
CREATE INDEX idx_xrefs_build_to ON xrefs(build_id, to_rva);
CREATE INDEX idx_calls_build_caller ON calls(build_id, caller_rva);
CREATE INDEX idx_calls_build_callee ON calls(build_id, callee_rva);
CREATE INDEX idx_function_tags_tag ON function_tags(build_id, tag_id, function_rva);
"""


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_int(value: str) -> int:
    text = value.strip()
    return int(text, 16) if text.lower().startswith("0x") else int(text, 10)


def parse_import_name(raw: str) -> Tuple[str, Optional[str], Optional[int]]:
    if "!" in raw:
        dll, rest = raw.split("!", 1)
    else:
        return ("", raw, None)
    if rest.startswith("#") and rest[1:].isdigit():
        return (dll, None, int(rest[1:], 10))
    return (dll, rest, None)


def iter_tsv(path: Path) -> Iterable[Dict[str, str]]:
    with path.open("r", encoding="utf-8", errors="replace", newline="") as fh:
        reader = csv.DictReader(fh, delimiter="\t")
        for row in reader:
            yield row


def get_or_create_evidence(
    conn: sqlite3.Connection,
    cache: Dict[Tuple[str, str, str], int],
    dataset: str,
    relative_path: str,
    locator: str,
    content_sha256: Optional[str] = None,
    note: Optional[str] = None,
) -> int:
    key = (dataset, relative_path, locator)
    existing = cache.get(key)
    if existing is not None:
        return existing
    cur = conn.execute(
        "INSERT INTO evidence(dataset, relative_path, locator, content_sha256, note) "
        "VALUES (?, ?, ?, ?, ?)",
        (dataset, relative_path, locator, content_sha256, note),
    )
    eid = int(cur.lastrowid)
    cache[key] = eid
    return eid


def build_index(
    input_dir: Path,
    output_path: Path,
    manifest_path: Optional[Path],
    source_commit: str,
    build_id: str,
    exe_name: str,
    build_label: str,
    game_sha256: str,
    image_base: str,
    dataset_name: str,
    game_exe_path: Optional[Path],
) -> Dict[str, object]:
    for name in INPUT_FILES:
        p = input_dir / name
        if not p.is_file():
            raise FileNotFoundError(f"Missing required input TSV: {p}")

    if game_exe_path is not None:
        actual_sha = sha256_file(game_exe_path)
        if actual_sha.lower() != game_sha256.lower():
            raise ValueError(
                f"Game executable SHA-256 mismatch for {game_exe_path}: "
                f"expected {game_sha256}, got {actual_sha}"
            )

    source_hashes = {name: sha256_file(input_dir / name) for name in INPUT_FILES}
    generated_at_utc = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    output_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_output = output_path.with_suffix(output_path.suffix + ".tmp")
    if tmp_output.exists():
        tmp_output.unlink()

    conn = sqlite3.connect(str(tmp_output))
    try:
        conn.execute("PRAGMA journal_mode = OFF")
        conn.execute("PRAGMA synchronous = OFF")
        conn.execute("PRAGMA temp_store = MEMORY")
        conn.executescript(SCHEMA_SQL)

        conn.execute(
            "INSERT INTO builds(build_id, exe_name, sha256, image_base, created_utc) "
            "VALUES (?, ?, ?, ?, ?)",
            (build_id, exe_name, game_sha256.lower(), image_base, generated_at_utc),
        )

        tag_ids: Dict[str, int] = {}
        for tag in CONTROLLED_TAGS:
            cur = conn.execute("INSERT INTO tags(name) VALUES (?)", (tag,))
            tag_ids[tag] = int(cur.lastrowid)

        ev_cache: Dict[Tuple[str, str, str], int] = {}
        fn_ev_id = get_or_create_evidence(
            conn, ev_cache, dataset_name, "functions.tsv", "tsv",
            source_hashes["functions.tsv"], "function inventory",
        )
        calls_ev_id = get_or_create_evidence(
            conn, ev_cache, dataset_name, "calls.tsv", "tsv",
            source_hashes["calls.tsv"], "direct call graph",
        )
        refs_ev_id = get_or_create_evidence(
            conn, ev_cache, dataset_name, "refs.tsv", "tsv",
            source_hashes["refs.tsv"], "string and IAT xrefs",
        )
        imports_ev_id = get_or_create_evidence(
            conn, ev_cache, dataset_name, "imports.tsv", "tsv",
            source_hashes["imports.tsv"], "PE IAT imports",
        )
        strings_ev_id = get_or_create_evidence(
            conn, ev_cache, dataset_name, "strings.tsv", "tsv",
            source_hashes["strings.tsv"], "extracted string table",
        )

        func_rows: List[Tuple[object, ...]] = []
        known_func_rvas = set()
        for row in iter_tsv(input_dir / "functions.tsv"):
            rva = parse_int(row["begin_rva"])
            end_rva = parse_int(row["end_rva"])
            size = int(row["size"])
            chunk = (row.get("chunk") or "").strip()
            n_insns = int(row["n_insns"]) if row.get("n_insns") else None
            n_callers = int(row["n_callers"]) if row.get("n_callers") else None
            if chunk:
                ev_id = get_or_create_evidence(
                    conn, ev_cache, dataset_name, f"chunks/{chunk}",
                    "chunk-rva", None, None,
                )
            else:
                ev_id = fn_ev_id
            known_func_rvas.add(rva)
            func_rows.append(
                (build_id, rva, end_rva, size, None, "confirmed-static", ev_id, n_insns, n_callers)
            )
        func_rows.sort(key=lambda r: r[1])
        conn.executemany(
            "INSERT OR IGNORE INTO functions("
            "build_id, rva, end_rva, size, name, confidence, evidence_id, n_insns, n_callers"
            ") VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            func_rows,
        )

        import_rows: List[Tuple[object, ...]] = []
        import_text_by_rva: Dict[int, str] = {}
        for row in iter_tsv(input_dir / "imports.tsv"):
            iat_rva = parse_int(row["iat_rva"])
            raw_name = row["name"].strip()
            dll, symbol, ordinal = parse_import_name(raw_name)
            import_text_by_rva[iat_rva] = raw_name
            import_rows.append((build_id, dll, symbol, ordinal, iat_rva, imports_ev_id))
        import_rows.sort(key=lambda r: r[4])
        conn.executemany(
            "INSERT OR IGNORE INTO imports("
            "build_id, dll, symbol, ordinal, iat_rva, evidence_id"
            ") VALUES (?, ?, ?, ?, ?, ?)",
            import_rows,
        )

        string_rows: List[Tuple[object, ...]] = []
        string_text_by_rva: Dict[int, str] = {}
        for row in iter_tsv(input_dir / "strings.tsv"):
            rva = parse_int(row["rva"])
            enc = row["kind"].strip()
            text = row["text"]
            string_text_by_rva.setdefault(rva, text)
            string_rows.append((build_id, rva, enc, text, strings_ev_id))
        string_rows.sort(key=lambda r: (r[1], r[2], r[3]))
        conn.executemany(
            "INSERT INTO strings(build_id, rva, encoding, text, evidence_id) "
            "VALUES (?, ?, ?, ?, ?)",
            string_rows,
        )

        xref_rows: List[Tuple[object, ...]] = []
        auto_tags: set[Tuple[int, str]] = set()
        for row in iter_tsv(input_dir / "refs.tsv"):
            from_rva = parse_int(row["func_rva"])
            to_rva = parse_int(row["target_rva"])
            kind = row["kind"].strip()
            xref_rows.append((build_id, from_rva, to_rva, kind, "confirmed-static", refs_ev_id))
            if from_rva in known_func_rvas:
                if kind == "iat":
                    imp_lower = import_text_by_rva.get(to_rva, row.get("preview", "")).lower()
                    for needle, tags in IMPORT_TAG_RULES:
                        if needle in imp_lower:
                            for t in tags:
                                auto_tags.add((from_rva, t))
                elif kind == "string":
                    s_lower = string_text_by_rva.get(to_rva, row.get("preview", "")).lower()
                    for needle, tags in STRING_TAG_RULES:
                        if needle in s_lower:
                            for t in tags:
                                auto_tags.add((from_rva, t))
        xref_rows.sort(key=lambda r: (r[1], r[2], r[3]))
        conn.executemany(
            "INSERT INTO xrefs(build_id, from_rva, to_rva, kind, confidence, evidence_id) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            xref_rows,
        )

        call_rows: List[Tuple[object, ...]] = []
        for row in iter_tsv(input_dir / "calls.tsv"):
            caller_rva = parse_int(row["caller_rva"])
            callee_rva = parse_int(row["callee_rva"])
            call_rows.append((build_id, caller_rva, callee_rva, "direct", "confirmed-static", calls_ev_id))
        call_rows.sort(key=lambda r: (r[1], r[2]))
        conn.executemany(
            "INSERT INTO calls(build_id, caller_rva, callee_rva, kind, confidence, evidence_id) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            call_rows,
        )

        tag_rows = sorted(
            (build_id, rva, tag_ids[tag], "partial")
            for rva, tag in auto_tags
            if tag in tag_ids
        )
        conn.executemany(
            "INSERT OR IGNORE INTO function_tags(build_id, function_rva, tag_id, confidence) "
            "VALUES (?, ?, ?, ?)",
            tag_rows,
        )

        counts = {
            "calls": int(conn.execute("SELECT COUNT(*) FROM calls").fetchone()[0]),
            "functions": int(conn.execute("SELECT COUNT(*) FROM functions").fetchone()[0]),
            "imports": int(conn.execute("SELECT COUNT(*) FROM imports").fetchone()[0]),
            "strings": int(conn.execute("SELECT COUNT(*) FROM strings").fetchone()[0]),
            "xrefs": int(conn.execute("SELECT COUNT(*) FROM xrefs").fetchone()[0]),
        }

        conn.commit()
        conn.execute("VACUUM")
    finally:
        conn.close()

    if output_path.exists():
        output_path.unlink()
    tmp_output.replace(output_path)

    index_sha256 = sha256_file(output_path)
    index_bytes = output_path.stat().st_size

    manifest: Dict[str, object] = {
        "schema_version": SCHEMA_VERSION,
        "status": "ready",
        "build_id": build_id,
        "game_executable": exe_name,
        "game_build_label": build_label,
        "game_sha256": game_sha256.lower(),
        "image_base": image_base,
        "canonical_source_commit": source_commit,
        "source_datasets": [str(input_dir / name) for name in INPUT_FILES],
        "source_hashes": source_hashes,
        "counts": counts,
        "auto_function_tags": len(tag_rows),
        "index_file": output_path.name,
        "index_bytes": index_bytes,
        "index_sha256": index_sha256,
        "generator": "tools/build_reverse_index.py",
        "generated_at_utc": generated_at_utc,
    }

    if manifest_path is not None:
        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        manifest_path.write_text(
            json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
            newline="\n",
        )

    return manifest


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    repo_root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(
        description="Build compact SQLite reverse index from raw TSV datasets."
    )
    parser.add_argument(
        "--input-dir",
        type=Path,
        default=DEFAULT_INPUT_DIR,
        help="Directory containing functions/calls/refs/imports/strings TSV files.",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=repo_root / "reverse" / "index.sqlite",
        help="Output SQLite index path.",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=None,
        help="Output JSON provenance manifest path (defaults to reverse/index.manifest.json only when --output is default).",
    )
    parser.add_argument(
        "--source-commit",
        default="unknown",
        help="Canonical Git commit hash recorded in the manifest.",
    )
    parser.add_argument("--build-id", default=DEFAULT_BUILD_ID)
    parser.add_argument("--exe-name", default=DEFAULT_GAME_EXE)
    parser.add_argument("--build-label", default=DEFAULT_GAME_BUILD_LABEL)
    parser.add_argument("--game-sha256", default=DEFAULT_GAME_SHA256)
    parser.add_argument("--image-base", default=DEFAULT_IMAGE_BASE)
    parser.add_argument("--dataset", default="full_disasm")
    parser.add_argument(
        "--verify-game-exe",
        type=Path,
        default=None,
        help="Optional path to sr_hv.exe; if set, abort on SHA-256 mismatch.",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    repo_root = Path(__file__).resolve().parents[1]
    args = parse_args(argv)
    default_output = (repo_root / "reverse" / "index.sqlite").resolve()
    manifest_path = args.manifest
    if manifest_path is None and args.output.resolve() == default_output:
        manifest_path = repo_root / "reverse" / "index.manifest.json"
    manifest = build_index(
        input_dir=args.input_dir,
        output_path=args.output,
        manifest_path=manifest_path,
        source_commit=args.source_commit,
        build_id=args.build_id,
        exe_name=args.exe_name,
        build_label=args.build_label,
        game_sha256=args.game_sha256,
        image_base=args.image_base,
        dataset_name=args.dataset,
        game_exe_path=args.verify_game_exe,
    )
    print(
        f"Built {args.output} ({manifest['index_bytes']} bytes, "
        f"sha256={manifest['index_sha256'][:12]}...) counts={manifest['counts']} "
        f"auto_tags={manifest['auto_function_tags']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

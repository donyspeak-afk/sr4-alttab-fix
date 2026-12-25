#!/usr/bin/env python3
"""Search reverse/index.sqlite and return ranked candidate functions.

NOTE: Candidate ranking is a navigation aid, NOT proof of semantics. Always
verify findings against the raw disassembly chunk locator or runtime evidence.

Examples:
    python reverse/query.py --text WM_ACTIVATEAPP
    python reverse/query.py --text fullscreen --tag display
    python reverse/query.py --import SetFullscreenState
    python reverse/query.py --xref 0xA11E90
    python reverse/query.py --callee 0xA0EA70 --limit 20
    python reverse/query.py --query "focus minimize" --json
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
import sys
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple


DEFAULT_INDEX = Path(__file__).resolve().parent / "index.sqlite"
DEFAULT_LIMIT = 20

# Transparent scoring weights.
WEIGHT_TEXT_STRING = 40.0
WEIGHT_TEXT_NAME = 50.0
WEIGHT_IMPORT = 45.0
WEIGHT_XREF = 60.0
WEIGHT_CALLEE = 35.0
WEIGHT_CALLER = 25.0
WEIGHT_TAG = 10.0
WEIGHT_EVIDENCE_BONUS = 2.0


def parse_rva(raw: str) -> int:
    text = raw.strip()
    return int(text, 16) if text.lower().startswith("0x") else int(text, 10)


def fmt_rva(rva: int) -> str:
    return f"0x{rva:08X}"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def open_readonly(index_path: Path) -> sqlite3.Connection:
    if not index_path.is_file():
        raise FileNotFoundError(f"Reverse index not found: {index_path}")
    uri = f"file:{index_path.resolve().as_posix()}?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    conn.row_factory = sqlite3.Row
    return conn


def resolve_build_id(conn: sqlite3.Connection, requested: Optional[str]) -> str:
    rows = conn.execute("SELECT build_id FROM builds ORDER BY build_id").fetchall()
    build_ids = [r["build_id"] for r in rows]
    if not build_ids:
        raise RuntimeError("Index contains no builds rows.")
    if requested is not None:
        if requested not in build_ids:
            raise ValueError(
                f"Requested build_id '{requested}' not found. Available: {', '.join(build_ids)}"
            )
        return requested
    if len(build_ids) > 1:
        raise ValueError(
            "Index contains multiple build IDs; specify --build-id to avoid mixing RVAs. "
            f"Available: {', '.join(build_ids)}"
        )
    return build_ids[0]


def format_import(dll: Optional[str], symbol: Optional[str], ordinal: Optional[int]) -> str:
    sym = symbol if symbol is not None else (f"#{ordinal}" if ordinal is not None else "?")
    return f"{dll}!{sym}" if dll else sym


def run_query(
    conn: sqlite3.Connection,
    build_id: str,
    texts: List[str],
    imports: List[str],
    xrefs: List[int],
    callees: List[int],
    callers: List[int],
    tags: List[str],
    free_query: Optional[str],
    limit: int,
) -> List[Dict[str, object]]:
    scores: Dict[int, float] = defaultdict(float)
    reasons: Dict[int, List[str]] = defaultdict(list)

    def add_hit(rva: int, weight: float, reason: str) -> None:
        if reason in reasons[rva]:
            return
        scores[rva] += weight
        reasons[rva].append(reason)

    text_terms = [t.strip() for t in texts if t.strip()]
    if free_query:
        for tok in free_query.split():
            tok = tok.strip()
            if tok and tok not in text_terms:
                text_terms.append(tok)

    for term in text_terms:
        like = f"%{term}%"
        # Function name matches.
        for row in conn.execute(
            "SELECT rva, name FROM functions "
            "WHERE build_id = ? AND name IS NOT NULL AND name LIKE ? COLLATE NOCASE",
            (build_id, like),
        ):
            add_hit(int(row["rva"]), WEIGHT_TEXT_NAME, f"name:{row['name']}")

        # Referenced string matches.
        for row in conn.execute(
            "SELECT DISTINCT x.from_rva, s.text "
            "FROM strings s "
            "JOIN xrefs x ON x.build_id = s.build_id AND x.to_rva = s.rva AND x.kind = 'string' "
            "WHERE s.build_id = ? AND s.text LIKE ? COLLATE NOCASE",
            (build_id, like),
        ):
            snippet = row["text"].replace("\t", " ").replace("\n", " ")
            if len(snippet) > 48:
                snippet = snippet[:45] + "..."
            add_hit(int(row["from_rva"]), WEIGHT_TEXT_STRING, f"string:{snippet}")

        # In --query mode, also check imports and tags so multi-word queries work broadly.
        if free_query and term in free_query.split():
            for row in conn.execute(
                "SELECT DISTINCT x.from_rva, i.dll, i.symbol, i.ordinal "
                "FROM imports i "
                "JOIN xrefs x ON x.build_id = i.build_id AND x.to_rva = i.iat_rva AND x.kind = 'iat' "
                "WHERE i.build_id = ? AND ("
                "  (i.symbol IS NOT NULL AND i.symbol LIKE ? COLLATE NOCASE) OR "
                "  i.dll LIKE ? COLLATE NOCASE"
                ")",
                (build_id, like, like),
            ):
                add_hit(
                    int(row["from_rva"]),
                    WEIGHT_IMPORT * 0.8,
                    f"import:{format_import(row['dll'], row['symbol'], row['ordinal'])}",
                )

    for imp in imports:
        needle = imp.strip()
        if not needle:
            continue
        like = f"%{needle}%"
        for row in conn.execute(
            "SELECT DISTINCT x.from_rva, i.dll, i.symbol, i.ordinal "
            "FROM imports i "
            "JOIN xrefs x ON x.build_id = i.build_id AND x.to_rva = i.iat_rva AND x.kind = 'iat' "
            "WHERE i.build_id = ? AND ("
            "  (i.symbol IS NOT NULL AND i.symbol LIKE ? COLLATE NOCASE) OR "
            "  i.dll LIKE ? COLLATE NOCASE OR "
            "  (i.dll || '!' || COALESCE(i.symbol, '#' || i.ordinal)) LIKE ? COLLATE NOCASE"
            ")",
            (build_id, like, like, like),
        ):
            add_hit(
                int(row["from_rva"]),
                WEIGHT_IMPORT,
                f"import:{format_import(row['dll'], row['symbol'], row['ordinal'])}",
            )

    for target in xrefs:
        for row in conn.execute(
            "SELECT DISTINCT from_rva, kind FROM xrefs WHERE build_id = ? AND to_rva = ?",
            (build_id, target),
        ):
            add_hit(int(row["from_rva"]), WEIGHT_XREF, f"xref:{fmt_rva(target)}({row['kind']})")

    for callee in callees:
        for row in conn.execute(
            "SELECT DISTINCT caller_rva FROM calls WHERE build_id = ? AND callee_rva = ?",
            (build_id, callee),
        ):
            add_hit(int(row["caller_rva"]), WEIGHT_CALLEE, f"call:{fmt_rva(callee)}")

    for caller in callers:
        for row in conn.execute(
            "SELECT DISTINCT callee_rva FROM calls WHERE build_id = ? AND caller_rva = ?",
            (build_id, caller),
        ):
            add_hit(int(row["callee_rva"]), WEIGHT_CALLER, f"callee_of:{fmt_rva(caller)}")

    tag_filter: Set[str] = {t.strip().lower() for t in tags if t.strip()}
    if tag_filter:
        has_primary_criteria = bool(text_terms or imports or xrefs or callees or callers)
        tagged_rvas: Set[int] = set()
        for tag in sorted(tag_filter):
            for row in conn.execute(
                "SELECT ft.function_rva "
                "FROM function_tags ft "
                "JOIN tags t ON t.tag_id = ft.tag_id "
                "WHERE ft.build_id = ? AND LOWER(t.name) = ?",
                (build_id, tag),
            ):
                rva = int(row["function_rva"])
                tagged_rvas.add(rva)
                if not has_primary_criteria or rva in scores:
                    add_hit(rva, WEIGHT_TAG, f"tag:{tag}")
        if has_primary_criteria:
            for rva in list(scores.keys()):
                if rva not in tagged_rvas:
                    del scores[rva]
                    del reasons[rva]

    if not scores:
        return []

    # Apply small bonus for existing evidence locator, then sort deterministically.
    ranked_rvas = list(scores.keys())
    meta: Dict[int, sqlite3.Row] = {}
    batch_size = 500
    for i in range(0, len(ranked_rvas), batch_size):
        chunk = ranked_rvas[i : i + batch_size]
        placeholders = ",".join("?" for _ in chunk)
        sql = (
            "SELECT f.rva, f.size, f.name, f.confidence, "
            "e.dataset, e.relative_path, e.locator "
            "FROM functions f "
            "LEFT JOIN evidence e ON e.evidence_id = f.evidence_id "
            f"WHERE f.build_id = ? AND f.rva IN ({placeholders})"
        )
        for row in conn.execute(sql, [build_id, *chunk]):
            rva = int(row["rva"])
            meta[rva] = row
            if row["relative_path"]:
                scores[rva] += WEIGHT_EVIDENCE_BONUS

    ordered = sorted(scores.keys(), key=lambda rva: (-scores[rva], rva))
    if limit > 0:
        ordered = ordered[:limit]

    results: List[Dict[str, object]] = []
    for rank, rva in enumerate(ordered, start=1):
        row = meta.get(rva)
        fn_tags = [
            r["name"]
            for r in conn.execute(
                "SELECT t.name FROM function_tags ft "
                "JOIN tags t ON t.tag_id = ft.tag_id "
                "WHERE ft.build_id = ? AND ft.function_rva = ? "
                "ORDER BY t.name",
                (build_id, rva),
            )
        ]
        caller_count = int(
            conn.execute(
                "SELECT COUNT(*) FROM calls WHERE build_id = ? AND callee_rva = ?",
                (build_id, rva),
            ).fetchone()[0]
        )
        callee_count = int(
            conn.execute(
                "SELECT COUNT(*) FROM calls WHERE build_id = ? AND caller_rva = ?",
                (build_id, rva),
            ).fetchone()[0]
        )
        if row is not None and row["relative_path"]:
            evidence = f"{row['dataset']}/{row['relative_path']}#rva-{rva:08X}"
        else:
            evidence = "none"
        results.append(
            {
                "rank": rank,
                "score": round(scores[rva], 2),
                "build_id": build_id,
                "rva": fmt_rva(rva),
                "name": (row["name"] if row is not None and row["name"] else f"sub_{rva:08X}"),
                "size": (int(row["size"]) if row is not None else 0),
                "reasons": reasons[rva],
                "tags": fn_tags,
                "callers": caller_count,
                "callees": callee_count,
                "evidence": evidence,
                "confidence": (row["confidence"] if row is not None else "unknown"),
            }
        )
    return results


def render_plain(results: List[Dict[str, object]]) -> str:
    if not results:
        return "No matching functions found.\n"
    lines: List[str] = []
    for item in results:
        lines.append(
            f"{item['rank']:02d}  {item['score']:5.1f}  {item['rva']}  {item['name']}  "
            f"(size={item['size']})"
        )
        lines.append(f"    reasons={','.join(item['reasons'])}")
        tags = ",".join(item["tags"]) if item["tags"] else "-"
        lines.append(
            f"    tags={tags} callers={item['callers']} callees={item['callees']} "
            f"confidence={item['confidence']}"
        )
        lines.append(f"    evidence={item['evidence']}")
    return "\n".join(lines) + "\n"


def render_markdown(results: List[Dict[str, object]]) -> str:
    header = (
        "| Rank | Score | RVA | Name | Size | Callers | Callees | Tags | Reasons | Evidence |\n"
        "| ---: | ---: | --- | --- | ---: | ---: | ---: | --- | --- | --- |\n"
    )
    rows = []
    for item in results:
        tags = ",".join(item["tags"]) if item["tags"] else "-"
        reasons = ", ".join(item["reasons"]).replace("|", "\\|")
        rows.append(
            f"| {item['rank']} | {item['score']:.1f} | `{item['rva']}` | `{item['name']}` | "
            f"{item['size']} | {item['callers']} | {item['callees']} | {tags} | "
            f"{reasons} | `{item['evidence']}` |"
        )
    return header + "\n".join(rows) + ("\n" if rows else "")


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "Query the build-bound SR4 reverse index for top candidate functions. "
            "Ranking is a search heuristic, not proof of semantics."
        )
    )
    parser.add_argument("--index", type=Path, default=DEFAULT_INDEX, help="Path to index.sqlite")
    parser.add_argument("--build-id", default=None, help="Explicit build_id (required if index has >1).")
    parser.add_argument("--text", action="append", default=[], help="Substring match in names/strings.")
    parser.add_argument("--import", dest="imports", action="append", default=[], help="Import DLL/symbol match.")
    parser.add_argument("--xref", action="append", default=[], help="Target RVA referenced by xrefs.")
    parser.add_argument("--callee", action="append", default=[], help="Return callers of this callee RVA.")
    parser.add_argument("--caller", action="append", default=[], help="Return callees of this caller RVA.")
    parser.add_argument("--tag", action="append", default=[], help="Filter/boost by controlled semantic tag.")
    parser.add_argument("--query", default=None, help="Space-separated search terms across names/strings/imports.")
    parser.add_argument("--limit", type=int, default=DEFAULT_LIMIT, help=f"Max results (default {DEFAULT_LIMIT}).")
    fmt = parser.add_mutually_exclusive_group()
    fmt.add_argument("--json", action="store_true", help="Output JSON array.")
    fmt.add_argument("--markdown", action="store_true", help="Output Markdown table.")
    parser.add_argument("--output", type=Path, default=None, help="Write output with metadata header to file.")
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    if args.limit < 1:
        print("Error: --limit must be >= 1", file=sys.stderr)
        return 2
    has_query = any([args.text, args.imports, args.xref, args.callee, args.caller, args.tag, args.query])
    if not has_query:
        print("Error: specify at least one search flag (--text, --import, --xref, --callee, --caller, --tag, --query).", file=sys.stderr)
        return 2

    conn = open_readonly(args.index)
    try:
        build_id = resolve_build_id(conn, args.build_id)
        results = run_query(
            conn=conn,
            build_id=build_id,
            texts=args.text,
            imports=args.imports,
            xrefs=[parse_rva(x) for x in args.xref],
            callees=[parse_rva(x) for x in args.callee],
            callers=[parse_rva(x) for x in args.caller],
            tags=args.tag,
            free_query=args.query,
            limit=args.limit,
        )
    except (ValueError, RuntimeError, FileNotFoundError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    finally:
        conn.close()

    if args.json:
        body = json.dumps(results, indent=2, ensure_ascii=False) + "\n"
    elif args.markdown:
        body = render_markdown(results)
    else:
        body = render_plain(results)

    if args.output is not None:
        index_hash = sha256_file(args.index)
        ts = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        query_desc = " ".join(sys.argv[1:])
        if args.json:
            payload = {
                "query": query_desc,
                "build_id": build_id,
                "index_sha256": index_hash,
                "generated_at_utc": ts,
                "results": results,
            }
            content = json.dumps(payload, indent=2, ensure_ascii=False) + "\n"
        elif args.markdown:
            content = (
                f"<!-- query: {query_desc} | build_id: {build_id} | "
                f"index_sha256: {index_hash} | generated_at_utc: {ts} -->\n\n"
                + body
            )
        else:
            content = (
                f"# query: {query_desc}\n"
                f"# build_id: {build_id}\n"
                f"# index_sha256: {index_hash}\n"
                f"# generated_at_utc: {ts}\n\n"
                + body
            )
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(content, encoding="utf-8")
    else:
        sys.stdout.write(body)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

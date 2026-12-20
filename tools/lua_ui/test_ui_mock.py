#!/usr/bin/env python3
"""Run the mock scenarios for the runtime-patched Lua UI scripts.

Uses lupa's Lua 5.1 runtime (tools/lua_ui/mock_env.lua + test_ui_mock.lua).
Every scenario runs in a fresh Lua state with the patched scripts produced by
patch_lua.patch_all() from the extracted originals.

Usage:
  set PYTHONPATH=D:\\sr4-re\\work\\pylua
  python tools/lua_ui/test_ui_mock.py [test_name ...]
"""
from __future__ import annotations

import sys
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))

import patch_lua  # noqa: E402


def get_lua51():
    try:
        from lupa import lua51  # type: ignore
        return lua51
    except Exception as exc:  # pragma: no cover
        raise SystemExit(
            "lupa Lua 5.1 runtime not available; set PYTHONPATH to the folder "
            f"containing lupa (error: {exc})"
        )


def check_generated(patched: dict[str, str]) -> None:
    c_src, c_hdr = patch_lua.generate_c(patched)
    out_c = ROOT / "src" / "sr4_ui_lua_data.c"
    out_h = ROOT / "src" / "sr4_ui_lua_data.h"
    for path, expected in ((out_c, c_src), (out_h, c_hdr)):
        if not path.is_file():
            raise SystemExit(f"{path} is missing; run tools/lua_ui/patch_lua.py")
        actual = path.read_text(encoding="utf-8")
        if actual != expected:
            raise SystemExit(
                f"{path} is stale relative to patch_lua.py; run tools/lua_ui/patch_lua.py"
            )


def make_lua(lua51, srcs: dict[str, str], env_src: str, test_src: str):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(env_src)
    set_src = lua.eval("function(env, s) env.src = s end")
    set_src(lua.globals().ENV, lua.table_from(srcs))
    lua.execute(test_src)
    return lua


def main() -> int:
    lua51 = get_lua51()
    originals = patch_lua.load_originals(patch_lua.DEFAULT_ORIGINALS)
    patched = patch_lua.patch_all(originals)
    check_generated(patched)

    env_src = (HERE / "mock_env.lua").read_text(encoding="utf-8")
    test_src = (HERE / "test_ui_mock.lua").read_text(encoding="utf-8")

    traceback_on = "--traceback" in sys.argv[1:]
    requested = [a for a in sys.argv[1:] if not a.startswith("--")]
    # Discover test names from a probe runtime.
    probe = make_lua(lua51, patched, env_src, test_src)
    all_names = sorted(probe.globals().TESTS.keys())
    names = requested or all_names
    if not names:
        print("no tests found")
        return 1

    total_checks = 0
    failed = 0
    for name in names:
        lua = make_lua(lua51, patched, env_src, test_src)
        tests = lua.globals().TESTS
        if name not in tests:
            print(f"UNKNOWN TEST {name}")
            failed += 1
            continue
        try:
            tests[name]()
            checks = lua.eval("function() return ENV.assets.asserts end")()
            total_checks += int(checks)
            print(f"OK   {name:28s} ({int(checks)} checks)")
        except Exception as exc:  # noqa: BLE001
            failed += 1
            print(f"FAIL {name}: {exc}")
            tb = traceback.format_exc()
            if traceback_on:
                print(tb)

    print(f"\n{'ALL OK' if failed == 0 else 'FAILURES'}: {len(names) - failed}/{len(names)} scenarios, {total_checks} checks")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())

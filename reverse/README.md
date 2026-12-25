# Reverse index and notes

This directory is the compact navigation layer for reverse-engineering work.

It is not a mirror of the full disassembly dataset.

## Contract

- Search `index.sqlite` through `query.py` before opening raw disassembly.
- Keep only compact symbols, strings, imports, calls, xrefs, globals, vtables,
  patch sites and evidence locators in the index.
- Bind every binary-dependent result to the build in `index.manifest.json`.
- Put short human findings in `notes/`.
- Keep raw chunks, full databases, large logs and screenshots outside this tree;
  reference them through stable locators and archive manifests.

## Expected files

| File | Purpose | State |
| --- | --- | --- |
| `index.sqlite` | generated, queryable compact index (gitignored, ~40 MB) | rebuildable via `tools\build_reverse_index.py` |
| `index.schema.md` | stable schema contract | present |
| `index.manifest.json` | input/build provenance | present |
| `query.py` | top-candidate search CLI | present |
| `notes/_template.md` | short research-card template | present |

## Initial input datasets

The importer will read, without modifying them:

```text
D:\sr4-re\work\full_disasm\functions.tsv
D:\sr4-re\work\full_disasm\calls.tsv
D:\sr4-re\work\full_disasm\refs.tsv
D:\sr4-re\work\full_disasm\imports.tsv
D:\sr4-re\work\full_disasm\strings.tsv
```

The importer must reject or clearly warn when source metadata cannot be bound to
the supported `sr_hv.exe` build.

## Updating the index

Build the index from canonical raw TSV inputs:

```powershell
python tools\build_reverse_index.py --source-commit (git rev-parse HEAD)
```

Find the highest-ranked functions before opening raw dumps:

```powershell
python reverse\query.py --text focus
python reverse\query.py --import SetWindowPos
python reverse\query.py --xref 0x1400000
python reverse\query.py --callee 0xA0EA70 --limit 20
```

Note: PE IAT queries only match static imports (for example `USER32.dll!SetWindowPos`);
COM vtable calls such as `IDXGISwapChain::SetFullscreenState` are not IAT rows.

Use `--json` for automation and `--markdown` for a compact report table.

The importer is deterministic for identical inputs and tool version, apart from
the manifest generation timestamp.

It emits input hashes and canonical source commit into the manifest.

Do not edit `index.sqlite` by hand.

Do not commit a new index without its updated manifest and importer tests.

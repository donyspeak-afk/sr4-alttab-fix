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
| `index.sqlite` | generated, queryable compact index | not built yet |
| `index.schema.md` | stable schema contract | present |
| `index.manifest.json` | input/build provenance | present |
| `query.py` | top-candidate search CLI | planned in `re/index-foundation` |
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

The future importer must be deterministic for identical inputs.

It must emit input hashes and canonical source commit into the manifest.

Do not edit `index.sqlite` by hand.

Do not commit a new index without its updated manifest and importer tests.

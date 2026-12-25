# Reverse index schema contract

The index is intentionally smaller than a full decompiler database. It exists to
rank and locate candidates for a specific engineering question.

## Build binding

Every address-bearing row must reference `build_id` from `builds`.

No query may silently combine RVA data from different executable builds.

## Required tables

| Table | Required fields | Purpose |
| --- | --- | --- |
| `builds` | `build_id`, `exe_name`, `sha256`, `image_base`, `created_utc` | binary identity |
| `functions` | `function_id`, `build_id`, `rva`, `end_rva`, `size`, `name`, `confidence`, `evidence_id` | function inventory |
| `strings` | `string_id`, `build_id`, `rva`, `encoding`, `text`, `evidence_id` | searchable text |
| `imports` | `import_id`, `build_id`, `dll`, `symbol`, `ordinal`, `iat_rva`, `evidence_id` | import sites |
| `xrefs` | `build_id`, `from_rva`, `to_rva`, `kind`, `confidence`, `evidence_id` | reference edges |
| `calls` | `build_id`, `caller_rva`, `callee_rva`, `kind`, `confidence`, `evidence_id` | call graph edges |
| `globals` | `global_id`, `build_id`, `rva`, `size`, `name`, `access_model`, `evidence_id` | named data |
| `vtables` | `vtable_id`, `build_id`, `rva`, `class_hint`, `slot`, `target_rva`, `evidence_id` | class/slot hypotheses |
| `patch_sites` | `patch_id`, `build_id`, `name`, `signature`, `expected_bytes`, `replacement_bytes`, `source_path`, `evidence_id` | source patch traceability |
| `evidence` | `evidence_id`, `dataset`, `relative_path`, `locator`, `content_sha256`, `note` | raw-data locator |
| `tags` | `tag_id`, `name` | controlled vocabulary |
| `function_tags` | `build_id`, `function_rva`, `tag_id`, `confidence` | searchable semantic labels |

## Controlled tags

Use only established tags unless a reviewed need appears:

```text
display focus dxgi render present window input hotplug
steam eos online lobby p2p social callback
lua ui config loc subtitle caption font unicode
boot loading stability telemetry
```

## Confidence values

```text
confirmed-static
confirmed-runtime
hypothesis
partial
rejected
```

## Index exclusions

Do not place these in the database:

- raw assembly bodies;
- screenshots or image pixels;
- full runtime logs;
- account identifiers or tokens;
- copied game executables;
- unredacted crash dumps.

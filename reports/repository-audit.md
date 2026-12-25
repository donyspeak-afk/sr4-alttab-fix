# Repository audit

## Статус

active

## Рішення

Canonical code tree для всіх нових змін — `D:\sr4-re\work\sr4-alttab-fix-v110`.

Це рішення зафіксовано 2026-12-25 після read-only аудиту двох локальних Git
checkouts. Актуальний код є прямим нащадком release 1.3.0 і містить r133–r137
напрацювання, яких немає в historical release checkout.

## Canonical baseline

| Поле | Значення |
| --- | --- |
| Path | `D:\sr4-re\work\sr4-alttab-fix-v110` |
| HEAD | `265d917d46abbc508afcebd9d6fbb3730667827a` |
| Branch at audit | `feat/v1.1.0-online` |
| Subject | `r137 BUG-2: skip Unicode Present hook when Steam overlay owns Present` |
| Commit time | `2026-12-25T14:02:56+02:00` |
| Remote | `origin` → `https://github.com/donyspeak-afk/sr4-alttab-fix.git` |
| Git integrity | `git fsck --no-reflogs` exited successfully |

The branch name is historical and does not limit the code to online work.

## Trees

| Path | HEAD | Branch | Git state during audit | Role | Decision |
| --- | --- | --- | --- | --- | --- |
| `D:\sr4-re\work\sr4-alttab-fix-v110` | `265d917` | `feat/v1.1.0-online` | only the new reorganization prompt was untracked | active r137 development tree | canonical |
| `D:\sr4-alttab-fix` | `4d96a15` | `main` | clean | published 1.3.0 checkout | historical release; preserve |

`4d96a15` is an ancestor of canonical HEAD.

## Safety refs

| Ref | Object | Purpose |
| --- | --- | --- |
| `archive/pre-reorganization-20261225` | annotated tag object `6f9e20813e0ceef35c61d7289d3edd8f7ba2ce69`, targets `265d917` | immutable local pre-reorganization marker |
| `backup/pre-reorganization-20261225` | `265d917d46abbc508afcebd9d6fbb3730667827a` | local branch recovery point |

These refs are local only. They have not been pushed.

## Direct reverse datasets

The initial index will consume, read-only, these existing datasets:

| Path | Role | Bytes |
| --- | --- | ---: |
| `D:\sr4-re\work\full_disasm\functions.tsv` | function inventory | 5,407,812 |
| `D:\sr4-re\work\full_disasm\calls.tsv` | direct-call graph | 3,492,165 |
| `D:\sr4-re\work\full_disasm\refs.tsv` | references/xrefs | 2,559,048 |
| `D:\sr4-re\work\full_disasm\imports.tsv` | PE imports | 31,994 |
| `D:\sr4-re\work\full_disasm\strings.tsv` | string inventory | 1,238,688 |
| `D:\sr4-re\work\full_disasm\sr4_full.db` | existing research database | 18,210,816 |

The index importer must validate that these inputs correspond to the supported
game build before treating addresses as canonical.

## Supported game build

| Field | Value |
| --- | --- |
| Executable | `sr_hv.exe` |
| Store build | Steam buildid `10919019` |
| File version | `1.0.7.1` |
| SHA-256 | `3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b` |
| Image base | `0x140000000` |

## Constraints and remaining decisions

- Do not rename or merge the historical `feat/v1.1.0-online` branch into
  `main` without explicit user approval and remote-state review.
- Do not delete or move either checkout in this phase.
- Do not import raw full-disassembly chunks, game binaries, screenshots, caches
  or runtime logs into Git.
- The next branch is `chore/repository-foundation`; its scope is documentation,
  manifests and ignore-policy review only.
- A separate `re/index-foundation` branch will build the queryable reverse index.

## Evidence

- Read-only Git audit executed 2026-12-25.
- `git fsck --no-reflogs` completed successfully for both Git trees.
- `git merge-base --is-ancestor 4d96a15 HEAD` succeeded in canonical tree.
- Build contract is recorded in `SUPPORTED_BUILD.txt` at canonical HEAD.

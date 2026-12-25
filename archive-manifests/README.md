# Archive manifests

This directory records bulky, historical or local-only material that must remain
traceable without being copied into the canonical Git tree.

## Rules

- A manifest is required before moving anything to quarantine.
- Record original path, archive path, SHA-256, bytes, category, reason and
  replacement/reference.
- Quarantine is reversible; deletion requires a separate user approval.
- Never store private credentials, account tokens or unredacted personal logs.
- Do not archive raw data merely because it is old; first determine whether a
  reverse note, report or test still depends on it.

Use `_template.json` as the starting point for each archive operation.

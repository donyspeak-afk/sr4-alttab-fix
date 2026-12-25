# Patch packets

Each nontrivial behavioral fix receives `patches/<topic>/`.

A packet connects symptom, reverse evidence, design, test plan, result and
rollback. It does not duplicate implementation source from `src/`.

## Start a packet

Create a lowercase kebab-case directory such as:

```text
patches/hotplug-table-main-thread-race/
patches/steam-overlay-present-ownership/
patches/coop-settings-apply-flow/
```

At the start create `README.md`, `hypothesis.md` and `test-plan.md`.

Do not create an implementation branch until the packet contains a bounded
symptom, affected build, evidence path and rollback idea.

## Completion requirement

Before merging a fix, add `results.md` or an equivalent final section with:

- source commit;
- exact game build;
- tests run and actual results;
- live-test status;
- residual risks;
- rollback path.

# Persistent retention

Doty inspects and reclaims configured build outputs, package/compiler caches and
retired models. Legacy databases and campaign copies go to quarantine instead.

| Target | Variant | Selection |
| --- | --- | --- |
| `cargo-builds` | `disk-report` | Configured Cargo target footprint |
| `cargo-builds` | `prune-incremental` | Stale incremental crate directories, native or cross |
| `cargo-builds` | `prune-targets` | Whole stale, proven Cargo targets |
| `package-caches` | `disk-report` | Configured cache footprint |
| `package-caches` | `prune-stale` | Stale entries at the configured depth |
| `model-directories` | `disk-report` | Footprint and retirement/pin decisions |
| `model-directories` | `prune-retired` | Explicit retired paths, minus pins |
| `retained-state` | `disk-report` | Legacy/campaign footprint and eligibility |
| `retained-state` | `quarantine-approved` | Exact approved paths; restore or purge later |

Reports never mutate. Other variants are Confirm-tier: they require `--apply` and
`--force`, and scheduled `run --apply` skips them. See
[execution modes](execution-modes.md) for `--mode system` and user scope.

## Configuration

Doty rejects unknown settings.

| Setting | Default | Meaning |
| --- | --- | --- |
| `roots` | `[]` | Removal boundaries: absolute, existing, real, nonoverlapping directories |
| `paths` | `[]` | Absolute, nonoverlapping paths strictly below roots |
| `minAgeDays` | `30` | Minimum age of the newest timestamp anywhere in the candidate tree |
| `maxEntries` | `1000000` | Report-wide discovery/metadata budget, counting directory entries |
| `maxDepth` | `64` | Candidate scan depth limit |
| `entryDepth` | `1` | Cache candidate depth below each path (1–4) |
| `maxBytes` | unset | `prune-targets` only: aggregate byte budget across configured `paths` |
| `pinnedPaths` | `[]` | Protected paths and overlaps |
| `retiredPaths` | `[]` | Exact model paths eligible for retirement |
| `approvedPaths` | `[]` | Exact legacy/campaign paths approved for quarantine |

Empty selections do nothing. Doty reports and skips missing paths. Use same-filesystem
roots and candidates. Doty excludes `tmp`, `.tmp`, `.git`, `.doty-protect` and
`.doty-quarantine` subtrees and never follows symlinks. For `cargo-builds`, only
a proven tree's top-level `tmp` is exempt (Cargo's `CARGO_TARGET_TMPDIR`, removed
by `cargo clean`). Exclusions, symlinks, special files, mount boundaries, unknown
age, unreadable content or incomplete scans block removal. Complete siblings
may qualify.

Cargo targets need a valid `CACHEDIR.TAG` or real `debug/.fingerprint` or
`release/.fingerprint` directory. Incremental pruning preserves `deps`,
fingerprints and other outputs. Keep build roots outside repositories:
repository protection covers incremental children too.

With `maxBytes`, each `cargo-builds` path is a build-dir root; outputs at
`entryDepth` need individual proof, but roots don't. Cargo's
`build.build-dir = "<path>/{workspace-path-hash}"` creates `<path>/<2 hex>/<hash>`;
use `entryDepth = 2`. After `minAgeDays` selection, if proven outputs' allocated
bytes across all `paths` exceed `maxBytes`, Doty selects younger outputs until the
budget fits, oldest first by newest descendant timestamp. Incomplete, pinned and
process-referenced entries never qualify and can leave the budget exceeded.
Without `maxBytes`, selection is age-based. Example:
`{roots = ["/data/scratch"]; paths = ["/data/scratch/cargo-build"]; entryDepth = 2; minAgeDays = 7; maxBytes = 375809638400;}`

Use regenerable caches, not arbitrary package indexes or application data.
References protect whole cache paths: an open SQLite database protects its
journals. To retain a current compiler cache, pin it.

Live `/proc` cwd, open-file and map references from the data owner's processes
protect candidates; root also checks its own processes. Unobservable use blocks
removal, with bounded diagnostics naming processes. Run inspections/mutations
with sufficient visibility (usually root on desktops with non-dumpable processes).
Limits: one million references per owner, 16 MiB of maps per process.
Incremental checks cover the whole Cargo target, including its open build lock.
Keep producers idle: checks are snapshots, not shared locks.

```nix
services.doty.targets.cargo-builds = {
  enable = true;
  variants = [{
    variant = "prune-incremental";
    settings = {
      roots = ["/srv/builds"];
      paths = ["/srv/builds/example/cargo"];
      minAgeDays = 7;
    };
  }];
};
```

```sh
doty --mode system status --target cargo-builds --variant prune-incremental --json
doty --mode system run --target cargo-builds --variant prune-incremental
doty --mode system run --target cargo-builds --variant prune-incremental --apply --force
```

## Retirement and recovery

Verify current preservation and cutover evidence before setting `approvedPaths`.
The exact allowlist records operator approval; Doty does not infer cutover from
age or parse application receipts.

`quarantine-approved --apply --force` journals a crash-recoverable plan, renames
entries into same-filesystem quarantine and prints its ID. Space remains allocated
until purge:

```sh
doty --mode system restore PLAN_ID
doty --mode system purge PLAN_ID
doty --mode system purge PLAN_ID --apply
```

Regenerable caches, Cargo outputs and retired models use the same contained,
journaled executor but purge in the authorized invocation. Doty rechecks descendant
metadata before rename and before purge. Changes or disappearance detected by
the retention recheck skip the candidate and discard any unapplied journal
without failing the run; later quarantine errors still propagate.
A failed post-quarantine recheck fails the run and preserves quarantine and its
recovery journal. `--force` never bypasses rechecks.

## Accounting

Report notes list logical footprint, allocated blocks (hardlinks deduplicated
per candidate) and eligible paths. Reflinks, cross-tree hardlinks, sparse
allocation and compression make footprints nonadditive. Mutating inspections
leave `size_bytes` unknown; quarantine projects zero immediate relief.
[Reclaim](reclaim.md) schedules eligible paths via `would_remove`.

After purge, `freed_bytes` counts positive available-space gains once per device,
including concurrent activity. Quarantine always reports zero.

Gate downstream use on `lib.persistentRetention = true` while older revisions
remain pinned.

## Managed downloads

`managed-models/inventory` finds `ready.json` and `.ready-*.json` under `roots`
and reconciles schema-1 Canix/Infernix download receipts with `models`
(`id`, `path`, `repo`, `rev`, `lifecycle`, optional `files`, `retiredAt`,
`retainUntil`, `lockPath`) and `pinnedPaths`. Active consumers and retained
comparison models protect shared weights and projectors. Unknown receipts stay
orphaned; staging/unverified snapshots stay partial. Missing/inaccessible roots
and entries show blockers; independent siblings continue.

`managed-models/prune-retired` removes only whole snapshots with `--apply --force`,
a configured `lockPath`, a verified receipt, elapsed RFC3339 retirement/retention
dates, descendant age and process inspection. Shared-directory GGUF files stay
report-only. An exclusive persistent-inode lock spans fresh inventory, quarantine
and purge. Apply compares two inventories taken under lock in the same
invocation; it does not consume or verify a previous preview. Infernix publishers
lock exclusively; serving children lock shared across exec.
Never unlink lock anchors (by producer convention `<modelDir>.doty-lock`, or
`<modelsDir>.doty-lock` for GGUF; Doty requires an explicit `lockPath` rather
than falling back to a default name).

Gate on `lib.managedModels` and the producer's `lib.modelLocks` API.
Receipt discovery alone never authorizes removal.

## Coverage and service storage

`services.doty.inspectionRequirements` adds required `{name, variant, path}`
coverage to the target document. `doctor --expected-config candidate.json`
compares activated targets/settings to the evaluated candidate and fails on
missing providers, uncovered paths or stale config. Failed status rows show
unknown size and a structured error. Service reports show completeness, bounded
byte lower bounds and per-path issues, never zeroes for missing or unreadable paths.

`nix-builds/abandoned-report` finds `nix-<PID>-<suffix>` under explicit roots
and reports PID existence, process references and bounded footprint. PID
absence never authorizes deletion. `service-storage/disk-report` lists configured
live stores and their `retentionOwner`/`retentionPolicy`. Attic, Kvrocks and
PostgreSQL own their garbage collection, compaction and backup-chain retention;
Doty never unlinks their live storage. Capability checks: `lib.persistentStorage`
for these providers, `lib.inspectionCoverage` for coverage.

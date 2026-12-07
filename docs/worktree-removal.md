# Finalized worktree removal

Run `doty worktree remove` outside the checkout. It verifies the closeout
manifest, then uses `git worktree remove` on the registered linked checkout.
See [execution modes](execution-modes.md) for caller-owned roots (`--user-root`).

```sh
doty worktree remove --closeout /absolute/evidence/removal-readiness.json
doty worktree remove --closeout /absolute/evidence/removal-readiness.json --apply
```

The default is read-only preview. Both modes check the registered owning
repository, candidate HEAD/tree, retained branch, tracked and untracked changes,
Git operation/registration locks, `.doty-protect` markers, mounts and special
files. Ignored caches can go, but protection markers and nested Git repositories
(including bare repositories) block removal even in ignored directories. Doty
inspects symlinks without following them.

Process checks require Linux. Doty inspects arguments, cwd, executables, file
descriptors and mappings for checkout references; any match blocks removal. Doty
scans the caller's processes (all visible users as root). `limited_process_inspection` lists PIDs of
non-dumpable services that hide references even from their owner. Unprivileged
scans miss other users and `/proc`-hidden references. Scans are snapshots, not
locks against new workers.

Apply rechecks the manifest, checkout and artifacts after any linkage, runs Git
without force, then verifies directory/registration removal and branch retention.
The owning checkout's source/index and external evidence stay intact. Errors
exit nonzero. Successful `--json` reports (preview or apply) include `removed`,
verified artifact count, closeout SHA-256 and optional linkage.

## Closeout manifest

Required `removal-readiness.json` fields:

| Field | Meaning |
| --- | --- |
| `readyForRemoval` | Must be `true`; live checks still run |
| `worktree` | Absolute canonical path to the linked checkout |
| `owningRepository` | Absolute canonical path to its main owning checkout |
| `candidate` | Exact commit object ID |
| `candidateTree` | Exact tree object ID |
| `branch` | Retained local branch name, without `refs/heads/` |
| `handoff` | Absolute path to a handoff included in `artifacts` |
| `artifacts` | Relative filenames mapped to `{ "sha256": "…", "bytes": N }` |

Artifacts must be regular files under the manifest directory, outside the
worktree, with matching size and SHA-256. Doty rejects symlink components and
`..`. `artifacts` must include `source.bundle`, a verified standalone Git bundle
with no history prerequisites and the exact candidate branch ref. Closeout limit:
four MiB. Extra fields (pending CI/review, production obligations) stay in the
original evidence.

Update the handoff before hashing it. Removal readiness doesn't establish PR
qualification or completion.

## Optional Chaosbox preservation link

Use an **existing recorded allocation** in the configured scratch scope:

```sh
doty worktree remove --closeout /absolute/evidence/removal-readiness.json \
  --chaosbox-allocation /data/scratch/tmp/opencode/recorded-allocation
```

Use global `--chaosbox-work`, `--chaosbox-scope`, `--chaosbox-host`, `--chaosbox-root`,
`--chaosbox-bin` or `CHAOSBOX_SCRATCH_*` equivalents. Custody stays outside the
checkout. The facade needs `scratch query` and `scratch link`.

Preview checks allocation identity and reports the planned link without writing.
Apply reuses an identical `preservation` link found in the initial query;
otherwise it writes the link (with SHA-256, candidate, branch and handoff in
its description) and verifies it by reading it back.
A missing/replaced allocation, failed write or mismatched readback blocks removal.

The Chaosbox assertion neither releases the allocation nor satisfies pending
obligations. Later check or Git failures leave it recorded and report an error.

The Nix package's runtime wrapper provides Git and `sha256sum`.

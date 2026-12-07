# User and system housekeeping

<a id="migration-for-administrators"></a>

Doty defaults to **user mode**, even with `--config`. Default policy:
`$XDG_CONFIG_HOME/doty/targets.json` (normally `~/.config/doty/targets.json`).
Use `--mode system` for `doctor`, [`reclaim`](reclaim.md), or other commands
when consuming `/etc/doty/targets.json`. Caller-local scratch commands remain
in user mode. Older documents without `mode` require system mode; mode
mismatches fail without fallback.

```sh
doty status
doty run --apply
doty --mode system status
doty --mode system run --apply
```

Keep user policy in Home Manager and system policy in NixOS. The NixOS service
runs in system mode as root. Interactive system mode grants no privileges and
leaves provider privilege rules unchanged.

## User boundary

User mode admits `package-caches` ([guarded retention](persistent-retention.md)),
`uv-cache/clean`, and `freedesktop-trash/empty`. Other providers are system-only;
the separate read-only [`doty nix-store`](nix-provenance.md) command bypasses
provider admission. `list` shows providers for the selected mode. Confirm/Risky
variants require `--apply --force`; ReportOnly never mutates, even with `--force`.

Home and XDG roots need caller ownership and real, non-shared-writable ancestors.
Paths must be absolute and normalized. A bounded scan checks ownership, writable
modes, hard links, special files and mounted descendants before recursive
inspection or mutation. Doty never follows symlink leaves; trash may unlink
them. Foreign, inaccessible or over-budget trees fail closed. These rules operate
within Unix permissions, not as a sandbox against processes with the same UID.

To admit an external caller-owned directory:

```sh
doty --user-root /data/dejana/projects worktree remove --closeout /data/dejana/projects/evidence/removal-readiness.json
```

`--user-root` cannot admit another user's directory. Doty checks ownership before
admitting `CHAOSBOX_SCRATCH_ROOT` and uses existing Chaosbox settings for custody.
`rm`, `restore`, `purge` and [worktree removal](worktree-removal.md) check caller
containment and ownership, including plan destinations and Git's common directory.
`rm` state defaults to `$XDG_STATE_HOME/doty`.

UV inspection and `uv cache clean --cache-dir ...` use the same cache: in user
mode it defaults to `$XDG_CACHE_HOME/uv` regardless of shared `UV_CACHE_DIR`.
Shared caches remain system policy. Trash defaults to `$XDG_DATA_HOME/Trash`;
add caller-owned volume trash paths through `settings.paths`.

## Root approval from an unprivileged session

`--rops` requires a non-root caller and `--mode system`. It queues these
mutations for approval through `canix host rops` instead of running them:

```sh
doty --mode system run --apply --rops
doty --mode system reclaim --apply --rops --mount /data
doty --mode system rm --apply --rops -- /data/scratch/tmp/opencode/stale
```

Doty queues one step: the running `doty` binary's absolute path and original
arguments minus `--rops`. It makes relative `--config`, `--root`, `--mount`,
`--chaosbox-work`, `--chaosbox-root`, `--chaosbox-bin` and `rm` path arguments
absolute first. The step uses the operator's root environment, not the caller's
environment or working directory.

Text output gives the transaction id and approval command; `--json` prints
`{"rops": {"id": ..., "host": ...}}`.

```sh
$ doty --mode system run --apply --rops
Queued 20261114T180000-a1b2c3 for atlas. Approve with `canix host rops atlas`; follow with `canix host rops watch 20261114T180000-a1b2c3`.
```

Doty rejects `purge --apply` and `rm --apply --plan <id>` because the root
session doesn't read plans from the caller's XDG state directory. Queue
`rm --apply` with explicit paths so root creates and applies its own plan.

## Home Manager

Import `doty.homeManagerModules.default` (also exported as `homeModules.default`):

```nix
programs.doty = {
  enable = true;
  targets = {
    uv-cache = {
      enable = true;
      variants = [{variant = "clean";}];
    };
    freedesktop-trash = {
      enable = true;
      variants = [{variant = "empty";}];
    };
  };
};
```

The module installs Doty and generates user policy. `programs.doty.timer.enable`
defaults to false. Its service selects user mode, passes the generated config
and XDG directories, and applies Safe-tier targets only. Confirm-tier trash and
retention need manual approval.

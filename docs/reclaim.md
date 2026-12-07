# Goal-driven reclaim

`doty reclaim` plans cleanup from installed policy; `--apply` executes it.
Only configured targets affecting selected backing filesystems qualify, subject to
tier gates, [retained pins](persistent-retention.md) and scratch custody checks.
Mount aliases and Btrfs subvolumes sharing storage get one goal. Invalid mount
paths fail rather than returning an empty plan.

```sh
doty --mode system reclaim --mount /nix --min-free-bytes 107374182400
doty --mode system reclaim --mount /nix --min-free-bytes 107374182400 --apply \
  --timeout-seconds 1200 --gc-max-bytes 34359738368 --gc-pass-bytes 4294967296
```

Canix forwards these options via `canix host maintenance reclaim atlas`.
See [execution modes](execution-modes.md) for system scope and `--rops` approval.
Choose one explicit goal (bytes or percentage) to override the default 85%
usage threshold. `--all` reports healthy filesystems too; apply skips actions
where the goal is already met. Within a tier, known yields sort first.

## Measurements and results

Doty samples `statvfs` just before acting, after each action and at completion.
The exact available-byte counter must reach the goal. Text shows exact bytes,
rounded sizes and the shortfall.

- **Adapter-reported yield:** backend measurement or `unknown`; Nix counts
  logical bytes deleted.
- **Net available-space change:** signed filesystem delta, not just Doty's work.
  Concurrent writes can make it negative. Compression, shared extents and hard
  links can also make it differ from Nix's count.
- **Threshold health:** final counters against the separate usage threshold.
- **Estimates:** totals sum known yields and count those shown as `unknown`.

Apply prints the final report, then exits nonzero for failed actions, missing
measurements, interruption or any unmet selected goal. Dry runs succeed even
when estimates fall short. Empty plans honor the requested JSON format.

## Nix retention and budgets

Optional `nix-store-gc/nh-clean` target (`settings` shown at their defaults):

```nix
services.doty.targets.nix-store-gc = {
  enable = true;
  variant = "nh-clean";
  settings = { scope = "all"; keep = 3; keepSince = "14d"; };
};
```

`scope` accepts `all` (default) or `user`. For `all`, non-root callers validate sudo
before pruning: terminals can prompt; noninteractive callers need existing
credentials or passwordless sudo. Later privileged commands use `sudo -n`.

Doty prunes profiles once with `nh clean --no-gc --no-gcroots --no-direnv`,
then runs bounded `nix-store --gc --max-freed` passes, measuring physical
availability after each. It stops when:

1. The free-space goal is reached.
2. GC completes below its requested byte limit (no further unreachable paths).
3. The shared budget for reported logical bytes or the runtime budget is exhausted.
4. A command fails or Nix's byte summary is unavailable (a missing byte summary stops only the current Nix action, reports unknown yield without debiting the shared budget, and allows later targets to run).

Defaults: 20 minutes, 32 GiB shared budget for reported logical GC bytes across
selected Nix targets, and 4 GiB requested per pass. Nix's
[`--max-freed`](https://nix.dev/manual/nix/2.34/command-ref/nix-store/gc)
stops after *at least* the requested logical bytes unless it runs out of garbage.
The last deletion may exceed the pass or total budget. Logical bytes don't
guarantee equivalent physical recovery.
A completed zero-byte pass succeeds even if the free-space goal remains unmet.

`nix-collect-garbage` runs bounded GC without pruning generations in reclaim;
standalone `doty run` still deletes generations. Store optimisation has
unmeasured yield. [Nix provenance inspection](nix-provenance.md) doesn't authorize GC.

## Progress, interruption and JSON

Subprocess progress goes to stderr, leaving JSON stdout machine-readable. Capture
is capped at 32 KiB per subprocess stream and 64 KiB per Nix action across successful
commands; error notes include failure tails. Adapters that require complete
stdout reject truncation, whereas Nix GC looks for its byte summary in retained
stdout or stderr tails.

Subprocess-based cleanup actions share one execution deadline (including store
optimisation); planning is outside it. Doty checks it
between filesystem-local actions; in-process work finishes its current action.
SIGINT/SIGTERM or timeout cancels the subprocess group, giving it up to three
seconds before killing remaining children. Doty samples final availability and
exits nonzero, reporting partial cleanup.

In **schema version 3**, target `estimated_freed_bytes` is an optional integer
(`null` means unknown). Handle optional `actual_freed_bytes`, `goal_met` and
`final_available_bytes` too. New fields include `required_available_bytes`,
signed `net_available_change_bytes`, `measurement_error`, bounded `command_log`,
aggregate `unknown_estimates` and runtime `errors`. Legacy `target_free_bytes`
still means the initial additional-space goal.

Activate only a qualified Doty revision. Gate updated Nix target policy on
`lib.goalDrivenReclaimVersion = 1`.

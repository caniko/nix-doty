# Nix store provenance inspection

`doty nix-store` prints a versioned JSON cleanup packet: reasons, execution
outcomes, current filesystem presence and retention obligations for Chaosbox-added
Nix objects. This read-only command is outside
[user-mode provider admission](execution-modes.md#user-boundary).

Set `DOTY_NIX_CHAOSBOX_BIN` to the operator-owned facade's absolute path,
`DOTY_NIX_SCOPE` to `private:OWNER`, and `DOTY_NIX_HOST` to the expected host.
`DOTY_NIX_STORE` defaults to `daemon`. Match the facade's journal, host, store
and scope.

```nu
doty nix-store
doty nix-store --path /nix/store/HASH-candidate
doty nix-store --offset 20
```

Only `chaosbox nix query` runs: 20 records per page, `--offset` up to
`1_000_000`, five seconds per process, four MiB per response. It validates schema
version and every namespace dimension, rejecting unknown retention/root-release
contracts. Missing state or malformed/incompatible packets are errors, never an
empty inventory or collection authority.

Contract v1 additions are unrooted. Identical content can serve multiple needs;
the private durable ledger keeps reasons after collection. `filesystem_presence`
proves neither registered validity nor GC liveness: `gc_eligibility: unknown`,
`cleanup_authorized: false`. Queries don't delete paths, release roots or run GC.
See [reclaim](reclaim.md) for GC. Held-root release needs a separately qualified,
generation-checked Chaosbox transaction.

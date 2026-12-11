# Valley of Gnoland Onyx Node Doctor

Node Doctor is a read-only health and configuration-drift inspector for a Gno.land Onyx node managed by Valley of Gnoland.

It does not edit configuration, restart services, change firewall rules, replace binaries, or touch operator/consensus keys.

## Run

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/hubofvalley/Valley-of-Gnoland-Testnet/main/resources/valleyofGnoland.sh) doctor
```

JSON output:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/hubofvalley/Valley-of-Gnoland-Testnet/main/resources/valleyofGnoland.sh) doctor --json
```

Treat warnings as non-zero as well:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/hubofvalley/Valley-of-Gnoland-Testnet/main/resources/valleyofGnoland.sh) doctor --strict
```

## Onyx checks

The doctor checks:

- per-user `gnoland` and `gnokey` executables;
- source checkout commit `5cdbc25fcde0b7569911a4e308ae5d2f6e96c399`;
- Onyx genesis SHA-256 `4b006fd7ccdec052865accc84dd29b2b76f8b57b2560789a15eedaa88f0e26c5`;
- official Onyx persistent peers;
- `application.prune_strategy = syncable`;
- `consensus.timeout_commit = 3s`;
- `consensus.peer_gossip_sleep_duration = 10ms`;
- `p2p.flush_throttle_timeout = 10ms`;
- PEX enabled;
- systemd starts `onyx-1`;
- systemd ownership and explicit `--data-dir` match `GNOLAND_TESTNET_HOME`;
- required `--skip-genesis-sig-verification` startup flag;
- local RPC reports `onyx-1`;
- public Onyx RPC reachability/network;
- NTP synchronization when available;
- basic free-disk safety signal.

The doctor also reports the age of the latest block timestamp for local and public Onyx RPC responses that report the expected chain ID. It reuses the existing status requests. A timestamp older than 300 seconds, ahead of the host clock, missing, or unparseable produces WARN. The five-minute threshold is a local advisory, not a Gnoland protocol limit or proof of consensus health. A coordinated halt can leave RPC reachable while blocks stop advancing; both endpoints may be stale, and clock skew can affect the result. See [upstream halt behavior](https://github.com/gnolang/gno/blob/v1.8.0-rc.1/gno.land/cmd/gnoland/UPGRADES.md#what-a-halt-actually-looks-like). The check never restarts or modifies a node.

The same bounded status requests distinguish a curl timeout (exit 28), an HTTP error reported by curl's `--fail` option (exit 22), another transfer failure, missing/invalid chain identity, and a wrong chain. Failed transfers are not used for block-age checks, even if they produced a partial response. HTTP error classification does not report the exact HTTP status code. A successful status response is not evidence that application queries or transaction submission work. The [Onyx RPC incident report of December 8–10, 2026](https://github.com/gnolang/gno/issues/6604) illustrates why these distinctions matter; a public RPC warning alone is not proof of a chain halt. No additional probes or automatic retries are performed.

## Exit codes

- `0`: no FAIL results; in normal mode WARN is allowed.
- `1`: one or more FAIL results, or any WARN when `--strict` is used.
- `2`: invalid command-line/runtime-ref input.

The report is diagnostic only. Review any remediation before changing an active validator.

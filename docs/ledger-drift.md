# Offline Onyx release ledger comparison

The node binary pin in VERSIONS.json can be internally consistent and still lag
behind the network's documented release history. This optional diagnostic
compares the Onyx Linux amd64 gnoland pin with the last row of an independently
trusted, current [official Onyx upgrade ledger](https://github.com/gnolang/gno/blob/chain/mainnet/misc/deployments/onyx.gno.land/upgrades.json).

    bash resources/check_ledger_drift.sh VERSIONS.json /path/to/upgrades.json

Requires Bash and jq. No network access, binary execution, installation,
configuration changes or signing are performed by this helper.

- Exit 0 (MATCH): the selected version, source commit and gnoland artifact SHA-256 agree.
- Exit 1 (DRIFT): at least one of those fields differs.
- Exit 2 (UNKNOWN): evidence is invalid, missing or unsupported, including an
  incomplete last row, a different chain/genesis, or a genesis-only ledger.

The helper uses Onyx's binary_release_tag, binary_release_commit, genesis_sha256
and binaries.gnoland_linux_amd64 manifest fields and accepts versioned release
candidates as well as stable tags. It checks selected rolling or coordinated
upgrade activation fields; it does not silently fall back to an earlier row.

This is a comparison of supplied metadata, not full schema or historical replay
validation, a check of ledger freshness/authenticity, artifact attestation,
installed binary identity, GNOROOT, live node readiness or deployment approval.
Obtain the ledger independently from the official source. A rolling release
does not imply a coordinated halt. A MATCH result does not authorize deployment
or replay. Other platforms and gnokey checks are out of scope.

Run the offline regression fixtures with:

    bash tests/ledger_drift_test.sh

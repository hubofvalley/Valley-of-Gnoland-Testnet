#!/bin/bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo 'Usage: bash resources/check_ledger_drift.sh VERSIONS.json upgrades.json' >&2
    echo 'Compare the Onyx Linux amd64 pin to the last ledger entry supplied by the operator.' >&2
    echo 'Read-only, offline. Obtain upgrades.json from the official chain/mainnet Onyx deployment directory.' >&2
    echo 'Checks selected fields only; an incomplete last row is UNKNOWN, never a fallback to an older row.' >&2
    echo 'Use an independently trusted, current ledger. MATCH is not a deployment or replay approval.' >&2
    echo 'Exit: 0 MATCH, 1 DRIFT, 2 UNKNOWN (invalid, incomplete or unavailable evidence).' >&2
    exit 2
fi

if ! command -v jq >/dev/null 2>&1; then
    echo 'UNKNOWN: jq is required' >&2
    exit 2
fi

if ! report=$(jq -n --slurpfile p "$1" --slurpfile l "$2" '
    def need($ok; $why): if $ok then . else error($why) end;
    def hex($n): type == "string" and test("^[0-9a-f]{" + ($n|tostring) + "}$");
    def ver: type == "string" and test("^v[0-9]+\\.[0-9]+\\.[0-9]+(-[0-9A-Za-z.-]+)?$");
    need(($p|length)==1 and ($l|length)==1; "expected one JSON document per input") |
    $p[0] as $pin | $l[0] as $ledger |
    need($pin.chain_id == "onyx-1" and $ledger.chain_id == "onyx-1" and $ledger.schema_version == 1; "unsupported chain or ledger schema") |
    need(($pin.genesis_sha256|hex(64)) and $pin.genesis_sha256 == $ledger.genesis_sha256; "genesis identity mismatch or missing") |
    need(($pin.binary_release_tag|ver) and ($pin.binary_release_commit|hex(40)) and ($pin.binaries.gnoland_linux_amd64|hex(64)); "incomplete or unsupported Onyx pin") |
    need(($ledger.upgrades|type)=="array" and ($ledger.upgrades|length)>0; "missing ledger entries") |
    $ledger.upgrades[-1] as $row |
    need(($row.version|ver) and ($row.commit|hex(40)) and ($row.image.digest|type)=="string" and ($row.image.digest|test("^sha256:[0-9a-f]{64}$")); "last ledger entry is incomplete or unsupported") |
    need((if $row.kind == "rolling" then ($row|has("halt_height") and has("halt_time") and has("halt_min_version") and has("proposal")) and $row.halt_height == null and $row.halt_time == null and $row.halt_min_version == null and $row.proposal == null elif $row.kind == "upgrade" then ($row.halt_height|type)=="number" and ($row.halt_height>0) and ($row.halt_height|floor)==$row.halt_height and ($row.halt_time|type)=="string" and ($row.halt_time|length)>0 and ($row.proposal|type)=="number" and ($row.proposal>=0) and ($row.proposal|floor)==$row.proposal and ($row|has("halt_min_version")) and ($row.halt_min_version == null or ($row.halt_min_version|ver)) else false end); "last ledger entry has missing or unsupported activation evidence") |
    ("https://github.com/gnolang/gno/releases/download/" + $row.version + "/gnoland_linux_amd64?checksum=sha256:") as $prefix |
    $row.binaries["linux/amd64"] as $url |
    need(($url|type)=="string" and ($url|startswith($prefix)) and ($url|ltrimstr($prefix)|hex(64)); "missing or unexpected Linux amd64 artifact reference") |
    ($url|ltrimstr($prefix)) as $digest |
    {chain_id:$ledger.chain_id, ledger_kind:$row.kind,
     pinned:{version:$pin.binary_release_tag,commit:$pin.binary_release_commit,sha256:$pin.binaries.gnoland_linux_amd64},
     ledger:{version:$row.version,commit:$row.commit,sha256:$digest}} |
    . + {status:(if .pinned == .ledger then "MATCH" else "DRIFT" end)}
'); then
    echo 'UNKNOWN: could not compare the supplied manifest and ledger' >&2
    exit 2
fi

printf '%s\n' "$report"
if [ "$(jq -r .status <<< "$report")" = MATCH ]; then
    exit 0
fi
exit 1

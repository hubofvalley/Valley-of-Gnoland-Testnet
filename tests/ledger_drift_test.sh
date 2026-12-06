#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CHECK="$ROOT/resources/check_ledger_drift.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

jq -n '{chain_id:"onyx-1",genesis_sha256:("a"*64),binary_release_tag:"v1.8.1-rc.1",binary_release_commit:("b"*40),binaries:{gnoland_linux_amd64:("c"*64)}}' > "$TMP/pin.json"
jq -n '{schema_version:1,chain_id:"onyx-1",genesis_sha256:("a"*64),upgrades:[{kind:"rolling",version:"v1.8.1-rc.1",commit:("b"*40),halt_height:null,halt_time:null,halt_min_version:null,proposal:null,image:{digest:("sha256:"+ ("d"*64))},binaries:{"linux/amd64":("https://github.com/gnolang/gno/releases/download/v1.8.1-rc.1/gnoland_linux_amd64?checksum=sha256:"+("c"*64))}}]}' > "$TMP/ledger.json"

check() {
    local expected=$1 status=$2 rc=0 output
    output=$(bash "$CHECK" "$TMP/pin.json" "$3" 2>&1) || rc=$?
    if [ "$rc" -ne "$expected" ]; then
        printf 'Expected exit %s, got %s: %s\n' "$expected" "$rc" "$output" >&2
        exit 1
    fi
    if [ "$expected" -eq 2 ]; then
        grep -Fq UNKNOWN <<< "$output"
    else
        [ "$(jq -r .status <<< "$output")" = "$status" ]
    fi
}

check 0 MATCH "$TMP/ledger.json"
jq '.upgrades += [(.upgrades[-1] | .version="v1.8.2-rc.1" | .binaries=null | .image.digest=null)]' "$TMP/ledger.json" > "$TMP/case.json"
check 2 UNKNOWN "$TMP/case.json"
for filter in '.upgrades[-1].commit = ("e"*40)' '.upgrades[-1].binaries["linux/amd64"] |= sub("c{64}$";("f"*64))' '.upgrades[-1] |= (.version="v1.8.2-rc.1" | .binaries["linux/amd64"] |= sub("v1.8.1-rc.1";"v1.8.2-rc.1"))'; do
    jq "$filter" "$TMP/ledger.json" > "$TMP/case.json"
    check 1 DRIFT "$TMP/case.json"
done
for filter in '.chain_id="gnoland-1"' '.schema_version=2' '.genesis_sha256=("f"*64)' '.upgrades=[]' '.upgrades[-1].binaries=null' '.upgrades[-1].image.digest=null' '.upgrades[-1].proposal=0' '.upgrades[-1].binaries["linux/amd64"] |= sub("github.com";"example.org")' '.upgrades[-1] |= del(.halt_height)' '.upgrades[-1].kind="upgrade"'; do
    jq "$filter" "$TMP/ledger.json" > "$TMP/case.json"
    check 2 UNKNOWN "$TMP/case.json"
done
printf 'not JSON\n' > "$TMP/case.json"
check 2 UNKNOWN "$TMP/case.json"
check 2 UNKNOWN "$TMP/missing.json"
cat "$TMP/ledger.json" "$TMP/ledger.json" > "$TMP/case.json"
check 2 UNKNOWN "$TMP/case.json"
jq '.upgrades[-1] |= (.kind="upgrade" | .halt_height=1203400 | .halt_time="2026-11-17T12:53:51Z" | .proposal=39 | .halt_min_version="v1.8.1-rc.1")' "$TMP/ledger.json" > "$TMP/case.json"
check 0 MATCH "$TMP/case.json"
# A stable genesis pin is valid input but drifts against a later Onyx RC.
cp "$TMP/pin.json" "$TMP/original-pin.json"
jq '.binary_release_tag="v1.5.0"' "$TMP/original-pin.json" > "$TMP/pin.json"
check 1 DRIFT "$TMP/ledger.json"
for filter in '.chain_id="gnoland-1"' '.binary_release_tag="v1.8.1-"' '.binaries.gnoland_linux_amd64=null' '.genesis_sha256=null'; do
    jq "$filter" "$TMP/original-pin.json" > "$TMP/pin.json"
    check 2 UNKNOWN "$TMP/ledger.json"
done
cp "$TMP/original-pin.json" "$TMP/pin.json"
for filter in '.upgrades[-1].kind="genesis"' '.upgrades[-1] |= (.kind="upgrade" | .halt_height=1.5 | .halt_time="2026-11-17T12:53:51Z" | .proposal=39)' '.upgrades[-1] |= (.kind="upgrade" | .halt_height=1203400 | .halt_time="2026-11-17T12:53:51Z" | .proposal=-1)'; do
    jq "$filter" "$TMP/ledger.json" > "$TMP/case.json"
    check 2 UNKNOWN "$TMP/case.json"
done
echo LEDGER_DRIFT_TEST_OK

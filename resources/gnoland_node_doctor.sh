#!/bin/bash

set -u -o pipefail

readonly DEFAULT_NODE_DOCTOR_REF="3988d923ab35e8ed7fd1acc0d006c77b8b138240"
readonly EXPECTED_CHAIN_ID="onyx-1"
readonly EXPECTED_RELEASE_COMMIT="5cdbc25fcde0b7569911a4e308ae5d2f6e96c399"
readonly EXPECTED_GENESIS_SHA256="4b006fd7ccdec052865accc84dd29b2b76f8b57b2560789a15eedaa88f0e26c5"
readonly EXPECTED_PEERS="g1x5mlj5ava0dw9vkf4j6admjlzswm6f06p44krn@seed-1.onyx.testnets.gno.land:26656,g1grq5zswt0dlwwe7clr4359w70k2ewgse0gcwck@seed-2.onyx.testnets.gno.land:26656"
readonly PUBLIC_RPC="https://rpc.onyx.testnets.gno.land"

NODE_DOCTOR_REF=${GNOLAND_NODE_DOCTOR_REF:-$DEFAULT_NODE_DOCTOR_REF}
if [[ ! "$NODE_DOCTOR_REF" =~ ^[0-9a-f]{40}$ ]]; then
    echo "Node Doctor loader failed: GNOLAND_NODE_DOCTOR_REF must be a full 40-character Git commit SHA." >&2
    exit 2
fi

if [ "${1:-}" = "--version" ]; then
    echo "Valley of Gnoland Node Doctor (Onyx) 1.0.0"
    exit 0
fi

JSON_MODE=false
STRICT_MODE=false
for arg in "$@"; do
    case "$arg" in
        --json) JSON_MODE=true ;;
        --strict) STRICT_MODE=true ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

profile_value() {
    local name=$1 default=$2 value=""
    if [ -f "$HOME/.bash_profile" ]; then
        value=$(sed -n "s/^export ${name}=\"\(.*\)\"$/\1/p" "$HOME/.bash_profile" | tail -n 1)
    fi
    printf '%s\n' "${value:-$default}"
}

GNO_SOURCE_DIR=${GNO_SOURCE_DIR:-$(profile_value GNO_SOURCE_DIR "$HOME/gno")}
GNOLAND_TESTNET_HOME=${GNOLAND_TESTNET_HOME:-$(profile_value GNOLAND_TESTNET_HOME "$GNO_SOURCE_DIR/gnoland-data")}
GNOLAND_GENESIS=${GNOLAND_GENESIS:-$(profile_value GNOLAND_GENESIS "$GNO_SOURCE_DIR/genesis.json")}
GNOLAND_TESTNET_SERVICE_NAME=${GNOLAND_TESTNET_SERVICE_NAME:-$(profile_value GNOLAND_TESTNET_SERVICE_NAME "gnoland-testnet")}
GNOLAND_TESTNET_SERVICE_NAME=${GNOLAND_TESTNET_SERVICE_NAME%.service}
GNOLAND_REMOTE=${GNOLAND_REMOTE:-$(profile_value GNOLAND_REMOTE "http://127.0.0.1:26657")}
GNOLAND_BIN=${GNOLAND_BIN:-$HOME/go/bin/gnoland}
GNOKEY_BIN=${GNOKEY_BIN:-$HOME/go/bin/gnokey}
CONFIG_FILE="$GNOLAND_TESTNET_HOME/config/config.toml"

extract_service_data_dir() {
    local exec_line=$1
    if [[ "$exec_line" =~ (^|[[:space:]])--data-dir=([^[:space:]]+) ]]; then
        printf '%s\n' "${BASH_REMATCH[2]}"
    elif [[ "$exec_line" =~ (^|[[:space:]])--data-dir[[:space:]]+([^[:space:]]+) ]]; then
        printf '%s\n' "${BASH_REMATCH[2]}"
    fi
}

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0
RESULTS=()

record() {
    local level=$1 code=$2 message=$3
    RESULTS+=("$level|$code|$message")
    case "$level" in
        PASS) PASS_COUNT=$((PASS_COUNT + 1)) ;;
        WARN) WARN_COUNT=$((WARN_COUNT + 1)) ;;
        FAIL) FAIL_COUNT=$((FAIL_COUNT + 1)) ;;
    esac
}

# Block metadata is not proof that consensus is progressing.
# Five minutes is a local diagnostic advisory, not a protocol limit.
check_block_freshness() {
    local label=$1 timestamp=$2 now=$3 epoch age
    if [[ ! "$timestamp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,9})?Z$ ]] ||
        [[ ! "$now" =~ ^[1-9][0-9]{0,9}$ ]]; then
        record WARN "$label" "latest block age could not be verified"
        return
    fi
    epoch=$(date -u -d "$timestamp" +%s 2>/dev/null) || epoch=""
    if [[ ! "$epoch" =~ ^[1-9][0-9]{0,9}$ ]]; then
        record WARN "$label" "latest block age could not be verified"
        return
    fi
    age=$((now - epoch))
    if [ "$age" -lt 0 ]; then
        record WARN "$label" "latest block timestamp is ahead of the host clock; check clock synchronization"
    elif [ "$age" -gt 300 ]; then
        record WARN "$label" "latest block timestamp is $age seconds old (300-second advisory); investigate sync, clock or a chain halt"
    else
        record PASS "$label" "latest block timestamp is $age seconds old (300-second advisory only)"
    fi
}

if [ -x "$GNOLAND_BIN" ] && [ -x "$GNOKEY_BIN" ]; then
    record PASS binaries "gnoland and gnokey are executable under $HOME/go/bin"
else
    record FAIL binaries "Onyx binaries are missing or not executable under $HOME/go/bin"
fi

if [ -d "$GNO_SOURCE_DIR/.git" ]; then
    source_commit=$(git -C "$GNO_SOURCE_DIR" rev-parse HEAD 2>/dev/null || true)
    if [ "$source_commit" = "$EXPECTED_RELEASE_COMMIT" ]; then
        record PASS source_commit "source checkout matches pinned Onyx commit"
    else
        record FAIL source_commit "source checkout is ${source_commit:-unreadable}; expected $EXPECTED_RELEASE_COMMIT"
    fi
else
    record FAIL source_commit "Gno source checkout is missing at $GNO_SOURCE_DIR"
fi

if [ -f "$GNOLAND_GENESIS" ]; then
    genesis_sha=$(sha256sum "$GNOLAND_GENESIS" 2>/dev/null | awk '{print $1}')
    if [ "$genesis_sha" = "$EXPECTED_GENESIS_SHA256" ]; then
        record PASS genesis "Onyx genesis checksum matches the pinned release"
    else
        record FAIL genesis "genesis checksum mismatch: ${genesis_sha:-unreadable}"
    fi
else
    record FAIL genesis "genesis file is missing at $GNOLAND_GENESIS"
fi

if [ -f "$CONFIG_FILE" ]; then
    if grep -Fq "persistent_peers = \"$EXPECTED_PEERS\"" "$CONFIG_FILE"; then
        record PASS peers "official Onyx persistent peers are configured"
    else
        record WARN peers "persistent peers differ from the pinned Onyx defaults"
    fi
    grep -Fq 'prune_strategy = "syncable"' "$CONFIG_FILE" && record PASS prune "prune_strategy is syncable" || record FAIL prune "application.prune_strategy is not syncable"
    grep -Fq 'timeout_commit = "3s"' "$CONFIG_FILE" && record PASS timeout_commit "consensus timeout_commit is 3s" || record FAIL timeout_commit "consensus.timeout_commit is not 3s"
    grep -Fq 'peer_gossip_sleep_duration = "10ms"' "$CONFIG_FILE" && record PASS gossip "peer gossip sleep is 10ms" || record FAIL gossip "consensus.peer_gossip_sleep_duration is not 10ms"
    grep -Fq 'flush_throttle_timeout = "10ms"' "$CONFIG_FILE" && record PASS flush "P2P flush throttle is 10ms" || record FAIL flush "p2p.flush_throttle_timeout is not 10ms"
    grep -Fq 'pex = true' "$CONFIG_FILE" && record PASS pex "P2P exchange is enabled" || record WARN pex "p2p.pex is not enabled"
else
    record FAIL config "config.toml is missing at $CONFIG_FILE"
fi

service_file=$(systemctl show "$GNOLAND_TESTNET_SERVICE_NAME" -p FragmentPath --value 2>/dev/null || true)
if [ -n "$service_file" ] && [ -f "$service_file" ]; then
    unit_user=$(sed -n 's/^User=//p' "$service_file" | tail -n 1)
    unit_workdir=$(sed -n 's/^WorkingDirectory=//p' "$service_file" | tail -n 1)
    unit_exec=$(sed -n 's/^ExecStart=//p' "$service_file" | tail -n 1)
    service_data_dir=$(extract_service_data_dir "$unit_exec")
    if [ "$unit_user" = "$(id -un)" ] && [ "$unit_workdir" = "$GNO_SOURCE_DIR" ]; then
        record PASS service_identity "systemd service ownership matches this instance"
    else
        record FAIL service_identity "systemd service ownership does not match this instance"
    fi
    if [ -n "$service_data_dir" ] && [ "$(realpath -m "$service_data_dir")" = "$(realpath -m "$GNOLAND_TESTNET_HOME")" ]; then
        record PASS service_data_dir "systemd --data-dir matches GNOLAND_TESTNET_HOME"
    else
        record FAIL service_data_dir "systemd --data-dir does not match GNOLAND_TESTNET_HOME"
    fi
    grep -Fq -- '--chainid onyx-1' "$service_file" && record PASS service_chain "systemd starts onyx-1" || record FAIL service_chain "systemd does not start onyx-1"
    grep -Fq -- '--skip-genesis-sig-verification' "$service_file" && record PASS genesis_flag "required Onyx genesis signature-skip flag is present" || record FAIL genesis_flag "required --skip-genesis-sig-verification flag is missing"
else
    record FAIL service "systemd unit for ${GNOLAND_TESTNET_SERVICE_NAME}.service was not found"
fi

# Preserve the request outcome; a partial body from a failed transfer is not evidence.
rpc_status_error() {
    case "$1" in
        22) printf '%s' 'HTTP error (curl exit 22)' ;;
        28) printf '%s' 'request timed out (curl exit 28)' ;;
        *) printf 'request failed (curl exit %s)' "$1" ;;
    esac
}

local_status_rc=0
local_status=$(curl -m 5 -fsS "${GNOLAND_REMOTE%/}/status" 2>/dev/null) || local_status_rc=$?
[ "$local_status_rc" -eq 0 ] || local_status=""
local_network=$(printf '%s' "$local_status" | jq -r '.result.node_info.network | strings' 2>/dev/null) || local_network=""
if [ "$local_status_rc" -ne 0 ]; then
    record WARN local_rpc "local RPC $(rpc_status_error "$local_status_rc")"
elif [ "$local_network" = "$EXPECTED_CHAIN_ID" ]; then
    record PASS local_rpc "local RPC reports $EXPECTED_CHAIN_ID"
elif [ -n "$local_network" ]; then
    record FAIL local_rpc "local RPC reports $local_network, expected $EXPECTED_CHAIN_ID"
else
    record WARN local_rpc "local RPC status did not contain a verifiable chain ID"
fi

public_status_rc=0
public_status=$(curl -m 5 -fsS "$PUBLIC_RPC/status" 2>/dev/null) || public_status_rc=$?
[ "$public_status_rc" -eq 0 ] || public_status=""
public_network=$(printf '%s' "$public_status" | jq -r '.result.node_info.network | strings' 2>/dev/null) || public_network=""
if [ "$public_status_rc" -ne 0 ]; then
    record WARN public_rpc "official Onyx RPC $(rpc_status_error "$public_status_rc")"
elif [ "$public_network" = "$EXPECTED_CHAIN_ID" ]; then
    record PASS public_rpc "official Onyx RPC reports $EXPECTED_CHAIN_ID"
elif [ -n "$public_network" ]; then
    record WARN public_rpc "official Onyx RPC reported an unexpected network"
else
    record WARN public_rpc "official Onyx RPC status did not contain a verifiable chain ID"
fi

# Reuse existing status responses; do not infer liveness from RPC reachability.
now_epoch=$(date -u +%s 2>/dev/null || true)
if [ "$local_network" = "$EXPECTED_CHAIN_ID" ]; then
    local_block_time=$(printf '%s' "$local_status" | jq -r '.result.sync_info.latest_block_time | strings' 2>/dev/null || true)
    check_block_freshness local_block_age "$local_block_time" "$now_epoch"
fi
if [ "$public_network" = "$EXPECTED_CHAIN_ID" ]; then
    public_block_time=$(printf '%s' "$public_status" | jq -r '.result.sync_info.latest_block_time | strings' 2>/dev/null || true)
    check_block_freshness public_block_age "$public_block_time" "$now_epoch"
fi

if command -v timedatectl >/dev/null 2>&1; then
    ntp_state=$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)
    [ "$ntp_state" = "yes" ] && record PASS time_sync "system clock reports NTP synchronized" || record WARN time_sync "NTP synchronization could not be confirmed"
fi

if [ -d "$GNOLAND_TESTNET_HOME" ]; then
    free_kb=$(df -Pk "$GNOLAND_TESTNET_HOME" 2>/dev/null | awk 'NR==2 {print $4}')
    if [[ "$free_kb" =~ ^[0-9]+$ ]] && [ "$free_kb" -lt 20971520 ]; then
        record WARN disk "less than 20 GiB free on the node filesystem"
    else
        record PASS disk "node filesystem has at least 20 GiB free or capacity was not constrained"
    fi
fi

if $JSON_MODE; then
    printf '{"network":"%s","runtime_ref":"%s","node_home":' "$EXPECTED_CHAIN_ID" "$NODE_DOCTOR_REF"
    printf '%s' "$GNOLAND_TESTNET_HOME" | jq -Rsa .
    printf ',"config_file":'
    printf '%s' "$CONFIG_FILE" | jq -Rsa .
    printf ',"service":"%s.service","pass":%d,"warn":%d,"fail":%d,"results":[' "$GNOLAND_TESTNET_SERVICE_NAME" "$PASS_COUNT" "$WARN_COUNT" "$FAIL_COUNT"
    first=true
    for row in "${RESULTS[@]}"; do
        IFS='|' read -r level code message <<<"$row"
        $first || printf ','
        first=false
        jq -cn --arg level "$level" --arg code "$code" --arg message "$message" '{level:$level,code:$code,message:$message}'
    done
    printf ']}\n'
else
    echo "Valley of Gnoland Node Doctor - Onyx"
    echo "Expected chain: $EXPECTED_CHAIN_ID"
    echo "Pinned release: $EXPECTED_RELEASE_COMMIT"
    echo "Node home: $GNOLAND_TESTNET_HOME"
    echo "Config file: $CONFIG_FILE"
    echo "Service: ${GNOLAND_TESTNET_SERVICE_NAME}.service"
    echo
    for row in "${RESULTS[@]}"; do
        IFS='|' read -r level code message <<<"$row"
        printf '[%s] %-16s %s\n' "$level" "$code" "$message"
    done
    echo
    echo "Summary: PASS=$PASS_COUNT WARN=$WARN_COUNT FAIL=$FAIL_COUNT"
fi

if [ "$FAIL_COUNT" -gt 0 ]; then exit 1; fi
if $STRICT_MODE && [ "$WARN_COUNT" -gt 0 ]; then exit 1; fi
exit 0

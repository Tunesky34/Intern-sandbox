#!/usr/bin/env bash
# check-leftovers.sh <TEAM>   (read-only)
# Exit 0  = nothing for TEAM exists anywhere.
# Exit 1  = something is left behind, OR a system could not be queried (we never assume "empty").
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
init_team "${1:-${TEAM:-}}"

FAILS=0
pass() { printf '  \033[32mPASS\033[0m  %s\n' "$1"; }
fail() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; FAILS=$((FAILS + 1)); }

# check_absent <label> <ERE> <command...>
# Runs the command (a *listing*), then greps for the team. If the command itself fails we FAIL,
# because "could not look" must never be reported as "nothing there".
check_absent() {
  local label="$1" re="$2"; shift 2
  local out hits
  if ! out="$("$@" 2>&1)"; then
    fail "$label: could not query ($*): $(head -n1 <<<"$out")"
    return
  fi
  hits="$(grep -E -- "$re" <<<"$out" || true)"
  if [[ -n "$hits" ]]; then
    fail "$label: still present:"
    # shellcheck disable=SC2001
    sed 's/^/          /' <<<"$hits"
  else
    pass "$label"
  fi
}

SSH_OPTS=(-i "$SSH_PRIVATE_KEY_FILE" -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
# shellcheck disable=SC2029  # the remote command is built locally on purpose
lab_ssh() { local host="$1"; shift; ssh "${SSH_OPTS[@]}" "${LAB_SSH_USER:-root}@$host" "$@"; }
s3() { if [[ -n "${S3_ENDPOINT_URL:-}" ]]; then aws --endpoint-url "$S3_ENDPOINT_URL" "$@"; else aws "$@"; fi; }

echo "Leftover check for $TEAM"

# 1. Local state --------------------------------------------------------------
if [[ -d "$STATE_DIR" ]]; then fail "local state dir exists: $STATE_DIR"; else pass "local state dir gone"; fi
if [[ -f "$TF_STATE" ]]; then
  check_absent "terraform state empty" '.' tf state list -state="$TF_STATE"
fi

# 2. Hypervisor ---------------------------------------------------------------
check_absent "libvirt domain"  "^${TEAM}-vm\$"                 virsh -c "$LIBVIRT_URI" list --all --name
check_absent "libvirt network" "^${TEAM}\$"                    virsh -c "$LIBVIRT_URI" net-list --all --name
check_absent "libvirt volumes" "(^|[[:space:]])${TEAM}-"       virsh -c "$LIBVIRT_URI" vol-list --pool "$LIBVIRT_POOL"

# 3. Nomad --------------------------------------------------------------------
check_absent "nomad namespace"  "^${TEAM}([[:space:]]|\$)"     nomad namespace list
check_absent "nomad ACL policy" "(^|[[:space:]])${TEAM}([[:space:]]|\$)" nomad acl policy list
check_absent "nomad ACL token"  "${TEAM}"                      nomad acl token list

# 4. WireGuard (server side: config file block + live peer) ---------------------
check_absent "wireguard config block" "^# (BEGIN|END) TEAM ${TEAM}\$" \
  lab_ssh "${WG_HOST:?WG_HOST not set}" "sudo cat /etc/wireguard/${WG_INTERFACE}.conf"
check_absent "wireguard live peer (${WG_IP}/32)" "${WG_IP//./\\.}/32" \
  lab_ssh "$WG_HOST" "sudo wg show ${WG_INTERFACE} allowed-ips"

# 5. Postgres -----------------------------------------------------------------
check_absent "postgres database + role" "^(${DB_NAME})\$" \
  lab_ssh "${PG_HOST:?PG_HOST not set}" "sudo -u postgres psql -Atq -c \"select datname from pg_database union all select rolname from pg_roles\""

# 6. Object storage -----------------------------------------------------------
check_absent "bucket ${BUCKET}" "(^|[[:space:]])${BUCKET}([[:space:]]|\$)" \
  s3 s3api list-buckets --query 'Buckets[].Name' --output text

echo
if (( FAILS == 0 )); then
  echo "RESULT: CLEAN - nothing left behind for $TEAM"
else
  echo "RESULT: $FAILS problem(s) for $TEAM"
  exit 1
fi

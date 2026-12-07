#!/usr/bin/env bash
# Shared helpers. Source this file; do not execute it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 2; }

load_config() {
  [[ -f "$ROOT/config.env" ]] || die "config.env not found. Run 'make setup' (or: cp config.env.example config.env) and edit it."
  set -a
  # shellcheck disable=SC1091
  . "$ROOT/config.env"
  set +a
  : "${LIBVIRT_POOL:=default}" "${WG_INTERFACE:=wg0}" "${WG_SUBNET_PREFIX:=10.88}" "${WG_TIER:=1}"
  : "${PG_PORT:=5432}" "${VM_SSH_USER:=sandbox}" "${S3_ENDPOINT_URL:=}"
  [[ "$WG_SUBNET_PREFIX" =~ ^[0-9]+\.[0-9]+$ ]] || die "WG_SUBNET_PREFIX must contain two octets, e.g. 10.88"
  (( WG_TIER >= 0 && WG_TIER <= 255 )) || die "WG_TIER must be 0..255"
  export LIBVIRT_POOL WG_INTERFACE WG_SUBNET_PREFIX WG_TIER PG_PORT VM_SSH_USER S3_ENDPOINT_URL
}

# init_team <name>: validates the name and derives every per-team value in one place.
init_team() {
  TEAM="${1:-}"
  [[ -n "$TEAM" ]] || die "TEAM is required, e.g. make team-up TEAM=lab-team-03"
  [[ "$TEAM" =~ ^lab-team-[0-9]{2}$ ]] || die "TEAM must look like lab-team-03 (lab-team-01 .. lab-team-99), got '$TEAM'"
  TEAM_NUM=$((10#${TEAM##*-}))
  (( TEAM_NUM >= 1 && TEAM_NUM <= 99 )) || die "Team number must be 01..99"
  load_config
  STATE_DIR="$ROOT/.state/$TEAM"
  TF_STATE="$STATE_DIR/terraform.tfstate"
  TF_DATA_DIR="$STATE_DIR/.terraform"
  DB_NAME="${TEAM//-/_}"
  DB_USER="$DB_NAME"
  BUCKET="${TEAM}-bucket"
  WG_IP="${WG_SUBNET_PREFIX}.${WG_TIER}.$((10 + TEAM_NUM))"
  # shellcheck disable=SC2034  # used by the callers that source this file
  TF_VARS=(
    -var "team=$TEAM" -var "team_number=$TEAM_NUM"
    -var "libvirt_uri=${LIBVIRT_URI:?LIBVIRT_URI not set in config.env}"
    -var "pool=$LIBVIRT_POOL"
    -var "base_image=${BASE_IMAGE:?BASE_IMAGE not set in config.env}"
    -var "ssh_public_key_file=${SSH_PUBLIC_KEY_FILE:?SSH_PUBLIC_KEY_FILE not set in config.env}"
    -var "vm_user=$VM_SSH_USER"
  )
  export TEAM TEAM_NUM STATE_DIR TF_STATE TF_DATA_DIR DB_NAME DB_USER BUCKET WG_IP
}

tf() { TF_DATA_DIR="$TF_DATA_DIR" terraform -chdir="$ROOT/terraform" "$@"; }

tf_init_state() {
  mkdir -p "$TF_DATA_DIR"
  tf init -input=false -reconfigure -backend-config="path=$TF_STATE" >/dev/null
}

need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not installed"; }

ansible_extra_vars() {
  printf -- '-e team=%s -e team_number=%s -e state_dir=%s ' "$TEAM" "$TEAM_NUM" "$STATE_DIR"
}

preflight_lab() {
  if command -v virsh >/dev/null 2>&1; then
    local pool_info
    if ! pool_info="$(virsh -c "${LIBVIRT_URI:?LIBVIRT_URI not set in config.env}" pool-info "$LIBVIRT_POOL" 2>&1)"; then
      die "libvirt pool '$LIBVIRT_POOL' is missing. Available pools: $(virsh -c "$LIBVIRT_URI" pool-list --all --name 2>/dev/null | tr '\n' ' ')"
    fi
    grep -Eq '^State:[[:space:]]+running' <<<"$pool_info" \
      || die "libvirt pool '$LIBVIRT_POOL' is not running"
  fi

  [[ -f "${BASE_IMAGE:?BASE_IMAGE not set in config.env}" ]] \
    || die "base image does not exist: $BASE_IMAGE"
  [[ -f "${SSH_PUBLIC_KEY_FILE:?SSH_PUBLIC_KEY_FILE not set in config.env}" ]] \
    || die "SSH public key does not exist: $SSH_PUBLIC_KEY_FILE"
  [[ -f "${SSH_PRIVATE_KEY_FILE:?SSH_PRIVATE_KEY_FILE not set in config.env}" ]] \
    || die "SSH private key does not exist: $SSH_PRIVATE_KEY_FILE"

  if command -v nomad >/dev/null 2>&1; then
    if ! nomad acl policy list >/dev/null 2>&1; then
      die "Nomad ACLs are unavailable or NOMAD_TOKEN is not a management token. Enable ACLs and set a management token."
    fi
  fi
}

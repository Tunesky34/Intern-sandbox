#!/usr/bin/env bash
# make team-up TEAM=lab-team-03
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
init_team "${1:-${TEAM:-}}"
for t in terraform ansible-playbook aws wg; do need "$t"; done
: "${SSH_PRIVATE_KEY_FILE:?SSH_PRIVATE_KEY_FILE not set in config.env}"
preflight_lab

trap 'warn "team-up failed part-way. Nothing is lost: run  make team-down TEAM=$TEAM  to remove whatever was created, then try again."' ERR

mkdir -p "$STATE_DIR"; chmod 700 "$STATE_DIR"

log "[1/3] Terraform: network, VM, Nomad namespace + ACL for $TEAM"
tf apply -auto-approve -input=false -state="$TF_STATE" "${TF_VARS[@]}"

VM_IP="$(tf output -state="$TF_STATE" -raw vm_ip)"
( umask 077; tf output -state="$TF_STATE" -raw nomad_token > "$STATE_DIR/nomad-token" )

log "[2/3] Ansible: VM software, WireGuard peer, Postgres DB/user, bucket"
# shellcheck disable=SC2046
ANSIBLE_CONFIG="$ROOT/ansible/ansible.cfg" ansible-playbook "$ROOT/ansible/up.yml" \
  $(ansible_extra_vars) -e "vm_ip=$VM_IP"

log "[3/3] Done. Summary for $TEAM"
cat <<SUMMARY

  VM            ssh -i ${SSH_PRIVATE_KEY_FILE:-<key>} ${VM_SSH_USER}@${VM_IP}
  Nomad         namespace=$TEAM   token file: $STATE_DIR/nomad-token
  WireGuard     client config: $STATE_DIR/wg-client.conf  (peer IP $WG_IP)
  Postgres      db=$DB_NAME user=$DB_USER host=$PG_HOST   password file: $STATE_DIR/db_password
  Bucket        s3://$BUCKET
  Tear down     make team-down TEAM=$TEAM

SUMMARY

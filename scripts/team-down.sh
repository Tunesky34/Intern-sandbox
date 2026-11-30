#!/usr/bin/env bash
# make team-down TEAM=lab-team-03
# Best-effort: every stage runs even if an earlier one fails, so a half-built team can still be cleaned.
# Idempotent: safe to run twice, or on a team that was never created.
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
init_team "${1:-${TEAM:-}}"
for t in terraform ansible-playbook aws jq curl; do need "$t"; done

rc=0
nomad_curl() {
  if [[ -n "${NOMAD_TOKEN:-}" ]]; then
    curl -fsS -H "X-Nomad-Token: $NOMAD_TOKEN" "$@"
  else
    curl -fsS "$@"
  fi
}

log "[1/4] Ansible: remove DB/user, bucket and WireGuard peer"
# shellcheck disable=SC2046
ANSIBLE_CONFIG="$ROOT/ansible/ansible.cfg" ansible-playbook "$ROOT/ansible/down.yml" \
  $(ansible_extra_vars) || { warn "ansible down failed"; rc=1; }

log "[2/4] Nomad: stop and purge any jobs in namespace $TEAM (Nomad refuses to delete a namespace with live jobs)"
if [[ -n "${NOMAD_ADDR:-}" ]]; then
  if jobs_json="$(nomad_curl "$NOMAD_ADDR/v1/jobs?namespace=$TEAM" 2>/dev/null)"; then
    mapfile -t jobs < <(jq -r '.[].ID' <<<"$jobs_json")
    for job in "${jobs[@]}"; do
      [[ -n "$job" && "$job" != "null" ]] || continue
      echo "  purging job $job"
      nomad_curl -X DELETE "$NOMAD_ADDR/v1/job/$job?namespace=$TEAM&purge=true" >/dev/null || { warn "could not purge $job"; rc=1; }
    done
  else
    echo "  (namespace not found or Nomad unreachable - nothing to purge)"
  fi
fi

log "[3/4] Terraform: destroy VM, network, Nomad namespace + ACL"
if [[ -d "$STATE_DIR" ]]; then
  tf destroy -auto-approve -input=false -state="$TF_STATE" "${TF_VARS[@]}" || { warn "terraform destroy failed"; rc=1; }
else
  echo "  (no Terraform state for $TEAM - nothing to destroy)"
fi

if [[ $rc -eq 0 ]]; then
  rm -rf "$STATE_DIR"
else
  warn "Keeping $STATE_DIR so you can re-run 'make team-down TEAM=$TEAM' after fixing the error above."
fi

log "[4/4] Leftover check"
"$ROOT/scripts/check-leftovers.sh" "$TEAM" || rc=1

if [[ $rc -eq 0 ]]; then log "$TEAM removed cleanly."; else warn "$TEAM was NOT removed cleanly (see above)."; fi
exit $rc

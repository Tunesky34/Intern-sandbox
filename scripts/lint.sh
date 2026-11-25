#!/usr/bin/env bash
# Runs whichever linters are installed; skips (and says so) the rest.
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
rc=0
run() { local name="$1"; shift; if command -v "$1" >/dev/null 2>&1; then log "$name"; "$@" || rc=1; else warn "skipping $name ($1 not installed)"; fi; }

for f in "$ROOT"/scripts/*.sh; do bash -n "$f" || rc=1; done
run "shellcheck" shellcheck -x -P SCRIPTDIR "$ROOT"/scripts/*.sh
run "terraform fmt" terraform -chdir="$ROOT/terraform" fmt -check -recursive
if command -v terraform >/dev/null 2>&1 && [[ -d "$ROOT/terraform/.terraform" ]]; then
  log "terraform validate"; terraform -chdir="$ROOT/terraform" validate || rc=1
fi
if command -v ansible-playbook >/dev/null 2>&1; then
  for p in up down; do
    log "ansible syntax-check $p.yml"
    ANSIBLE_CONFIG="$ROOT/ansible/ansible.cfg" ansible-playbook --syntax-check "$ROOT/ansible/$p.yml" \
      -e team=lab-team-01 -e team_number=1 -e state_dir=/tmp/x -e vm_ip=10.77.1.10 || rc=1
  done
fi
run "ansible-lint" ansible-lint "$ROOT/ansible"
exit $rc

#!/usr/bin/env bash
# One-time setup. Safe to re-run.
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if [[ ! -f "$ROOT/config.env" ]]; then
  cp "$ROOT/config.env.example" "$ROOT/config.env"
  chmod 600 "$ROOT/config.env"
  warn "Created config.env from the example. Edit it, then re-run 'make setup'."
  exit 0
fi

log "Checking required tools"
missing=0
for t in terraform ansible-playbook ansible-galaxy aws wg virsh nomad ssh jq curl; do
  if command -v "$t" >/dev/null 2>&1; then printf '  ok       %s\n' "$t"
  else printf '  MISSING  %s\n' "$t"; missing=1; fi
done
[[ $missing -eq 0 ]] || die "Install the missing tools above (see README 'Prerequisites'), then re-run make setup"

load_config
log "Installing Ansible collections"
ansible-galaxy collection install -r "$ROOT/ansible/requirements.yml"

log "terraform init"
tf init -input=false

log "Setup complete. Try: make team-up TEAM=lab-team-01"

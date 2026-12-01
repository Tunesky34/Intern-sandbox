# Runbook: applying intern-sandbox to the real servers

For the engineer who receives the PR. The intern built and tested only in lab VMs; **you** run this against real
infrastructure. Nothing in the repo contains real secrets.

## 0. Review checklist for the PR
- [ ] `make lint` passes (and CI, if configured).
- [ ] `terraform/` creates only resources named from `var.team` (no wildcards, no shared resources).
- [ ] `ansible/roles/*/tasks/down.yml` only touches objects named for the team.
- [ ] `scripts/check-leftovers.sh` covers every system a team touches (libvirt, Nomad, WireGuard, Postgres, S3).
- [ ] Mentor/engineer has re-run the README from scratch on a clean machine (acceptance criterion 3).

## 1. Prepare the real environment values
Copy `config.env.example` to `config.env` on the machine that will run the commands and fill in the real values:
hypervisor URI and base image, SSH key, Nomad address and a **management token** (from your secret store), the WireGuard and Postgres
host, S3 endpoint and credentials. `config.env` is git-ignored; do not commit it.
Use a dedicated least-privilege Postgres admin path (sudo to `postgres` on the DB host) and a dedicated S3 credential
scoped to the `lab-team-*` bucket prefix if your S3 supports it.

## 2. Pre-flight (read-only)
```bash
make setup
make team-check TEAM=lab-team-99     # an unused name: must report CLEAN (proves every system is reachable)
```
If it reports "could not query", fix connectivity before continuing.

## 3. Smoke test with a throw-away team
```bash
make team-up   TEAM=lab-team-99
# verify: ssh to VM, nomad job status -namespace lab-team-99 (with the team token), psql, bucket, wg handshake
make team-down TEAM=lab-team-99      # must end with "RESULT: CLEAN"
```

## 4. Onboarding a real team
`make team-up TEAM=lab-team-NN` and send the team its credentials from `.state/lab-team-NN/` through your approved
secret channel. Keep `.state/` on the operator machine only. Do **not** delete `.state/lab-team-NN` by hand; `team-down`
needs it (WireGuard teardown can recover without it, Terraform cannot).

## 5. End of cohort
`make team-down TEAM=lab-team-NN` for each team. Each run must finish with `RESULT: CLEAN`. If not, the output names exactly
what remains; fix it and re-run (it is safe to repeat).

## Rollback / if something goes wrong
| Situation | Action |
|---|---|
| `team-up` fails midway | `make team-down TEAM=...`, fix the cause, retry |
| `team-down` fails | Read the WARN lines, fix (token expired, host down), re-run. State is kept for this reason |
| Lost `.state/<TEAM>/` | Terraform resources must then be removed by name (`virsh`, `nomad`). Ansible parts still tear down from the server side |
| Need to remove one piece manually | The "Undo" lines in `docs/manual-steps.md` |

## Blast-radius notes
- Every object is named from `TEAM`, and `TEAM` is validated (`lab-team-01..99`), so a typo cannot match other resources.
- The WireGuard role edits only its own `# BEGIN/END TEAM <name>` block; other peers are untouched.
- Postgres teardown drops only `lab_team_NN`; S3 teardown removes only `lab-team-NN-bucket`.
- The VM subnet is derived from the team number; the WireGuard IP is tiered: confirm 10.77.N.0/24 and
  10.88.<WG_TIER>.(10+N) are free in the real network
  before first use (change the constants in `terraform/main.tf`, `scripts/lib.sh`, `ansible/group_vars/all.yml` together).

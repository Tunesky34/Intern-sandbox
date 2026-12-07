# intern-sandbox

Create and destroy an intern team's sandbox with one command each.

```bash
make team-up   TEAM=lab-team-03    # VM + network, Nomad namespace + ACL, WireGuard peer, Postgres DB/user, S3 bucket
make team-down TEAM=lab-team-03    # removes all of it, then proves nothing is left
```

Everything is built and tested only against **lab/sandbox** machines. Nothing here touches real servers or real
secrets; an engineer applies the reviewed PR using [docs/runbook.md](docs/runbook.md).

## What one team gets

| Piece | Name for `lab-team-03` | Created by |
|---|---|---|
| libvirt network | `lab-team-03` (10.77.3.0/24, NAT) | Terraform |
| VM | `lab-team-03-vm` at 10.77.3.10 (Ubuntu cloud image) | Terraform |
| VM software | Docker, git, jq, chrony | Ansible `vm_base` |
| Nomad namespace, ACL policy, client token | `lab-team-03`, `lab-team-03`, `lab-team-03-token` | Terraform |
| WireGuard peer | block `# BEGIN TEAM lab-team-03` in `wg0.conf`, IP 10.88.1.13 (tier 1) | Ansible `wireguard_peer` |
| Postgres database + login role | `lab_team_03` / `lab_team_03` (random 24-char password) | Ansible `postgres_team` |
| S3 bucket | `lab-team-03-bucket` | Ansible `bucket` |

Names are always derived from `TEAM`, so the leftover check can find anything that belongs to a team.
Secrets (VM key, WireGuard private key, DB password, Nomad token) are written only to `.state/<TEAM>/` (mode 0700, git-ignored)
and deleted by `team-down`.

## Prerequisites

On the lab host that runs the commands:

- `terraform` >= 1.5, `ansible` (ansible-core >= 2.15), `jq`, `curl`
- `wireguard-tools` (`wg`), `awscli` (v2 or v1), `libvirt-clients` (`virsh`), `nomad` CLI
- libvirt/KVM running, an Ubuntu 22.04/24.04 **cloud image** (qcow2) on the host, an SSH key pair
- A lab Nomad cluster with ACLs enabled and a **management** token
- A lab host running WireGuard (`wg0`) and PostgreSQL, reachable over SSH with passwordless sudo
- An S3-compatible endpoint (MinIO in the lab, or real S3 with credentials)

The default test VM is 1 GiB RAM, 1 vCPU, and a 10 GiB disk. `make test-cycle` runs three VMs concurrently in its
second phase, so allow for their combined resource use plus host overhead and sufficient free disk space.

Quick prerequisite install on Ubuntu: `sudo apt install ansible jq curl wireguard-tools awscli libvirt-clients`
(Terraform and the Nomad CLI come from HashiCorp's apt repo or release zips.)

## One-command setup

```bash
git clone <this repo> && cd intern-sandbox
make setup            # first run creates config.env and stops so you can edit it
$EDITOR config.env    # fill in your lab values (comments explain each one)
make setup            # second run installs Ansible collections and runs terraform init
```

## Use it

```bash
make team-up   TEAM=lab-team-03     # prints a summary: VM IP, token/config file paths, DB, bucket
make team-check TEAM=lab-team-03    # read-only: lists anything that exists for that team
make team-down TEAM=lab-team-03     # removes everything, then runs the check
make test-cycle                     # acceptance test: 3 teams up/down in a row, then 3 at once
make lint                           # shellcheck, terraform fmt/validate, ansible syntax-check + lint
```

Every push and pull request runs Gitleaks. Keep `config.env`, private keys, and `.state/` local; use
`config.env.example` as the shareable configuration template.

`TEAM` must look like `lab-team-01` ... `lab-team-99`. Set `WG_TIER` in `config.env`; the WireGuard peer address is
`<WG_SUBNET_PREFIX>.<WG_TIER>.<10+team number>` (for example, tier 1 and `lab-team-03` use `10.88.1.13`).

## How teardown guarantees "nothing left behind"

1. `ansible/down.yml`: drops the database (after terminating live sessions) and role, empties and deletes the bucket,
   removes the WireGuard peer from the live interface and from `wg0.conf`.
2. Purges any Nomad jobs in the team's namespace (Nomad refuses to delete a namespace that has running jobs).
3. `terraform destroy`: VM, volumes, cloud-init disk, network, Nomad namespace, ACL policy and token.
4. `scripts/check-leftovers.sh TEAM` independently asks libvirt, Nomad, the WireGuard server, Postgres and the S3 endpoint
   whether anything with that team's name exists. **If a system cannot be queried, that counts as a failure**,
   never as "empty". Exit code 0 means clean.

Every step is idempotent: `team-down` can be run twice, or on a team that was only half-created by a failed `team-up`.
If any step fails, `team-down` still runs the others, keeps `.state/<TEAM>/`, and exits non-zero so you can fix and re-run.

## Layout

```
Makefile                   entry points
config.env.example         every setting, with comments (copy to config.env)
terraform/                 VM, network (libvirt) + Nomad namespace, ACL policy, token
ansible/up.yml down.yml    playbooks; roles: vm_base, wireguard_peer, postgres_team, bucket
scripts/                   team-up/down, check-leftovers, test-cycle, setup, lint
docs/manual-steps.md       every manual step for one team (the "before" picture)
docs/runbook.md            how an engineer applies this to the real servers
docs/demo-break-and-fix.md break-it-on-purpose demos
```

## Limits (known, deliberate)

- Hypervisor is libvirt/KVM with the `dmacvicar/libvirt` provider pinned to 0.7.x. Other platforms need a different provider.
- Versioned S3 buckets are not supported by `team-down` (old versions would also need deleting). The sandbox does not enable versioning.
- The Postgres role can still connect to `template1`/`postgres` (Postgres default); it cannot connect to other teams' databases.
- Ansible host-key checking is off because sandbox VMs are rebuilt with the same IPs. Do not copy that setting to production.
- WireGuard restarts: the peer is added live (`wg set`) and persisted in `wg0.conf`, so both survive.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `team-up` failed part-way | `make team-down TEAM=...` (safe on partial builds), fix the cause, `make team-up` again |
| `check-leftovers` says "could not query" | The tool or host is unreachable (SSH, Nomad token, MinIO). Fix connectivity; it never assumes empty |
| Terraform can't create the namespace | `NOMAD_TOKEN` must be a **management** token and ACLs must be enabled |
| `permission denied` on libvirt | Add your user to the `libvirt` group, or use `LIBVIRT_URI=qemu:///system` with sudo rights |

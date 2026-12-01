# Manual steps for ONE team (Week 1 deliverable)

This is what an engineer does by hand today, written down exactly, for `lab-team-03`. Each step has the command, how to
verify it, how to undo it, and what typically gets left behind. The automation in this repo does precisely these steps.

> **Review note for the mentor:** commands assume the sandbox design = libvirt VM + NAT network, WireGuard hub `wg0`,
> Nomad with ACLs, one Postgres server, an S3-compatible endpoint. If the real sandbox design differs, adjust the
> "Create" and "Undo" columns here first; the Terraform/Ansible follow this table.

Variables used below: `TEAM=lab-team-03`, `N=3` (team number), `DB=lab_team_03`, `BUCKET=lab-team-03-bucket`,
`WGIP=10.88.1.13` (10.88.<tier>.(10+N)), `SUBNET=10.77.3.0/24`, `VMIP=10.77.3.10`.

| # | Piece | Order to create | Order to remove |
|---|---|---|---|
| 1 | Network | 1st | last |
| 2 | VM | 2nd | |
| 3 | Nomad namespace + ACL | 3rd | |
| 4 | WireGuard peer | 4th | |
| 5 | Postgres DB + user | 5th | |
| 6 | S3 bucket | 6th | 1st (any order among 4-6) |

Removal order: bucket, DB/user, WireGuard peer, Nomad jobs, Nomad ACL/namespace, VM, network.

---

## 1. Network

**Create** (NAT network with its own /24, DHCP off because the VM gets a static IP):
```bash
cat > /tmp/$TEAM-net.xml <<XML
<network><name>$TEAM</name><forward mode='nat'/>
  <domain name='$TEAM.sandbox.lan'/>
  <ip address='10.77.3.1' netmask='255.255.255.0'/></network>
XML
virsh net-define /tmp/$TEAM-net.xml && virsh net-start $TEAM && virsh net-autostart $TEAM
```
**Verify:** `virsh net-list --all | grep $TEAM` shows `active`.
**Undo:** `virsh net-destroy $TEAM; virsh net-undefine $TEAM`
**Leftover risk:** network left *defined* but inactive (only `net-undefine` removes it); stray `virbrN` bridge.

## 2. VM

**Create:** copy the base image, make a cloud-init seed (user `sandbox`, your SSH key, static IP 10.77.3.10), define the VM.
```bash
cp /var/lib/libvirt/images/ubuntu-24.04-cloudimg.img /var/lib/libvirt/images/$TEAM-root.qcow2
qemu-img resize /var/lib/libvirt/images/$TEAM-root.qcow2 20G
# write user-data + network-config (hostname $TEAM-vm, user sandbox + ssh key, 10.77.3.10/24 gw 10.77.3.1)
cloud-localds -N network-config /var/lib/libvirt/images/$TEAM-init.iso user-data
virt-install --name $TEAM-vm --memory 2048 --vcpus 2 --import \
  --disk /var/lib/libvirt/images/$TEAM-root.qcow2 --disk /var/lib/libvirt/images/$TEAM-init.iso,device=cdrom \
  --network network=$TEAM --os-variant ubuntu24.04 --graphics none --noautoconsole
```
Then install software: `sudo apt-get install -y ca-certificates curl git jq chrony docker.io`, enable Docker,
add `sandbox` to the `docker` group.
**Verify:** `ssh sandbox@10.77.3.10 'docker --version'`
**Undo:** `virsh destroy $TEAM-vm; virsh undefine $TEAM-vm --remove-all-storage`; delete `$TEAM-init.iso` by hand.
**Leftover risk:** the cloud-init ISO and the root qcow2 survive `undefine` unless storage is removed explicitly.

## 3. Nomad namespace + ACL

**Create** (needs a management token):
```bash
nomad namespace apply -description "Intern sandbox $TEAM" $TEAM
cat > /tmp/$TEAM.policy.hcl <<HCL
namespace "$TEAM" { policy = "write"  capabilities = ["alloc-exec","alloc-lifecycle"] }
node { policy = "read" }
HCL
nomad acl policy apply -description "Access to $TEAM only" $TEAM /tmp/$TEAM.policy.hcl
nomad acl token create -name "$TEAM-token" -policy $TEAM -type client     # hand the Secret ID to the team
```
**Verify:** `nomad namespace list | grep $TEAM`; `NOMAD_TOKEN=<team token> nomad job status -namespace $TEAM`
works, and the same token is denied in another namespace.
**Undo:** stop and purge jobs first (`nomad job stop -purge -namespace $TEAM <job>`), then
`nomad acl token delete <accessor-id>`, `nomad acl policy delete $TEAM`, `nomad namespace delete $TEAM`.
**Leftover risk:** `namespace delete` **fails while jobs exist**; the token is easy to forget (policies and tokens are separate objects).

## 4. WireGuard peer

**Create** (on the WireGuard hub):
```bash
umask 077; wg genkey | tee $TEAM.key | wg pubkey > $TEAM.pub
sudo wg set wg0 peer "$(cat $TEAM.pub)" allowed-ips 10.88.1.13/32        # live; tier 1 example
printf '\n[Peer]\n# %s\nPublicKey = %s\nAllowedIPs = 10.88.1.13/32\n' $TEAM "$(cat $TEAM.pub)" | sudo tee -a /etc/wireguard/wg0.conf
```
Give the team a client config: their private key, `Address = 10.88.1.13/32`, the hub's public key and endpoint,
`AllowedIPs = 10.88.1.0/24, 10.77.3.0/24`, `PersistentKeepalive = 25`.
**Verify:** `sudo wg show wg0 allowed-ips | grep 10.88.1.13`; after the team connects, `sudo wg show wg0` shows a recent handshake.
**Undo:** `sudo wg set wg0 peer <pubkey> remove` **and** delete the `[Peer]` block from `wg0.conf`; shred the key files.
**Leftover risk:** removing only the live peer means it returns after a restart; removing only the file leaves it live. Private key files left on disk.

## 5. Postgres database + user

**Create** (as `postgres` on the DB server):
```sql
CREATE ROLE lab_team_03 LOGIN PASSWORD '<random 24 chars>' NOSUPERUSER NOCREATEDB NOCREATEROLE;
CREATE DATABASE lab_team_03 OWNER lab_team_03;
REVOKE CONNECT ON DATABASE lab_team_03 FROM PUBLIC;
```
**Verify:** `PGPASSWORD=... psql -h <host> -U lab_team_03 -d lab_team_03 -c 'select 1'`
**Undo:**
```sql
SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE usename='lab_team_03' OR datname='lab_team_03';
DROP DATABASE lab_team_03;   -- or DROP DATABASE ... WITH (FORCE) on PG13+
DROP ROLE lab_team_03;
```
**Leftover risk:** `DROP DATABASE` fails with "being accessed by other users"; `DROP ROLE` fails while the role owns objects.

## 6. S3 bucket

**Create:** `aws --endpoint-url $S3_ENDPOINT_URL s3 mb s3://lab-team-03-bucket`
**Verify:** `aws --endpoint-url ... s3api head-bucket --bucket lab-team-03-bucket` (exit 0)
**Undo:** `aws --endpoint-url ... s3 rb s3://lab-team-03-bucket --force`
**Leftover risk:** a non-empty bucket cannot be removed without `--force`; old object versions if versioning was ever turned on.

---

## Hand-off to the team
VM IP and SSH user, Nomad namespace + token, WireGuard client config, DB host/name/user/password, bucket name.
Send secrets through the approved secret channel, never chat or email.

## Why this takes days by hand (and what the automation removes)
~25 commands across 6 systems, name conventions kept in someone's head, and teardown that depends on remembering the
leftover risks above. The automation encodes the names, the ordering, and the leftover handling.

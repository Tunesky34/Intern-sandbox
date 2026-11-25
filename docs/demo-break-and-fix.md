# Demo: break something on purpose, show the fix

Run each scenario against a lab team. Expected outputs are what you should see.
Start with `make team-up TEAM=lab-team-07`.

## 1. Someone deletes the VM by hand, then team-down still cleans everything
```bash
virsh destroy lab-team-07-vm && virsh undefine lab-team-07-vm
make team-down TEAM=lab-team-07
```
Terraform notices the VM is already gone and removes the rest. Ends with `RESULT: CLEAN`.

## 2. A team is still connected to its database (DROP would normally fail)
```bash
PGPASSWORD=$(cat .state/lab-team-07/db_password) psql -h $PG_HOST -U lab_team_07 -d lab_team_07 -c 'select pg_sleep(600)' &
make team-down TEAM=lab-team-07
```
Without handling, Postgres says "database is being accessed by other users". The role terminates the session first, then drops. CLEAN.

## 3. A team left a running job in its Nomad namespace
```bash
NOMAD_NAMESPACE=lab-team-07 NOMAD_TOKEN=$(cat .state/lab-team-07/nomad-token) nomad job init -short && \
NOMAD_NAMESPACE=lab-team-07 NOMAD_TOKEN=$(cat .state/lab-team-07/nomad-token) nomad job run example.nomad.hcl
make team-down TEAM=lab-team-07
```
Without the purge step Nomad refuses to delete a namespace with live jobs. `team-down` purges the job, then Terraform removes the namespace. CLEAN.

## 4. A team uploaded files to its bucket
```bash
echo hi | aws --endpoint-url $S3_ENDPOINT_URL s3 cp - s3://lab-team-07-bucket/hello.txt
make team-down TEAM=lab-team-07
```
A plain bucket delete would fail on a non-empty bucket; the role uses `--force`. CLEAN.

## 5. team-up fails halfway (break the DB host on purpose)
```bash
sed -i 's/^PG_HOST=.*/PG_HOST=203.0.113.1/' config.env      # unreachable address (remember the old value)
make team-up TEAM=lab-team-07                               # fails during Ansible; VM and Nomad objects already exist
# restore the correct PG_HOST in config.env, then:
make team-down TEAM=lab-team-07
```
`team-down` removes the half-built team. CLEAN.

## 6. The check script really catches leftovers
After a successful `make team-down TEAM=lab-team-07`, create a stray object named after the team:
```bash
aws --endpoint-url $S3_ENDPOINT_URL s3 mb s3://lab-team-07-bucket
make team-check TEAM=lab-team-07
```
It reports `FAIL bucket lab-team-07-bucket: still present` and exits 1. Run `make team-down TEAM=lab-team-07` again; it removes the
stray bucket and the check passes.

## 7. Unreachable system is a failure, not a pass
Stop MinIO (or break `S3_ENDPOINT_URL`) and run `make team-check TEAM=lab-team-07`: it reports
`FAIL bucket ...: could not query` rather than claiming CLEAN.

## Record for the mentor
Paste the terminal output of scenarios 1-5 plus `make test-cycle` into your weekly check-in or the PR description.

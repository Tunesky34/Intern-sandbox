#!/usr/bin/env bash
# Week-4 acceptance test: create and destroy 3 teams in a row, then 3 at once, checking for leftovers each time.
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
TEAMS=(lab-team-01 lab-team-02 lab-team-03)

log "Phase 1: one team at a time (up -> down -> clean?)"
for t in "${TEAMS[@]}"; do
  "$ROOT/scripts/team-up.sh" "$t"
  "$ROOT/scripts/team-down.sh" "$t"      # team-down runs check-leftovers and fails if anything is left
done

log "Phase 2: all three at once (proves teams do not interfere with each other)"
for t in "${TEAMS[@]}"; do "$ROOT/scripts/team-up.sh" "$t"; done
for t in "${TEAMS[@]}"; do "$ROOT/scripts/team-down.sh" "$t"; done

log "PASS: 3 teams created and destroyed twice over with no leftovers"

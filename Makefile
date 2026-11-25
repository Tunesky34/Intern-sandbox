SHELL := /bin/bash
.DEFAULT_GOAL := help
TEAM ?=

.PHONY: help setup team-up team-down team-check test-cycle lint

help: ## Show this help
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'
	@echo; echo "  Example: make team-up TEAM=lab-team-03"

setup: ## One-time: check tools, install Ansible collections, terraform init, create config.env
	./scripts/setup.sh

team-up: ## Create a team's VM, network, Nomad namespace+ACL, WireGuard peer, DB and bucket
	./scripts/team-up.sh $(TEAM)

team-down: ## Remove everything for a team, then run the leftover check
	./scripts/team-down.sh $(TEAM)

team-check: ## Read-only: verify nothing is left behind for TEAM
	./scripts/check-leftovers.sh $(TEAM)

test-cycle: ## Create+destroy lab-team-01..03 in a row, checking for leftovers each time
	./scripts/test-cycle.sh

lint: ## shellcheck, terraform fmt/validate, ansible syntax check (whatever is installed)
	./scripts/lint.sh

.PHONY: help test install

test: ## run the unit, integration and functional tiers (never live); a unit failure or an empty tier stops it
	@rc=0; for tier in unit integration functional; do for t in tests/$$tier/*.sh; do [ -f "$$t" ] || { echo "== no test in tests/$$tier"; exit 1; }; echo "== $$t"; bash "$$t" || { echo "== $$t FAILED"; rc=1; }; done; if [ $$tier = unit ] && [ $$rc != 0 ]; then echo "== the unit tier failed: the other tiers were not run"; exit 1; fi; done; exit $$rc

help: ## list the targets
	@awk -F':.*## ' '/^[a-z-]+:.*## / { printf "%-14s%s\n", $$1, $$2 }' $(MAKEFILE_LIST)

install: ## install tackroom into ~/.local (FORCE=1 replaces another ~/.local/bin/tackroom)
	@./install.sh $(if $(filter 1,$(FORCE)),--force)

-include dev.mk

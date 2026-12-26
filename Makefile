.PHONY: check verify-api-e2e verify-batch-e2e

check:
	./check.sh

verify-api-e2e:
	./scripts/verify-api-clients-e2e.sh

verify-batch-e2e:
	./scripts/verify-batch-e2e.sh

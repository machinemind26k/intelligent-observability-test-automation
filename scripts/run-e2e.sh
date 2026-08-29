#!/usr/bin/env bash
set -euo pipefail
TEST_NAMESPACE=${TEST_NAMESPACE:-observability-test}
for command in kubectl; do command -v "$command" >/dev/null || { echo "missing $command" >&2; exit 1; }; done
kubectl -n "$TEST_NAMESPACE" rollout status deployment/metrics-workload --timeout=180s
kubectl -n "$TEST_NAMESPACE" rollout status daemonset/test-agent --timeout=300s
kubectl -n "$TEST_NAMESPACE" logs daemonset/test-agent --tail=100 | tee /tmp/test-agent.log
if grep -Eiq 'error|failed|tls.*error' /tmp/test-agent.log; then echo 'collector reported an error'; exit 1; fi
echo 'Agent and synthetic workload are running. Query the tenant-scoped metric catalog/Grafana next.'

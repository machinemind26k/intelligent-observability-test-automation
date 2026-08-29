#!/usr/bin/env bash
set -euo pipefail
TEST_NAMESPACE=${TEST_NAMESPACE:-observability-test}
AGENT_KUBECONTEXT=${AGENT_KUBECONTEXT:?Set AGENT_KUBECONTEXT to the isolated agent-test EKS context}
for command in kubectl; do command -v "$command" >/dev/null || { echo "missing $command" >&2; exit 1; }; done
kubectl --context "$AGENT_KUBECONTEXT" -n "$TEST_NAMESPACE" rollout status deployment/metrics-workload --timeout=180s
kubectl --context "$AGENT_KUBECONTEXT" -n "$TEST_NAMESPACE" rollout status daemonset/test-agent --timeout=300s
kubectl --context "$AGENT_KUBECONTEXT" -n "$TEST_NAMESPACE" logs daemonset/test-agent --tail=100 | tee /tmp/test-agent.log
if grep -Eiq 'error|failed|tls.*error' /tmp/test-agent.log; then echo 'collector reported an error'; exit 1; fi
echo 'Agent and synthetic workload are running. Query the tenant-scoped metric catalog/Grafana next.'

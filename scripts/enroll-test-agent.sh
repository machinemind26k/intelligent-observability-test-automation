#!/usr/bin/env bash
set -euo pipefail

NAMESPACE=${NAMESPACE:-intelligent-observability}
TEST_NAMESPACE=${TEST_NAMESPACE:-observability-test}
PLATFORM_KUBECONTEXT=${PLATFORM_KUBECONTEXT:?Set PLATFORM_KUBECONTEXT to the platform EKS context}
AGENT_KUBECONTEXT=${AGENT_KUBECONTEXT:?Set AGENT_KUBECONTEXT to the isolated agent-test EKS context}
ACCOUNT_ID=${ACCOUNT_ID:-test-acme}
SITE_ID=${SITE_ID:-test-site-a}
AGENT_ID=${AGENT_ID:-test-k8s-agent}
CONTROL_PLANE_API_KEY=${CONTROL_PLANE_API_KEY:?Set CONTROL_PLANE_API_KEY}
AGENT_CA_FILE=${AGENT_CA_FILE:?Set AGENT_CA_FILE to the OTLP gateway agent CA PEM}

for command in kubectl curl openssl jq; do command -v "$command" >/dev/null || { echo "missing $command" >&2; exit 1; }; done

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"; kill ${PORT_FORWARD_PID:-0} 2>/dev/null || true' EXIT
kubectl --context "$PLATFORM_KUBECONTEXT" -n "$NAMESPACE" port-forward svc/control-plane 18080:8080 >"$TEMP_DIR/port-forward.log" 2>&1 &
PORT_FORWARD_PID=$!
sleep 2
API=http://127.0.0.1:18080
AUTH="Authorization: Bearer $CONTROL_PLANE_API_KEY"

curl --fail-with-body -sS -X POST "$API/v1/accounts" -H "$AUTH" -H 'Content-Type: application/json' -d "{\"ID\":\"$ACCOUNT_ID\"}" || true
curl --fail-with-body -sS -X POST "$API/v1/sites" -H "$AUTH" -H 'Content-Type: application/json' -d "{\"Account\":\"$ACCOUNT_ID\",\"Site\":\"$SITE_ID\"}" || true
TOKEN=$(curl --fail-with-body -sS -X POST "$API/v1/enrollment-tokens" -H "$AUTH" -H 'Content-Type: application/json' -d "{\"Account\":\"$ACCOUNT_ID\",\"Site\":\"$SITE_ID\",\"Agent\":\"$AGENT_ID\",\"TTLMinutes\":30}" | jq -r .token)
openssl req -newkey rsa:2048 -nodes -subj "/CN=$AGENT_ID" -keyout "$TEMP_DIR/agent.key" -out "$TEMP_DIR/agent.csr"
CERT=$(curl --fail-with-body -sS -X POST "$API/v1/enroll" -H 'Content-Type: application/json' -d "$(jq -n --arg token "$TOKEN" --arg csr "$(cat "$TEMP_DIR/agent.csr")" '{Token:$token,CSR:$csr}')" | jq -r .certificate)
printf '%s\n' "$CERT" >"$TEMP_DIR/agent.crt"
kubectl --context "$AGENT_KUBECONTEXT" -n "$TEST_NAMESPACE" create secret generic test-agent-mtls --from-file=tls.crt="$TEMP_DIR/agent.crt" --from-file=tls.key="$TEMP_DIR/agent.key" --from-file=ca.crt="$AGENT_CA_FILE" --dry-run=client -o yaml | kubectl --context "$AGENT_KUBECONTEXT" apply -f -
echo "Enrolled $ACCOUNT_ID/$SITE_ID/$AGENT_ID and created $TEST_NAMESPACE/test-agent-mtls"

#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
AWS_REGION=${AWS_REGION:?Set AWS_REGION}
PLATFORM_CLUSTER_NAME=${PLATFORM_CLUSTER_NAME:?Set PLATFORM_CLUSTER_NAME}
PLATFORM_OTLP_ENDPOINT=${PLATFORM_OTLP_ENDPOINT:?Set PLATFORM_OTLP_ENDPOINT, for example otlp.test.example.com:4317}
COLLECTOR_IMAGE=${COLLECTOR_IMAGE:?Set COLLECTOR_IMAGE}
CONTROL_PLANE_API_KEY=${CONTROL_PLANE_API_KEY:?Set CONTROL_PLANE_API_KEY}
AGENT_CA_FILE=${AGENT_CA_FILE:?Set AGENT_CA_FILE}

for command in aws terraform kubectl kustomize; do command -v "$command" >/dev/null || { echo "missing $command" >&2; exit 1; }; done
terraform -chdir="$ROOT_DIR/terraform" init
terraform -chdir="$ROOT_DIR/terraform" apply -auto-approve

AGENT_CLUSTER_NAME=$(terraform -chdir="$ROOT_DIR/terraform" output -raw cluster_name)
aws eks update-kubeconfig --region "$AWS_REGION" --name "$PLATFORM_CLUSTER_NAME"
aws eks update-kubeconfig --region "$AWS_REGION" --name "$AGENT_CLUSTER_NAME"
PLATFORM_KUBECONTEXT=$(kubectl config get-contexts -o name | grep "/$PLATFORM_CLUSTER_NAME$" | head -1)
AGENT_KUBECONTEXT=$(kubectl config get-contexts -o name | grep "/$AGENT_CLUSTER_NAME$" | head -1)
test -n "$PLATFORM_KUBECONTEXT" && test -n "$AGENT_KUBECONTEXT"

kubectl --context "$AGENT_KUBECONTEXT" apply -f "$ROOT_DIR/manifests/namespace.yaml"
PLATFORM_KUBECONTEXT="$PLATFORM_KUBECONTEXT" AGENT_KUBECONTEXT="$AGENT_KUBECONTEXT" CONTROL_PLANE_API_KEY="$CONTROL_PLANE_API_KEY" AGENT_CA_FILE="$AGENT_CA_FILE" "$ROOT_DIR/scripts/enroll-test-agent.sh"

STAGING_DIR=$(mktemp -d)
trap 'rm -rf "$STAGING_DIR"' EXIT
cp -R "$ROOT_DIR/manifests/." "$STAGING_DIR"
cd "$STAGING_DIR"
kustomize edit set image REPLACE_WITH_COLLECTOR_IMAGE="$COLLECTOR_IMAGE"
sed -i.bak "s|REPLACE_WITH_PLATFORM_OTLP_ENDPOINT|$PLATFORM_OTLP_ENDPOINT|" collector.yaml
rm collector.yaml.bak
kubectl --context "$AGENT_KUBECONTEXT" apply -k "$STAGING_DIR"
AGENT_KUBECONTEXT="$AGENT_KUBECONTEXT" "$ROOT_DIR/scripts/run-e2e.sh"
echo "Isolated agent test cluster deployed: $AGENT_CLUSTER_NAME"

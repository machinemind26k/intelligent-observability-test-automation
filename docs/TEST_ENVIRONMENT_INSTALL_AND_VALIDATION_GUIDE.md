# Test environment installation and validation guide

Use this guide after the Intelligent Observability Platform is running on EKS. It creates a separate VPC and `agent-test` EKS cluster, deploys synthetic workloads and an Intelligent Collector DaemonSet there, enrols a test agent through the platform control plane, and validates cross-cluster mTLS telemetry export.

## 1. Prerequisites

You need:

- A healthy, separate platform EKS deployment in namespace `intelligent-observability`.
- `kubectl`, `kustomize`, `curl`, `openssl`, and `jq` installed locally.
- Access to the platform cluster with permissions to create a namespace, ConfigMap, Secret, DaemonSet, Deployment, Service, and CronJob.
- A container image for Intelligent Collector that contains the `hostmetrics`, `prometheus`, `filelog`, `otlp`, and `file_storage` components.
- The control-plane administrator API key and the agent CA PEM that the OTLP gateway trusts.

Confirm the platform cluster is healthy before creating the agent-test cluster:

```sh
kubectl config current-context
kubectl get nodes
kubectl get pods -n intelligent-observability
```

The following platform services must be running before testing:

```sh
kubectl rollout status deployment/control-plane -n intelligent-observability --timeout=300s
kubectl rollout status deployment/otlp-gateway -n intelligent-observability --timeout=300s
kubectl rollout status deployment/normalizer -n intelligent-observability --timeout=300s
kubectl rollout status deployment/metrics-writer -n intelligent-observability --timeout=300s
kubectl rollout status deployment/logs-writer -n intelligent-observability --timeout=300s
```

## 2. Configure the isolated agent-test Terraform environment

Run from the test-automation repository:

```sh
cd "/Users/anupamdivesh/Documents/Observability Platform/intelligent-observability-test-automation"
cp terraform/terraform.tfvars.example terraform/terraform.tfvars

terraform -chdir=terraform init
terraform -chdir=terraform validate
terraform -chdir=terraform plan
```

Review the plan. It must create a distinct VPC and EKS cluster named `intelligent-observability-agent-test` by default. It must not alter the platform cluster or its VPC.

## 3. Set test values

```sh
cd "/Users/anupamdivesh/Documents/Observability Platform/intelligent-observability-test-automation"

export TEST_NAMESPACE=observability-test
export ACCOUNT_ID=test-acme
export SITE_ID=test-site-a
export AGENT_ID=test-k8s-agent
export COLLECTOR_IMAGE=<account-id>.dkr.ecr.<region>.amazonaws.com/intelligent-collector:<immutable-tag>
export CONTROL_PLANE_API_KEY=<control-plane-admin-api-key>
export AGENT_CA_FILE=/absolute/path/to/agent-ca.crt
export AWS_REGION=ap-south-1
export PLATFORM_CLUSTER_NAME=intelligent-observability-dev
export PLATFORM_OTLP_ENDPOINT=otlp.test.example.com:4317
```

The test IDs deliberately identify a synthetic tenant. Do not reuse a customer Account or Site ID. `AGENT_CA_FILE` must be the same CA certificate stored in the platform’s `otlp-gateway-agent-mtls` Secret as `ca.crt`. `PLATFORM_OTLP_ENDPOINT` must be the platform NLB DNS name (or Route 53 alias) and its certificate must contain that name as a SAN.

If you are an authorized platform operator and need to retrieve the test CA from the cluster:

```sh
kubectl -n intelligent-observability get secret otlp-gateway-agent-mtls \
  -o jsonpath='{.data.ca\.crt}' | base64 --decode > /tmp/agent-ca.crt
export AGENT_CA_FILE=/tmp/agent-ca.crt
```

Keep the file protected and delete it from the workstation after use.

## 4. Validate the repository before deployment

These checks do not change the cluster:

```sh
bash -n scripts/enroll-test-agent.sh
bash -n scripts/run-e2e.sh
kubectl kustomize manifests >/tmp/observability-test.yaml
```

Review the rendered image placeholder before continuing. It will be replaced in the next step.

## 5. Create the independent cluster, enroll the agent, and deploy test workloads

Run the one-command isolated deployment:

```sh
./scripts/deploy-isolated-agent-test.sh
```

The script performs these actions:

1. Runs Terraform to create an isolated VPC and agent-test EKS cluster.
2. Fetches kubeconfig contexts for the platform cluster and the agent-test cluster.
3. Creates `observability-test` only in the agent-test cluster.
4. Opens a port-forward only to the platform control plane, creates the test Account/Site/enrollment token, and submits an agent CSR.
5. Writes the issued certificate only to `agent-test/observability-test` as `test-agent-mtls`.
6. Deploys the synthetic workload and Collector DaemonSet only to the agent-test cluster.
7. Runs the smoke test against agent-test pods.

The expected agent certificate identity is:

```text
spiffe://intelligent-observability/account/test-acme/site/test-site-a/agent/test-k8s-agent
```

This deployment creates:

- `metrics-workload`: two BusyBox exporter pods exposing Prometheus metrics.
- `log-generator`: a CronJob that emits synthetic log lines every two minutes.
- `test-agent`: a DaemonSet that collects host, workload, and test-namespace log telemetry and exports to the private OTLP gateway over mTLS.

Wait for rollout:

```sh
kubectl -n "$TEST_NAMESPACE" rollout status deployment/metrics-workload --timeout=180s
kubectl -n "$TEST_NAMESPACE" rollout status daemonset/test-agent --timeout=300s
kubectl -n "$TEST_NAMESPACE" get pods -o wide
```

## 6. Run the automated smoke test again if required

```sh
export AGENT_KUBECONTEXT=$(kubectl config get-contexts -o name | grep '/intelligent-observability-agent-test$' | head -1)
TEST_NAMESPACE="$TEST_NAMESPACE" AGENT_KUBECONTEXT="$AGENT_KUBECONTEXT" ./scripts/run-e2e.sh
```

The smoke test validates workload and DaemonSet readiness, prints recent Collector logs, and fails if it finds common export, TLS, or collector error messages.

Inspect the full telemetry path when it fails:

```sh
kubectl -n "$TEST_NAMESPACE" logs daemonset/test-agent --tail=200
kubectl -n intelligent-observability logs deployment/otlp-gateway --tail=200
kubectl -n intelligent-observability logs deployment/normalizer --tail=200
kubectl -n intelligent-observability logs deployment/metrics-writer --tail=200
kubectl -n intelligent-observability logs deployment/logs-writer --tail=200
```

## 7. Validate in Grafana and tenant isolation

Open the deployed Grafana URL with a user token/identity scoped to `test-acme` and `test-site-a`.

1. Select `test-site-a` in the site variable.
2. Confirm host metrics such as CPU, memory, disk, and network appear within two collection intervals.
3. Query the metric catalog and confirm synthetic workload metrics are listed for the test tenant.
4. Query logs for namespace `observability-test` and confirm `test-log` records appear.
5. Use a second user scoped to another account and confirm it cannot select or query `test-acme`.

The current test scripts prove agent startup and ingestion-path behavior. The Grafana query is a required operator acceptance check until a backend query assertion is added to automation.

## 8. Troubleshooting

| Problem | Check | Correction |
| --- | --- | --- |
| Enrollment returns 401 | API key and port-forward logs | Use the current `control-plane-api` key and confirm administrator authorization. |
| Enrollment returns 400 | Account/Site/Agent values | Use unique IDs or inspect control-plane logs for malformed CSR/token details. |
| DaemonSet pods do not schedule | `kubectl describe daemonset test-agent` | Check node taints, hostPath policy, and security admission rules. |
| Gateway TLS error | Test-agent log and CA/certificate | Ensure `AGENT_CA_FILE` is the gateway trust CA and re-enroll the agent. |
| Metrics absent | Gateway/normalizer/writer logs | Check Kafka health, writer backend configuration, and Mimir status. |
| Logs absent | Test-agent filelog path and CronJob output | Verify `/var/log/pods` mount access and wait for the CronJob to run. |
| Cross-tenant query succeeds | Proxy/Grafana identity configuration | Stop testing and correct OIDC claims/proxy enforcement before any customer onboarding. |

## 9. Cleanup

This removes only synthetic test resources. It does not remove the platform or AWS infrastructure.

```sh
kubectl delete -k manifests --ignore-not-found
kubectl delete namespace "$TEST_NAMESPACE" --ignore-not-found
```

Revoke the synthetic agent after testing:

```sh
kubectl -n intelligent-observability port-forward svc/control-plane 18080:8080
curl -X POST http://127.0.0.1:18080/v1/agents/revoke \
  -H "Authorization: Bearer $CONTROL_PLANE_API_KEY" \
  -H 'Content-Type: application/json' \
  -d "{\"Account\":\"$ACCOUNT_ID\",\"Site\":\"$SITE_ID\",\"Agent\":\"$AGENT_ID\"}"
```

Delete the temporary CA file and any local generated material. Do not delete test audit records unless the environment’s data-retention policy explicitly permits it.

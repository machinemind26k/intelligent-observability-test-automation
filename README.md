# Intelligent Observability Test Automation

Deploys a synthetic multi-tenant integration workload and Intelligent Collector DaemonSet to an existing EKS platform cluster. It validates the real telemetry path rather than only testing platform pods.

Use the complete [test environment installation and validation guide](docs/TEST_ENVIRONMENT_INSTALL_AND_VALIDATION_GUIDE.md) for prerequisites, enrollment, deployment, Grafana checks, troubleshooting, and cleanup.

## What it creates

- `observability-test` namespace with a Prometheus metrics workload and recurring log generator.
- A host-aware OpenTelemetry Collector DaemonSet that collects host metrics, sample workload metrics, and test namespace logs.
- An Account/Site/Agent enrollment flow that obtains an mTLS client certificate from the platform control plane.
- A smoke test that waits for workloads and fails on collector TLS/export errors.

## Run

```sh
export COLLECTOR_IMAGE=<your ECR collector image>
export CONTROL_PLANE_API_KEY=<platform admin api key>
export AGENT_CA_FILE=/absolute/path/to/agent-ca.crt

kubectl apply -f manifests/namespace.yaml
./scripts/enroll-test-agent.sh
cd manifests && kustomize edit set image REPLACE_WITH_COLLECTOR_IMAGE="$COLLECTOR_IMAGE" && cd ..
kubectl apply -k manifests
./scripts/run-e2e.sh
```

Run against a dedicated EKS test cluster or a strictly isolated test namespace. Do not use the test account IDs, bootstrap credentials, or host-mounted DaemonSet in production.

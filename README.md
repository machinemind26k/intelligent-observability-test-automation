# Intelligent Observability Test Automation

Deploys a synthetic multi-tenant integration workload and Intelligent Collector DaemonSet to an **independent agent-test EKS cluster**. It validates the real cross-cluster telemetry path rather than only testing platform pods.

Use the complete [test environment installation and validation guide](docs/TEST_ENVIRONMENT_INSTALL_AND_VALIDATION_GUIDE.md) for prerequisites, enrollment, deployment, Grafana checks, troubleshooting, and cleanup.

## What it creates

- `observability-test` namespace with a Prometheus metrics workload and recurring log generator.
- Terraform creates a separate VPC and `agent-test` EKS cluster; it does not share the platform EKS cluster or its nodes.
- A host-aware OpenTelemetry Collector DaemonSet that collects host metrics, sample workload metrics, and test namespace logs.
- An Account/Site/Agent enrollment flow that obtains an mTLS client certificate from the platform control plane.
- A smoke test that waits for workloads and fails on collector TLS/export errors.

## Isolated cluster deployment

```sh
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
export AWS_REGION=ap-south-1
export PLATFORM_CLUSTER_NAME=intelligent-observability-dev
export PLATFORM_OTLP_ENDPOINT=otlp.test.example.com:4317
export COLLECTOR_IMAGE=<your ECR collector image>
export CONTROL_PLANE_API_KEY=<platform admin api key>
export AGENT_CA_FILE=/absolute/path/to/agent-ca.crt

./scripts/deploy-isolated-agent-test.sh
```

The platform OTLP endpoint must resolve/reach the platform NLB from the agent-test VPC and present a certificate matching the endpoint DNS name. Do not use the test account IDs, bootstrap credentials, or host-mounted DaemonSet in production.

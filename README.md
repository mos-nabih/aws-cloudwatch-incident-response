# Checkout Service Observability

Checkout API deployed on AWS with structured JSON logging, custom business metrics, CloudWatch dashboards, alarms, SNS notifications, and a documented latency incident.

The goal of this project is observability, not application complexity. The service is intentionally small so the monitoring, alerting, and incident response work are easy to inspect.

## Architecture

```text
Client / traffic generator
        |
        v
Application Load Balancer
        |
        +--> AWS/ApplicationELB metrics
        |
        v
EC2 instance
  - FastAPI checkout service
  - systemd service
  - CloudWatch Agent
        |
        +--> structured JSON logs -> CloudWatch Logs
        +--> custom checkout metrics -> CloudWatch Metrics
        +--> host metrics -> CloudWatch Metrics
        |
        v
CloudWatch Dashboard + CloudWatch Alarms -> SNS Email
```

Terraform manages the EC2 instance, ALB, security groups, IAM role, CloudWatch log group, dashboard, alarms, and SNS topic.

## What Is Included

| Area | Implementation |
| --- | --- |
| Workload | FastAPI checkout service on EC2 behind an Application Load Balancer |
| Logging | Structured JSON request logs with correlation IDs |
| Log shipping | CloudWatch Agent sends app logs to `/checkout-service/app` |
| Standard metrics | ALB request count, latency, HTTP status codes, target health |
| Custom metrics | Checkout started, succeeded, failed, payment declined, checkout value |
| Dashboard | CloudWatch dashboard with RED/USE views and business metrics |
| Alerting | CloudWatch alarms with SNS email notifications |
| Incident | Payment-provider latency in checkout path, diagnosed with RED/USE |

## Repository Structure

```text
app/             FastAPI app, requirements, deployment helper
config/          CloudWatch dashboard, alarms, and agent config
docs/            Deployment guide, dashboard guide, runbook
infra/           Terraform infrastructure
presentation/    HTML/PDF slides and demo script
scripts/         Traffic generator and repeatable incident runner
screenshots/     Final screenshots and incident data for submission
```

## API Endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET /health` | Health check used by the ALB target group |
| `POST /checkout` | Normal checkout payment path |
| `POST /checkout/simulate-latency` | Controlled slow payment-provider path for incident testing |
| `POST /checkout/simulate-error` | Controlled 500 error path |
| `POST /checkout/simulate-cpu` | Controlled CPU load path |

## Deploy

1. Configure AWS credentials.
2. Update `infra/terraform.tfvars` with region, key pair, alert email, and allowed CIDRs.
3. Deploy:

```bash
cd infra
terraform init
terraform apply
```

4. Confirm the SNS email subscription.
5. Use the `service_url` Terraform output for all traffic generation.

## Test Traffic

Generate baseline checkout traffic:

```bash
python3 scripts/generate_traffic.py \
  --url http://ALB_DNS_NAME \
  --scenario normal \
  --requests 50 \
  --sleep 0.5
```

Run the repeatable incident:

```bash
python3 scripts/run_incident.py \
  --url http://ALB_DNS_NAME \
  --baseline-seconds 300 \
  --incident-seconds 120 \
  --recovery-seconds 300 \
  --baseline-concurrency 2 \
  --incident-concurrency 8 \
  --baseline-interval 0.5 \
  --incident-interval 0 \
  --timeout 10
```

Destroy when finished:

```bash
cd infra
terraform destroy
```

## Key Screenshots

### CloudWatch Dashboard

![CloudWatch dashboard overview](screenshots/incident-screenshots/dashbaord-dark.png)

### Golden Signals

![Golden signals dashboard section](screenshots/incident-screenshots/golden-signals-dark.png)

### Incident Latency Spike

![Incident dashboard latency spike](screenshots/incident-screenshots/dashbaord-dark.png)

### Logs Investigation

![CloudWatch Logs Insights latency query](screenshots/incident-screenshots/logs-dark.png)

### Resource Utilization

![Resource utilization dashboard section](screenshots/incident-screenshots/resource-utilization-dark.png)

### Alarm Evidence

![High latency alarm graph](screenshots/incident-screenshots/alarm-high-latency-triggered.png)

### Business Metrics Snapshot

![Business metrics payment declines](screenshots/incident-screenshots/buisness-metric-dark.png)

### Business Metrics

CloudWatch business metrics stayed available during the incident and give a second view of customer-facing health beyond infrastructure metrics.

## Incident Summary

On **2026-05-29 from 12:26:37 to 12:38:41 UTC**, the service ran a controlled baseline -> latency spike -> recovery test. During the spike, checkout requests hit the slow payment-provider path, 327 requests still returned `200`, and 18 client requests timed out while waiting on the degraded path.

CloudWatch detected the issue:

- ALB p95 `TargetResponseTime` reached `2.079s` at `12:31 UTC`, `2.094s` at `12:32 UTC`, and `2.130s` at `12:33 UTC`.
- `checkout-service-HighLatencyWarning` entered `ALARM` at `2026-05-29 12:35:08 UTC` and returned to `OK` at `12:37:08 UTC`.
- Logs Insights showed `/checkout/simulate-latency` requests with about `2035ms` to `2098ms` latency.
- EC2 CPU, memory, disk, and target health stayed normal, so the issue was not host saturation.

The incident runner observed a higher p95 of `10110.44ms` because the degraded spike also produced 18 client-side timeouts, so client-observed latency was worse than the ALB latency metric for completed responses.

Root cause: slow payment-provider behavior in the checkout path.

Immediate mitigation: fail over to the backup checkout path or disable the degraded payment-provider integration.

Long-term fixes: provider timeouts, provider specific latency alerts, fallback routing, and performance tests before release.

## Documentation

| File | Purpose |
| --- | --- |
| [ARCHITECTURE.md](ARCHITECTURE.md) | System design, components, data flow |
| [INSTRUMENTATION.md](INSTRUMENTATION.md) | Logs, correlation IDs, standard and custom metrics |
| [MONITORING.md](MONITORING.md) | Dashboard design, RED/USE approach |
| [ALERTING.md](ALERTING.md) | Alarm thresholds and response procedures |
| [INCIDENTS.md](INCIDENTS.md) | Incident timeline, RCA, screenshots, lessons learned |
| [docs/runbook.md](docs/runbook.md) | Operational troubleshooting steps |
| [docs/dashboard-guide.md](docs/dashboard-guide.md) | How to read the dashboard |
| [docs/deployment.md](docs/deployment.md) | Deployment and cleanup instructions |

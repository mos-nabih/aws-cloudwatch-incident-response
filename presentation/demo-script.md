# Demo Script

## 1. Architecture

Show the architecture diagram in `ARCHITECTURE.md`. Explain that one EC2 instance runs the FastAPI app, CloudWatch Agent ships logs and host metrics, and the app publishes custom metrics directly.

## 2. Dashboard

Open the CloudWatch dashboard and show:

- Request count
- Error count
- Latency
- CPU
- Checkout funnel and checkout value metrics

Generate a full incident timeline:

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

This creates five minutes of baseline checkout traffic, a sudden latency spike, and five minutes of recovery traffic. It also writes `incident-data/latest-incident-run.json`.

For the latest rerun on 2026-05-29:

- Baseline before: 802 requests, p95 `272.16ms`
- Incident spike: 345 requests, `327` successful responses, `18` client timeouts, p95 `10110.44ms`
- Baseline after: 786 requests, `785` successful responses, `1` client timeout, p95 `273.59ms`

## 3. Incident Review

Use the dashboard to show the ALB p95 latency spike, then use Logs Insights to find the controlled slow checkout path entries with high `latency_ms` values.

Explain the investigation with RED/USE:

- RED showed ALB p95 rose above 2 seconds while the incident runner observed even worse client latency because some requests timed out.
- USE showed CPU, memory, disk, and target health were normal.
- That pointed to a slow checkout dependency/payment-provider path instead of host saturation.

## 4. Alerting

Show CloudWatch alarms and SNS email notification.

## 5. Learnings

Explain how logs, metrics, dashboards, and alarms worked together to diagnose the issue.

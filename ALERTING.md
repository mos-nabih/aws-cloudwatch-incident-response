# Alerting

## Strategy

The alerting setup uses simple warning and critical thresholds. Alarms send notifications through SNS email.

| Alarm | Severity | Threshold | Rationale |
| --- | --- | --- | --- |
| HighLatencyWarning | Warning | ALB p95 target response time > 1 second for 2 periods | Users are likely noticing slowness |
| HighErrorRateCritical | Critical | ALB target 5XX errors >= 5 in 5 minutes | Indicates active user-facing failures |
| HighCPUWarning | Warning | CPU > 70% for one 5-minute period | Early signal of host saturation; works with basic EC2 monitoring, and becomes sharper if detailed monitoring is enabled temporarily |

## Response Procedures

### HighLatencyWarning

1. Open the dashboard.
2. Compare latency with request count and CPU.
3. Check logs for slow request warnings.
4. Identify the affected endpoint.
5. Scale, optimize, or roll back depending on cause.

### HighErrorRateCritical

1. Open CloudWatch Logs Insights.
2. Filter logs where `level = "ERROR"`.
3. Group errors by `path` and `status_code`.
4. Check recent deploys or failure injection activity.
5. Mitigate by rollback, config fix, or disabling the failing path.

### HighCPUWarning

1. Check CPU with request count and latency.
2. Confirm whether `/checkout/simulate-cpu` or load testing is running.
3. Stop the source of load if accidental.
4. Consider scaling instance size or moving to ECS/Auto Scaling for production.

## Notification Path

Alarms publish to the `checkout-service-alerts` SNS topic. The email subscription must be confirmed after `terraform apply`; otherwise alarms can change state without delivering email.

## Threshold Notes

- The latency alarm uses p95 ALB target response time because the incident is user-facing slowness, not a host-only symptom.
- The 5xx alarm is critical because server errors indicate failed checkouts rather than slow but successful requests.
- The CPU alarm is warning-level because CPU alone does not prove user impact; it becomes meaningful when correlated with latency, errors, or target health.

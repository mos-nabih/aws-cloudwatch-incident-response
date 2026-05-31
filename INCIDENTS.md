# Incident Summary

This project uses one focused incident: payment provider latency in the checkout path. The incident was reproduced with a controlled baseline -> spike -> recovery traffic pattern, then verified with CloudWatch metrics, CloudWatch alarm history, and CloudWatch Logs Insights.

## Incident 1: Checkout Latency

| Field | Details |
| --- | --- |
| Date/time | 2026-05-29 12:26:37-12:38:41 UTC |
| Service URL | `http://checkout-service-237577303.us-east-1.elb.amazonaws.com` |
| Incident trigger | `POST /checkout/simulate-latency?seconds=2` |
| Detection | `checkout-service-HighLatencyWarning` entered `ALARM` at 2026-05-29 12:35:08 UTC |
| Recovery | Alarm returned to `OK` at 2026-05-29 12:37:08 UTC |
| Impact | 327 slow successful checkout requests and 18 client timeouts during the spike |
| Root cause | Payment provider latency in the checkout path |
| Immediate fix | Temporarily disable the degraded payment provider integration and fail over to the backup checkout path |
| Long-term fix | Add provider timeouts, payment provider latency alerts, fallback routing, and performance tests before release |

## Traffic Pattern

The incident was generated with [scripts/run_incident.py](scripts/run_incident.py), which records exact UTC timestamps and writes the result to `incident-data/latest-incident-run.json`.

```bash
python3 scripts/run_incident.py \
  --url http://checkout-service-237577303.us-east-1.elb.amazonaws.com \
  --baseline-seconds 300 \
  --incident-seconds 120 \
  --recovery-seconds 300 \
  --baseline-concurrency 2 \
  --incident-concurrency 8 \
  --baseline-interval 0.5 \
  --incident-interval 0 \
  --timeout 10
```

| Phase | Time window UTC | Requests | Statuses | Client p95 |
| --- | --- | ---: | --- | ---: |
| Baseline before | 12:26:37-12:31:38 | 802 | `200`: 802 | 272.16 ms |
| Incident spike | 12:31:38-12:33:40 | 345 | `200`: 327, timeout/client error: 18 | 10110.44 ms |
| Baseline after | 12:33:40-12:38:41 | 786 | `200`: 785, timeout/client error: 1 | 273.59 ms |

## CloudWatch Timeline

| Time UTC | Observation | Source |
| --- | --- | --- |
| 12:26:37 | Baseline traffic started | Incident runner |
| 12:31:38 | Latency spike started | Incident runner |
| 12:31:00 | ALB p95 `TargetResponseTime` was 2.0792s | CloudWatch metric |
| 12:31:41 | Logs showed `WARNING` rows for `/checkout/simulate-latency` with about 2035-2098ms latency | Logs Insights |
| 12:32:00 | ALB p95 `TargetResponseTime` was 2.0936s | CloudWatch metric |
| 12:33:00 | ALB p95 `TargetResponseTime` was 2.1300s | CloudWatch metric |
| 12:33:40 | Recovery baseline started | Incident runner |
| 12:35:08 | `HighLatencyWarning` changed from `OK` to `ALARM` | CloudWatch alarm history |
| 12:37:08 | `HighLatencyWarning` changed from `ALARM` to `OK` | CloudWatch alarm history |
| 12:38:41 | Recovery baseline ended | Incident runner |

Alarm reason:

```text
Threshold Crossed: 2 datapoints [2.0936028657042858 (29/05/26 12:32:00), 2.079159170042711 (29/05/26 12:31:00)] were greater than the threshold (1.0).
```

Recovery reason:

```text
Threshold Crossed: 1 datapoint [0.04649031634132368 (29/05/26 12:34:00)] was not greater than the threshold (1.0).
```

Example slow request from Logs Insights:

```text
timestamp=2026-05-29T12:31:41.072Z
level=WARNING
correlation_id=c8248feb-670f-4d01-9692-2276649f73eb
method=POST
path=/checkout/simulate-latency
status_code=200
latency_ms=2035.36
```

## Investigation Process

1. Used RED: request traffic was present during baseline, spike, and recovery.
2. Used RED: ALB p95 latency crossed the 1 second alarm threshold during the spike.
3. Used RED: the incident runner p95 reached 10110.44 ms because 18 requests timed out on the client side during the degraded path.
4. Used RED: successful responses still dominated, so this was a latency and timeout incident rather than a broad server-error outage.
5. Used USE: CPU stayed far below the 70% warning threshold, memory was steady around the mid-40% range, disk was steady, and target health remained healthy.
6. Used Logs Insights: structured logs identified `/checkout/simulate-latency` as the slow checkout path and provided correlation IDs for individual requests.

## 5 Whys

| Why? | Answer |
| --- | --- |
| Why did users experience slow checkout? | Checkout requests took too long and some clients timed out waiting for a response. |
| Why did checkout requests take too long? | The checkout path waited on a slow payment provider call before returning. |
| Why did waiting on the payment provider hurt users so much? | The service kept requests open instead of failing fast or routing around the degraded dependency. |
| Why did the service keep waiting instead of failing fast or using a fallback? | Timeout budgets and degraded-provider fallback handling were not implemented for this checkout path. |
| Why were timeout and fallback protections missing? | Observability and alerting were implemented for detection, but resilience controls for downstream dependency latency had not yet been added to the checkout flow. |

## Useful CLI Checks

Get the current Terraform outputs:

```bash
terraform -chdir=infra output
```

Check the alarm history:

```bash
aws cloudwatch describe-alarm-history \
  --alarm-name checkout-service-HighLatencyWarning \
  --history-item-type StateUpdate \
  --start-date 2026-05-29T12:25:00Z \
  --end-date 2026-05-29T12:40:00Z \
  --region us-east-1
```

Check ALB p95 latency:

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/ApplicationELB \
  --metric-name TargetResponseTime \
  --dimensions Name=LoadBalancer,Value=app/checkout-service/fc43e8a421084bf6 Name=TargetGroup,Value=targetgroup/checkout-service/d60b67d1961bddbb \
  --extended-statistics p95 \
  --start-time 2026-05-29T12:25:00Z \
  --end-time 2026-05-29T12:40:00Z \
  --period 60 \
  --region us-east-1
```

Find slow checkout logs:

```sql
fields @timestamp, level, correlation_id, method, path, status_code, latency_ms
| filter path = "/checkout/simulate-latency"
| sort @timestamp asc
| limit 20
```

## Screenshots Captured

| Screenshot or data | File |
| --- | --- |
| Latest incident run data | `incident-data/latest-incident-run.json` |
| Dashboard overview | `screenshots/incident-screenshots/dashbaord-dark.png` |
| Golden signals | `screenshots/incident-screenshots/golden-signals-dark.png` |
| Resource utilization | `screenshots/incident-screenshots/resource-utilization-dark.png` |
| Logs Insights latency query | `screenshots/incident-screenshots/logs-dark.png` |
| High latency alarm graph | `screenshots/incident-screenshots/alarm-high-latency-triggered.png` |
| Business metrics | `screenshots/incident-screenshots/buisness-metric-dark.png` |

### Dashboard Overview

![Dashboard overview](screenshots/incident-screenshots/dashbaord-dark.png)

### Golden Signals

![Golden signals](screenshots/incident-screenshots/golden-signals-dark.png)

### Logs Investigation

![Logs Insights latency query](screenshots/incident-screenshots/logs-dark.png)

### Resource Utilization

![Resource utilization during investigation](screenshots/incident-screenshots/resource-utilization-dark.png)

### Alarm Evidence

![High latency alarm graph](screenshots/incident-screenshots/alarm-high-latency-triggered.png)

### Business Metrics

![Business metrics](screenshots/incident-screenshots/buisness-metric-dark.png)

## Lessons Learned

- Standard ALB metrics are enough to detect user-facing latency, but client-side timing can look worse when requests time out before a response completes.
- Structured logs explain which endpoint caused the latency.
- Correlation IDs make it possible to follow one request through logs.
- RED and USE together separate user-facing symptoms from host saturation.
- A repeatable traffic script makes the incident easy to rerun after destroying and recreating infrastructure.

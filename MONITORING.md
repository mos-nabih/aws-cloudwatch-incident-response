# Monitoring

## Dashboard Design

The CloudWatch dashboard is the primary monitoring interface for the project. It uses the golden signals:

| Signal | CloudWatch metric |
| --- | --- |
| Request rate | `AWS/ApplicationELB/RequestCount` |
| Error rate | `AWS/ApplicationELB/HTTPCode_Target_5XX_Count` |
| Latency | `AWS/ApplicationELB/TargetResponseTime` |
| Saturation | `AWS/EC2 CPUUtilization`, agent memory and disk metrics |

Business metrics from the application appear near the technical signals so service health can be correlated with user impact.

![Golden signals dashboard](screenshots/dashboard-screenshots/07-golden-signals-wide.png)

## RED and USE

The dashboard supports two troubleshooting models:

| Method | Signal | Implementation |
| --- | --- | --- |
| RED | Rate | ALB `RequestCount` |
| RED | Errors | ALB `HTTPCode_Target_5XX_Count` and structured `ERROR` logs |
| RED | Duration | ALB `TargetResponseTime` p95/p99 and app log `latency_ms` |
| USE | Utilization | EC2 CPU, memory used percent, disk used percent |
| USE | Saturation | CPU, memory, disk, and target health trends |
| USE | Errors | Unhealthy targets, 5XX responses, and system/application logs |

For checkout incidents, RED shows whether users are experiencing slow or failed checkouts. USE helps decide whether the issue is host saturation or an application/dependency problem.

## Widget Rationale

| Widget | Purpose |
| --- | --- |
| ALB request and error widgets | Shows traffic and failures together |
| ALB p95 latency | Shows user-facing slowness |
| CPU utilization | Detects host saturation |
| Checkout funnel | Shows started, succeeded, failed, and declined checkouts |
| Checkout value | Shows revenue proxy from successful checkout traffic |

## Troubleshooting Flow

1. Use RED first: check request rate, error rate, and latency.
2. Use USE next: check CPU, memory, disk, and target health for saturation.
3. If RED is bad but USE is normal, investigate the checkout path or a downstream dependency.
4. Use correlation IDs in logs to inspect individual failed or slow requests.
5. Compare checkout business metrics against technical metrics.

# Runbook

## Service Unavailable

1. Check EC2 instance status.
2. SSH to the instance.
3. Check service status:

```bash
sudo systemctl status checkout-service
```

4. Check logs:

```bash
sudo tail -n 100 /opt/checkout-service/logs/app.log
```

5. Check ALB target health in the EC2 console or with:

```bash
aws elbv2 describe-target-health --target-group-arn TARGET_GROUP_ARN --region us-east-1
```

## High Latency

1. Open the dashboard.
2. Compare latency with CPU and request count.
3. Query logs for slow requests.
4. If the slow path is `/checkout/simulate-latency`, stop the incident traffic generator.
5. If this were production, fail over from the degraded payment provider to the backup checkout path.

Useful Logs Insights query:

```sql
fields @timestamp, level, correlation_id, method, path, status_code, latency_ms
| filter latency_ms > 1000
| sort @timestamp desc
| limit 20
```

## High Error Rate

1. Query logs for `ERROR`.
2. Group by `path`.
3. Confirm whether `/checkout/simulate-error` is being called.
4. Roll back or disable the failing endpoint in a real incident.

```sql
fields @timestamp, level, correlation_id, path, status_code, latency_ms
| filter level = "ERROR" or status_code >= 500
| stats count() by path, status_code
```

## High CPU

1. Confirm CloudWatch CPU alarm.
2. Check whether `/checkout/simulate-cpu` was called.
3. Stop load generation.
4. Restart service if needed:

```bash
sudo systemctl restart checkout-service
```

## Business Metric Regression

1. Check `CheckoutStartedCount`, `CheckoutSucceededCount`, `CheckoutFailedCount`, and `PaymentDeclinedCount`.
2. If started checkouts are normal but success drops, inspect payment decline logs.
3. If `CheckoutValue` is flat while request traffic is high, the service may be reachable but not converting.

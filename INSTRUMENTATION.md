# Instrumentation

## Structured Logging

The app logs one JSON object per request. CloudWatch Agent forwards the application log file to CloudWatch Logs. Logs include:

- `timestamp`
- `level`
- `message`
- `correlation_id`
- `method`
- `path`
- `status_code`
- `latency_ms`
- `client_ip`

Example:

```json
{
  "timestamp": "2026-05-27T12:00:00Z",
  "level": "INFO",
  "message": "request completed",
  "correlation_id": "3a2c4f2e",
  "method": "POST",
  "path": "/checkout",
  "status_code": 200,
  "latency_ms": 42.15,
  "client_ip": "10.0.1.25"
}
```

## Correlation IDs

Each request uses the incoming `X-Correlation-ID` header when present. If the header is missing, the app creates a new UUID. The response includes the same ID so a user request can be traced through logs.

This lets the investigation move from a dashboard symptom to a specific slow or failed request in CloudWatch Logs Insights.

## Standard Metrics

The Application Load Balancer publishes standard AWS metrics automatically:

| Metric | Namespace | Why it matters |
| --- | --- | --- |
| `RequestCount` | `AWS/ApplicationELB` | Standard traffic signal |
| `HTTPCode_Target_5XX_Count` | `AWS/ApplicationELB` | Standard target error signal |
| `TargetResponseTime` | `AWS/ApplicationELB` | Standard latency signal |
| `HealthyHostCount` | `AWS/ApplicationELB` | Standard target health signal |

EC2 and CloudWatch Agent provide host metrics such as `CPUUtilization`, `NetworkIn`, `NetworkOut`, `mem_used_percent`, and `disk_used_percent`.

## Custom Metrics

Metrics are published to the `CheckoutService` namespace.

| Metric | Unit | Why it matters |
| --- | --- | --- |
| `CheckoutStartedCount` | Count | Checkout demand entering the service |
| `CheckoutSucceededCount` | Count | Successful checkout conversion |
| `CheckoutFailedCount` | Count | Checkout failures from validation, payment, or app errors |
| `PaymentDeclinedCount` | Count | Payment-specific business failure signal |
| `CheckoutValue` | None | Revenue proxy for successful checkouts |

These metrics are custom because they are emitted by the application with `cloudwatch:PutMetricData`. AWS standard metrics can show that requests are slow or failing, but they cannot explain checkout conversion, payment declines, or revenue impact without application instrumentation.

## Business Observability Demo

The business metric demo is separate from the latency incident. It shows that the checkout service can report business outcomes even when the infrastructure is healthy.

Payment decline traffic was generated with:

```bash
python3 scripts/generate_traffic.py --url "$APP_URL" --scenario declines --requests 5
```

Those requests returned HTTP `402` and incremented `PaymentDeclinedCount` and `CheckoutFailedCount`. `CheckoutValue` did not increase for declined payments because no successful revenue was processed.

![Payment decline traffic generation](screenshots/incident-screenshots/03-business-payment-decline-generation.png)

## Log Levels

| Level | Usage |
| --- | --- |
| `INFO` | Successful requests and normal business events |
| `WARNING` | Slow requests and unusual behavior |
| `ERROR` | Failed requests and exception paths |

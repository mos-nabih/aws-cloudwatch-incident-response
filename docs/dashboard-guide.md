# Dashboard Guide

## How to Read the Dashboard

Start with the golden signals:

1. Request count shows traffic entering the service.
2. Error count shows failed requests.
3. Latency shows user-facing slowness.
4. Target health shows whether the ALB still has a healthy backend.

![Golden signals](../screenshots/dashboard-screenshots/07-golden-signals-wide.png)

Then check host utilization:

- CPU shows compute pressure.
- Memory shows whether the host is close to exhaustion.
- Disk shows whether log or package growth is consuming storage.

![Resource utilization](../screenshots/dashboard-screenshots/09-resource-utilization-wide.png)

Then compare business metrics:

- Checkout started shows demand entering the service.
- Checkout succeeded shows successful conversion.
- Checkout failed and payment declined show business impacting problems.
- Checkout value shows revenue proxy from successful checkout traffic.

![Business metrics](../screenshots/dashboard-screenshots/06-business-metrics-payment-declines.png)

## Common Patterns

| Pattern | Likely meaning |
| --- | --- |
| Latency up, CPU up | Host saturation |
| Errors up, latency normal | Application failure path |
| Traffic up, checkout success flat | Users are reaching the service but not converting |
| Failed checkout up | Checkout-specific issue |

## Correlation View

Use the correlation view when a symptom appears in more than one place. During the checkout latency incident, p95 latency rose while CPU and target health stayed normal. That pointed away from host saturation and toward a slow checkout dependency.

![Correlation view](../screenshots/dashboard-screenshots/08-correlation-view-wide.png)

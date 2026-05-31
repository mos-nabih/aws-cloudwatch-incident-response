# Architecture

## Overview

This project uses a minimal ALB-to-EC2 architecture to focus on observability.

```text
Users / traffic generator
        |
        v
Application Load Balancer
        |
        +--> standard ALB metrics
        |
        v
EC2 instance
  - FastAPI app
  - systemd service
  - CloudWatch Agent
        |
        +--> CloudWatch Logs
        +--> CloudWatch Metrics
        |
        v
CloudWatch Dashboard
CloudWatch Alarms
SNS Email Notifications
```

## Components

| Component | Purpose |
| --- | --- |
| Application Load Balancer | Public entry point and standard request/error/latency metrics |
| FastAPI service | Serves a focused checkout workload |
| EC2 | Runs the deployed workload |
| IAM role | Allows the instance to publish logs and metrics |
| CloudWatch Agent | Ships JSON logs and resource metrics |
| CloudWatch Logs | Stores structured application logs |
| CloudWatch Metrics | Stores application and system metrics |
| CloudWatch Dashboard | Shows golden signals and business metrics |
| CloudWatch Alarms | Triggers warning and critical alerts |
| SNS | Sends alarm notifications by email |

## Data Flow

1. A request reaches the Application Load Balancer.
2. The ALB forwards healthy traffic to the EC2 target on port `8080`.
3. The app assigns or accepts an `X-Correlation-ID`.
4. The app emits structured JSON logs to `/opt/checkout-service/logs/app.log`.
5. The app publishes custom metrics to the `CheckoutService` namespace.
6. The CloudWatch Agent forwards logs and system metrics.
7. Dashboard widgets display ALB golden signals, host saturation, and checkout activity.
8. Alarms evaluate metric thresholds and notify the SNS topic.

## Technology Choices

| Choice | Rationale |
| --- | --- |
| FastAPI | Small, readable API |
| EC2 | Simple deployment target with visible host metrics |
| Application Load Balancer | Production-style ingress with standard web metrics |
| Terraform | Repeatable infrastructure and easy cleanup |
| CloudWatch | Native AWS logs, metrics, dashboards, and alarms |
| SNS | Simple email notification path |

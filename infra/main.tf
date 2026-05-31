terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

locals {
  service_name          = var.project_name
  metric_namespace      = "CheckoutService"
  host_metric_namespace = "CheckoutService/Host"
  app_log_group         = "/${var.project_name}/app"
  app_install_dir       = "/opt/${var.project_name}"
  dashboard_name        = "${var.project_name}-dashboard"
  service_dimension     = [{ name = "Service", value = var.project_name }]
}

resource "aws_cloudwatch_log_group" "app" {
  name              = local.app_log_group
  retention_in_days = 7

  tags = {
    Project = var.project_name
  }
}

resource "aws_sns_topic" "alerts" {
  name = "${var.project_name}-alerts"

  tags = {
    Project = var.project_name
  }
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_iam_role" "ec2" {
  name = "${var.project_name}-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "cloudwatch_agent" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "custom_metrics" {
  name = "${var.project_name}-custom-metrics"
  role = aws_iam_role.ec2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2" {
  name = "${var.project_name}-instance-profile"
  role = aws_iam_role.ec2.name
}

resource "aws_security_group" "alb" {
  name        = "${var.project_name}-alb-sg"
  description = "Allow public HTTP traffic to the ALB"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.allowed_app_cidr]
  }

  egress {
    description = "Forward traffic to targets"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  tags = {
    Name    = "${var.project_name}-alb-sg"
    Project = var.project_name
  }
}

resource "aws_security_group" "service" {
  name        = "${var.project_name}-app-sg"
  description = "Allow SSH and ALB-to-app traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description     = "App traffic from ALB"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.project_name}-app-sg"
    Project = var.project_name
  }
}

resource "aws_lb" "app" {
  name               = var.project_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = data.aws_subnets.default.ids

  tags = {
    Name    = var.project_name
    Project = var.project_name
  }
}

resource "aws_lb_target_group" "app" {
  name     = var.project_name
  port     = 8080
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id

  health_check {
    enabled             = true
    healthy_threshold   = 2
    interval            = 30
    matcher             = "200"
    path                = "/health"
    port                = "traffic-port"
    protocol            = "HTTP"
    timeout             = 5
    unhealthy_threshold = 2
  }

  tags = {
    Name    = var.project_name
    Project = var.project_name
  }
}

resource "aws_lb_target_group_attachment" "app" {
  target_group_arn = aws_lb_target_group.app.arn
  target_id        = aws_instance.app.id
  port             = 8080
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

resource "aws_instance" "app" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = var.instance_type
  subnet_id                   = data.aws_subnets.default.ids[0]
  vpc_security_group_ids      = [aws_security_group.service.id]
  key_name                    = var.key_name
  iam_instance_profile        = aws_iam_instance_profile.ec2.name
  associate_public_ip_address = true
  monitoring                  = true

  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/user_data.sh", {
    aws_region            = var.aws_region
    service_name          = local.service_name
    metric_namespace      = local.metric_namespace
    app_install_dir       = local.app_install_dir
    app_log_group         = local.app_log_group
    app_server_py_b64     = base64encode(file("${path.module}/../app/server.py"))
    app_requirements_b64  = base64encode(file("${path.module}/../app/requirements.txt"))
    cloudwatch_config_b64 = base64encode(file("${path.module}/../config/cloudwatch-agent-config.json"))
  })

  tags = {
    Name    = var.project_name
    Project = var.project_name
  }

  depends_on = [aws_cloudwatch_log_group.app]
}

resource "aws_cloudwatch_metric_alarm" "high_latency_warning" {
  alarm_name          = "${var.project_name}-HighLatencyWarning"
  alarm_description   = "Warning when ALB p95 target response time is above 1 second."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  dimensions          = { LoadBalancer = aws_lb.app.arn_suffix }
  comparison_operator = "GreaterThanThreshold"
  threshold           = 1
  evaluation_periods  = 2
  period              = 60
  extended_statistic  = "p95"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "high_error_rate_critical" {
  alarm_name          = "${var.project_name}-HighErrorRateCritical"
  alarm_description   = "Critical when ALB target 5XX responses are >= 5 in 5 minutes."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  dimensions          = { LoadBalancer = aws_lb.app.arn_suffix }
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 5
  evaluation_periods  = 1
  period              = 300
  statistic           = "Sum"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "high_cpu_warning" {
  alarm_name          = "${var.project_name}-HighCPUWarning"
  alarm_description   = "Warning when EC2 CPU utilization is above 70%."
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { InstanceId = aws_instance.app.id }
  comparison_operator = "GreaterThanThreshold"
  threshold           = 70
  evaluation_periods  = 1
  period              = 300
  statistic           = "Average"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_dashboard" "service" {
  dashboard_name = local.dashboard_name

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "text"
        x      = 0
        y      = 0
        width  = 24
        height = 2
        properties = {
          markdown = "\n# Checkout Service Observability\nRegion: ${var.aws_region} | Runbook: docs/runbook.md"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 2
        width  = 6
        height = 3
        properties = {
          title  = "Current Request Rate"
          view   = "singleValue"
          region = var.aws_region
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", aws_lb.app.arn_suffix, { stat = "Sum", period = 60 }]
          ]
        }
      },
      {
        type   = "metric"
        x      = 6
        y      = 2
        width  = 6
        height = 3
        properties = {
          title  = "Error Rate (%)"
          view   = "singleValue"
          region = var.aws_region
          period = 300
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", aws_lb.app.arn_suffix, { id = "m1", visible = false, stat = "Sum" }],
            [".", "RequestCount", ".", ".", { id = "m2", visible = false, stat = "Sum" }],
            [{ expression = "IF(m2>0,(m1/m2)*100,0)", label = "Error Rate %", id = "e1" }]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 2
        width  = 6
        height = 3
        properties = {
          title  = "P95 Latency (seconds)"
          view   = "singleValue"
          region = var.aws_region
          period = 300
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", aws_lb.app.arn_suffix, { stat = "p95" }]
          ]
        }
      },
      {
        type   = "metric"
        x      = 18
        y      = 2
        width  = 6
        height = 3
        properties = {
          title  = "Healthy Targets"
          view   = "singleValue"
          region = var.aws_region
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", aws_lb_target_group.app.arn_suffix, "LoadBalancer", aws_lb.app.arn_suffix, { stat = "Average" }]
          ]
        }
      },
      {
        type   = "text"
        x      = 0
        y      = 5
        width  = 24
        height = 2
        properties = {
          markdown = "\n## Golden Signals (Traffic, Errors, Latency, Saturation)"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 7
        width  = 12
        height = 6
        properties = {
          title  = "Traffic - Request Rate"
          view   = "timeSeries"
          region = var.aws_region
          stat   = "Average"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", aws_lb.app.arn_suffix, { stat = "Sum", label = "Requests/min" }]
          ]
          yAxis = {
            left = { label = "Requests" }
          }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 7
        width  = 12
        height = 6
        properties = {
          title   = "Errors - HTTP Status Codes"
          view    = "timeSeries"
          stacked = true
          region  = var.aws_region
          period  = 300
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", aws_lb.app.arn_suffix, { stat = "Sum", color = "#d13212" }],
            [".", "HTTPCode_Target_4XX_Count", ".", ".", { stat = "Sum", color = "#ff7f0e" }],
            [".", "HTTPCode_Target_2XX_Count", ".", ".", { stat = "Sum", color = "#2ca02c" }]
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 13
        width  = 12
        height = 6
        properties = {
          title  = "Latency - Target Response Time"
          view   = "timeSeries"
          region = var.aws_region
          period = 300
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", aws_lb.app.arn_suffix, { stat = "p50", label = "P50" }],
            ["...", { stat = "p95", label = "P95" }],
            ["...", { stat = "p99", label = "P99" }]
          ]
          yAxis = {
            left = {
              min   = 0
              label = "Seconds"
            }
          }
          annotations = {
            horizontal = [
              { value = 0.5, label = "P95 SLO", fill = "above", color = "#ff7f0e" },
              { value = 1.0, label = "P99 SLO", fill = "above", color = "#d13212" }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 13
        width  = 12
        height = 6
        properties = {
          title  = "Saturation - Target Health"
          view   = "timeSeries"
          region = var.aws_region
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", aws_lb_target_group.app.arn_suffix, "LoadBalancer", aws_lb.app.arn_suffix, { stat = "Average", color = "#2ca02c" }],
            [".", "UnHealthyHostCount", ".", ".", ".", ".", { stat = "Average", color = "#d13212" }]
          ]
        }
      },
      {
        type   = "text"
        x      = 0
        y      = 19
        width  = 24
        height = 2
        properties = {
          markdown = "\n## Resource Utilization"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 21
        width  = 6
        height = 5
        properties = {
          title  = "CPU Utilization"
          view   = "timeSeries"
          region = var.aws_region
          period = 300
          metrics = [
            ["AWS/EC2", "CPUUtilization", "InstanceId", aws_instance.app.id, { stat = "Average" }]
          ]
          yAxis = {
            left = {
              min   = 0
              max   = 100
              label = "%"
            }
          }
          annotations = {
            horizontal = [
              { value = 70, label = "Warning", fill = "above", color = "#ff7f0e" }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 6
        y      = 21
        width  = 6
        height = 5
        properties = {
          title  = "Memory Utilization"
          view   = "timeSeries"
          region = var.aws_region
          period = 300
          metrics = [
            [local.host_metric_namespace, "mem_used_percent", "host", aws_instance.app.private_dns, { stat = "Average" }]
          ]
          yAxis = {
            left = {
              min = 0
              max = 100
            }
          }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 21
        width  = 6
        height = 5
        properties = {
          title  = "Network In/Out"
          view   = "timeSeries"
          region = var.aws_region
          period = 300
          metrics = [
            ["AWS/EC2", "NetworkIn", "InstanceId", aws_instance.app.id, { stat = "Sum", label = "Network In" }],
            [".", "NetworkOut", ".", ".", { stat = "Sum", label = "Network Out" }]
          ]
        }
      },
      {
        type   = "metric"
        x      = 18
        y      = 21
        width  = 6
        height = 5
        properties = {
          title  = "Disk Usage"
          view   = "timeSeries"
          region = var.aws_region
          period = 300
          metrics = [
            [local.host_metric_namespace, "disk_used_percent", "host", aws_instance.app.private_dns, "path", "/", "device", "nvme0n1p1", "fstype", "xfs", { stat = "Average" }]
          ]
        }
      },
      {
        type   = "text"
        x      = 0
        y      = 26
        width  = 24
        height = 2
        properties = {
          markdown = "\n## Business Metrics"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 28
        width  = 12
        height = 6
        properties = {
          title  = "Checkout Funnel"
          view   = "timeSeries"
          region = var.aws_region
          period = 60
          stat   = "Sum"
          metrics = [
            [local.metric_namespace, "CheckoutStartedCount", "Service", local.service_name],
            [".", "CheckoutSucceededCount", ".", "."],
            [".", "CheckoutFailedCount", ".", "."],
            [".", "PaymentDeclinedCount", ".", "."]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 28
        width  = 12
        height = 6
        properties = {
          title  = "Checkout Value"
          view   = "timeSeries"
          region = var.aws_region
          period = 60
          stat   = "Sum"
          metrics = [
            [local.metric_namespace, "CheckoutValue", "Service", local.service_name]
          ]
        }
      },
      {
        type   = "log"
        x      = 0
        y      = 34
        width  = 24
        height = 6
        properties = {
          title  = "Recent Application Errors"
          region = var.aws_region
          query  = "SOURCE '${local.app_log_group}' | fields @timestamp, level, correlation_id, path, status_code, latency_ms, message | filter level = 'ERROR' | sort @timestamp desc | limit 20"
          view   = "table"
        }
      },
      {
        type   = "text"
        x      = 0
        y      = 40
        width  = 24
        height = 2
        properties = {
          markdown = "\n## Correlation View"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 42
        width  = 24
        height = 6
        properties = {
          title  = "Latency vs Request Rate vs Errors vs CPU"
          view   = "timeSeries"
          region = var.aws_region
          period = 300
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", aws_lb.app.arn_suffix, { stat = "p95", yAxis = "left", label = "Latency P95 (seconds)" }],
            [".", "RequestCount", ".", ".", { stat = "Sum", yAxis = "right", label = "Request Count" }],
            [".", "HTTPCode_Target_5XX_Count", ".", ".", { stat = "Sum", yAxis = "right", label = "5XX Errors", color = "#d13212" }],
            ["AWS/EC2", "CPUUtilization", "InstanceId", aws_instance.app.id, { stat = "Average", yAxis = "right", label = "CPU %" }]
          ]
        }
      }
    ]
  })
}

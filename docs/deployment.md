# Deployment

## Prerequisites

- AWS CLI credentials configured
- Terraform installed
- Existing EC2 key pair in the target region

## Configure

Create `infra/terraform.tfvars`:

```hcl
aws_region       = "us-east-1"
project_name     = "checkout-service"
key_name         = "your-ec2-keypair"
alert_email      = "you@example.com"
allowed_ssh_cidr = "YOUR_PUBLIC_IP/32"
allowed_app_cidr = "0.0.0.0/0"
```

## Deploy

```bash
cd infra
terraform init
terraform apply
```

Confirm the SNS subscription email before testing alarms.

## Test

```bash
curl http://ALB_DNS_NAME/health
python3 ../scripts/generate_traffic.py --url http://ALB_DNS_NAME --requests 50
```

Run the full baseline -> spike -> recovery incident:

```bash
python3 ../scripts/run_incident.py \
  --url http://ALB_DNS_NAME \
  --baseline-seconds 300 \
  --incident-seconds 120 \
  --recovery-seconds 300
```

The script writes incident JSON data to `incident-data/`.

## Destroy

```bash
terraform destroy
```

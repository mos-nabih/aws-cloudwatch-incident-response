variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Name used for AWS resources."
  type        = string
  default     = "checkout-service"
}

variable "instance_type" {
  description = "EC2 instance type."
  type        = string
  default     = "t3.micro"
}

variable "key_name" {
  description = "Existing EC2 key pair name for SSH access."
  type        = string
}

variable "alert_email" {
  description = "Email address for SNS alarm notifications."
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "CIDR allowed to SSH to the instance."
  type        = string
}

variable "allowed_app_cidr" {
  description = "CIDR allowed to access the app on port 8080."
  type        = string
  default     = "0.0.0.0/0"
}

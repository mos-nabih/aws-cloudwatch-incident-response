#!/bin/bash
set -euxo pipefail

dnf update -y
dnf install -y python3 python3-pip amazon-cloudwatch-agent

mkdir -p "${app_install_dir}/logs"
cd "${app_install_dir}"

echo "${app_server_py_b64}" | base64 --decode > server.py
echo "${app_requirements_b64}" | base64 --decode > requirements.txt
python3 -m pip install -r requirements.txt

cat > /etc/systemd/system/${service_name}.service <<SERVICE
[Unit]
Description=${service_name} FastAPI service
After=network.target

[Service]
Type=simple
WorkingDirectory=${app_install_dir}
Environment=SERVICE_NAME=${service_name}
Environment=METRIC_NAMESPACE=${metric_namespace}
Environment=AWS_REGION=${aws_region}
Environment=LOG_FILE=${app_install_dir}/logs/app.log
Environment=PORT=8080
ExecStart=/usr/local/bin/gunicorn --bind 0.0.0.0:8080 --workers 2 --worker-class uvicorn.workers.UvicornWorker server:app
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SERVICE

systemctl daemon-reload
systemctl enable ${service_name}
systemctl start ${service_name}

echo "${cloudwatch_config_b64}" | base64 --decode > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
sed -i "s#/checkout-service/app#${app_log_group}#g" /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
sed -i "s#/opt/checkout-service#${app_install_dir}#g" /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config \
  -m ec2 \
  -s \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

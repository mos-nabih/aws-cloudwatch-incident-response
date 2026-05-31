#!/bin/bash
set -euxo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

SERVICE_NAME="${SERVICE_NAME:-checkout-service}"
METRIC_NAMESPACE="${METRIC_NAMESPACE:-CheckoutService}"
AWS_REGION="${AWS_REGION:-us-east-1}"
APP_DIR="${APP_DIR:-/opt/${SERVICE_NAME}}"
APP_LOG_GROUP="${APP_LOG_GROUP:-/${SERVICE_NAME}/app}"
CLOUDWATCH_CONFIG_SRC="${CLOUDWATCH_CONFIG_SRC:-${REPO_DIR}/config/cloudwatch-agent-config.json}"
CLOUDWATCH_CONFIG_DST="/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json"

sudo dnf update -y
sudo dnf install -y python3 python3-pip amazon-cloudwatch-agent

sudo mkdir -p "${APP_DIR}/logs"
sudo cp "${SCRIPT_DIR}/server.py" "${APP_DIR}/server.py"
sudo cp "${SCRIPT_DIR}/requirements.txt" "${APP_DIR}/requirements.txt"

cd "${APP_DIR}"
sudo python3 -m pip install -r requirements.txt

sudo tee "/etc/systemd/system/${SERVICE_NAME}.service" >/dev/null <<SERVICE
[Unit]
Description=${SERVICE_NAME} FastAPI service
After=network.target

[Service]
Type=simple
WorkingDirectory=${APP_DIR}
Environment=SERVICE_NAME=${SERVICE_NAME}
Environment=METRIC_NAMESPACE=${METRIC_NAMESPACE}
Environment=AWS_REGION=${AWS_REGION}
Environment=LOG_FILE=${APP_DIR}/logs/app.log
Environment=PORT=8080
ExecStart=/usr/local/bin/gunicorn --bind 0.0.0.0:8080 --workers 2 --worker-class uvicorn.workers.UvicornWorker server:app
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SERVICE

sudo systemctl daemon-reload
sudo systemctl enable "${SERVICE_NAME}"
sudo systemctl restart "${SERVICE_NAME}"

if [[ -f "${CLOUDWATCH_CONFIG_SRC}" ]]; then
  sudo cp "${CLOUDWATCH_CONFIG_SRC}" "${CLOUDWATCH_CONFIG_DST}"
  sudo sed -i "s#/checkout-service/app#${APP_LOG_GROUP}#g" "${CLOUDWATCH_CONFIG_DST}"
  sudo sed -i "s#/opt/checkout-service#${APP_DIR}#g" "${CLOUDWATCH_CONFIG_DST}"
  sudo sed -i "s#CheckoutService/Host#${METRIC_NAMESPACE}/Host#g" "${CLOUDWATCH_CONFIG_DST}"

  sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
    -a fetch-config \
    -m ec2 \
    -s \
    -c "file:${CLOUDWATCH_CONFIG_DST}"
fi

import json
import logging
import os
import time
import uuid
from datetime import datetime, timezone
from typing import Any, Dict

import boto3
from botocore.exceptions import BotoCoreError, ClientError
from fastapi import Body, FastAPI, Request
from fastapi.responses import JSONResponse


SERVICE_NAME = os.getenv("SERVICE_NAME", "checkout-service")
METRIC_NAMESPACE = os.getenv("METRIC_NAMESPACE", "CheckoutService")
AWS_REGION = os.getenv("AWS_REGION", "us-east-1")
LOG_FILE = os.getenv("LOG_FILE", "logs/app.log")

app = FastAPI(title="Checkout Service")
cloudwatch = boto3.client("cloudwatch", region_name=AWS_REGION)


class JsonFormatter(logging.Formatter):
    def format(self, record):
        payload = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "level": record.levelname,
            "service": SERVICE_NAME,
            "message": record.getMessage(),
        }
        if hasattr(record, "extra_fields"):
            payload.update(record.extra_fields)
        return json.dumps(payload)


def configure_logging():
    os.makedirs(os.path.dirname(LOG_FILE), exist_ok=True)
    logger = logging.getLogger()
    logger.setLevel(logging.INFO)
    logger.handlers.clear()

    stream_handler = logging.StreamHandler()
    file_handler = logging.FileHandler(LOG_FILE)
    formatter = JsonFormatter()
    stream_handler.setFormatter(formatter)
    file_handler.setFormatter(formatter)
    logger.addHandler(stream_handler)
    logger.addHandler(file_handler)


def log_event(level, message, **fields):
    logging.getLogger().log(level, message, extra={"extra_fields": fields})


def publish_metric(name, value, unit="Count"):
    try:
        cloudwatch.put_metric_data(
            Namespace=METRIC_NAMESPACE,
            MetricData=[
                {
                    "MetricName": name,
                    "Dimensions": [{"Name": "Service", "Value": SERVICE_NAME}],
                    "Timestamp": datetime.now(timezone.utc),
                    "Value": value,
                    "Unit": unit,
                }
            ],
        )
    except (BotoCoreError, ClientError) as exc:
        log_event(logging.WARNING, "failed to publish metric", metric=name, error=str(exc))


@app.middleware("http")
async def request_logging_middleware(request: Request, call_next):
    start_time = time.perf_counter()
    correlation_id = request.headers.get("X-Correlation-ID", str(uuid.uuid4()))
    request.state.correlation_id = correlation_id

    try:
        response = await call_next(request)
    except Exception as exc:
        latency_ms = round((time.perf_counter() - start_time) * 1000, 2)
        log_event(
            logging.ERROR,
            "request failed",
            correlation_id=correlation_id,
            method=request.method,
            path=request.url.path,
            status_code=500,
            latency_ms=latency_ms,
            client_ip=request.headers.get("X-Forwarded-For", request.client.host if request.client else None),
            error=str(exc),
        )
        raise

    latency_ms = round((time.perf_counter() - start_time) * 1000, 2)
    level = logging.ERROR if response.status_code >= 500 else logging.INFO
    if latency_ms > 1000 and response.status_code < 500:
        level = logging.WARNING

    log_event(
        level,
        "request completed",
        correlation_id=correlation_id,
        method=request.method,
        path=request.url.path,
        status_code=response.status_code,
        latency_ms=latency_ms,
        client_ip=request.headers.get("X-Forwarded-For", request.client.host if request.client else None),
    )

    response.headers["X-Correlation-ID"] = correlation_id
    return response


@app.get("/health")
def health():
    return {"status": "ok", "service": SERVICE_NAME}


@app.post("/checkout")
def checkout(request: Request, body: Dict[str, Any] = Body(default_factory=dict)):
    checkout_id = body.get("checkout_id", f"chk_{uuid.uuid4().hex[:12]}")
    customer_id = body.get("customer_id", "cust-demo")
    currency = body.get("currency", "USD")
    payment_method = body.get("payment_method", "card")
    amount = float(body.get("amount", 49.0))

    publish_metric("CheckoutStartedCount", 1)

    if amount <= 0:
        publish_metric("CheckoutFailedCount", 1)
        log_event(
            logging.WARNING,
            "checkout validation failed",
            correlation_id=request.state.correlation_id,
            checkout_id=checkout_id,
            customer_id=customer_id,
            failure_reason="invalid_amount",
        )
        return JSONResponse(
            status_code=400,
            content={"error": "amount must be positive", "checkout_id": checkout_id},
        )

    if payment_method == "declined":
        publish_metric("CheckoutFailedCount", 1)
        publish_metric("PaymentDeclinedCount", 1)
        log_event(
            logging.WARNING,
            "payment declined",
            correlation_id=request.state.correlation_id,
            checkout_id=checkout_id,
            customer_id=customer_id,
            amount=amount,
            currency=currency,
        )
        return JSONResponse(
            status_code=402,
            content={"error": "payment declined", "checkout_id": checkout_id},
        )

    publish_metric("CheckoutSucceededCount", 1)
    publish_metric("CheckoutValue", amount, "None")
    log_event(
        logging.INFO,
        "checkout completed",
        correlation_id=request.state.correlation_id,
        checkout_id=checkout_id,
        customer_id=customer_id,
        amount=amount,
        currency=currency,
    )
    return {"status": "paid", "checkout_id": checkout_id, "amount": amount, "currency": currency}


@app.post("/checkout/simulate-error")
def checkout_simulate_error():
    publish_metric("CheckoutStartedCount", 1)
    publish_metric("CheckoutFailedCount", 1)
    return JSONResponse(status_code=500, content={"error": "injected checkout failure"})


@app.post("/checkout/simulate-latency")
def checkout_simulate_latency(body: Dict[str, Any] = Body(default_factory=dict), seconds: float = 2.5):
    amount = float(body.get("amount", 49.0))
    publish_metric("CheckoutStartedCount", 1)
    time.sleep(seconds)
    publish_metric("CheckoutSucceededCount", 1)
    publish_metric("CheckoutValue", amount, "None")
    return {"status": "paid", "delay_seconds": seconds, "amount": amount}


@app.post("/checkout/simulate-cpu")
def checkout_simulate_cpu(seconds: float = 10):
    publish_metric("CheckoutStartedCount", 1)
    end_time = time.time() + seconds
    counter = 0
    while time.time() < end_time:
        counter += 1
    publish_metric("CheckoutSucceededCount", 1)
    return {"status": "paid", "cpu_test": "completed", "iterations": counter}


configure_logging()

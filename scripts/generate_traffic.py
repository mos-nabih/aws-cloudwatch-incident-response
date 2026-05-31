#!/usr/bin/env python3
import argparse
import json
import random
import socket
import time
import urllib.error
import urllib.request
import uuid


def request(base_url, method, path, body=None, timeout=5):
    data = None if body is None else json.dumps(body).encode("utf-8")
    req = urllib.request.Request(
        f"{base_url.rstrip('/')}{path}",
        data=data,
        method=method,
        headers={
            "Content-Type": "application/json",
            "X-Correlation-ID": str(uuid.uuid4()),
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return response.status
    except urllib.error.HTTPError as exc:
        return exc.code
    except (socket.timeout, urllib.error.URLError):
        return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True)
    parser.add_argument("--requests", type=int, default=100)
    parser.add_argument("--sleep", type=float, default=0.5)
    parser.add_argument("--timeout", type=float, default=5)
    parser.add_argument(
        "--scenario",
        choices=["normal", "latency", "declines", "validation"],
        default="normal",
        help="Traffic pattern to generate.",
    )
    args = parser.parse_args()

    checkout_49 = {
        "checkout_id": "chk-demo",
        "customer_id": "cust-100",
        "amount": 49.0,
        "currency": "USD",
        "payment_method": "card",
    }
    checkout_89 = {
        "checkout_id": "chk-demo",
        "customer_id": "cust-200",
        "amount": 89.0,
        "currency": "USD",
        "payment_method": "card",
    }
    declined_checkout = {
        "checkout_id": "chk-demo",
        "customer_id": "cust-300",
        "amount": 49.0,
        "currency": "USD",
        "payment_method": "declined",
    }
    invalid_checkout = {
        "checkout_id": "chk-demo",
        "customer_id": "cust-400",
        "amount": -1,
        "currency": "USD",
        "payment_method": "card",
    }

    normal_routes = [
        ("GET", "/health", None),
        ("POST", "/checkout", checkout_49),
        ("POST", "/checkout", checkout_89),
    ]
    scenario_routes = {
        "normal": normal_routes,
        "latency": [("POST", "/checkout/simulate-latency?seconds=2", checkout_49)],
        "declines": [("POST", "/checkout", declined_checkout)],
        "validation": [("POST", "/checkout", invalid_checkout)],
    }

    for _ in range(args.requests):
        routes = scenario_routes[args.scenario]
        method, path, body = random.choice(routes)
        status = request(args.url, method, path, body, args.timeout)
        print(f"{method} {path} -> {status}")
        time.sleep(args.sleep)


if __name__ == "__main__":
    main()

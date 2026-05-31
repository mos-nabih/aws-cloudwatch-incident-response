#!/usr/bin/env python3
import argparse
import json
import random
import socket
import statistics
import threading
import time
import urllib.error
import urllib.request
import uuid
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path


CHECKOUT_49 = {
    "checkout_id": "chk-demo",
    "customer_id": "cust-100",
    "amount": 49.0,
    "currency": "USD",
    "payment_method": "card",
}

CHECKOUT_89 = {
    "checkout_id": "chk-demo",
    "customer_id": "cust-200",
    "amount": 89.0,
    "currency": "USD",
    "payment_method": "card",
}

NORMAL_ROUTES = [
    ("GET", "/health", None),
    ("POST", "/checkout", CHECKOUT_49),
    ("POST", "/checkout", CHECKOUT_89),
]


def utc_now():
    return datetime.now(timezone.utc)


def iso(dt):
    return dt.isoformat(timespec="seconds").replace("+00:00", "Z")


def request(base_url, method, path, body=None, timeout=8):
    data = None if body is None else json.dumps(body).encode("utf-8")
    correlation_id = str(uuid.uuid4())
    req = urllib.request.Request(
        f"{base_url.rstrip('/')}{path}",
        data=data,
        method=method,
        headers={
            "Content-Type": "application/json",
            "X-Correlation-ID": correlation_id,
        },
    )
    started = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            status = response.status
    except urllib.error.HTTPError as exc:
        status = exc.code
    except (socket.timeout, urllib.error.URLError):
        status = 0
    latency_ms = round((time.perf_counter() - started) * 1000, 2)
    return {
        "timestamp": iso(utc_now()),
        "method": method,
        "path": path,
        "status": status,
        "latency_ms": latency_ms,
        "correlation_id": correlation_id,
    }


def percentile(values, percentile_value):
    if not values:
        return None
    sorted_values = sorted(values)
    index = round((len(sorted_values) - 1) * percentile_value)
    return sorted_values[index]


def summarize_phase(name, started_at, ended_at, records):
    statuses = Counter(str(record["status"]) for record in records)
    paths = Counter(record["path"] for record in records)
    latencies = [record["latency_ms"] for record in records]
    return {
        "name": name,
        "started_at": iso(started_at),
        "ended_at": iso(ended_at),
        "duration_seconds": round((ended_at - started_at).total_seconds(), 2),
        "request_count": len(records),
        "status_counts": dict(sorted(statuses.items())),
        "path_counts": dict(sorted(paths.items())),
        "latency_ms": {
            "min": min(latencies) if latencies else None,
            "avg": round(statistics.mean(latencies), 2) if latencies else None,
            "p95": percentile(latencies, 0.95),
            "max": max(latencies) if latencies else None,
        },
        "sample_correlation_id": records[0]["correlation_id"] if records else None,
    }


def worker(base_url, phase_name, end_time, interval, timeout, records, lock):
    while time.time() < end_time:
        if phase_name == "incident_spike":
            method, path, body = ("POST", "/checkout/simulate-latency?seconds=2", CHECKOUT_49)
        else:
            method, path, body = random.choice(NORMAL_ROUTES)

        result = request(base_url, method, path, body, timeout)
        with lock:
            records.append(result)

        if interval > 0:
            time.sleep(interval)


def run_phase(base_url, name, duration_seconds, concurrency, interval, timeout):
    records = []
    lock = threading.Lock()
    started_at = utc_now()
    end_time = time.time() + duration_seconds
    threads = [
        threading.Thread(
            target=worker,
            args=(base_url, name, end_time, interval, timeout, records, lock),
            daemon=True,
        )
        for _ in range(concurrency)
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    ended_at = utc_now()
    summary = summarize_phase(name, started_at, ended_at, records)
    return summary, records


def main():
    parser = argparse.ArgumentParser(
        description="Run baseline -> latency spike -> recovery traffic and save incident timing data."
    )
    parser.add_argument("--url", required=True, help="Checkout service URL, for example http://ALB_DNS")
    parser.add_argument("--baseline-seconds", type=int, default=300)
    parser.add_argument("--incident-seconds", type=int, default=120)
    parser.add_argument("--recovery-seconds", type=int, default=300)
    parser.add_argument("--baseline-concurrency", type=int, default=2)
    parser.add_argument("--incident-concurrency", type=int, default=8)
    parser.add_argument("--baseline-interval", type=float, default=0.5)
    parser.add_argument("--incident-interval", type=float, default=0)
    parser.add_argument("--timeout", type=float, default=10)
    parser.add_argument("--output-dir", default="incident-data")
    args = parser.parse_args()

    run_started_at = utc_now()
    phases = [
        ("baseline_before", args.baseline_seconds, args.baseline_concurrency, args.baseline_interval),
        ("incident_spike", args.incident_seconds, args.incident_concurrency, args.incident_interval),
        ("baseline_after", args.recovery_seconds, args.baseline_concurrency, args.baseline_interval),
    ]

    print(f"Incident run started at {iso(run_started_at)}")
    print(f"Target: {args.url}")

    phase_summaries = []
    all_records = []
    for name, duration, concurrency, interval in phases:
        print(f"\nStarting {name}: duration={duration}s concurrency={concurrency} interval={interval}s")
        summary, records = run_phase(args.url, name, duration, concurrency, interval, args.timeout)
        phase_summaries.append(summary)
        all_records.extend({"phase": name, **record} for record in records)
        print(
            f"Finished {name}: requests={summary['request_count']} "
            f"statuses={summary['status_counts']} p95={summary['latency_ms']['p95']}ms"
        )

    run_ended_at = utc_now()
    output = {
        "service_url": args.url,
        "run_started_at": iso(run_started_at),
        "run_ended_at": iso(run_ended_at),
        "phases": phase_summaries,
        "records": all_records,
    }

    output_dir = Path(args.output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    stamp = run_started_at.strftime("%Y%m%dT%H%M%SZ")
    output_path = output_dir / f"incident-run-{stamp}.json"
    latest_path = output_dir / "latest-incident-run.json"
    output_path.write_text(json.dumps(output, indent=2) + "\n")
    latest_path.write_text(json.dumps(output, indent=2) + "\n")

    print(f"\nIncident run ended at {iso(run_ended_at)}")
    print(f"Wrote {output_path}")
    print(f"Wrote {latest_path}")


if __name__ == "__main__":
    main()

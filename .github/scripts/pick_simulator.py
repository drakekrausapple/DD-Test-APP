#!/usr/bin/env python3
"""Prints the UDID of an available iPhone simulator on the newest iOS runtime."""
import json
import re
import subprocess
import sys

data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
candidates = []
for runtime, devices in data.get("devices", {}).items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    for device in devices:
        name = device.get("name", "")
        if name.startswith("iPhone") and device.get("isAvailable", True):
            # Prefer plain "iPhone NN" / "Pro" models over SE / mini.
            rank = 0 if re.fullmatch(r"iPhone \d+( Pro)?", name) else 1
            candidates.append((version, -rank, name, device["udid"]))
if not candidates:
    sys.exit("No iPhone simulator available")
candidates.sort()
version, _, name, udid = candidates[-1]
print(f"Using {name} (iOS {version[0]}.{version[1]})", file=sys.stderr)
print(udid)

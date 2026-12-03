#!/usr/bin/env python3
"""Turns compiler errors and test failures in an xcodebuild log into GitHub annotations.

GitHub keeps at most 10 annotations of each level per step, so the first 10 problems are
reported as errors, the next 10 as warnings and the next 10 as notices.
"""
import os
import re
import sys

log_path = sys.argv[1]
workspace = os.environ.get("GITHUB_WORKSPACE", os.getcwd()).rstrip("/") + "/"
pattern = re.compile(r"^(/[^:]+):(\d+):(?:(\d+):)? (?:fatal )?error: (.*)$")
seen = []
with open(log_path, errors="replace") as handle:
    for line in handle:
        match = pattern.match(line.rstrip("\n"))
        if not match:
            continue
        path, row, col, message = match.groups()
        path = path.replace(workspace, "")
        key = (path, row, message)
        if key not in seen:
            seen.append(key)

levels = ["error"] * 10 + ["warning"] * 10 + ["notice"] * 10
for (path, row, message), level in zip(seen, levels):
    message = message.replace("%", "%25").replace("\r", "").replace("\n", " ")
    print(f"::{level} file={path},line={row},title=xcodebuild::{message}")
print(f"{len(seen)} distinct error lines found", file=sys.stderr)
for path, row, message in seen[:200]:
    print(f"{path}:{row}: {message}", file=sys.stderr)

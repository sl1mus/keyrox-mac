#!/usr/bin/env python3
"""Redacted baseline scan of unique Git blobs reachable from fetched refs and HEAD.
Not an entropy scanner, binary scanner or proof that no secrets exist."""
import collections
import re
import subprocess
import sys

PATTERNS = {
    "private-key": r"-----BEGIN (?:RSA |EC |OPENSSH |DSA |ENCRYPTED )?PRIVATE KEY-----",
    "github-token": r"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b",
    "google-api-key": r"\bAIza[A-Za-z0-9_-]{35}\b",
    "openai-key": r"\bsk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{24,}\b",
    "aws-key": r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b",
    "slack-token": r"\bxox[baprs]-[A-Za-z0-9-]{15,}\b",
    "literal-credential": r"""\b(?:api[_-]?key|client[_-]?secret|access[_-]?token|password|passwd|secret[_-]?key)\b\s*[:=]\s*["'][^"'\s]{8,}["']""",
    "bearer": r"\bBearer\s+[A-Za-z0-9._~-]{20,}",
}
RULES = {k: re.compile(v, re.IGNORECASE if k in {"literal-credential", "bearer"} else 0)
         for k, v in PATTERNS.items()}

def detect(text):
    return {k for k, r in RULES.items() if r.search(text)}

def git(*args):
    return subprocess.check_output(["git", *args])

def scan():
    if git("rev-parse", "--is-shallow-repository").strip() != b"false":
        raise RuntimeError("Shallow history is not sufficient")
    objects = {line.split(b" ", 1)[0] for line in git("rev-list", "--objects", "--all", "HEAD").splitlines()}
    counts = collections.Counter()
    hits = collections.Counter()
    with subprocess.Popen(["git", "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for oid in sorted(objects):
            proc.stdin.write(oid + b"\n")
            proc.stdin.flush()
            header = proc.stdout.readline().split()
            if len(header) != 3 or header[0] != oid:
                raise RuntimeError("Invalid Git object response")
            kind, size = header[1], int(header[2])
            if size > 32 * 1024 * 1024:
                raise RuntimeError("Object exceeds scanner limit; audit incomplete")
            data = proc.stdout.read(size)
            if len(data) != size or proc.stdout.read(1) != b"\n":
                raise RuntimeError("Truncated Git object")
            if kind != b"blob":
                continue
            counts["blobs"] += 1
            if b"\x00" in data:
                counts["binary_or_non_utf8"] += 1
                continue
            try:
                content = data.decode("utf-8")
            except UnicodeDecodeError:
                counts["binary_or_non_utf8"] += 1
                continue
            counts["text_blobs"] += 1
            for kind in detect(content):
                hits[kind] += 1
        proc.stdin.close()
        if proc.wait() != 0:
            raise RuntimeError("Git object reader failed")
    print("GIT_SECRET_SCAN", dict(counts), "matched_blobs_by_rule", dict(hits))
    if hits:
        print("FAIL: candidate secrets found; inspect locally, do not publish values")
        return 1
    print("PASS: no matches for configured rules in fetched reachable UTF-8 blobs")
    return 0

def selftest():
    samples = {
        "private-key": "-----BEGIN " + "PRIVATE KEY-----",
        "github-token": "gh" + "p_" + "A" * 36,
        "google-api-key": "AI" + "za" + "a" * 35,
        "openai-key": "s" + "k-proj-" + "x" * 32,
        "aws-key": "AK" + "IA" + "X" * 16,
        "slack-token": "xo" + "xb-" + "1" * 20,
        "literal-credential": "api_" + "key = " + repr("examplecredential"),
        "bearer": "Bea" + "rer " + "A" * 22,
    }
    for kind, sample in samples.items():
        assert kind in detect(sample), kind
    assert not detect("ordinary code and documentation")
    print("PASS: 8 redacted secret detection rules")

if __name__ == "__main__":
    try:
        selftest()
        sys.exit(scan())
    except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
        # Never print Git objects or potentially secret command output.
        print("FAIL: scan incomplete (" + type(exc).__name__ + ")")
        sys.exit(2)

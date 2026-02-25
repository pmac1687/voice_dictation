#!/usr/bin/env python3
"""
Voice transcription enhancement agent.

For Terminal/Claude Code/IDEs: applies regex corrections, prefixes with
[voice-dictated], lets Claude Code handle the rest. No API call.

For other apps (Slack, Mail, etc.): applies corrections + claude CLI cleanup.

Usage:
    python3 enhance.py "raw transcription text" "AppName"
    python3 enhance.py "raw transcription text" "AppName" --raw
"""

import json
import re
import subprocess
import sys
import os
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))

# Load corrections dictionary (grows from log analysis over time)
_corrections_path = os.path.join(SCRIPT_DIR, "corrections.json")
if os.path.exists(_corrections_path):
    with open(_corrections_path) as f:
        CORRECTIONS = json.load(f)
else:
    CORRECTIONS = {}

SYSTEM_PROMPT = """You are a voice transcription enhancement agent. You receive raw speech-to-text output and the name of the active application. Your job:

1. Remove filler words (um, uh, like, you know, basically, so, right)
2. Fix technical vocabulary from this domain: NestJS, TypeScript, TypeORM, Svelte, PostgreSQL, CloudFormation, Lambda, S3, RDS, API Gateway, EventBridge, Athena, Glue, SAM CLI, whisper.cpp, Hammerspoon
3. Fix common speech-to-text errors (homophone confusion, missing punctuation, run-on sentences)
4. Apply context-aware formatting based on the active application (provided as the second input)

Context rules:
- If app is "Slack" or "Mail" or "Outlook": keep conversational tone, fix punctuation, maintain natural flow.
- If app is "Code" or "Cursor" (IDE): format as a code comment or commit message style — concise and descriptive.
- Otherwise: general cleanup, neutral professional tone.

5. Return ONLY the cleaned text. No explanation, no quotes, no markdown formatting."""

# Apps where we skip API enhancement and just prefix with [voice-dictated].
FAST_PATH_APPS = [
    "terminal", "iterm", "claude", "warp", "alacritty", "kitty",
    "code", "cursor", "visual studio code",
]


def is_fast_path_app(app_name: str) -> bool:
    return any(term in app_name.lower() for term in FAST_PATH_APPS)


def apply_corrections(text: str) -> str:
    """Apply regex corrections from corrections.json before any other processing."""
    for pattern, replacement in CORRECTIONS.items():
        text = re.sub(pattern, replacement, text, flags=re.IGNORECASE)
    # Clean up double spaces from any removals
    text = re.sub(r"  +", " ", text).strip()
    return text


def enhance_with_claude_cli(raw_text: str, app_name: str) -> str:
    """Use claude CLI for non-terminal apps (Slack, Mail, etc.)."""
    start = time.time()
    prompt = f"Active application: {app_name}\n\nRaw transcription:\n{raw_text}"

    cmd = [
        "claude", "-p",
        "--model", "haiku",
        "--system-prompt", SYSTEM_PROMPT,
        "--no-session-persistence",
        "--disable-slash-commands",
        "--allowed-tools", "",
        "--strict-mcp-config",
        "--mcp-config", "{}",
    ]

    env = {k: v for k, v in os.environ.items() if k != "ANTHROPIC_API_KEY"}

    result = subprocess.run(
        cmd,
        input=prompt,
        capture_output=True,
        text=True,
        timeout=90,
        env=env,
        cwd=SCRIPT_DIR,
    )

    elapsed = time.time() - start
    print(f"[enhance] claude CLI took {elapsed:.1f}s", file=sys.stderr)

    if result.returncode != 0:
        raise RuntimeError(
            f"claude CLI exit={result.returncode} "
            f"stdout={result.stdout[:200]!r} "
            f"stderr={result.stderr[:200]!r}"
        )

    return result.stdout.strip()


def main():
    if len(sys.argv) < 3:
        print("Usage: enhance.py <raw_text | -> <app_name> [--raw]", file=sys.stderr)
        sys.exit(1)

    raw_text = sys.argv[1]
    app_name = sys.argv[2]
    raw_mode = "--raw" in sys.argv

    if raw_text == "-":
        raw_text = sys.stdin.read().strip()

    if not raw_text:
        sys.exit(0)

    # Load .env for MODE check
    env_path = os.path.join(SCRIPT_DIR, ".env")
    if os.path.exists(env_path):
        with open(env_path) as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, _, value = line.partition("=")
                    os.environ.setdefault(key.strip(), value.strip())

    mode = os.environ.get("MODE", "enhanced")

    # Raw mode — no processing at all
    if raw_mode or mode == "raw":
        print(raw_text)
        return

    # Apply regex corrections (fast, always runs)
    corrected = apply_corrections(raw_text)

    # Fast path: dev/coding apps — prefix and done
    if is_fast_path_app(app_name):
        print(f"[voice-dictated] {corrected}")
        return

    # Slow path: Slack, Mail, etc. — use claude CLI for full cleanup
    try:
        result = enhance_with_claude_cli(corrected, app_name)
        print(result)
    except Exception as e:
        print(f"Enhancement failed ({e}), falling back to corrected output", file=sys.stderr)
        print(corrected)


if __name__ == "__main__":
    main()

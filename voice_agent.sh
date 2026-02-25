#!/bin/bash
# Master orchestrator — chains record → transcribe → enhance.
# Called by Hammerspoon or run manually from terminal.
#
# Usage:
#   ./voice_agent.sh <app_name>       # record → transcribe → enhance
#   ./voice_agent.sh <app_name> --raw  # record → transcribe (skip enhancement)
#
# The app_name is passed by Hammerspoon (frontmost app).
# If not provided, defaults to "Terminal".

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="${1:-Terminal}"
RAW_FLAG="${2:-}"
AUDIO_FILE="/tmp/voice_input.wav"

# Load env
if [ -f "$SCRIPT_DIR/.env" ]; then
    set -a
    source "$SCRIPT_DIR/.env"
    set +a
fi

# Step 1: Record
"$SCRIPT_DIR/record.sh" "$AUDIO_FILE" 30

# Step 2: Transcribe
RAW_TEXT=$("$SCRIPT_DIR/transcribe.sh" "$AUDIO_FILE" "$APP_NAME")

if [ -z "$RAW_TEXT" ]; then
    echo ""
    exit 0
fi

# Step 3: Enhance (or pass through in raw mode)
if [ "$RAW_FLAG" = "--raw" ] || [ "${MODE:-enhanced}" = "raw" ]; then
    echo "$RAW_TEXT"
else
    /usr/bin/python3 "$SCRIPT_DIR/enhance.py" "$RAW_TEXT" "$APP_NAME"
fi

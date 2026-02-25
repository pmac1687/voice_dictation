#!/bin/bash
# Transcribes a wav file using whisper.cpp.
# Usage: ./transcribe.sh [input_file] [app_name]
#
# Default input: /tmp/voice_input.wav
# Outputs raw transcription text to stdout.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INPUT="${1:-/tmp/voice_input.wav}"
APP_NAME="${2:-}"
MODEL_NAME="${WHISPER_MODEL:-large-v3-turbo}"
MODEL_PATH="$SCRIPT_DIR/models/ggml-${MODEL_NAME}.bin"

if [ ! -f "$INPUT" ]; then
    echo "Error: Input file not found: $INPUT" >&2
    exit 1
fi

# Fall back to large-v3 if turbo not downloaded yet
if [ ! -f "$MODEL_PATH" ]; then
    MODEL_PATH="$SCRIPT_DIR/models/ggml-large-v3.bin"
fi

if [ ! -f "$MODEL_PATH" ]; then
    echo "Error: No whisper model found in $SCRIPT_DIR/models/" >&2
    exit 1
fi

# Full path — Hammerspoon doesn't load shell profile
WHISPER_CMD="/Users/pmcdermott/homebrew/bin/whisper-cli"
if [ ! -x "$WHISPER_CMD" ]; then
    WHISPER_CMD="/Users/pmcdermott/homebrew/bin/whisper-cpp"
fi
if [ ! -x "$WHISPER_CMD" ]; then
    echo "Error: whisper-cli not found" >&2
    exit 1
fi

# Domain-aware prompt — biases decoder toward technical vocabulary
case "$APP_NAME" in
  Slack*)
    PROMPT="Developer Slack message about software engineering, NestJS, TypeScript, AWS, CloudFormation, Lambda, RDS."
    ;;
  Mail*|Outlook*)
    PROMPT="Professional email from a software engineer about NestJS, TypeScript, AWS services, deployments."
    ;;
  *)
    PROMPT="Developer voice dictation. Terms: NestJS, TypeScript, TypeORM, Svelte, PostgreSQL, CloudFormation, EventBridge, Athena, Glue, SAM CLI, whisper.cpp, Hammerspoon, JSONL, API Gateway, Lambda, RDS, VPCE, ggml."
    ;;
esac

# VAD disabled — it aggressively splits on pauses, dropping speech after thinking gaps.
# Whisper's own silence handling (-sns, -et) is sufficient for dictation.

# Try GPU first, fall back to CPU if Metal allocation fails (exit 139 = segfault).
# Metal can fail under GPU memory pressure from other apps on unified M1 memory.
run_whisper() {
    local gpu_flag="$1"
    $WHISPER_CMD \
      -m "$MODEL_PATH" \
      -f "$INPUT" \
      -nt -np \
      -l en \
      --prompt "$PROMPT" \
      -et 2.8 \
      -sns \
      -mc 64 \
      $gpu_flag \
      2>/dev/null
}

RESULT=$(run_whisper "-fa")
if [ $? -eq 139 ] || [ -z "$RESULT" ]; then
    # Metal GPU failed — retry on CPU
    RESULT=$(run_whisper "--no-gpu")
fi

echo "$RESULT" | sed 's/^[[:space:]]*//'

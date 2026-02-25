#!/bin/bash
# Records audio from the default microphone to a wav file.
# Usage: ./record.sh [output_file] [max_seconds]
#
# Default output: /tmp/voice_input.wav
# Default max duration: 300 seconds (5 min safety cap; Hammerspoon terminates on key release)
# Stop early with Ctrl+C — the file is still valid.

OUTPUT="${1:-/tmp/voice_input.wav}"
MAX_SECONDS="${2:-300}"

echo "Recording to $OUTPUT (max ${MAX_SECONDS}s, Ctrl+C to stop)..." >&2

# 16kHz mono 16-bit — whisper's native training format.
# No effects during live recording (norm is two-pass, breaks on Ctrl+C).
# Audio quality improvements handled by whisper's VAD + domain prompt.
/Users/pmcdermott/homebrew/bin/sox -d \
  -r 16000 -c 1 -b 16 \
  -t wav "$OUTPUT" \
  trim 0 "$MAX_SECONDS"

if [ -f "$OUTPUT" ] && [ -s "$OUTPUT" ]; then
    echo "Saved: $OUTPUT ($(du -h "$OUTPUT" | cut -f1))" >&2
    echo "$OUTPUT"
else
    echo "Error: Recording failed. Check microphone permissions:" >&2
    echo "  System Settings → Privacy & Security → Microphone → enable Terminal" >&2
    exit 1
fi

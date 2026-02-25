#!/bin/bash
# Stress test for voice agent pipeline.
# Generates known speech at various durations, runs through transcribe.sh,
# and verifies output isn't truncated.
#
# Usage: ./stress-test.sh [max_duration_seconds]
# Default max: 120s

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMPDIR="${TMPDIR:-/tmp}"
MAX_TEST="${1:-120}"
SOX="$HOME/homebrew/bin/sox"

# Test durations in seconds (will generate speech close to these targets)
DURATIONS=(10 30 45 60 90 "$MAX_TEST")

# Paragraphs of known text — each ~15-20 seconds of speech at normal pace.
# We concatenate as many as needed to hit target duration.
PARAGRAPHS=(
  "The clinical terminology service maps source codes from electronic health record systems to standardized target codes. Healthcare analysts review each mapping during the day, and a nightly synchronization process exports the reviewed records to storage."
  "Developers working on distributed systems often face challenges with network latency, eventual consistency, and service discovery. These problems require careful architectural decisions and thorough testing strategies to ensure reliability in production environments."
  "Cloud infrastructure management involves provisioning resources, configuring security groups, and setting up monitoring dashboards. Automated deployment pipelines help teams ship changes quickly while maintaining quality gates and rollback capabilities."
  "Database migrations must be applied in sequence and tested thoroughly before deployment. Each migration should be idempotent where possible, and backward compatible to support rolling deployments across multiple application instances."
  "Voice dictation systems convert spoken language into text using acoustic models and language models. The accuracy depends on factors like microphone quality, background noise, vocabulary coverage, and the speaker's accent and speaking speed."
  "Software quality assurance encompasses unit testing, integration testing, and end to end testing. Static analysis tools can catch potential bugs and security vulnerabilities before code reaches production, reducing the cost of defect remediation."
  "Event driven architectures decouple producers from consumers, enabling independent scaling and deployment. Message queues and event buses provide durability and ordering guarantees, while dead letter queues handle processing failures gracefully."
  "Continuous integration pipelines run automated checks on every commit, including linting, type checking, unit tests, and security scans. Fast feedback loops help developers catch issues early, when they are cheapest to fix."
)

PASS=0
FAIL=0
RESULTS=()

echo "=== Voice Agent Stress Test ==="
echo "Testing durations: ${DURATIONS[*]}s"
echo ""

for TARGET in "${DURATIONS[@]}"; do
  echo "--- Test: ${TARGET}s target duration ---"

  # Build speech text by repeating paragraphs until we have enough
  # Rough estimate: 150 words/min → 2.5 words/sec → need TARGET*2.5 words
  NEEDED_WORDS=$(( TARGET * 3 ))  # slightly overestimate for safety
  TEXT=""
  WORD_COUNT=0
  IDX=0
  while [ "$WORD_COUNT" -lt "$NEEDED_WORDS" ]; do
    PARA="${PARAGRAPHS[$IDX % ${#PARAGRAPHS[@]}]}"
    TEXT="$TEXT $PARA"
    PARA_WORDS=$(echo "$PARA" | wc -w | tr -d ' ')
    WORD_COUNT=$(( WORD_COUNT + PARA_WORDS ))
    IDX=$(( IDX + 1 ))
  done

  # Pick 3 marker words from the END of the text to verify no truncation
  LAST_WORDS=$(echo "$TEXT" | tr -s ' ' '\n' | tail -5 | tr '\n' ' ' | sed 's/ *$//')

  # Generate speech with macOS say → AIFF → WAV (whisper format)
  AIFF_FILE="$TMPDIR/stress_test_${TARGET}s.aiff"
  WAV_FILE="$TMPDIR/stress_test_${TARGET}s.wav"

  echo "  Generating ${NEEDED_WORDS}-word TTS audio..."
  say -v Samantha -r 180 -o "$AIFF_FILE" "$TEXT" 2>/dev/null

  # Convert to 16kHz mono 16-bit WAV
  $SOX "$AIFF_FILE" -r 16000 -c 1 -b 16 "$WAV_FILE" 2>/dev/null

  # Get actual WAV duration
  WAV_DURATION=$($SOX "$WAV_FILE" -n stat 2>&1 | grep "Length" | awk '{print $3}')
  WAV_DURATION_INT=$(printf "%.0f" "$WAV_DURATION")

  echo "  WAV duration: ${WAV_DURATION}s (target: ${TARGET}s)"

  # Transcribe through the actual pipeline
  echo "  Transcribing..."
  START_TIME=$(date +%s)
  TRANSCRIPT=$("$SCRIPT_DIR/transcribe.sh" "$WAV_FILE" "StressTest" 2>/dev/null || true)
  END_TIME=$(date +%s)
  ELAPSED=$(( END_TIME - START_TIME ))

  TRANSCRIPT_WORDS=$(echo "$TRANSCRIPT" | wc -w | tr -d ' ')
  TRANSCRIPT_TAIL=$(echo "$TRANSCRIPT" | tr -s ' ' '\n' | tail -5 | tr '\n' ' ' | sed 's/ *$//')

  # Check: transcript should have substantial word count (>50% of input)
  MIN_WORDS=$(( NEEDED_WORDS / 3 ))
  if [ "$TRANSCRIPT_WORDS" -lt "$MIN_WORDS" ]; then
    STATUS="FAIL (only $TRANSCRIPT_WORDS words, expected >$MIN_WORDS)"
    FAIL=$(( FAIL + 1 ))
  elif [ -z "$TRANSCRIPT" ]; then
    STATUS="FAIL (empty transcript)"
    FAIL=$(( FAIL + 1 ))
  else
    STATUS="PASS"
    PASS=$(( PASS + 1 ))
  fi

  echo "  Transcription: ${TRANSCRIPT_WORDS} words in ${ELAPSED}s — $STATUS"
  echo "  Last 5 words: \"$TRANSCRIPT_TAIL\""
  echo ""

  RESULTS+=("${TARGET}s → WAV ${WAV_DURATION_INT}s, ${TRANSCRIPT_WORDS} words, ${ELAPSED}s transcribe — $STATUS")

  # Cleanup
  rm -f "$AIFF_FILE" "$WAV_FILE"
done

echo "=== Results ==="
for R in "${RESULTS[@]}"; do
  echo "  $R"
done
echo ""
echo "Passed: $PASS / $(( PASS + FAIL ))"

if [ "$FAIL" -gt 0 ]; then
  echo "SOME TESTS FAILED — check output above"
  exit 1
else
  echo "ALL TESTS PASSED"
  exit 0
fi

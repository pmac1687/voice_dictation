# Voice Agent Project

Local voice-to-text pipeline for macOS (Apple Silicon).
Replaces SuperWhisper with a free, customizable stack.

## Stack
- **whisper-cli** (whisper.cpp) for transcription — large-v3-turbo model, CPU fallback when Metal GPU fails
- **sox** for audio capture (16kHz mono 16-bit WAV)
- **enhance.py** — fast path (dev apps: `[voice-dictated]` prefix, no API) / slow path (Slack/Mail: `claude -p` CLI)
- **Hammerspoon** for hotkey automation → clipboard
- **corrections.json** — regex pre-correction dictionary for common whisper errors

## Pipeline
```
[Hold Ctrl+Shift+Space] → sox records mic → /tmp/voice_input.wav
[Release] → whisper-cli transcribes (GPU, fallback CPU) → raw text
→ corrections.json pre-corrections applied
→ enhance.py routes by app:
  - Dev apps (Terminal, Code, Claude, iTerm): [voice-dictated] prefix, no API call
  - Slack/Mail: claude -p CLI for full cleanup
→ Result copied to clipboard — user Cmd+V to paste
→ JSONL log entry saved to logs/
```

## Hotkeys
| Hotkey | Action |
|--------|--------|
| Ctrl+Shift+Space | Hold to record, release to transcribe |
| Ctrl+Shift+R | Tap to toggle recording on/off |
| Ctrl+Shift+D | Save debug WAV after bad dictation |

## Slash Commands
| Command | Purpose |
|---------|---------|
| `/voice-bug` | Diagnose dictation issues — analyzes WAV, logs, whisper output |

## Files
| File | Purpose |
|------|---------|
| record.sh | sox mic capture — no effects on live recording |
| transcribe.sh | whisper-cli with domain prompts, GPU→CPU fallback |
| enhance.py | corrections + fast/slow path enhancement |
| voice_agent.sh | Manual CLI orchestrator (record → transcribe → enhance) |
| corrections.json | Regex pre-correction dictionary (git-tracked) |
| analyze_logs.py | Weekly log analysis for dictation improvement |
| hammerspoon/voice_agent.lua | Hotkey automation + JSONL logging |
| install.sh | Idempotent setup — brew deps, models, venv, symlinks |
| .env | Config: MODE, WHISPER_MODEL (gitignored) |

## Known Issues
- Metal GPU memory allocation can fail under pressure → transcribe.sh auto-falls back to CPU
- VAD (Silero) disabled — it aggressively splits on natural pauses, cutting off speech
- `claude -p` slow path loads global MCP plugins (no --no-plugins flag yet)
- Hammerspoon needs Accessibility permission for simulated paste (currently clipboard-only)

## Two-Machine Setup
Clone repo → run `./install.sh` → done.
Model weights download automatically. Hammerspoon config symlinked automatically.

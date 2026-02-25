#!/usr/bin/env python3
"""
Analyze voice dictation JSONL logs to find:
1. Systematic whisper errors (raw != enhanced patterns)
2. Most common words (prompt candidates)
3. Suggestions for corrections.json updates

Usage: python3 analyze_logs.py [--days 30]
"""

import json
import re
import sys
from pathlib import Path
from collections import Counter
from datetime import datetime, timedelta

LOG_DIR = Path(__file__).parent / "logs"


def load_entries(days=None):
    entries = []
    cutoff = None
    if days:
        cutoff = (datetime.now() - timedelta(days=days)).strftime("%Y-%m-%d")

    for f in sorted(LOG_DIR.glob("*.jsonl")):
        if cutoff and f.stem < cutoff:
            continue
        with open(f) as fp:
            for line in fp:
                line = line.strip()
                if line:
                    try:
                        entries.append(json.loads(line))
                    except json.JSONDecodeError:
                        pass
    return entries


def analyze(entries):
    word_freq = Counter()
    corrections_made = Counter()
    app_counts = Counter()
    total_chars = 0

    for e in entries:
        raw = e.get("raw", "")
        enhanced = e.get("enhanced", "")
        app = e.get("app", "unknown")

        app_counts[app] += 1
        total_chars += len(raw)

        # Word frequency
        for word in raw.lower().split():
            word = re.sub(r"[^a-z0-9]", "", word)
            if len(word) > 2:
                word_freq[word] += 1

        # Find differences (corrections applied)
        clean_enhanced = re.sub(r"^\[voice-dictated\]\s*", "", enhanced)
        if raw.strip() != clean_enhanced.strip():
            raw_words = raw.lower().split()
            enh_words = clean_enhanced.lower().split()
            raw_set = set(raw_words)
            enh_set = set(enh_words)
            for word in enh_set - raw_set:
                corrections_made[word] += 1

    print(f"=== Dictation Log Analysis ===")
    print(f"Total entries: {len(entries)}")
    print(f"Total characters: {total_chars:,}")
    print(f"Avg length: {total_chars // max(len(entries), 1)} chars")
    print()

    print("=== Usage by app ===")
    for app, count in app_counts.most_common():
        print(f"  {app}: {count}")
    print()

    print("=== Top 30 spoken words (whisper prompt candidates) ===")
    for word, count in word_freq.most_common(30):
        print(f"  {word}: {count}")
    print()

    if corrections_made:
        print("=== Words added by enhancement (potential correction targets) ===")
        for word, count in corrections_made.most_common(20):
            print(f"  '{word}': {count}x")
    else:
        print("=== No corrections detected yet (fast-path apps skip enhancement) ===")
        print("  Corrections dictionary is applied pre-enhancement.")
        print("  Check corrections.json for current rules.")
    print()

    print("=== Recommendations ===")
    tech_words = [w for w, c in word_freq.most_common(100)
                  if c >= 3 and not w.isdigit() and len(w) > 4]
    if tech_words:
        print(f"  High-frequency words to consider for --prompt:")
        print(f"  {', '.join(tech_words[:15])}")
    print(f"  Run monthly: python3 analyze_logs.py --days 30")


def main():
    days = None
    if "--days" in sys.argv:
        idx = sys.argv.index("--days")
        if idx + 1 < len(sys.argv):
            days = int(sys.argv[idx + 1])

    entries = load_entries(days)
    if not entries:
        print("No log entries found. Use the voice agent to generate data first.")
        print(f"Logs directory: {LOG_DIR}")
        return

    analyze(entries)


if __name__ == "__main__":
    main()

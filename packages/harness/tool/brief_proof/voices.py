"""Pitch of every speaker id, then a page to choose the two hosts by ear.

Usage: voices.py <out>
"""
import json
import statistics
import sys
import time
from pathlib import Path

import numpy as np

from voice import HOSTS, SEGMENT_PAUSE_S, STEPS, load_tts, page, speak, write_wav

LINE = "Here is verse six. What does the commentary say about it?"
FRAME_S, FMIN, FMAX, VOICED = 0.04, 70, 350, 0.45
# Female and male speaker ids by the pitch measured below; A is the current default.
PAIRS = {"A": (HOSTS["A"], HOSTS["B"]), "B": (1, 9), "C": (0, 7), "D": (4, 8)}
SAMPLE = "Acts-3/level0-ear/script.json"
SAMPLE_MOVES = ("open", "word-")
STEP_CHOICES = (STEPS, 8)
TIMING_RUNS = 3


def median_pitch(samples, rate):
    n = int(rate * FRAME_S)
    found = []
    loud = np.abs(samples).max() * 0.1
    for at in range(0, len(samples) - n, n // 2):
        frame = samples[at : at + n] - samples[at : at + n].mean()
        if np.abs(frame).max() < loud:
            continue
        auto = np.correlate(frame, frame, "full")[n - 1 :]
        lo, hi = rate // FMAX, rate // FMIN
        lag = lo + int(np.argmax(auto[lo:hi]))
        if auto[lag] > VOICED * auto[0]:
            found.append(rate / lag)
    return float(np.median(found))


def sample_turns(root):
    """The opening and the first word move of a brief, about 25 seconds with no commentary."""
    turns = json.loads((root / SAMPLE).read_text())["turns"]
    picked = []
    for start in SAMPLE_MOVES:
        move = next(t["move"] for t in turns if t["move"].startswith(start))
        picked += [t for t in turns if t["move"] == move]
    return picked


def exchange(tts, turns, pair, steps):
    voices = dict(zip(("A", "B"), pair))
    rate, parts = tts.sample_rate, []
    for turn in turns:
        for segment in turn["segments"]:
            parts += [speak(tts, segment["speech"], voices[turn["host"]], steps), np.zeros(int(rate * SEGMENT_PAUSE_S), np.float32)]
        parts.append(np.zeros(int(rate * turn["pause"]), np.float32))
    return np.concatenate(parts[:-1])


def main(root):
    tts = load_tts(root / "data" / "voice")
    rate, out = tts.sample_rate, root / "voices"
    pitch = {}
    for sid in range(tts.num_speakers):
        samples = speak(tts, LINE, sid)
        write_wav(root / "voice-test" / f"sid{sid}.wav", samples, rate)
        pitch[sid] = round(median_pitch(samples, rate))
    turns = sample_turns(root)
    rows = ""
    for label, pair in PAIRS.items():
        samples = exchange(tts, turns, pair, STEPS)
        write_wav(out / f"{label}.wav", samples, rate)
        rows += f'<h2>Pair {label}{" (current)" if label == "A" else ""}</h2><audio controls src="{label}.wav"></audio>'
    timing = {}
    for steps in STEP_CHOICES:
        seconds = []
        for _ in range(TIMING_RUNS):
            started = time.time()
            samples = exchange(tts, turns, PAIRS["A"], steps)
            seconds.append(time.time() - started)
        write_wav(out / f"A-{steps}steps.wav", samples, rate)
        timing[steps] = {"median_seconds": round(statistics.median(seconds), 2), "audio_seconds": round(len(samples) / rate, 2)}
        rows += (
            f'<h2>Pair A, {steps} flow steps</h2><audio controls src="A-{steps}steps.wav"></audio>'
            f'<p>Made in {timing[steps]["median_seconds"]} s (median of {TIMING_RUNS}) for {timing[steps]["audio_seconds"]} s of audio.</p>'
        )
    said = " ".join(s["speech"] for t in turns for s in t["segments"])
    (out / "index.html").write_text(page("Choose the two hosts", f"<p>Every clip reads: {said}</p>{rows}"))
    (out / "measured.json").write_text(json.dumps({"pitch_hz": pitch, "pairs": PAIRS, "flow_steps": timing}, indent=1))
    print(json.dumps({"pitch_hz": pitch, "flow_steps": timing}))


if __name__ == "__main__":
    main(Path(sys.argv[1]).expanduser())

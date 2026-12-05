"""Speaks one test line with every speaker id and prints each one's median pitch."""
import sys
import wave
from pathlib import Path

import numpy as np

from voice import load_tts, speak, write_wav

LINE = "Here is verse six. What does the commentary say about it?"
FRAME_S, FMIN, FMAX, VOICED = 0.04, 70, 350, 0.45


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


def main(root):
    tts = load_tts(root / "data" / "voice")
    print("speakers", tts.num_speakers, "rate", tts.sample_rate)
    for sid in range(tts.num_speakers):
        samples = speak(tts, LINE, sid)
        write_wav(root / "voice-test" / f"sid{sid}.wav", samples, tts.sample_rate)
        print(f"sid {sid}: {median_pitch(samples, tts.sample_rate):.0f} Hz, {len(samples) / tts.sample_rate:.2f} s")


if __name__ == "__main__":
    main(Path(sys.argv[1]).expanduser())

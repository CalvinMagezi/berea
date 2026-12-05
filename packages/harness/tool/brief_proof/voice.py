"""Speaks each script.json with Supertonic 3, then writes the audio, transcript, report and index."""
import html
import json
import resource
import subprocess
import sys
import time
import unicodedata
import wave
from pathlib import Path

import numpy as np
import sherpa_onnx

# Host ids picked with voices.py: A asks, B answers.
HOSTS = {"A": 3, "B": 6}
STEPS = 5
THREADS = 4
SEGMENT_PAUSE_S = 0.15
OPUS_KBPS = "24k"
PCM_MAX = 32767
GRAM = 4


def load_tts(voice):
    config = sherpa_onnx.OfflineTtsConfig(
        model=sherpa_onnx.OfflineTtsModelConfig(
            supertonic=sherpa_onnx.OfflineTtsSupertonicModelConfig(
                duration_predictor=str(voice / "duration_predictor.int8.onnx"),
                text_encoder=str(voice / "text_encoder.int8.onnx"),
                vector_estimator=str(voice / "vector_estimator.int8.onnx"),
                vocoder=str(voice / "vocoder.int8.onnx"),
                tts_json=str(voice / "tts.json"),
                unicode_indexer=str(voice / "unicode_indexer.bin"),
                voice_style=str(voice / "voice.bin"),
            ),
            num_threads=THREADS,
        )
    )
    return sherpa_onnx.OfflineTts(config)


def plain(text):
    """Transliteration marks removed, which the voice has no sounds for."""
    return "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c))


def speak(tts, text, sid):
    config = sherpa_onnx.GenerationConfig()
    config.sid = sid
    config.num_steps = STEPS
    config.extra = {"lang": "en"}
    audio = tts.generate(plain(text), config)
    if not len(audio.samples):
        raise RuntimeError(f"No audio for: {text}")
    return np.asarray(audio.samples, dtype=np.float32)


def write_wav(path, samples, rate):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(rate)
        out.writeframes((np.clip(samples, -1, 1) * PCM_MAX).astype("<i2").tobytes())


def render(tts, folder, turns):
    """One WAV a turn, joined with each turn's pause. Sets start and duration on every turn."""
    rate, parts, at = tts.sample_rate, [], 0.0
    for i, turn in enumerate(turns):
        said = []
        for segment in turn["segments"]:
            said += [speak(tts, segment["speech"], HOSTS[turn["host"]]), np.zeros(int(rate * SEGMENT_PAUSE_S), np.float32)]
        samples = np.concatenate(said[:-1])
        write_wav(folder / "turns" / f"{i:03d}.wav", samples, rate)
        turn["start"], turn["duration"] = at, len(samples) / rate
        parts += [samples, np.zeros(int(rate * turn["pause"]), np.float32)]
        at += turn["duration"] + turn["pause"]
    whole = np.concatenate(parts[:-1])
    write_wav(folder / "brief.wav", whole, rate)
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(folder / "brief.wav"), "-c:a", "libopus", "-b:a", OPUS_KBPS, str(folder / "brief.opus")],
        check=True,
    )
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(folder / "brief.wav"), "-c:a", "aac", "-b:a", OPUS_KBPS, str(folder / "brief.m4a")],
        check=True,
    )
    return len(whole) / rate


CSS = """body{font:16px/1.5 system-ui;max-width:52rem;margin:2rem auto;padding:0 1rem;color-scheme:light dark}
.turn{display:grid;grid-template-columns:4rem 2rem 1fr;gap:.5rem;margin:.8rem 0}.time{color:gray;cursor:pointer}
.verse{display:block;font-family:Georgia,serif;font-size:1.1rem;border-left:3px solid currentColor;padding-left:.6rem}
.chip{display:block;border:1px solid #8886;border-radius:6px;padding:.4rem .6rem;margin:.3rem 0;font-size:.85rem}
.model{font-style:italic;text-decoration:underline dotted}table{border-collapse:collapse}td,th{border:1px solid #8886;padding:.3rem .6rem}"""


def page(title, body):
    return f'<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>{html.escape(title)}</title><style>{CSS}</style><h1>{html.escape(title)}</h1>{body}'


def segment_html(segment):
    e = html.escape
    text, kind = e(segment["text"]), segment["kind"]
    if kind == "verse":
        return f'<span class="verse">{text}</span><span class="chip">BSB · {e(segment["ref"])}</span>'
    if kind in ("commentary", "rewrite"):
        label = f'{e(segment["work"])} · {e(segment["author"])} · on {e(segment["ref"])}'
        if kind == "commentary":
            return f'<span>{text}</span><span class="chip"><b>{label}</b><br>{e(segment["paragraph"])}</span>'
        return f'<span class="model">{text}</span><span class="chip"><b>Model retelling. {label}</b><br>Original: {e(segment["original"])}</span>'
    return f'<span class="{kind}">{text} </span>'


def word_chip(turn):
    return f'<span class="chip">Word · {html.escape(turn["word"])}</span>' if "word" in turn else ""


def transcript(folder, script):
    rows = "".join(
        f'<div class="turn"><span class="time" onclick="a.currentTime={t["start"]};a.play()">{int(t["start"] // 60)}:{int(t["start"] % 60):02d}</span>'
        f'<b>{t["host"]}</b><div>{"".join(map(segment_html, t["segments"]))}{word_chip(t)}</div></div>'
        for t in script["turns"]
    )
    body = f'<audio id="a" controls src="brief.m4a" style="width:100%"></audio>{rows}<p>Dotted italic text was written by the model.</p>'
    (folder / "transcript.html").write_text(page(f'{script["ref"]}, level {script["level"]}', body))


def grams(turns, authored_only=False):
    out = []
    for turn in turns:
        for segment in turn["segments"]:
            if authored_only and segment["kind"] != "authored":
                continue
            words = [w.strip(".,;:?!\"'“”‘’()").lower() for w in segment["text"].split()]
            out += [tuple(words[i : i + GRAM]) for i in range(len(words) - GRAM + 1)]
    return out


def shared(mine, other):
    """Share of [mine]'s 4-grams that [other] also holds."""
    seen = set(other)
    return round(sum(g in seen for g in mine) / len(mine), 3) if mine else 0


def main(root):
    scripts = {p.parent: json.loads(p.read_text()) for p in sorted(root.glob("*/level*/script.json"))}
    started = time.time()
    tts = load_tts(root / "data" / "voice")
    load_seconds = time.time() - started
    reports = {}
    for folder, script in scripts.items():
        started = time.time()
        seconds = render(tts, folder, script["turns"])
        voice_seconds = time.time() - started
        stats = script["stats"]
        reports[folder] = {
            "ref": script["ref"],
            "level": script["level"],
            "words": sum(len(s["text"].split()) for t in script["turns"] for s in t["segments"]),
            "audio_minutes": round(seconds / 60, 2),
            "voice_seconds": round(voice_seconds, 1),
            "voice_load_seconds": round(load_seconds, 2),
            "realtime_factor": round(voice_seconds / seconds, 3),
            # macOS reports ru_maxrss in bytes; the figure is the peak of the whole voice run so far.
            "voice_peak_rss_bytes": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
            "voices": HOSTS,
            "flow_steps": STEPS,
            "opus_bytes": (folder / "brief.opus").stat().st_size,
            "moves": script["moves"],
            **stats,
        }
        transcript(folder, script)
        print(f'{folder.relative_to(root)}: {reports[folder]["audio_minutes"]} min, voiced in {voice_seconds:.1f} s')
    for folder, report in reports.items():
        mine = scripts[folder]["turns"]
        level0 = scripts.get(folder.parent / "level0")
        others = [s for f, s in scripts.items() if f.name == folder.name and f.parent != folder.parent]
        report["repetition"] = {
            "shared_4grams_with_level0": shared(grams(mine), grams(level0["turns"])),
            "shared_4grams_with_other_chapter": shared(grams(mine), [g for s in others for g in grams(s["turns"])]),
            "authored_shared_4grams_with_other_chapter": shared(grams(mine, True), [g for s in others for g in grams(s["turns"], True)]),
        }
        (folder / "report.json").write_text(json.dumps(report, indent=1))
    index(root, reports)


def index(root, reports):
    rows = "".join(
        f'<tr><td>{r["ref"]}</td><td>{f.name}</td><td><audio controls preload="none" src="{f.relative_to(root)}/brief.m4a"></audio></td>'
        f'<td><a href="{f.relative_to(root)}/transcript.html">transcript</a> · <a href="{f.relative_to(root)}/report.json">report</a></td>'
        f'<td>{r["words"]}</td><td>{r["audio_minutes"]}</td><td>{r.get("model_seconds", 0):.1f}</td><td>{r["voice_seconds"]}</td>'
        f'<td>{r.get("checks", {}).get("turns_rejected", 0)}/{r.get("checks", {}).get("turns_attempted", 0)}</td></tr>'
        for f, r in reports.items()
    )
    head = "".join(f"<th>{h}</th>" for h in ["Chapter", "Level", "Audio", "Read", "Words", "Minutes", "Model s", "Voice s", "Rejected"])
    (root / "index.html").write_text(page("Berea five-minute brief proof", f"<table><tr>{head}</tr>{rows}</table>").replace("max-width:52rem", "max-width:80rem"))


if __name__ == "__main__":
    main(Path(sys.argv[1]).expanduser())

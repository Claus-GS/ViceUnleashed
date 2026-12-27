#!/usr/bin/env python3
"""Makes the co-driver's headset clips (voice/h-*.wav) from the recorded ones (voice/v-*.wav).

    python3 tools/headset-voice.py [voice folder]

The sound of a rally car's intercom: only the middle of the voice gets through, every word is as loud as the next, with
a little grit from the microphone and a little hiss under it. Each clip stays exactly as long as the one it is made
from, so voice.lua's lengths are right for both. Needs ffmpeg. Run it again after a recording was changed.
"""
import array
import math
import os
import subprocess
import sys
import wave
from concurrent.futures import ThreadPoolExecutor

RATE = 22050         # (nothing over 3.4 kHz is left, so the files can be half the size)
LOUD = 10 ** (-16 / 20)  # how loud the spoken part of every clip is: as loud as the recordings
PEAK = 10 ** (-1 / 20)

VOICE = ",".join([
    "highpass=f=380", "highpass=f=380",                      # a small microphone has no bass
    "acompressor=threshold=-34dB:ratio=10:attack=2:release=70:makeup=8",
    "equalizer=f=1900:t=q:w=0.9:g=6",                         # the nasal ring of a headset
    "volume=9dB", "asoftclip=type=atan",                      # the grit
    "highpass=f=350", "lowpass=f=3300", "lowpass=f=3300", "lowpass=f=3600",
])
HISS = "highpass=f=700,lowpass=f=3200,volume=-6dB"


def level(samples):
    """The loudness of the spoken part: the louder half of the clip's 20 ms pieces."""
    n = RATE // 50
    parts = sorted((sum(s * s for s in samples[i:i + n]) / n for i in range(0, max(1, len(samples) - n), n)),
                   reverse=True)
    parts = parts[:max(1, len(parts) // 2)]
    return math.sqrt(sum(parts) / len(parts)) / 32768


def make(folder, name):
    source, target = os.path.join(folder, name), os.path.join(folder, "h-" + name[2:])
    with wave.open(source, "rb") as w:
        frames = round(w.getnframes() * RATE / w.getframerate())
    graph = (f"[0:a]aformat=channel_layouts=mono,{VOICE},aresample={RATE}[v];"
             f"anoisesrc=r={RATE}:a=0.012:c=pink:s=7,{HISS}[n];"
             f"[v][n]amix=inputs=2:duration=first:normalize=0,apad,atrim=end_sample={frames}[o]")
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", source, "-filter_complex", graph, "-map", "[o]",
                          "-f", "s16le", "-"], check=True, stdout=subprocess.PIPE).stdout
    samples = array.array("h", raw)
    if sys.byteorder == "big":
        samples.byteswap()
    gain = min(LOUD / level(samples), PEAK * 32768 / max(1, max(abs(s) for s in samples)))
    fade = RATE // 200  # (5 ms, so the hiss doesn't click)
    for i, s in enumerate(samples):
        edge = min(1.0, (i + 1) / fade, (len(samples) - i) / fade)
        samples[i] = round(s * gain * edge)
    if sys.byteorder == "big":
        samples.byteswap()
    with wave.open(target, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(samples.tobytes())


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "voice")
    names = sorted(f for f in os.listdir(folder) if f.startswith("v-") and f.endswith(".wav"))
    if not names:
        sys.exit("no v-*.wav in " + folder)
    with ThreadPoolExecutor() as pool:
        list(pool.map(lambda name: make(folder, name), names))
    print(f"{len(names)} headset clips made")


if __name__ == "__main__":
    main()

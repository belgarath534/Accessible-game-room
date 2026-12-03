"""Speaks a few game lines with Kokoro, to check the voice files work and how fast they are.

Usage: python sample.py <folder with model.int8.onnx, voices.bin, tokens.txt, lexicon-en-us.txt> <out folder>
"""
import sys, time, wave, pathlib
import numpy as np
import sherpa_onnx

src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
config = sherpa_onnx.OfflineTtsConfig(
    model=sherpa_onnx.OfflineTtsModelConfig(
        kokoro=sherpa_onnx.OfflineTtsKokoroModelConfig(
            model=str(src / "model.int8.onnx"),
            voices=str(src / "voices.bin"),
            tokens=str(src / "tokens.txt"),
            lexicon=str(src / "lexicon-en-us.txt"),
        ),
        num_threads=2,
    ),
)
tts = sherpa_onnx.OfflineTts(config)
print("speakers:", tts.num_speakers, "sample rate:", tts.sample_rate)

lines = {
    "raw": "Your turn. Pick a row to fire at. Ava fires at B7. Hit! Ava sank your Cruiser! Marcus rolls 3 dice for Farkle. You scored 450 points in Yahtzee.",
    "words": "Your turn. Pick a row to fire at. Ava fires at B seven. Hit! Ava sank your Cruiser! Marcus rolls three dice for Farkle. You scored four hundred fifty points in Yahtzee.",
}
voices = {"lewis": 10, "george": 9, "emma": 7, "michael": 6, "bella": 1}
for vname, sid in voices.items():
    for lname, text in lines.items():
        if vname != "lewis" and lname == "raw":
            continue
        t = time.time()
        audio = tts.generate(text, sid=sid, speed=1.0)
        took = time.time() - t
        secs = len(audio.samples) / audio.sample_rate
        print(f"{vname} {lname}: {secs:.1f}s of speech made in {took:.2f}s")
        pcm = (np.clip(np.array(audio.samples), -1, 1) * 32767).astype("<i2")
        with wave.open(str(out / f"kokoro-{vname}-{lname}.wav"), "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(audio.sample_rate); w.writeframes(pcm.tobytes())

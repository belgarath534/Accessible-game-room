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
            lexicon=str(src / "lexicon-en-us.txt") + "," + str(pathlib.Path(__file__).parents[2] / "GameRoom/Kokoro/game-words.txt"),
        ),
        num_threads=3,
    ),
)
tts = sherpa_onnx.OfflineTts(config)
print("speakers:", tts.num_speakers, "sample rate:", tts.sample_rate)

lines = {
    # Written the way the app hands lines to the voice (numbers as words).
    "game": "Welcome to the Game Room. Your turn. Pick a row to fire at. Ava fires at B seven. Hit! Ava sank your Cruiser! Marcus rolls three dice. Farkle! Lily scored fifty in Yahtzee. Wild Draw four, or Skip.",
}
voices = {"lewis": 10, "george": 9, "emma": 7, "michael": 6, "bella": 1}
for vname, sid in voices.items():
    for lname, text in lines.items():
        # One sentence at a time, like the app: the first one is what you wait for.
        samples, took, first = [], 0.0, None
        for sentence in [x.strip() + "." for x in text.replace("!", ".").split(".") if x.strip()]:
            t = time.time()
            audio = tts.generate(sentence, sid=sid, speed=1.0)
            spent = time.time() - t
            took += spent
            first = first or spent
            samples.extend(audio.samples)
        secs = len(samples) / audio.sample_rate
        print(f"{vname}: {secs:.1f}s of speech made in {took:.2f}s, first sentence ready in {first:.2f}s")
        pcm = (np.clip(np.array(samples), -1, 1) * 32767).astype("<i2")
        with wave.open(str(out / f"kokoro-{vname}-{lname}.wav"), "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(audio.sample_rate); w.writeframes(pcm.tobytes())

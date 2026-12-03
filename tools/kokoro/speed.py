"""Times Kokoro with different model files and thread counts.

Usage: python speed.py <folder with models, voices.bin, tokens.txt, lexicon-en-us.txt>
"""
import sys, time, pathlib, os
import sherpa_onnx

src = pathlib.Path(sys.argv[1])
words = str(pathlib.Path(__file__).parents[2] / "GameRoom/Kokoro/game-words.txt")
text = ["Your turn.", "Ava fires at B seven.", "Marcus rolls three dice and keeps two fives for one hundred points."]
print("cpus:", os.cpu_count())
for model in ["model.int8.onnx", "model.onnx"]:
    for threads in [1, 2, 4]:
        tts = sherpa_onnx.OfflineTts(sherpa_onnx.OfflineTtsConfig(model=sherpa_onnx.OfflineTtsModelConfig(
            kokoro=sherpa_onnx.OfflineTtsKokoroModelConfig(
                model=str(src / model), voices=str(src / "voices.bin"), tokens=str(src / "tokens.txt"),
                lexicon=str(src / "lexicon-en-us.txt") + "," + words),
            num_threads=threads)))
        tts.generate("Warm up.", sid=10)
        for line in text:
            t = time.time()
            a = tts.generate(line, sid=10)
            took = time.time() - t
            print(f"{model} threads {threads}: '{line}' {len(a.samples)/a.sample_rate:.1f}s of speech in {took:.2f}s")

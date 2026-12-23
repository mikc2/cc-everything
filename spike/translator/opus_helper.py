"""Long-lived Opus-MT translator for OpusTranslator.swift. A spike, not a shipping design.

usage: opus_helper.py MODEL_DIR TARGET_TOKEN

One JSON object per line. Once the model is loaded it writes {"ready": true, ...}. Then each
request {"id": 1, "text": "..."} gets {"id": 1, "text": "..."} or {"id": 1, "error": "..."}.
It exits when stdin closes, which also happens when the parent dies.
"""

import json
import os
import queue
import re
import signal
import sys
import threading

THREADS = 4
# After . ! or ?, and any closing quote, where a capital or an opening quote follows. Not after a
# title or an initial.
BOUNDARY = re.compile(
    r"""(?<!\bMr\.)(?<!\bMrs\.)(?<!\bMs\.)(?<!\bDr\.)(?<!\bSt\.)(?<!\b[A-HJ-Z]\.)"""
    r"""(?:(?<=[.!?])|(?<=[.!?]["']))\s+(?=["']?[A-Z])"""
)


def sentences(line):
    """The model translates one sentence, and drops the rest of a line that holds several."""
    return BOUNDARY.split(line.strip())


def send(message):
    try:
        sys.stdout.buffer.write(json.dumps(message).encode() + b"\n")
        sys.stdout.buffer.flush()
    except OSError:
        os._exit(0)


def main():
    model_dir, target = sys.argv[1], sys.argv[2]
    # The parent may still have lines to translate after it is told to stop, so only a closed
    # stdin (or SIGKILL) ends this process. Foundation starts it in its own process group, so a
    # terminal's Ctrl-C does not reach it anyway; this covers a signal sent to it directly.
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, signal.SIG_IGN)

    requests = queue.Queue()

    def read():
        for line in sys.stdin.buffer:
            requests.put(line)
        os._exit(0)

    threading.Thread(target=read, daemon=True).start()

    import ctranslate2
    import opencc
    import sentencepiece

    # Asked for Traditional Chinese, the model still writes some Simplified characters.
    traditional = opencc.OpenCC("s2tw")

    source = sentencepiece.SentencePieceProcessor(model_file=os.path.join(model_dir, "source.spm"))
    output = sentencepiece.SentencePieceProcessor(model_file=os.path.join(model_dir, "target.spm"))
    with open(os.path.join(model_dir, "shared_vocabulary.json"), encoding="utf-8") as file:
        if target not in set(json.load(file)):
            sys.exit(f"{target} is not in the model's vocabulary")
    with open(os.path.join(model_dir, "config.json"), encoding="utf-8") as file:
        # The model needs the end token. The converter may or may not add it itself.
        end = [] if json.load(file)["add_source_eos"] else ["</s>"]
    translator = ctranslate2.Translator(model_dir, device="cpu", intra_threads=THREADS)
    send({"ready": True, "computeType": translator.compute_type, "threads": THREADS})

    while True:
        request = json.loads(requests.get())
        try:
            # The language token is a token of its own, never part of the text.
            batch = [
                [target] + source.encode(sentence, out_type=str) + end
                for sentence in sentences(request["text"])
            ]
            results = translator.translate_batch(batch, beam_size=4, max_decoding_length=512)
            chinese = traditional.convert(
                " ".join(output.decode(result.hypotheses[0]) for result in results)
            )
            send({"id": request["id"], "text": chinese})
        except Exception as error:
            send({"id": request["id"], "error": f"{type(error).__name__}: {error}"})


if __name__ == "__main__":
    main()

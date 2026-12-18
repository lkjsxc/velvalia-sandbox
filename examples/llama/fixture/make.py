#!/usr/bin/env python3
"""Writes a tiny synthetic llama2.c v0 checkpoint and tokenizer.

The weights come from a fixed linear congruential generator, so the files are
reproducible byte for byte. The model is small enough for the interpreter and
still exercises grouped-query attention (4 query heads over 2 key/value heads),
an unshared classifier (negative vocab_size), byte-fallback pieces and merges.
Usage: make.py OUTPUT_DIRECTORY

expected-N.txt came from upstream llama2.c run.c (commit 350e04fe, cc -O3) with
`run tiny.bin -z tiny-tokenizer.bin -t 0 -n 0 -i PROMPT` for the three prompts
in tools/llama-test.sh. SHA256SUMS pins all five files.
"""
import struct
import sys

DIM, HIDDEN, LAYERS, HEADS, KV_HEADS, VOCAB, SEQ = 16, 40, 2, 4, 2, 320, 32


class Lcg:
    def __init__(self, seed):
        self.state = seed

    def uniform(self, scale):
        self.state = (self.state * 6364136223846793005 + 1442695040888963407) % 2**64
        return ((self.state >> 40) / 2**24 * 2.0 - 1.0) * scale


def floats(rng, count, scale):
    return [rng.uniform(scale) for _ in range(count)]


def checkpoint():
    rng = Lcg(20261218)
    head = DIM // HEADS
    kv_dim = DIM * KV_HEADS // HEADS
    tensors = [
        floats(rng, VOCAB * DIM, 1.0),
        [1.0 + rng.uniform(0.2) for _ in range(LAYERS * DIM)],
        floats(rng, LAYERS * DIM * DIM, 0.5),
        floats(rng, LAYERS * kv_dim * DIM, 0.5),
        floats(rng, LAYERS * kv_dim * DIM, 0.5),
        floats(rng, LAYERS * DIM * DIM, 0.5),
        [1.0 + rng.uniform(0.2) for _ in range(LAYERS * DIM)],
        floats(rng, LAYERS * HIDDEN * DIM, 0.5),
        floats(rng, LAYERS * DIM * HIDDEN, 0.5),
        floats(rng, LAYERS * HIDDEN * DIM, 0.5),
        [1.0 + rng.uniform(0.2) for _ in range(DIM)],
        [0.0] * (SEQ * head),  # legacy RoPE tables, unused
        floats(rng, VOCAB * DIM, 2.0),  # unshared classifier
    ]
    out = struct.pack("<7i", DIM, HIDDEN, LAYERS, HEADS, KV_HEADS, -VOCAB, SEQ)
    for tensor in tensors:
        out += struct.pack("<%df" % len(tensor), *tensor)
    return out


def tokenizer():
    pieces = [b"<unk>", b"\n<s>\n", b"\n</s>\n"]
    pieces += [b"<0x%02X>" % byte for byte in range(256)]
    words = [b" ", b"e", b"n", b"o", b"c", b"u", b"p", b"t", b"i", b"m", b"a", b"O", b"h",
             b"on", b"ce", b"On", b"Once", b" Once", b"up", b"pon", b"upon", b" upon",
             b"ti", b"me", b"time", b" time", b" a", b" the", b"he", b"th", b"\xc3\xa9",
             b"\xe2\x98\x83", b" story", b"!", b".", b"\n"]
    pieces += words
    while len(pieces) < VOCAB:
        pieces.append(b" w%d" % len(pieces))
    rng = Lcg(7)
    out = struct.pack("<I", max(len(piece) for piece in pieces))
    for index, piece in enumerate(pieces):
        score = -1000.0 if index < 259 else -float(len(pieces) - index) + rng.uniform(0.5) + len(piece)
        out += struct.pack("<fi", score, len(piece)) + piece
    return out


def main():
    target = sys.argv[1]
    with open(target + "/tiny.bin", "wb") as handle:
        handle.write(checkpoint())
    with open(target + "/tiny-tokenizer.bin", "wb") as handle:
        handle.write(tokenizer())


main()

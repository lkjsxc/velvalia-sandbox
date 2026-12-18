#!/usr/bin/env python3
import struct
import sys

DIM, HIDDEN, LAYERS, HEADS, KV_HEADS, VOCAB, SEQ = 256, 64, 1, 4, 2, 320, 16
HEAD = DIM // HEADS
KV_DIM = DIM * KV_HEADS // HEADS


class Lcg:
    def __init__(self, seed):
        self.state = seed

    def uniform(self, scale):
        self.state = (self.state * 6364136223846793005 + 1442695040888963407) % 2**64
        return ((self.state >> 40) / 2**24 * 2.0 - 1.0) * scale


def f32(value):
    return struct.unpack('<f', struct.pack('<f', value))[0]


def f16(value):
    return struct.unpack('<e', struct.pack('<e', value))[0]


def floats(rng, count, scale):
    return [f32(rng.uniform(scale)) for _ in range(count)]


def quantize_q4_0(values):
    assert len(values) % 32 == 0
    output = bytearray()
    decoded = []
    for base in range(0, len(values), 32):
        block = values[base:base + 32]
        maximum = block[0]
        for value in block[1:]:
            if abs(value) > abs(maximum):
                maximum = value
        delta = f32(maximum / -8.0)
        inverse = f32(1.0 / delta) if delta != 0.0 else 0.0
        packed = bytearray(16)
        for j in range(16):
            first = f32(block[j] * inverse)
            second = f32(block[j + 16] * inverse)
            low = min(15, max(0, int(f32(first + 8.5))))
            high = min(15, max(0, int(f32(second + 8.5))))
            packed[j] = low | (high << 4)
        raw_delta = struct.pack('<e', delta)
        output += raw_delta + packed
        decoded_delta = f16(delta)
        block_decoded = [0.0] * 32
        for j in range(16):
            low = (packed[j] & 15) - 8
            high = (packed[j] >> 4) - 8
            block_decoded[j] = f32(low * decoded_delta)
            block_decoded[j + 16] = f32(high * decoded_delta)
        decoded += block_decoded
    return bytes(output), decoded


def quantize_q6_k(values):
    assert len(values) % 256 == 0
    output = bytearray()
    decoded = []
    for base in range(0, len(values), 256):
        quantized = [max(-32, min(31, int(round(value)))) for value in values[base:base + 256]]
        ql = bytearray(128)
        qh = bytearray(64)
        for part in range(2):
            ql_base = part * 64
            qh_base = part * 32
            for l in range(32):
                for group in range(4):
                    index = part * 128 + group * 32 + l
                    value = quantized[index] + 32
                    if group == 0:
                        at = ql_base + l
                        ql[at] = (ql[at] & 0xf0) | (value & 15)
                        at = qh_base + l
                        qh[at] = (qh[at] & 0xfc) | ((value >> 4) & 3)
                    elif group == 1:
                        at = ql_base + l + 32
                        ql[at] = (ql[at] & 0xf0) | (value & 15)
                        at = qh_base + l
                        qh[at] = (qh[at] & 0xf3) | (((value >> 4) & 3) << 2)
                    elif group == 2:
                        at = ql_base + l
                        ql[at] = (ql[at] & 0x0f) | ((value & 15) << 4)
                        at = qh_base + l
                        qh[at] = (qh[at] & 0xcf) | (((value >> 4) & 3) << 4)
                    else:
                        at = ql_base + l + 32
                        ql[at] = (ql[at] & 0x0f) | ((value & 15) << 4)
                        at = qh_base + l
                        qh[at] = (qh[at] & 0x3f) | (((value >> 4) & 3) << 6)
        output += ql + qh + struct.pack('<16b', *([1] * 16)) + struct.pack('<e', 1.0)
        decoded += [f32(value) for value in quantized]
    return bytes(output), decoded


def gguf_string(value):
    raw = value.encode('utf-8')
    return struct.pack('<Q', len(raw)) + raw


def metadata_string(value):
    return gguf_string(value)


def metadata_array(element_type, values, encode):
    return struct.pack('<IQ', element_type, len(values)) + b''.join(encode(value) for value in values)


def tokenizer_parts():
    pieces = [b'<unk>', b'\n<s>\n', b'\n</s>\n']
    pieces += [b'<0x%02X>' % byte for byte in range(256)]
    words = [b' ', b'e', b'n', b'o', b'c', b'u', b'p', b't', b'i', b'm', b'a', b'O', b'h',
             b'on', b'ce', b'On', b'Once', b' Once', b'up', b'pon', b'upon', b' upon',
             b'ti', b'me', b'time', b' time', b' a', b' the', b'he', b'th', b'\xc3\xa9',
             b'\xe2\x98\x83', b' story', b'!', b'.', b'\n']
    pieces += words
    while len(pieces) < VOCAB:
        pieces.append(b' w%d' % len(pieces))
    rng = Lcg(7)
    scores = []
    for index, piece in enumerate(pieces):
        score = -1000.0 if index < 259 else -float(len(pieces) - index) + rng.uniform(0.5) + len(piece)
        scores.append(f32(score))
    return pieces, scores


def make_files(target):
    rng = Lcg(20261218)
    tensors = {}

    def put(name, dimensions, values, kind=2):
        tensors[name] = (dimensions, values, kind)

    put('token_embd.weight', (DIM, VOCAB), floats(rng, VOCAB * DIM, 1.0))
    put('blk.0.attn_norm.weight', (DIM,), [f32(1.0 + rng.uniform(0.2)) for _ in range(DIM)], 0)
    put('blk.0.attn_q.weight', (DIM, DIM), floats(rng, DIM * DIM, 0.5))
    put('blk.0.attn_k.weight', (DIM, KV_DIM), floats(rng, KV_DIM * DIM, 0.5))
    put('blk.0.attn_v.weight', (DIM, KV_DIM), floats(rng, KV_DIM * DIM, 0.5))
    put('blk.0.attn_output.weight', (DIM, DIM), floats(rng, DIM * DIM, 0.5))
    put('blk.0.ffn_norm.weight', (DIM,), [f32(1.0 + rng.uniform(0.2)) for _ in range(DIM)], 0)
    put('blk.0.ffn_gate.weight', (DIM, HIDDEN), floats(rng, HIDDEN * DIM, 0.5))
    put('blk.0.ffn_down.weight', (HIDDEN, DIM), floats(rng, DIM * HIDDEN, 0.5))
    put('blk.0.ffn_up.weight', (DIM, HIDDEN), floats(rng, HIDDEN * DIM, 0.5))
    put('output_norm.weight', (DIM,), [f32(1.0 + rng.uniform(0.2)) for _ in range(DIM)], 0)
    put('output.weight', (DIM, VOCAB), floats(rng, VOCAB * DIM, 2.0), 14)

    encoded = {}
    decoded = {}
    for name, (dimensions, values, kind) in tensors.items():
        if kind == 2:
            raw, values = quantize_q4_0(values)
        elif kind == 14:
            raw, values = quantize_q6_k(values)
        elif kind == 0:
            raw = struct.pack('<%df' % len(values), *values)
        else:
            raise AssertionError(kind)
        encoded[name] = (dimensions, kind, raw)
        decoded[name] = values

    pieces, scores = tokenizer_parts()
    gguf_pieces = [piece.replace(b' ', '▁'.encode('utf-8')) for piece in pieces]
    metadata = []

    def add(key, kind, payload):
        metadata.append((key, kind, payload))

    add('general.architecture', 8, metadata_string('llama'))
    add('general.alignment', 4, struct.pack('<I', 32))
    add('general.quantization_version', 4, struct.pack('<I', 2))
    add('general.file_type', 4, struct.pack('<I', 2))
    add('llama.context_length', 10, struct.pack('<Q', SEQ))
    add('llama.embedding_length', 10, struct.pack('<Q', DIM))
    add('llama.block_count', 10, struct.pack('<Q', LAYERS))
    add('llama.feed_forward_length', 10, struct.pack('<Q', HIDDEN))
    add('llama.rope.dimension_count', 10, struct.pack('<Q', HEAD))
    add('llama.attention.head_count', 10, struct.pack('<Q', HEADS))
    add('llama.attention.head_count_kv', 10, struct.pack('<Q', KV_HEADS))
    add('llama.attention.layer_norm_rms_epsilon', 6, struct.pack('<f', 0.00001))
    add('llama.rope.freq_base', 6, struct.pack('<f', 10000.0))
    add('tokenizer.ggml.model', 8, metadata_string('llama'))
    add('tokenizer.ggml.tokens', 9, metadata_array(8, gguf_pieces, gguf_string_bytes))
    add('tokenizer.ggml.scores', 9, metadata_array(6, scores, lambda value: struct.pack('<f', value)))
    add('tokenizer.ggml.token_type', 9, metadata_array(5, [2, 3, 3] + [6] * 256 + [1] * (VOCAB - 259), lambda value: struct.pack('<i', value)))
    add('tokenizer.ggml.merges', 9, metadata_array(8, [], gguf_string_bytes))
    add('tokenizer.ggml.bos_token_id', 4, struct.pack('<I', 1))
    add('tokenizer.ggml.eos_token_id', 4, struct.pack('<I', 2))
    add('tokenizer.ggml.unknown_token_id', 4, struct.pack('<I', 0))

    records = []
    offset = 0
    for name, (dimensions, kind, raw) in encoded.items():
        records.append((name, dimensions, kind, offset, raw))
        offset = align(offset + len(raw), 32)

    header = struct.pack('<4sIQQ', b'GGUF', 3, len(records), len(metadata))
    for key, kind, payload in metadata:
        header += gguf_string(key) + struct.pack('<I', kind) + payload
    for name, dimensions, kind, offset, raw in records:
        header += gguf_string(name)
        header += struct.pack('<I', len(dimensions))
        header += struct.pack('<%dQ' % len(dimensions), *dimensions)
        header += struct.pack('<IQ', kind, offset)
    header += b'\0' * (align(len(header), 32) - len(header))
    body = bytearray()
    for name, dimensions, kind, offset, raw in records:
        assert len(body) == offset, (name, len(body), offset)
        body += raw
        body += b'\0' * (align(len(body), 32) - len(body))
    with open(target + '/tiny-q4.gguf', 'wb') as handle:
        handle.write(header + body)

    legacy = [
        decoded['token_embd.weight'],
        decoded['blk.0.attn_norm.weight'],
        decoded['blk.0.attn_q.weight'],
        decoded['blk.0.attn_k.weight'],
        decoded['blk.0.attn_v.weight'],
        decoded['blk.0.attn_output.weight'],
        decoded['blk.0.ffn_norm.weight'],
        decoded['blk.0.ffn_gate.weight'],
        decoded['blk.0.ffn_down.weight'],
        decoded['blk.0.ffn_up.weight'],
        decoded['output_norm.weight'],
        [0.0] * (SEQ * HEAD),
        decoded['output.weight'],
    ]
    with open(target + '/tiny-q4.bin', 'wb') as handle:
        handle.write(struct.pack('<7i', DIM, HIDDEN, LAYERS, HEADS, KV_HEADS, -VOCAB, SEQ))
        for values in legacy:
            handle.write(struct.pack('<%df' % len(values), *values))
    with open(target + '/tiny-q4-tokenizer.bin', 'wb') as handle:
        handle.write(struct.pack('<I', max(len(piece) for piece in pieces)))
        for piece, score in zip(pieces, scores):
            handle.write(struct.pack('<fi', score, len(piece)) + piece)


def gguf_string_bytes(value):
    return struct.pack('<Q', len(value)) + value


def align(value, alignment):
    return (value + alignment - 1) // alignment * alignment


def main():
    make_files(sys.argv[1])


main()

"""BLAKE3 reference for binary fixture generation."""
from __future__ import annotations

import struct
from typing import List, Sequence, Tuple


# ---------------------------------------------------------------------------
# Pure-Python BLAKE3 (standard single-threaded spec: 1024-byte chunks, CV
# stack parent chaining, 7 rounds, IV / MSG_PERM schedule)
# ---------------------------------------------------------------------------

_IV = (
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
)
_MSG_PERM = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
_CHUNK_START = 1
_CHUNK_END = 2
_PARENT = 4
_ROOT = 8
_M32 = 0xFFFFFFFF


def _rotr32(x: int, n: int) -> int:
    return ((x >> n) | (x << (32 - n))) & _M32


def _compress(cv: Sequence[int], block_words: Sequence[int], counter: int,
              block_len: int, flags: int) -> List[int]:
    s = list(cv) + list(_IV[:4]) + [
        counter & _M32, (counter >> 32) & _M32, block_len, flags,
    ]
    m = list(block_words)
    for r in range(7):
        # Column step.
        s[0] = (s[0] + s[4] + m[0]) & _M32
        s[12] = _rotr32(s[12] ^ s[0], 16)
        s[8] = (s[8] + s[12]) & _M32
        s[4] = _rotr32(s[4] ^ s[8], 12)
        s[0] = (s[0] + s[4] + m[1]) & _M32
        s[12] = _rotr32(s[12] ^ s[0], 8)
        s[8] = (s[8] + s[12]) & _M32
        s[4] = _rotr32(s[4] ^ s[8], 7)

        s[1] = (s[1] + s[5] + m[2]) & _M32
        s[13] = _rotr32(s[13] ^ s[1], 16)
        s[9] = (s[9] + s[13]) & _M32
        s[5] = _rotr32(s[5] ^ s[9], 12)
        s[1] = (s[1] + s[5] + m[3]) & _M32
        s[13] = _rotr32(s[13] ^ s[1], 8)
        s[9] = (s[9] + s[13]) & _M32
        s[5] = _rotr32(s[5] ^ s[9], 7)

        s[2] = (s[2] + s[6] + m[4]) & _M32
        s[14] = _rotr32(s[14] ^ s[2], 16)
        s[10] = (s[10] + s[14]) & _M32
        s[6] = _rotr32(s[6] ^ s[10], 12)
        s[2] = (s[2] + s[6] + m[5]) & _M32
        s[14] = _rotr32(s[14] ^ s[2], 8)
        s[10] = (s[10] + s[14]) & _M32
        s[6] = _rotr32(s[6] ^ s[10], 7)

        s[3] = (s[3] + s[7] + m[6]) & _M32
        s[15] = _rotr32(s[15] ^ s[3], 16)
        s[11] = (s[11] + s[15]) & _M32
        s[7] = _rotr32(s[7] ^ s[11], 12)
        s[3] = (s[3] + s[7] + m[7]) & _M32
        s[15] = _rotr32(s[15] ^ s[3], 8)
        s[11] = (s[11] + s[15]) & _M32
        s[7] = _rotr32(s[7] ^ s[11], 7)

        # Diagonal step.
        s[0] = (s[0] + s[5] + m[8]) & _M32
        s[15] = _rotr32(s[15] ^ s[0], 16)
        s[10] = (s[10] + s[15]) & _M32
        s[5] = _rotr32(s[5] ^ s[10], 12)
        s[0] = (s[0] + s[5] + m[9]) & _M32
        s[15] = _rotr32(s[15] ^ s[0], 8)
        s[10] = (s[10] + s[15]) & _M32
        s[5] = _rotr32(s[5] ^ s[10], 7)

        s[1] = (s[1] + s[6] + m[10]) & _M32
        s[12] = _rotr32(s[12] ^ s[1], 16)
        s[11] = (s[11] + s[12]) & _M32
        s[6] = _rotr32(s[6] ^ s[11], 12)
        s[1] = (s[1] + s[6] + m[11]) & _M32
        s[12] = _rotr32(s[12] ^ s[1], 8)
        s[11] = (s[11] + s[12]) & _M32
        s[6] = _rotr32(s[6] ^ s[11], 7)

        s[2] = (s[2] + s[7] + m[12]) & _M32
        s[13] = _rotr32(s[13] ^ s[2], 16)
        s[8] = (s[8] + s[13]) & _M32
        s[7] = _rotr32(s[7] ^ s[8], 12)
        s[2] = (s[2] + s[7] + m[13]) & _M32
        s[13] = _rotr32(s[13] ^ s[2], 8)
        s[8] = (s[8] + s[13]) & _M32
        s[7] = _rotr32(s[7] ^ s[8], 7)

        s[3] = (s[3] + s[4] + m[14]) & _M32
        s[14] = _rotr32(s[14] ^ s[3], 16)
        s[9] = (s[9] + s[14]) & _M32
        s[4] = _rotr32(s[4] ^ s[9], 12)
        s[3] = (s[3] + s[4] + m[15]) & _M32
        s[14] = _rotr32(s[14] ^ s[3], 8)
        s[9] = (s[9] + s[14]) & _M32
        s[4] = _rotr32(s[4] ^ s[9], 7)

        if r < 6:
            m = [m[i] for i in _MSG_PERM]
    for i in range(8):
        s[i] ^= s[i + 8]
        s[i + 8] ^= cv[i]
    return s


def _words(data: bytes) -> List[int]:
    return list(struct.unpack("<16I", data.ljust(64, b"\x00")))


def _chunk_output(chunk: bytes, counter: int) -> Tuple[List[int], List[int], int, int, int]:
    """Return (cv, last_block_words, counter, block_len, flags) for a chunk."""
    n = len(chunk)
    n_blocks = max(1, (n + 63) // 64)
    cv = list(_IV)
    for b in range(n_blocks - 1):
        off = b * 64
        blk = chunk[off:off + 64]
        flags = _CHUNK_START if b == 0 else 0
        cv = _compress(cv, _words(blk), counter, len(blk), flags)[:8]
    last_off = (n_blocks - 1) * 64
    last = chunk[last_off:n]
    flags = _CHUNK_END | (_CHUNK_START if n_blocks == 1 else 0)
    return cv, _words(last), counter, len(last), flags


def _output_cv(out: Tuple[List[int], List[int], int, int, int]) -> List[int]:
    cv, words, counter, block_len, flags = out
    return _compress(cv, words, counter, block_len, flags)[:8]


def _parent_output(left: Sequence[int], right: Sequence[int]) -> Tuple[List[int], List[int], int, int, int]:
    return list(_IV), list(left) + list(right), 0, 64, _PARENT


def blake3(data: bytes) -> bytes:
    n = len(data)
    if n <= 1024:
        cv, words, counter, block_len, flags = _chunk_output(data, 0)
        root = _compress(cv, words, counter, block_len, flags | _ROOT)[:8]
        return struct.pack("<8I", *root)

    n_chunks = (n + 1023) // 1024
    cv_stack: List[List[int]] = []
    for i in range(n_chunks - 1):
        chunk = data[i * 1024:(i + 1) * 1024]
        cv = _output_cv(_chunk_output(chunk, i))
        total = i + 1
        while (total & 1) == 0:
            cv = _output_cv(_parent_output(cv_stack.pop(), cv))
            total >>= 1
        cv_stack.append(cv)

    last_chunk = data[(n_chunks - 1) * 1024:]
    out = _chunk_output(last_chunk, n_chunks - 1)
    for left in reversed(cv_stack):
        out = _parent_output(left, _output_cv(out))
    cv, words, counter, block_len, flags = out
    root = _compress(cv, words, counter, block_len, flags | _ROOT)[:8]
    return struct.pack("<8I", *root)

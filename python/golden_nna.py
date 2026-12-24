#!/usr/bin/env python3
"""Bit-exact golden model of the int8 accelerator GEMM and requantize units."""
from __future__ import annotations

import numpy as np


def gemm_i8(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    a = np.asarray(a, dtype=np.int8)
    b = np.asarray(b, dtype=np.int8)
    return a.astype(np.int32) @ b.astype(np.int32)


def requant_i8(acc: np.ndarray, bias: np.ndarray | None, scale: int, shift: int,
               zp: int, relu: bool) -> np.ndarray:
    acc = np.asarray(acc, dtype=np.int32)
    flat = acc.reshape(-1)
    n = acc.shape[-1]
    out = np.empty(flat.shape[0], dtype=np.int8)
    for i, v in enumerate(flat):
        x = int(v) + (int(bias[i % n]) if bias is not None else 0)
        prod = x * int(scale)
        if shift:
            rnd = 1 << (shift - 1)
            val = (prod + rnd) >> shift
        else:
            val = prod
        val = int(val) + int(zp)
        if val > 127:
            val = 127
        if val < -128:
            val = -128
        if relu and val < zp:
            val = zp
        out[i] = np.int8(val)
    return out.reshape(acc.shape)


def infer_mlp(image_i8: np.ndarray, model: dict) -> tuple[int, np.ndarray]:
    x = image_i8.reshape(1, -1).astype(np.int8)
    acc1 = gemm_i8(x, model["w1"])
    h = requant_i8(acc1, model["b1"], model["scale1"], model["shift1"], model["zp"], True)
    acc2 = gemm_i8(h, model["w2"])
    logits = requant_i8(acc2, model["b2"], model["scale2"], model["shift2"], model["zp"], False)
    pred = int(np.argmax(logits.reshape(-1)))
    return pred, logits.reshape(-1)

#!/usr/bin/env python3
"""Train a small MLP on MNIST, quantize to int8, and export C arrays."""
from __future__ import annotations

import argparse
import gzip
import os
import struct
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader, TensorDataset

from golden_nna import infer_mlp


def read_idx_images(path: Path) -> np.ndarray:
    with open(path, "rb") as f:
        magic, n, rows, cols = struct.unpack(">IIII", f.read(16))
        if magic != 2051:
            raise ValueError(f"bad image magic {magic} in {path}")
        data = np.frombuffer(f.read(), dtype=np.uint8)
    return data.reshape(n, rows * cols)


def read_idx_labels(path: Path) -> np.ndarray:
    with open(path, "rb") as f:
        magic, n = struct.unpack(">II", f.read(8))
        if magic != 2049:
            raise ValueError(f"bad label magic {magic} in {path}")
        data = np.frombuffer(f.read(), dtype=np.uint8)
    return data.reshape(n)


def maybe_gunzip(path: Path) -> Path:
    if path.exists():
        return path
    gz = Path(str(path) + ".gz")
    if gz.exists():
        with gzip.open(gz, "rb") as src, open(path, "wb") as dst:
            dst.write(src.read())
        return path
    raise FileNotFoundError(path)


class MLP(nn.Module):
    def __init__(self) -> None:
        super().__init__()
        self.fc1 = nn.Linear(784, 64)
        self.fc2 = nn.Linear(64, 10)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        x = torch.relu(self.fc1(x))
        return self.fc2(x)


def choose_scale_shift(max_abs: float, target: float = 127.0) -> tuple[int, int]:
    """Pick integer scale and shift so round(x * scale / 2^shift) ~= x * target/max_abs."""
    if max_abs <= 0:
        return 1, 0
    real = target / max_abs
    shift = 16
    scale = int(round(real * (1 << shift)))
    if scale == 0:
        scale = 1
    while scale > 0x3FFFFFFF and shift > 0:
        shift -= 1
        scale = int(round(real * (1 << shift)))
        if scale == 0:
            scale = 1
    return scale, shift


def quantize_weights(w: np.ndarray) -> tuple[np.ndarray, float]:
    max_abs = float(np.max(np.abs(w)))
    scale = max_abs / 127.0 if max_abs > 0 else 1.0
    q = np.clip(np.round(w / scale), -127, 127).astype(np.int8)
    return q, scale


def c_array(name: str, arr: np.ndarray, ctype: str) -> str:
    flat = arr.reshape(-1)
    lines = [f"static const {ctype} {name}[{flat.size}] = {{"]
    row = []
    for i, v in enumerate(flat):
        row.append(str(int(v)))
        if len(row) == 16:
            lines.append("    " + ", ".join(row) + ",")
            row = []
    if row:
        lines.append("    " + ", ".join(row))
    lines.append("};")
    return "\n".join(lines)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="data/mnist")
    ap.add_argument("--out", default="sw/generated")
    ap.add_argument("--epochs", type=int, default=4)
    ap.add_argument("--rtl-images", type=int, default=20)
    args = ap.parse_args()

    data = Path(args.data)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    x_train = read_idx_images(maybe_gunzip(data / "train-images-idx3-ubyte"))
    y_train = read_idx_labels(maybe_gunzip(data / "train-labels-idx1-ubyte"))
    x_test = read_idx_images(maybe_gunzip(data / "t10k-images-idx3-ubyte"))
    y_test = read_idx_labels(maybe_gunzip(data / "t10k-labels-idx1-ubyte"))

    torch.manual_seed(1)
    model = MLP()
    opt = torch.optim.Adam(model.parameters(), lr=1e-3)
    loss_fn = nn.CrossEntropyLoss()

    xt = torch.from_numpy(x_train.astype(np.float32) / 255.0)
    yt = torch.from_numpy(y_train.astype(np.int64))
    loader = DataLoader(TensorDataset(xt, yt), batch_size=128, shuffle=True)

    model.train()
    for epoch in range(args.epochs):
        total = 0.0
        n = 0
        for xb, yb in loader:
            opt.zero_grad()
            logits = model(xb)
            loss = loss_fn(logits, yb)
            loss.backward()
            opt.step()
            total += float(loss.item()) * xb.size(0)
            n += xb.size(0)
        print(f"epoch {epoch + 1} loss {total / n:.4f}")

    model.eval()
    with torch.no_grad():
        xtest = torch.from_numpy(x_test.astype(np.float32) / 255.0)
        pred = model(xtest).argmax(dim=1).numpy()
    fp_acc = float((pred == y_test).mean())
    print(f"float_test_accuracy {fp_acc:.4f}")

    w1 = model.fc1.weight.detach().numpy().T  # [784, 64]
    b1 = model.fc1.bias.detach().numpy()
    w2 = model.fc2.weight.detach().numpy().T  # [64, 10]
    b2 = model.fc2.bias.detach().numpy()

    # Input quantization: pixels in [0,1] mapped to int8 [0, 127] with zp 0.
    # Use a fixed input scale of 1/127 so pixel 255 -> 127.
    x_scale = 1.0 / 127.0

    w1_q, w1_scale = quantize_weights(w1)
    w2_q, w2_scale = quantize_weights(w2)

    # Hidden activation scale: collect float hidden max on a train subset.
    with torch.no_grad():
        h = torch.relu(model.fc1(xt[:4096])).numpy()
    h_max = float(np.max(h)) if h.size else 1.0
    h_scale = h_max / 127.0 if h_max > 0 else 1.0

    # Integer GEMM produces acc ~= (x_real/x_scale) * (w_real/w_scale)
    # Desired hidden_q ~= h_real / h_scale
    # h_real ~= acc * x_scale * w_scale
    # hidden_q ~= acc * (x_scale * w_scale / h_scale)
    scale1, shift1 = choose_scale_shift(1.0 / (x_scale * w1_scale / h_scale))
    # Wait: we need multiplier M = x_scale * w_scale / h_scale, then
    # hidden = round(acc * M). choose_scale_shift above was inverted. Fix below.

    def mult_shift(real_mult: float) -> tuple[int, int]:
        shift = 16
        scale = int(round(real_mult * (1 << shift)))
        if scale <= 0:
            scale = 1
        while scale > 0x3FFFFFFF and shift > 0:
            shift -= 1
            scale = int(round(real_mult * (1 << shift))) or 1
        return scale, shift

    m1 = (x_scale * w1_scale) / h_scale
    scale1, shift1 = mult_shift(m1)
    m2 = (h_scale * w2_scale) / 1.0  # logits kept in a common scale; argmax is invariant
    # For the second layer we only need argmax, so any positive scale works.
    # Still requantize to int8 for a uniform pipeline.
    logit_scale = 1.0
    # Use a conservative logit scale from float logits.
    with torch.no_grad():
        logits_f = model(xt[:4096]).numpy()
    logit_max = float(np.max(np.abs(logits_f))) or 1.0
    m2 = (h_scale * w2_scale) / (logit_max / 127.0)
    scale2, shift2 = mult_shift(m2)

    # Bias in accumulator domain: bias_real / (x_scale * w_scale)
    b1_q = np.round(b1 / (x_scale * w1_scale)).astype(np.int32)
    b2_q = np.round(b2 / (h_scale * w2_scale)).astype(np.int32)

    qmodel = {
        "w1": w1_q, "b1": b1_q, "w2": w2_q, "b2": b2_q,
        "scale1": scale1, "shift1": shift1, "scale2": scale2, "shift2": shift2,
        "zp": 0,
    }

    def quant_image(img_u8: np.ndarray) -> np.ndarray:
        # pixel/255 / x_scale = pixel/255 * 127
        q = np.clip(np.round(img_u8.astype(np.float32) * (127.0 / 255.0)), 0, 127)
        return q.astype(np.int8)

    correct = 0
    for i in range(len(x_test)):
        pred_i, _ = infer_mlp(quant_image(x_test[i]), qmodel)
        if pred_i == int(y_test[i]):
            correct += 1
    int_acc = correct / len(x_test)
    print(f"int8_golden_test_accuracy {int_acc:.4f} correct {correct} total {len(x_test)}")

    # Export C header
    hdr = out / "mnist_model.h"
    with open(hdr, "w", encoding="utf-8") as f:
        f.write("#ifndef MNIST_MODEL_H\n#define MNIST_MODEL_H\n#include <stdint.h>\n\n")
        f.write("#define MNIST_IN 784\n#define MNIST_H 64\n#define MNIST_OUT 10\n")
        f.write(f"#define MNIST_SCALE1 {scale1}\n#define MNIST_SHIFT1 {shift1}\n")
        f.write(f"#define MNIST_SCALE2 {scale2}\n#define MNIST_SHIFT2 {shift2}\n")
        f.write("#define MNIST_ZP 0\n\n")
        f.write(c_array("mnist_w1", w1_q, "int8_t") + "\n\n")
        f.write(c_array("mnist_b1", b1_q, "int32_t") + "\n\n")
        f.write(c_array("mnist_w2", w2_q, "int8_t") + "\n\n")
        f.write(c_array("mnist_b2", b2_q, "int32_t") + "\n\n")
        f.write("#endif\n")

    n_rtl = min(args.rtl_images, len(x_test))
    img_h = out / "mnist_rtl_images.h"
    with open(img_h, "w", encoding="utf-8") as f:
        f.write("#ifndef MNIST_RTL_IMAGES_H\n#define MNIST_RTL_IMAGES_H\n#include <stdint.h>\n")
        f.write(f"#define MNIST_RTL_COUNT {n_rtl}\n")
        imgs = np.stack([quant_image(x_test[i]) for i in range(n_rtl)])
        f.write(c_array("mnist_rtl_images", imgs, "int8_t") + "\n")
        f.write(c_array("mnist_rtl_labels", y_test[:n_rtl], "uint8_t") + "\n")
        f.write("#endif\n")

    meta = out / "quant_meta.txt"
    with open(meta, "w", encoding="utf-8") as f:
        f.write(f"float_test_accuracy {fp_acc:.6f}\n")
        f.write(f"int8_golden_test_accuracy {int_acc:.6f}\n")
        f.write(f"int8_golden_correct {correct}\n")
        f.write(f"int8_golden_total {len(x_test)}\n")
        f.write(f"scale1 {scale1} shift1 {shift1}\n")
        f.write(f"scale2 {scale2} shift2 {shift2}\n")
        f.write(f"x_scale {x_scale} w1_scale {w1_scale} h_scale {h_scale} w2_scale {w2_scale}\n")

    print(f"wrote {hdr}")
    print(f"wrote {img_h}")


if __name__ == "__main__":
    main()

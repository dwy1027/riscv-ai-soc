#!/usr/bin/env bash
# Download the MNIST IDX files into data/mnist/. Not committed to git.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/data/mnist"
mkdir -p "$DEST"
BASE="https://storage.googleapis.com/cvdf-datasets/mnist"
for f in train-images-idx3-ubyte.gz train-labels-idx1-ubyte.gz \
         t10k-images-idx3-ubyte.gz t10k-labels-idx1-ubyte.gz; do
  if [[ ! -f "$DEST/$f" && ! -f "$DEST/${f%.gz}" ]]; then
    echo "downloading $f"
    curl -fsSL "$BASE/$f" -o "$DEST/$f"
  fi
  if [[ -f "$DEST/$f" && ! -f "$DEST/${f%.gz}" ]]; then
    gzip -dk "$DEST/$f"
  fi
done
echo "MNIST ready in $DEST"

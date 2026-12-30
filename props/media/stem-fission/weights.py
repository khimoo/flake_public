"""Stem Fission v1-Large の重みを取得し、float16 にして WEIGHTS に置く。そろっていれば何もしない。

float32 の配布物は 4.1 GB あり、separate.py は float16 で計算するので、半分の大きさで持つ。
"""

import sys
import tempfile
from pathlib import Path

import torch

# StemSeparator は、この名前のファイルがあればそれを読む。取得元の版は、sha256 で固定する。
URL = "https://huggingface.co/facebook/stem-fission/resolve/42d524af9997186360cc6a5dcc227c6100ac178a"
SHA256 = {
    "stem-fission-v1-Large-encoder-8045edcd.pt": "8045edcdb23bb2c459b9a8ffc6d4654a3938d0bc255d7e64f1b551ba56318269",
    "stem-fission-v1-Large-vocals-9b7b98a7.pt": "9b7b98a72ad7f755ece33f4487fbeaedb1675a5706ea5548097a0d4332ce6331",
    "stem-fission-v1-Large-drums-d6cba0a7.pt": "d6cba0a7d0a549e09a0ade99a0e9678b76b4d3e05b6840b868324fe23a35fac2",
    "stem-fission-v1-Large-bass-ebeedc44.pt": "ebeedc44bbda1b64a4640c20b218326ae4bb34ce2ac99e070b604f1d72b54f5d",
}


def main(weights):
    weights.mkdir(parents=True, exist_ok=True)
    for name, digest in SHA256.items():
        target = weights / name
        if target.exists():
            continue
        print(f"stem-fission: {name} を取得する", file=sys.stderr, flush=True)
        # 途中で止まっても、欠けたファイルを完成品の名前で残さない。
        with tempfile.TemporaryDirectory(dir=weights, prefix=".partial-") as partial:
            original, converted = Path(partial, "float32.pt"), Path(partial, "float16.pt")
            torch.hub.download_url_to_file(f"{URL}/{name}", str(original), hash_prefix=digest)
            state = torch.load(original, map_location="cpu", weights_only=True)
            torch.save({key: tensor.to(torch.float16) for key, tensor in state.items()}, converted)
            converted.replace(target)


if __name__ == "__main__":
    main(Path(sys.argv[1]))

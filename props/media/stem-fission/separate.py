"""1 曲を Stem Fission v1-Large で分け、OUT_DIR/<ステム>.wav（32-bit float）に書く。

RX 6600（gfx1030）と PyTorch の ROCm 版では、上流のコードのままだと VRAM が足りない。
ここで足す分割は、どれも独立した計算を順に行うだけで、式は変えない。
設計判断: docs/architecture/mimikopi-env.md
"""

import argparse
import sys
import time
from functools import partial
from pathlib import Path

import torch
import torch.nn.functional as F
from torch import nn

STEMS = ("vocals", "drums", "bass", "other")
# GPU Queue の mimikopi の requiredVramMiB（6000）に、ROCm 自身の分も含めて収める。
VRAM_LIMIT = 5700 * 2**20
# 一度に計算する attention の重みの数。
ATTENTION_WEIGHTS = 64 * 2**20
# 周波数の層が一度に処理するフレームの数。8 秒の区切りは 801 フレーム。
FRAMES = 201

_attention = F.scaled_dot_product_attention


def split_attention(q, k, v, attn_mask=None, **kwargs):
    size = max(1, ATTENTION_WEIGHTS // (q.shape[1] * q.shape[-2] * k.shape[-2]))
    parts = zip(q.split(size), k.split(size), v.split(size))
    return torch.cat([_attention(a, b, c, attn_mask=attn_mask, **kwargs) for a, b, c in parts])


# 上流のモジュールは F を通して呼ぶので、import の前後どちらで差し替えても効く。
F.scaled_dot_product_attention = split_attention

from stem_fission import StemSeparator, load_audio, save_wav  # noqa: E402
from stem_fission.pipeline import CHUNK_LENGTH, QUALITY, SAMPLE_RATE  # noqa: E402
from stem_fission.separator import SpectralAttention  # noqa: E402


def split_spectral(module, x):
    return torch.cat([SpectralAttention.forward(module, part) for part in x.split(FRAMES, dim=1)], dim=1)


def split_conv(module, x):
    """3x3、padding 1 の畳み込みを、前後 1 フレームを重ねて分ける。"""
    frames = x.shape[2]
    x = F.pad(x, (0, 0, 1, 1))
    return torch.cat(
        [
            F.conv2d(x[:, :, start : min(start + FRAMES, frames) + 2], module.weight, module.bias, padding=(0, 1))
            for start in range(0, frames, FRAMES)
        ],
        dim=2,
    )


def split_frames(separator):
    for module in separator.modules():
        if isinstance(module, SpectralAttention):
            module.forward = partial(split_spectral, module)
        elif isinstance(module, nn.Conv2d):
            if module.kernel_size != (3, 3) or module.padding != (1, 1) or module.stride != (1, 1):
                raise RuntimeError(f"分け方を決めていない畳み込みがある: {module}")
            module.forward = partial(split_conv, module)


def chunk_count(samples, overlap):
    """StemSeparator が曲を分ける区切りの数。進み具合の表示にだけ使う。"""
    hop = CHUNK_LENGTH // overlap
    margin = CHUNK_LENGTH - hop
    return len(range(0, samples + (margin if samples > 2 * margin else 0), hop))


def show_progress(separator, total):
    separate_chunk = separator._separate_chunk
    done = 0

    def with_progress(chunk):
        nonlocal done
        start = time.monotonic()
        # GPU の計算が終わるのを待ってから時間を読む。
        result = separate_chunk(chunk).cpu().to(chunk.device)
        done += 1
        print(f"stem-fission: {done}/{total}（{time.monotonic() - start:.0f} 秒）", file=sys.stderr, flush=True)
        return result

    separator._separate_chunk = with_progress


def main():
    parser = argparse.ArgumentParser(prog="stem-fission-core separate")
    parser.add_argument("--weights", type=Path, required=True)
    parser.add_argument("--quality", choices=QUALITY, default="medium")
    parser.add_argument("--stems", default=",".join(STEMS))
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument("wav", type=Path)
    args = parser.parse_args()
    if not torch.cuda.is_available():
        sys.exit("stem-fission: GPU が見えない。mimikopi-gpu の中で実行する（CPU では 1 曲に何日もかかる）")

    torch.cuda.set_per_process_memory_fraction(VRAM_LIMIT / torch.cuda.get_device_properties(0).total_memory)
    # gfx1030 は bfloat16 を直接計算できず、float16 のほうが約 2 倍速い。
    torch.backends.cuda.allow_fp16_bf16_reduction_math_sdp(True)
    separator = StemSeparator.from_pretrained(
        "v1-Large",
        stems=args.stems.split(","),
        quality=args.quality,
        device="cuda",
        dtype=torch.float16,
        weights_dir=args.weights,
    )
    for module in separator.separators.values():
        split_frames(module)

    waveform, rate = load_audio(args.wav)
    samples = -(-waveform.shape[1] * SAMPLE_RATE // rate)
    show_progress(separator, chunk_count(samples, separator.overlap))
    stems = separator.separate(waveform, rate)
    args.out_dir.mkdir(parents=True, exist_ok=True)
    for name, stem in stems.items():
        save_wav(args.out_dir / f"{name}.wav", stem, rate)


if __name__ == "__main__":
    main()

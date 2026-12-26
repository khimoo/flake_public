"""The patched PolyStrata server with an engine that computes nothing, for polystrata.py.

    polystrata_engine.py TERMINAL PORT MODEL ARCH MODEL ARCH

It writes its events to /run/fake/events, and the VRAM of the loaded model to the fake GPU in /run/gpu.
While /run/fake/hold-EVENT exists, the server stays at that event. While /run/fake/hold-full exists, it has no room for a request.
"""

import json
from pathlib import Path
import struct
import sys
import tempfile
import threading
import time

terminal, port, *models = sys.argv[1:]
sys.path.insert(0, terminal)
from serve import server as S  # noqa: E402
from serve.frontend import ChatTemplate  # noqa: E402

FAKE = Path("/run/fake")
VRAM_USED = Path("/run/gpu/mem_info_vram_used")


def event(name, detail=""):
    with (FAKE / "events").open("a") as file:
        file.write(f"{name} {detail}".strip() + "\n")
    while (FAKE / f"hold-{name}").exists():
        time.sleep(0.01)


class Engine(S.MockEngine):
    def __init__(self, tok, name):
        super().__init__(tok, "</think>\n\nThe answer of " + name, max_context=32768)
        self.name, self.running, self.unloaded = name, False, True

    def alive(self):
        return self.running

    def restart(self):
        event("load", self.name)
        VRAM_USED.write_text(f"{7000 << 20}\n")
        self.running, self.unloaded = True, False

    def unload(self):
        if self.running:
            event("unload", self.name)
            self.running, self.unloaded = False, True
            VRAM_USED.write_text("0\n")

    close = unload

    def generate(self, ids, max_new, sampling, cancel, embeddings=None):
        event("compute", self.name)
        yield from super().generate(ids, max_new, sampling, cancel, embeddings)


def install(root, name, arch):
    """Write what the server reads to switch between models: a run config, a GGUF header and a tokenizer."""
    def text(value):
        return struct.pack("<Q", len(value)) + value.encode()
    fields = {"general.architecture": arch, "general.name": name}
    header = b"".join(text(key) + struct.pack("<I", 8) + text(value) for key, value in fields.items())
    header += text(f"{arch}.context_length") + struct.pack("<II", 4, 32768)
    (root / f"{name}.gguf").write_bytes(b"GGUF" + struct.pack("<IQQ", 3, 0, len(fields) + 1) + header)
    (root / name).mkdir()
    (root / name / "vocab.json").write_text("{}")
    (root / "engine").touch()
    config = root / f"strata-{name}.json"
    config.write_text(json.dumps({
        "exe": str(root / "engine"), "args": ["--model", str(root / f"{name}.gguf"), "--max-context", "32768"],
        "cwd": str(root), "tokenizer": str(root / name), "model_name": name, "lazy_load": True,
        "switch_on_request": True}))
    return config


tok = S.ByteTokenizer()
S.load_tokenizer = lambda path: tok
S.start_model = lambda cfg, tok, lazy=False: (Engine(tok, cfg["model_name"]), None, {}, None, [])
root = Path(tempfile.mkdtemp())
configs = [install(root, name, arch) for name, arch in zip(models[::2], models[1::2])]
VRAM_USED.write_text("0\n")
service = S.Service(Engine(tok, models[0]), tok, ChatTemplate(S.ROOT / "serve/chat_template.jinja"), model_name=models[0])
service.config_path, service.models_root = str(configs[0]), root
service.switch_on_request = True
reserve, release = service.reserve_inference, service.release_inference


def reserve_inference():
    event("admission")
    return not (FAKE / "hold-full").exists() and reserve()


def release_inference():
    release()
    event("released")


service.reserve_inference, service.release_inference = reserve_inference, release_inference
event("listen")
S.serve(service, port=int(port))
threading.Event().wait()

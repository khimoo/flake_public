"""Time Blender renders of one generated scene on each Cycles device and GPU backend.

    python3 props/media/blender-bench.py [--blender PATH] [--repeat N]

Each case runs in a fresh Blender process with --factory-startup and an empty
HOME, so user preferences and the Cycles GPU startup script do not affect it.
The first render of each process loads kernels and compiles shaders and is not
timed. Prints one JSON object per case with the timed renders in seconds.
"""
import argparse
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time

CASES = [
    {"name": "cycles-cpu", "engine": "CYCLES", "device": "CPU", "backend": "opengl"},
    {"name": "cycles-hip", "engine": "CYCLES", "device": "HIP", "backend": "opengl"},
    {"name": "eevee-vulkan", "engine": "BLENDER_EEVEE", "device": "CPU", "backend": "vulkan"},
    {"name": "eevee-opengl", "engine": "BLENDER_EEVEE", "device": "CPU", "backend": "opengl"},
]


def build_scene(engine, device):
    import bpy

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    for i in range(36):
        x, y = i % 6, i // 6
        bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=0.45, location=(x - 2.5, y - 2.5, 0.45))
        material = bpy.data.materials.new(f"m{i}")
        material.use_nodes = True
        bsdf = material.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (0.2 + x / 8, 0.3 + y / 10, 0.6, 1)
        bsdf.inputs["Roughness"].default_value = (i % 4) / 3
        bsdf.inputs["Metallic"].default_value = float(i % 3 == 0)
        bsdf.inputs["Transmission Weight"].default_value = float(i % 5 == 0)
        bpy.context.object.data.materials.append(material)
    bpy.ops.mesh.primitive_plane_add(size=20)
    bpy.ops.object.light_add(type="AREA", location=(0, 0, 6))
    bpy.context.object.data.energy = 2000
    bpy.context.object.data.size = 4
    bpy.ops.object.camera_add(location=(0, -9, 6), rotation=(0.95, 0, 0))
    scene.camera = bpy.context.object

    scene.render.engine = engine
    scene.render.resolution_x, scene.render.resolution_y = 960, 540
    scene.render.resolution_percentage = 100
    if engine == "CYCLES":
        cycles = scene.cycles
        cycles.samples = 128
        cycles.use_adaptive_sampling = False
        cycles.use_denoising = False
        cycles.seed = 0
        prefs = bpy.context.preferences.addons["cycles"].preferences
        if device == "CPU":
            cycles.device = "CPU"
        else:
            prefs.compute_device_type = device
            devices = prefs.get_devices_for_type(device)
            if not any(d.type == device for d in devices):
                raise SystemExit(f"no {device} device")
            for d in devices:
                d.use = d.type == device
            cycles.device = "GPU"
    else:
        scene.render.resolution_x, scene.render.resolution_y = 1920, 1080
        scene.eevee.taa_render_samples = 512


def run_in_blender(args):
    import bpy
    import gpu

    build_scene(args.engine, args.device)
    times = []
    for i in range(args.repeat + 1):
        start = time.perf_counter()
        bpy.ops.render.render()
        if i:
            times.append(time.perf_counter() - start)
    backend = gpu.platform.backend_type_get() if args.engine != "CYCLES" else None
    print("BENCH " + json.dumps({"backend": backend, "times": times}), flush=True)


def run_case(blender, case, repeat):
    with tempfile.TemporaryDirectory() as home:
        env = {**os.environ, "HOME": home, "TMPDIR": home}
        env.pop("BLENDER_SYSTEM_SCRIPTS", None)
        out = subprocess.run(
            [blender, "--gpu-backend", case["backend"], "-b", "--factory-startup",
             "--python", os.path.abspath(__file__), "--",
             "--engine", case["engine"], "--device", case["device"], "--repeat", str(repeat)],
            env=env, capture_output=True, text=True,
        )
    lines = [l for l in out.stdout.splitlines() if l.startswith("BENCH ")]
    if out.returncode or not lines:
        return {**case, "error": (out.stdout + out.stderr)[-800:]}
    result = json.loads(lines[-1][len("BENCH "):])
    times = result["times"]
    return {**case, "active_backend": result["backend"], "median_s": round(statistics.median(times), 3),
            "min_s": round(min(times), 3), "max_s": round(max(times), 3), "times_s": [round(t, 3) for t in times]}


def main():
    if "--" in sys.argv:
        parser = argparse.ArgumentParser()
        parser.add_argument("--engine")
        parser.add_argument("--device")
        parser.add_argument("--repeat", type=int)
        run_in_blender(parser.parse_args(sys.argv[sys.argv.index("--") + 1:]))
        return
    parser = argparse.ArgumentParser()
    parser.add_argument("--blender", default="blender")
    parser.add_argument("--repeat", type=int, default=3)
    parser.add_argument("--case", action="append", choices=[c["name"] for c in CASES])
    args = parser.parse_args()
    for case in CASES:
        if not args.case or case["name"] in args.case:
            print(json.dumps(run_case(args.blender, case, args.repeat)), flush=True)


main()

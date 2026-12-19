import os

import bpy
import _cycles
from bpy.app.handlers import persistent

_preferences_done = False


def _use_hip_gpus_only(cycles_prefs):
    _cuda, _optix, has_hip, _metal, _oneapi, has_hiprt = _cycles.get_device_types()
    if not has_hip:
        return
    devices = cycles_prefs.get_devices_for_type("HIP")
    if not any(d.type == "HIP" for d in devices):
        return
    cycles_prefs.compute_device_type = "HIP"
    for device in devices:
        device.use = device.type == "HIP"
    if has_hiprt:
        cycles_prefs.use_hiprt = True


def _render_on_gpu(scene, denoise_on_gpu, use_hip):
    cscene = scene.cycles
    # Cycles runs OSL and path guiding only on the CPU, so the GPU would render these scenes differently.
    if cscene.shading_system or cscene.use_guiding:
        return
    cscene.device = "GPU"
    if use_hip and scene.render.engine == "CYCLES":
        # 大きなシーンでは、HIP を使ったままレンダー間の保持だけを止められる。
        scene.render.use_persistent_data = os.environ.get("BLENDER_PERSISTENT_DATA") != "0"
    if denoise_on_gpu:
        cscene.denoising_use_gpu = True
        cscene.preview_denoising_use_gpu = True


@persistent
def _configure(_filepath):
    global _preferences_done
    cycles = bpy.context.preferences.addons.get("cycles")
    if cycles is None:
        return
    cycles_prefs = cycles.preferences
    if not _preferences_done:
        _use_hip_gpus_only(cycles_prefs)
        _preferences_done = True
    if not cycles_prefs.has_active_device():
        return
    denoise_on_gpu = cycles_prefs.has_oidn_gpu_devices()
    for scene in bpy.data.scenes:
        _render_on_gpu(scene, denoise_on_gpu, cycles_prefs.compute_device_type == "HIP")


def register():
    bpy.app.handlers.load_post.append(_configure)


def unregister():
    bpy.app.handlers.load_post.remove(_configure)

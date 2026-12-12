"""Run the Cycles GPU startup script against fake bpy and _cycles modules.

The fakes copy the parts of Blender 5.2 the script reads: the Cycles add-on
preferences (devices, compute device type, HIP RT), the device tuple flags from
_cycles, and each scene's Cycles settings.
"""
import importlib.util
import os
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(sys.argv.pop(1)).resolve()
sys.dont_write_bytecode = True


class Device:
    def __init__(self, type, use):
        self.type = type
        self.use = use


class CyclesPreferences:
    def __init__(self, gpus, oidn_on_gpu=False):
        self.compute_device_type = "NONE"
        self.use_hiprt = False
        self.devices = [Device("CPU", True)] + [Device("HIP", False) for _ in range(gpus)]
        self.oidn_on_gpu = oidn_on_gpu

    def get_devices_for_type(self, compute_device_type):
        assert compute_device_type == "HIP"
        return [d for d in self.devices if d.type in {"HIP", "CPU"}]

    def has_active_device(self):
        return self.compute_device_type != "NONE" and any(d.use and d.type != "CPU" for d in self.devices)

    def has_oidn_gpu_devices(self):
        return self.oidn_on_gpu and self.has_active_device()


class CyclesScene:
    def __init__(self, osl=False, guiding=False):
        self.device = "CPU"
        self.shading_system = osl
        self.use_guiding = guiding
        self.samples = 4096
        self.denoising_use_gpu = False
        self.preview_denoising_use_gpu = False


class Scene:
    def __init__(self, **cycles):
        self.cycles = CyclesScene(**cycles)
        self.render = types.SimpleNamespace(engine="BLENDER_EEVEE", use_persistent_data=False)


def device_types(hip=True, hiprt=False):
    return (False, False, hip, False, False, hiprt)


class Blender:
    """One Blender session: the fakes plus the startup script registered into them."""

    def __init__(self, prefs, types=device_types(), cycles_enabled=True):
        self.prefs = prefs
        self.scenes = []
        self.handlers = []
        addons = {"cycles": types_ns(preferences=prefs)} if cycles_enabled else {}
        bpy = types_module(
            "bpy",
            context=types_ns(preferences=types_ns(addons=addons)),
            data=types_ns(scenes=self.scenes),
            app=types_ns(handlers=types_ns(load_post=self.handlers, persistent=lambda f: f)),
        )
        sys.modules["bpy"] = bpy
        sys.modules["bpy.app"] = bpy.app
        sys.modules["bpy.app.handlers"] = bpy.app.handlers
        sys.modules["_cycles"] = types_module("_cycles", get_device_types=lambda: types)
        spec = importlib.util.spec_from_file_location("cycles_gpu_under_test", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        module.register()

    def load(self, *scenes):
        self.scenes[:] = scenes
        for handler in self.handlers:
            handler("")


def types_ns(**kwargs):
    return types.SimpleNamespace(**kwargs)


def types_module(name, **attrs):
    module = types.ModuleType(name)
    for key, value in attrs.items():
        setattr(module, key, value)
    return module


class Preferences(unittest.TestCase):
    def test_renders_on_hip_gpus_only(self):
        prefs = CyclesPreferences(gpus=2)
        Blender(prefs).load(Scene())
        self.assertEqual(prefs.compute_device_type, "HIP")
        self.assertEqual([(d.type, d.use) for d in prefs.devices], [("CPU", False), ("HIP", True), ("HIP", True)])

    def test_keeps_preferences_when_hip_finds_no_gpu(self):
        prefs = CyclesPreferences(gpus=0)
        Blender(prefs).load(Scene())
        self.assertEqual(prefs.compute_device_type, "NONE")
        self.assertEqual([(d.type, d.use) for d in prefs.devices], [("CPU", True)])

    def test_keeps_preferences_when_build_lacks_hip(self):
        prefs = CyclesPreferences(gpus=1)
        Blender(prefs, types=device_types(hip=False)).load(Scene())
        self.assertEqual(prefs.compute_device_type, "NONE")
        self.assertTrue(prefs.devices[0].use)

    def test_enables_hip_rt_when_build_supports_it(self):
        prefs = CyclesPreferences(gpus=1)
        Blender(prefs, types=device_types(hiprt=True)).load(Scene())
        self.assertTrue(prefs.use_hiprt)

    def test_leaves_hip_rt_alone_when_build_lacks_it(self):
        prefs = CyclesPreferences(gpus=1)
        Blender(prefs, types=device_types(hiprt=False)).load(Scene())
        self.assertFalse(prefs.use_hiprt)

    def test_keeps_device_choices_made_during_the_session(self):
        prefs = CyclesPreferences(gpus=1)
        blender = Blender(prefs)
        blender.load(Scene())
        prefs.devices[0].use = True
        blender.load(Scene())
        self.assertTrue(prefs.devices[0].use)

    def test_does_nothing_when_cycles_is_disabled(self):
        prefs = CyclesPreferences(gpus=1)
        scene = Scene()
        Blender(prefs, cycles_enabled=False).load(scene)
        self.assertEqual(prefs.compute_device_type, "NONE")
        self.assertEqual(scene.cycles.device, "CPU")


class Scenes(unittest.TestCase):
    def test_reuses_data_only_for_hip_cycles_scenes(self):
        cycles, eevee, osl, guiding = Scene(), Scene(), Scene(osl=True), Scene(guiding=True)
        for scene in (cycles, osl, guiding):
            scene.render.engine = "CYCLES"
        Blender(CyclesPreferences(gpus=1)).load(cycles, eevee, osl, guiding)
        self.assertTrue(cycles.render.use_persistent_data)
        for scene in (eevee, osl, guiding):
            self.assertFalse(scene.render.use_persistent_data)

    def test_low_memory_launch_disables_saved_cache_but_keeps_hip(self):
        scene = Scene()
        scene.render.engine = "CYCLES"
        scene.render.use_persistent_data = True
        with patch.dict(os.environ, {"BLENDER_PERSISTENT_DATA": "0"}):
            Blender(CyclesPreferences(gpus=1)).load(scene)
        self.assertFalse(scene.render.use_persistent_data)
        self.assertEqual(scene.cycles.device, "GPU")

    def test_moves_cpu_scenes_to_the_gpu_without_touching_quality_or_engine(self):
        scene = Scene()
        Blender(CyclesPreferences(gpus=1)).load(scene)
        self.assertEqual(scene.cycles.device, "GPU")
        self.assertEqual(scene.cycles.samples, 4096)
        self.assertEqual(scene.render.engine, "BLENDER_EEVEE")

    def test_keeps_osl_scenes_on_the_cpu(self):
        scene = Scene(osl=True)
        Blender(CyclesPreferences(gpus=1)).load(scene)
        self.assertEqual(scene.cycles.device, "CPU")

    def test_keeps_path_guiding_scenes_on_the_cpu(self):
        scene = Scene(guiding=True)
        Blender(CyclesPreferences(gpus=1)).load(scene)
        self.assertEqual(scene.cycles.device, "CPU")

    def test_keeps_cpu_when_no_gpu_is_available(self):
        scene = Scene()
        Blender(CyclesPreferences(gpus=0)).load(scene)
        self.assertEqual(scene.cycles.device, "CPU")

    def test_keeps_cpu_when_the_user_turned_gpu_rendering_off(self):
        prefs = CyclesPreferences(gpus=1)
        blender = Blender(prefs)
        blender.load(Scene())
        prefs.compute_device_type = "NONE"
        scene = Scene()
        blender.load(scene)
        self.assertEqual(scene.cycles.device, "CPU")

    def test_denoises_on_the_gpu_when_the_gpu_supports_oidn(self):
        scene = Scene()
        Blender(CyclesPreferences(gpus=1, oidn_on_gpu=True)).load(scene)
        self.assertTrue(scene.cycles.denoising_use_gpu)
        self.assertTrue(scene.cycles.preview_denoising_use_gpu)

    def test_keeps_cpu_denoising_when_the_gpu_lacks_oidn(self):
        scene = Scene()
        Blender(CyclesPreferences(gpus=1, oidn_on_gpu=False)).load(scene)
        self.assertFalse(scene.cycles.denoising_use_gpu)
        self.assertFalse(scene.cycles.preview_denoising_use_gpu)


if __name__ == "__main__":
    unittest.main(verbosity=2)

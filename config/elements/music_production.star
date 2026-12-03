requires = ["pipewire"]

def config():
    return {
        "nixos": {
            "musnix.enable": True,
            "musnix.kernel.realtime": False,
            "musnix.rtirq.enable": True,
            "musnix.das_watchdog.enable": True,
            ("services", "pipewire", "extraConfig", "pipewire", "92-low-latency"): {
                "context.properties": {
                    "default.clock.rate": 48000,
                    "default.clock.quantum": 128,
                    "default.clock.min-quantum": 32,
                    "default.clock.max-quantum": 2048,
                },
            },
        },
        "nixos_imports": [module("musnix", "nixosModules.musnix")],
    }

# services.pipewire.jack.enable はセッション全体の LD_LIBRARY_PATH を書き換えるので、
# JACK を使うアプリだけが PipeWire の libjack を読むように包む。
def _jack_apps():
    return symlinkJoinBuild("music-apps-pipewire-jack", [
        repoPkg("packages/jjazzlab"),
        pkg("ardour"),
        pkg("surge-xt"),
        pkg("vital"),
        pkg("helm"),
        pkg("zynaddsubfx"),
        pkg("odin2"),
        pkg("dexed"),
        pkg("geonkick"),
        pkg("drumgizmo"),
        pkg("x42-avldrums"),
        pkg("synthv1"),
        pkg("drumkv1"),
        pkg("musescore"),
    ], [pkg("makeWrapper")], concat(
        'for program in "$out"/bin/*; do\n  wrapProgram "$program" --prefix LD_LIBRARY_PATH : ',
        pkg("pipewire.jack"), "/lib\ndone\n",
    ))

def user_config(user):
    return {
        "nixos": {("users", "users", user.name, "extraGroups"): ["audio"]},
        "home": {
            "home.packages": [
                _jack_apps(),
                pkg("pipewire.jack"),  # ほかのアプリを JACK につなぐ pw-jack
                pkg("lilypond"),
                pkg("qpwgraph"),
                pkg("pavucontrol"),
            ],
            ("home", "file", ".lv2", "source"): outOfStoreLink("/etc/profiles/per-user/" + user.name + "/lib/lv2"),
            ("home", "file", ".vst3", "source"): outOfStoreLink("/etc/profiles/per-user/" + user.name + "/lib/vst3"),
            ("home", "file", ".clap", "source"): outOfStoreLink("/etc/profiles/per-user/" + user.name + "/lib/clap"),
            ("home", "file", ".vst", "source"): outOfStoreLink("/etc/profiles/per-user/" + user.name + "/lib/vst"),
            ("home", "file", ".lxvst", "source"): outOfStoreLink("/etc/profiles/per-user/" + user.name + "/lib/lxvst"),
        },
    }

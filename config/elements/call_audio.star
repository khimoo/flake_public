requires = ["pipewire"]

def accept(virtual_sink = False):
    return virtual_sink

def config(host, incoming):
    virtual_sink = any([w.value for w in incoming])
    args = {
        "library.name": "aec/libspa-aec-webrtc",
        "monitor.mode": not virtual_sink,
        "audio.rate": 48000,
        "aec.args": {
            "webrtc.gain_control": False,
            "webrtc.noise_suppression": False,
        },
        "capture.props": {
            "node.name": "echo-cancel-capture",
            "target.object": host.echo_cancel_source,
            "node.dont-fallback": True,
            "node.linger": True,
        },
        "source.props": {
            "node.name": "echo-cancel-source",
            "node.description": "Echo-Cancel Microphone",
            "priority.session": 0,
        },
    }
    if virtual_sink:
        args["sink.props"] = {
            "node.name": "echo-cancel-sink",
            "node.description": "Echo-Cancel Sink",
            "priority.session": 0,
        }
        args["playback.props"] = {
            "node.name": "echo-cancel-playback",
            "node.linger": True,
        }
    else:
        args["sink.props"] = {"node.name": "echo-cancel-reference"}
    return {"nixos": {
        ("services", "pipewire", "extraConfig", "pipewire", "93-echo-cancel"): {
            "context.modules": [{
                "name": "libpipewire-module-echo-cancel",
                "args": args,
            }],
        },
    }}

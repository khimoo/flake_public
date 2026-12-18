{
  accept =
    {
      virtual_sink ? false,
    }:
    virtual_sink;
  nixos =
    { host, incoming }:
    let
      virtual_sink = builtins.any (w: w.value) incoming;
      args = {
        "library.name" = "aec/libspa-aec-webrtc";
        "monitor.mode" = !virtual_sink;
        "audio.rate" = 48000;
        "aec.args" = {
          "webrtc.gain_control" = false;
          "webrtc.noise_suppression" = false;
        };
        "capture.props" = {
          "node.name" = "echo-cancel-capture";
          "target.object" = host.echo_cancel_source;
          "node.dont-fallback" = true;
          "node.linger" = true;
        };
        "source.props" = {
          "node.name" = "echo-cancel-source";
          "node.description" = "Echo-Cancel Microphone";
          "priority.session" = 0;
        };
      };
      args'4 =
        if virtual_sink then
          let
            args' = args // {
              "sink.props" = {
                "node.name" = "echo-cancel-sink";
                "node.description" = "Echo-Cancel Sink";
                "priority.session" = 0;
              };
            };
          in
          args'
          // {
            "playback.props" = {
              "node.name" = "echo-cancel-playback";
              "node.linger" = true;
            };
          }
        else
          args
          // {
            "sink.props" = {
              "node.name" = "echo-cancel-reference";
            };
          };
    in
    {
      services.pipewire.extraConfig.pipewire."93-echo-cancel" = {
        "context.modules" = [
          {
            name = "libpipewire-module-echo-cancel";
            args = args'4;
          }
        ];
      };
    };
}

echo_cancel_source:
{
  config,
  lib,
  ...
}:
let
  inherit (config.local.call_audio) virtual_sink;
in
{
  # 通話アプリの出力も相手に聞こえないよう、エコーキャンセラーに仮想の出力先を足すかどうか（call_audio_virtual_sink）。
  options.local.call_audio.virtual_sink = lib.mkOption {
    type = lib.types.bool;
    default = false;
  };
  config.services.pipewire.extraConfig.pipewire."93-echo-cancel"."context.modules" = [
    {
      name = "libpipewire-module-echo-cancel";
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
          "target.object" = echo_cancel_source;
          "node.dont-fallback" = true;
          "node.linger" = true;
        };
        "source.props" = {
          "node.name" = "echo-cancel-source";
          "node.description" = "Echo-Cancel Microphone";
          "priority.session" = 0;
        };
        "sink.props" =
          if virtual_sink then
            {
              "node.name" = "echo-cancel-sink";
              "node.description" = "Echo-Cancel Sink";
              "priority.session" = 0;
            }
          else
            { "node.name" = "echo-cancel-reference"; };
      }
      // lib.optionalAttrs virtual_sink {
        "playback.props" = {
          "node.name" = "echo-cancel-playback";
          "node.linger" = true;
        };
      };
    }
  ];
}

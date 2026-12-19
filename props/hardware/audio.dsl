call_audio <= { unsafe("call_audio.nixos.nix"), pipewire }
call_audio_virtual_sink <= { unsafe("call_audio_virtual_sink.nixos.nix"), call_audio }
pipewire <= {
  nixos.services.pulseaudio.enable = false,
  nixos.security.rtkit.enable = true,
  nixos.services.pipewire.enable = true,
  nixos.services.pipewire.alsa.enable = true,
  nixos.services.pipewire.pulse.enable = true,
  nixos.services.pipewire.wireplumber.enable = true
}

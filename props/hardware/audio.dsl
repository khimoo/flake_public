alsa_tools(m) <= {
  pkgs.alsa-utils in nixos.environment.systemPackages(m)
}
call_audio(m) <= {
  nixos.unsafe(m, echo_cancel_source(m)) ```nix
    import ./call_audio.nixos.nix
  ```,
  pipewire(m)
}
call_audio_virtual_sink(m) <= {
  nixos.unsafe(m) ```nix
    import ./call_audio_virtual_sink.nixos.nix
  ```,
  call_audio(m)
}
pipewire(m) <= {
  nixos.services.pulseaudio.enable(m) = false,
  nixos.security.rtkit.enable(m) = true,
  nixos.services.pipewire.enable(m) = true,
  nixos.services.pipewire.alsa.enable(m) = true,
  nixos.services.pipewire.pulse.enable(m) = true,
  nixos.services.pipewire.wireplumber.enable(m) = true
}

alsa_tools <= {
  pkgs.alsa-utils in @system.environment.systemPackages
}
call_audio <= {
  @system.unsafe ```nix
    import ./call_audio.nixos.nix
  ```,
  pipewire
}
call_audio_virtual_sink <= {
  @system.unsafe ```nix
    import ./call_audio_virtual_sink.nixos.nix
  ```,
  call_audio
}
pipewire <= {
  @system.services.pulseaudio.enable = false,
  @system.security.rtkit.enable = true,
  @system.services.pipewire.enable = true,
  @system.services.pipewire.alsa.enable = true,
  @system.services.pipewire.pulse.enable = true,
  @system.services.pipewire.wireplumber.enable = true
}

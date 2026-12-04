# 目的: Oracle Cloud（OCI）の Always Free の Ampere A1（aarch64）上のヘッドレス NixOS VM（ssh と tailnet で接続し、サービスを引き受ける）。
kind = "machine"
requires = ["linux", "nixos_system", "machine_base", "ssh_server", "connect_ssh", "tailscale", "connect_ssh_tailnet"]

def config():
    return {"nixos_imports": [repoModule("hosts/nixos-oci/hardware.nix")]}

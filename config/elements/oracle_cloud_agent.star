# 手段: Oracle Cloud Agent を動かし、インスタンスの指標（CPU、メモリなど）を OCI の Monitoring に送る。
# Always Free の A1 は、7 日間 CPU・ネットワーク・メモリがすべて 20% 未満だと回収されうる。メモリの指標は
# このエージェントの Compute Instance Monitoring（gomon）しか送らないので、NixOS でも動かす
# （docs/architecture/xsaved-oci.md の「回収に備えて Oracle Cloud Agent を動かす」）。
# パッケージとモジュールは itscrystalline/nur-packages からの写し（packages/oracle-cloud-agent、modules/nixos/oracle-cloud-agent.nix）。
# どのプラグインを動かすかは、インスタンスの agent-config（OCI 側の設定）で決まる。
needs = ["nixos_system"]

def config():
    return {
        "nixos_imports": [repoModule("modules/nixos/oracle-cloud-agent.nix")],
        "nixos": {"services.oracle-cloud-agent.enable": True},
    }

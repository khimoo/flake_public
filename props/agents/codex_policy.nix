# 手段: Codex の方針（サブエージェントと sol-handoff を止める）を、エージェントのシステム層（/etc/codex/config.toml）に書く。/etc は NixOS の設定でしか書けない。
{ lib }:
let
  _codex = ''
    # このファイルは flake の props/agents/codex_policy.nix が生成する。直接編集しないこと。

    # サブエージェント (spawn_agent 等のマルチエージェントツール) を無効化する。
    [agents]
    enabled = false

    # `features.multi_agent_v2` が有効になっていると、`agents.enabled = false` よりも優先されます。
    # そのため、完全に無効化するには両方の設定をあわせて記述する必要があります。
    [features]
    multi_agent_v2 = false

    # sol-handoff は Codex の astra のプロファイル（agents-private の codex/astra.config.toml）でだけ有効に戻す。
    # sol のセッションが sol 自身に渡すのを防ぐため。Alook の Codex のボットは --profile なしで動くので、ここで止める。
    [[skills.config]]
    name = "sol-handoff"
    enabled = false
  '';
in
{
  needs = [ "nixos_system" ];
  nixos =
    { incoming }:
    let
      # マシン固有の指示（agent_offload_notes が書き込む）は、TOML のテーブル見出しより前に置かないと、そのテーブルのキーになる。
      notes = map (w: w.value) incoming;
      text =
        if notes != [ ] then
          "developer_instructions = ${builtins.toJSON (lib.concatStrings notes)}\n${_codex}"
        else
          _codex;
    in
    {
      environment.etc."codex/config.toml".text = text;
    };
}

{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-agents-users";
  purposes = [ "codex_policy" ];
  users = {
    alice = {
      purposes = [
        "lan_ssh_key"
        "git_identity"
        "agent_config"
        "etc_nixos_link"
      ];
    };
    carol = {
      # T3 を選んだユーザーにだけ pstack-t3 のカタログが入ることを、同じホストの alice と比べて確かめる。
      purposes = [
        "lan_ssh_key"
        "git_identity"
        "agent_config"
        "t3code"
      ];
    };
    bob = {
      # clone する repo を持たないユーザーでも、pull-repos が flake の checkout を更新できることを確かめる。
      purposes = [
        "git"
        "private_repos"
      ];
    };
    unmanaged = {
      # 自分の flake で管理するホームが要る NixOS の設定だけを、ホストに求める（tests/adapter.nix の standalone-home）。
      purposes = [ "nix_ld" ];
      home_manager = false;
    };
  };
}

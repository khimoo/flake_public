{
  # 架空のホスト（tests/hosts）が使う持ち主の値。
  # テスト用の設定ディレクトリでは実在のホストも生成するので、実在のホストが読むキーをすべて持つ。
  git_username = "Alice";
  git_email = "alice@example.org";
  agent_config_root = "config";
  agent_config_repo = "git@example.org:test/config.git";
  lan_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyForTestsOnly000000000000000000000000 test@lan";
  flake_repo = "github:example/flake_public";
  secrets = [
    {
      secret = "gemini_api_key";
      path = ".config/gemini/api-key";
    }
  ];
  flake_cache_bucket = "gs://flake-public-cache-1234";
  flake_cache_public_key = "flake-public-cache-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  flake_cache_reader_sa = "flake-cache-reader@test-project.iam.gserviceaccount.com";
  gh_oneshot_app_id = 1;
  gh_oneshot_installation_id = 1;
}

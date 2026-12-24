{
  # このリポジトリの持ち主の値。どのホストのどのユーザーについても同じ値で、コンポーネントは owner として読む。
  # ユーザーに入るのは、purposes から有効になったコンポーネントが書く値だけ（docs/architecture/purpose-config.md）。
  git_username = "khimoo";
  git_email = "dailysentence1111@gmail.com";
  agent_config_root = "sagyo/agents-private";
  agent_config_repo = "git@github.com:khimoo/agents-private.git";
  # vertex_provider は aiboard（serve_aiboard）と共有する。ここでは agents-private の gemini-proofread が読む場所に置く。
  secrets = [
    {
      secret = "gemini_api_key";
      path = ".config/gemini/api-key";
    }
    {
      secret = "vertex_provider";
      path = ".config/gemini/vertex-provider.yaml";
    }
    {
      secret = "rbw_config";
      path = ".config/rbw/config.json";
    }
  ];
  # 自宅のホストどうしの ssh に使う鍵（lan_ssh_key が置く id_lan）の公開鍵。
  lan_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMsQXfS2j/9NtGDBz7EAP4I3DamWH1I6cromNqWOZ2pb pomu@lan";
  # nixos-oci の Hermes がほかのホストを操作するときの鍵（nixos-oci の ~/.ssh/id_hermes）の公開鍵。秘密鍵は nixos-oci の外に出さない。
  # 作り直すときは nixos-oci で ssh-keygen -t ed25519 -f ~/.ssh/id_hermes を実行し、ここを書き換える（docs/howtouse/cli-tools/hermes-agent.md）。
  hermes_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGAT1QweEIh3DtwLoesdPA+juW1jCUlvNJhPU0vB4LuM hermes@nixos-oci";
  # 自動更新（auto_upgrade）が参照する公開 flake リポジトリ。
  flake_repo = "github:khimoo/flake_public";
  # CI がビルド済み NixOS クロージャを公開する非公開 GCS バケット・信頼済み署名公開鍵・読取専用 SA。
  flake_cache_bucket = "gs://flake-public-cache-502932703254";
  flake_cache_public_key = "flake-public-cache-1:vdwPGbDG20nWQQeEeXrL9c0nmtqWsd2o1xbHRTDp6mE=";
  flake_cache_reader_sa = "flake-cache-reader@project-85232922-22ed-4703-9d7.iam.gserviceaccount.com";
  # gh-oneshot-token（gh_oneshot_token）が使う GitHub App（khimoo-gh-oneshot、全リポジトリにインストール）。
  gh_oneshot_app_id = 6017717;
  gh_oneshot_installation_id = 188073367;
}

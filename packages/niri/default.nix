{
  fetchFromGitHub,
  niri,
  rustPlatform,
}:
let
  rev = "0e0d706c3bb7efec978ae4d16190a1c85755dbea";
  shortRev = builtins.substring 0 7 rev;
in
# リリースバインド（niri-wm/niri#3621）は 26.04 にない。標準の pkgs.niri に戻す条件は docs/architecture/niri.md。
niri.overrideAttrs (finalAttrs: previousAttrs: {
  version = "26.04-unstable-2026-11-28";

  src = fetchFromGitHub {
    owner = "niri-wm";
    repo = "niri";
    inherit rev;
    hash = "sha256-V9KPVcz3r5dfV6igWF5YJoffyVZhBt6V/AnqVJ3nMk0=";
  };

  cargoDeps = rustPlatform.fetchCargoVendor {
    inherit (finalAttrs) pname version src;
    hash = "sha256-US27OLlBOyZcAK0SGH3VkFFp5BKjOui4RJHTrLBu9Us=";
  };

  env = previousAttrs.env // {
    NIRI_BUILD_COMMIT = shortRev;
    NIRI_BUILD_VERSION_STRING = "${finalAttrs.version} (${shortRev})";
  };

  meta = previousAttrs.meta // {
    changelog = "https://github.com/niri-wm/niri/commit/${rev}";
  };
})

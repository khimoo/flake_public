# 右 Alt で右クリックを連打する。連打のレイヤーは ◇ + 右 Alt で入り切りし、起動時は切れている。
turbo_interval_ms: { ... }:
{
  local.keyd.mouse_turbo = [
    {
      default_layers = {
        meta = {
          rightalt = "toggle(turbo)";
        };
        turbo = {
          rightalt = "macro2(${toString turbo_interval_ms}, ${toString turbo_interval_ms}, macro(rightmouse))";
        };
      };
    }
  ];
}

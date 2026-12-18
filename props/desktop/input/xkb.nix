# 手段: XKB のキーボード配列の正本。ホストの xkb_layout が無ければ us+altgr-intl を使う。
# 素のキーは us と同じで、右 Alt（AltGr）との組み合わせでアクセント付きの文字とデッドキーを打つ。
# デスクトップの FreeRDP は、右 Alt が AltGr であることを前提に、右 Alt の直後だけキーボードを掴む（docs/architecture/windows-vm.md）。
{
  public =
    { host }:
    let
      spec = host.xkb_layout or "us+altgr-intl";
      # 最初の + の前が配列、後ろがバリアント。
      parts = builtins.match "([^+]*)[+](.*)" spec;
    in
    if parts == null then
      {
        layout = spec;
        variant = "";
      }
    else
      {
        layout = builtins.elemAt parts 0;
        variant = builtins.elemAt parts 1;
      };
}

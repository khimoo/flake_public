# ポリシーは Home Manager モジュールが組み立てたパッケージにだけ入り、入力のパッケージを直接起動すると拡張機能の宣言が適用されない。PATH 上の名前で起動する。
{ }:
{
  command = "zen-beta";
  desktop = "zen-beta.desktop";
}

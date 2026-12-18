# 目的: 自分用サーバとして、いつでも接続できるよう眠らない。外出先から起こす手段がないため、セッション内で自動 suspend させない。
# ログイン画面（greetd + tuigreet）は無操作でも suspend しないので、ログイン画面の設定は要らない。
# 画面のロックと消灯は残し、swayidle の自動 suspend だけを外す。
{
  writes =
    { swayidle }:
    [
      {
        target = "swayidle";
        kwargs = {
          disable_suspend = true;
        };
      }
    ];
}

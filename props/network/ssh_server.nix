# 手段: このホストで ssh のログインを受け付ける。mDNS で <ホスト名>.local を知らせる。
# 公開鍵を入れるのは持ち主のアカウント（personal_files）。
{
  role = true;
  nixos =
    { }:
    {
      services.openssh = {
        enable = true;
        openFirewall = true;
        settings = {
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          PermitRootLogin = "no";
        };
      };
      services.avahi.settings.publish = {
        disable-publishing = false;
        publish-addresses = true;
        publish-domain = true;
        publish-workstation = true;
      };
    };
}

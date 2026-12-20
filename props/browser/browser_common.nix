{ }:
{
  extensions = {
    "{446900e4-71c2-419f-a6a7-df9c091e268b}" = "bitwarden-password-manager";
    "{d7742d87-e61d-4b78-b8a1-b469842139fa}" = "vimium-ff";
    "clipper@obsidian.md" = "web-clipper-obsidian";
    "{da1a7868-5062-4eb9-a787-6d9210703929}" = "plamo-translate";
    "enhancerforyoutube@maximerf.addons.mozilla.org" = "enhancer-for-youtube";
    "{7058a75b-0f6c-4f10-a54d-bf427dc62b63}" = "notebooklmwebimporter";
    "floccus@handmadeideas.org" = "floccus";
    "extension@one-tab.com" = "onetab";
  };
  settings = {
    "browser.shell.checkDefaultBrowser" = false;
    # 外部の既定ハンドラへ渡すと、ディスパッチャとブラウザの間でループする。
    "network.protocol-handler.expose.http" = true;
    "network.protocol-handler.expose.https" = true;
    # False では blob: なども外部へ渡され、ダウンロードできなくなる。
    "network.protocol-handler.expose-all" = true;
    "intl.locale.requested" = "ja,en-US";
    # アドオンと pref は Nix で宣言しているので、Sync で同期しても起動のたびに user.js の値へ戻る。
    "services.sync.engine.addons" = false;
    "services.sync.engine.prefs" = false;
    # ブックマークは floccus、パスワード、住所、カードは Bitwarden が同期する。
    "services.sync.engine.bookmarks" = false;
    "services.sync.engine.passwords" = false;
    "services.sync.engine.addresses" = false;
    "services.sync.engine.creditcards" = false;
    # アドオンの同期を切ると拡張機能の設定の同期も既定で止まるので、設定の同期だけを続ける。
    "services.sync.engine.extension-storage.force" = true;
    "signon.rememberSignons" = false;
    "extensions.formautofill.addresses.enabled" = false;
    "extensions.formautofill.creditCards.enabled" = false;
    "browser.tabs.warnOnClose" = true;
    "browser.newtabpage.activity-stream.topSitesRows" = 4;
    "media.eme.enabled" = true;
    # DNS over HTTPS を優先し、失敗したら OS の DNS で引く。
    "network.trr.mode" = 2;
    "network.trr.uri" = "https://mozilla.cloudflare-dns.com/dns-query";
    # LAN、tailnet、このマシンの /etc/hosts にしかない名前を外へ問い合わせない。
    "network.trr.excluded-domains" = "local,ts.net,home.arpa";
  };
}

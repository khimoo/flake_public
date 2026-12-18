{
  public =
    { zen_browser }:
    {
      command = zen_browser.command;
      desktop = zen_browser.desktop;
    };
  home =
    { zen_browser, incoming }:
    if builtins.length incoming > 1 then
      builtins.throw "web_browsing: only one HTTP/HTTPS handler may be selected"
    else
      let
        http_desktop = if incoming != [ ] then (builtins.head incoming).value else zen_browser.desktop;
        defaults = builtins.listToAttrs (
          map
            (mime: {
              name = mime;
              value = zen_browser.desktop;
            })
            [
              "text/html"
              "text/xml"
              "application/xhtml+xml"
              "x-scheme-handler/about"
            ]
        );
        defaults' =
          defaults
          // builtins.listToAttrs (
            map
              (scheme: {
                name = "x-scheme-handler/" + scheme;
                value = http_desktop;
              })
              [
                "http"
                "https"
              ]
          );
      in
      {
        xdg.mimeApps.defaultApplications = defaults';
      };
}

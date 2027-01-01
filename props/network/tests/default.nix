# The tailnet gate in front of the board, and the outbound HTTP proxy.
{
  lib,
  pkgs,
  real,
  all,
  python,
  ...
}:
{
  outbound-proxy = python "outbound-proxy" ./outbound-proxy.py {
    args = [ ../outbound-proxy.py ];
    tools = [ pkgs.openssl ];
  };

  # The tailnet gate in front of the board: the host's real Caddyfile with only ports and the log directory
  # moved. In the sandbox every connection comes from the machine itself, so --self decides whether the
  # device is on the allow list.
  tailnet-gate-e2e = all "tailnet-gate-e2e" (
    lib.mapAttrsToList
      (
        name: host:
        let
          server = host.config;
          auth = pkgs.callPackage ../../../projects/tailnet-gate { };
        in
        pkgs.runCommand "tailnet-gate-e2e"
          {
            nativeBuildInputs = [
              pkgs.caddy
              pkgs.curl
              pkgs.python3
            ];
          }
          ''
            export HOME=$TMPDIR XDG_DATA_HOME=$TMPDIR/data XDG_CONFIG_HOME=$TMPDIR/config
            mkdir -p log
            sed -e "s|/var/log/caddy/|$PWD/log/|" \
                -e 's|^http://\([a-z.]*\) {|http://\1:18080 {|' -e 's|:8780|:18780|g' -e 's|8781|18781|' \
                -e 's|127.0.0.1:15280|127.0.0.1:25281|' -e 's|${name}:18780|127.0.0.1:18780|' \
                ${server.services.caddy.configFile} > Caddyfile
            sed -i '1,/^}/c {\n\tadmin off\n}' Caddyfile
            cat > up.py <<'EOF'
            from http.server import BaseHTTPRequestHandler, HTTPServer
            class H(BaseHTTPRequestHandler):
                def do_GET(self):
                    body = ("host=" + self.headers.get("Host", "")).encode()
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
            HTTPServer(("127.0.0.1", 25281), H).serve_forever()
            EOF
            python3 up.py & up=$!
            wait_port() { for _ in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return; sleep 0.1; done; exit 1; }
            run() {
              ${auth}/bin/tailnet-gate-auth --listen 127.0.0.1:18781 --self "$1" --tailscale /nonexistent & a=$!
              caddy run --config Caddyfile --adapter caddyfile & c=$!
              wait_port 18781; wait_port 18780; wait_port 18080; wait_port 25281
              via_client=$(curl -s -o body -w '%{http_code}' -H 'Host: aiboard.home.arpa' http://127.0.0.1:18080/)
              direct=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: aiboard.home.arpa' http://127.0.0.1:18780/)
              other=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: other.example' http://127.0.0.1:18780/)
              kill $a $c; wait $a $c 2>/dev/null || true
            }
            run ${name}
            [ "$via_client $direct $other" = "200 200 403" ] || { echo "allowed: $via_client $direct $other"; exit 1; }
            grep -qx 'host=aiboard.home.arpa' body
            run not-an-allowed-device
            [ "$via_client $direct $other" = "403 403 403" ] || { echo "denied: $via_client $direct $other"; exit 1; }
            kill $up
            touch $out
          ''
      )
      (
        lib.filterAttrs (
          _: host:
          host.config.services.caddy.virtualHosts ? "http://aiboard.home.arpa:8780"
          && host.config.services.caddy.virtualHosts ? "http://aiboard.home.arpa"
        ) real
      )
  );
}

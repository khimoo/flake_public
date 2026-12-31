{ pkgs }:
let
  upstream = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/waliori/wine-sni-bridge/676c5dd2b9320c18c5c776e052791399dd43edc6/wine-sni-bridge.py";
    hash = "sha256-AeVsCkK2w/dZ7qZBK5xRlnNVZRLJrJ4bgIaJY/cNOx8=";
  };
  python = pkgs.python3.withPackages (ps: [
    ps.xlib
    ps.dbus-python
    ps.pygobject3
  ]);
  buildPE = import ../wine-pe.nix { inherit pkgs; };
  click = buildPE {
    name = "click.exe";
    src = ./click.c;
    flags = "/entry:mainCRTStartup /subsystem:windows";
    libraries = "libuser32.a libshell32.a";
  };
in
pkgs.runCommand "wine-sni-bridge-niri" { } ''
  mkdir -p "$out/bin" "$out/libexec"
  cp ${click} "$out/libexec/click.exe"
  cp ${./native.py} "$out/libexec/native.py"
  cp ${upstream} bridge.py
  patch bridge.py < ${./niri.patch}
  cp bridge.py "$out/libexec/"
  printf '#!%s\nexec %s/bin/python3 -s %s/libexec/bridge.py "$@"\n' ${pkgs.runtimeShell} ${python} "$out" > "$out/bin/wine-sni-bridge"
  chmod +x "$out/bin/wine-sni-bridge"
''

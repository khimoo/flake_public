{ pkgs }:
let
  wine = pkgs.wineWow64Packages.staging;
  buildPE = import ../../gui/wine-pe.nix { inherit pkgs; };
  compat = buildPE {
    name = "musacompat.dll";
    src = ./musacompat.c;
    flags = "/dll /noentry";
    libraries = "libntdll.a";
  };
  python = pkgs.python3.withPackages (p: [ p.pefile ]);
in
assert wine.version == "11.21";
pkgs.runCommand "musa-wine-${wine.version}" { } ''
  cp -r ${wine} "$out"
  dll=$out/lib/wine/x86_64-windows/kernel32.dll
  chmod u+w "$dll" "$out/share"
  cp ${compat} "$out/share/musacompat.dll"
  ${python}/bin/python3 ${./exports.py} "$dll"
''

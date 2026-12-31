{ pkgs }:
{
  name,
  src,
  flags,
  libraries,
}:
let
  wine = pkgs.wineWow64Packages.staging;
  llvm = pkgs.llvmPackages;
in
pkgs.runCommand name
  {
    nativeBuildInputs = [
      llvm.clang-unwrapped
      llvm.lld
    ];
  }
  ''
    inc=${wine}/include/wine
    clang -target x86_64-windows-msvc -O2 -fms-extensions \
      -isystem "$inc/msvcrt" -isystem "$inc/windows" \
      -isystem ${llvm.clang-unwrapped.lib}/lib/clang/${llvm.release_version}/include \
      -c ${src} -o module.obj
    lld-link ${flags} /timestamp:0 /out:${name} module.obj \
      /libpath:${wine}/lib/wine/x86_64-windows libkernel32.a libucrtbase.a ${libraries}
    cp ${name} "$out"
  ''

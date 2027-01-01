# 中国語の書体を除いた GE-Proton（Steam と Heroic）。
{ pkgs }:
pkgs.proton-ge-bin.overrideAttrs (old: {
  # Wine は自分の実体のパスからフォントを探すので、リンクの差し替えでは除けない。
  src = pkgs.runCommand "proton-ge-without-chinese-fonts" { preferLocalBuild = true; } ''
    cp -r ${old.src} "$out"
    chmod u+w "$out/files/share/fonts" "$out/files/share/wine/fonts"
    # 更新でファイルの名前が変わったら、ここで build を止める。
    rm "$out/files/share/fonts/"{msyh.ttf,msyhbd.ttf,simsun.ttc} "$out/files/share/wine/fonts/msyh.ttf"
    chmod u-w "$out/files/share/fonts" "$out/files/share/wine/fonts"
  '';
})

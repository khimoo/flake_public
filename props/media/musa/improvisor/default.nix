{ pkgs }:
let
  version = "10.2";
  rev = "550bbb554962249aceb0e82a72142e3e5b3c0d4a";
  jdk = pkgs.jdk25;
  maven =
    path: hash:
    pkgs.fetchurl {
      url = "https://repo1.maven.org/maven2/${path}";
      inherit hash;
    };
  jars = [
    (maven "com/explodingart/jmusic/1.6.4.1/jmusic-1.6.4.1.jar" "sha256-zmnvmjVcghcZGzeJ2GzVw1wTA1Ol2VATJ926wUBTYyc=")
    (maven "net/mikera/vectorz/0.48.0/vectorz-0.48.0.jar" "sha256-+gp7cpAUJoOJbh0w4QBTdtdiRT1VPfAOVwRfkg+ECWQ=")
    (maven "net/mikera/mathz/0.3.0/mathz-0.3.0.jar" "sha256-OMCM7wsLV4uUfBJF1AKjfTGsSBCyYv3NQOeyeUeXDKM=")
    (maven "net/mikera/randomz/0.3.0/randomz-0.3.0.jar" "sha256-7BH2EJ0SKWDefn0+Yu9Q+yQ4zJk39XpgEKeyG1PuPa4=")
    (maven "us/bpsm/edn-java/0.4.6/edn-java-0.4.6.jar" "sha256-SPbEHxKZYT52KaJ4w2w4INnddzyfWTc2LxEB+oGhYDw=")
    (maven "org/apache/commons/commons-configuration2/2.0/commons-configuration2-2.0.jar" "sha256-0nnxzOGjTf1b2pv/rfLTqm94mnRYXBYEcF+23uy3YX8=")
    (maven "org/apache/commons/commons-lang3/3.4/commons-lang3-3.4.jar" "sha256-c0yDVkIMyOMMeV1k/R/NXUTqnZA0KizDJixRWPvG2Ys=")
  ];
  driver = pkgs.stdenvNoCC.mkDerivation {
    pname = "improvisor-roadmap-driver";
    inherit version;
    src = pkgs.fetchFromGitHub {
      owner = "Impro-Visor";
      repo = "Impro-Visor";
      inherit rev;
      # リポジトリ全体は約 530 MB ある。
      sparseCheckout = [
        "src/imp"
        "src/polya"
        "vocab"
      ];
      hash = "sha256-eVg7wtKBiP2O77+ULTISGbWj2ERdlak8yJsus01ee48=";
    };
    nativeBuildInputs = [
      jdk
      pkgs.makeWrapper
    ];
    postPatch = ''
      # Java 9 以降の型に合わせる。
      substituteInPlace src/imp/gui/Notate.java \
        --replace-fail 'Enumeration<TreeNode> e = parent.children()' \
          'Enumeration<? extends TreeNode> e = parent.children()'
      # 脳波計の入力だけが使う oscP5 は Maven Central に無い。
      mkdir -p stub/oscP5
      echo 'package oscP5; public class OscP5 { public OscP5(Object target, int port) {} }' > stub/oscP5/OscP5.java
      cat > stub/oscP5/OscMessage.java <<'JAVA'
      package oscP5;
      public class OscMessage {
        public static class Argument { public float floatValue() { return 0; } }
        public boolean checkAddrPattern(String pattern) { return false; }
        public Argument get(int index) { return null; }
      }
      JAVA
    '';
    buildPhase = ''
      runHook preBuild
      javac -nowarn -encoding UTF-8 -proc:none -d classes \
        -cp '${pkgs.lib.concatStringsSep ":" jars}' -sourcepath src:stub ${./Roadmap.java}
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      # Impro-Visor は、ホームのこの名前のディレクトリから辞書を読む。
      home="$out/share/home/impro-visor-version-${version}-files"
      mkdir -p "$home/styles"
      cp -r vocab "$home/"
      install -Dm644 LICENSE.txt "$out/share/doc/impro-visor/LICENSE.txt"
      mkdir -p "$out/share/java"
      jar --create --file "$out/share/java/roadmap.jar" -C classes .
      makeWrapper ${jdk}/bin/java "$out/bin/roadmap-driver" --add-flags \
        "-Duser.home=$out/share/home -Djava.awt.headless=true -cp $out/share/java/roadmap.jar:${pkgs.lib.concatStringsSep ":" jars} Roadmap"
      runHook postInstall
    '';
    doInstallCheck = true;
    # Dm7 G7 CM7 を、ハ長調の一つの終止として読めること。
    installCheckPhase = ''
      printf 'Dm7 480\nG7 480\nCM7 960 end\n' | "$out/bin/roadmap-driver" | tee /dev/stderr \
        | grep -F '"keys":[{"key":"C","mode":"Major","from":0,"to":2}]'
    '';
  };
in
pkgs.writeShellApplication {
  name = "improvisor-roadmap";
  text = ''
    exec ${pkgs.python3}/bin/python3 ${./roadmap.py} ${driver}/bin/roadmap-driver \
      'Impro-Visor ${version} (${rev})' "$@"
  '';
}

# Google 公式の Colab CLI。ブラウザを開かずに GPU を借り、実行し、SSH でつなぐ。
#
# 削除条件: nixpkgs に google-colab-cli が入ったら、このファイルごと削除する。
{ lib, python3Packages }:
let
  wheel =
    {
      pname,
      version,
      hash,
      dependencies,
      module,
    }:
    python3Packages.buildPythonPackage {
      inherit pname version dependencies;
      format = "wheel";
      src = python3Packages.fetchPypi {
        pname = lib.replaceStrings [ "-" ] [ "_" ] pname;
        inherit version;
        format = "wheel";
        dist = "py3";
        python = "py3";
        sha256 = hash;
      };
      pythonImportsCheck = [ module ];
    };
  jupyter-mimetypes = wheel {
    pname = "jupyter-mimetypes";
    version = "0.3.0";
    hash = "2a5be46530a646c3a1be789a20fcfff1e72c632c1b1ca5d36a64f0435d9d2af1";
    module = "jupyter_mimetypes";
    dependencies = with python3Packages; [
      ipython
      typing-extensions
    ];
  };
  jupyter-kernel-client = wheel {
    pname = "jupyter-kernel-client";
    version = "0.9.0";
    hash = "77acb8f2f738d97625d6bd01ee8cf21c4d59790b7ba464108712db3870416f20";
    module = "jupyter_kernel_client";
    dependencies = with python3Packages; [
      jupyter-client
      jupyter-core
      jupyter-mimetypes
      requests
      traitlets
      typing-extensions
      websocket-client
    ];
  };
in
python3Packages.toPythonApplication (wheel {
  pname = "google-colab-cli";
  version = "0.8.1";
  hash = "ea7cb8a6a2ec33ac02394dc7be8acd11ca1f31444e1fa529813e8298a1d0b29e";
  module = "colab_cli.cli";
  dependencies = with python3Packages; [
    click
    filelock
    google-auth
    google-auth-oauthlib
    html2text
    jupyter-kernel-client
    keyring
    nbformat
    packaging
    prompt-toolkit
    pydantic
    pygments
    requests
    rich
    typer
    typing-extensions
    websocket-client
  ];
})

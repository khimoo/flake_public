{ twindesk, nodejs }:
twindesk.overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    substituteInPlace linux/main.js \
      --replace-fail "    s.inviting = phoneInviteView(s);" "    s.inviting = phoneInviteView(s);
        writePhoneStatus(s);"
    cat ${./phone-status.js} >> linux/main.js
  '';

  postInstall = (old.postInstall or "") + ''
    cp -r web "$out/share/twindesk/web"
    cp -r android/app/src/main/assets/web "$out/share/twindesk/android-web"
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = (old.nativeInstallCheckInputs or [ ]) ++ [ nodejs ];
  installCheckPhase = ''
    runHook preInstallCheck
    node -e "require.resolve('$out/share/twindesk/shared/web/webwire.js')"
    test -s "$out/share/twindesk/web/index.html"
    test -s "$out/share/twindesk/android-web/viewer.html"
    test -s "$out/share/twindesk/linux/vendor/scrcpy-server"
    main="$out/share/twindesk/linux/main.js"
    node --check "$main"
    grep -q '^    writePhoneStatus(s);$' "$main"
    mkdir -p "$TMPDIR/run"
    XDG_RUNTIME_DIR="$TMPDIR/run" node ${./test-phone-status.js} ${./phone-status.js}
    runHook postInstallCheck
  '';
})

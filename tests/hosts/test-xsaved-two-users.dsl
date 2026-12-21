select {
  serve_xsaved(test-xsaved-two-users, alice)
  xsaved_web_resident(test-xsaved-two-users, alice)
  etc_nixos_link(test-xsaved-two-users, alice)
  serve_xsaved(test-xsaved-two-users, bob)
}

xsaved_database(test-xsaved-two-users, alice) = "xsaved_alice"
xsaved_database(test-xsaved-two-users, bob) = "xsaved_bob"
xsaved_web_port(test-xsaved-two-users, alice) = 8765
xsaved_web_port(test-xsaved-two-users, bob) = 8775
xsaved_ml_extra(test-xsaved-two-users, alice) = "ml"
xsaved_ml_extra(test-xsaved-two-users, bob) = "ml"

select {
  serve_xsaved(test-xsaved-two-users, alice)
  xsaved_web_resident(test-xsaved-two-users, alice)
  etc_nixos_link(test-xsaved-two-users, alice)
  serve_xsaved(test-xsaved-two-users, bob)
}

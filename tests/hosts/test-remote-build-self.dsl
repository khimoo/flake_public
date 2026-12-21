service_host(builds) = test-remote-build-self
service_user(builds) = test
build_features(test-remote-build-self) = ["benchmark", "big-parallel"]

select {
  remote_build(test-remote-build-self, test)
}

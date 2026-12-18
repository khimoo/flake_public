# Names with a fixed meaning in the component files and the DSL rules of props.
rec {
  # Values the plan passes by these names instead of a component's public values.
  virtual = [
    "host"
    "user"
    "machines"
    "owner"
    "roles"
  ];
  # Parameters filled from the component itself: the writes it receives and the exact
  # assignments its own rule entails.
  injected = [
    "incoming"
    "requirements"
  ];
  # Arguments of the file. They come from the module the component's functions run in;
  # config carries only config.lib.
  moduleArgs = [
    "config"
    "lib"
    "pkgs"
    "inputs"
  ];
  settings = [
    "nixos"
    "user_nixos"
    "home"
  ];
  functions = [
    "public"
    "writes"
  ]
  ++ settings;
  attributes = functions ++ [
    "accept"
    "kind"
    "needs"
    "role"
  ];
  reserved = virtual ++ injected ++ moduleArgs;
}

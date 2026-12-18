contract <= { unsafe("contract.nix") }
tagged(tag) <= { nixos.test.tags has tag }
paired <= { tagged("alpha"), tagged("pair") }
greeting(word) <= { home.test.words has word }
hello <= { greeting("hello") }
bye <= { greeting("bye") }

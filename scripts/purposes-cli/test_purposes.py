import unittest

import purposes as p

ALICE = ["home-manager", "users", "alice"]
BOB = ["home-manager", "users", "bob"]
DSL = "props/rules.dsl"


def fact(path, value, op="set"):
    return {"op": op, "path": path, "value": value}


def block(code, *, path=(), arguments=0, settings=None, reason=None, line=1):
    b = {"file": DSL, "line": line, "column": 1, "path": list(path), "arguments": arguments, "code": code}
    if settings is not None:
        b.update(settings=[{"path": k, "value": v} for k, v in settings], reason=reason)
    return b


def element(name, *, requires=(), facts=(), unsafe=(), location=DSL + ":1:1"):
    return name, {"location": location, "requires": list(requires), "facts": list(facts), "unsafe": list(unsafe)}


def selection(user, purposes, *items):
    return {"user": user, "purposes": purposes, "elements": dict(items)}


def host(*selections, file="hosts/h/default.nix"):
    return {"system": "x86_64-linux", "file": file, "selections": list(selections)}


class Derive(unittest.TestCase):
    def test_the_shortest_explanation_wins(self):
        items = [element("p", requires=["tools"]), element("tools", requires=["editor"]), element("editor")]
        self.assertEqual(p.derive(selection(None, ["p"], *items))["editor"], "tools")
        both = selection(None, ["p", "q"], *items, element("q", requires=["editor"]))
        self.assertEqual(p.derive(both)["editor"], "q")

    def test_distinct_ground_calls_of_one_rule_are_separate_names(self):
        parents = p.derive(selection(
            None, ["a", "b"], element("a", requires=['tagged("x")']), element("b", requires=['tagged("y")']),
            element('tagged("x")'), element('tagged("y")')))
        self.assertEqual(parents['tagged("x")'], "a")
        self.assertEqual(parents['tagged("y")'], "b")

    def test_a_purpose_spelled_unlike_its_call_is_still_a_root(self):
        s = selection(None, ['tagged( "x" )'], element('tagged("x")', requires=["base"]), element("base"))
        self.assertEqual(p.derive(s), {'tagged("x")': None, "base": 'tagged("x")'})


class WhyAndExplain(unittest.TestCase):
    """shared is reached in a different way, and sets a different option, in each selection."""
    hosts = {
        "h": host(
            selection(None, ["shared"], element("shared", facts=[fact(["services", "x", "enable"], True)])),
            selection("alice", ["p"], element("p", requires=["shared"], location="props/p.dsl:2:1"),
                      element("shared", requires=["extra"], facts=[fact(ALICE + ["home", "a"], 1)]),
                      element("extra", unsafe=[block("import ./x.nix", path=ALICE, settings=[],
                                                     reason="the module needs the argument user", line=7)])),
            selection("bob", [])),
        "elsewhere": host(selection(None, ["other"], element("other", unsafe=[block("import ./o.nix")]))),
    }

    def test_why_explains_a_user_by_its_own_plan(self):
        self.assertEqual(p.why(self.hosts, "h", "alice", "shared"), "\n".join([
            "shared  (required by p at props/p.dsl:2:1)",
            "  p  (purpose of user alice in hosts/h/default.nix)",
            "  sets options:",
            "    home-manager.users.alice.home.a",
        ]) + "\n")

    def test_why_explains_what_the_host_itself_selects(self):
        self.assertEqual(p.why(self.hosts, "h", None, "shared"), "\n".join([
            "shared  (purpose of the host in hosts/h/default.nix)",
            "  sets options:",
            "    services.x.enable",
        ]) + "\n")

    def test_why_names_who_else_selects_an_unselected_element(self):
        self.assertEqual(p.why(self.hosts, "h", "bob", "shared"),
                         "shared is not selected by user bob on h (selected by the host, user alice)\n")
        self.assertEqual(p.why(self.hosts, "h", None, "other"), "other is not selected by the host on h\n")

    def test_why_rejects_an_unknown_user(self):
        with self.assertRaisesRegex(p.Failure, 'no user "carol"'):
            p.why(self.hosts, "h", "carol", "shared")

    def test_explain_joins_the_selections_of_the_host(self):
        out = p.explain(self.hosts, "h", "shared")
        self.assertIn("selected on h: by the host, user alice\n", out)
        self.assertIn("requires:       extra\n", out)
        self.assertIn("required by:    p\n", out)
        self.assertIn("sets options:   home-manager.users.alice.home.a, services.x.enable\n", out)

    def test_explain_shows_where_a_module_goes_and_that_it_was_not_read(self):
        out = p.explain(self.hosts, "h", "extra")
        self.assertIn("props/rules.dsl:7:1 into home-manager.users.alice: import ./x.nix\n", out)
        self.assertIn("not read: the module needs the argument user\n", out)

    def test_explain_keeps_one_block_with_different_arguments_apart(self):
        def mount():
            return element("mount", unsafe=[block("import ./mount.user.nix", arguments=1)])
        hosts = {"h": host(selection("alice", ["mount"], mount()), selection("bob", ["mount"], mount()))}
        out = p.explain(hosts, "h", "mount")
        for user in ["alice", "bob"]:
            self.assertIn(f"props/rules.dsl:1:1 with 1 argument(s) for user {user}: import ./mount.user.nix\n", out)

    def test_explain_describes_an_element_of_another_host(self):
        out = p.explain(self.hosts, "h", "other")
        self.assertIn("selected on h: false\n", out)
        self.assertIn("import ./o.nix", out)
        self.assertNotIn("sets options", out)
        with self.assertRaisesRegex(p.Failure, 'no host selects an element "nothing"'):
            p.explain(self.hosts, "h", "nothing")


class Affected(unittest.TestCase):
    def affected(self, paths, *, code="import ./q.nix", sources=None):
        hosts = {
            "h": host(selection("u", ["q"], element("q", unsafe=[block(code)]))),
            "elsewhere": host(selection(None, ["other"], element("other", unsafe=[block("import ./sub/q.nix")]))),
        }
        return p.affected(hosts, sources or {}, paths, {"hosts/h/default.nix"})

    every = {"elements": [p.ALL], "hosts": ["h", "elsewhere"]}

    def test_follows_imports_from_the_block_to_the_hosts_that_select_it(self):
        sources = {"props/q.nix": "import ./helper.nix", "props/helper.nix": "import ./more.nix"}
        for path in ["props/q.nix", "props/more.nix"]:
            self.assertEqual(self.affected([path], sources=sources), {"elements": ["q"], "hosts": ["h"]})
        self.assertEqual(self.affected(["props/sub/q.nix"], sources=sources),
                         {"elements": ["other"], "hosts": ["elsewhere"]})

    def test_the_file_name_carries_no_meaning(self):
        self.assertEqual(self.affected(["props/q.home.nix"], code="import ./q.home.nix\n"),
                         {"elements": ["q"], "hosts": ["h"]})

    def test_a_helper_applied_to_a_module_owns_both_files(self):
        for path in ["props/q.nix", "props/helper.nix"]:
            self.assertEqual(self.affected([path], code="import ./helper.nix (import ./q.nix)")["elements"],
                             ["q"])

    def test_untraceable_changes_run_every_check(self):
        for path in ["props/x.dsl", "unknown.nix", "hosts/h/default.nix", "lib/configurations.nix"]:
            self.assertEqual(self.affected([path]), self.every)

    def test_documents_affect_nothing(self):
        self.assertEqual(self.affected(["docs/a.md"], code="import (./. + name)"), {"elements": [], "hosts": []})

    def test_a_block_that_may_read_other_files_runs_every_check(self):
        for code in ['import (./. + "q.nix")', "import ./${name}.nix", 'import "${inputs.self}/q.nix"',
                     "import <q>", "import path", "import ./q.nix { file = /etc/x; }"]:
            self.assertEqual(self.affected(["props/sub/q.nix"], code=code), self.every, code)

    def test_a_block_without_paths_depends_only_on_its_dsl_file(self):
        self.assertEqual(self.affected(["props/sub/q.nix"], code="{ ... }: { services.x.enable = true; }"),
                         {"elements": ["other"], "hosts": ["elsewhere"]})


class Graph(unittest.TestCase):
    hosts = {"h": host(
        selection(None, ["base"], element("base", facts=[fact(["boot", "foo"], True)])),
        selection("alice", ["base"], element("base", requires=["q"], facts=[fact(["boot", "foo"], True)]),
                  element("q", unsafe=[block("import ./q.nix", path=ALICE, line=3, settings=[
                      (["home", "file", ".local/x.desktop", "text"], "x")])])),
        selection("bob", ["q"], element("q", facts=[fact(BOB + ["home", "packages"], {"ref": "pkgs.jq"}, "member")])))}

    def test_each_selection_keeps_its_own_definition_of_an_element(self):
        system, alice, bob = p.graph_hosts(self.hosts)[0]["selections"]
        self.assertEqual([s["user"] for s in (system, alice, bob)], [None, "alice", "bob"])
        self.assertEqual((system["edges"], alice["edges"]), ([], [{"from": "base", "to": "q"}]))
        self.assertEqual([(n["id"], n["role"]) for n in alice["nodes"]], [("base", "purpose"), ("q", "")])
        self.assertEqual(alice["nodes"][1]["settings"], [{
            "path": 'home-manager.users.alice.home.file.".local/x.desktop".text', "op": "set", "value": '"x"',
            "written": ["home", "file", ".local/x.desktop", "text"], "at": {"file": DSL, "line": 3},
            "files": ["props/q.nix"]}])
        self.assertEqual(bob["nodes"][0]["settings"], [{
            "path": "home-manager.users.bob.home.packages", "op": "member", "value": "pkgs.jq",
            "written": BOB + ["home", "packages"], "at": None, "files": []}])

    def test_options_are_distinct_per_host(self):
        self.assertEqual(p.graph_options(self.hosts), {"h": [
            {"display": "boot.foo", "parts": ["boot", "foo"]},
            {"display": 'home-manager.users.alice.home.file.".local/x.desktop".text',
             "parts": ALICE + ["home", "file", ".local/x.desktop", "text"]},
            {"display": "home-manager.users.bob.home.packages", "parts": BOB + ["home", "packages"]}]})

    def test_long_and_multiline_values_are_written_one_item_per_line(self):
        long = "あ" * 90
        self.assertEqual(p.display([long]), '[\n  "' + long + '"\n]')
        self.assertEqual(p.display({"text": "one\ntwo"}), "{\n  \"text\": ''\none\ntwo\n  ''\n}")

    def test_page_data_cannot_close_the_script_element(self):
        page = p.render_graph([], {"x": "</script>&"}, {}, {})
        self.assertNotIn("</script>&", page)
        self.assertIn("\\u003c/script\\u003e\\u0026", page)


if __name__ == "__main__":
    unittest.main()

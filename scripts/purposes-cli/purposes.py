"""Diagnostics for the purposes configuration: why, explain, affected and graph.

The data comes from lib/configurations.nix through diagnostics.nix. Each host has one selection of its own and
one per user. Purposes compiles a plan for each, and that plan selects the calls; this module only reads the
plans and walks the calls they require to explain them. A selection gives the @ variables their values, so the
same call can require and set different things in two selections, and it is always looked up in its selection.
"""

import json
import os
import posixpath
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent

USAGE = """usage:
  purposes why <host> [<user>] <element>   (prints the root and rules that select element for user, or for the host itself)
  purposes explain <host> <element>        (prints what element requires, what requires it and what it sets on host)
  purposes affected <changed-path>...      (prints {"elements": [...], "hosts": [...]}; elements is ["ALL"] when every check must run)
  purposes graph-options
  purposes graph <out.html>"""

# ALL stands for "every check": a changed file whose effect cannot be traced to the calls that use it
# (a DSL file, a host file, the owner's values, the adapter, an unreferenced repository file).
ALL = "ALL"


class Failure(Exception):
    pass


# --- plans ----------------------------------------------------------------------------------


def derive(selection):
    """Explains a selection: breadth first from every root, so each call keeps a shortest explanation.
    Ties go to the root that sorts first. The plan itself decides what is selected; this only walks the
    calls the selected rules require.

    Returns {name: parent}, where the parent of a root is None."""
    elements = selection["elements"]
    required = {r for e in elements.values() for r in e["requires"]}
    # A purpose can be spelled differently from the call it selects, but a call that none requires is a root.
    parents = {name: None for name in sorted(elements) if name in selection["purposes"] or name not in required}
    frontier = list(parents)
    while frontier:
        following = []
        for parent in frontier:
            for child in elements[parent]["requires"]:
                if child not in parents and child in elements:
                    parents[child] = parent
                    following.append(child)
        frontier = following
    return parents


def selector(selection):
    """Who makes a selection, in words."""
    return "the host" if selection["user"] is None else "user " + selection["user"]


def selecting(host, name):
    return [s for s in host["selections"] if name in s["elements"]]


def unique(items):
    return list(dict.fromkeys(items))


def settings(element):
    """What a call sets, as {"op", "path", "value", "block"}, with paths in the host's configuration. A fact has
    the block None. An unsafe block has settings only when the diagnostics were asked for its host's."""
    found = [{**f, "block": None} for f in element["facts"]]
    for b in element["unsafe"]:
        found += [{"op": "set", "path": b["path"] + s["path"], "value": s["value"], "block": b}
                  for s in b.get("settings", [])]
    return found


def option_names(element):
    return sorted({option_path(s["path"]) for s in settings(element)})


# --- why and explain ------------------------------------------------------------------------


def why(hosts, host_name, user_name, name):
    """user_name is None for the host's own selection."""
    host = hosts[host_name]
    selection = next((s for s in host["selections"] if s["user"] == user_name), None)
    if selection is None:
        raise Failure(f'host {host_name} has no user "{user_name}"')
    parents = derive(selection)
    if name not in parents:
        others = ", ".join(selector(s) for s in selecting(host, name))
        return (f"{name} is not selected by {selector(selection)} on {host_name}"
                + (f" (selected by {others})" if others else "") + "\n")
    elements = selection["elements"]
    lines = []

    def show(n, indent):
        parent = parents[n]
        if parent is None:
            lines.append(f"{indent}{n}  (purpose of {selector(selection)} in {host['file']})")
        else:
            lines.append(f"{indent}{n}  (required by {parent} at {elements[parent]['location']})")
            show(parent, indent + "  ")

    show(name, "")
    options = option_names(elements[name])
    if options:
        lines.append("  sets options:")
        lines.extend("    " + o for o in options)
    lines.extend("  " + u for u in unread(elements[name]))
    return "\n".join(lines) + "\n"


def block_at(block):
    return f"{block['file']}:{block['line']}:{block['column']}"


def unread(element):
    """The blocks whose settings are missing from the output, so that a short list is not read as complete."""
    return [f"settings of {block_at(b)} not read: {b['reason']}" for b in element["unsafe"] if b.get("reason")]


def explain(hosts, host_name, name):
    """A call that the host does not select is described as the other hosts select it."""
    here = selecting(hosts[host_name], name)
    found = here or [s for h in hosts.values() for s in selecting(h, name)]
    if not found:
        raise Failure(f'no host selects an element "{name}"')
    uses = [s["elements"][name] for s in found]

    def listed(items):
        return ", ".join(unique(items))

    lines = [
        name,
        f"  rule at:        {listed(e['location'] for e in uses)}",
        f"  selected on {host_name}: {'by ' + listed(selector(s) for s in here) if here else 'false'}",
        f"  requires:       {listed(r for e in uses for r in e['requires'])}",
        "  required by:    " + ", ".join(sorted({o for s in here for o, e in s["elements"].items()
                                                  if name in e["requires"]})),
    ]
    for s, e in zip(found, uses):
        for b in e["unsafe"]:
            destination = f" into {option_path(b['path'])}" if b["path"] else ""
            # Blocks with arguments can differ between selections at one destination.
            given = f" with {b['arguments']} argument(s) for {selector(s)}" if b["arguments"] else ""
            lines.append(f"  module:         {block_at(b)}{destination}{given}: {' '.join(b['code'].split())}")
    if here:
        lines.append(f"  sets options:   {', '.join(sorted({o for e in uses for o in option_names(e)}))}")
        lines.extend("  " + u for e in uses for u in unread(e))
    return "\n".join(unique(lines)) + "\n"


# --- affected -------------------------------------------------------------------------------

QUOTED_PATH = re.compile(r'"([A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+)"')
NIX_PATH = re.compile(r"(?<![\w/.\"])((?:\.\./|\./)+[A-Za-z0-9_.+-]+(?:/[A-Za-z0-9_.+-]+)*)")


def nix_paths(file, source):
    """The repo paths of the Nix path literals in source, which is written in file."""
    base = posixpath.dirname(file)
    resolved = (posixpath.normpath(posixpath.join(base, literal)) for literal in NIX_PATH.findall(source))
    return unique(p for p in resolved if not p.startswith(".."))


def repo_paths(file, source):
    """The repo paths a file names: quoted repo-relative strings and Nix path literals."""
    return set(QUOTED_PATH.findall(source)) | set(nix_paths(file, source))


def block_files(block):
    return nix_paths(block["file"], block["code"])


def opaque(block):
    """Whether the code of a block can read files that its path literals do not name. Without parsing Nix,
    only code that imports literals directly and builds no other path is known not to."""
    rest = NIX_PATH.sub("\0", block["code"])
    return bool(re.search(r"[/$+<]|\bimport\b(?![\s(]*\0)", rest))


def names(path, referenced):
    """Whether path is one of the referenced repo paths or lies below one of them."""
    return any(path == r or path.startswith(r + "/") for r in referenced)


def affected(hosts, sources, paths, shared_files):
    """Maps changed repo paths to the calls whose modules can change, and to the hosts that select them: the
    calls with an unsafe block that names a changed file or reaches it through the files it names.

    A module can read any option of its configuration, so every other call of such a host can see the change.
    sources maps a repo file to its text, for the files the blocks can reach; shared_files are the host files
    and the owner's values, which reach every module."""
    reaches = {}

    def reached(file, seen):
        if file in reaches:
            return reaches[file]
        seen = seen | {file}
        out = {file}
        text = sources.get(file)
        if text is not None:
            for r in repo_paths(file, text):
                for f in sources:
                    if f not in seen and (f == r or f.startswith(r + "/")):
                        out |= reached(f, seen)
                out.add(r)
        reaches[file] = out
        return out

    def block_reaches(block):
        out = set()
        for r in block_files(block):
            out.add(r)
            for f in sources:
                if names(f, [r]):
                    out |= reached(f, frozenset())
        return out

    every = {"elements": [ALL], "hosts": list(hosts)}
    changed = []
    for p in paths:
        p = posixpath.normpath(p.replace(os.sep, "/"))
        if p.startswith("docs/") or (p.endswith(".md") and not p.startswith("props/")):
            continue
        # A DSL file can change any rule, and through it every plan and every host's selections.
        if p.endswith(".dsl") or p in shared_files or p.startswith("lib/"):
            return every
        changed.append(p)

    blocks = [(h, name, b) for h, host in hosts.items() for s in host["selections"]
              for name, e in s["elements"].items() for b in e["unsafe"]]
    if changed and any(opaque(b) for _, _, b in blocks):
        return every
    reach = [(h, name, block_reaches(b)) for h, name, b in blocks]
    elements, on = set(), set()
    for p in changed:
        owners = [(h, name) for h, name, files in reach if names(p, files)]
        if not owners:
            return every
        on.update(h for h, _ in owners)
        elements.update(name for _, name in owners)
    return {"elements": sorted(elements), "hosts": [h for h in hosts if h in on]}


# --- graph ----------------------------------------------------------------------------------

PLAIN_ATTR = re.compile(r"^[A-Za-z_][A-Za-z0-9_'-]*$")


def option_path(parts):
    """Quotes the parts that are not plain attribute names, as Nix does, so that a part like
    ".local/share/x.desktop" stays one part when the parts are joined with dots."""
    return ".".join(p if PLAIN_ATTR.match(p) else json.dumps(p, ensure_ascii=False) for p in parts)


def has_newline(v):
    if isinstance(v, str):
        return "\r" in v or "\n" in v
    if isinstance(v, list):
        return any(has_newline(x) for x in v)
    if isinstance(v, dict):
        return any("\r" in k or "\n" in k or has_newline(x) for k, x in v.items())
    return False


def display_value(v, multiline, depth):
    if v is None:
        return "None"
    if isinstance(v, bool):
        return "True" if v else "False"
    if isinstance(v, str):
        if multiline and ("\r" in v or "\n" in v):
            return "''\n" + v + "\n" + "  " * depth + "''"
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, (int, float)):
        return json.dumps(v)
    if isinstance(v, list):
        return collection("[", "]", [display_value(x, multiline, depth + 1) for x in v], multiline, depth)
    if isinstance(v, dict):
        if len(v) == 1:
            (k, x), = v.items()
            if k == "ref" and isinstance(x, str) and x.startswith("pkgs."):
                return x
            # show.nix marks values JSON cannot hold: $drv, $path, $function and the like.
            if k.startswith("$"):
                return k[1:] + "(" + display_value(x, multiline, depth) + ")"
        parts = [json.dumps(k, ensure_ascii=False) + ": " + display_value(v[k], multiline, depth + 1) for k in sorted(v)]
        return collection("{", "}", parts, multiline, depth)
    raise Failure(f"unsupported value {type(v).__name__}")


def collection(open_, close, parts, multiline, depth):
    if not multiline or not parts:
        return open_ + ", ".join(parts) + close
    indent = "  " * depth
    return open_ + "\n" + indent + "  " + (",\n" + indent + "  ").join(parts) + "\n" + indent + close


def display(v):
    """Writes a value on one line when it is short and one item per line otherwise."""
    line = display_value(v, False, 0)
    if len(line) <= 80 and not has_newline(v):
        return line
    return display_value(v, True, 0)


def graph_setting(s):
    b = s["block"]
    return {"path": option_path(s["path"]), "op": s["op"], "value": display(s["value"]),
            # What the author of the block wrote: the path below the block's destination.
            "written": s["path"][len(b["path"]):] if b else s["path"],
            "at": None if b is None else {"file": b["file"], "line": b["line"]},
            "files": [] if b is None else block_files(b)}


def graph_hosts(hosts):
    """Per host and selection, the calls with what they set and the calls they require."""
    out = []
    for h, host in hosts.items():
        selections = []
        for s in host["selections"]:
            parents = derive(s)
            nodes = [{"id": name, "role": "purpose" if parents[name] is None else "",
                      "location": s["elements"][name]["location"],
                      "files": unique(f for b in s["elements"][name]["unsafe"] for f in block_files(b)),
                      "unread": unread(s["elements"][name]),
                      "settings": [graph_setting(x) for x in settings(s["elements"][name])]}
                     for name in sorted(parents)]
            edges = [{"from": name, "to": t} for name in sorted(parents)
                     for t in s["elements"][name]["requires"] if t in parents]
            selections.append({"user": s["user"], "nodes": nodes, "edges": edges})
        out.append({"name": h, "system": host["system"], "file": host["file"], "selections": selections})
    return out


def graph_options(hosts):
    """The distinct option paths per host, for final-values.nix to read."""
    return {h: list({option_path(x["path"]): {"display": option_path(x["path"]), "parts": x["path"]}
                     for s in host["selections"] for name in sorted(s["elements"])
                     for x in settings(s["elements"][name])}.values())
            for h, host in hosts.items()}


def declaring_sources(final):
    paths = {p["file"] for options in final.values() for o in options.values() for p in o["positions"] or []}
    files = {}
    for p in paths:
        try:
            files[p] = Path(p).read_text()
        except OSError:
            pass
    return files


def config_sources(repo, hosts):
    """The text of the host declarations, the DSL files and the files the unsafe blocks name, by repo path."""
    files = {host["file"] for host in hosts.values()}
    for host in hosts.values():
        for s in host["selections"]:
            for e in s["elements"].values():
                files.add(e["location"].rsplit(":", 2)[0])
                for b in e["unsafe"]:
                    files.update([b["file"], *block_files(b)])
    return {f: Path(repo, f).read_text() for f in sorted(files) if Path(repo, f).is_file()}


def render_graph(graph, final, sources, declaring):
    page = (HERE / "graph.html").read_text()
    # json.dumps cannot escape <, > and &, so escape them so no value closes the script element early.
    data = json.dumps({"hosts": graph, "final": final, "sources": sources, "declaring": declaring},
                      ensure_ascii=False)
    data = data.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    return page.replace("{{DATA}}", data, 1)


# --- I/O ------------------------------------------------------------------------------------


def nix_eval(expr):
    result = subprocess.run(
        ["nix", "eval", "--impure", "--json", "--no-update-lock-file", "--expr", expr],
        stdout=subprocess.PIPE, check=False)
    if result.returncode != 0:
        raise Failure("nix eval failed")
    return json.loads(result.stdout)


def nix_string(value):
    return json.dumps(value).replace("${", "\\${")


def diagnostics(repo, settings_of=()):
    names_ = " ".join(nix_string(h) for h in settings_of)
    return nix_eval(f"import {nix_string(str(HERE / 'diagnostics.nix'))} "
                    f"{{ repo = {nix_string(str(repo))}; settingsOf = [ {names_} ]; }}")


def repo_sources(repo, files):
    """The text of the repository files below the directories that hold unsafe files."""
    roots = {posixpath.dirname(f) for f in files}
    found = {}
    for r in roots:
        for path in Path(repo, r).rglob("*"):
            if path.is_file() and path.suffix in (".nix", ".sh", ".py", ".lua", ".kdl", ".qml", ".js", ".json",
                                                  ".conf", ".toml", ".yaml", ".md"):
                try:
                    found[str(path.relative_to(repo))] = path.read_text()
                except (OSError, UnicodeDecodeError):
                    pass
    return found


def run(repo, args):
    repo = Path(repo).resolve()
    if not args:
        raise Failure(USAGE)
    command, rest = args[0], args[1:]
    if command == "affected" and rest:
        hosts = diagnostics(repo)
        named = {f for host in hosts.values() for s in host["selections"] for e in s["elements"].values()
                 for b in e["unsafe"] for f in block_files(b)}
        shared = {h["file"] for h in hosts.values()} | {"hosts/owner.nix"}
        print(json.dumps(affected(hosts, repo_sources(repo, named), rest, shared), separators=(",", ":")))
        return
    if (command == "why" and len(rest) in (2, 3)) or (command == "explain" and len(rest) == 2):
        host = rest[0]
        hosts = diagnostics(repo)
        if host not in hosts:
            raise Failure(f"unknown host {host}")
        hosts = diagnostics(repo, [host])
        if command == "why":
            sys.stdout.write(why(hosts, host, rest[1] if len(rest) == 3 else None, rest[-1]))
        else:
            sys.stdout.write(explain(hosts, host, rest[1]))
        return
    if (command == "graph" and len(rest) == 1) or (command == "graph-options" and not rest):
        hosts = diagnostics(repo, sorted(diagnostics(repo)))
        options = graph_options(hosts)
        if command == "graph-options":
            print(json.dumps(options))
            return
        with tempfile.TemporaryDirectory() as work:
            options_file = Path(work, "options.json")
            options_file.write_text(json.dumps(options))
            final = nix_eval(f"import {nix_string(str(HERE / 'final-values.nix'))} {{ "
                             f"flakeRef = {nix_string('git+file://' + str(repo))}; "
                             f"optionsFile = {nix_string(str(options_file))}; }}")
        page = render_graph(graph_hosts(hosts), final, config_sources(repo, hosts), declaring_sources(final))
        Path(rest[0]).write_text(page)
        return
    raise Failure(USAGE)


def main():
    try:
        run(sys.argv[1], sys.argv[2:])
    except Failure as e:
        print("purposes:", e, file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()

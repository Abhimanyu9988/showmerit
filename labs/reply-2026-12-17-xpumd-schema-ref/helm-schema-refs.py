#!/usr/bin/env python3
"""Find external $refs in a Helm chart's values.schema.json files, or copy what they point to into the chart.

  python3 helm-schema-refs.py list   <chart folder or .tgz>    print every external $ref, subcharts included; exit 1 if any
  python3 helm-schema-refs.py inline <chart folder>            rewrite each values.schema.json so it needs no other file

Helm 4.3.3 and 3.22.2 stopped loading http, https and file $refs (GHSA-93vf-7wpc-3qjq). `inline` downloads each
referenced definition once, now, on your machine, and stores only the definitions in use under "$defs", so Helm keeps
validating values without fetching anything. It downloads the URLs the chart names, so run it on charts you trust and
read the diff. Only the Python standard library. It stops with an error on anything it can't copy safely.
"""
import json
import pathlib
import re
import shutil
import sys
import tarfile
import tempfile
import urllib.parse
import urllib.request

ROOT_URI = "file:///values.schema.json"      # the address Helm gives the chart's own schema
DATA = {"enum", "const", "default", "examples", "example"}   # plain data: a "$ref" in here is not a reference
MAPS = {"properties", "patternProperties", "$defs", "definitions", "dependentSchemas"}   # name -> schema
UNSUPPORTED = {"$anchor", "$dynamicRef", "$dynamicAnchor", "$recursiveRef", "$recursiveAnchor"}
docs = {}


def walk(node, base, visit, is_map=False):
    """Call visit(schema, base address) on every schema in the document, following nested $ids."""
    if isinstance(node, list):
        for item in node:
            walk(item, base, visit)
    elif isinstance(node, dict):
        if not is_map:
            if isinstance(node.get("$id"), str):
                base = urllib.parse.urljoin(base, node["$id"])
            visit(node, base)
        for key, value in list(node.items()):
            if is_map or key not in DATA:
                walk(value, base, visit, not is_map and key in MAPS)


def external_refs(schema):
    """[(ref as written, full address)] for every $ref that leaves this document."""
    own, found = {ROOT_URI}, []
    walk(schema, ROOT_URI, lambda s, b: own.add(b.split("#")[0]))

    def visit(s, base):
        if isinstance(s.get("$ref"), str):
            full = urllib.parse.urljoin(base, s["$ref"])
            if full.split("#")[0] not in own:
                found.append((s["$ref"], full))
    walk(schema, ROOT_URI, visit)
    return found


def load(url, folder):
    """The document at an address. file:///x.json is how Helm reads a relative $ref, so that's x.json next to the schema."""
    if url.startswith("file:///"):
        path = (folder / urllib.parse.unquote(url[len("file:///"):])).resolve()
        if not path.is_relative_to(folder.resolve()) or not path.is_file():
            sys.exit(f"cannot copy {url}: no such file next to {folder}/values.schema.json")
        return json.loads(path.read_text())
    if url not in docs:
        if not url.startswith(("https://", "http://")):
            sys.exit(f"cannot copy {url}: only http, https and files next to the schema can be copied")
        print(f"   downloading {url}")
        ask = urllib.request.Request(url, headers={"User-Agent": "helm-schema-refs.py"})   # some hosts refuse Python's default
        with urllib.request.urlopen(ask, timeout=30) as r:
            docs[url] = json.load(r)
    return docs[url]


def point(doc, fragment, url):
    """The schema at #/a/b, plus the base address that applies there."""
    base, node = url, doc
    if isinstance(doc, dict) and isinstance(doc.get("$id"), str):
        base = urllib.parse.urljoin(base, doc["$id"])
    if fragment and not fragment.startswith("/"):
        sys.exit(f"cannot copy {url}#{fragment}: named anchors aren't supported")
    for part in fragment.split("/")[1:]:
        part = urllib.parse.unquote(part).replace("~1", "/").replace("~0", "~")
        node = node[int(part)] if isinstance(node, list) else node[part]
        if isinstance(node, dict) and isinstance(node.get("$id"), str):
            base = urllib.parse.urljoin(base, node["$id"])
    return node, base


def inline(schema, folder):
    """Copy every external definition this schema reaches into $defs and point the $refs at the copies."""
    names, used = {}, set(schema.get("$defs", {}))
    own = {ROOT_URI, urllib.parse.urljoin(ROOT_URI, schema.get("$id", ""))}
    copies = {}

    def name_for(target):
        if target not in names:
            url, _, fragment = target.partition("#")
            stem = re.sub(r"\.json$", "", url.rsplit("/", 1)[-1])
            if stem == "values.schema":
                stem = url.rsplit("/", 2)[-2] + "-values"
            base = re.sub(r"[^A-Za-z0-9._-]", "-", f"{stem}.{fragment.rsplit('/', 1)[-1]}".strip("._")) or "ref"
            name, n = base, 2
            while name in used:
                name, n = f"{base}-{n}", n + 1
            used.add(name)
            names[target] = name
            node, start = point(load(url, folder), fragment, url)
            node = json.loads(json.dumps(node))       # our own copy
            copies[name] = node
            rewrite(node, start, inside_copy=True)
        return names[target]

    def rewrite(node, start, inside_copy):
        def visit(s, base):
            bad = UNSUPPORTED & s.keys()
            if bad:
                sys.exit(f"cannot copy a schema that uses {', '.join(sorted(bad))}")
            if inside_copy:
                s.pop("$id", None)
                s.pop("$schema", None)
            if isinstance(s.get("$ref"), str):
                full = urllib.parse.urljoin(base, s["$ref"])
                if inside_copy or full.split("#")[0] not in own:
                    todo.append((s, full if "#" in full else full + "#"))
        walk(node, start, visit)

    todo = []
    rewrite(schema, ROOT_URI, inside_copy=False)
    while todo:
        s, target = todo.pop(0)
        s["$ref"] = "#/$defs/" + name_for(target)
    if copies:
        schema.setdefault("$defs", {}).update(copies)
    return len(copies)


def unpack(archive, into):
    with tarfile.open(archive) as tar:
        tar.extractall(into, filter="data")


def schemas(chart):
    return sorted(p for p in chart.rglob("values.schema.json"))


def unpack_subcharts(chart):
    """Turn charts/*.tgz into folders, at any depth, so their schemas can be read (and edited)."""
    while True:
        archives = [p for p in chart.rglob("*.tgz") if p.parent.name == "charts"]
        if not archives:
            return
        for a in archives:
            unpack(a, a.parent)
            a.unlink()


def count(chart):
    total = 0
    for path in schemas(chart):
        refs = external_refs(json.loads(path.read_text()))
        total += len(refs)
        seen = {}
        for _, full in refs:
            seen[full.split("#")[0]] = seen.get(full.split("#")[0], 0) + 1
        for url, n in sorted(seen.items()):
            print(f"{path.relative_to(chart)}: {n} x {url}")
    return total


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("list", "inline"):
        sys.exit(__doc__)
    mode, source = sys.argv[1], pathlib.Path(sys.argv[2])
    if mode == "list":
        with tempfile.TemporaryDirectory() as tmp:   # read a copy, so `list` never changes your chart
            work = pathlib.Path(tmp) / "chart"
            if source.is_file():
                unpack(source, work)
            else:
                shutil.copytree(source, work, symlinks=True)
            unpack_subcharts(work)
            total = count(work)
        print(f"{total} external $refs" + (": Helm 4.3.3 and 3.22.2 refuse a schema that has one" if total else ""))
        sys.exit(1 if total else 0)
    if not source.is_dir():
        sys.exit("inline needs a chart folder: run `helm pull <chart> --untar` first")
    unpack_subcharts(source)
    for path in schemas(source):
        schema = json.loads(path.read_text())
        refs = external_refs(schema)
        if not refs:
            continue
        before = path.stat().st_size
        n = inline(schema, path.parent)
        path.write_text(json.dumps(schema, indent=2) + "\n")
        print(f"{path}: {len(refs)} external $refs, {n} definitions copied, {before} -> {path.stat().st_size} bytes")
    left = count(source)
    if left:
        sys.exit(f"{left} external $refs left")


if __name__ == "__main__":
    main()

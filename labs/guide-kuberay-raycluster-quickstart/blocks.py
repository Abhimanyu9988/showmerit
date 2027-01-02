#!/usr/bin/env python3
"""[ours] Cuts the fenced code blocks out of a guide page, in order, so each one runs exactly as written.
Usage: blocks.py <page.md> <out dir> <prefix> [lang,lang,...]
Counts every fenced block with a language (```sh, ```text, ```shell, ...), numbering them 1, 2, ... in page order, and
writes those whose language is in the list (default sh,shell,bash) as <prefix><n>.sh. The Ray pages use ```sh for both
commands and sample output, so check.sh names which numbers are commands and which are the page's sample output.
Also reads Hugo's {{< codeFromInline lang="bash" >}} ... {{< /codeFromInline >}} blocks (the kind page), counted the
same way. Prints one line per block: name, language, first line."""
import os, sys, textwrap

page, out, prefix = sys.argv[1], sys.argv[2], sys.argv[3]
langs = set((sys.argv[4] if len(sys.argv) > 4 else "sh,shell,bash").split(","))
lines = open(page, encoding="utf-8").read().split("\n")
os.makedirs(out, exist_ok=True)
n, i = 0, 0
while i < len(lines):
    s = lines[i].strip()
    lang = end = None
    if s.startswith("```") and s != "```":
        lang, end = s[3:].strip(), "```"
    elif s.startswith('{{< codeFromInline lang="'):
        lang, end = s.split('"')[1], "{{< /codeFromInline >}}"
    if lang:
        body = []
        i += 1
        while i < len(lines) and lines[i].strip() != end:
            body.append(lines[i]); i += 1
        n += 1
        text = textwrap.dedent("\n".join(body)).rstrip() + "\n"
        name = f"{prefix}{n}"
        if lang in langs:
            open(os.path.join(out, f"{name}.sh"), "w", encoding="utf-8").write(text)
        first = text.splitlines()[0] if text.strip() else ""
        print(f"{name}\t{lang}\t{first}")
    elif s == "```":
        i += 1
        while i < len(lines) and lines[i].strip() != "```":
            i += 1
    i += 1

#!/usr/bin/env python3
"""[ours] Cuts the guide's ```sh blocks into single commands, word for word, so check.sh can run each one and record
its own exit code. A line ending in a backslash continues; `<< EOF` runs until the line `EOF`.
Writes <dir>/b<block>c<n>.sh and prints one line per command: id, then the first line."""
import pathlib, re, sys

src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
blocks = re.findall(r"```sh\n(.*?)```", src.read_text(), re.S)
for b, block in enumerate(blocks, 1):
    lines, cmds, i = block.splitlines(), [], 0
    while i < len(lines):
        if not lines[i].strip():
            i += 1; continue
        cmd = [lines[i]]
        if "<< EOF" in lines[i]:
            i += 1
            while lines[i] != "EOF":
                cmd.append(lines[i]); i += 1
            cmd.append(lines[i])
        else:
            while cmd[-1].endswith("\\"):
                i += 1; cmd.append(lines[i])
        cmds.append("\n".join(cmd) + "\n"); i += 1
    for n, c in enumerate(cmds, 1):
        (out / f"b{b}c{n}.sh").write_text(c)
        print(f"b{b}c{n}\t{c.splitlines()[0]}")

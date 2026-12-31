"""List every file in an Electron app.asar: path, size, and its integrity hash when the header has one.
Reads only the header (no third-party tool). Format: 4 x uint32 little-endian, then the JSON header."""
import json, struct, sys
with open(sys.argv[1], 'rb') as f:
    head = f.read(16)
    _, _, _, jlen = struct.unpack('<4I', head)
    tree = json.loads(f.read(jlen))
def walk(node, prefix):
    for name, item in node.get('files', {}).items():
        p = f'{prefix}/{name}'
        if 'files' in item:
            walk(item, p)
        else:
            h = (item.get('integrity') or {}).get('hash', '-')
            print(f"{p}\t{item.get('size', '-')}\t{h}")
walk(tree, '')

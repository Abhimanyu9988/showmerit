"""Names inside app.asar with their build hashes taken out, so a file that is only renamed by a new build counts as
the same file. Reads the path column of asar_list.py's output; prints each name once, sorted."""
import re, sys
out = set()
for line in open(sys.argv[1]):
    p = line.split('\t')[0].strip()
    p = re.sub(r'chunk-[0-9a-z]{8}', 'chunk-#', p)                           # index.chunk-xxxxxxxx.js(.x64.jsc)
    p = re.sub(r'\.[0-9a-f]{16}(\.[A-Za-z0-9]+)$', r'.#\1', p)               # name.0123456789abcdef.woff2
    p = re.sub(r'([.-])[A-Za-z0-9_-]{8}(\.(?:js|mjs|css|json|map))$', r'\1#\2', p)  # vite: name-AbCd1234.js, name.AbCd1234.js
    out.add(p)
print('\n'.join(sorted(out)))

"""Run: python tests/test_faq.py. FAQ search data takes the question headings only, not the sections before them."""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import build

BODY = """<h2 id="a">Why it matters</h2>
<p>Text under a plain heading.</p>
<h2 id="b">Why is <code>X</code> red?</h2>
<p>Because of Y.</p>
<h2 id="c">The fix</h2>
<p>More text.</p>
<h2 id="d">How do I fix it?</h2>
<p>Do Z.</p>"""

got = build.faq(BODY)
assert [q["name"] for q in got["mainEntity"]] == ["Why is X red?", "How do I fix it?"], got
assert [q["acceptedAnswer"]["text"] for q in got["mainEntity"]] == ["Because of Y.", "Do Z."], got
assert build.faq('<h2>Only one?</h2>\n<p>Yes.</p>') is None
print("ok")

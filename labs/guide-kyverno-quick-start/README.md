# Official guide, followed word for word: Kyverno Quick Start Guides

Guide: https://kyverno.io/docs/introduction/quick-start/ (read 29 Dec 2026; source kyverno/website main 6bd4ae97,
`src/content/docs/docs/introduction/quick-start.md` blob afd5e71, last changed 7 Nov 2026 in #2259; copy in `guide-as-read/`).
What it does: installs the current Kyverno with Helm on a throwaway kind cluster, then the page's three guides in order
(Validate with a `ValidatingPolicy`, Mutate with a `MutatingPolicy`, Generate with a `GeneratingPolicy` and the page's
dummy Secret), then the page's uninstall. `blocks.py` cuts the page's 36 commands out of the source file, so they run
exactly as written. Everything marked `[ours]` in `check.sh` is not in the guide.

Run: `OUT=evidence/local bash check.sh` (needs Docker, kind, kubectl, Helm, Python 3; on CI, `lab-kind.yml` runs it twice).
No cloud account, no secrets.

## Result

Pending: the run's result goes here.

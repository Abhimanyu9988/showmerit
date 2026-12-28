# Official guide, followed word for word: cert-manager "kubectl apply" installation

Guide: https://cert-manager.io/docs/installation/kubectl/ (read 28 Dec 2026; source cert-manager/website master 360e100d, copies in `guide-as-read/`).
What it does: installs cert-manager v1.22.0 from the release manifest on a throwaway kind cluster, installs cmctl by the
cmctl page's Linux "Manual Installation" commands, runs `cmctl check api`, issues the page's self-signed test
certificate, cleans up, then runs the page's uninstall steps. Everything marked `[ours]` in `check.sh` is not in the guide.

Run: `OUT=evidence/local bash check.sh` (needs Docker, kind, kubectl, curl, openssl; on CI, `lab-kind.yml` runs it twice).
No cloud account, no secrets.

Result: see the run's two evidence artifacts (`steps.tsv`, `run.log`, `describe.txt`, `left.txt`).

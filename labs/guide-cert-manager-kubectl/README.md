# Official guide, followed word for word: cert-manager "kubectl apply" installation

Guide: https://cert-manager.io/docs/installation/kubectl/ (read 28 Dec 2026; source cert-manager/website master 360e100d, copies in `guide-as-read/`).
What it does: installs cert-manager v1.22.0 from the release manifest on a throwaway kind cluster, installs cmctl by the
cmctl page's Linux "Manual Installation" commands, runs `cmctl check api`, issues the page's self-signed test
certificate, cleans up, then runs the page's uninstall steps. Everything marked `[ours]` in `check.sh` is not in the guide.

Run: `OUT=evidence/local bash check.sh` (needs Docker, kind, kubectl, curl, openssl; on CI, `lab-kind.yml` runs it twice).
No cloud account, no secrets.

## Result, 28 Dec 2026: works, every step, 2 of 2

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/52235688695 (two runners; evidence in `evidence/run1`, `evidence/run2`).
cert-manager v1.22.0, cmctl v2.7.0; kind 0.30.0, Kubernetes 1.34.0, Ubuntu 26.04.1, 4 CPUs, Go 1.26.12 on the PATH.

- Install: exit 0, 47 created lines (6 CRDs). Pods are ContainerCreating right away; after the wait all three are 1/1 Running.
- cmctl by the Linux manual route installs (`go env` gave linux/amd64); `cmctl help` lists the same 13 commands as the page.
- `cmctl check api` right after install: "the cert-manager webhook deployment is not ready yet" (exit 1); `cmctl check api --wait=2m`: "The cert-manager API is ready" after 16 s and 10 s.
- Test certificate: Ready True, "Certificate is up to date and has not expired"; the secret holds a certificate for DNS:example.com valid 90 days.
- Uninstall: no resources left, the manifest delete removes 47 objects, both leases named on the page exist and are deleted; nothing from cert-manager is left.

Things to know (2 of 2, not breaks):
1. The page's example `kubectl describe certificate` output is older than v1.22.0: it shows `Common Name: example.com` (the test Certificate sets only `dnsNames`, so you see `Dns Names: example.com`) and one event `CertIssued "Certificate issued successfully"`; you see four events: Issuing, Generated, Requested, Issuing "The certificate has been successfully issued". The Ready condition matches the page.
2. The cmctl manual-install line uses `go env GOOS` and `go env GOARCH`, so it needs Go on the PATH (the runner has it). Without Go, put your OS and ARCH in by hand, as the page says (not tested here).

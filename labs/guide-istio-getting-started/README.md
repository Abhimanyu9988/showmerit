# Istio "Getting Started", followed word for word

Guide: https://istio.io/latest/docs/setup/getting-started/ (live page read 27 Dec 2026: `istio-1.32.2`, Gateway API `v1.7.0`).
Source: `guide-as-read/` holds the page source (`index.md`, blob 33879a2, the same on istio/istio.io master 4f82b276 and release-1.32 bb21194d), its generated `snips.sh`, the trace-generation tip it includes, and `data/args.yml` of release-1.32.

`check.sh` runs every command of the page in order on a throwaway kind cluster, then the uninstall section. Additions that are not in the guide are marked `[ours]`: the kind cluster, waits, the port-forward and dashboard in the background, curl in place of a browser, and two cross-checks after the guide's own steps.

Run: dispatch `lab-kind.yml` with `lab=guide-istio-getting-started` (two attempts on separate runners). Result and run link: see the team log.

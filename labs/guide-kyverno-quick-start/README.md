# Official guide, followed word for word: Kyverno Quick Start Guides

Guide: https://kyverno.io/docs/introduction/quick-start/ (read 29 Dec 2026; source kyverno/website main 6bd4ae97,
`src/content/docs/docs/introduction/quick-start.md` blob afd5e71, last changed 7 Nov 2026 in #2259; copy in `guide-as-read/`).
What it does: installs the current Kyverno with Helm on a throwaway kind cluster, then the page's three guides in order
(Validate with a `ValidatingPolicy`, Mutate with a `MutatingPolicy`, Generate with a `GeneratingPolicy` and the page's
dummy Secret), then the page's uninstall. `blocks.py` cuts the page's 35 commands out of the source file, so they run
exactly as written. Everything marked `[ours]` in `check.sh` is not in the guide.

Run: `OUT=evidence/local bash check.sh` (needs Docker, kind, kubectl, Helm, Python 3; on CI, `lab-kind.yml` runs it twice).
No cloud account, no secrets.

## Result, 29 Dec 2026: works, all 35 commands, 2 of 2 (with one thing to know about timing)

Runs: pass 1 https://github.com/Abhimanyu9988/showmerit/actions/runs/52460284905 (`evidence/pass1-run1`, `pass1-run2`),
pass 2 https://github.com/Abhimanyu9988/showmerit/actions/runs/52460865826 (`evidence/run1`, `run2`). Two runners each.
Kyverno v1.20.0 (chart kyverno-3.10.0); Helm 4.3.3; kind 0.30.0, Kubernetes 1.34.0 (the page's release supports 1.34 to 1.37), Ubuntu 26.04.1, 4 CPUs.

Pass 2, 2 of 2, every command as the page says:
- Helm: repo add, update, install exit 0 (20 kyverno.io CRDs, four controllers, all v1.20.0).
- Validate: the `ValidatingPolicy` is created; `kubectl create deployment nginx` is denied: "admission webhook "vpol.validate.kyverno.svc-fail" denied the request: Policy require-labels failed: label 'team' is required" (auto-generation for Deployments works); the labelled Pod is created and runs; clean-up exit 0.
- Mutate: `redis` gets `team=bravo`; `newredis` keeps `team=alpha`; clean-up exit 0.
- Generate: both waits say "condition met"; `regcred` appears in `quick-start-generated` with the same data as the source (same hash) and Kyverno's labels; all eight clean-up commands exit 0.
- Uninstall: exit 0; Helm keeps 5 kyverno.io CRDs, as the page says; the `kyverno` namespace is deleted.

Thing to know (2 of 2 in pass 1):
1. The page goes from `helm install` straight to creating the first policy, with no wait. Kyverno checks each new policy through its own webhook, and until that answers, the policy is refused: "failed calling webhook "validate-policy.kyverno.svc" ... connect: connection refused". In pass 1 our script waited for all four Kyverno deployments to be Available (18 s and 26 s after `helm install` returned) and created the policy 0 s later: refused, 2 of 2. The Deployment in the next step is then created, because no policy exists. In pass 2 we asked the API server with `--dry-run=server` every 2 s: accepted 0 s and 2 s after Available. So: wait for the Kyverno pods and give it a few seconds more (or re-run the `kubectl create` if you see "connection refused").

Also seen (not on the page): after `helm uninstall`, two webhook configurations that point at the deleted cleanup controller were still there in 3 of 4 attempts (`kyverno-cleanup-validating-webhook-cfg`, failurePolicy Fail, for CleanupPolicies; `kyverno-ttl-validating-webhook-cfg`, failurePolicy Ignore). New namespaces, Pods and objects with the `cleanup.kyverno.io/ttl` label were still accepted. The uninstall page describes removing leftover webhooks by hand; the quick start says to delete the lab cluster.

First dispatch (run 52459999673) stopped before any guide step: our own command count was wrong (36; the page has 35). Not a result.

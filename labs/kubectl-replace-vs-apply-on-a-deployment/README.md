# kubectl replace next to kubectl apply, on one Deployment

Runs the same change with `kubectl apply -f` and with `kubectl replace -f` and counts which pods survive, on Kubernetes 1.34.0 and 1.38.0. Every case gets its own namespace and a fresh Deployment with 3 pods. Belongs to the article [kubectl apply vs kubectl rollout restart](https://showmerit.com/abhimanyu/articles/kubectl-apply-vs-rollout-restart-what-really-replaces-your-pods/).

```bash
bash check.sh   # Docker, curl and jq; two throwaway kind clusters, writes evidence/local
```

## Result, 19 December 2026

[Run 50467851040](https://github.com/Abhimanyu9988/showmerit/actions/runs/50467851040), two separate runners, files in `evidence/run1` and `evidence/run2` (copied from the job logs). All 40 rows gave the same exit codes, pod counts and fields on both machines, and 1.34.0 and 1.38.0 gave the same too. The only text that differs between the machines is the object that `kubectl apply` quotes inside its conflict error (times and IDs).

| What I did to the Deployment with 3 pods | `kubectl apply -f` | `kubectl replace -f` |
|---|---|---|
| Same file again | 0 of 3 pods replaced | 0 of 3 |
| New image in the file | 3 of 3 | 3 of 3 |
| Same file, after another tool had patched the Deployment | 3 of 3, the tool's init container, volume, `_JAVA_OPTIONS` and annotation stay | 3 of 3, all of them gone |
| Same file, after `kubectl rollout restart` | 0 of 3 | 3 of 3, because `restartedAt` is dropped |
| File without `replicas`, after `kubectl scale --replicas=3` | 3 pods stay | 1 pod left |
| Changed `spec.selector` | error, `field is immutable` | same error; `replace --force` works |
| File saved with `kubectl get -o yaml`, object changed since | error, `the object has been modified` | same error |
| The Deployment doesn't exist | created | error, `NotFound` |

After `kubectl replace`, the `last-applied-configuration` annotation is gone. The next `kubectl apply` prints a warning, and an env var taken out of the file stays in the Deployment. After `kubectl replace --save-config` it is removed as usual.

With a readiness probe that passes after 8 seconds, `apply` and `replace` kept at least 3 pods ready during a new image. `replace --force` deletes the Deployment first: no pod was ready for 8.6 to 8.7 seconds, and `kubectl rollout undo` then says `no rollout history found`.

Not tested: an autoscaler (only `kubectl scale`), StatefulSets and other kinds, server-side apply, Argo CD's `Replace=true`.

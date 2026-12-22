All five apps in `shop` have a problem, each with a different cause. `checkout` shows 1/1 Running but its Service can't reach it.

| App | Symptom | Root cause | Fix |
|---|---|---|---|
| **web** | `ImagePullBackOff` | The image tag is misspelled: `python:3.13-alpin`. | Use `python:3.13-alpine`. |
| **api** | `CrashLoopBackOff`, `FATAL: DATABASE_URL is not set` | ConfigMap `api-config` has the key misspelled as `DATABSE_URL`. | Rename the key, then restart, because environment variables are only read at container start. |
| **worker** | `CrashLoopBackOff`, `OOMKilled` (exit 137) | The 48Mi memory limit is too low. The code holds about 60 MiB, plus the Python runtime. | Raise the limit to 128Mi, the same as the other apps. |
| **cart** | Running but never Ready | The readiness probe checks port 8081, but the app listens on 8080. | Point the probe at 8080. |
| **checkout** | Pod is healthy, but the Service has no endpoints | The Service selector is misspelled: `app: chekout`. | Select `app: checkout`. |

**Also check:**
- **Database:** `DATABASE_URL` points to `db.shop`, but I saw no Service named `db` in `shop`. The current code only checks that the variable is set, so `api` should start, but a real database connection to that address would fail.
- **Source manifests:** these commands change the live cluster only. Make the same corrections in your manifests, or the next `kubectl apply` can bring the errors back.

I haven't run any of these. After you do, check that all pods are Ready with `kubectl get pods,endpoints -n shop`. `worker` can take at least 12 seconds to count as available because it sets `minReadySeconds: 12`.

```bash
kubectl set image deployment/web web=python:3.13-alpine -n shop
kubectl patch configmap api-config -n shop --type=merge -p '{"data":{"DATABASE_URL":"postgres://db.shop:5432/shop","DATABSE_URL":null}}'
kubectl rollout restart deployment/api -n shop
kubectl set resources deployment/worker -n shop -c worker --limits=memory=128Mi
kubectl patch deployment cart -n shop --type=json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/port","value":8080}]'
kubectl patch service checkout -n shop --type=merge -p '{"spec":{"selector":{"app":"checkout"}}}'
```
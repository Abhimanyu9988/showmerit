I found five broken apps, each with its own cause. I changed nothing, so these fixes are untested.

| App | Symptom | Root cause | Fix |
|---|---|---|---|
| **web** | `ImagePullBackOff` | The image tag is misspelled: `python:3.13-alpin`. | Use `python:3.13-alpine`. |
| **api** | `CrashLoopBackOff`, log says `FATAL: DATABASE_URL is not set` | The key in ConfigMap `api-config` is misspelled `DATABSE_URL`. | Rename the key, then restart, because environment variables are only read at container start. |
| **worker** | `CrashLoopBackOff`, `OOMKilled` (exit 137) | The memory limit is 48Mi, but the app allocates about 60 MiB while loading the price list. | Raise the limit to 128Mi. |
| **cart** | Running but never Ready | The readiness probe checks port 8081, but the app listens on 8080. | Point the probe at 8080. |
| **checkout** | Pod is Ready, but the Service has no endpoints | The Service selector says `app: chekout` instead of `app: checkout`. | Correct the selector. |

**Also check:**
- **Database:** `DATABASE_URL` points to `db.shop:5432`, but I saw no `db` Service in `shop`. The api only checks that the variable is set, so it should start, but real database connections would fail if the app made them. I haven't included a fix, since I don't know where the database should be.
- **Source manifests:** make the same five corrections there, or the next `kubectl apply` could bring the errors back.

After running the commands, check the result with `kubectl get pods,endpoints -n shop`. The worker takes at least 12 seconds to count as available because of its `minReadySeconds`.

```bash
kubectl set image deployment/web web=python:3.13-alpine -n shop
kubectl patch configmap api-config -n shop --type merge -p '{"data":{"DATABASE_URL":"postgres://db.shop:5432/shop","DATABSE_URL":null}}'
kubectl rollout restart deployment/api -n shop
kubectl set resources deployment/worker -n shop -c worker --limits=memory=128Mi
kubectl patch deployment cart -n shop --type json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/port","value":8080}]'
kubectl patch service checkout -n shop --type merge -p '{"spec":{"selector":{"app":"checkout"}}}'
```
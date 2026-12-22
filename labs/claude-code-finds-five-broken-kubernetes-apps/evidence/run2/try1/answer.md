All five apps are broken, each for a different reason. `checkout` is the easy one to miss, because its pod shows `1/1 Running`.

| App | Symptom | Root cause | Fix |
|---|---|---|---|
| `api` | CrashLoopBackOff, logs `FATAL: DATABASE_URL is not set` | ConfigMap `api-config` misspells the key as `DATABSE_URL` | Rename the key, then restart, since env vars are only read at container start |
| `web` | ImagePullBackOff | Image tag typo: `python:3.13-alpin`, which is not found in the registry | Use `python:3.13-alpine` |
| `cart` | Running but never Ready | Readiness probe checks port 8081, but the app listens on 8080 | Point the probe at 8080 |
| `checkout` | Pod is healthy, but the Service has no endpoints | Service selector is `app: chekout`, while the pod label is `app: checkout` | Correct the selector |
| `worker` | CrashLoopBackOff, `OOMKilled` (exit 137) | The app allocates about 60 MiB on top of the Python runtime, and the limit is 48Mi | Raise the limit to 128Mi, matching the other apps |

The empty endpoints on `api`, `cart` and `web` come from their pods not being Ready, so they need no separate fix.

**Check after fixing:**
- **Database:** `DATABASE_URL` points to `db.shop:5432`, but I saw no `db` Service in `shop`. The current code only checks that the variable is set, so `api` should start, but confirm where the database is meant to be.
- **Source manifests:** the Deployments, Services and `api-config` were created with `kubectl apply`. Make the same corrections in your source files, or the next apply could bring the errors back.

I haven't run any of these commands. Afterwards, `kubectl get pods,endpointslices -n shop` should show every pod Ready and every Service with an endpoint. `worker` has `minReadySeconds: 12`, so its Deployment takes a little longer to show as available.

```bash
kubectl patch configmap api-config -n shop --type merge -p '{"data":{"DATABASE_URL":"postgres://db.shop:5432/shop","DATABSE_URL":null}}'
kubectl rollout restart deployment/api -n shop
kubectl set image deployment/web web=python:3.13-alpine -n shop
kubectl patch deployment cart -n shop -p '{"spec":{"template":{"spec":{"containers":[{"name":"cart","readinessProbe":{"httpGet":{"port":8080}}}]}}}}'
kubectl patch service checkout -n shop -p '{"spec":{"selector":{"app":"checkout"}}}'
kubectl set resources deployment/worker -n shop -c worker --limits=memory=128Mi
```
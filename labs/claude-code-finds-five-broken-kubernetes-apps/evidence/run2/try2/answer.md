I found five broken apps in `shop`, each with its own cause. I changed nothing, and the fixes below haven't been run.

| App | Symptom | Root cause | Fix |
|---|---|---|---|
| **web** | `ImagePullBackOff` | The image tag is misspelled: `python:3.13-alpin`, which the registry reports as not found. | Use `python:3.13-alpine`. |
| **api** | `CrashLoopBackOff`, logs `FATAL: DATABASE_URL is not set` | The ConfigMap `api-config` has the key misspelled as `DATABSE_URL`. | Rename the key, then restart the deployment. |
| **worker** | `CrashLoopBackOff`, `OOMKilled` (exit 137) | The memory limit is 48Mi, but the code allocates about 60MiB on top of the Python runtime. | Raise the limit to 128Mi, matching the other apps. |
| **cart** | Running but never Ready | The readiness probe checks port 8081, but the app listens on 8080. | Point the probe at 8080. |
| **checkout** | Pod is Ready, but the Service has no endpoints | The Service selector says `app: chekout` instead of `app: checkout`. | Correct the selector. |

**Check the database too:** `DATABASE_URL` points to `db.shop`, but I see no `db` Service in `shop`. The current code only checks that the variable is set, so `api` should start anyway. If it's meant to connect to a database, that still needs to be deployed or the URL corrected.

**Also:**
- Make the same corrections in your source manifests, or the next `kubectl apply` could bring these faults back.
- `worker` has `minReadySeconds: 12`, so wait a little before it shows as available.

```bash
kubectl set image deployment/web web=python:3.13-alpine -n shop
kubectl patch configmap api-config -n shop --type merge -p '{"data":{"DATABASE_URL":"postgres://db.shop:5432/shop","DATABSE_URL":null}}'
kubectl rollout restart deployment/api -n shop
kubectl set resources deployment/worker -n shop -c worker --limits=memory=128Mi
kubectl patch deployment cart -n shop -p '{"spec":{"template":{"spec":{"containers":[{"name":"cart","readinessProbe":{"httpGet":{"port":8080}}}]}}}}'
kubectl patch service checkout -n shop -p '{"spec":{"selector":{"app":"checkout"}}}'
```
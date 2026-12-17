# KEDA 2.21.0 to 2.21.2: which Secrets still work

KEDA 2.21.2 is a security release. With `KEDA_RESTRICT_SECRET_ACCESS=true` (Helm: `permissions.operator.restrict.secret`) a
`TriggerAuthentication` outside the KEDA namespace no longer reads Secrets. This lab shows what that does to running apps.

Two throwaway kind clusters, one after the other: KEDA's default install, then the restricted one. In each, three apps scale
on the same number from a small test server that asks for an API key. Only the place of the key differs:

- `app-own`: TriggerAuthentication and Secret in the app's namespace
- `app-shared`: TriggerAuthentication in the app's namespace, Secret only in the `keda` namespace
- `app-cluster`: ClusterTriggerAuthentication, Secret in the `keda` namespace

Steps: KEDA 2.21.0, Helm upgrade to 2.21.2, the metric goes from 30 to 60 (3 replicas to 6), and in the restricted cluster
`app-shared` then moves to the ClusterTriggerAuthentication.

```bash
bash check.sh
```

Needs Docker, kind, kubectl, helm and jq. About 20 minutes, free, no cloud account. Results land in `evidence/local/`.
`evidence/run1` and `evidence/run2` are from two GitHub runners, copied from the log of
[run 50061588130](https://github.com/Abhimanyu9988/showmerit/actions/runs/50061588130).

Not tested: the Splunk scaler, the MySQL and TLS fixes of 2.21.2, and an app that scales to zero.

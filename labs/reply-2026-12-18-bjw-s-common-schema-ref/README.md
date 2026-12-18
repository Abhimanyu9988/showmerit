# One bundled schema file for charts that use bjw-s `common`

For [bjw-s-labs/helm-charts issue 722](https://github.com/bjw-s-labs/helm-charts/issues/722): `app-template` and charts built on the `common` library
have a `values.schema.json` that is only a link. Helm 4.3.3 and 3.22.2 refuse it. The lab bundles everything behind the link into one file with
[helm-schema-refs.py](../helm-4-3-3-external-schema-ref-fixes/helm-schema-refs.py), puts that same file into `app-template` and into a small chart of our own,
and checks that both render as before and still refuse a wrong value.

`bash check.sh` renders only and installs nothing. $0.

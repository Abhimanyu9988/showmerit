# The schema inside the bjw-s `common` package fixes charts that only link to it

For [bjw-s-labs/helm-charts issue 722](https://github.com/bjw-s-labs/helm-charts/issues/722). Charts built on the `common` library that copied the one-line
`values.schema.json` from Git, which is only a link, are refused by Helm 4.3.3 and 3.22.2. The published `common` package already has the whole schema in one file,
so after `helm dependency build` it's on your disk:

```bash
tar -xzOf charts/common-5.4.0.tgz common/values.schema.json > values.schema.json
```

The lab does that in a small chart of our own and checks that it renders as before and still refuses a wrong value. Run it again when you move to a newer `common`.

`bash check.sh` renders only and installs nothing. $0.

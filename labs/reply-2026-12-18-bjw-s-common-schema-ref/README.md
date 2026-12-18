# The schema inside the `app-template` package, for charts that use bjw-s `common`

For [bjw-s-labs/helm-charts issue 722](https://github.com/bjw-s-labs/helm-charts/issues/722): charts built on the `common` library that copied the one-line
`values.schema.json` from Git (a link) are refused by Helm 4.3.3 and 3.22.2. The published `app-template` package already has the whole schema in one file. The lab
puts that file into a small chart of our own and checks that it renders as before and still refuses a wrong value.

`bash check.sh` renders only and installs nothing. $0.

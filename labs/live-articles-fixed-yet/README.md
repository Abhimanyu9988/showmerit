# Are the fixes out, and do our links still open?

A check of our own live articles on today's versions.

1. The charts named in our Helm 4.3.3 article: since which release do they render on Helm 4.3.3 and 3.22.2 without our script?
2. Which outside links in our live pages no longer open? One request per link; our own pages are never loaded.

Run it: `bash check.sh`. It renders charts and installs nothing.

## Results, 18 December 2026 (2 runs on 2 runners, the same in both)

GitHub Actions run [50406717568](https://github.com/Abhimanyu9988/showmerit/actions/runs/50406717568), newest Helm 4.3.3.

| Chart | Links to the outside in the schema | Helm 4.3.2 | Helm 4.3.3 and 3.22.2 |
| --- | --- | --- | --- |
| dagster and dagster-user-deployments 1.13.35 | 0 | renders | renders, and a wrong value is still refused |
| both, 1.13.31 to 1.13.34 | 40 and 18 | renders | refused |
| authelia 0.11.21 to 0.11.23 (newest) | 7 | renders | refused |
| immich 0.13.4 (newest) | 1 | renders | refused |

Dagster's fix is [pull request 34557](https://github.com/dagster-io/dagster/pull/34557). The charts were rendered, not installed.

Links: 182 outside links, 177 open. The other 5 answered 403, which many sites give to scripts, so this doesn't say whether
they open in a browser. None answered "not found". The evidence files are copied from the run's log.

# PgBouncer 1.26.2 and four Postgres operators

Installs the newest CloudNativePG, Zalando, Percona and Crunchy operator, each as its chart comes, asks each for one small
database with a pooler, and reads which PgBouncer runs and which settings the operator wrote for it. Versions, settings and
normal logins only. No exploit code.

    bash check.sh

Needs Docker, kind, kubectl, helm, skopeo and python3. No cloud account. About 7 minutes on a GitHub runner.

For your own cluster: `which-version.sh` lists every PgBouncer with the version the program itself reports. It only reads.

| Evidence | Run | What it adds |
|---|---|---|
| `evidence/2026-12-18` | 50294907060 | versions, settings, CloudNativePG on the fixed image |
| `evidence/2026-12-18-1508` | 50322995244 | the same, plus CloudNativePG's login rules and session pooling on Zalando |
| `evidence/2026-12-21` | 50801636969 | the same, and Percona now has `percona-pgbouncer:1.26.2-6`: the pooler runs 1.26.2 and the app login works |
| `evidence/2026-12-23` | 51400011781 | the same, and Percona's chart 3.1.2 now starts `percona-pgbouncer:1.26.2-6` by itself; CloudNativePG, Zalando and Crunchy unchanged |

Each run is two machines with identical `results.tsv`. A run in between, 50321458229, is not evidence: on one machine the test
login on Crunchy gave up after 70 seconds, before the new database was up. The script now waits up to 5 minutes and logs
every refused try.

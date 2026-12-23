---
title: 'PgBouncer 1.26.2: Three of Four Postgres Operators Still Start the Old Version'
description: 'Eight days after PgBouncer 1.26.2, Percona''s new chart starts it. CloudNativePG, Zalando and Crunchy still started an older one. Find your version and what to change.'
read_next: php-8-5-14-critical-fixes-default-docker-image
date: '2026-12-24'
author: Abhimanyu Bajaj
tags:
- postgres
- kubernetes
- security
- pgbouncer
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/pgbouncer-1-26-2-operators
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/pgbouncer-1-26-2-operators/evidence/2026-12-23
laptop_text: Installs four Postgres operators in a kind cluster, each with a small database and a pooler, and reads which PgBouncer runs and how it is set.
  Versions, settings and normal logins only, no exploit code. Free, no cloud account. Needs Docker, kind, kubectl, helm, skopeo and python3; takes about 7 minutes on a GitHub runner.
---

I installed the newest CloudNativePG, Zalando, Percona and Crunchy operators on 23 December and asked each for a database with a pooler. PgBouncer 1.26.2, a
[security release](https://www.postgresql.org/message-id/179734027603.1270.9249323014017432122%40wrigleys.postgresql.org) with [ten CVE fixes](https://corgea.com/research/pgbouncer-1-26-2-auth-bypass-cross-user-sql-cves-december-2026/), had been out for eight days. Percona's newest chart, 3.1.2, started 1.26.2. The other three started an older one, the same as on 18 and 21 December. CloudNativePG has a fixed image you can set today, and I tested it.

Unless you set an image yourself, the operator or its chart picks the PgBouncer for you, so a cluster that's up to date can still run the old one.

## Which one do you have?

Run it where `kubectl` points at your cluster. It asks every PgBouncer for its own version and only reads, but it needs rights to list pods in all namespaces and to exec into them:

```bash
git clone https://github.com/Abhimanyu9988/showmerit
bash showmerit/labs/pgbouncer-1-26-2-operators/which-version.sh
```

| Operator | PgBouncer it starts | Image with 1.26.2 |
| --- | --- | --- |
| CloudNativePG 1.31.0 | 1.26.1 | yes, `ghcr.io/cloudnative-pg/pgbouncer:1.26.2` |
| Percona 3.1.2 | 1.26.2 | already the default, `docker.io/percona/percona-pgbouncer:1.26.2-6` |
| Zalando 2.0.3 | 1.26.0 | not in the three newest tags |
| Crunchy 6.0.4 | 1.26.1 | I can't tell, its registry doesn't let me list the tags |

These were the versions on 23 December. Percona's fixed image showed up between 18 and 21 December, and its chart started it by itself by the 23rd, so run the check again before you change anything: the list moves.

## On CloudNativePG, change one line

This replaces the pooler's pods, so open connections drop. Pick a quiet moment.

```bash
kubectl -n <namespace> patch pooler <name> --type merge \
  -p '{"spec":{"pgbouncer":{"image":"ghcr.io/cloudnative-pg/pgbouncer:1.26.2"}}}'
```

The new pods said 1.26.2 and the app's login still worked. This [pins the image](https://cloudnative-pg.io/docs/1.30/connection_pooling) though. Once a CloudNativePG release starts 1.26.2 or newer by itself, remove the pin, `spec.pgbouncer.image` (I didn't run this one):

```bash
kubectl -n <namespace> patch pooler <name> --type json \
  -p '[{"op":"remove","path":"/spec/pgbouncer/image"}]'
```

A pinned `Pooler` keeps showing the pinned image, so to see when the default moves, run the check on a fresh test cluster. If the `Pooler` lives in Git, delete the line there instead, or the next sync puts the pin back.

## On Percona, use 3.1.2

Here the `pg-db` chart picks the image, and 3.1.2 starts `docker.io/percona/percona-pgbouncer:1.26.2-6` by itself. Still on 3.1.1? If you installed the database with that chart like I did, you can set the image yourself with the command below. **Add `--version 3.1.1` to it before you run it**: without it Helm moves you to the newest chart it knows, which after a `helm repo update` is 3.1.2. It replaces the pooler's pods too:

```bash
helm upgrade <release> percona/pg-db -n <namespace> --reuse-values \
  --set proxy.pgBouncer.image=docker.io/percona/percona-pgbouncer:1.26.2-6
```

On [21 December](https://github.com/Abhimanyu9988/showmerit/actions/runs/50801636969), on 3.1.1, the new pods said 1.26.2 and the app's login still worked. I didn't need `--version` then, because 3.1.1 was the newest. It pins the image, so when you move to 3.1.2 or newer, save your values with `helm get values <release> -n <namespace> -o yaml > values.yaml`, delete the `image` line under `proxy.pgBouncer` (and the `pgBouncer:` and `proxy:` lines too if that leaves them empty, because Helm reads an empty key as "remove this whole block"), and upgrade with `--reset-values -f values.yaml`. `--reuse-values` would keep the pin. I didn't test the move from 3.1.1 to 3.1.2 itself.

## No image yet? Look at these two first

This is for Zalando and Crunchy for now. It covers two of the ten, so you still need the new version when it comes.

**1. The pool mode.** [One of the ten](https://cve.threatint.com/CVE/CVE-2026-145683), scored 9.9 out of 10, is about transaction and statement pooling. In those modes, somebody with one valid login can run SQL as another user.
The record doesn't name session pooling.

| Operator | Pool mode if you change nothing |
| --- | --- |
| CloudNativePG | session |
| Zalando | **transaction** |
| Percona, Crunchy | nothing written, so PgBouncer's own default: [session](https://www.pgbouncer.org/config.html) |

Plenty of people switch to transaction on purpose, so check your own setting. It's `poolMode` in a CloudNativePG `Pooler`, and `pool_mode` under
[`proxy.pgBouncer.config.global`](https://access.crunchydata.com/documentation/postgres-operator/6.0/tutorials/basic-setup/connection-pooling) on Crunchy. There a single database or user can have its own, under `databases` or `users` next to `global`.

On Zalando you can go to session, but it costs you something. Every client then keeps its Postgres connection until it leaves, and in my small cluster the
`pgbouncer.ini` Zalando wrote had, in each pooler pod, `default_pool_size = 15` for each user and database, `reserve_pool_size = 7` more once clients have waited, and `max_db_connections = 30`, so 30 at most per database in that pod. Clients past those limits wait. This also replaces the pods, so try it on a quiet database first:

```bash
kubectl -n <namespace> patch postgresql <name> --type merge \
  -p '{"spec":{"connectionPooler":{"mode":"session"}}}'
```

The new pods had `pool_mode = session` and the login worked.

**2. Roles with no password, or an expired one.** [This bug](https://cve.threatint.com/CVE/CVE-2026-145678) lets somebody who knows such a role's name get past PgBouncer's own password check with the word `md5`. Whether Postgres then lets them in depends on its `pg_hba.conf`: in [Corgea's test](https://corgea.com/research/pgbouncer-1-26-2-auth-bypass-cross-user-sql-cves-december-2026/) only a `trust` line for the pooler's address did, so look for those too. The bug needs a
setting called `auth_query`, and all four operators use it. They bring their own query for it, and I didn't look at whether theirs can return NULL (not an empty string) as a password. You can find the roles, though:

```bash
psql -U postgres -f showmerit/labs/pgbouncer-1-26-2-images/roles.sql
```

It only reads, and needs a superuser on the database itself, not through the pooler. On Kubernetes that means the primary database pod, for example `kubectl -n <namespace> exec -i <primary-pod> -- psql -U postgres < showmerit/labs/pgbouncer-1-26-2-images/roles.sql`. I didn't run it in an operator's pod: the lab fed the same file to psql in a plain Postgres container with `docker exec -i`. **Leave the roles your operator made alone.** CloudNativePG's replicas, for example, log in
[with a certificate](https://cloudnative-pg.io/docs/1.29/certificates), so a role without a password can be normal there, and changing it can break replication. For your own roles: set a new password and date, or take the login away if nobody uses it.

## PgBouncer without an operator

- `edoburu/pgbouncer:latest` had 1.26.2. `pgbouncer/pgbouncer:latest` had 1.25.2, and that was its newest version tag too.
- The Apache Airflow chart 1.22.0 has PgBouncer off. If you turn it on you get 1.23.1 with transaction pooling.
- PostgreSQL's own apt repository has 1.26.2, and its changelog names all ten. The packages in Debian 12 and 13, Ubuntu 22.04, 24.04 and 26.04, and Alpine 3.22 to 3.25 were older, and none of their changelogs or fix lists named any of the ten.

An old version doesn't mean somebody can get in. Most of the ten need a setting you may not have, and I ran no exploits, so I can't tell you which clusters are open.
Distributions can also put a fix into an older version number later, so read your own package's changelog.

On 23 December I ran the operators on [two machines with the same result](https://github.com/Abhimanyu9988/showmerit/actions/runs/51400011781), and the
[images and packages](https://github.com/Abhimanyu9988/showmerit/actions/runs/51400007433) on two more. Claude helped with the lab and this text.

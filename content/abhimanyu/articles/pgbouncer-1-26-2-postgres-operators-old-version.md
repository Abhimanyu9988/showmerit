---
title: 'PgBouncer 1.26.2: Postgres Operators Still Start the Old Version'
description: 'Six days after PgBouncer 1.26.2, CloudNativePG, Zalando, Percona and Crunchy still started an older one. Two have a fixed image you can set today. Find your version.'
read_next: php-8-5-14-critical-fixes-default-docker-image
date: '2026-12-24'
author: Abhimanyu Bajaj
tags:
- postgres
- kubernetes
- security
- pgbouncer
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/pgbouncer-1-26-2-operators
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/pgbouncer-1-26-2-operators/evidence/2026-12-21
laptop_text: Installs four Postgres operators in a kind cluster, each with a small database and a pooler, and reads which PgBouncer runs and how it is set.
  Versions, settings and normal logins only, no exploit code. Free, no cloud account. Needs Docker, kind, kubectl, helm, skopeo and python3; takes about 7 minutes on a GitHub runner.
---

I installed the newest CloudNativePG, Zalando, Percona and Crunchy operators on 21 December and asked each for a database with a pooler. PgBouncer 1.26.2, with
[ten security fixes](https://www.postgresql.org/message-id/179734027603.1270.9249323014017432122%40wrigleys.postgresql.org), had been out for six days. All four started an older one, the same as when I first ran it on 18 December.

Unless you set an image yourself, that version comes with the operator. So a cluster that's up to date can still have the old PgBouncer in it.

## Which one do you have?

This asks every PgBouncer in the cluster for its own version. It only reads:

```bash
git clone https://github.com/Abhimanyu9988/showmerit
bash showmerit/labs/pgbouncer-1-26-2-operators/which-version.sh
```

| Operator | PgBouncer it starts | Image with 1.26.2 |
| --- | --- | --- |
| CloudNativePG 1.31.0 | 1.26.1 | yes, `ghcr.io/cloudnative-pg/pgbouncer:1.26.2` |
| Percona 3.1.1 | 1.26.1 | yes since my first run, `docker.io/percona/percona-pgbouncer:1.26.2-6` |
| Zalando 2.0.3 | 1.26.0 | not in the three newest tags |
| Crunchy 6.0.4 | 1.26.1 | I can't tell, its registry doesn't let me list the tags |

These were the versions on 21 December. Percona's image came between my two runs, so look again before you do anything else.

## On CloudNativePG or Percona, change one line

Both of these replace the pooler's pods, so open connections drop. Pick a quiet moment.

CloudNativePG:

```bash
kubectl -n <namespace> patch pooler <name> --type merge \
  -p '{"spec":{"pgbouncer":{"image":"ghcr.io/cloudnative-pg/pgbouncer:1.26.2"}}}'
```

Percona, if you installed the database with its `pg-db` chart like I did:

```bash
helm upgrade <release> percona/pg-db -n <namespace> --reuse-values \
  --set proxy.pgBouncer.image=docker.io/percona/percona-pgbouncer:1.26.2-6
```

On both, the new pods said 1.26.2 and the app's login still worked. This [pins the image](https://cloudnative-pg.io/docs/1.30/connection_pooling) though, so take the line out
again once your operator starts 1.26.2 or newer by itself.

## No image yet? Look at these two first

This is for Zalando and Crunchy for now. It covers two of the ten, so you still need the new version when it comes.

**1. The pool mode.** [One of the ten](https://cve.threatint.com/CVE/CVE-2026-145683), scored 9.9 out of 10, is about transaction and statement pooling. Somebody with one valid login can then run SQL as another user.
The record doesn't name session pooling.

| Operator | Pool mode if you change nothing |
| --- | --- |
| CloudNativePG | session |
| Zalando | **transaction** |
| Percona, Crunchy | nothing written, so PgBouncer's own default: [session](https://www.pgbouncer.org/config.html) |

Plenty of people switch to transaction on purpose, so check your own setting. It's `poolMode` in a CloudNativePG `Pooler`, and `pool_mode` under
[`proxy.pgBouncer.config`](https://access.crunchydata.com/documentation/postgres-operator/6.0/tutorials/basic-setup/connection-pooling) on Crunchy, where a single database or user can have its own.

On Zalando you can go to session, but it costs you something. Every client then keeps its Postgres connection until it leaves, and in my small cluster Zalando's
file allowed 30 connections per database in each pooler pod. With more clients than that, they wait. This also replaces the pods, so try it on a quiet database first:

```bash
kubectl -n <namespace> patch postgresql <name> --type merge \
  -p '{"spec":{"connectionPooler":{"mode":"session"}}}'
```

The new pods had `pool_mode = session` and the login worked.

**2. Roles with no password, or an expired one.** [This bug](https://cve.threatint.com/CVE/CVE-2026-145678) lets somebody who knows such a role's name log in with the word `md5`. It needs a
setting called `auth_query`, and all four operators use it. They bring their own query for it, and I didn't look at whether theirs can return an empty password. You can find the roles, though:

```bash
psql -U postgres -f showmerit/labs/pgbouncer-1-26-2-images/roles.sql
```

It only reads, and needs a superuser on the database itself, not through the pooler. **Leave the roles your operator made alone.** CloudNativePG's replicas, for example, log in
[with a certificate](https://cloudnative-pg.io/docs/1.29/certificates), so a role without a password can be normal there, and changing it can break replication. For your own roles: set a new password and date, or take the login away if nobody uses it.

## PgBouncer without an operator

- `edoburu/pgbouncer:latest` had 1.26.2. `pgbouncer/pgbouncer:latest` had 1.25.2, and that was its newest version tag too.
- The Apache Airflow chart 1.22.0 has PgBouncer off. If you turn it on you get 1.23.1 with transaction pooling.
- PostgreSQL's own apt repository has 1.26.2, and its changelog names all ten. The packages in Debian 12 and 13, Ubuntu 22.04 to 26.04 and Alpine 3.22 to 3.25 were older, and none of their changelogs or fix lists named any of the ten.

An old version doesn't mean somebody can get in. Most of the ten need a setting you may not have, and I ran no exploits, so I can't tell you which clusters are open.
Distributions can also put a fix into an older version number later, so read your own package's changelog.

I ran the operators on [two machines with the same result](https://github.com/Abhimanyu9988/showmerit/actions/runs/50801636969), and the
[images and packages](https://github.com/Abhimanyu9988/showmerit/actions/runs/50801633077) on two more.

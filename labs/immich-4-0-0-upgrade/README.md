# Immich 3.4.3 to 4.0.0: which upgrade steps work, and what to do when it stops

Tested 19 December 2026 on two free GitHub runners, 77 rows, the same on both: [run 50465273025](https://github.com/Abhimanyu9988/showmerit/actions/runs/50465273025). Docker on Linux amd64, Immich's own docker-compose.yml of 3.4.3 and 4.0.0, one user, one picture. "Picture same" means the downloaded original has the same SHA-256 as the upload. `evidence/` holds the result tables, copied from the job log.

| Case | Result |
|---|---|
| PostgreSQL 14, upgrade image, then 4.0.0 | works, picture same |
| The way back the upgrade image prints (old data folder, 3.4.3) | works. Everything added after the upgrade is lost |
| 4.0.0's compose file without the upgrade step | the database stops: `Found PostgreSQL 14 in /var/lib/postgresql/data, but no cluster in /var/lib/postgresql/data/19`. Nothing is changed; the 3.4.3 file starts again |
| 4.0.0 on the old PostgreSQL 14 image | works. PostgreSQL 19 later works too |
| 3.4.3 again on a database 4.0.0 has used | does not start: `corrupted migrations: previously executed migration 1795125596774-AddAssetVideoIsFragmented is missing` |
| Leftover `vectors` extension, upgrade image by tag (built 18 Dec, 21:47 UTC) | works |
| The same with the digest from release day, `@sha256:0ea64a51…` | stops: `could not access file "vectors"`. The 3.4.3 file still starts; after `DROP EXTENSION vectors` the upgrade works |
| The tag pulled on release day and still on the machine | stops the same way; `docker compose pull database`, then start again: works |
| Installed with `DB_USERNAME=immich` | works |
| Installed as `postgres`, `DB_USERNAME` changed to `immich` later | stops: `database user "immich" is not the install user`. With `POSTGRES_USER: postgres` on the database service for this one step: works, and 4.0.0 then runs as `immich` |
| One face value over 65,504 in `face_search` | 4.0.0 does not start: `out of range for type halfvec`. The row can be found on 3.4.3 beforehand; after deleting it, 4.0.0 starts |
| From PostgreSQL 18 (folder mounted at `/var/lib/postgresql`), by tag | works |
| The same with the release-day digest | a new empty database: Immich 4.0.0 starts without any pictures. The old data is still in `18/docker`. The newer image alone doesn't repair it; after moving the new empty `data` folder away, it does |
| `duplicate key value violates unique constraint "plugin_name_uq"` | in every upgrade to 4.0.0. Immich still runs; its built-in plugin stays at 2.0.1 |

The leftover extension, the later user change and the face value were put in by hand. Not tested: machine learning, large libraries, NAS systems, network or ZFS folders, arm64, PostgreSQL 15 to 17.

## Find a face value that is too big, before upgrading
```sql
SELECT "faceId" FROM face_search
WHERE EXISTS (SELECT 1 FROM unnest(embedding::real[]) x WHERE abs(x) > 65504);
```
Run it again: `OUT=evidence/local bash check.sh` (Docker, jq, python3, sudo; uses port 2283 and container names `immich_*`, so never on a machine with a real Immich).

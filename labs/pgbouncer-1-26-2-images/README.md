# Which PgBouncer is inside the images, charts and Linux packages people run?

Asks each image for its version, reads the Linux packages and their changelogs, and prints the settings a hand-started
container really runs with. Versions and settings only. No exploit code.

    bash check.sh

Needs Docker, skopeo, helm, curl, jq and python3. No cloud account. About 5 minutes on a GitHub runner.

`roles.sql` lists login roles whose password is missing or expired. Run it as a superuser.

Evidence: `evidence/2026-12-18`, run 50293564210, `evidence/2026-12-21`, run 50801633077 (same results), and `evidence/2026-12-23`,
run 51400007433 (only change: Percona's chart 3.1.2 has 1.26.2-6 in its values.yaml), each two machines
with identical `results.tsv`.

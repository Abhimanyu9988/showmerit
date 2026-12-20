# Docker Compose Quickstart, followed exactly

Guide: https://docs.docker.com/compose/gettingstarted/ (source file read 20 Dec 2026 from docker/docs `main` at 093ee5b6; copies in `guide-as-read/`).

`check.sh` takes every file and command out of the guide's own code blocks (`blocks.py`) and runs all 7 steps twice: with Compose from Docker's apt repository, and with the manual download from the install page. Anything marked `[ours]` is not in the guide. No cloud account, no secrets.

## Result (20 Dec 2026, Compose 5.8.1 from apt and 5.6.0 from the manual download, Docker 29.4.2, Ubuntu 26.04)

All 7 steps work, 4 of 4 (two runners, both ways of installing Compose).

Two things the page doesn't tell you, or tells you differently:

- **The edit from step 4 is gone in step 5.** After `docker compose down`, `docker compose up --watch` starts from the image built in step 2, so the page says "Hello from Docker!" again while `app.py` still has the new greeting (6 of 6). Watch copies changes into the running container, not into the image. Either of these brings the edit back (2 of 2 each): `docker compose up --build --watch`, or `initial_sync: true` on the `sync+restart` rule. Docker's Compose Watch page describes `initial_sync`.
- **"The Flask app fails to connect and crashes" is not what we saw.** With Redis starting 20 seconds late, the visit got an HTTP 500 page (`redis.exceptions.ConnectionError`), the `web` container kept running with no restart, and the next visit after Redis was up worked (2 of 2). In 10 normal starts with the step 2 file the first visit worked every time. The health check in step 3 is still useful: it did hold `web` back until Redis was healthy.

Small: the text Watch prints is now `Syncing service "web" after 1 changes were detected`. The manual install command on the install page filled in v5.6.0 that day, while apt gave 5.8.1.

In the first run our own stand-in for Ctrl+C on `docker compose logs -f` hung for 5 minutes; that was the lab, not the guide. With a real Ctrl+C it stops within 2 seconds and both containers keep running.

Runs: [first, whole guide](https://github.com/Abhimanyu9988/showmerit/actions/runs/50588372923), [second, the points above](https://github.com/Abhimanyu9988/showmerit/actions/runs/50590691230). `rerun.env` selects the second; delete it to run the whole guide. Logs are in `evidence/`.

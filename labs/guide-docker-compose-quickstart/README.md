# Docker Compose Quickstart, followed exactly

Guide: https://docs.docker.com/compose/gettingstarted/ (source file read 20 Dec 2026 from docker/docs `main` at 093ee5b6; copies in `guide-as-read/`).

`check.sh` takes every file and command out of the guide's own code blocks (`blocks.py`) and runs all 7 steps twice: with Compose from Docker's apt repository, and with the manual download from the install page. Anything marked `[ours]` is not in the guide. No cloud account, no secrets.

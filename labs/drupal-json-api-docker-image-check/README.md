# Drupal JSON:API fix (SA-CORE-2026-020): which official Docker images have it?

`bash check.sh` reads the Drupal version in the official image tags, installs a throwaway site from them, says whether the
JSON:API module is on, and compares ways of updating a container. Versions, settings and normal page calls only; nothing
here triggers the bug. Docker only, no account, $0.

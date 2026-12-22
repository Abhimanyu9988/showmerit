# Reply check: jadolg/helm-klum#7

The `klum` chart 1.17.2 (jadolg/helm-klum at e0f33ab) on Helm 4.3.2, 4.3.3, 3.22.1 and 3.22.2: as released, and with the
definitions copied in by `helm-schema-refs.py` (the script from labs/helm-4-3-3-external-schema-ref-fixes).
Each one gets its default values and one wrong value (`tolerations[0].key=5`). `bash check.sh` needs curl, git and
Python 3.12 or newer. Nothing is installed in a cluster.

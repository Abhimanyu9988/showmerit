# Reply check: intel/xpumanager#205

The `xpumd` 2.4.0 chart on Helm 4.3.2, 4.3.3, 3.22.1 and 3.22.2: as released, with the definitions copied in by
`helm-schema-refs.py` (the script from labs/helm-4-3-3-external-schema-ref-fixes), and with the external `$ref` lines removed.
Each one gets its default values and two wrong values. `bash check.sh` needs curl and Python 3.12 or newer. Nothing is installed in a cluster.

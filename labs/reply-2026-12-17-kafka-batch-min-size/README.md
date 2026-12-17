# Batch processor to `sending_queue.batch` on the Kafka exporter: `max_size` without `min_size`
Case from HexamindOrganisation/hexgate#591: Collector 0.167.0, Kafka exporter, queue sized in bytes, records keyed by `project_id`.
`bash check.sh` runs five configs against Redpanda in Docker and counts spans, size and key of every record.
Not the same as theirs: `project_id` comes from a request header here, from an auth extension there. Contrib release binary, not their own build.

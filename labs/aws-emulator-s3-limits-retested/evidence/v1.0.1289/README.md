# Recheck on AWS Emulator 1.0.1289, 17 Dec 2026

The same `check.sh` and `run.sh`, started by hand on two GitHub runners:
[run 49954761839](https://github.com/Abhimanyu9988/showmerit/actions/runs/49954761839). The files here are copied from that
run's job logs. The emulator's own log is not included: the job log prints only its first 20,000 bytes.

Compared with `../run1` and `../run2` (1.0.1172, 10 Dec), ignoring bucket suffixes, timings and memory: all 123 rows of
`results.tsv` have the same amounts and the same stored or refused outcome. The only difference is the form some refused PutObject
calls took (HTTP 413 or an SSL error): 27 of 30 came back as the SSL error and 3 as a 413, against 29 and 1 on 10 Dec.

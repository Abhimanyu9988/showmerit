# The immich chart 0.14.0 on Helm 4.3.3

Helm 4.3.3 and 3.22.2 refuse the immich chart 0.13.4, because its schema sits at a web address. Version 0.14.0 says it
brings the schema along. `check.sh` renders both versions on three Helm versions, also with no network and with a typo,
and prints which Immich version each chart starts. It installs nothing.

Runs: [lab-docker.yml](https://github.com/Abhimanyu9988/showmerit/actions/workflows/lab-docker.yml). Article:
[Helm 4.3.3 "external schema $ref"](https://showmerit.com/abhimanyu/articles/helm-4-3-3-external-schema-ref-fixes/).

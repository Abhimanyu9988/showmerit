# AWS Emulator (the RPM AWS publishes, latest release), AWS CLI v2, and emupersist, a third-party proxy that records
# state-changing requests and replays them at the next start. emupersist has no release binaries, so it is built from a
# pinned commit, in its own stage.
FROM amazonlinux:2023 AS emupersist
ARG EMUPERSIST_REV=255ef4ec4d12d16de6f119be662bc18aa7949663
RUN for i in 1 2 3; do dnf install -y -q gcc git && break; sleep 5; done \
 && curl -sSf --retry 3 https://sh.rustup.rs | sh -s -- -y -q --profile minimal \
 && . "$HOME/.cargo/env" \
 && cargo install --locked --git https://github.com/beansandroasters/emupersist --rev "$EMUPERSIST_REV" --root /out

FROM amazonlinux:2023
RUN for i in 1 2 3; do dnf install -y -q awscli-2 python3 procps-ng findutils diffutils && break; sleep 5; done \
 && for i in 1 2 3; do dnf install -y -q https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest/aws-emulator-x86_64.rpm && break; sleep 5; done \
 && dnf clean all
COPY --from=emupersist /out/bin/emupersist /usr/local/bin/emupersist
COPY env.sh seed.sh state.sh export.sh import.sh /lab/
WORKDIR /lab
CMD ["aws-emulator", "-t", "off"]

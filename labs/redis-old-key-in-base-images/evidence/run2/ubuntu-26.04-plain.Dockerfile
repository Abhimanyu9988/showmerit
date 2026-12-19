FROM ubuntu:26.04
USER root
RUN apt-get update && apt-get install -y jq && jq --version

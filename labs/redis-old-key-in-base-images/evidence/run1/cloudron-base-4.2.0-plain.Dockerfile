FROM cloudron/base:4.2.0
USER root
RUN apt-get update && apt-get install -y jq && jq --version

FROM cloudron/base:6.0.1
USER root
RUN apt-get update && apt-get install -y jq && jq --version

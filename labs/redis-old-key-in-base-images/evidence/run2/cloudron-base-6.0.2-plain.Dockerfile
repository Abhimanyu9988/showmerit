FROM cloudron/base:6.0.2
USER root
RUN apt-get update && apt-get install -y jq && jq --version

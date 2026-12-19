FROM cloudron/base:5.0.0
USER root
RUN apt-get update && apt-get install -y jq && jq --version

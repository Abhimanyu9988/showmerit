FROM lowcoderorg/lowcoder-ce:latest
USER root
RUN apt-get update && apt-get install -y jq && jq --version

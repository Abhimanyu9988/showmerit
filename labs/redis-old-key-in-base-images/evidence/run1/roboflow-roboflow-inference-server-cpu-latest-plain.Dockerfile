FROM roboflow/roboflow-inference-server-cpu:latest
USER root
RUN apt-get update && apt-get install -y jq && jq --version

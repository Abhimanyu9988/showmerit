FROM cloudron/base:6.0.1
USER root
RUN rm /etc/apt/sources.list.d/redis.list && apt-get update && apt-get install -y jq && jq --version

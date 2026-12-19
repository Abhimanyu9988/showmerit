FROM cloudron/base:5.0.0
USER root
ADD https://packages.redis.io/keys/deb /tmp/redis.asc
RUN gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg /tmp/redis.asc && chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg && apt-get update && apt-get install -y jq && jq --version && apt-cache policy redis-tools | grep -m1 Candidate

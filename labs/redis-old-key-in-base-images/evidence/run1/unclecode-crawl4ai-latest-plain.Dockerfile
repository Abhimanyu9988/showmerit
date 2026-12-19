FROM unclecode/crawl4ai:latest
USER root
RUN apt-get update && apt-get install -y jq && jq --version

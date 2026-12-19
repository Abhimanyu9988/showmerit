# Puts Node.js 26.15.1 over the version in a CircleCI image, the way a step in a job would. Checksum from nodejs.org.
set -euo pipefail
echo "before: $(node -v) at $(command -v node)"
cd /tmp
curl -fsSLO https://nodejs.org/dist/v26.15.1/node-v26.15.1-linux-x64.tar.xz
curl -fsSL https://nodejs.org/dist/v26.15.1/SHASUMS256.txt | grep ' node-v26.15.1-linux-x64.tar.xz$' | sha256sum -c -
sudo tar -xJf node-v26.15.1-linux-x64.tar.xz -C /usr/local --strip-components=1 --no-same-owner
hash -r
echo "after: $(node -v) at $(command -v node), npm $(npm -v)"

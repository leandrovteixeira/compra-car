#!/bin/sh
set -eu
test "${1:-}" = worker
# Only the Worker invokes the browser and Poppler subprocesses.
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends chromium poppler-utils ca-certificates fonts-liberation
mkdir -p /usr/local/share/bootsy
dpkg-query -W -f='${Package}\t${Version}\n' | sort > /usr/local/share/bootsy/apt-packages.tsv
rm -rf /var/lib/apt/lists/*

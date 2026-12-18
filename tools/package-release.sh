#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

compiler=${1:-target/velvalia}
output=${2:-release}
mkdir -p "$output"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp "$compiler" "$stage/velvalia"
chmod 0755 "$stage/velvalia"
cp LICENSE NOTICE "$stage/"
name=velvalia-x86_64-linux.tar.gz
tar -C "$stage" -czf "$output/$name" velvalia LICENSE NOTICE
for file in LICENSE NOTICE; do
    tar -xOzf "$output/$name" "$file" | cmp - "$file"
done
(cd "$output" && sha256sum "$name" > SHA256SUMS)

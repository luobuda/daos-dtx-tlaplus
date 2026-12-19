#!/bin/bash
set -eu
base=$(cd "$(dirname "$0")" && pwd)
jar=${TLA2TOOLS_JAR:-${DAOS_ROOT:-$base/../daos}/tla2tools.jar}
if [[ ! -f "$jar" ]]; then
  echo "Set TLA2TOOLS_JAR to the absolute path of tla2tools.jar." >&2
  exit 2
fi
jar=$(cd "$(dirname "$jar")" && pwd)/$(basename "$jar")
cd "$base"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
java -XX:+UseParallelGC -Xmx1g -cp "$jar" tlc2.TLC -workers 2 -fp 0 -metadir "$tmp" -noGenerateSpecTE "$@"

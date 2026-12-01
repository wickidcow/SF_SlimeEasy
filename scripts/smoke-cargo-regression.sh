#!/usr/bin/env bash
set -euo pipefail

PAPER_VERSION="${1:?Pass the Paper version to test}"
OUTPUT_NAME="${OUTPUT_NAME:?Set the canonical SlimeEasy JAR name}"
ROOT="$(pwd)"
SMOKE="$(mktemp -d "${RUNNER_TEMP:-/tmp}/slimeeasy-${PAPER_VERSION}.XXXXXX")"
mkdir -p "$SMOKE/plugins"
cp "build/libs/$OUTPUT_NAME" "$SMOKE/plugins/$OUTPUT_NAME"
cp build/regression/SlimeEasyCargoRegression.jar "$SMOKE/plugins/"
CORE_JAR="$ROOT/build/regression/Slimefun-Legacy4.1.61.jar"
CORE_SHA=329e22688557fbd0e0d51dba02fdc1e2e8d9f363774b29dafb0a502f41d6024f
if [[ ! -s "$CORE_JAR" ]]; then
  echo "Downloading pinned Slimefun Legacy 4.1.61"
  curl -fsSL --retry 5 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 180 -o "$CORE_JAR.tmp" \
    https://github.com/wickidcow/Slimefun-Legacy/releases/download/v4.1.61/Slimefun-Legacy4.1.61.jar
  printf '%s  %s\n' "$CORE_SHA" "$CORE_JAR.tmp" | sha256sum --check --strict
  mv "$CORE_JAR.tmp" "$CORE_JAR"
fi
printf '%s  %s\n' "$CORE_SHA" "$CORE_JAR" | sha256sum --check --strict
cp "$CORE_JAR" "$SMOKE/plugins/"
echo "Resolving stable Paper $PAPER_VERSION"
PAPER_BUILDS="$(curl -fsSL --retry 5 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 180 -H 'User-Agent: SF_SlimeEasy-CI/1.0.6 (github.com/wickidcow/SF_SlimeEasy)' \
  "https://fill.papermc.io/v3/projects/paper/versions/$PAPER_VERSION/builds")"
PAPER_URL="$(jq -r 'first(.[] | select(.channel == "STABLE")) | .downloads."server:default".url // empty' <<< "$PAPER_BUILDS")"
PAPER_SHA="$(jq -r 'first(.[] | select(.channel == "STABLE")) | .downloads."server:default".checksums.sha256 // empty' <<< "$PAPER_BUILDS")"
[[ "$PAPER_URL" == https://fill-data.papermc.io/* ]]
[[ "$PAPER_SHA" =~ ^[0-9a-f]{64}$ ]]
echo "Downloading stable Paper $PAPER_VERSION ($PAPER_SHA)"
curl -fsSL --retry 5 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 180 -H 'User-Agent: SF_SlimeEasy-CI/1.0.6 (github.com/wickidcow/SF_SlimeEasy)' "$PAPER_URL" -o "$SMOKE/paper.jar"
printf '%s  %s\n' "$PAPER_SHA" "$SMOKE/paper.jar" | sha256sum --check --strict
printf 'eula=true\n' > "$SMOKE/eula.txt"
cat > "$SMOKE/server.properties" <<'EOF'
online-mode=false
server-ip=127.0.0.1
server-port=0
view-distance=2
simulation-distance=2
spawn-protection=0
EOF
cd "$SMOKE"
EXIT_CODE=0
timeout --kill-after=15s 180s java -Xms512M -Xmx1024M -Dslimeeasy.cargoRegression=true \
  -jar paper.jar --nogui > server.log 2>&1 || EXIT_CODE=$?
if [[ "$EXIT_CODE" != 0 ]] \
  || ! grep -Fq 'Successfully running SlimeEasy!' server.log \
  || ! grep -Fq 'CARGO_WRAPPER_REGRESSION_PASS' server.log \
  || grep -Eq 'CARGO_WRAPPER_REGRESSION_FAIL|InvalidPluginException|NoClassDefFoundError|NoSuchMethodError|AbstractMethodError|Error occurred while enabling SlimeEasy' server.log; then
  cat server.log
  exit 1
fi
grep -E 'This server is running|Successfully running SlimeEasy|CARGO_WRAPPER_REGRESSION_PASS' server.log
echo "Paper $PAPER_VERSION Cargo regression passed with Slimefun Legacy 4.1.61."

#!/bin/bash
# End-to-end test : Vertigo application -> vertigo-analytics-server -> InfluxDB 2.x
#
# Requires Docker only (Linux, macOS or WSL shell). Builds the server image from the jar in target/ (run "mvn package" before),
# starts InfluxDB and the server, sends traces with a Vertigo application (e2e/client, run in a Maven container)
# in the formats served by the image, then checks the points stored in InfluxDB.
#
# Usage : e2e/run.sh
#   VERTIGO_VERSION=4.4.1   vertigo-core version of the client application
#   INFLUXDB_IMAGE=influxdb:2.7
#   KEEP=1                  keep the containers after the test (InfluxDB on http://localhost:18086, token in the output)
set -euo pipefail

cd "$(dirname "$0")/.."
REPO=$(pwd)
VERTIGO_VERSION=${VERTIGO_VERSION:-4.4.1}
INFLUXDB_IMAGE=${INFLUXDB_IMAGE:-influxdb:2.7}
NET=analytics-e2e
TOKEN=e2e-token-$(date +%s%N | sha256sum | head -c 24)
FAILED=0

JAR=$(ls -t target/vertigo-analytics-server-*-jar-with-dependencies.jar 2>/dev/null | head -1 || true) # most recent build
[ -n "$JAR" ] || { echo "No target/vertigo-analytics-server-*-jar-with-dependencies.jar : run mvn package first"; exit 2; }
# jar name expected by docker/Dockerfile and docker/bin/start.sh
IMAGE_JAR=$(grep -o 'vertigo-analytics-server-[^ ]*-jar-with-dependencies.jar' docker/Dockerfile | head -1)

CTX=$(mktemp -d)
cleanup() {
	rm -rf "$CTX"
	if [ "${KEEP:-0}" != 1 ]; then
		docker rm -f e2e-analytics e2e-influxdb >/dev/null 2>&1 || true
		docker network rm $NET >/dev/null 2>&1 || true
	else
		echo "Containers kept : InfluxDB http://localhost:18086 org vertigo token $TOKEN"
	fi
}
trap cleanup EXIT

echo "=== Build image from $JAR"
cp -r docker/. "$CTX/"
rm -f "$CTX"/bin/*.jar
cp "$JAR" "$CTX/bin/$IMAGE_JAR"
sed -i 's/\r$//' "$CTX"/bin/*.sh
docker build -q -t vertigo-analytics-server:e2e "$CTX" >/dev/null

docker rm -f e2e-analytics e2e-influxdb >/dev/null 2>&1 || true
docker network create $NET >/dev/null 2>&1 || true

echo "=== Start the server BEFORE InfluxDB : start.sh must wait for it"
docker run -d --name e2e-analytics --network $NET \
	-e INFLUXDB_URL=http://e2e-influxdb:8086 -e INFLUXDB_TOKEN="$TOKEN" -e INFLUXDB_ORG=vertigo \
	vertigo-analytics-server:e2e >/dev/null
sleep 3
docker run -d --name e2e-influxdb --network $NET -p 18086:8086 \
	-e DOCKER_INFLUXDB_INIT_MODE=setup -e DOCKER_INFLUXDB_INIT_USERNAME=vertigo -e DOCKER_INFLUXDB_INIT_PASSWORD=vertigo-e2e-password \
	-e DOCKER_INFLUXDB_INIT_ORG=vertigo -e DOCKER_INFLUXDB_INIT_BUCKET=init -e DOCKER_INFLUXDB_INIT_ADMIN_TOKEN="$TOKEN" \
	"$INFLUXDB_IMAGE" >/dev/null
for i in $(seq 1 90); do
	docker logs e2e-analytics 2>&1 | grep "localport=4563" >/dev/null && break
	[ "$(docker inspect -f '{{.State.Running}}' e2e-analytics)" = true ] || break
	sleep 1
done
docker logs e2e-analytics 2>&1 | grep -E "wait-for-it|localport" || true
docker logs e2e-analytics 2>&1 | grep "localport=4563" >/dev/null || { echo "FAIL server not started"; docker logs e2e-analytics 2>&1 | tail -30; exit 1; }

echo "=== Send traces with a Vertigo $VERTIGO_VERSION application"
docker run --rm --network $NET -v "$REPO/e2e/client":/client -v analytics-e2e-m2:/root/.m2 -w /client \
	-e ANALYTICS_HOST=e2e-analytics -e JETTY_NODE_NAME=e2e-node \
	maven:3.9-eclipse-temurin-17 sh -c "
		set -e
		mvn -q -B compile dependency:build-classpath -Dmdep.outputFile=/tmp/cp.txt -Dvertigo.version=$VERTIGO_VERSION
		CP=target/classes:\$(cat /tmp/cp.txt)
		run() { env ANALYTICS_PORT=\$1 ANALYTICS_JSON=\$2 ANALYTICS_COMPRESS=\$3 APP_ENV_NAME=\$4 java -cp \$CP e2e.AnalyticsE2eClient \$5 \$6 2>&1 | grep -E 'SENT|ERROR|Exception' ; }
		run 4563 true  true  JSON-GZ 20 test  # JSON + gzip : default of Vertigo applications
		run 4562 false false LEGACY  20 test  # Java serialized
		run 4563 true  true  S3      10 s3    # trace category with a digit (vertigo-datastore S3 file store)
	"
sleep 3

echo "=== Check InfluxDB"
count() { # bucket measurement
	docker exec e2e-influxdb influx query --org vertigo --token "$TOKEN" --raw \
		"from(bucket:\"$1\") |> range(start:-1h) |> filter(fn:(r)=>r._measurement==\"$2\" and r._field==\"duration\") |> group() |> count() |> keep(columns:[\"_value\"])" 2>/dev/null \
		| tr -d '\r' | awk -F, '/^,,[0-9]/ {print $NF}' || true # data rows : ",,<table>,<count>"
}
expect() { # bucket measurement expected
	local got; got=$(count "$1" "$2"); got=${got:-0}
	if [ "$got" = "$3" ]; then echo "OK   $1 / $2 : $got points"; else echo "FAIL $1 / $2 : $got points, expected $3"; FAILED=1; fi
}
expect analytics-e2e-json-gz test 20
expect analytics-e2e-json-gz sql 20
expect analytics-e2e-legacy test 20
expect analytics-e2e-legacy sql 20
expect analytics-e2e-s3 s3 10
expect analytics-e2e-s3 sql 10

if docker logs e2e-analytics 2>&1 | grep -E "error writing log|must match regex"; then
	echo "FAIL errors in the server logs"; FAILED=1
else
	echo "OK   no error in the server logs"
fi
# HTTP port 7000 (0x1B58) must not be open any more
if docker exec e2e-analytics sh -c 'grep -h " 0A " /proc/net/tcp /proc/net/tcp6' | grep ":1B58 " >/dev/null; then
	echo "FAIL port 7000 is listening"; FAILED=1
else
	echo "OK   port 7000 not listening"
fi

[ $FAILED = 0 ] && echo "=== E2E OK" || echo "=== E2E FAILED"
exit $FAILED

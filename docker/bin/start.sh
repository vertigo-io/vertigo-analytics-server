#!/bin/sh
INFLUXDB_URL=${INFLUXDB_URL:-http://localhost:8086} # same default as log4j2.xml
# wait-for-it.sh expects host:port : extract it from INFLUXDB_URL (http://host:port/...)
INFLUXDB_HOSTPORT=${INFLUXDB_URL#*://}
INFLUXDB_HOSTPORT=${INFLUXDB_HOSTPORT%%/*}
case "$INFLUXDB_HOSTPORT" in
	*:*) ;;
	*) case "$INFLUXDB_URL" in
		https://*) INFLUXDB_HOSTPORT="$INFLUXDB_HOSTPORT:443" ;;
		*) INFLUXDB_HOSTPORT="$INFLUXDB_HOSTPORT:80" ;;
	esac ;;
esac
# --strict : don't start without InfluxDB (the appenders would not be created), let the restart policy retry
/usr/app/bin/wait-for-it.sh "$INFLUXDB_HOSTPORT" --timeout=60 --strict -- java -cp /usr/app/bin/vertigo-analytics-server-0.14.0-jar-with-dependencies.jar -Djava.awt.headless=true io.vertigo.analytics.server.AnalyticsServerStarter log4j2 4562 /usr/app/conf/log4j2.xml log4j2json-gz 4563 /usr/app/conf/log4j2.xml

# Changelog

## 0.14.1 (December 2026)

Image `vertigoio/vertigo-analytics-server:0.14.1`, Git tag `v0.14.1`. Upgrade notes: `README.md`, [Version](README.md#version).

- The HTTP port 7000 (`POST /process/_send`, no authentication) is removed: no known client, and the events it received were only written to the console by the Docker image, never stored.
- `start.sh` waits up to 60 s for InfluxDB, then stops the container if it is unreachable, so that the restart policy tries again (0.14.0 waited 15 s for nothing and started without InfluxDB).
- Trace categories may contain digits (`[a-z][a-z0-9]*`, as vertigo-core since 4.2.0, ex. `s3`): 0.14.0 rejected the whole batch.
- No more `Unable to locate appender "RollingFile"` errors at startup, log4j status `WARN`.
- The server refuses a number of arguments that is not a multiple of three.
- `e2e/run.sh`: end-to-end test (Docker only), from a Vertigo application to InfluxDB.
- The trace points no longer have a `name` field: the name stays a tag.
- Null values are not sent to InfluxDB: null tags and metadata of a trace are skipped, other null strings are sent empty.
- `start.sh` also starts the web UI `localUi` when `ANALYTICS_LOCAL_UI_ENABLED=true`, on the port `ANALYTICS_LOCAL_UI_PORT` (default 8443), with the settings of `README.md` §7.1. Disabled by default; the port is not declared by the image: publish it on purpose, never publicly.
- Security updates of the libraries:
  - vertigo 4.1.0 → 4.4.1, which brings log4j 2.26.1, influxdb-client 7.5.0, gson 2.14.0, Javalin 6.7.0;
  - jackson 2.16.1 → 2.21.7: it parses the JSON received by the `log4j2json` listeners (port 4563);
  - Jetty 11.0.20 → 11.0.26, Freemarker 2.3.32 → 2.3.35, org.json 20231013 → 20260719: used only by `localUi`.
- Known vulnerabilities left: Jetty 11 (5, fixed only in Jetty 12, which Javalin 6 does not support), used only by `localUi`; OpenTelemetry 1.34.1 (2 moderate, in the parsing of W3C headers that the server never receives), used only by the Tempo appender, disabled by default: its Jaeger exporter has no later version, moving to OTLP is a code change.

## 0.14.0 (March 2024)

Image `vertigoio/vertigo-analytics-server:0.14.0`, Git tag `v1.14.0` (typo in the tag name). Its installation guide is the `README.md` of the `main` branch before the 0.14.1 release (commit `da32646`).

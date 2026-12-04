# Changelog

## 0.14.1 (not published)

- The HTTP port 7000 (`POST /process/_send`, no authentication) is removed: no known client, and the events it received were only written to the console by the Docker image, never stored.
- `start.sh` waits up to 60 s for InfluxDB, then stops the container if it is unreachable, so that the restart policy tries again (0.14.0 waited 15 s for nothing and started without InfluxDB).
- Trace categories may contain digits (`[a-z][a-z0-9]*`, as vertigo-core since 4.2.0, ex. `s3`): 0.14.0 rejected the whole batch.
- No more `Unable to locate appender "RollingFile"` errors at startup, log4j status `WARN`.
- The server refuses a number of arguments that is not a multiple of three.
- `e2e/run.sh`: end-to-end test (Docker only), from a Vertigo application to InfluxDB.
- The InfluxDB points carry a `dataSlot` tag, taking the values 1 to 19 in turn, to downsample data with InfluxDB tasks. It multiplies the number of series by 19.
- The trace points no longer have a `name` field: the name stays a tag.
- Null values are not sent to InfluxDB: null tags and metadata of a trace are skipped, other null strings are sent empty.

## 0.14.0 (March 2024)

Latest published version: image `vertigoio/vertigo-analytics-server:0.14.0`, documented in `README.md`.

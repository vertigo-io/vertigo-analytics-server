# Changelog

## 0.14.1 (not published)

- The InfluxDB points carry a `dataSlot` tag, taking the values 1 to 19 in turn, to downsample data with InfluxDB tasks. It multiplies the number of series by 19.
- The trace points no longer have a `name` field: the name stays a tag.
- Null values are not sent to InfluxDB: null tags and metadata of a trace are skipped, other null strings are sent empty.

## 0.14.0 (March 2024)

Latest published version: image `vertigoio/vertigo-analytics-server:0.14.0`, documented in `README.md`.

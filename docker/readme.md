# vertigo-analytics-server Docker image

Content of the image : see `../README.md` (§2). The jar name contains the version, on purpose : the image cannot embed another version by mistake.

## Build

```sh
# from the repository root
mvn package
cp target/vertigo-analytics-server-<version>-jar-with-dependencies.jar docker/bin/
# replace the jar name (old version) in docker/Dockerfile and docker/bin/start.sh, remove the old jar from docker/bin/
e2e/run.sh   # end-to-end test of the image (Docker only)
cd docker
docker build -t <registry>/vertigo-analytics-server:<version> .
```

## Publish

```sh
docker login <registry>
docker image push <registry>/vertigo-analytics-server:<version>
```

Never push `latest` without moving it on purpose : on Docker Hub (`vertigoio/vertigo-analytics-server`) it still points to 0.9.2.

## Local development stack

`devDependencies/` starts InfluxDB, Tempo and Grafana (with the Vertigo dashboard) for development : see the header of `devDependencies/docker-compose.yml`.

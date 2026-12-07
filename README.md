# vertigo-analytics-server

Server that receives the analytics sent by applications built with [Vertigo](https://github.com/vertigo-io) (a Java framework) and stores them in InfluxDB 2.x, to display them in Grafana.

```
Vertigo application                       vertigo-analytics-server              InfluxDB 2.x               Grafana
SocketLoggerAnalyticsConnectorPlugin -->  TCP 4563 (JSON, gzip)          -->    org "vertigo"         <--  Flux datasource
(traces, metrics, health checks)          TCP 4562 (Java serialized)            one bucket per app         + Vertigo dashboard
```

Vocabulary used below:

- **trace** (or process): a timed operation of the application (web request, SQL query, job...) with its child operations. Its **category** (`page`, `sql`, `ws`...) becomes the InfluxDB measurement.
- **metric**, **health check**: values and statuses computed periodically by the application.
- **node**: one running instance of an application. **`appName`**: the application name declared in its Vertigo configuration (`node.appName`).

The server holds no data: everything is in InfluxDB. Several applications, and several nodes of each application, send to the same server.

Contents: [Version](#version) · [1. Prerequisites](#1-prerequisites) · [2. Image](#2-image) · [3. Ports](#3-ports-and-client-settings) · [4. Environment](#4-environment-variables) · [5. Installation](#5-installation) · [6. Routing](#6-routing-configuration-log4j2xml) · [7. Listeners](#7-listeners) · [8. Application side](#8-application-side) · [9. Checks](#9-checks) · [10. Data](#10-data-in-influxdb) · [11. Operations](#11-operations) · [12. Troubleshooting](#12-troubleshooting) · [13. Build](#13-build-and-publish) · [14. Repository](#14-repository-content)

## Version

This guide describes **0.14.1**, the latest published version: image `vertigoio/vertigo-analytics-server:0.14.1`, jar `docker/bin/vertigo-analytics-server-0.14.1-jar-with-dependencies.jar`, Git tag `v0.14.1`. The changes of each version are listed in `CHANGELOG.md`.

- **Always pin the version.** The `latest` tag of the image is moved by hand at each release: an installation using it may change version when restarted.
- Git tags `v1.13.1` and `v1.14.0` are versions 0.13.1 and 0.14.0 (typo in the tag names).

Upgrade from 0.14.0 (details in `CHANGELOG.md`):

- The trace points no longer have a `name` **field**; `name` stays a **tag**. A query filtering on `_field == "name"` must use the tag instead.
- The HTTP port 7000 is removed: remove it from your firewall rules or network policies, if any.
- In the image, `start.sh` now waits for InfluxDB up to 60 s, then **stops** the container if it is still unreachable: use a restart policy (`restart: unless-stopped`, Kubernetes does it).
- The server refuses a number of arguments that is not a multiple of three.
- Nothing to migrate in InfluxDB: rolling back is changing the image tag back.

Known issues of 0.14.1:

- A scan of the image still reports vulnerabilities in two libraries, unused by default: Jetty 11, used only by the web UI `localUi` (§7.1), fixed only in Jetty 12; OpenTelemetry 1.34.1, used only by the Tempo appender (§6), in the parsing of headers the server never receives.

## 1. Prerequisites

- **InfluxDB 2.x** reachable over HTTP from the server (tested with 2.7). The Compose and Kubernetes files of §5 install it.
- An InfluxDB **organization**, `vertigo` by default, existing **before** the server starts.
- An InfluxDB **token** for the server. The admin token works. A dedicated token is better; these rights are enough (tested), including the creation of the buckets:
  ```sh
  influx auth create --org vertigo --read-orgs --read-buckets --write-buckets --description vertigo-analytics-server
  ```
- To run the server: Docker (amd64), Kubernetes, or Java 17+ (§5.3).

## 2. Image

`vertigoio/vertigo-analytics-server:0.14.1`, on Docker Hub, built from `docker/Dockerfile`:

- based on `eclipse-temurin:17-jre`, **amd64 only**;
- runs as **root** by default; it also runs as any other user (tested with uid 1000 and a read-only root filesystem, see `install/kubernetes/`);
- no `HEALTHCHECK`: check the TCP port 4563.

| Path in the image | Content |
|---|---|
| `/usr/app/bin/vertigo-analytics-server-0.14.1-jar-with-dependencies.jar` | the server; it also contains the web UI `localUi`, not started by default (§7.1) |
| `/usr/app/bin/start.sh` | entrypoint: waits for InfluxDB (up to 60 s, otherwise stops), then starts the listeners 4562 and 4563, and `localUi` if enabled (§7.1) |
| `/usr/app/conf/log4j2.xml` | routing of the received events to InfluxDB (§6) |

## 3. Ports and client settings

| Port | Listener | Format | Publish it? |
|---|---|---|---|
| **4563** | `log4j2json-gz` | JSON, gzip. **Default of Vertigo applications** (since Vertigo 4.1.0) | yes |
| 4562 | `log4j2` | serialized Java objects (filtered by a class allow-list), not compressed | only for applications configured with `jsonLayout: false` |
| 8443 (`ANALYTICS_LOCAL_UI_PORT`) | `localUi`, only when enabled (§7.1) | HTTPS web UI, no authentication | **never**: `127.0.0.1` or an administration network only |

On the application side, the port must match the format settings of the connector, which refuses inconsistent combinations at startup:

| `jsonLayout` | `compressOutputStream` | Port |
|---|---|---|
| `true` (default) | `true` (default) | **4563** (default), or 30563 |
| `false` | `false` | 4562, or 30562 |
| other combinations | | not served by the image (§7) |

The connector also accepts the ports + 26000 (30562, 30563), to reach the server through a Kubernetes `NodePort`.

The server closes a connection that stays silent for 5 minutes; the connector reconnects by itself.

## 4. Environment variables

| Variable | Default | Usage |
|---|---|---|
| `INFLUXDB_URL` | `http://localhost:8086` (meaningless in a container: **set it**) | InfluxDB URL. `https://` works if the certificate is trusted by the JVM |
| `INFLUXDB_TOKEN` | *(required)* | InfluxDB token (§1) |
| `INFLUXDB_ORG` | `vertigo` | InfluxDB organization |
| `JAVA_TOOL_OPTIONS` | *(none)* | JVM options, ex. `-XX:MaxRAMPercentage=75` or `-Xmx512m` |
| `TEMPO_URL` | `http://localhost:14250` | only if the Tempo appender is enabled (§6) |
| `KEYSTORE_URL`, `KEYSTORE_PASSWORD`, `TRUSTSTORE_URL`, `TRUSTSTORE_PASSWORD` | `KEYSTORE_URL`: `/opt/analytics/ssl/keystore.p12`; others: none | only for the `log4j2jsonSsl` listener (§7) |
| `ANALYTICS_LOCAL_UI_ENABLED`, `ANALYTICS_LOCAL_UI_PORT` | `false`, `8443` | `true`: `start.sh` also starts the web UI `localUi` (§7.1) |
| `APP_NAME`, `SSL_KEY_ALIAS`, and `KEYSTORE_URL`, `KEYSTORE_PASSWORD` | *(required by `localUi`)* | only for the web UI `localUi` (§7.1); there `KEYSTORE_URL` is a URL (`file:///...`) |

The token is read at startup: restart the server after changing it.

## 5. Installation

### 5.1 Docker Compose

`docker-compose.sample.yml` starts InfluxDB, the server and Grafana with the Vertigo dashboard. Tested with the 0.14.1 image.

1. Copy the repository (or `docker-compose.sample.yml` and `docker/devDependencies/grafana/`) on the host.
2. Create a `.env` file next to it, never committed, each value generated with `openssl rand -hex 32`:
   ```
   INFLUXDB_PASSWORD=...
   INFLUXDB_TOKEN=...
   GRAFANA_ADMIN_PASSWORD=...
   ```
3. Start: `docker compose -f docker-compose.sample.yml up -d`.

What it does:

- InfluxDB creates the organization `vertigo` and the admin token at its first start. Its port 8086 is published on `127.0.0.1` only.
- The server starts only when InfluxDB is ready (`healthcheck` + `depends_on: condition: service_healthy`), and only port 4563 is published.
- Grafana (`http://<host>:3000`, user `admin`) gets the InfluxDB datasource and the dashboard.
- The server and Grafana use the admin token. To give the server a dedicated token: create it (§1) with `docker compose -f docker-compose.sample.yml exec influxdb influx auth create --org vertigo --token "<admin token>" ...`, then set it as `INFLUXDB_TOKEN` of the `analytics` service only.

### 5.2 Kubernetes

`install/kubernetes/vertigo-analytics.yaml` deploys InfluxDB (StatefulSet, 5 Gi volume) and the server, with `NetworkPolicy` objects. Tested on k3s 1.31 with the 0.14.1 image.

```sh
kubectl create secret generic vertigo-analytics-influxdb \
  --from-literal=admin-password="$(openssl rand -hex 32)" \
  --from-literal=admin-token="$(openssl rand -hex 32)"
kubectl apply -f install/kubernetes/vertigo-analytics.yaml
kubectl rollout status deployment/vertigo-analytics-server
```

- An init container waits for InfluxDB before the server starts.
- The server runs as uid 1000 with a read-only root filesystem, with TCP probes on 4563 and a 512 Mi memory limit.
- The `Service` is `ClusterIP` (port 4563). For applications outside the cluster, use a `NodePort` 30563 (accepted by the connector, §3).
- The `NetworkPolicy` objects let only the ports 4562 and 4563 reach the server, and only the pods labelled `vertigo-analytics/influxdb-client: "true"` reach InfluxDB: add this label to your Grafana pod. They need a network plugin that enforces them (k3s, Calico, Cilium...).
- To give the server a dedicated token (§1), store it in another secret key and change the `secretKeyRef` of `INFLUXDB_TOKEN`.
- The TCP probes log a `Socket accepted` line every 10 s in the server logs.

### 5.3 Without container (systemd)

Requires Java 17+ and `curl`. The unit file waits for InfluxDB (`/health`, up to 60 s) before starting the server.

InfluxDB must be installed first ([InfluxDB documentation](https://docs.influxdata.com/influxdb/v2/install/)), then initialized:

```sh
influx setup --org vertigo --bucket init --username admin --password '<password>' --force
influx auth create --org vertigo --read-orgs --read-buckets --write-buckets --description vertigo-analytics-server
```

Then, as root, from a copy of this repository:

```sh
useradd --system --no-create-home --user-group analytics
mkdir -p /opt/vertigo-analytics/bin /opt/vertigo-analytics/conf /etc/vertigo-analytics
# the jar keeps its version in its name ; the link is what the unit file starts
cp docker/bin/vertigo-analytics-server-0.14.1-jar-with-dependencies.jar /opt/vertigo-analytics/bin/
ln -sfn vertigo-analytics-server-0.14.1-jar-with-dependencies.jar /opt/vertigo-analytics/bin/vertigo-analytics-server.jar
cp docker/conf/log4j2.xml /opt/vertigo-analytics/conf/
cp install/etc/vertigo-analytics/analytics.env.sample /etc/vertigo-analytics/analytics.env
chmod 600 /etc/vertigo-analytics/analytics.env   # holds the token : set INFLUXDB_URL, INFLUXDB_TOKEN, INFLUXDB_ORG
cp install/etc/systemd/system/vertigo-analytics.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now vertigo-analytics
journalctl -u vertigo-analytics -f
```

The unit file calls `/usr/bin/java` and `/usr/bin/curl`: adapt the paths if needed. Open port 4563 in the firewall to the application hosts only.

## 6. Routing configuration (`log4j2.xml`)

The server is built on log4j2: each received message is a log event, routed by the server's `log4j2.xml` (`docker/conf/log4j2.xml` in the image):

| Logger (sent by the connector) | Appender | Writes |
|---|---|---|
| `vertigo-analytics-process` | `InfluxdbProcess` | traces |
| `vertigo-analytics-metric` | `InfluxdbMetric` | metrics |
| `vertigo-analytics-health` | `InfluxdbHealth` | health checks |

- To change it, mount your own file over `/usr/app/conf/log4j2.xml` (a Compose volume, a Kubernetes `ConfigMap`). Use the same file for all the listeners.
- The `TempoProcess` appender (commented out) also sends the traces to [Grafana Tempo](https://grafana.com/oss/tempo/) (`TEMPO_URL`, jaeger gRPC). `docker/devDependencies/` contains a Tempo for development.
- The server logs (listeners, errors) go to the standard output: `docker logs`, `kubectl logs` or `journalctl`. No file is written.

## 7. Listeners

The server takes its arguments by groups of three: `<type> <port> <log4j2 config file>`. `start.sh` starts `log4j2 4562` and `log4j2json-gz 4563`, then `localUi` if enabled (§7.1).

| Type | Format |
|---|---|
| `log4j2` | serialized Java |
| `log4j2-gz` | serialized Java, gzip |
| `log4j2json` | JSON |
| `log4j2json-gz` | JSON, gzip |
| `log4j2jsonSsl` | JSON, gzip, TLS 1.2 (keystore `KEYSTORE_URL`, PKCS12). Encrypts but does not authenticate the clients, and the Vertigo connector has no TLS option: for other log4j2 clients only |
| `log4net` | log4net events from .NET applications, with `log4net_log4j2.xml` (not in the image: mount it) |
| `localUi` | HTTPS web UI of vertigo-dashboard on the given port, **no authentication** (§7.1) |

- An unknown type is silently ignored, and the server then runs without this listener.
- `log4net` and `localUi` block the start: put them in the last group.
- The number of arguments must be a multiple of three, otherwise the server refuses to start.
- To start other listeners in the image, override its entrypoint. Ex. with Compose, JSON only (this skips the wait of `start.sh`, keep the `depends_on` on InfluxDB):
  ```yaml
      entrypoint: ["java", "-Djava.awt.headless=true", "-cp", "/usr/app/bin/vertigo-analytics-server-0.14.1-jar-with-dependencies.jar",
                   "io.vertigo.analytics.server.AnalyticsServerStarter", "log4j2json-gz", "4563", "/usr/app/conf/log4j2.xml"]
  ```

### 7.1 Web UI (`localUi`)

`localUi` serves the pages of the vertigo-dashboard module, at `https://<host>:<port>/dashboard/`: a view of **one** application, read from its bucket, without Grafana. Health checks and metrics (`vertigo-commons`), tasks (`vertigo-dynamo`), web services (`vertigo-vega`) and pages (`vertigo-ui`).

It is in the jar of the image, disabled by default. It is meant for a punctual look, on an administration network:

- **No authentication**: the pages and their data API (`/api/dashboard/data/...`) answer anyone who reaches the port. The API builds its InfluxDB queries from the request parameters: assume that a user can read every bucket the token can read.
- It runs on Jetty 11, past its end of community support, and Freemarker: only this listener uses them, so their known vulnerabilities matter only while it runs.
- So: bind its port to `127.0.0.1` (or an administration network), never publish it, stop it after use, and give it its own **read-only** token: `influx auth create --org vertigo --read-orgs --read-buckets` (`read-orgs` is required: without it the UI does not start).

Settings, environment variables, all required:

| Variable | Usage |
|---|---|
| `APP_NAME` | the bucket to display: `<appName>[-<env>]` (§8) |
| `KEYSTORE_URL` | PKCS12 keystore, as a URL: `file:///ssl/keystore.p12`. TLS cannot be disabled |
| `KEYSTORE_PASSWORD` | password of the keystore and of the key |
| `SSL_KEY_ALIAS` | alias of the key in the keystore |
| `INFLUXDB_URL`, `INFLUXDB_TOKEN`, `INFLUXDB_ORG` | as for the listeners (§4) |

The certificate must contain the host name typed in the browser: another name, such as the IP address, gets `400 Invalid SNI`. For a look from the host itself, a self-signed certificate for `localhost` is enough:

```sh
keytool -genkeypair -alias localui -keyalg RSA -keysize 2048 -validity 30 -dname CN=localhost -ext SAN=dns:localhost \
  -storetype PKCS12 -keystore keystore.p12 -storepass <password> -keypass <password>
```

Two ways to start it:

- **In the server container**: set `ANALYTICS_LOCAL_UI_ENABLED=true` (port `ANALYTICS_LOCAL_UI_PORT`, default 8443) and the settings above. The image does not declare this port: publish it on purpose, on `127.0.0.1` only. The server then uses the same token for both, which must also write (§1).
- **In a separate, temporary container**, next to the server, with the read-only token (Ctrl+C stops it). Ex. with the network of `docker-compose.sample.yml` (`docker network ls` gives its name):

  ```sh
  docker run --rm -p 127.0.0.1:8443:8443 --network <compose network> -v "$PWD/keystore.p12:/ssl/keystore.p12:ro" \
    -e INFLUXDB_URL=http://influxdb:8086 -e INFLUXDB_TOKEN=<read-only token> -e INFLUXDB_ORG=vertigo -e APP_NAME=<bucket> \
    -e KEYSTORE_URL=file:///ssl/keystore.p12 -e KEYSTORE_PASSWORD=<password> -e SSL_KEY_ALIAS=localui \
    --entrypoint java vertigoio/vertigo-analytics-server:0.14.1 -Djava.awt.headless=true \
    -cp /usr/app/bin/vertigo-analytics-server-0.14.1-jar-with-dependencies.jar \
    io.vertigo.analytics.server.AnalyticsServerStarter localUi 8443 /usr/app/conf/log4j2.xml
  ```

Then open `https://localhost:8443/dashboard/`. On Kubernetes: `kubectl port-forward` to the pod, never a `Service` exposed outside the cluster.

## 8. Application side

The application sends its analytics with the `SocketLoggerAnalyticsConnectorPlugin` connector of vertigo-core, declared in its Vertigo `configuration.yaml`:

```yaml
boot:
  plugins:
    - io.vertigo.core.plugins.param.env.EnvParamPlugin: {}   # reads the *Param values below from environment variables
    - io.vertigo.core.plugins.analytics.log.SocketLoggerAnalyticsConnectorPlugin:
        hostNameParam: ANALYTICS_HOST    # name of the parameter holding the server host
        portParam: ANALYTICS_PORT        # default port : 4563
        envNameParam: APP_ENV_NAME       # optional : suffix of the bucket
        nodeNameParam: NODE_NAME         # optional : "location" tag, defaults to the machine host name
```

- **Use `hostNameParam`, not `hostName`.** With `hostName`, the connector runs in development mode: one connection attempt, never retried. With `hostNameParam`, it keeps up to 50 MB of events while the server is unreachable and reconnects every 10 s.
- Without any of them, the connector sends to `analytica.part.klee.lan.net`, an internal host of the Vertigo team: always set the host.
- The `*Param` values are names of Vertigo parameters, resolved by the parameter plugins of the application (environment variables with `EnvParamPlugin`).
- The **bucket** is `<appName>`, followed by `-<environment in lower case>` with `envNameParam`: `myapp`, or `myapp-prod` with `APP_ENV_NAME=PROD`. Two applications with the same `appName` and environment share a bucket.
- Beyond 10,000 events waiting to be sent, the connector drops events and logs `sendQueue full`.
- Trace categories must match `[a-z][a-z0-9]*` (lower case letters and digits, ex. `s3`), as in vertigo-core: the server rejects the others, and the whole batch is lost. The names of the measures and tags of a trace must match `[a-zA-Z][a-zA-Z0-9_-]+` (2 characters minimum), with the same consequence.

## 9. Checks

1. **Server logs**: the listeners start: `Listening for a connection ServerSocket[...localport=4563]`. If you see `Unable to locate appender "InfluxdbProcess"` (or `InfluxdbMetric`, `InfluxdbHealth`), InfluxDB was unreachable, or the organization or the token was wrong, when the server started: **nothing is stored**; fix the cause and restart the server.
2. **Port** from an application host: `nc -vz <analytics-host> 4563`.
3. **Bucket**, after the first requests to the application:
   ```sh
   docker compose -f docker-compose.sample.yml exec influxdb influx bucket list --org vertigo --token "<admin token>"
   ```
   shows `<appName>[-<env>]`. In the InfluxDB UI (port 8086), *Data Explorer* shows the measurements.
4. **Grafana**: the dashboard *Vertigo-v3* lists the buckets in its `app` variable. To import it in another Grafana, create first an InfluxDB datasource (query language **Flux**, organization `vertigo`, a token with read rights) with the uid `influxdb-vertigo`, the one the dashboard uses: provision it with `docker/devDependencies/grafana/datasources/influxdb.yml`.

## 10. Data in InfluxDB

| Measurement | Tags | Fields |
|---|---|---|
| one per trace category (`page`, `sql`...) | `name`, `location` (node), the tags of the trace | `duration`, `inner_duration` (without the child traces), `subprocesses`, `<category>_count` and `<category>_duration` of the child traces, the measures and metadata of the trace |
| `metric` | `name`, `location`, `module`, `feature` | `value`, and copies of the tags |
| `healthcheck` | `name`, `location`, `checker`, `module`, `feature`, `status` (0 red, 1 yellow, 2 green) | `status`, `message`, and copies of the tags |

- The timestamps are shifted by up to 0.1 ms to keep two points of the same series distinct.
- **Retention**: the server creates the buckets without retention period, so data is kept forever. Either set it after the first message (`influx bucket update --id <id> --retention 90d`), or create the buckets beforehand with their retention (`influx bucket create --org vertigo --name myapp-prod --retention 90d`): the server uses an existing bucket.
- Any client that reaches the port can create a bucket (named after the `appName` it sends) and write in any bucket of the organization.

## 11. Operations

- **Startup order**: InfluxDB must be ready, with the organization, when the server starts. Otherwise nothing is stored until the server restarts (§9). The image waits for InfluxDB up to 60 s, then stops so that the restart policy tries again; the files of §5 also wait for it. Restart the server after recreating InfluxDB.
- **InfluxDB unavailable while running**: the events received meanwhile are lost (the server looks the bucket up for each message, then writes), with an `error writing log to influxdb` in its logs; the applications see nothing. Writing resumes by itself when InfluxDB is back.
- **One instance**: the tests use one instance; several instances behind a load balancer were not tested.
- **Monitoring**: the TCP port 4563; the server logs (`error writing log to influxdb`); the date of the last point of each bucket. The server has no HTTP health endpoint.
- **Upgrade, rollback**: change the image tag (or the jar link) and restart. The applications buffer their events meanwhile (§8). The server has no data to migrate.
- **Backup**: back up InfluxDB (`influx backup`).
- **Security**: the listeners have no authentication. Open them to the application hosts only, do not publish 4562 unless needed, give the server a dedicated token (§1). Never publish the port of the web UI `localUi` (§7.1). Rebuild and publish the image regularly, even without code change: it then gets the security fixes of its base image (Java 17, Ubuntu).
- **Sizing**: no reference measurement. The examples give 256 Mi to 512 Mi to the server (one thread per connected node) and 256 Mi to 1 Gi to InfluxDB; the volume of InfluxDB depends on the traffic of the applications and on the retention.

## 12. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Unable to locate appender "InfluxdbProcess"` at startup | InfluxDB unreachable, unknown organization or invalid token at startup | fix, then restart the server |
| no bucket created, no error in the server | the application does not send: connector not declared or not enabled, wrong host or port | check the connector settings and the application logs, `nc -vz` from the application host |
| application fails at startup: `doesn't support serialized logs` / `doesn't support json nor compressed logs` | port and format settings inconsistent | §3 |
| `error writing log to influxdb` ... `must match regex` | trace category, measure or tag name not matching the rules of §8 | rename it in the application |
| `error writing log to influxdb` with an InfluxDB authorization error | token without the rights of §1 | new token, restart |
| `sendQueue full` in the application | the application produces faster than it sends | check the server and the network |
| Grafana panels show *datasource not found* | datasource uid different from `influxdb-vertigo` | §9.4 |

## 13. Build and publish

The jar name contains the version, on purpose: the image cannot embed another version by mistake.

```sh
mvn package                                   # Java 17, Maven ; dependencies from Maven Central
cp target/vertigo-analytics-server-<version>-jar-with-dependencies.jar docker/bin/
# replace the jar name in docker/Dockerfile and docker/bin/start.sh, remove the old jar from docker/bin/
e2e/run.sh                                    # end-to-end test of the image (Docker only)
cd docker
docker build -t <registry>/vertigo-analytics-server:<version> .
docker login <registry>
docker image push <registry>/vertigo-analytics-server:<version>
```

Then tag the commit `v<version>` and move `latest` (`docker/readme.md`).

## 14. Repository content

| Path | Content |
|---|---|
| `src/` | sources of the server |
| `docker/` | image: `Dockerfile`, `bin/start.sh`, `conf/log4j2.xml`, released jar ; `docker/devDependencies/`: InfluxDB, Tempo and Grafana for development |
| `docker-compose.sample.yml` | installation with Docker Compose (§5.1) |
| `install/kubernetes/` | installation on Kubernetes (§5.2) |
| `install/etc/` | installation with systemd (§5.3) |
| `log4net_log4j2.xml` | configuration of the `log4net` listener (§7) |
| `e2e/` | end-to-end test: a Vertigo application sends to the image built from `target/`, the points are checked in InfluxDB |
| `CHANGELOG.md` | changes of each version |

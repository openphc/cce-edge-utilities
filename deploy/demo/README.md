# Demonstration environment

Two installations, A (seeker) and B (provider), each running build step 2's audit route ([cce-edge-service.md](https://github.com/openphc/cce-edge/blob/demo/docs/cce-edge-service.md) section 8):

HMIS → ONIX → `cce-edge` → PostgreSQL

and the centre, a dummy participant that stands in for Case Management ([sygnal-exchange.md](https://github.com/openphc/cce-edge/blob/demo/docs/sygnal-exchange.md) section 3.3).

**Beckn part.** Every Beckn message that a facility's ONIX carries becomes an audit record, which ONIX exports to the edge over OTLP. The edge's audit converter turns each hand-off into an event and hands it to the matcher in the same process (D-35).

**Sygnal part.** When a step breaches its plan's deadline, the seeker's edge flags it to the counter-party through its ONIX's Sygnal caller. The counter-party's ONIX routes the flag to its HMIS, and the HMIS's `on_flag` answer back through its own caller to the edge's Sygnal port (D-23). A missed step is escalated to the centre. ONIX signs every message, and checks every signature against DeDi.

## What runs

```mermaid
flowchart LR
  subgraph A["Installation A, network local-a"]
    HA["HMIS A (not started here)"] -->|"callers"| OA["onix-a"]
    OA -->|"receivers"| HA
    OA -->|"OTLP audit export"| EA["edge-a"] --> PA[("postgres-a")]
    OA --- RA[("redis-a")]
    EA -.->|"query"| GA["dedi-proxy-a"]
  end
  subgraph B["Installation B, network local-b"]
    HB["HMIS B (not started here)"] -->|"callers"| OB["onix-b"]
    OB -->|"receivers"| HB
    OB -->|"OTLP audit export"| EB["edge-b"] --> PB[("postgres-b")]
    OB --- RB[("redis-b")]
    EB -.->|"query"| GB["dedi-proxy-b"]
  end
  subgraph C["The centre, network local-centre"]
    OC["onix-centre"] -->|"flag"| SC["centre stub"]
    OC --- RC[("redis-centre")]
  end
  EA -->|"flag, Sygnal caller"| OA
  OA -->|"on_flag, Sygnal receiver"| EA
  OA <-->|"Beckn and Sygnal, signed; network"| OB
  OA -->|"escalated flag"| OC
  OA & OB & OC -.->|"key lookup"| REG["DeDi registry"]
  GA & GB -.->|"query, passed through"| REG
```

| Service | What it is |
|---|---|
| `onix-a`, `onix-b` | `fidedocker/onix-adapter:1.9.4`. One process per facility with the four Beckn modules, BAP and BPP, each a receiver and a caller, under the facility's one subscriber id (D-22, D-24). Exports its audit records to the facility's edge ([beckn-cce-converter.md](https://github.com/openphc/cce-edge/blob/demo/docs/beckn-cce-converter.md) section 7) |
| `render-a`, `render-b` | Fill [onix/onix.yaml](onix/onix.yaml) and [onix/routing/](onix/routing/) from `.env` into a Docker volume with [onix/render.sh](onix/render.sh), then exit. The rendered files hold the private key and never touch the host's disk |
| `redis-a`, `redis-b` | ONIX's cache, and its store of message signatures |
| `edge-a`, `edge-b` | `cce-edge`, serving the facility's subscriber id (D-31): port 8090 for its API and health, 4317 for ONIX's audit export, and 8081 for `on_flag` (C-16), all on the installation's network only |
| `postgres-a`, `postgres-b` | The edge's database, `ccedb` |
| `dedi-proxy-a`, `dedi-proxy-b` | The edge's way to DeDi, the network's registry: nginx, on the installation's network and on `network`, passing the edge's `query` (D-36) through to the real DeDi ([dedi/proxy.conf.template](dedi/proxy.conf.template)), since the edge cannot reach DeDi from its own network. Not part of ONIX, which looks up signing keys in DeDi itself. The records give each participant's url on the demonstration server's domains, such as `https://openmrs.edge.mdtlabs.org/bpp/receiver`; on the server, Caddy takes a flag sent there to that ONIX's Sygnal receiver ([console/Caddyfile](console/Caddyfile)). AT-14 alone switches it to a stub with B's record `inactive` (`DEDI_MODE=stub`, [dedi/stub.conf.template](dedi/stub.conf.template)) |
| `onix-centre` | ONIX with the Sygnal receiver only ([onix-centre/onix.yaml](onix-centre/onix.yaml)), under the centre's subscriber id. Routes each flag to `CENTRE_STUB_URL`, by default `http://centre:8080` |
| `render-centre`, `redis-centre` | As for A and B |

Each installation has its own internal network. Only its own services join it, so the edge's API, its OTLP port and its Sygnal port are reachable from nowhere else (N-8, CR-1). The three ONIX also join `network`, where they reach each other, the registry and the schemas.

**ONIX's Sygnal modules** ([onix/onix.yaml](onix/onix.yaml)) load the pinned Sygnal v0.9 document from `docs/contracts/sygnal/` (D-18). The receiver routes a flag to the HMIS, at `<HMIS_URL>/sygnal/deviation/flag`, and an `on_flag` to the edge's Sygnal port ([onix/routing/sygnal-receiver.yaml](onix/routing/sygnal-receiver.yaml)). The caller sends to `context.receiverUri` ([onix/routing/sygnal-caller.yaml](onix/routing/sygnal-caller.yaml)). Each ONIX is also published on `127.0.0.1`, for an HMIS that runs outside compose.

**The HMIS.** ONIX sends the messages a facility receives to `A_HMIS_URL` or `B_HMIS_URL`, with `/beckn/<action>` added. The default is a service named `hmis-a` or `hmis-b` on the installation's network, at `http://hmis-a:8080`. The HMIS sends through its ONIX's callers: `http://onix-a:8080/bap/caller/<action>` as seeker, and `/bpp/caller/<action>` as provider. From the host, these are at `http://127.0.0.1:8081` (A) and `http://127.0.0.1:8082` (B).

## Before you start

1. **One registered subscriber id per facility, and one for the centre**, in the DeDi registry, each with its signing public key and membership of the network in `BECKN_ALLOWED_NETWORK_IDS`. [.env.example](.env.example) has the demonstration network's ids and public keys. You need their private keys. The network has no centre record, so the centre uses OpenMRS's unused BAP id, whose record has B's key pair: B's private keys serve it, unless `CENTRE_SIGNING_PRIVATE_KEY` and `CENTRE_ENCR_PRIVATE_KEY` are set.
2. **The `HealthReferral` schemas**, from a checkout of `deploy-scripts-sygnal`: `k8s/beckn/onix-beckn/health-schema`. `schema.beckn.io` no longer serves them.
3. **The edge's boot jar.** The image is built from it:

   ```sh
   (cd ../.. && ./gradlew bootJar)
   ```

4. **Docker with Compose v2**, and outbound HTTPS to the registry and to `raw.githubusercontent.com` (the Beckn core schema).

## Run

```sh
cd deploy/demo
cp .env.example .env     # fill in the private keys and the database passwords
docker compose up -d --build
docker compose ps        # every service Up, the edges healthy; render-a and render-b exited 0
```

With the stubs as the HMIS and the centre, add `-f compose.stubs.yml` to every command, after building the stub's jar (`(cd ../../stubs/hmis-stub && ./gradlew bootJar)`).

ONIX logs two expected warnings: `Multiple distinct role:subscriberID pairs found in modules` (D-30, converter section 7 item 3), and the Sygnal document's schema type `file`. ONIX runs at log level `warn`, to keep the logs short. At `info` it logs every request body, patient data included, which is allowed (D-34); `ONIX_LOG_LEVEL` sets it.

Stop with `docker compose down`. Add `-v` to also remove the databases and the rendered configuration.

## Check

**The events.** Each hand-off a facility sends or receives becomes one row of its edge's `matcher_event_log`. Until a plan is posted, every row is `ZERO_MATCH`:

```sh
docker compose exec postgres-a psql -U cce_user -d ccedb -c \
  "select received_at, processing_status, data->>'action' action, data->>'direction' direction,
          data->>'outcome' outcome, data->>'referralId' referral
     from matcher_event_log order by received_at"
```

The same for B, with `postgres-b`.

**The converter.** Its counters, in the edge's metrics, show what it received, skipped, processed and refused:

```sh
docker compose exec edge-a wget -qO- http://127.0.0.1:8090/actuator/prometheus | grep '^cce_edge_converter_'
```

**The flags.** A breach of A's referral becomes a Sygnal deviation at A's edge, and a queued flag to B, and also to the centre if the step goes missed. The outbox sender sends each through A's ONIX:

```sh
docker compose exec postgres-a psql -U cce_user -d ccedb -c \
  "select d.deviation_type, d.severity, d.reporter_status, d.respondent_status, d.escalated_at,
          o.receiver_id, o.status, o.failure_reason, o.attempts, o.last_status_code
     from sygnal_deviation d join sygnal_outbox o on o.sygnal_deviation_id = d.id
    order by o.created_at"
```

A flag that reached B's HMIS is in B's stub's records, and B's answer sets the deviation's `respondent_status` at A's edge (`ACKNOWLEDGED`). An escalated flag is in the centre stub's records; the centre sends no answer. With the stubs of `compose.stubs.yml`:

```sh
curl -s 'http://127.0.0.1:9082/received?path=/sygnal/deviation/flag'   # B's stub: flags raised against B
curl -s 'http://127.0.0.1:9083/received?path=/sygnal/deviation/flag'   # the centre's stub: escalated flags
```

The edge's counters: flags reported, escalated, withheld; the outbox; registry lookups; `on_flag` answers received:

```sh
docker compose exec edge-a wget -qO- http://127.0.0.1:8090/actuator/prometheus \
  | grep -E '^cce_edge_(deviations|outbox|registry|on_flag)_'
```

**No patient data (AT-9 (a)).** After the scenarios, search both installations for the patient name and identifier the HMIS sent:

```sh
../../scripts/acceptance/check-privacy.sh "<patient name>" "<patient identifier>"
```

It searches every table of the edge's database, the logs of the edge, PostgreSQL and Redis, and the flags B's and the centre's stubs received. ONIX's log is not searched: it may hold patient data (D-34). It prints where a string was found, never the line around it. Exit status 0: nothing found.

### The acceptance scenarios

`../../scripts/acceptance/run.sh AT-n` runs one scenario of requirements.md section 3 and checks it; [docs/reports/demonstration.md](../../docs/reports/demonstration.md) gives the order and the last run's results. Two settings here serve them: `dedi-proxy-a` answers as a stub with B's record `inactive` while AT-14 sets `DEDI_MODE=stub` and `B_DEDI_STATE`, and each edge reads the registry again after 15 seconds (`CCE_EDGE_REGISTRY_CACHE_TTL`), not an hour.

**The plan they post** is [plans/referral-routine-demo.json](plans/referral-routine-demo.json): the repository's demonstration plan (plan-definition.md section 6.2), same url and version, with faster deadlines: received 1 min, accepted 2, attended 4, completed 6, in place of 2, 5, 15 and 25. `scripts/acceptance/reset.sh` and the console's Clean start post it.

**Anywhere but the demonstration server, set `DEDI_MODE=stub`** in the shell before `docker compose up` and the scripts. The real DeDi records give the demonstration server's domains as each participant's url, so without it a flag from your own A goes to the server's B. In stub mode the edges get the addresses of your own ONIX instead.

## Logs and database

```sh
docker compose logs -f onix-a edge-a onix-centre
docker compose exec postgres-a psql -U cce_user -d ccedb
```

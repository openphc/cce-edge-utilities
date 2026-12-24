# Step 0: ONIX trial report

| | |
|---|---|
| Status | Full run done on 2026-12-22, with two registered ids. Seven checks pass; check 4 fails as a `lookup` (A-8), and is settled by a query of the network's registry (D-36, 2026-12-22); check 9 measured by hand |
| Setup | The trial kit `deploy/onix-trial/`, not in this repository: two ONIX and a Python HMIS stub, set aside since the demonstration's stubs are Java |
| ONIX | `fidedocker/onix-adapter:1.9.4`, one process per facility with six modules |
| Registry | `https://fabric.nfh.global/registry/dedi` (DeDi), network `sygnal.edge.mdtlabs.org/edge_demo_network_registry` |
| Facilities | A (seeker): `bap.spice.edge.mdtlabs.org`. B (provider): `bpp.openmrs.edge.mdtlabs.org`. The demonstration's ids, each one DeDi record |
| Run on | 2026-12-22, by Claude Code for the project team |

Step 0 of the build order ([cce-edge-service.md](https://github.com/openphc/cce-edge/blob/demo/docs/cce-edge-service.md) section 8): a failed check is settled before step 1, either by a change to the specification or by a workaround agreed in this report.

## Layout

One ONIX process per facility with six modules and one subscriber id (D-22, D-24). Shown by checks 1, 2 and 6 passing on the same processes.

| Observation | Result |
|---|---|
| All six modules started, no configuration error in the log | Yes, on both facilities (full run). The two expected warnings only: the Sygnal document's schema type `file`, and `Multiple distinct role:subscriberID pairs` (F-3) |
| `audit config loaded` in the log of each ONIX | Yes |
| `parent_id` names the module that wrote a record | **No** (finding F-3). Accepted: `adapter` names the process (D-30). Seen again in the full run: B's record of a `confirm` its BPP receiver took has `parent_id` `bap:bpp.openmrs.edge.mdtlabs.org:onix-b` |
| One registry record per facility serves the BAP, BPP and Sygnal modules | **Yes.** Each facility's one record signed and verified its Beckn messages (check 6) and its Sygnal messages (checks 1 and 2) |

## Checks

| # | Check | Spec | Result | Evidence | Decision if it failed |
|---|---|---|---|---|---|
| 1 | A `flag` through A's Sygnal caller reaches the stub behind B's `flag` route | sygnal-exchange.md section 6 | **Pass** | A's caller answered `200` ACK; B's stub recorded it under `/hmis/`, its `on_flag` route nothing | |
| 2 | B's `on_flag`, carrying the flag's `messageId`, reaches the stub behind A's `on_flag` route | D-20 | **Pass** | B's caller answered `200` ACK; A's stub recorded it under `/edge/`. ONIX v1.9.4 takes a Sygnal callback that reuses the request's `messageId` | |
| 3 | A message whose `context.senderId` isn't the signer is refused | A-7 | **Pass, at the sender** | A flag signed by A naming B as `senderId`: A's caller answered `500` NACK `NET_INTERNAL_ERROR`, and B's stub received nothing. The refusal came from A's own ONIX, so the run shows that the message never leaves; it does not show what B's receiver would do with it | None needed: a forged sender doesn't get past its own ONIX. Whether a receiver checks it too stays assumption A-7 |
| 4 | A record is found in the registry by subscriber id alone | A-8 | **Fail** | With the key id, `GET <registry>/lookup/<B>/subscribers.beckn.one/<key id>` answers `200` with B's record, `details.url` included (namespace `edge_openmrs_np`). Without it, `lookup/<B>/subscribers.beckn.one` answers `404 registry not found`, and `lookup/<B>` `404 namespace not found` | **Settled** by D-36: the network's registry answers a `query` with every member's record. See "Check 4" below |
| 5 | The audit export carries the Sygnal traffic, with its `context.action` | CR-6 | **Pass** | Five records of Sygnal messages, with `context.action` `sygnal/deviation/flag` and `sygnal/deviation/on_flag`, from both ONIX instances. The converter skips them as `NOT_A_HANDOFF` | |
| 6 | The request record carries `http.response.status_code`, `sender.id`, `receiver.id`, `audit.direction`, `parent_id`, `checkSum` | converter sections 2, 7 | **Pass** | A `confirm` from A to B, `200` at both: request records at `onix-a` and `onix-b`, each with every attribute, `sender.id` A, `receiver.id` B, `parent_id` `bap:<facility>:onix-<a\|b>` | |
| 7 | `checkSum` is a lower-case hex SHA-256 | converter section 7 | **Pass** | Both values of check 6: 64 lower-case hex characters | |
| 8 | A refused request gets a record with its refusal status | converter sections 2, 7 | **Pass** | An unsigned `confirm` posted to B's receiver: `401` NACK `AUT_SIGNATURE_MISSING`, and a request record at `onix-b` with status `401` | |
| 9 | How long ONIX retries a failed export; whether it sends the next export before the previous one is answered | D-15, converter section 6 | **Measured** | With the 60-second export timeouts of converter section 7, item 6: a 30-second outage of the receiver lost nothing, and a 100-second outage lost the export (`processor export timeout ... connection refused`). Ordering of exports not measured | None needed: as D-15 and L-1 say |

## Full run, 2026-12-22

Both facilities with the demonstration's registered ids, keys checked against their DeDi records before the run (each private key gives the record's signing public key). `docker compose run --rm trial check all`, then checks 4 and 9 again as below. The stack was stopped with `docker compose down -v` and `.env` deleted afterwards.

### Check 4: lookup by subscriber id alone

DeDi addresses a record as namespace, registry and record name. ONIX's `dediregistry` plug-in, and the trial, use `lookup/<subscriber id>/subscribers.beckn.one/<key id>`: the subscriber id finds the namespace, and the key id is the record's name. With no key id there is no record to find. So the edge cannot address a flag knowing only the counter-party's subscriber id, which is all the Beckn context gives it (D-24, C-15).

Options, for the team to choose before PR-15:

1. **The counter-party's key id in the edge's configuration**, per counter-party: a small map, `subscriber id → key id`. Simple; a key rotation then needs a configuration change at every counter-party's edge.
2. **A DeDi query that lists a namespace's records**, if the registry offers one, and take the record of the subscriber id. To be checked with the registry's maintainers.
3. **A record name equal to the subscriber id**, by convention in the network. Changes how participants register, and ONIX's own lookups still use the key id.

**Decided on 2026-12-22: option 2 (D-36).** The Beckn v2 specification (`beckn/protocol-specifications-v2`) addresses a participant through its record in the *network's* registry, found from `bapId` or `bppId` and the `networkId` (`beckn.yaml`, `Context`); a sender checks that `subscriber_reference` record before each message (Authentication and Trust, section 9.1). The `lookup` by key id is for checking signatures.

Checked the same day against the demonstration network:

| Request to `https://fabric.nfh.global/registry/dedi` | Answer |
|---|---|
| `lookup/sygnal.edge.mdtlabs.org/edge_demo_network_registry` | `200`: the registry, tag `beckn_subscriber_reference`, `query_allowed: true`, 4 records, `ttl` 600 |
| `query/sygnal.edge.mdtlabs.org/edge_demo_network_registry` | `200`: all four records, `bap` and `bpp` of each facility, each with `details.subscriber_id`, `details.url` (such as `https://openmrs.edge.mdtlabs.org/bpp/receiver`), `state: live` and the public keys |
| The same, with `?subscriber_id=<B>` | `200`, the same four records: the filter is ignored |
| `lookup/sygnal.edge.mdtlabs.org/edge_demo_network_registry/<B>` | `404 record not found`: records are named by key id |

So the edge reads `<registry>/query/<cce.edge.network.id>` and picks the record whose `details.subscriber_id` is the receiver. A record there means membership. Paging a large network's registry is recorded for later (decisions.md section 4).

### Check 9: the export outage

| Outage of the receiver | Messages | Result |
|---|---|---|
| About 100 seconds after the messages were sent | A `confirm` from A to B and B's `on_confirm` | No record of either arrived after the restart. ONIX logged `processor export timeout: rpc error: code = Unavailable ... connection refused` and dropped the export |
| 30 seconds, from just before the messages were sent | The same, new message ids | All four request records arrived after the restart: B's within the check's wait, A's later, at its exporter's next retry |

The export timeouts of converter section 7, item 6 (60 seconds) were set. This agrees with F-5 and with D-15: an outage shorter than the timeout loses nothing, a longer one loses the export. Whether ONIX sends the next export before the previous one is answered was not measured.

### Findings of the full run

| Id | Finding | Cause | Resolution |
|---|---|---|---|
| F-6 | The registry answered `403`, error code `1010`, to every lookup the trial made | The registry's bot filter refuses Python's default `User-Agent` (`Python-urllib`). `curl` and ONIX's Go client are let through | `trial.py` sends `User-Agent: onix-trial/1`. Not an ONIX or edge matter |
| F-7 | A DeDi record cannot be found by subscriber id alone | Check 4 above | Settled: the edge queries the network's registry (D-36) |

## Smoke run, 2026-12-14

Facility A alone (`onix-a`, `redis-a`, `stub-a`, `otel-collector`), with generated keys that no registry knows, so nothing could be signed and verified. It shows what ONIX does before any signature is checked. An unsigned, schema-valid `sygnal/deviation/flag` was posted to A's Sygnal receiver.

| Item | Observed |
|---|---|
| Answer | `401` NACK `AUT_SIGNATURE_MISSING` |
| Records | Two, both at `onix-a`, scope `Beckn_ONIX`: one `audit.direction` `request`, one `response`, each with `http.response.status_code` 401 (an `intValue`, which the collector's JSON file writes as `"401"`, see F-4) |
| Request record's attributes | `audit.direction`, `http.response.status_code`, `sender.id` (the claimed `context.senderId`), `receiver.id`, `parent_id`, `checkSum`, and also `message_id`, `transaction_id`, `log_uuid`, `http.request.error` |
| Request record's body | `context.action`, `context.messageId`, `context.transactionId` only: the `default` list of the audit fields file |
| `checkSum` | 64 lower-case hex characters |

So, before the full run: check 5 (Sygnal traffic carries `context.action`), check 7 (`checkSum` format) and check 8 (a refused request gets a record with its status) behave as the specification assumes, for a request refused at the receiver.

### Findings

The causes were found in ONIX's source at tag `v1.9.4` (commit `8c71a8c`, built the same day as the image).

| Id | Finding | Cause | Resolution |
|---|---|---|---|
| F-1 | Against a plaintext receiver, ONIX's audit export fails: `tls: first record does not look like a TLS handshake`. A URL with `http://` in `otlpEndpoint` is refused (`too many colons in addr`) | `otelsetup` passes a plaintext gRPC dial option to its log exporter. The exporter (`otlploggrpc` v0.22.0) adds its default TLS credentials after the caller's dial options, so TLS wins | `OTEL_EXPORTER_OTLP_INSECURE=true` and `OTEL_EXPORTER_OTLP_LOGS_INSECURE=true` in ONIX's environment: converter section 7, item 4, and `compose.yml`. The variables set the exporter's own plaintext option. Worth reporting to ONIX, whose fix is `otlploggrpc.WithInsecure()` |
| F-2 | `parent_id` is `<role>:<subscriberId>:<hostname>`, not `<role>:<subscriberId>` | ONIX appends `POD_NAME`, or the host name when it is not set | Converter sections 2 and 4 give the three-part form. Converter section 7, item 5, sets `POD_NAME`, and `compose.yml` sets it to `onix-a` and `onix-b`. Check 6 now expects `bap:<A>:onix-a` |
| F-3 | With BAP, BPP and Sygnal modules in one process (D-22), every record's `parent_id` carries the first module's role (`bap`), whatever module wrote it. ONIX warns: "Multiple distinct role:subscriberID pairs found in modules ... consider explicit parent_id config" | ONIX builds one `parent_id` per process at start-up, from the first module with a role and a subscriber id. v1.9.4 has no setting to choose another, whatever the warning suggests | Accepted (D-30): `adapter` names the process, for operators. The converter takes `role` from `bapId` and `bppId`, so tracking is unaffected. Converter section 7, item 3, notes the warning as expected |
| F-4 | `http.response.status_code` and `timeUnixNano` appeared as strings | Neither is a string. ONIX writes the status code as an integer attribute (`intValue`). The collector's file exporter uses the OTLP JSON encoding, which writes 64-bit integers as decimal strings. Over gRPC both are numbers | Converter section 2 says so. The converter's JSON reader (`POST /v1/logs`) takes both forms. Nothing else changes |
| F-5 | With the edge stopped for 24 seconds, ONIX logged `exporter export timeout: ... DeadlineExceeded` about 10 seconds after each export and dropped it; the events never reached the edge (2026-12-17, ONIX, converter and edge from PR-08) | ONIX's log exporter (`otlploggrpc`) gives up on an export after 10 seconds by default, its retries included. The converter answers only after delivery, up to about 30 seconds when the edge is unreachable (CR-14) | `OTEL_EXPORTER_OTLP_LOGS_TIMEOUT=60000` and `OTEL_BLRP_EXPORT_TIMEOUT=60000` in ONIX's environment: converter section 7, item 6, and `compose.yml`. Tried with a 27-second outage: ONIX got `UNAVAILABLE`, sent the exports again, and every event reached the edge once it was back |

## Captured records

The audit records of checks 5, 6 and 8, kept for PR-06's converter test fixtures. Link or paste them here; they hold no message bodies, only the fields of the audit fields file.

Captured on 2026-12-16 with facility A only and throwaway keys, before the full run: two exports, now `cce-edge/src/test/resources/otlp/export-confirm.json` (a `confirm` through A's BAP caller to `stub-a`, `200`) and `export-mixed.json` (an `on_status` through A's BPP caller, `200`; an unsigned `on_confirm` and an unsigned Sygnal flag, each `401`). Replace them with the full run's records if those differ.

To get a `200`, `trial.py`'s `beckn()` was fixed: `targetCriteria.serviceCategory` needs `@context` and `@type`. ONIX looks a coded value's schema up locally by its `@type`, finds no `ServiceCategory/attributes.yaml`, and fetches the `@context`'s `attributes.yaml`; it now points at DHP-Specs' stub on `raw.githubusercontent.com`, the source of the local `stub/v1` copy.

## Follow-ups

- Ask the registry's maintainers whether `query` pages, or filters by `details.subscriber_id`, for networks larger than the demonstration's (D-36).
- Report F-1 to ONIX: its log exporter ignores the plaintext dial option.
- Measure whether ONIX sends the next export before the previous one is answered (check 9), if delivery lanes are taken up.

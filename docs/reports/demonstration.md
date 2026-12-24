# Demonstration: acceptance run

| | |
|---|---|
| Status | Every acceptance scenario passes: AT-1 to AT-9, AT-11 to AT-15 (AT-10 was removed from the specification) |
| Setup | [deploy/demo/](../../deploy/demo/README.md), with its HMIS stubs (`compose.stubs.yml`) |
| Scripts | [scripts/acceptance/](../../scripts/acceptance/) |
| Edge | `cce-edge:demo`, built from `d1d486a` (demo, after PR #20) |
| ONIX | `fidedocker/onix-adapter:1.9.4`, one process per facility, and a third for the centre |
| Facilities | A (seeker): `bap.spice.edge.mdtlabs.org`. B (provider): `bpp.openmrs.edge.mdtlabs.org`. Centre: `bap.openmrs.edge.mdtlabs.org`, with B's keys. The edges query the real DeDi through `dedi-proxy-a` and `dedi-proxy-b`; the records' urls are on the demonstration server's domains, where Caddy routes each to its ONIX (from 2026-12-24; the runs below used a stub answering with the in-demonstration addresses) |
| Plan | `urn:cce-edge:plan:referral-routine-demo` 1.0.0: received 2 min, accepted 5, attended 15, completed 25, tolerance 1 day |
| Run on | 2026-12-23, 11:42 to 12:11 UTC, by Claude Code for the project team |

The scenarios are those of [requirements.md](https://github.com/openphc/cce-edge/blob/demo/docs/requirements.md) section 3. Each result below is a check the scripts ran on A's and B's databases and on the stubs, not a reading of the logs.

## Runbook

### Before you start

1. Bring up the demonstration with its stubs, as [deploy/demo/README.md](../../deploy/demo/README.md) says:

   ```sh
   cd deploy/demo
   docker compose -f compose.yml -f compose.stubs.yml up -d --build
   ```

2. Build the edge's jar once, `./gradlew bootJar` at the repository root: AT-7 takes the OTLP protos from `build/libs/cce-edge.jar`.
3. On the host: bash, curl, jq and unzip. The scripts pull `curlimages/curl:8.11.1` and `fullstorydev/grpcurl:v1.9.1`, which reach the edges from inside their networks, because the edges publish no port.

`run.sh` posts the demonstration plan to both edges if neither has it, and waits one cache refresh (65 s).

### Order

The scenarios that leave the stack as it is may run side by side; the others change the stack, so each runs alone. AT-12 (c) runs last, on a fresh stack.

| Step | Command | Time |
|---|---|---|
| 1, side by side | `scripts/acceptance/run.sh AT-1`, `AT-3` (runs AT-2 first), `AT-5`, `AT-6`, `AT-7`, `AT-15` | 6 min |
| 2 | `scripts/acceptance/check-privacy.sh "Zarina Qwertyson" "MRN-7Q4X-0099"` (AT-9 (a)) | 10 s |
| 3, alone | `scripts/acceptance/run.sh AT-4` | 4 min |
| 4, alone | `scripts/acceptance/run.sh AT-14` | 3 min |
| 5, alone | `scripts/acceptance/at-13-edge-outage.sh` | 1 min |
| 6, alone | `scripts/acceptance/run.sh AT-9b` | 6 min |
| 7 | `scripts/acceptance/at-12-plans.sh ab` | 5 s |
| 8, fresh stack | `docker compose ... down -v`, then `up -d`, post the plan, then `scripts/acceptance/at-12-plans.sh c` | 3 min |

AT-11 has no command of its own: `run.sh` checks it at B in AT-1, AT-2, AT-5 and AT-6. Each script prints `PASS` or `FAIL` per check and exits 0 only when every check passed.

### What the scripts do

| File | Role |
|---|---|
| `lib.sh` | Shared helpers: compose project `cce-demo`, psql on each database, the stubs' ports (9081 A, 9082 B, 9083 centre), the edges' metrics, plan posting, and a check loop that runs a check file again every 10 s until it passes or its time is up |
| `run.sh` | One scenario: starts it on A's HMIS stub, which also drives B's, waits for the deadline under test, then checks |
| `checks/common.sql` | Temporary views of one referral's rows: enrolment, step instances, deviations, Sygnal rows, outbox, events |
| `checks/tracking.sql` | The checks of AT-1, AT-5, AT-6, AT-7, AT-11 and AT-13 |
| `checks/sygnal.sql` | The checks of AT-2, AT-3, AT-4, AT-14 and AT-15 |
| `at-15-missed.sql` | Moves `process_by` and `next_attempt_at` of the `MISSED_DATE_REACHED` row of `accepted` to now, in place of the 1-day grace (L-18) |
| `at-12-plans.sh` | AT-12: the two refusals, then the retirement and version 1.1.0 |
| `at-13-edge-outage.sh` | AT-13: stops A's edge across a confirm and an on_confirm |
| `check-privacy.sh` | AT-9: searches both edges' tables, their logs and the flags the stubs received for the patient's name and identifier |

Two settings of `deploy/demo/compose.yml` serve the scenarios. For AT-14, `dedi-proxy-a` answers as a stub with B's record `inactive` (`DEDI_MODE=stub`, `B_DEDI_STATE=inactive`), then goes back to the real DeDi. From 2026-12-24 the scripts post the demonstration server's copy of the plan, `deploy/demo/plans/referral-routine-demo.json`: the same plan with received due at 1 minute, accepted 2, attended 4 and completed 6, in place of 2, 5, 15 and 25. The results below were recorded with the repository's timings. And each edge reads the registry again after 15 seconds (`CCE_EDGE_REGISTRY_CACHE_TTL: PT15S`), not an hour, so that AT-14's change is seen in time.

## Results

| AT | Referral | Result | Evidence |
|---|---|---|---|
| AT-1 | `ref-d641ef77` | **Pass** | One enrolment, still `ACTIVE`. All 11 step instances `COMPLETED` and `MET`: received 4, accepted 3, attended 2 (L-9). No deviation, no `sygnal_deviation` |
| AT-2 | `ref-23a642bb` | **Pass** | At +5 min `accepted` `OVERDUE`. One `SLA_BREACH` `MEDIUM` `OPEN` deviation against B, its flag `SENT` to B, `respondentStatus` `ACKNOWLEDGED`. B's stub received it once; A's stub received no flag; B holds no deviation |
| AT-3 | `ref-23a642bb` | **Pass** | `accepted` `COMPLETED`, still `OVERDUE`; `attended` still due at +15:00. The deviation `CLOSED`; B's stub received `OPEN`, then `CLOSED`, with the same id |
| AT-4 | `ref-fc7e5f90` | **Pass** | B's ONIX stopped. At +2 min `received` `OVERDUE` and a `NOT_RECEIVED` deviation; its flag `PENDING` while B was away. B's ONIX started at +3 min; the flag `SENT` on its 5th attempt, 30 s later, and B's stub received it |
| AT-5 | `ref-f7e3fc7a` | **Pass** | `received` and `declined` `COMPLETED`; the enrolment `ACTIVE`. At +5 min `accepted` `OVERDUE` and an `OVERDUE` deviation row, judged by the notifier, but no `sygnal_deviation` and nothing in the outbox (L-8) |
| AT-6 | `ref-efe33390` | **Pass** | `accepted` and `attended` both `COMPLETED` at 11:43:54.159, both `MET`. No `ORDER_VIOLATION`, no deviation, no flag by +5:30 |
| AT-7 | `ref-a4e66dec` | **Pass** | One audit export sent twice to A's edge: one `matcher_event_log` row, `cce_events_duplicate_total` 0 to 1. The second `BOOKING_CONFIRMED`: received 3 instances, accepted 2, all `MET`; attended one instance, due at +15:00; no deviation |
| AT-9 (a) | all of the above | **Pass** | Neither string in either edge's tables (a data-only dump: 538 lines at A, 201 at B) or logs (364 and 149 lines), nor in the 8 flags B's stub and the 3 the centre's received. The Beckn messages did carry both: B's stub received the name in 7 confirms, A's the identifier in 7 on_confirms |
| AT-9 (b) | `ref-f690057a` | **Pass** | A's ONIX restarted without the audit fields file; it logged `audit: initial config load failed`, so it exports each message in full. The referral was tracked and flagged as in AT-2, every check of AT-2 passing. The search found neither string |
| AT-11 | AT-1, 2, 5, 6 | **Pass** | B has no enrolment for any of them; all of B's events `ZERO_MATCH` (5, 2, 2, 3); B holds no deviation |
| AT-12 (a) | | **Pass** | A `before-start` relatedAction refused, HTTP 400 "Only the after-end relatedAction relationship is supported ..."; no row added |
| AT-12 (b) | | **Pass** | The demonstration plan again, 1.0.0: refused, HTTP 400 "Protocol definition already exists ..."; no row added |
| AT-12 (c) | `ref-e5b98a71` | **Pass** | On a fresh stack: 1.0.0 retired (200), 1.1.0 stored (201), one cache refresh. R2 enrolled under 1.1.0, `accepted` due at +7:00; nothing enrolled under 1.0.0 after its retirement |
| AT-13 | `ref-eac00450` | **Pass** | A's edge stopped before the confirm and started 20 s after it; down 31 s in all. The confirm and the on_confirm both arrived through ONIX's retry, `MATCHED`; one enrolment |
| AT-14 | `ref-da395e21` | **Pass** | B's record set `inactive` 30 s after the confirm. At +2 min the `NOT_RECEIVED` deviation; its outbox row `FAILED` with `NOT_REGISTERED`, no `sent_at`, no status code; B's stub received no flag |
| AT-15 | `ref-03a2fb9c` | **Pass** | As AT-2 to the first flag. The `MISSED_DATE_REACHED` row moved to 11:48:21; `accepted` `MISSED` and the deviation escalated at 11:48:27; the centre's stub received `OPEN` with B's flag's id. After B's `BOOKING_CONFIRMED`: the deviation `CLOSED`, and both B's and the centre's stubs received `OPEN`, then `CLOSED` |

## Findings

| # | Finding | Effect | Follow-up |
|---|---|---|---|
| D-1 | Taking the audit fields file's bind mount off A's ONIX leaves an empty file at its place: Docker made it as the mount point in the `onix-config-a` volume. ONIX loads the empty file without a word, so the first AT-9 (b) run did not test a missing file. With the empty file the referral was still tracked and flagged, and the search found nothing | None on the edge. The run is kept as a side result | `run.sh AT-9b` now deletes the file and restarts ONIX, and checks that ONIX logged `audit: initial config load failed` |
| D-2 | Both facilities' ONIX log `Failed to load schema from: ServiceCategory/attributes.yaml` at error level for each Beckn message: the health schema folder has no such file | None: the messages are acknowledged and delivered | The schema folder's owner may add the file; the demonstration does not need it |
| D-3 | While B's ONIX was stopped (AT-4), the outbox row records no status code for the failed attempts | The row shows the retries, not why they failed | None needed for the demonstration |
| D-4 | A referral left open goes on to its later deadlines after its checks: AT-6, AT-7 and AT-13 later had `SLA_BREACH` deviations for `attended` or `completed` | Expected: the scenarios stop sending, not the plan | None |
| D-5 | The edge's counters start again from 0 when it restarts, as in AT-13 and AT-9 (b) | A check that reads a counter takes a before and after value around the event, as AT-7 does | None |

## Captured evidence

Kept outside the repository with the run's other output: each scenario's log, the final state of every referral at A, and a data-only dump of both databases taken before the fresh stack of AT-12 (c). The dumps hold no key and, as AT-9 shows, no patient data.

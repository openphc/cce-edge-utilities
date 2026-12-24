# CCE Edge demonstration handbook

How to give the CCE Edge demonstration on the demo server: what to prepare, what to run, what to show at each step, and what to do when something goes wrong.

| | |
|---|---|
| Server | `34.10.114.143` (GCP, `cce-edge-demo`, Ubuntu 26.04, 8 CPU, 15 GB) |
| Pages | Facility A https://spice.edge.mdtlabs.org, facility B https://openmrs.edge.mdtlabs.org, the centre https://case-mgmt.edge.mdtlabs.org. User `demo`; the password is in `~/demo/console-password` on the server |
| Login to the server | `ssh -i cce-edge-demo.pem ubuntu@34.10.114.143`. The key is with the project team, never in this repository |
| Demonstration | `~/demo/cce-edge/deploy/demo`, compose project `cce-demo`, with the HMIS stubs |
| Console (the pages) | `~/demo/cce-edge/deploy/demo/console`, compose project `cce-demo-console`: the console and Caddy |
| Scripts | `~/demo/cce-edge/scripts/acceptance/` |
| Length | The story, then 6 minutes for the acts in the browser, 10 more for the optional parts |

## 1. The story in one minute

Two health facilities exchange a referral over Beckn, each through its own ONIX:

- **A, the seeker** (`bap.spice.edge.mdtlabs.org`), sends the patient.
- **B, the provider** (`bpp.openmrs.edge.mdtlabs.org`), receives them.
- **The centre** (`bap.openmrs.edge.mdtlabs.org`) handles escalations.

Each facility runs a **CCE Edge** next to its ONIX. The edge reads ONIX's audit records of the Beckn messages and tracks the referral against a plan. The demonstration plan gives B 1 minute to answer, 2 to accept, 4 for the patient to attend and 6 to complete (the demonstration server's fast copy of the repository's plan, `deploy/demo/plans`). When a deadline passes, A's edge reports a **deviation** to B as a Sygnal **flag**, through ONIX, and B's HMIS acknowledges it. When the deviation is missed outright, A's edge escalates it to the centre. When B catches up, A's edge closes the deviation and tells everyone it told.

Three points to make on the way:

1. **Only the seeker tracks.** B's edge sees the same messages but tracks nothing: the referral is A's.
2. **No patient data leaves.** The Beckn messages carry a patient's name and identifier. Neither ever reaches an edge's database or log, nor any Sygnal flag.
3. **Nothing is lost when a party is away.** A flag waits and is retried until B's ONIX is back; audit records wait while the edge restarts.

The HMIS of each facility is a stub: a small service that sends the Beckn messages it is asked for, and records the flags it receives. In the demonstration, each party's page asks it (section 2.3); the acceptance scripts can also run the scenarios of requirements.md section 3 (AT-1 to AT-15) by themselves (section 4).

```mermaid
flowchart LR
  subgraph A["Facility A (seeker)"]
    HA["HMIS stub A"] --> OA["ONIX A"]
    OA -- "audit records" --> EA["CCE Edge A"]
    EA -- "flags" --> OA
  end
  subgraph B["Facility B (provider)"]
    OB["ONIX B"] --> HB["HMIS stub B"]
    OB -- "audit records" --> EB["CCE Edge B"]
  end
  subgraph C["Centre"]
    OC["ONIX centre"] --> HC["centre stub"]
  end
  OA <-- "Beckn referral" --> OB
  OA -- "Sygnal flag" --> OB
  OA -- "Sygnal flag (escalation)" --> OC
```

## 2. Before the demonstration

### 2.1 The day before

1. Log in and check the stack is up:

   ```sh
   ssh -i cce-edge-demo.pem ubuntu@34.10.114.143
   cd ~/demo/cce-edge/deploy/demo
   docker compose -f compose.yml -f compose.stubs.yml ps
   ```

   15 services, and `edge-a`, `edge-b`, `hmis-a`, `hmis-b`, `centre`, the PostgreSQL and Redis services `(healthy)`. If it is down, see section 7.

2. Open the three pages (section 2.2) and do a dry run of section 3.

### 2.2 Fifteen minutes before

Open the three pages, each in its own browser window, side by side if the screen allows; A's is the one to keep in front:

| Page | Address | Who |
|---|---|---|
| Facility A | https://spice.edge.mdtlabs.org | The seeker's HMIS: refers the patient, and shows how A's edge tracks each referral |
| Facility B | https://openmrs.edge.mdtlabs.org | The provider's HMIS: answers, accepts, records attendance, closes; and answers flags |
| The centre | https://case-mgmt.edge.mdtlabs.org | Case management: the escalations it received |

The browser asks once for a user and password: user `demo`, and the password in `~/demo/console-password` on the server (`cat` it after logging in by ssh). Each page links to the other two, and refreshes itself every 2 seconds.

Then, on A's page, under **Presenter**, press **Clean start**. It removes every referral, deviation and flag on A, B and the centre, starts them again and loads the plan: about 1.5 minutes, ending `Ready: a clean demonstration.` Every referral on screen is then one the audience saw placed.

### 2.3 How the pages work

Each page is the HMIS of one party, as far as the demonstration needs one. Every button sends a real message:

- **Refer to facility B** (A) sends Beckn `confirm` through A's ONIX to B's.
- B's buttons send B's answers through B's ONIX: **Confirm receipt** (`on_confirm`), **Decline** (`on_confirm PROVIDER_CANCELLED`), **Accept** (`on_status BOOKING_CONFIRMED`), **Patient attended** (`on_status ATTENDED`), **Close referral** (`on_status CLOSED`), **Cancel** (`on_status CANCELLED`).
- **Cancel referral** (A) sends Beckn `cancel`.
- **Mark resolved** and **Dispute** (B, on a flag) send Sygnal `on_flag` to A's edge, which records B's answer. B's HMIS already acknowledges each new flag by itself, as soon as it arrives.

Nothing on A's page is what the buttons were told: the steps, deviations and flags are read from A's edge's database, and B's figures from B's edge's. The patient's name and identifier on A's and B's pages are the HMIS's own data, which travel between the two HMIS in the Beckn messages.

Two buttons are the presenter's, not an HMIS's:

- **Presenter: judge missed now**, on a referral whose acceptance is overdue. The plan judges a step `MISSED` one day after its deadline. This brings that judgement forward to now, in A's edge's database (as `at-15-missed.sql` does, L-18). Say so plainly when you use it.
- **Check privacy** and **Clean start**, in A's Presenter card. They run on the server, and their output appears under the buttons.

## 3. The demonstration, in the browser

The deadlines are short and real: B has 1 minute to confirm receipt, 2 to accept, 4 for the patient to attend and 6 to complete, all from placement. So tell the story (section 1) on the three pages **before** placing anything, then place the two referrals that will go wrong first, and show the on-time one while they wait.

| Time | Act | Where | Shows |
|---|---|---|---|
| before 0:00 | Explain the story (section 1) on the three pages | | |
| 0:00 | Place two referrals, R2 and R3; B confirms receipt of both | A, then B | |
| 0:30 | 1. On time: R1, from referral to closing | A and B | Tracking, live |
| 2:00 | 2. Not accepted: R2 and R3 overdue | A, then B | A deviation, a flag, an acknowledgement, B's answer |
| 3:00 | 3. Late acceptance of R2 | B, then A | The deviation closed |
| 3:30 | 4. R3 missed and escalated | A, the centre, B | Escalation to the centre, and its closing |
| 5:00 | 5. No patient data | A | Privacy |
| 6:00 | Optional acts | Section 3.7 | |

The newest referral is at the top of each page. Note R2's and R3's ids (`ref-` and 8 characters) as you place them.

### 3.1 Start (0:00)

1. On A's page, press **Refer to facility B** twice: R2, then R3.
2. Straight away, on B's page, press **Confirm receipt** on both: B has 1 minute. B has answered in time, and will now go silent.

*Say:* A's HMIS has just referred two patients to B, and B's HMIS has acknowledged both. We will come back to them.

### 3.2 Act 1: on time (from 0:30)

1. On A's page, press **Refer to facility B**: R1.
2. On B's page, on R1, press in turn **Confirm receipt**, **Accept**, **Patient attended**, **Close referral**, a few seconds apart.
3. After each, look at A's page: the step turns green, `done +m:ss`, within a few seconds. The time is when B's message reached A's edge, through the two ONIX and A's audit records.

*Point out:*

- Each step is `done` within its deadline (`due +2:00` and so on): no deviation, no flag.
- On B's page, **B's own edge**: it has seen every message, and tracks none (`referrals tracked 0`). B is the provider; the referral is A's to track.

### 3.3 Act 2: not accepted (at 2:00)

At 2 minutes after R2 and R3 were placed, `Accepted by B` turns amber, `overdue by …`. Within 15 seconds A's edge reports it.

*Point out*, on A's page, on R2:

- One deviation: `SLA_BREACH`, `MEDIUM`, step `accepted`, expected `ACCEPTED`, observed `PLACED`, `OPEN`.
- A flag `OPEN` to B, `sent`: it went from A's ONIX over the internet to B's receiver on `openmrs.edge.mdtlabs.org`, the address in B's DeDi record, signed.
- `B: ACKNOWLEDGED`: B's HMIS answered the flag with `on_flag`.

Then on B's page, under **Flags A's edge raised against B**: the same deviation, `OPEN`, acknowledged. Press **Dispute** on R2's flag; on A's page the answer becomes `B: DISPUTED`. (Sygnal does not yet say what a dispute should change, so nothing else changes: O-11.)

B's edge still holds no deviation: only the seeker reports.

### 3.4 Act 3: late acceptance (3:00)

On B's page, on R2, press **Accept**. On A's page, within about 20 seconds:

- `Accepted by B` is `done late`: lateness is not forgiven.
- `Patient attended` is still due at `+4:00`, counted from placement, not from the late acceptance.
- The deviation is `CLOSED`, and a second flag, `CLOSED`, went to B. B's page shows `OPEN` then `CLOSED` for the same deviation.

Then finish R2 on B's page: **Patient attended**, **Close referral**. Otherwise it breaches `attended` at 4:00, a deviation of its own.

### 3.5 Act 4: missed and escalated (3:30)

On A's page, on R3, press **Presenter: judge missed now**, and say what it does (section 2.3). Within about 15 seconds:

- `Accepted by B` is red, `missed`, and the deviation shows `escalated`: a flag `OPEN` went to the centre as well as to B.
- The centre's page shows the escalation: R3, `SLA_BREACH`, `OPEN`. It carries the referral's id and the breach, never the patient.

Then on B's page, on R3, press **Accept**. A's edge closes the deviation **with both**: flags `CLOSED` to B and to the centre, and the centre's page shows `OPEN` then `CLOSED`. The centre only listens; it never answers a flag.

R3's `Patient attended` falls due at 4:00. Let it breach, to show that each late step is a deviation and a flag of its own, or finish R3 on B's page first.

### 3.6 Act 5: no patient data leaves (5:00)

Every Beckn message carries the patient, shown on A's and B's pages: "Zarina Qwertyson", "MRN-7Q4X-0099". On A's page press **Check privacy**. In a few seconds:

`No patient data in either edge's tables, logs or any flag.`

The log under it says what was searched: every table of both edges, their logs, PostgreSQL's and Redis's, and every flag B's and the centre's HMIS received.

*Say:* the edge reads only coordination fields from ONIX's audit records: ids, actions, states, urgency. The patient stays between the two HMIS, where B's page shows it.

### 3.7 Optional acts in the browser

| Act | Do | Shows |
|---|---|---|
| Not received | Refer, and do not confirm receipt on B | At 1 minute, `Received by B` is overdue and a `NOT_RECEIVED` flag goes to B. Confirming receipt late then closes it |
| Declined | Refer, then **Decline** on B | The plan's `declined` step completes: a refusal is a valid end, not a breach |
| Cancelled by A | Refer, then **Cancel referral** on A | The plan's `cancelled` step completes |
| B resolves | **Mark resolved** on an open flag on B's page | A records `B: RESOLVED` |

A referral left open breaches its later deadlines too (attended at 4 minutes, completed at 6), each a deviation and a flag of its own. Close or cancel the referrals you no longer need, or press **Clean start**.

The acts that stop parts of the system (B offline, B not live in the registry, an edge restart) are in section 5, from a terminal.

## 4. The scripted demonstration, from a terminal

The same story, run by the acceptance scripts on the server: for a presenter at ease in a terminal, or to rehearse. Each script places its referral, waits for each deadline and checks the outcome, line by line.

Open a terminal session that survives a dropped connection, with one window per act:

```sh
ssh -i cce-edge-demo.pem ubuntu@34.10.114.143
tmux new -s demo        # later: tmux attach -t demo
cd ~/demo/cce-edge
scripts/acceptance/reset.sh      # the same as Clean start
```

In tmux, a key after `Ctrl-b` is pressed on its own: hold Ctrl, press b, let go of both, then press c for a new window, n for the next. Make the terminal font large.

The browser pages show the scripts' referrals too, as they run.

The deadlines are short: B's acceptance falls due 2 minutes after placement. So tell the story (section 1) first, then start the three scenarios together. The acts come in the order their outcomes do: the breach first, the on-time referral once B has closed it at 3 minutes.

| Time | Act | Command | Shows |
|---|---|---|---|
| before 0:00 | Explain the story (section 1) | | |
| 0:00 | Start three referrals | `run.sh AT-1`, `run.sh AT-2`, `run.sh AT-15`, one per tmux window | |
| 2:30 | 2. Not accepted | AT-2's window, then `show.sh` | A deviation, a flag, an acknowledgement |
| 3:00 | 3. Late acceptance | `run.sh AT-3 <AT-2's referral>` | The deviation closed |
| 3:30 | 1. On time | AT-1's window, then `show.sh <AT-1's referral>` | Tracking |
| 4:30 | 4. Missed and escalated | AT-15's window, then `show.sh` | Escalation to the centre, and its closing |
| 5:30 | 5. No patient data | `check-privacy.sh ...` | Privacy |
| 6:30 | Optional acts | Section 5 | Resilience |

Each `run.sh` prints one line per check, `PASS` or `FAIL`, and ends `PASSED` or `FAILED`. The checks read the databases of both edges and the stubs' records: the audience sees what the system did, not what it was told to do.

`scripts/acceptance/show.sh` with no argument lists the referrals A has placed; with a referral, it shows that referral's steps, deviations, flags and B's view. Times are minutes:seconds after placement.

### 4.1 Start (0:00)

In three tmux windows (`Ctrl-b c` for a new one, `Ctrl-b n` for the next):

```sh
scripts/acceptance/run.sh AT-1
scripts/acceptance/run.sh AT-2
scripts/acceptance/run.sh AT-15
```

Each prints its referral, such as `AT-2: referral ref-23a642bb placed at 11:42:48`, then waits. **Note the AT-2 referral**: act 3 needs it.

*Say:* A's HMIS has just referred three patients to B. B's HMIS answers each at once (`on_confirm`). For the first, B will also accept, see the patient and close the referral, all in time. For the other two, B goes silent after its answer.

### 4.2 Act 1: on time (AT-1, at 3:30)

AT-1's window ends with 10 `PASS` lines. Then:

```sh
scripts/acceptance/show.sh <AT-1's referral>
```

*Point out:*

- Every step `COMPLETED` and `MET`, each within its deadline (the `due` and `done` columns).
- `received`, `accepted` and `attended` appear more than once: each later report from B also completes the earlier steps again. That is how the matcher records them (L-9), and it does no harm.
- No deviation, no flag.
- B's own edge logged the same messages but enrolled nothing: B is the provider, and the referral is A's to track.

### 4.3 Act 2: not accepted (AT-2, at 2:30)

B answered but never accepted. At 2 minutes `accepted` became `OVERDUE`; within 15 seconds A's edge reported it. AT-2's window ends with 11 `PASS` lines.

```sh
scripts/acceptance/show.sh <AT-2's referral>
```

*Point out:*

- `accepted` is `NOT_STARTED`, `OVERDUE`, due at 02:00.
- One deviation: `SLA_BREACH`, `MEDIUM`, expected `ACCEPTED`, observed `PLACED`, status `OPEN`, answer `ACKNOWLEDGED`.
- One flag, to `bpp.openmrs.edge.mdtlabs.org` (B), `SENT`: it went through A's ONIX to B's, signed, with B's address taken from the network's registry.
- B's HMIS stub received it (`b: ... OPEN`) and answered `on_flag`; that answer is the `ACKNOWLEDGED`.
- B holds no deviation: only the seeker reports.

### 4.4 Act 3: late acceptance (AT-3, at 3:00)

B now accepts, late:

```sh
scripts/acceptance/run.sh AT-3 <AT-2's referral>
scripts/acceptance/show.sh <AT-2's referral>
```

About 20 seconds. *Point out:*

- `accepted` is now `COMPLETED`, but stays `OVERDUE`: lateness is not forgiven.
- `attended` is still due at 04:00, counted from placement, not from the late acceptance.
- The deviation is `CLOSED`, and a second flag, `CLOSED`, went to B: B's stub shows `OPEN CLOSED` for the same deviation id.

### 4.5 Act 4: missed and escalated (AT-15, at 4:30)

AT-15 runs by itself to the end:

1. At 2 minutes, as in act 2: `OVERDUE`, flag to B.
2. A step is `MISSED` one day after its deadline (the plan's tolerance is a whole number of days). The script does not wait a day: it brings that judgement forward to now in the database (`at-15-missed.sql`; L-18). Say so plainly.
3. Within seconds, `accepted` is `MISSED` and A's edge **escalates**: the same deviation goes to the centre.
4. Then B accepts late, as in act 3, and A's edge closes the deviation **with both** B and the centre.

```sh
scripts/acceptance/show.sh <AT-15's referral>
```

*Point out:* `accepted` `MISSED`; the deviation's `escalated` time; flags `OPEN` and `CLOSED` to both B and `bap.openmrs.edge.mdtlabs.org` (the centre); the centre's stub shows `OPEN CLOSED`. The centre only listens: it never answers a flag, so the deviation's answer is B's.

### 4.6 Act 5: no patient data leaves (AT-9, at 5:30)

Every Beckn message of the demonstration carries a patient, "Zarina Qwertyson", with identifier "MRN-7Q4X-0099". Search for both:

```sh
scripts/acceptance/check-privacy.sh "Zarina Qwertyson" "MRN-7Q4X-0099"
```

It searches every table of both edges, their logs, PostgreSQL's and Redis's logs, and every flag B's and the centre's stubs received. It ends `AT-9 passed: none of the 2 string(s) found.`

*To prove the data was there:* `curl -s 'http://127.0.0.1:9082/received?path=/beckn/confirm' | grep -c "Zarina Qwertyson"` counts the confirms B's HMIS received with the name in them.

*Say:* the edge reads only coordination fields from ONIX's audit records: ids, actions, states, urgency. The patient stays between the two HMIS.

## 5. Optional acts, from a terminal

Each of these changes the running stack, so **run them one at a time**, after the main story, and not beside any other `run.sh`.

| Act | Command | Length | Shows |
|---|---|---|---|
| B offline (AT-4) | `scripts/acceptance/run.sh AT-4` | 4 min | B's ONIX is stopped before A refers. At 1 minute `received` is `OVERDUE` and a `NOT_RECEIVED` flag waits in A's outbox, retried. B's ONIX starts again at 3 minutes; the flag goes through on a later attempt, and B's stub receives it |
| B not live in the registry (AT-14) | `scripts/acceptance/run.sh AT-14` | 3 min | `dedi-proxy-a` answers A's edge as a stub with B's record `inactive`, in place of the real DeDi, whose record we cannot change. A's flag is not sent at all: its outbox row is `FAILED`, `NOT_REGISTERED`. `dedi-proxy-a` goes back to the real DeDi at the end |
| Edge restart (AT-13) | `scripts/acceptance/at-13-edge-outage.sh` | 1 min | A's edge is stopped while A refers and B answers, then started again. Both messages still arrive, from ONIX's retry |
| Plans (AT-12 a, b) | `scripts/acceptance/at-12-plans.sh ab` | 5 s | A malformed plan and a repeated version are both refused, and nothing is stored |
| Repeats (AT-7) | `scripts/acceptance/run.sh AT-7` | 2 min | The same audit record sent twice is counted once; a repeated status adds no false breach. May run beside the main story |

Not for a live audience:

- `run.sh AT-9b` restarts A's ONIX without its audit fields file (6 minutes).
- `at-12-plans.sh c` retires the plan and posts version 1.1.0. Run it only on a stack you will reset afterwards: until the next `reset.sh`, `accepted` is due at 7 minutes, not 2.

## 6. After the demonstration

- Leave the stack running if another session follows; press **Clean start** before it.
- To stop it but keep its data: `docker compose -f compose.yml -f compose.stubs.yml stop` in `deploy/demo`; `start` brings it back. The pages stay up and show the stack as down (red dots).
- To take the pages offline: `deploy/demo/console/console.sh stop` from `~/demo/cce-edge`; `start` brings them back. Stop them too before `docker compose down` of the demonstration: `down` removes the demonstration's networks, which the console has joined.
- A new password for the pages: `deploy/demo/console/setup.sh --new-password`, then `deploy/demo/console/console.sh restart caddy`.
- The private keys of all three participants are in `deploy/demo/.env` on the server (mode 600, user `ubuntu`). When the demonstrations are over, stop the console and the stack and delete it: `shred -u ~/demo/cce-edge/deploy/demo/.env`.

## 7. When something goes wrong

| Symptom | Cause | Do |
|---|---|---|
| A page does not open, or the browser warns about its certificate | The console or Caddy is down | `deploy/demo/console/console.sh ps` from `~/demo/cce-edge`; `console.sh up -d` starts them. Caddy renews the certificates by itself |
| A red dot by `HMIS` or `Edge` in a page's header | That part of the stack is down, or restarting (during Clean start) | Wait for Clean start to end; otherwise `docker compose ... ps` in `deploy/demo` |
| A button answers with a red message | The stub or ONIX refused the message | The message says why. `deploy/demo/console/console.sh logs --tail 50 console` |
| A referral shows `not tracked yet` for more than a few seconds | The plan was not loaded when it was placed | Press **Clean start** |
| Clean start or Check privacy stays `queued` | The demo-control service is not running | `systemctl status demo-control.path`; `sudo systemctl restart demo-control.path`. Its runs: `journalctl -u demo-control` |
| `could not start AT-n on A's stub` | The stubs are down | `docker compose -f compose.yml -f compose.stubs.yml up -d` in `deploy/demo`, then wait for `(healthy)` |
| `A has no enrolment after 60s` | A's edge or ONIX is down, or the plan is not loaded | Check `docker compose ... ps`; if all is up, run `reset.sh` |
| `show.sh` shows no steps for a referral, and B shows events | The referral was placed before A's matcher loaded the plan | Run `reset.sh`. `run.sh` waits for the plan itself; this happens only when the plan is posted by hand just before |
| A `FAIL` in act 2 or 4 on `flag SENT` | ONIX could not reach B or the centre, or DeDi did not answer | `docker compose logs --tail 50 onix-a` and look for `error`. Check the server reaches `https://fabric.nfh.global` |
| A `FAIL` that names a time | A check ran out of time while the stack was slow | Run `show.sh` on the referral a minute later: the outcome is usually there |
| A service not running | It crashed, or it was stopped | `docker compose -f compose.yml -f compose.stubs.yml up -d`. After a server reboot the services start again by themselves (`restart: unless-stopped`), unless they had been stopped by hand |
| `Failed to load schema from: ServiceCategory/attributes.yaml` in ONIX's log | The health schema folder lacks that file | Nothing: messages are delivered all the same |
| `Multiple distinct role:subscriberID pairs` and `non-canonical value` warnings in ONIX's log | Expected with this ONIX version | Nothing |

Logs: `docker compose logs -f edge-a onix-a` in `deploy/demo`. The edge never logs a message body.

## 8. What is on the server

```
~/demo/
  cce-edge/                         the repository's files, without its git history or submodules
    build/libs/cce-edge.jar         the edge, built from demo d1d486a (image cce-edge:demo)
    stubs/hmis-stub/                the HMIS stub (image hmis-stub:demo)
    stubs/demo-console/             the pages (image demo-console:demo)
    deploy/demo/                    compose files, ONIX templates, the DeDi proxy, .env, this handbook
    deploy/demo/console/            the console's compose file, Caddyfile, console.sh, control.sh, setup.sh
    scripts/acceptance/             run.sh, show.sh, reset.sh, check-privacy.sh and the AT scripts
    docs/                           the specification
  deploy-scripts-sygnal/.../health-schema   the Beckn health schemas ONIX validates against
  console-password                  the pages' password, user demo (mode 600)
  console-auth.caddy                its hash, for Caddy
  control/                          where the console asks for Clean start and Check privacy, and reads their output
  runs/                             the logs of the runs made when the server was set up
```

Installed: Docker 29.1 with Compose 2.40, unzip, rsync. The user `ubuntu` is in the `docker` group.

**The pages.** Caddy (ports 80 and 443, open in GCP's firewall) serves the three domains with Let's Encrypt certificates, behind one password, and passes each request to the console, telling it which party's page to serve. The console reads both edges' databases and the stubs, and sends the parties' messages through the stubs and B's ONIX. It has no access to Docker: Clean start and Check privacy run on the server as `ubuntu`, by the `demo-control` systemd service, which runs `control.sh` when the console writes a request into `~/demo/control`. Clean start keeps the demonstration's networks, so the console stays connected through it. Caddy also serves the participants' ONIX receivers on the same domains, without the password (ONIX checks every signature): see below. Nothing else is open to the internet but ssh.

The network's registry is DeDi (`fabric.nfh.global`), and it holds two kinds of record, with different urls:

- **The lookup registry** (`subscribers.beckn.one`), where ONIX looks up the signing key of each message's sender. Its urls are each participant's Sygnal receiver: `https://spice.edge.mdtlabs.org/sygnal/receiver` for A, `https://openmrs.edge.mdtlabs.org/sygnal/receiver` for B, `https://case-mgmt.edge.mdtlabs.org/sygnal/receiver` for the centre.
- **The network registry** (`edge_demo_network_registry`), which the edges query for the receiver of each flag (D-36), through `dedi-proxy-a` and `dedi-proxy-b`, since an edge cannot reach the internet itself. Its urls are the earlier ones: `https://spice.edge.mdtlabs.org/bap/receiver` for A, `https://openmrs.edge.mdtlabs.org/bpp/receiver` for B, `https://openmrs.edge.mdtlabs.org/bap/receiver` for the centre. DeDi does not let us update them, so the flags use them.

ONIX sends a flag to the url with the action added, and Caddy routes both forms to the right ONIX: `<domain>/sygnal/receiver/...` to that domain's participant, and `<url>/sygnal/...` under `/bap/receiver` or `/bpp/receiver` to the Sygnal receiver of that url's participant (on B's domain, `/bap/receiver` is the centre). Any other `<url>/...` goes to the Beckn receiver. **Keep the `/bap/receiver` and `/bpp/receiver` routes in the Caddyfile**: without them no flag arrives. So a flag leaves A's ONIX for the internet and comes back to this server, as it would between two servers.

To update the server after a change on your machine: copy the changed files with `rsync` (as they were copied the first time), rebuild with `docker compose -f compose.yml -f compose.stubs.yml build edge-a`, then `build hmis-a`, one at a time (two services share each image), and run `reset.sh`. For the console: build its jar (`./gradlew bootJar` in `stubs/demo-console`), copy `build/libs/demo-console.jar` and run `deploy/demo/console/console.sh up -d --build console`.

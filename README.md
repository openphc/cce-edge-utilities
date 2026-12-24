# cce-edge-utilities

The demonstration of the [CCE Edge](https://github.com/openphc/cce-edge), and what it needs: two facilities and a coordinating centre, each with ONIX, HMIS stubs in their place, the acceptance scenarios that check it, and the browser pages the demonstration is given from.

| Path | What |
|---|---|
| [deploy/demo/](deploy/demo/README.md) | The demonstration's Docker Compose: facilities A and B (ONIX, edge, PostgreSQL), the centre's ONIX, Redis, and the proxies to the network's DeDi registry. [HANDBOOK.md](deploy/demo/HANDBOOK.md) is the presenter's guide |
| [deploy/demo/console/](deploy/demo/console/) | The browser pages: the console behind Caddy, one page per party |
| [deploy/demo/plans/](deploy/demo/plans/) | The plan the demonstration posts: the edge repository's routine referral plan with deadlines of 1, 2, 4 and 6 minutes |
| [stubs/hmis-stub/](stubs/hmis-stub/README.md) | The HMIS of facility A, facility B and the centre, in place of real ones |
| [stubs/demo-console/](stubs/demo-console/) | The console the pages are served by |
| [scripts/acceptance/](scripts/acceptance/) | The acceptance scenarios (`run.sh AT-n`), Clean start (`reset.sh`) and the privacy check |
| [docs/reports/](docs/reports/) | The results: the ONIX trial and the demonstration |

## How to use it

These files expect to sit **inside a checkout of the edge repository**: the compose file builds the edge from it and mounts its `docs/contracts`, and the scripts find it two folders up. So copy them over one:

```sh
git clone -b demo https://github.com/openphc/cce-edge.git
git clone -b demo https://github.com/openphc/cce-edge-utilities.git
rsync -a --exclude .git --exclude README.md --exclude .gitignore --exclude .github cce-edge-utilities/ cce-edge/
```

Then follow [deploy/demo/README.md](deploy/demo/README.md) to set up `deploy/demo/.env` from `.env.example`, and the [handbook](deploy/demo/HANDBOOK.md) to run the demonstration.

## Keys

`deploy/demo/.env` holds the facilities' private keys and database passwords. It is never committed (`.gitignore`); `.env.example` holds only the public keys and key ids, which are in the network's registry anyway.

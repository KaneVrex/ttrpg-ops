# ttrpg-ops

The playbooks for the TTRPG Assistant's production server: the host, the observability
stack on Docker Compose, and the deploy of the app stack on Docker Swarm from the repository
(github.com/Krip4yk-main/TTRPG-Assistant, branch `deploy`).
License: PolyForm Noncommercial 1.0.0 (`LICENSE`)

The content of this repository and its documentation were created with the help of Claude Code.

## How it runs

- Changes are made on `dev` and tested on the test bed (VM 901); `main` gets only what passed there (a merge from
  `dev`). On each push, `.github/workflows/secrets.yml` writes that environment's folder on the branch `deploy`:
  `dev` -> `deploy/dev` (VM 901, GitHub environment `dev`), `main` -> `deploy/prod` (production, environment `prod`).
  A folder holds the playbooks without the docs and repository files, plus `env/` with the observability stack's env
  files, encrypted with SOPS for that server's public age key. A server runs only from its own folder.

- The app: `ttrpg-deploy.timer` runs `app.yml` every 3 minutes; it checks out the owner's branch `deploy` and
  deploys the newest commit that changed this server's folder there (`app_deploy_dir`: `deploy/prod`; the test bed
  `deploy/test`), in four checked steps; commits for other environments start nothing.
  The timer runs only where `deploy_timer` is true (production: off for now, the app deployed by a run of
  `app.yml` by hand).

- The host and the observability stack: by hand only, on the server over SSH:

  ```sh
  sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy -i deploy/prod/inventory.yml deploy/prod/host.yml
  sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy -i deploy/prod/inventory.yml deploy/prod/observability.yml
  ```

  One role alone: add `-t <role>` to `host.yml` (for example `-t firewall`). On VM 901: `deploy/dev` in place of
  `deploy/prod`.

- The hardening benchmark: by hand on the server after an install; it reports the machine's state and changes
  nothing. Each finding is then decided on its own.

  CIS Ubuntu Linux Level 1 Server, with OpenSCAP. Until a 26.04 profile exists, use the 24.04 one with its version
  check changed to 26.04 (`resolute`) in a copy; some of its rules do not fit 26.04, so check each failure by hand:

  ```sh
  sudo apt-get install openscap-scanner ssg-debderived   # note the NEW packages it lists
  sed 's/DISTRIB_CODENAME=noble/DISTRIB_CODENAME=resolute/' \
    /usr/share/xml/scap/ssg/content/ssg-ubuntu2404-ds.xml > ~/ssg-ubuntu2404-ds-resolute.xml
  sudo oscap xccdf eval --profile xccdf_org.ssgproject.content_profile_cis_level1_server \
    --results ~/cis-results.xml --report ~/cis-report.html ~/ssg-ubuntu2404-ds-resolute.xml > ~/cis-run.txt
  sudo apt-get purge <the NEW packages>   # purge only: autoremove takes unrelated packages too
  ```

  The CIS Docker Benchmark, with docker-bench-security at a pinned commit:

  ```sh
  git clone https://github.com/docker/docker-bench-security.git ~/docker-bench-security
  cd ~/docker-bench-security && git checkout 154869d
  sudo sh docker-bench-security.sh   # the report also lands in log/
  ```

- Every deploy of the app runs inside the deploy service `ttrpg-deploy.service`, which systemd never runs twice at
  once.

- The app by hand (a rollback, a restore):
  `sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy -i deploy/prod/inventory.yml deploy/prod/app.yml -e ...`, with the options listed
  at the top of `app.yml` (`version=previous`, `version=<commit>`, `version=latest`,
  `restore_db=latest`, `restore_db=<file>`).

## Layout

| Path | What it is |
| --- | --- |
| `site.yml` | a new server: `host.yml`, then `observability.yml`, then `app.yml` |
| `host.yml` | the host: roles `accounts`, `docker`, `firewall`, `audit`, `alloy`, `recorders`, `hardening`, `deploy` |
| `observability.yml` | the observability stack: role `observability` |
| `app.yml` | the app stack's deploy, run by the timer |
| `inventory.yml` | the machines, by host name; `ansible-pull` runs a playbook only for the machine it runs on |
| `group_vars/all.yml` | production's values |
| `host_vars/vm901.yml` | the test bed's differences (VM 901) |
| `.sops.yaml` | each server's public age key, one rule per server's folder, for the workflow |
| `.github/workflows/secrets.yml` | writes the branch `deploy`: `deploy/prod` from `main`, `deploy/dev` from `dev` |

## Secrets

The values live in this repository's GitHub environments, one per server (`prod`, `dev`), each with the same secret
names; the workflow's header lists each one and the env file it goes into. Nothing secret is committed to `main`.

## The test bed

VM 901 runs the same playbooks, pulled from this repository, with `host_vars/vm901.yml`: the observability stack on
its local disk, no tunnel, and a private copy on GitHub that stands for the owner's repository, read with a deploy
key placed by hand at `/etc/ttrpg-deploy/app-repo.key` before the first run.

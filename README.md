# ttrpg-ops

The playbooks for the TTRPG Assistant's production server: the host, the observability
stack on Docker Compose, and the deploy of the app stack on Docker Swarm from the repository
(github.com/Krip4yk-main/TTRPG-Assistant, branch `deploy`).
License: PolyForm Noncommercial 1.0.0 (`LICENSE`)

The content of this repository and its documentation were created with the help of Claude Code.

## How it runs

- `main` is where changes are made. On each push, `.github/workflows/secrets.yml` writes the branch `deploy`:
  `main` plus the observability stack's env files, encrypted with SOPS for the server's public age key. The host
  pulls `deploy`, never `main`.

- The app: `ttrpg-deploy.timer` runs `app.yml` every 3 minutes; it checks out the owner's branch `deploy` and
  deploys a new commit in four checked steps.

- The host and the observability stack: by hand only, on the server over SSH:

  ```sh
  sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy host.yml
  sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy observability.yml
  ```

  One role alone: add `-t <role>` to `host.yml` (for example `-t firewall`).

  The hardening check, by hand after an install (changes nothing; lists each item as OK, FAILED or ACCEPTED):
  `sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy host.yml -t hardening-check`.

- Every deploy of the app runs inside the deploy service `ttrpg-deploy.service`, which systemd never runs twice at
  once.

- The app by hand (a rollback, a restore):
  `sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy app.yml -e ...`, with the options listed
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
| `.sops.yaml` | the server's public age key, for the workflow |
| `.github/workflows/secrets.yml` | writes the branch `deploy` |

## Secrets

The values live in this repository's GitHub secrets; the workflow's header lists each one and the env file it goes
into. Nothing secret is committed to `main`.

## The test bed

VM 901 runs the same playbooks, pulled from this repository, with `host_vars/vm901.yml`: the observability stack on
its local disk, no tunnel, and a private copy on GitHub that stands for the owner's repository, read with a deploy
key placed by hand at `/etc/ttrpg-deploy/app-repo.key` before the first run.

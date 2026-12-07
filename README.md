# ttrpg-ops

The playbooks for the TTRPG Assistant's production server (Ubuntu 26.04 at Webdock): the host, the observability
stack on Docker Compose, and the deploy of the app stack on Docker Swarm from the owner's repository
(github.com/Krip4yk-main/TTRPG-Assistant, branch `deploy`). Kane's repository,
<https://github.com/KaneVrex/ttrpg-ops>: only Kane changes it. License: PolyForm Noncommercial 1.0.0 (`LICENSE`),
as the app's.

The content of this repository and its documentation were created with the help of Claude Code (Anthropic).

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

- Every deploy of the app runs inside the deploy service `ttrpg-deploy.service`, which systemd never runs twice at
  once. A run by hand records what is asked, starts the service, waits for it and reports the result.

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

## A new server

1. At Webdock: Ubuntu 26.04, an admin account with Kane's and the owner's public keys. At the first SSH login,
   compare the host key's fingerprint with the one Webdock's console shows.
2. On the server: give the admin account a password, which sudo will ask for (`sudo passwd <admin>`); install
   Ansible and git (`sudo apt install ansible git`).
3. Here: add the server to `inventory.yml` by its host name, and fill in the empty values in `group_vars/all.yml`
   (`admin_user`, `admin_keys`, the R2 endpoint and buckets, Grafana's domain and Access values).
4. The decryption key: for a rebuild, put the kept copy at `/etc/ttrpg-deploy/age.key` (root, 0600) before the
   first run. Otherwise `host.yml` makes a new key and prints its public half: it goes into `.sops.yaml` here and
   into the owner's secrets workflow, and both workflows run again before the app can be deployed.
5. Run `sudo ansible-pull -U https://github.com/KaneVrex/ttrpg-ops.git -C deploy site.yml`.

`host.yml` stops, with a message, when the user namespace ranges in `/etc/subuid` or `/etc/subgid` overlap, when a
Docker network overlaps a network of the server, or when the admin account has no password: fix it by hand, then
run it again.

## Secrets

The values live in this repository's GitHub secrets; the workflow's header lists each one and the env file it goes
into. Nothing secret is committed to `main`.

## The test bed

VM 901 runs the same playbooks, pulled from this repository, with `host_vars/vm901.yml`: the observability stack on
its local disk, no tunnel, and a private copy on GitHub that stands for the owner's repository, read with a deploy
key placed by hand at `/etc/ttrpg-deploy/app-repo.key` before the first run.

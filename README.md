# Ansible Automation Lab

![Ansible](https://img.shields.io/badge/Ansible-10.5.0-1E4E67?logo=ansible&logoColor=white)
![Docker Compose](https://img.shields.io/badge/Docker%20Compose-v2-2496ED?logo=docker&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Targets-Ubuntu%2024.04-E95420?logo=ubuntu&logoColor=white)
![Python](https://img.shields.io/badge/Control-Python%203.12-3776AB?logo=python&logoColor=white)

A small, self-contained **Ansible lab that runs entirely in Docker**. One control container
runs the playbook against two Ubuntu targets over SSH. It installs packages, creates a user,
deploys an nginx page from a Jinja2 template, and verifies the result over HTTP.

No Ansible installation on your host is needed — everything runs inside containers.

![Lab topology: Ansible control node connected over SSH to two nginx targets](docs/01-lab-topology.png)

## Features

- **Disposable environment** — `docker compose up -d` / `docker compose down` is all it takes.
- **Two managed nodes** (`app1`, `app2`) in the `[web]` inventory group on a private Docker network.
- **Passwordless SSH** using a mounted Ed25519 key; host key checking is disabled inside the lab only.
- **Real configuration management** — packages, a system user, a templated web page, and a service.
- **Self-verifying playbook** — the final task fails if the deployed page does not contain `Managed by Ansible`.
- **Idempotent** — a second playbook run reports `changed=0` for every task.
- **Standalone health check** script for quick post-run validation.

## Project structure

```text
ansible-automation/
├── docker-compose.yml       # control + app1 + app2 services, private network
├── inventory.ini            # [web] group and Ansible connection variables
├── site.yml                 # main playbook
├── control/
│   └── Dockerfile           # python:3.12 + ansible 10.5.0
├── targets/
│   └── Dockerfile           # Ubuntu 24.04 + openssh-server + python3
├── keys/                    # SSH keypair (git-ignored — never commit the private key)
│   ├── lab_key
│   └── lab_key.pub
├── templates/
│   └── index.html.j2        # Jinja2 template deployed to /var/www/html/index.html
├── scripts/
│   └── health_check.sh      # HTTP check for both targets
├── docs/                    # screenshots used in this README
└── README.md
```

## Prerequisites

- Docker Engine with **Docker Compose v2** (`docker compose ...` syntax).
- Git.
- An SSH keypair at `keys/lab_key` and `keys/lab_key.pub` (created below).

The lab does not publish any ports to your host; all traffic stays on the `ansible-lab-net`
Docker network.

## Quick start

### 1. Clone the repository

```bash
git clone git@github.com:nileshkatalkar/ansible-automation.git
cd ansible-automation
```

### 2. Create the lab SSH key

The `keys/` directory is git-ignored, so the keypair is created locally. The public key is
baked into the target images at build time.

```bash
mkdir -p keys
ssh-keygen -t ed25519 -f keys/lab_key -N ""
```

On Windows PowerShell, create the directory like this instead:

```powershell
New-Item -ItemType Directory -Force keys
ssh-keygen -t ed25519 -f keys/lab_key   # press Enter twice for an empty passphrase
```

### 3. Start the lab

```bash
docker compose up --build -d
```

Wait for `lab-control`, `lab-app1`, and `lab-app2` to reach the `Started` state:

![Docker Compose creating and starting the lab containers](docs/02-start-lab.png)

Check the running containers at any time with `docker compose ps`.

### 4. Run the playbook

```bash
docker compose exec control ansible-playbook -i inventory.ini site.yml
```

The container's working directory is `/work` (the repository root), so relative paths work
as shown. Absolute paths such as `/work/inventory.ini` and `/work/site.yml` also work.

![Playbook run against app1 and app2](docs/03-playbook-run.png)

Expected result: `ok=7 changed=4 unreachable=0 failed=0` on a fresh pair of targets.

### 5. Verify the deployment

Ad-hoc connectivity check:

```bash
docker compose exec control ansible web -i inventory.ini -m ping
```

HTTP health check across both targets:

```bash
docker compose exec control bash scripts/health_check.sh
```

Inspect the pages Ansible generated:

```bash
docker compose exec control sh -c 'curl -s http://app1; curl -s http://app2'
```

![Verification: Ansible ping, health check, and deployed pages](docs/04-verify-deployment.png)

The page served by nginx is rendered from `templates/index.html.j2`:

![Deployed page on app1, rendered from the live HTTP response](docs/05-deployed-page.png)

### 6. Tear down

```bash
docker compose down
```

This removes the containers and the lab network; your repository and SSH keys are untouched.

## What `site.yml` does

| Task | Module | Result |
| --- | --- | --- |
| Update apt cache | `ansible.builtin.apt` | Refreshes package metadata (valid for 1 hour) |
| Install packages | `ansible.builtin.apt` | Installs `nginx`, `curl`, `htop` |
| Create deploy user | `ansible.builtin.user` | Creates `deploy` with `/bin/bash` and a home directory |
| Deploy index page | `ansible.builtin.template` | Renders `index.html.j2` to `/var/www/html/index.html` |
| Start nginx | `ansible.builtin.command` | Starts nginx if `/run/nginx.pid` is absent |
| Check the site responds | `ansible.builtin.uri` | Fails unless the response contains `Managed by Ansible` |

## Configuration

| Variable | Defined in | Default | Purpose |
| --- | --- | --- | --- |
| `app_user` | `site.yml` | `deploy` | User created on the targets and rendered in the page |
| `packages` | `site.yml` | `[nginx, curl, htop]` | Packages installed by apt |
| `ansible_user` | `inventory.ini` (`[web:vars]`) | `root` | SSH user used by Ansible |
| `ansible_python_interpreter` | `inventory.ini` (`[web:vars]`) | `/usr/bin/python3` | Python interpreter on the targets |

Override variables without editing the playbook using extra variables:

```bash
docker compose exec control ansible-playbook -i inventory.ini -e "app_user=admin" -e "packages=['nginx','curl']" site.yml
```

This single-line form works in Bash, PowerShell, and `cmd.exe`. If you prefer to split a
command across lines, use `\` in Bash, `` ` `` in PowerShell, or `^` in `cmd.exe` — do not
mix the shells' continuation characters.

To add another target, add its hostname to the `[web]` group in `inventory.ini` and make sure
the control container can reach it over the Docker network.

## Notes and troubleshooting

- **Changing the SSH key:** because `keys/lab_key.pub` is copied into the image at build time,
  regenerate the key and rebuild the targets after replacing it:
  ```bash
  ssh-keygen -t ed25519 -f keys/lab_key -N ""
  docker compose build --no-cache app1 app2
  docker compose up -d
  ```
- **`Permission denied (publickey)`:** confirm `keys/lab_key` exists and is readable by root
  inside the control container, then rebuild the targets as shown above.
- **`apt` failures behind a corporate proxy:** the control image runs `update-ca-certificates`
  and switches apt sources to HTTPS. A sample CA bundle is provided in `corp-root.crt`; it is
  not currently copied into the image, so mount/copy it into the relevant Dockerfile if your
  network performs TLS inspection.
- **Shell script line endings:** `.gitattributes` forces `*.sh` to LF so the scripts run inside
  Linux containers even when the repository is cloned on Windows.
- **Security scope:** `ANSIBLE_HOST_KEY_CHECKING=False` and root SSH are used only to keep this
  local lab simple. Do not reuse these settings for production hosts.

## Screenshots

All screenshots are stored in [`docs/`](docs/):

| File | What it shows |
| --- | --- |
| [`01-lab-topology.png`](docs/01-lab-topology.png) | Architecture of the Compose lab |
| [`02-start-lab.png`](docs/02-start-lab.png) | `docker compose up -d` creating and starting the containers |
| [`03-playbook-run.png`](docs/03-playbook-run.png) | Full `ansible-playbook` run and recap |
| [`04-verify-deployment.png`](docs/04-verify-deployment.png) | `ansible ping`, health check, and deployed page contents |
| [`05-deployed-page.png`](docs/05-deployed-page.png) | Page served by nginx, rendered from the live response |

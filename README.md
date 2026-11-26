# Server Automation with Ansible and Bash (Docker Lab)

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

## What this project demonstrates

- **Configuration management:** one playbook installs packages, creates a user, deploys a templated web page, and starts nginx on every server.
- **Idempotency:** running the playbook a second time changes nothing, because the servers already match the desired state.
- **Agentless automation:** Ansible connects over SSH, and the servers need nothing installed except Python and an SSH server.
- **Bash scripting:** a health-check script that reports OK or FAIL per server and returns a proper exit code.

## Architecture

```mermaid
flowchart LR
    subgraph Lab [Private Docker network: ansible-lab-net]
        C["lab-control<br/>Ansible + curl"]
        A1["lab-app1<br/>Ubuntu + sshd"]
        A2["lab-app2<br/>Ubuntu + sshd"]
        C -- "SSH (key-based)" --> A1
        C -- "SSH (key-based)" --> A2
        C -. "HTTP health check" .-> A1
        C -. "HTTP health check" .-> A2
    end
```

| Container | Role |
|-----------|------|
| `lab-control` | The control node: runs Ansible and the health-check script |
| `lab-app1`, `lab-app2` | The managed servers (Ubuntu 24.04 with an SSH server) |

The lab is isolated on purpose. It publishes **no ports** to the host, uses its own private network, and does not mount the Docker socket. All containers are named `lab-*` and belong to one Compose project, so the whole lab can be removed with a single command without touching anything else on the machine.

## Project structure

```
ansible-automation/
├── control/
│   └── Dockerfile              # Control node: Python + Ansible
├── targets/
│   └── Dockerfile              # Managed servers: Ubuntu + sshd + Python
├── templates/
│   └── index.html.j2           # Jinja2 template for the web page
├── scripts/
│   └── health_check.sh         # Bash health-check script
├── inventory.ini               # Which servers Ansible manages
├── site.yml                    # The playbook
├── docker-compose.yml          # Defines the lab
├── .gitattributes              # Forces LF line endings for shell scripts
├── .gitignore                  # Keeps the lab SSH key out of Git
├── docs/                       # Screenshots used in this README
└── README.md
```

## Run it

### 1. Create a throwaway SSH key for the lab

```bash
mkdir keys
ssh-keygen -t ed25519 -f keys/lab_key
```

Press Enter at both passphrase prompts. This key is used only inside the lab, and the `keys/` folder is in `.gitignore`, so it is never committed.

### 2. Start the lab

```bash
docker compose up -d --build
docker compose ps
```

All three containers should be `Up`.

### 3. Test the connection

```bash
docker compose exec control ansible all -i inventory.ini -m ping
```

Both servers should answer `pong`.

### 4. Run the playbook

```bash
docker compose exec control ansible-playbook -i inventory.ini site.yml
```

The playbook:

| Task | Module |
|------|--------|
| Update the apt cache | `apt` |
| Install nginx, curl, htop | `apt` |
| Create a `deploy` user | `user` |
| Deploy the web page from a template | `template` |
| Start nginx | `command` (with `creates:` so it is idempotent) |
| Check the site responds | `uri` |

### 5. Run it again to prove idempotency

```bash
docker compose exec control ansible-playbook -i inventory.ini site.yml
```

The first run shows several `changed` tasks. The second run ends with `changed=0` for both servers. Ansible only changes what is not already in the desired state.

### 6. Other useful commands

```bash
# Dry run: show what would change without changing anything
docker compose exec control ansible-playbook -i inventory.ini site.yml --check --diff

# One-off command on every server
docker compose exec control ansible web -i inventory.ini -m command -a 'uptime'

# View the page nginx serves
docker compose exec control curl -s http://app1
```

## Bash health check

`scripts/health_check.sh` calls each server over HTTP and checks for the page Ansible deployed. It prints one line per server and exits with code `0` only if every check passes, which is what pipelines and monitoring tools rely on.

```bash
docker compose exec control bash scripts/health_check.sh
```

Test a failure:

```bash
docker stop lab-app2
docker compose exec control bash scripts/health_check.sh    # app2 reports FAIL
docker start lab-app2
```

After the restart, nginx is not running on `app2`. Running the playbook again repairs it, which shows the practical value of configuration management.

## Screenshots

<!-- Save your screenshots in the docs/ folder with these names -->

**Lab containers running**

![Containers](docs/containers-running.png)

**Ansible ping: both servers reply pong**

![Ping](docs/ansible-ping.png)

**First playbook run: tasks changed**

![First run](docs/playbook-first-run.png)

**Second playbook run: changed=0 (idempotent)**

![Second run](docs/playbook-second-run.png)

**Health check: all servers OK**

![Health OK](docs/health-check-ok.png)

**Health check: failure detected when a server is stopped**

![Health fail](docs/health-check-fail.png)

## Problems I hit and how I solved them

| Problem | Cause | Fix |
|---------|-------|-----|
| `apt-get update` timed out during the image build (`Connection timed out`, `repository is not signed`) | My network interferes with plain HTTP downloads from the Debian mirrors | Built on a different network connection; the images are cached afterwards |
| Control image build failed with `"/corp-root.crt": not found` | I had added a certificate `COPY` line that pointed at a file that does not exist in the `control/` build folder | Used the full `python:3.12` image, which needs no `apt` downloads, and removed the unneeded certificate lines |

The lesson: read the exact failing line of a Docker build. Here the cached layers also showed that the other images had built correctly, so only one Dockerfile needed fixing.

## What I learned

- How an Ansible inventory, playbook, task, module, template, and variable fit together
- Idempotency, and how to prove it by running a playbook twice
- Why `creates:` makes a `command` task safe to repeat
- Key-based SSH between containers on a private network
- Writing a Bash script that returns an exit code other tools can act on
- Isolating a lab so it cannot interfere with other work on the same machine

## Possible improvements

- Split the playbook into reusable **roles** (`common`, `nginx`)
- Add handlers to reload nginx only when the template changes
- Store secrets with **Ansible Vault**
- Run the playbook from a CI pipeline (GitHub Actions or Jenkins)
- Add a `serial:` rolling update so servers are changed one at a time
- Point the same playbook at real cloud servers created with Terraform

## Clean up

This removes only this lab:

```bash
docker compose down --rmi local
```

## Author

**Nilesh Katalkar**
[LinkedIn](https://linkedin.com/in/nilesh-katalkar-984385195/) · [GitHub](https://github.com/nileshkatalkar)
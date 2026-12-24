# NTPsec and Current Ansible Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** In progress

**Goal:** The role installs and configures NTPsec on Ubuntu 24.04 and Debian 13 with ansible-core
2.21, and every PR proves it.

**Architecture:** One `tasks/main.yml` for the one OS family left. `tests/converge.sh` applies the
role to the disposable machine it runs on and checks the result; `tests/Dockerfile` makes such a
machine from a plain image; the workflow runs the script on the Ubuntu runner and in Debian 13.

**Tech Stack:** ansible-core 2.21.3, ansible-lint 26.11.1, bash, Docker, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-24-modernize-design.md`

## Global Constraints

- Package, service and config: `ntpsec`, `ntpsec`, `/etc/ntpsec/ntp.conf` (root:root, `0644`).
- Tags `package`, `configuration`, `service` and the handler topic `restart_ntp` keep working.
- Variables not in the spec's change table keep their name, default and meaning.
- The role uses `ansible.builtin` modules only, by full name.
- No comments in code. No tool named as author anywhere.
- Never run `tests/converge.sh` on the Mac: it replaces the time daemon of the machine it runs on.

## Review Focus

1. A removed variable set to `false` (its documented "off"): the role runs. In `tests/test.yml`.
2. `ntp_pkg_version` set to the installed version, and to one that does not exist. Check 7.
3. One tag alone: works; today it fails because the OS variables are not loaded. Checks 5 to 8.
4. A host that already runs `systemd-timesyncd`: apt replaces it. It is in the test image.
5. The config check passes only because the log is empty: check 3 first requires the line that names
   `/etc/ntpsec/ntp.conf`.

---

### Task 1: The role on NTPsec, with its test

**Depends on:** none

**Files:**
- Create: `tests/converge.sh` (executable), `tests/Dockerfile`, `tests/roles/ntp` (link to `../..`)
- Modify: `tests/test.yml`, `tests/inventory`, `defaults/main.yml`, `handlers/main.yml`,
  `meta/main.yml`, `tasks/main.yml`, `templates/ntp.j2`
- Delete: `tasks/package.yml`, `tasks/service.yml`, `vars/Debian.yml`, `vars/RedHat.yml`

**Interfaces:**
- Produces: `tests/converge.sh`, no arguments, run as root with `ansible-playbook` on `PATH`; exit 0
  means every check passed, otherwise it prints `FAIL: <reason>`. `tests/Dockerfile` takes the build
  argument `IMAGE`, boots systemd and has `ansible-playbook` on `PATH`.

- [ ] **Step 1: Write the test playbook and inventory**

`tests/inventory` is `localhost ansible_connection=local`. `tests/test.yml` applies role `ntp` to
`all` with `become: true` and these vars:

```yaml
ntp_servers: ["192.0.2.1 iburst"]
ntp_statsdir: /var/log/ntpsec/
ntp_statistics: loopstats peerstats clockstats protostats
ntp_disable: [ntp]
ntp_crypto: false
```

- [ ] **Step 2: Write `tests/Dockerfile`**

From `${IMAGE}`: install `systemd-sysv systemd-timesyncd python3-venv python3-apt sudo` without
recommended packages, create `/venv` with `ansible-core==2.21.3`, put `/venv/bin` first on `PATH`,
command `/sbin/init`.

- [ ] **Step 3: Write `tests/converge.sh`**

It works from the repository root, prints `ansible-playbook --version`, waits at most 60 s for
systemd to answer, and keeps each playbook run's output for the checks. It needs a fresh machine
each time. Checks, in this order:

1. `/var/log/ntpsec` does not exist; the first run succeeds; the second has `changed=0`; neither
   output contains `DEPRECATION WARNING`.
2. `systemctl is-active ntpsec` succeeds and `ntpq -pn` lists `192.0.2.1`.
3. The journal of the service's current start (`_SYSTEMD_INVOCATION_ID`) contains
   `parsing file: /etc/ntpsec/ntp.conf`, and no line matches
   `syntax error|ignored|no-op|[Cc]ouldn.t open|failed to open|statistics directory`.
4. `/var/log/ntpsec` belongs to `ntpsec:ntpsec`, and a non-empty file appears in it within 60 s.
5. A run with `ntp_broadcast=192.0.2.255` and `--tags service` fails, and its output contains
   `NTPsec does not support ntp_broadcast`.
6. A run with `--tags configuration` and `ntp_statsdir` set to a fresh `0750` root-owned folder
   succeeds, `/etc/ntpsec/ntp.conf` then names that folder, and its owner, group and mode are as
   they were.
7. With `--tags package`: a run with `ntp_pkg_version` set to the version `dpkg-query` reports
   succeeds with `changed=0`; a run with `ntp_pkg_version=0.0` fails and its output names
   `ntpsec=0.0`.
8. After `systemctl stop ntpsec`, a run with `--tags service` succeeds and the service is active.

- [ ] **Step 4: See it fail on the old role**

Build and start both machines, each command on its own, for `debian:13` and `ubuntu:24.04`:

```
docker build -t ntp-test:<name> --build-arg IMAGE=<image> tests
docker run -d --rm --name ntp-test-<name> --privileged --tmpfs /run --tmpfs /run/lock -v <checkout>:/role:ro ntp-test:<name>
docker exec ntp-test-<name> /role/tests/converge.sh
```

Expected: FAIL at the first run, `The 'ansible.builtin.include' action plugin has been removed`.

The Ubuntu image is for this local run only, which the signed spec asks for ("a container of each
system"). Nothing committed names it: the workflow uses `debian:13` and the runner.

- [ ] **Step 5: Write the role**

`tasks/main.yml`, in this order:

| Task | Module | Decisions | Tag |
|---|---|---|---|
| Refuse settings that NTPsec removed | `assert` | loop over the six names of the spec; set means truthy, looked up with an empty default; message `NTPsec does not support <name>. Remove it from your variables.` | `always` |
| Install NTPsec | `apt` | one task: `ntpsec=<version>` and `present` with a version, else `ntpsec` and `ntp_pkg_state`; cache kept at 3600 s | `package` |
| Look for the statistics folder | `stat` | only when `ntp_statsdir` is set | `configuration` |
| Create the statistics folder | `file` | only when set and missing; `ntpsec:ntpsec`, `0755` | `configuration` |
| Configure NTPsec | `template` | notifies `restart_ntp` | `configuration` |
| Manage the NTPsec service | `service` | state and enabled from the variables | `service` |

Handler `Restart ntp` restarts `ntpsec` and listens to `restart_ntp`. `defaults/main.yml` changes as
the spec's table says, and `ntp_service_enabled` becomes `true`. The template loses the blocks of
the six removed variables and nothing else. `meta/main.yml` changes as the spec says.

- [ ] **Step 6: See it pass on both machines**

Recreate the containers and run the script again. Expected: exit 0 on both.
Then `ansible-playbook -i tests/inventory tests/test.yml --syntax-check` and
`ansible-lint --strict --profile production`: both exit 0, no `DEPRECATION WARNING`.

- [ ] **Step 7: Revert checks**

Each in a copy of the checkout in the scratch folder and in its own fresh `debian:13` container, so
earlier runs hide nothing. The script must fail at the named check, with that check's reason:

| Broken on purpose | Fails at |
|---|---|
| config written to `/etc/ntp.conf` | 2 |
| `notrap` back in a default restriction | 3 |
| both folder tasks removed | 3 |
| the folder always given to `ntpsec` | 6 |
| the assert removed | 5 |
| `ntp_pkg_version` ignored | 7 |
| the `service` tag removed | 8 |

- [ ] **Step 8: Commit** `Move the role to NTPsec and current Ansible`

### Task 2: The workflow

**Depends on:** Task 1 (runs its script and image)

**Files:** Create `.github/workflows/ci.yml`

- [ ] **Step 1: Write the workflow**

On `pull_request`, `permissions: contents: read`, `runs-on: ubuntu-24.04`, `shell: bash` (which
turns on `pipefail`), checkout pinned to `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1) with
`persist-credentials: false`. The Python packages go in a virtual environment, at the pinned
versions.

| Job | Does |
|---|---|
| `static` | syntax-check, then `ansible-lint --strict --profile production`; fails if either output contains `DEPRECATION WARNING` |
| `converge` | matrix: `ubuntu-24.04` runs `sudo env "PATH=$PATH" tests/converge.sh` on the runner, with the virtual environment first on `PATH`, because sudo resets it; `debian-13` runs the three Docker commands of Task 1. Not fail-fast |

- [ ] **Step 2: Check it before pushing**

`docker run --rm -v <checkout>:/repo:ro -w /repo rhysd/actionlint` is a new dependency, so it is not
used: parse the file with Python's YAML reader, and run each `run:` block of `static` locally.
Prove the warning check by feeding it a line with `[DEPRECATION WARNING]` and seeing it fail.

- [ ] **Step 3: Commit** `Check the role on every pull request`

### Task 3: README and records

**Depends on:** Task 1 (documents its variables)

**Files:** Modify `README.md`

- [ ] **Step 1: Update the README**

Supported systems and Ansible version; the variable list equal to `defaults/main.yml`, `ntp_pools`
included; the AppArmor paths; an "Upgrading from the ntpd version" section with every row of the
spec's change table, the dropped systems, the names that changed, the leftover `/etc/ntp.conf`, and
where to read what NTPsec rejects (`journalctl -u ntpsec`).

- [ ] **Step 2: Check the list against the defaults**

Compare the `ntp_*` names in the README's variable block with the keys of `defaults/main.yml`.
Expected: the same set.

- [ ] **Step 3: Commit** `Document the NTPsec role and how to upgrade`

After the reviews, the last commit sets both records to `Implemented` with the PR's link. The first
CI run on the PR is the only check of AppArmor and of the runner; a failure there is fixed in this
run, with a new pre-merge review.

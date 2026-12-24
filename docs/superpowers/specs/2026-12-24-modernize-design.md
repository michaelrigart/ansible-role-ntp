# ntp role on current Ansible, Ubuntu 24.04 and Debian 13

**Status:** Implemented in https://github.com/michaelrigart/ansible-role-ntp/pull/2
**Sign-off:** Michael, 2026-12-24: "I follow your recommendations"
**Size:** about 230 lines of non-test code (added plus deleted): the role's YAML files, the
template and a new workflow. Rests on a throwaway draft of the role that ran on both systems.

## Summary

- The role installs and configures NTPsec, which replaced `ntp` on Ubuntu 24.04 and Debian 13.
- Done when it applies cleanly twice on both, the daemon runs on the role's config, syntax-check
  and `ansible-lint` pass without deprecation warnings, and GitHub Actions checks this on every PR.
- Michael's choices (2026-12-24): drop Enterprise Linux and Fedora; fail when a setting NTPsec
  removed is still used; also apply the role for real in CI.
- Breaking for users: new package, service and config path, six variables gone, two defaults and
  the accepted `ntp_pkg_state` values changed. The README lists each one.

## Mandate

- **Goal.** The role installs and configures NTPsec correctly on Ubuntu 24.04 and Debian 13, using
  current Ansible (ansible-core 2.21).
- **Done when.**
  1. On both systems a run installs `ntpsec`, the daemon runs with the role's config and logs no
     config errors, and a second run reports `changed=0`.
  2. `ansible-playbook --syntax-check` and `ansible-lint` (production profile) pass with no
     deprecation warnings.
  3. A GitHub Actions workflow runs both checks, and the run of item 1, on every PR.
- **May touch.** Only `michaelrigart/ansible-role-ntp`, on `feat/modernize`. Never `master`.
- **Increments.** One.
- **Dependencies.** CI and tests only: `actions/checkout` v7.0.1 (github.com/actions/checkout,
  pinned by commit), `ansible-core` 2.21.3 and `ansible-lint` 26.11.1 (pypi.org), the
  `debian:13` image (hub.docker.com). The role itself needs no collection.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The CI machine needs special handling (another time daemon, AppArmor, systemd in a container):
     I change the workflow or test, and the role only if the role is wrong.
  2. A lint rule clashes with a public name (variable, tag, handler): I keep the name and exempt
     that line.
  3. A default config line behaves differently on the two systems: I use the form both accept.

## What is wrong today

- `include:` no longer exists, so the role does not parse. `state: installed` is not accepted by
  `apt`, and a bare `and ntp_pkg_version` condition is not boolean, which ansible-core rejects.
- Debian 13 has no `ntp` package. On Ubuntu 24.04 `ntp` is an empty package that pulls in `ntpsec`.
- NTPsec starts with `-c /etc/ntpsec/ntp.conf`. The role writes `/etc/ntp.conf`, which nothing
  reads, so on Ubuntu 24.04 every setting would be ignored without an error.
- `/var/lib/ntp` does not exist, and the AppArmor profile only allows the drift file at
  `/var/lib/ntpsec/ntp.drift`.
- `tests/test.yml` finds the role through the folder name `ansible-role-ntp`, so in any other
  checkout it tests a different copy or none.

## Design

**Tasks.** One `tasks/main.yml` replaces `package.yml`, `service.yml` and `vars/`, since one OS
family is left. In order, with today's tags kept:

| Task | Tag |
|---|---|
| Fail if a removed setting is set, naming it | `always` |
| Install `ntpsec`, or `ntpsec=<ntp_pkg_version>` | `package` |
| Create `ntp_statsdir`, owned by `ntpsec`, when it is set and missing | `configuration` |
| Write `/etc/ntpsec/ntp.conf` (root, 0644), notify the restart | `configuration` |
| Set the state and boot setting of the `ntpsec` service | `service` |

The restart handler keeps answering to `restart_ntp`, so playbooks that notify it still work.
Installing `ntpsec` makes apt remove `chrony` or `systemd-timesyncd`, which conflict with it.

**Variables that change.** Everything not listed keeps its name, default and meaning.

| Variable | Change | Why |
|---|---|---|
| `ntp_pkg_state` | default `present`; `installed` is no longer valid | `apt` dropped it |
| `ntp_pkg_version` | must be an `ntpsec` version | other package |
| `ntp_driftfile` | default `/var/lib/ntpsec/ntp.drift` | directory and AppArmor |
| `ntp_restrict` | defaults lose `notrap` and `nopeer` | NTPsec ignores them and logs it |
| `ntp_statsdir` | the role creates it when it is missing | the package no longer does |
| `ntp_crypto`, `ntp_broadcast`, `ntp_broadcastclient`, `ntp_multicastclient`, `ntp_manycastserver` | removed; the role fails if set | syntax errors in NTPsec |
| `ntp_requestkey` | removed; the role fails if set | does nothing in NTPsec |

A removed variable that is empty or false counts as not set, because that was its default. An
existing `ntp_statsdir` keeps its owner and mode, so a shared folder such as `/var/log` is never
handed to the daemon.

The lines a user puts in `ntp_restrict`, `ntp_filegen`, `ntp_disable` and `ntp_enable` are passed on
unchecked, as today. An old `notrap` or `nopeer` in them is harmless: NTPsec ignores it, because the
feature it blocked is gone. The README points to the daemon's log for lines NTPsec rejects.

**README.** The variable list matches the role (it lacks `ntp_pools` today), the supported systems
are named, and a short upgrade section lists the changes above. It also names the paths the AppArmor
profile allows: `/var/log/ntpsec/` for statistics, `/etc/ntpsec/ntp.keys` for keys and
`/etc/ntpsec/ntp.d/*.conf` for an included file.

**Galaxy metadata.** `galaxy_tags` replaces `categories`; platforms are Ubuntu `noble` and Debian
`trixie`; `min_ansible_version` is `"2.21"`, the only version tested.

## Tests and CI

`tests/roles/ntp` becomes a link to the repository root, so the test playbook always uses its own
checkout. One script applies the test playbook to the machine it runs on and fails unless:

1. the first run succeeds and the second reports `changed=0`, both without a deprecation warning;
2. the service is active, and `ntpq` lists a server that only the test playbook names, which proves
   that the daemon reads the role's file;
3. the daemon's log since the role's restart has no config error, no ignored option and no missing
   statistics directory;
4. `/var/log/ntpsec/`, which the test playbook sets as `ntp_statsdir` and which is absent before
   the run, belongs to `ntpsec` and receives a statistics file. The playbook adds protocol events
   to the statistics, which are written without any network;
5. a run with `ntp_broadcast` set fails with the role's message;
6. a run with `ntp_statsdir` set to an existing folder leaves that folder's owner and mode alone.

The test playbook sets `disable ntp`, so the daemon under test leaves the clock alone: a local
container shares the clock of the machine it runs on. For the few seconds between installation and
the role's restart the packaged config is active and may set the clock to the correct time.

The workflow runs on `pull_request` with read-only permissions, in two jobs. The first runs
syntax-check and lint, and fails on a deprecation warning from either, even when the command itself
succeeds. The second runs the script on Ubuntu 24.04 (the runner itself, which has AppArmor) and on
Debian 13 (a systemd container). Before the PR, the script also runs locally in a Debian 13
container.

## Rejected

- **Port Enterprise Linux and Fedora to NTPsec.** On EL 10 `ntp` is gone and `ntpsec` is only in
  EPEL, with other paths and its own tests. Michael chose to drop them.
- **Switch to chrony.** The variables are `ntpd` syntax, so nearly all of them would break.
- **Keep installing `ntp` on Ubuntu.** It only installs `ntpsec` and does not exist on Debian 13.
- **Ignore removed settings silently.** A host that broadcasts time would just stop doing so.

## Left alone

- `ntp_servers` is written as `pool` lines, not `server`. It works in NTPsec, so it stays.
- With `ntp_service_state: stopped`, a config change still restarts the daemon. It is an old bug,
  outside this goal; the fix is one condition on the handler.

## Risks

- **A host that used the old role.** Its `/etc/ntp.conf` stays behind unused; the README says so.
- **AppArmor blocks a path.** Only the Ubuntu CI job can show this, for the config and the statistics
  folder. The daemon first writes the drift file after an hour, so the test only checks that its
  folder is writable. Other paths are documented, not checked.

## Decisions made without you

1. **Ubuntu is tested on the GitHub runner only, not also in a local container.** The signed text
   asked for a local container of each system, but the mandate's dependencies name only the
   `debian:13` image.
   - Options: use `ubuntu:24.04` anyway, or leave the local Ubuntu run out.
   - Taken: leave it out, because a decision never widens the mandate. The runner is the stronger
     test, a real Ubuntu 24.04 with AppArmor. The cost is that an Ubuntu-only fault shows after the
     PR opens, not before; it is then fixed in the same run.
   - To reverse: allow the image and run the three Docker commands of the plan with it.

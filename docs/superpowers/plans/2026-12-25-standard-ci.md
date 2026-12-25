# Standard CI for the ntp role

> **For agentic workers:** the line's own session does these tasks in order (superpowers:executing-plans);
> they are small and build on each other. Steps use checkboxes for tracking.

**Goal:** the ntp role runs the standard CI on both systems without losing a check, and is ready to
publish from a tag.

**Architecture:** `ci.yml`, `tests/lint.sh` and `.ansible-lint` are copies of those in aliases.
`tests/run.sh <image>` builds a systemd image from `tests/Dockerfile`, starts it and runs
`tests/cases.sh` inside it. `cases.sh` is today's `converge.sh` plus one check.

**Tech stack:** GitHub Actions, bash, Docker, ansible-core 2.21.7, ansible-lint 26.11.1.

**Spec:** `docs/superpowers/specs/2026-12-25-standard-ci-design.md` in
https://github.com/michaelrigart/ansible-role-aliases, step 6, signed in commit
`609a894b6ab9e0be755699931f11b58093425dab`

**Status:** Implemented by the pull request from `feat/standard-ci`; Task 4 runs on that pull request

## Global constraints

- `ci.yml`, `tests/lint.sh` and `.ansible-lint` equal `origin/feat/standard-ci` of aliases byte for byte,
  or its `main` once merged.
- `tests/requirements.txt`: `ansible-core==2.21.7`, `ansible-lint==26.11.1`, `cryptography==50.0.2`. Not
  `ansible`: the role and its tests use only `ansible.builtin`.
- Images `ubuntu:24.04` and `debian:13`.
- `tasks`, `handlers`, `templates` and `defaults` do not change.
- The tests never set the clock of the machine they run on.
- The role tests run on GitHub only, on the pull request. Locally only checks without a container run.
- No comments in the code. Nothing in this plan pushes a tag.

## What is special here

- **AppArmor.** Today's Ubuntu job runs on the runner itself, so ntpd runs inside the AppArmor profile of
  its package. That is the only proof that the profile accepts the role's config and statistics folder
  (`docs/superpowers/specs/2026-12-24-modernize-design.md`, Risks). A container does not load the profile
  by itself: it lacks `apparmor_parser` and the kernel's `securityfs`. So the image gets the `apparmor`
  package, and on Ubuntu in GitHub Actions `cases.sh` mounts `securityfs` before the role installs ntpsec, and
  then requires that ntpd is confined.
- **Only on Ubuntu,** as today. On the first run on GitHub ntpd was confined on Debian 13 too, but the
  runner's Ubuntu kernel with Debian's profile denied it the socket to the log (`family="unix"`), so the
  checks on its log failed. That is the mix of the two systems and not the role.
- **Only in GitHub Actions,** because a loaded profile lives in the kernel of the machine that runs
  Docker, and because Docker on a Mac has no AppArmor. There the check says that it was skipped.
- **The restart.** On the runner, installing ntpsec starts it with the package's own config, so today's
  Ubuntu job passes only when the role restarts it. Docker's images hold `/usr/sbin/policy-rc.d`, which
  stops a package from starting its service: ntpsec would first start after the role wrote its config, and
  a role that forgets the restart would pass. So `tests/Dockerfile` removes that file. It also puts a
  config with only `disable ntp` in place, which apt keeps, so ntpd leaves the clock alone until the role
  has written its own.
- **No new dependency.** `apparmor` and `systemd-sysv` come from the distribution of the official image,
  as every system package in the test images does. Today's Ubuntu job uses the same two: the runner has
  them installed.
- **The time service that ntpsec replaces.** Both images have `systemd-timesyncd`, as today's Debian image
  does. ntpsec replaces `chrony` through the same package conflict (`time-daemon`), so one is enough. It
  does not start in a container, so it never sets the clock.

## Review focus

1. AppArmor is off or the profile is not loaded on Ubuntu in GitHub Actions: `cases.sh` fails (Tasks 2
   and 4).
2. A check fails inside the container: `run.sh` exits non-zero on the host, and `ci` is red (Task 4).
3. `run.sh` fails halfway: its `EXIT` trap removes the container, so the next run starts (Task 2).
4. No image given: usage and a non-zero exit (Task 2).
5. A deprecation warning while the command itself succeeds: `lint.sh` fails (proven in aliases; the file
   is the same).

## Task 1: The shared lint files

**Depends on:** nothing

**Files:** create `tests/lint.sh`, `.ansible-lint`, `tests/requirements.txt`

- [x] **Step 1:** Copy the three files from aliases.
- [x] **Step 2:** `tests/lint.sh` exits 0 with `Profile 'production' was required, and it passed`. With a
  task without a name in `tests/test.yml` it exits non-zero. Restore it.
- [x] **Step 3:** Commit: `Lint with the settings all roles share`

## Task 2: One entry point, both systems in a container

**Depends on:** Task 1 (`tests/requirements.txt`)

**Files:** rename `tests/converge.sh` to `tests/cases.sh` with `git mv`; modify `tests/Dockerfile`; create
`tests/run.sh`

**Interfaces:** produces `tests/run.sh <image>`, run on the host, exit 0 only when every check passes in a
fresh systemd container of that image. Without an image it prints `usage: tests/run.sh <image>` and fails.

- [x] **Step 1:** `tests/Dockerfile` takes the build argument `IMAGE`. It installs today's packages
  plus `apparmor`, and ansible-core in `/venv` with `tests/requirements.txt` as the constraint, so the
  version is pinned in one place. Last, it removes `/usr/sbin/policy-rc.d` and
  writes `disable ntp` to `/etc/ntpsec/ntp.conf`.
- [x] **Step 2:** `tests/run.sh` builds that image, starts it with today's options (`--privileged`,
  `--tmpfs /run`, `--tmpfs /run/lock`, the role read-only at `/role`), runs `/role/tests/cases.sh` with
  `docker exec -e GITHUB_ACTIONS`, and removes the container on every exit. Image and container share
  one name: `ntp-test-` and the image with a `-` for its `:`, as in `ntp-test-ubuntu-24.04`.
- [x] **Step 3:** In `tests/cases.sh`, on Ubuntu when `GITHUB_ACTIONS` is set: before the first run, mount
  `securityfs` at `/sys/kernel/security` and fail unless `aa-enabled` succeeds; once the service is
  active, fail unless `/proc/<MainPID of ntpsec>/attr/current` is `/usr/sbin/ntpd (enforce)`. Otherwise
  print that the AppArmor check is skipped. Every other line stays as it is.
- [x] **Step 4:** Without a container: `bash -n` accepts both scripts, `tests/run.sh` without an argument
  prints the usage and exits non-zero, and the diff between `converge.sh` on `origin/main` and `cases.sh`
  only adds lines.
- [x] **Step 5:** Commit: `Test both systems in a container with systemd`

## Task 3: The workflow and the Galaxy name

**Depends on:** Tasks 1 and 2 (the workflow calls both scripts)

**Files:** modify `.github/workflows/ci.yml`, `README.md`

- [x] **Step 1:** Copy `ci.yml` from aliases. `git hash-object` gives the same id for each of the three
  shared files here and in aliases.
- [x] **Step 2:** `tests/lint.sh` passes. Commit: `Run the standard CI and publish from a version tag`
- [x] **Step 3:** Use `michaelrigart.ntp` in the README's example. `meta/main.yml` already has
  `namespace: michaelrigart`. `MichaelRigart.` appears nowhere in `README.md`, `meta` or `tests`.
- [x] **Step 4:** Commit: `Use the michaelrigart namespace in the example`

## Task 4: On GitHub

**Depends on:** Tasks 1 to 3, the final review and Codex's approval

- [ ] **Step 1:** Push the branch and open the PR, with the table below, a link to the spec and the
  sentence that the role tests ran on GitHub only. `lint`, both `role` jobs and `ci` are green; `publish`
  is skipped. This is the first proof of systemd and AppArmor in a container there. If ntpd cannot be
  confined in a container on the runner, the job is red and the fix stays inside `tests/`.
- [ ] **Step 2:** Push three commits that change only `tests/`, each broken on purpose in one place:
  - expecting `/usr/sbin/ntpd (complain)` must turn the `ubuntu:24.04` job and `ci` red;
  - expecting `root:root` as the owner of the statistics folder must turn both `role` jobs and `ci` red;
  - testing a copy of the role without `notify: restart_ntp` must make both `role` jobs fail on
    `uses_test_server`.

  Then put the branch back on the reviewed head with `--force-with-lease`, and wait for green.
- [ ] **Step 3:** Give the PR its merge state with the hold until aliases `v1.0.0` is published and the
  shared files still match. The hold ends when the `publish` job of that tag is green in aliases, or the
  one of `v1.0.1` if decision 2 of the spec applies, and the three shared files equal those on its `main`.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `tests/test.yml` | `tests/lint.sh`, every playbook in `tests/` |
| `ansible-lint`, strict, profile `production` | the same, plus offline |
| No deprecation warning in either | the same |
| `converge.sh` on Ubuntu 24.04, on the runner itself | `tests/cases.sh` in a systemd container of `ubuntu:24.04` |
| ntpd inside its AppArmor profile, on Ubuntu only and not asserted | the same, now asserted, in GitHub Actions |
| `converge.sh` on Debian 13, in a systemd container | `tests/cases.sh`, the same container |
| ntpsec runs before the role writes its config, so the role has to restart it, on Ubuntu only | the same, on both systems |
| ntpsec replaces the time service already there | `systemd-timesyncd` in both containers |
| On pull requests | the same, and on pushes to `main` and version tags |

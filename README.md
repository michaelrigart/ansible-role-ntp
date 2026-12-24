Ansible NTP Role
================

An ansible role for installing and configuring NTP with [NTPsec](https://www.ntpsec.org), the
daemon that replaced `ntp` in Debian and Ubuntu.

Requirements
------------

- Ubuntu 24.04 or Debian 13
- ansible-core 2.21

Installing `ntpsec` removes `chrony` and `systemd-timesyncd`, because only one time service can be
installed at a time.

Role Variables
--------------

```yaml
ntp_pkg_version: specify the specific ntpsec package version you wish to install
ntp_pkg_state: indicates the package state; Allowed setting: present, latest. When specifying a version, the state will be forced to present. When omitting the version or leaving it empty it will install the package as specified by the state variable
ntp_service_state: indicates the service state; Allowed setting: started, stopped
ntp_service_enabled: indicates if service needs to be enabled on boot; Allowed settings: true, false
ntp_driftfile: location of the drift file
ntp_servers: list of NTP servers to use
ntp_pools: list of NTP pools to use
ntp_restrict: list of NTP restrictions
ntp_includefile: location of a an ntp file that needs to be included
ntp_keys: location of the keys file
ntp_trustedkey: specify the key identifier which are trusted
ntp_controlkey: Specifies the key identifier to use with the ntpq
ntp_statsdir: specify location of statistics files; the role creates the folder when it is missing
ntp_statistics: specify which statistics to enable
ntp_filegen: specify which statistics files to generate
ntp_disable: specify a list to disable various server options
ntp_enable: specify a list to enable various server options
```

View the default vars - defaults/main.yml - for a more detailed example.

The AppArmor profile of the package only lets the daemon use these paths:

- `/var/lib/ntpsec/ntp.drift` for `ntp_driftfile`
- `/var/log/ntpsec/` for `ntp_statsdir`
- `/etc/ntpsec/ntp.keys` for `ntp_keys`
- `/etc/ntpsec/ntp.d/*.conf` for `ntp_includefile`

To use another path, allow it in `/etc/apparmor.d/local/usr.sbin.ntpd` and run
`apparmor_parser -r /etc/apparmor.d/usr.sbin.ntpd`.

The role does not check the lines in `ntp_restrict`, `ntp_filegen`, `ntp_disable` and `ntp_enable`.
`journalctl -u ntpsec` shows the ones the daemon rejects or ignores.

Example Playbook
-------------------------

```yaml
- hosts: servers
  roles:
     - { role: MichaelRigart.ntp, become: true }
```

Upgrading from the ntp package
------------------------------

Earlier versions of this role installed `ntp`. That package is gone from Debian 13, and on Ubuntu
24.04 it only installs `ntpsec`.

- The package and the service are called `ntpsec`, and the config file is `/etc/ntpsec/ntp.conf`.
  The old `/etc/ntp.conf` is no longer used; the role leaves it in place.
- Enterprise Linux and Fedora are no longer supported.
- `ntp_pkg_state: installed` is no longer valid; use `present`, the new default.
- `ntp_pkg_version` has to be a version of `ntpsec`.
- `ntp_driftfile` is `/var/lib/ntpsec/ntp.drift` by default.
- `ntp_restrict` has no `notrap` and `nopeer` in its defaults, because NTPsec ignores them.
- `ntp_statsdir` is created by the role when it is missing. An existing folder keeps its owner, so
  `ntpsec` may not be able to write to the one of the old package, `/var/log/ntpstats/`.
- Paths you set yourself in `ntp_driftfile`, `ntp_statsdir`, `ntp_keys` and `ntp_includefile`, like
  `/etc/ntp.keys`, have to move to the paths listed under Role Variables.
- NTPsec does not support `ntp_crypto`, `ntp_requestkey`, `ntp_broadcast`, `ntp_broadcastclient`,
  `ntp_multicastclient` and `ntp_manycastserver`. The role stops when one of them is set.

License
-------

GPLv3

Author Information
------------------

Michaël Rigart <michael@netronix.be>

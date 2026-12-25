#!/usr/bin/env bash
set -Eeuo pipefail
trap 'echo "FAIL: $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."

log=$(mktemp)
stats=/var/log/ntpsec

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

play() {
  ansible-playbook -i tests/inventory tests/test.yml "$@" 2>&1 | tee "$log"
}

wait_for() {
  local deadline=$((SECONDS + 60))
  until "$@" >/dev/null 2>&1; do
    ((SECONDS < deadline)) || return 1
    sleep 1
  done
}

uses_test_server() {
  ntpq -pn >"$log" 2>&1 && grep -q '192\.0\.2\.1 ' "$log"
}

stats_written() {
  [[ -n $(find "$stats" -type f -size +0) ]]
}

unchanged() {
  grep -Eq 'changed=0 .*failed=0' "$log"
}

ansible-playbook --version
wait_for systemctl list-units || fail "systemd does not answer"

apparmor=false
if [[ -n ${GITHUB_ACTIONS:-} ]] && grep -qx 'ID=ubuntu' /etc/os-release; then
  apparmor=true
  mountpoint -q /sys/kernel/security || mount -t securityfs securityfs /sys/kernel/security
  aa-enabled || fail "AppArmor is off"
fi

[[ ! -e $stats ]] || fail "$stats exists before the first run"
for run in first second; do
  play || fail "the $run run failed"
  ! grep -q 'DEPRECATION WARNING' "$log" || fail "the $run run uses deprecated syntax"
done
unchanged || fail "the second run changed something"

grep -qx 'disable ntp' /etc/ntpsec/ntp.conf || fail "the daemon may move the clock"
systemctl is-active ntpsec || fail "ntpsec is not running"
wait_for uses_test_server || fail "ntpd does not use the server from the test playbook: $(<"$log")"

if $apparmor; then
  profile=$(<"/proc/$(systemctl show -P MainPID ntpsec)/attr/current")
  [[ $profile == '/usr/sbin/ntpd (enforce)' ]] || fail "AppArmor does not confine ntpd: $profile"
else
  echo "Skipped: AppArmor is only checked on Ubuntu in GitHub Actions"
fi

journalctl --no-pager -o cat "_SYSTEMD_INVOCATION_ID=$(systemctl show -P InvocationID ntpsec)" | tee "$log"
grep -q 'parsing file: /etc/ntpsec/ntp.conf' "$log" || fail "the log does not name the config file"
! grep -E "syntax error|ignored|no-op|[Cc]ouldn.t open|failed to open|statistics directory" "$log" ||
  fail "ntpd complains about its config"

drift=$(sed -n 's/^driftfile //p' /etc/ntpsec/ntp.conf)
runuser -u ntpsec -- test -w "$(dirname "$drift")" || fail "ntpsec cannot write $drift"
grep -q "^ *$drift rw,$" /etc/apparmor.d/usr.sbin.ntpd || fail "AppArmor does not allow $drift"

[[ $(stat -c %U:%G "$stats") == ntpsec:ntpsec ]] || fail "$stats does not belong to ntpsec"
wait_for stats_written || fail "ntpd writes no statistics"

! play --tags service -e ntp_broadcast=192.0.2.255 || fail "a removed setting is accepted"
grep -q 'NTPsec does not support ntp_broadcast' "$log" || fail "the removed setting is not named"

existing=$(mktemp -d)
play --tags configuration -e "ntp_statsdir=$existing/new/" || fail "the run with a new folder failed"
[[ $(stat -c %U:%G "$existing/new") == ntpsec:ntpsec ]] || fail "the new folder is not ntpsec's"
chmod 0750 "$existing"
before=$(stat -c %U:%G:%a "$existing")
ln -s "$existing" "$existing-link"
for folder in "$existing/" "$existing-link"; do
  play --tags configuration -e "ntp_statsdir=$folder" || fail "the run with the existing $folder failed"
  grep -qx "statsdir $folder" /etc/ntpsec/ntp.conf || fail "the config does not name $folder"
  [[ $(stat -c %U:%G:%a "$existing") == "$before" ]] || fail "$folder changed owner or mode"
done
touch "$existing-file"
! play --tags configuration -e "ntp_statsdir=$existing-file" || fail "a file is accepted as statistics folder"

play --tags package -e "ntp_pkg_version=$(dpkg-query -W -f '${Version}' ntpsec)" ||
  fail "the installed version is refused"
unchanged || fail "asking for the installed version changed something"
! play --tags package -e ntp_pkg_version=0.0 || fail "ntp_pkg_version is not used"
grep -q 'ntpsec=0.0' "$log" || fail "the refused version is not named"

systemctl stop ntpsec
play --tags service || fail "the run with one tag failed"
systemctl is-active ntpsec || fail "the service tag does not start ntpsec"

echo "All checks passed"

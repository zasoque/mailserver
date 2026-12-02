#!/bin/sh
# Read-only health check for the Zasoque mail stack. Run with sudo for the
# senderauth ownership-map check; it still provides useful launchd checks as
# an unprivileged user.
set -u

failed=0

pass() {
	printf 'PASS  %s\n' "$1"
}

fail() {
	printf 'FAIL  %s\n' "$1" >&2
	failed=1
}

warn() {
	printf 'WARN  %s\n' "$1" >&2
}

launchd_service() {
	label=$1
	if output=$(launchctl print "system/$label" 2>&1); then
		state=$(printf '%s\n' "$output" | sed -n 's/^[[:space:]]*state = \(.*\)$/\1/p' | head -n 1)
		case "$state" in
		running) pass "launchd $label is running" ;;
		*) fail "launchd $label state is ${state:-unknown}" ;;
		esac
	else
		fail "launchd $label is not loaded"
	fi
}

regular_file() {
	path=$1
	description=$2
	if [ -f "$path" ] && [ ! -L "$path" ]; then
		pass "$description exists"
	else
		fail "$description is missing or not a regular file: $path"
	fi
}

printf 'Zasoque mail health check (uid %s)\n' "$(id -u)"

launchd_service org.zasoque.dovecot
launchd_service org.zasoque.dkimsigner
launchd_service org.zasoque.mailadmin.helper
launchd_service org.zasoque.mailadmin.web
launchd_service org.zasoque.senderauth

regular_file /usr/local/libexec/zasoque-senderauth/bin/senderauth 'senderauth binary'

if [ -d /var/log/zasoque-mailadmin ]; then
	pass 'mail-admin log directory exists'
else
	fail 'mail-admin log directory is missing; senderauth cannot create its configured logs'
fi

if [ "$(id -u)" -eq 0 ]; then
	if /usr/sbin/postfix status >/dev/null 2>&1; then
		pass 'Postfix master is running'
	else
		fail 'Postfix master is not running'
	fi
	regular_file /usr/local/var/zasoque-mailadmin/postfix/sender_login 'sender ownership map'
	if /usr/bin/sudo -u _postfix /usr/local/libexec/zasoque-senderauth/bin/senderauth --check-config; then
		pass 'senderauth can read a safe ownership map as _postfix'
	else
		fail 'senderauth cannot read a safe ownership map as _postfix'
	fi
else
	warn 'Run with sudo to verify Postfix and the restricted senderauth map.'
fi

if [ "$failed" -ne 0 ]; then
	printf 'Mail health check failed. See deployment/recover-mail-services.sh.\n' >&2
	exit 1
fi

printf 'Mail health check passed.\n'

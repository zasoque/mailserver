#!/bin/sh
# Allows Roundcube to use the local, loopback-only IMAP listener without TLS.
# Public IMAPS stays on port 993 with TLS and is unaffected.
set -eu

if [ "${1:-}" != "--apply" ] || [ "$#" -ne 1 ]; then
	printf '%s\n' "Usage: sudo deployment/configure-dovecot-loopback-imap.sh --apply" >&2
	exit 64
fi

if [ "$(id -u)" -ne 0 ]; then
	printf '%s\n' 'Run this script with sudo.' >&2
	exit 77
fi

config=${DOVECOT_CONFIG:-/opt/homebrew/etc/dovecot/dovecot.conf}
doveconf=${DOVECONF:-/opt/homebrew/bin/doveconf}

if ! /usr/bin/grep -A6 'inet_listener imap {' "$config" | /usr/bin/grep -Fq 'listen = 127.0.0.1'; then
	printf '%s\n' 'Refusing to allow cleartext authentication: IMAP port 143 is not confirmed loopback-only.' >&2
	exit 1
fi

backup="${config}.before-roundcube-loopback-$(date +%Y%m%d%H%M%S)"
/bin/cp -p "$config" "$backup"

if /usr/bin/grep -q '^auth_allow_cleartext = ' "$config"; then
	/usr/bin/perl -0pi -e 's/^auth_allow_cleartext = .*/auth_allow_cleartext = yes/m' "$config"
else
	/usr/bin/perl -0pi -e 's/(auth_mechanisms = plain login\n)/$1auth_allow_cleartext = yes\n/' "$config"
fi

if ! "$doveconf" -c "$config" -n >/dev/null; then
	/bin/mv "$backup" "$config"
	printf '%s\n' 'Dovecot configuration validation failed; restored the previous configuration.' >&2
	exit 1
fi

/opt/homebrew/bin/brew services restart dovecot
printf '%s\n' "Dovecot loopback IMAP configured. Backup: $backup"

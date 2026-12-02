#!/bin/sh
# Repairs the senderauth deployment and then restarts Postfix. It never edits
# mailbox data or aliases; sender_login is regenerated from their canonical
# sources. Deliberately require --apply so an accidental sudo invocation only
# prints the required action.
set -eu

# launchd and sudo use a minimal PATH, while Homebrew's Go installation lives
# under /opt/homebrew on this host.
PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
export PATH

if [ "${1:-}" != "--apply" ] || [ "$#" -ne 1 ]; then
	echo "Usage: sudo deployment/recover-mail-services.sh --apply" >&2
	echo "This rebuilds senderauth, regenerates sender_login, and starts Postfix." >&2
	exit 64
fi

if [ "$(id -u)" -ne 0 ]; then
	echo "recover-mail-services.sh must be run as root." >&2
	exit 1
fi

script_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
source_root=$(dirname "$script_directory")
senderauth_root=$source_root/senderauth
senderauth_binary=$senderauth_root/build/senderauth

if ! command -v go >/dev/null 2>&1; then
	echo "Go is required to rebuild senderauth." >&2
	exit 1
fi

echo 'Building senderauth...'
(cd "$senderauth_root" && GOCACHE=/tmp/zasoque-senderauth-go-cache go build -trimpath -o "$senderauth_binary" .)

echo 'Staging senderauth and its log files...'
"$script_directory/stage-senderauth.sh" "$senderauth_binary"

echo 'Regenerating the sender ownership map...'
"$script_directory/rebuild-sender-login-map.sh"

echo 'Verifying senderauth as _postfix...'
"$script_directory/verify-senderauth-deployment.sh"

echo 'Restarting senderauth...'
/bin/launchctl kickstart -k system/org.zasoque.senderauth

echo 'Checking and starting Postfix...'
/usr/sbin/postfix check
if postfix_output=$(/usr/sbin/postfix start 2>&1); then
	printf '%s\n' "$postfix_output"
elif printf '%s\n' "$postfix_output" | /usr/bin/grep -Fq 'the Postfix mail system is already running'; then
	echo 'Postfix is already running.'
else
	printf '%s\n' "$postfix_output" >&2
	exit 1
fi

echo 'Recovery completed. Run sudo deployment/mail-health.sh to verify all services.'

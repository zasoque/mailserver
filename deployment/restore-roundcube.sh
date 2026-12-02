#!/bin/sh
# Restores the missing Roundcube application from the locally retained release
# archive. The existing MySQL data directory is intentionally untouched; this
# creates a new local SQLite backend for new sessions and preferences.
set -eu

if [ "${1:-}" != "--apply" ] || [ "$#" -ne 1 ]; then
	echo "Usage: deployment/restore-roundcube.sh --apply" >&2
	exit 64
fi

script_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
archive=${ROUNDCUBE_ARCHIVE:-/Users/Shared/roundcubemail-1.7.3-complete.tar.gz}
target=${ROUNDCUBE_TARGET:-/Users/Shared/roundcube}
template=$script_directory/roundcube-config.inc.php.template

if [ ! -r "$archive" ]; then
	echo "Roundcube archive is missing or unreadable: $archive" >&2
	exit 1
fi
if [ ! -f "$template" ]; then
	echo "Roundcube configuration template is missing: $template" >&2
	exit 1
fi
if [ -e "$target" ]; then
	echo "Refusing to overwrite an existing Roundcube target: $target" >&2
	exit 1
fi
if ! command -v sqlite3 >/dev/null 2>&1 || ! command -v openssl >/dev/null 2>&1; then
	echo "sqlite3 and openssl are required to restore Roundcube." >&2
	exit 1
fi

staging=$(mktemp -d /private/tmp/roundcube-restore.XXXXXX)
cleanup() {
	rm -rf "$staging"
}
trap cleanup EXIT HUP INT TERM

tar -xzf "$archive" -C "$staging"
source=$staging/roundcubemail-1.7.3
if [ ! -f "$source/public_html/index.php" ] || [ ! -f "$source/SQL/sqlite.initial.sql" ]; then
	echo "Roundcube archive has an unexpected layout." >&2
	exit 1
fi

mv "$source" "$target"
install -d -m 0750 "$target/data" "$target/logs" "$target/temp"
sqlite3 "$target/data/roundcube.sqlite" < "$target/SQL/sqlite.initial.sql"
chmod 0640 "$target/data/roundcube.sqlite"

des_key=$(openssl rand -base64 18 | tr -d '\n')
sed "s|__DES_KEY__|$des_key|" "$template" > "$target/config/config.inc.php"
chmod 0640 "$target/config/config.inc.php"

/opt/homebrew/bin/php -l "$target/config/config.inc.php"
echo "Roundcube restored at $target. Caddy does not need a reload for this document-root restore."

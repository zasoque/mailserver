import { describe, expect, test } from 'bun:test';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';

describe('virtual alias deployment scripts', () => {
	test('migration dry-run preserves old and matching new sources', async () => {
		const root = await mkdtemp(path.join(tmpdir(), 'alias-migration-test-'));
		try {
			const oldSource = path.join(root, 'old');
			const newSource = path.join(root, 'new');
			const contents = 'admin@zasoque.org jeonhangyeol@zasoque.org\n';
			await writeFile(oldSource, contents);
			await writeFile(newSource, contents);
			const process = Bun.spawn(
				['sh', path.join(import.meta.dir, 'migrate-virtual-alias-map.sh'), '--dry-run'],
				{
					env: {
						...Bun.env,
						MAILADMIN_ALLOW_NON_ROOT_TEST: '1',
						MAILADMIN_OLD_ALIAS_SOURCE: oldSource,
						MAILADMIN_NEW_ALIAS_SOURCE: newSource
					},
					stdout: 'pipe',
					stderr: 'pipe'
				}
			);
			expect(await process.exited).toBe(0);
			expect(await readFile(oldSource, 'utf8')).toBe(contents);
			expect(await readFile(newSource, 'utf8')).toBe(contents);
		} finally {
			await rm(root, { recursive: true });
		}
	});

	test('migration refuses a differing destination before any write', async () => {
		const root = await mkdtemp(path.join(tmpdir(), 'alias-migration-test-'));
		try {
			const oldSource = path.join(root, 'old');
			const newSource = path.join(root, 'new');
			await writeFile(oldSource, 'old\n');
			await writeFile(newSource, 'different\n');
			const process = Bun.spawn(
				['sh', path.join(import.meta.dir, 'migrate-virtual-alias-map.sh'), '--dry-run'],
				{
					env: {
						...Bun.env,
						MAILADMIN_ALLOW_NON_ROOT_TEST: '1',
						MAILADMIN_OLD_ALIAS_SOURCE: oldSource,
						MAILADMIN_NEW_ALIAS_SOURCE: newSource
					},
					stdout: 'pipe',
					stderr: 'pipe'
				}
			);
			expect(await process.exited).not.toBe(0);
			expect(await readFile(newSource, 'utf8')).toBe('different\n');
		} finally {
			await rm(root, { recursive: true });
		}
	});

	test('staging only creates a source with the explicit fresh-install flag', async () => {
		const script = await readFile(path.join(import.meta.dir, 'stage-helper.sh'), 'utf8');
		expect(script).toContain('--fresh-alias-source');
		expect(script).toContain('&& [ ! -e "$alias_source" ]');
		expect(script).toContain('Preserved existing alias source');
	});
});

describe('mail health and recovery scripts', () => {
	test('health check is read-only and recovery requires an explicit apply flag', async () => {
		const health = await readFile(path.join(import.meta.dir, 'mail-health.sh'), 'utf8');
		const recovery = await readFile(path.join(import.meta.dir, 'recover-mail-services.sh'), 'utf8');

		expect(health).toContain('senderauth can read a safe ownership map as _postfix');
		expect(health).toContain('mail-admin log directory is missing');
		expect(recovery).toContain('"${1:-}" != "--apply"');
		expect(recovery).toContain('stage-senderauth.sh');
		expect(recovery).toContain('rebuild-sender-login-map.sh');
		expect(recovery).toContain('/usr/sbin/postfix check');
		expect(recovery).toContain('the Postfix mail system is already running');
	});

	test('Roundcube restore refuses an existing target and keeps MySQL data untouched', async () => {
		const script = await readFile(path.join(import.meta.dir, 'restore-roundcube.sh'), 'utf8');
		const template = await readFile(
			path.join(import.meta.dir, 'roundcube-config.inc.php.template'),
			'utf8'
		);
		const reconfigure = await readFile(
			path.join(import.meta.dir, 'configure-roundcube-loopback.sh'),
			'utf8'
		);
		const upgrade = await readFile(path.join(import.meta.dir, 'upgrade-roundcube.sh'), 'utf8');

		expect(script).toContain('"${1:-}" != "--apply"');
		expect(script).toContain('Refusing to overwrite an existing Roundcube target');
		expect(script).toContain('sqlite3 "$target/data/roundcube.sqlite"');
		expect(template).toContain("$config['imap_host'] = '127.0.0.1:143'");
		expect(template).not.toContain("'verify_peer_name' => false");
		expect(template).toContain("$config['imap_disabled_caps'] = ['ID']");
		expect(reconfigure).toContain('Refusing to replace a Roundcube configuration');
		expect(
			await readFile(path.join(import.meta.dir, 'configure-dovecot-loopback-imap.sh'), 'utf8')
		).toContain('IMAP port 143 is not confirmed loopback-only.');
		expect(upgrade).toContain('"${1:-}" != "--apply"');
		expect(upgrade).toContain('Roundcube database update failed; restored the previous installation.');
	});
});

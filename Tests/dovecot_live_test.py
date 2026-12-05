"""Live IMAP verification against a disposable, loopback-only Dovecot container.

Run after swift build -c release. Requires docker and an explicit Docker host.
No app accounts or Keychain credentials are read. Container data is disposable.
"""
import argparse
import imaplib
import json
from pathlib import Path
import re
import select
import socket
import socketserver
import subprocess
import tempfile
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parent.parent
USER = 'ackmail-phase0b@example.test'
PASSWORD = 'ackmail-local-fixture-only'


def checked(status, data):
    assert status == 'OK', f'Fixture command failed: {status}'
    return data


class ProxyHandler(socketserver.BaseRequestHandler):
    def handle(self):
        with socket.create_connection(('127.0.0.1', self.server.upstream_port), timeout=10) as upstream:
            peers = {self.request: upstream, upstream: self.request}
            pending = {self.request: b'', upstream: b''}
            rewrite_buffer = b''
            while True:
                ready, _, _ = select.select(list(peers), [], [], 30)
                if not ready:
                    return
                for peer in ready:
                    data = peer.recv(65536)
                    if not data:
                        return
                    pending[peer] += data
                    while b'\r\n' in pending[peer]:
                        line, pending[peer] = pending[peer].split(b'\r\n', 1)
                        # Retain counts only. LOGIN payloads and message data are never logged.
                        with self.server.lock:
                            if peer is upstream:
                                self.server.copyuid += len(re.findall(rb'\[COPYUID [0-9]+ [0-9:,]+ [0-9:,]+\]', line, re.I))
                            elif re.match(rb'\S+ UID SEARCH (?:UID [0-9:* ,]+ )?HEADER Message-ID ', line, re.I):
                                self.server.fallback += 1
                            elif re.match(rb'\S+ UID (?:STORE|MOVE|COPY|EXPUNGE) ', line, re.I):
                                self.server.mutations += 1
                    if peer is upstream and self.server.hide_copyuid:
                        # Synthetic COPYUID omission only; fixture messages are CRLF text.
                        # Keep stream buffering intact until complete lines arrive.
                        rewrite_buffer += data
                        lines = rewrite_buffer.split(b'\r\n')
                        rewrite_buffer = lines.pop()
                        data = b''.join(re.sub(rb'(?i)^(\S+ OK) \[COPYUID [0-9]+ [0-9:,]+ [0-9:,]+\]', rb'\1', line) + b'\r\n' for line in lines)
                    if data:
                        peers[peer].sendall(data)


class Proxy(socketserver.ThreadingTCPServer):
    daemon_threads = True


def run(docker_host, image, variant="default", baseline=None):
    docker = ['docker', '--host', docker_host]
    name = 'ackmail-phase0b-' + uuid.uuid4().hex[:12]
    container = None
    results = []
    try:
        container = subprocess.check_output(docker + [
            'create', '--name', name, '--label', 'ackmail.phase0b.fixture=true',
            '-p', '127.0.0.1::31143', '-e', 'USER_PASSWORD=' + PASSWORD, image,
        ], text=True).strip()
        with tempfile.TemporaryDirectory(prefix='ackmail-dovecot-config-') as config_dir:
            config_path = Path(config_dir) / '99-ackmail.conf'
            configuration = 'auth_allow_cleartext = yes\n'
            if variant in ('no-move', 'neither'):
                assert baseline, 'A captured default capability report is required'
                caps = json.loads(Path(baseline).read_text())['capabilities']
                stripped = {'MOVE'} if variant == 'no-move' else {'MOVE', 'UIDPLUS'}
                caps = [cap for cap in caps if cap.upper() not in stripped]
                assert all(re.fullmatch(r'[A-Za-z0-9=+._-]+', cap) for cap in caps)
                configuration += 'imap_capability = ' + ' '.join(caps) + '\n'
            config_path.write_text(configuration)
            subprocess.run(docker + ['cp', str(config_path), container + ':/etc/dovecot/conf.d/99-ackmail.conf'], check=True)
        subprocess.run(docker + ['start', container], check=True, stdout=subprocess.DEVNULL)
        info = json.loads(subprocess.check_output(docker + ['inspect', container], text=True))[0]
        assert info['Config']['Labels']['ackmail.phase0b.fixture'] == 'true'
        binding = info['NetworkSettings']['Ports']['31143/tcp']
        assert len(binding) == 1 and binding[0]['HostIp'] == '127.0.0.1'
        port = int(binding[0]['HostPort'])
        deadline = time.monotonic() + 30
        while True:
            try:
                client = imaplib.IMAP4('127.0.0.1', port, timeout=5)
                client.login(USER, PASSWORD)
                break
            except (OSError, imaplib.IMAP4.error):
                if time.monotonic() >= deadline:
                    raise
                time.sleep(0.25)
        capabilities = checked(*client.capability())[0].decode().split()
        if variant in ('no-move', 'neither'):
            assert 'MOVE' not in capabilities, capabilities
        if variant == 'neither':
            assert 'UIDPLUS' not in capabilities, capabilities
        version = subprocess.check_output(docker + ['exec', container, 'dovecot', '--version'], text=True).strip()
        image_id = info['Image']

        with client, Proxy(('127.0.0.1', 0), ProxyHandler) as proxy, tempfile.TemporaryDirectory(prefix='ackmail-dovecot-') as directory:
            proxy.upstream_port = port
            proxy.lock = threading.Lock()
            proxy.copyuid = proxy.fallback = proxy.mutations = 0
            proxy.hide_copyuid = variant == "no-copyuid"
            thread = threading.Thread(target=proxy.serve_forever, daemon=True)
            thread.start()
            try:
                prefix = 'AckMailPhase0b-' + uuid.uuid4().hex[:12]

                def create(mailbox):
                    checked(*client.create(mailbox))

                def seed(mailbox):
                    ids = [f'<{prefix}-{i}@example.test>' for i in range(3)]
                    for message_id in ids:
                        raw = f'From: fixture@example.test\r\nTo: {USER}\r\nSubject: Synthetic fixture\r\nMessage-ID: {message_id}\r\n\r\nSynthetic fixture body.\r\n'.encode()
                        checked(*client.append(mailbox, None, None, raw))
                    checked(*client.select(mailbox))
                    validity = int(client.response('UIDVALIDITY')[1][0])
                    uids = [int(uid) for uid in checked(*client.uid('SEARCH', None, 'ALL'))[0].split()]
                    client.unselect()
                    return validity, uids, ids

                def state(mailbox):
                    checked(*client.select(mailbox))
                    matches = checked(*client.uid('SEARCH', None, 'ALL'))[0].split()
                    rows = {}
                    for uid in matches:
                        data = checked(*client.uid('FETCH', uid, '(FLAGS BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])'))
                        flags = re.search(rb'FLAGS \(([^)]*)\)', data[0][0])[1].decode().split()
                        header = data[0][1].decode()
                        message_id = re.search(r'(?im)^Message-ID:\s*(\S+)', header)[1]
                        rows[message_id] = [flag for flag in flags if flag != r'\Recent']
                    client.unselect()
                    return rows

                modes = ('single', 'bulk', 'read', 'undo', 'guard', 'epoch') + (('undo-zero', 'undo-multiple') if variant == 'no-copyuid' else ())
                for mode in modes:
                    source, destination = prefix + '-' + mode, prefix + '-' + mode + '-Archive'
                    create(source)
                    create(destination)
                    validity, uids, ids = seed(source)
                    if mode == 'guard':
                        # Delete/recreate only the mailbox made by this run.
                        checked(*client.delete(source))
                        create(source)
                        new_validity, new_uids, new_ids = seed(source)
                        assert new_validity != validity, 'Dovecot did not change UIDVALIDITY'
                        assert new_uids == uids, 'Fixture must reuse the old UIDs'
                    if mode == 'undo-multiple':
                        seed(destination)
                    before_source, before_destination = state(source), state(destination)
                    supplied_ids = ids if mode != 'undo-zero' else ['<missing@example.test>'] * len(ids)
                    with proxy.lock:
                        before = proxy.copyuid, proxy.fallback, proxy.mutations
                    config = dict(port=proxy.server_address[1], mode=mode, source=source,
                                  destination=destination, validity=validity, uids=uids, messageIDs=supplied_ids, refuseMoves=variant == "neither")
                    config_file = Path(directory) / 'dovecot-fixture.json'
                    config_file.write_text(json.dumps(config))
                    child = subprocess.run([str(ROOT / '.build/release/AckMail'), '--selftest', '--dovecot-fixture', str(config_file)],
                                           capture_output=True, text=True, timeout=45)
                    assert child.returncode == 0, (child.stdout + child.stderr, dict(copyuid=proxy.copyuid, fallback=proxy.fallback, mutations=proxy.mutations))
                    row = json.loads(child.stdout.strip().splitlines()[-1])
                    after_source, after_destination = state(source), state(destination)
                    with proxy.lock:
                        copyuid = proxy.copyuid - before[0]
                        fallback = proxy.fallback - before[1]
                        mutations = proxy.mutations - before[2]
                    if variant == 'neither' and mode in ('single', 'bulk', 'undo'):
                        assert after_source == before_source and after_destination == before_destination
                        assert row['guard_triggered'] and mutations == 0
                    elif mode in ('undo-zero', 'undo-multiple'):
                        assert set(after_source) == set(ids[1:])
                        assert set(after_destination) == ({ids[0]} if mode == 'undo-zero' else set(ids))
                        assert row['guard_triggered'] and mutations == 1 and fallback > 0
                    elif mode == 'single':
                        assert set(after_source) == set(ids[1:]) and set(after_destination) == {ids[0]}
                    elif mode == 'bulk':
                        assert not after_source and set(after_destination) == set(ids)
                    elif mode == 'read':
                        assert set(after_source) == set(ids) and not after_destination
                        assert '\\Seen' in after_source[ids[0]]
                    else:
                        assert after_source == before_source and after_destination == before_destination
                    if mode in ('guard', 'epoch'):
                        assert row['guard_triggered'] and mutations == 0
                    row.update(copyuid_responses=copyuid, copyuid_hidden=proxy.hide_copyuid, fallback_searches=fallback, mutation_commands=mutations)
                    results.append(row)
                    print(json.dumps(row, sort_keys=True), flush=True)
            finally:
                proxy.shutdown()
                thread.join()
        return dict(provider='Local Dovecot container', variant=variant, version=version, image_id=image_id,
                    capabilities=capabilities, results=results)
    finally:
        if container:
            subprocess.run(docker + ['rm', '-f', container], check=True, stdout=subprocess.DEVNULL)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--docker-host', required=True)
    parser.add_argument('--image', default='dovecot/dovecot@sha256:6b9904b24238f93539a54e409a0b93afe19fe03775844102a17b45a79e2d4ff5')
    parser.add_argument('--output', required=True)
    parser.add_argument('--variant', choices=('default', 'no-move', 'neither', 'no-copyuid'), default='default')
    parser.add_argument('--baseline')
    args = parser.parse_args()
    report = run(args.docker_host, args.image, args.variant, args.baseline)
    Path(args.output).write_text(json.dumps(report, indent=2) + '\n')

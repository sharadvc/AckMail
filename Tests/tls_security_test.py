"""TLS default-rejection and per-account consent regression."""
from pathlib import Path
import socket
import ssl
import subprocess
import tempfile
import threading

root = Path(__file__).resolve().parent.parent
models = (root / 'Sources/Boop/Models.swift').read_text()
assert 'insecureTLSConsent' in models, 'Insecure TLS lacks per-account explicit consent'
assert 'TLSCertificatePolicy' in (root / 'Sources/Boop/Conn.swift').read_text()
assert '--tls-probe' in (root / 'Sources/Boop/SelfTest.swift').read_text()

subprocess.run(['.build/release/AckMail', '--selftest', '--tls-consent-test'], cwd=root, check=True, timeout=10)

def openssl(*args):
    subprocess.run(['/usr/bin/openssl', *args], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

with tempfile.TemporaryDirectory(prefix='ackmail-tls-') as directory:
    base = Path(directory)
    (base/'root.conf').write_text('[req]\ndistinguished_name=dn\nx509_extensions=ca\n[dn]\n[ca]\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\n')
    openssl('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', str(base/'ca.key'),
            '-config', str(base/'root.conf'), '-out', str(base/'ca.pem'), '-days', '30', '-subj', '/CN=AckMail Fixture CA')
    for name, hostname, days in [('valid', 'localhost', '1'), ('wrong', 'wrong.invalid', '1'), ('expired', 'localhost', '1')]:
        openssl('req', '-newkey', 'rsa:2048', '-nodes', '-keyout', str(base/(name+'.key')),
                '-out', str(base/(name+'.csr')), '-subj', '/CN='+hostname)
        (base/'extensions').write_text('subjectAltName=DNS:'+hostname+'\nbasicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n')
        if name == 'expired':
            (base/'index.txt').write_text('')
            (base/'serial').write_text('01\n')
            (base/'ca.conf').write_text(f'''[ca]
default_ca=fixture
[fixture]
database={base}/index.txt
serial={base}/serial
new_certs_dir={base}
certificate={base}/ca.pem
private_key={base}/ca.key
default_md=sha256
policy=policy
x509_extensions=leaf
[policy]
commonName=supplied
[leaf]
subjectAltName=DNS:localhost
basicConstraints=CA:FALSE
''')
            openssl('ca', '-batch', '-config', str(base/'ca.conf'), '-in', str(base/'expired.csr'),
                    '-out', str(base/'expired.pem'), '-startdate', '200101000000Z', '-enddate', '200102000000Z')
        else:
            openssl('x509', '-req', '-in', str(base/(name+'.csr')), '-CA', str(base/'ca.pem'),
                '-CAkey', str(base/'ca.key'), '-CAcreateserial', '-out', str(base/(name+'.pem')),
                '-days', days, '-extfile', str(base/'extensions'))
        openssl('x509', '-in', str(base/(name+'.pem')), '-outform', 'DER', '-out', str(base/(name+'.der')))
    openssl('x509', '-in', str(base/'ca.pem'), '-outform', 'DER', '-out', str(base/'ca.der'))
    driver = base/'tls-policy'
    subprocess.run(['swiftc', 'Sources/Boop/TLSCertificatePolicy.swift', 'Tests/tls_policy_driver.swift',
                    '-o', str(driver)], cwd=root, check=True, timeout=60)
    subprocess.run([str(driver), str(base)], check=True, timeout=10)
    for name in ('ca', 'wrong', 'expired'):
        server = socket.socket()
        server.bind(('127.0.0.1', 0))
        server.listen(1)
        port = server.getsockname()[1]
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(str(base/(name+'.pem')), str(base/(name+'.key')))
        accepted = threading.Event()
        failures = []
        def serve():
            try:
                connection, _ = server.accept()
                accepted.set()
                connection.settimeout(5)
                try:
                    with context.wrap_socket(connection, server_side=True) as tls:
                        tls.sendall(b'* OK TLS fixture\r\n')
                except ssl.SSLError as error:
                    failures.append(error.reason)
                    connection.close()
                except OSError:
                    connection.close()
            finally:
                server.close()
        thread = threading.Thread(target=serve, daemon=True)
        thread.start()
        subprocess.run(['.build/release/AckMail', '--selftest', '--tls-probe', str(port)],
                       cwd=root, check=True, timeout=10)
        thread.join(6)
        assert not thread.is_alive(), 'TLS fixture did not shut down'
        assert accepted.is_set(), 'Client never reached the TLS fixture'
        assert any('ALERT' in reason or reason == 'UNEXPECTED_EOF_WHILE_READING' for reason in failures), failures
print('Default TLS rejects untrusted, wrong-hostname and expired certificates; isolated trust-policy cases passed')

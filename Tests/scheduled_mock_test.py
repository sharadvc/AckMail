"""Exercise scheduled sends against a loopback SMTP fixture; never contacts a provider."""
from email import policy
from email.parser import BytesParser
import socket
import subprocess
import threading

server = socket.socket()
server.bind(('127.0.0.1', 0))
server.listen(4)
server.settimeout(20)
port = server.getsockname()[1]
submissions = []
errors = []


def serve():
    try:
        for attempt in range(2):
            client, _ = server.accept()
            client.settimeout(15)
            with client, client.makefile('rwb', buffering=0) as stream:
                stream.write(b'220 fixture ready\r\n')
                while True:
                    line = stream.readline()
                    if not line:
                        break
                    if line.startswith(b'EHLO'):
                        stream.write(b'250 fixture\r\n')
                    elif line.startswith(b'AUTH'):
                        stream.write(b'235 authenticated\r\n')
                    elif line.startswith((b'MAIL FROM:', b'RCPT TO:')):
                        stream.write(b'250 accepted\r\n')
                    elif line == b'DATA\r\n':
                        stream.write(b'354 send data\r\n')
                        body = bytearray()
                        while True:
                            part = stream.readline()
                            if not part:
                                raise AssertionError('SMTP body ended without terminator')
                            if part == b'.\r\n':
                                break
                            body.extend(part)
                        submissions.append(bytes(body))
                        stream.write(b'250 queued\r\n' if attempt == 0 else b'451 temporary failure\r\n')
                    elif line.startswith(b'QUIT'):
                        stream.write(b'221 bye\r\n')
                        break
                    else:
                        raise AssertionError('Unexpected SMTP command')
    except Exception as error:
        errors.append(error)
    finally:
        server.close()


worker = threading.Thread(target=serve, daemon=True)
worker.start()
result = subprocess.run(['.build/release/AckMail', '--queuetest', str(port)], capture_output=True, text=True, timeout=40)
worker.join(2)
assert result.returncode == 0, result.stdout + result.stderr
assert not errors, errors
assert len(submissions) == 2, len(submissions)
for raw in submissions:
    message = BytesParser(policy=policy.default).parsebytes(raw)
    assert any(part.get_content_type() == 'text/plain' and 'Queue fixture' in part.get_content() for part in message.walk())
print(result.stdout.strip())

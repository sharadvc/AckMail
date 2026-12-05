import socket,threading,subprocess

def exercise(native, fail=False, missing=False, precap=False, validity=7, changed=False, unknown=False):
    server=socket.socket(); server.bind(('127.0.0.1',0)); server.listen(4); port=server.getsockname()[1]; commands=[]
    def serve():
        for _ in range(3 if changed else 1 if missing else 2):
            client,_=server.accept()
            with client, client.makefile('rwb', buffering=0) as f:
                f.write(b'* OK Mock ready\r\n')
                while True:
                    line=f.readline().decode().strip()
                    if not line: break
                    tag,cmd=line.split(' ',1); commands.append(cmd)
                    if cmd.startswith('SELECT ') and validity is not None:
                        f.write(f'* OK [UIDVALIDITY {validity}] generation\r\n'.encode())
                    if cmd=='UID SEARCH UID 1': f.write(('* SEARCH'+('' if missing else ' 1')+'\r\n').encode())
                    if cmd=='CAPABILITY': f.write(('* CAPABILITY IMAP4rev1 UIDPLUS'+(' MOVE' if native else '')+'\r\n').encode())
                    reply = ' NO failed' if fail and cmd.startswith(('UID MOVE 2,3 ', 'UID COPY 2,3 ')) else ' OK done'
                    if precap and cmd.startswith('LOGIN '):
                        reply = ' OK [CAPABILITY IMAP4rev1 UIDPLUS' + (' MOVE' if native else '') + '] authenticated'
                    f.write((tag+reply+'\r\n').encode())
                    if cmd=='LOGOUT': break
        server.close()
    t=threading.Thread(target=serve,daemon=True);t.start()
    p=subprocess.run(['.build/release/AckMail','--selftest','--movetest',str(port)]+(['--movefail'] if fail else [])+(['--movemissing'] if missing else [])+(['--movevaliditytest'] if changed else [])+(['--unknown-generation'] if unknown else []),capture_output=True,text=True,timeout=20)
    t.join(2)
    assert p.returncode==0, p.stderr
    if changed:
        assert sum(x.startswith('SELECT ') for x in commands) == 3, commands
        assert not any(x.startswith(('UID MOVE ', 'UID COPY ', 'UID STORE ', 'UID EXPUNGE ')) for x in commands), commands
        print(f'UIDVALIDITY {validity!r} blocked all mutations')
        return
    if missing:
        assert not any(x.startswith(('UID MOVE ', 'UID COPY ')) for x in commands), commands
        print('missing message rejected')
        return
    if precap: assert not any(x == 'CAPABILITY' for x in commands), commands
    assert sum(x.startswith('UID MOVE ') for x in commands)==(2 if native else 0),commands
    assert sum(x.startswith('UID COPY ') for x in commands)==(0 if native else 2),commands
    assert sum(x.startswith('UID EXPUNGE ') for x in commands)==(0 if native else (1 if fail else 2)),commands
    print(('native MOVE' if native else 'UIDPLUS fallback')+(' failure' if fail else '')+' passed')
exercise(True, changed=True, unknown=True)
exercise(True, validity=8, changed=True)
exercise(False, validity=None, changed=True)
exercise(True)
exercise(False)
exercise(True,True)
exercise(False,True)
exercise(True,missing=True)
exercise(True,precap=True)
exercise(False,precap=True)

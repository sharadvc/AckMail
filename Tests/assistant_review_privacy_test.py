from pathlib import Path
import socket,subprocess,time
root=Path(__file__).resolve().parents[1]
with socket.socket() as probe: probe.bind(('127.0.0.1',11441))
fixture=subprocess.Popen(['python3','-B',str(root/'Tests/backfill_mock.py')],stdout=subprocess.DEVNULL)
try:
 for _ in range(100):
  try:
   with socket.create_connection(('127.0.0.1',11441),timeout=.2): break
  except OSError: time.sleep(.02)
 else: raise RuntimeError('Fixture startup failed')
 subprocess.run([str(root/'.build/debug/AckMail'),'--reviewtest'],check=True,timeout=90)
finally:
 fixture.terminate();fixture.wait(timeout=5)

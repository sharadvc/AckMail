"""Run debug-only AckAI scripted tasks against an ephemeral fixture mailbox."""
from pathlib import Path
import os
import argparse
import subprocess
import threading
from ackai_benchmark_server import Server, Handler
parser=argparse.ArgumentParser()
parser.add_argument('--iterations',type=int,default=10)
parser.add_argument('--output',type=Path,required=True)
parser.add_argument("--routing", choices=["on","off"], default="off")
args=parser.parse_args()
live=os.environ.get("BOOP_ACKAI_LIVE_BENCH")=="1"
if live and args.iterations<30: parser.error("Live runs require at least 30 iterations")
root=Path(__file__).resolve().parents[1]
if not 1<=args.iterations<=100 or args.output.exists(): parser.error('Use 1-100 iterations and a new output file')
with Server(('127.0.0.1',0),Handler) as server:
    thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
    try:
        subprocess.run([str(root/'.build/debug/AckMail'),'--ackai-bench',str(args.iterations),str(server.server_address[1]),str(args.output.resolve()),"-ackmail.aiSmallPlanning","YES" if args.routing=="on" else "NO"] + (["-ackmail.aiDailyCostCapUSD","5"] if live else []),cwd=root,check=True,timeout=7200 if live else 600)
    finally: server.shutdown();thread.join(timeout=5)

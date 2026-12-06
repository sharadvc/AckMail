from pathlib import Path
import argparse, json, subprocess, threading
from ackai_benchmark_server import Server, Handler
parser=argparse.ArgumentParser()
parser.add_argument('--iterations',type=int,default=10)
parser.add_argument('--output',type=Path,required=True)
args=parser.parse_args()
root=Path(__file__).resolve().parents[1]
if not 1<=args.iterations<=100 or args.output.exists(): parser.error('Use 1-100 iterations and a new output')
with Server(('127.0.0.1',0),Handler) as server:
    threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        subprocess.run([str(root/'.build/debug/AckMail'),'--ackai-search-bench',str(args.iterations),str(server.server_address[1]),str(args.output.resolve())],cwd=root,check=True,timeout=600)
    finally: server.shutdown()

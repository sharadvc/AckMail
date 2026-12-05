#!/usr/bin/env python3
"""Local ACP fixture: never connects to an AI provider."""
import json
import os
import sys
import time

selected_model = None
for line in sys.stdin:
    message = json.loads(line)
    method = message.get('method')
    request_id = message.get('id')
    if method == 'initialize':
        result = {}
    elif method == 'session/new':
        result = {'sessionId': 'current'}
    elif method == 'session/set_model':
        if message['params']['modelId'] == 'unavailable':
            print(json.dumps({'jsonrpc': '2.0', 'id': request_id,
                              'error': {'code': -32602, 'message': 'rejected by fixture'}}), flush=True)
            continue
        selected_model = message['params']['modelId']
        result = {}
    elif method == 'session/prompt':
        if selected_model == 'slow':
            ready = os.environ.get('ACKMAIL_ACP_TEST_READY')
            if ready:
                with open(ready, 'w', encoding='utf-8') as marker:
                    marker.write('ready')
            time.sleep(20)
        chunks = [('previous', 'private previous response'), ('current', 'current response')]
        if selected_model == 'oversize':
            chunks = [('current', 'x' * (2 * 1024 * 1024 + 1))]
        for session, text in chunks:
            print(json.dumps({'jsonrpc': '2.0', 'method': 'session/update',
                              'params': {'sessionId': session, 'update': {'sessionUpdate': 'agent_message_chunk',
                                         'content': {'type': 'text', 'text': text}}}}), flush=True)
        result = {'stopReason': 'end_turn'}
    elif method == 'session/close':
        result = {}
    else:
        continue
    print(json.dumps({'jsonrpc': '2.0', 'id': request_id, 'result': result}), flush=True)

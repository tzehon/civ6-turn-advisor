"""stdio MCP server. Tools can read only the companion's current decision packet."""
import json
from pathlib import Path
import sys

TOOLS = {
    'campaign_view': ('Read the human-visible state, observations and saved strategy.', {}),
    'legal_choices': ('Read all legal candidate IDs, titles and supporting evidence.', {}),
    'shown_list': ('Read the exact ranked list attached to the current chat question.', {}),
}
def dispatch(msg, path):
    method = msg.get('method')
    if method == 'initialize':
        return {'protocolVersion':msg['params']['protocolVersion'], 'capabilities':{'tools':{}},
                'serverInfo':{'name':'turn-advisor','version':'1.0'}}
    if method == 'ping':
        return {}
    if method == 'tools/list':
        return {'tools':[{'name':key,'description':item[0],
            'inputSchema':{'type':'object','properties':{},'additionalProperties':False},
            'annotations':{'readOnlyHint':True,'destructiveHint':False,'openWorldHint':False}}
            for key,item in TOOLS.items()]}
    if method == 'tools/call':
        p = msg['params']
        if p.get('name') not in TOOLS or p.get('arguments',{}):
            raise ValueError('Unknown tool or unexpected arguments')
        packet = json.loads(path.read_text())
        return {'content':[{'type':'text','text':json.dumps(packet[p['name']],ensure_ascii=False)}]}
    raise KeyError(method)

def main():
    path = Path(sys.argv[1])
    for line in sys.stdin:
        msg = json.loads(line)
        if 'id' not in msg:
            continue
        res = {'jsonrpc':'2.0','id':msg['id']}
        try:
            res['result'] = dispatch(msg,path)
        except (KeyError,ValueError,OSError) as exc:
            res['error'] = {'code':-32601 if isinstance(exc, KeyError) else -32602,'message':str(exc)}
        print(json.dumps(res),flush=True)

if __name__ == '__main__':
    main()

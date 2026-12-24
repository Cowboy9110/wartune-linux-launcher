"""Local HTTP relay for Wartune in the Linux standalone Flash player.
- /path              -> https://<game server>/path
- /__h/<host>/path   -> https://<host>/path   (7Road CDNs, etc.)
https://*.7road.net addresses found in text files are rewritten to point at the relay,
so the game only ever sees one origin (no Flash security error).
Every request is logged (user/key/pwd/cn parameters masked).
Usage: wt-proxy.py https://<game-server>.7road.net 8766 relay.log [ready-file]
The ready file is created once the relay holds the port.
"""
import http.server, re, sys, urllib.request, urllib.error, ssl

UPSTREAM = sys.argv[1].rstrip('/')
PORT = int(sys.argv[2])
LOG = open(sys.argv[3], 'a', buffering=1)
SELF = 'http://127.0.0.1:%d' % PORT
ctx = ssl.create_default_context()
HOP = {'connection', 'keep-alive', 'transfer-encoding', 'content-encoding', 'content-length',
       'strict-transport-security', 'alt-svc'}
TEXT = ('xml', 'text', 'json', 'javascript')
RW = re.compile(rb'https?://([a-z0-9.-]+\.7road\.net)(?::\d+)?/?', re.I)
POLICY = (b'<?xml version="1.0"?><cross-domain-policy>'
          b'<allow-access-from domain="*" secure="false"/></cross-domain-policy>')


def scrub(p):
    return re.sub(r'(user|key|pwd|cn)=[^&]*', r'\1=X', p)


def rewrite(data):
    def sub(m):
        host = m.group(1).decode().lower()
        if UPSTREAM.endswith('//' + host):
            return (SELF + '/').encode()
        return ('%s/__h/%s/' % (SELF, host)).encode()
    return RW.sub(sub, data)


class H(http.server.BaseHTTPRequestHandler):
    def _go(self, body=None):
        if self.path.split('?')[0].endswith('/crossdomain.xml'):
            return self._send(200, POLICY, {'Content-Type': 'text/xml'})
        m = re.match(r'^/__h/([a-z0-9.-]+\.7road\.net)(/.*)$', self.path, re.I)
        url = ('https://%s%s' % (m.group(1), m.group(2))) if m else UPSTREAM + self.path
        hdr = {k: v for k, v in self.headers.items()
               if k.lower() not in HOP | {'host', 'accept-encoding', 'referer'}}
        req = urllib.request.Request(url, data=body, headers=hdr, method=self.command)
        try:
            r = urllib.request.urlopen(req, context=ctx, timeout=60)
            code, data, rh = r.status, r.read(), r.headers
        except urllib.error.HTTPError as e:
            code, data, rh = e.code, e.read(), e.headers
        except Exception as e:
            LOG.write('%s %s -> ERROR %r\n' % (self.command, scrub(self.path), e))
            return self.send_error(502)
        ctype = rh.get('Content-Type', '')
        if any(t in ctype for t in TEXT) or url.split('?')[0].endswith(('.xml', '.txt', '.json')):
            data = rewrite(data)
        LOG.write('%s %s -> %d (%d bytes)\n' % (self.command, scrub(url), code, len(data)))
        self._send(code, data, {k: v for k, v in rh.items() if k.lower() not in HOP})

    def _send(self, code, data, headers):
        self.send_response(code)
        for k, v in headers.items():
            self.send_header(k, v)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self): self._go()
    def do_POST(self): self._go(self.rfile.read(int(self.headers.get('Content-Length', 0) or 0)))
    def log_message(self, *a): pass


server = http.server.ThreadingHTTPServer(('127.0.0.1', PORT), H)
if len(sys.argv) > 4:
    open(sys.argv[4], 'w').close()
server.serve_forever()

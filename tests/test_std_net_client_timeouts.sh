#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_net_client_timeouts.XXXXXX)"
SERVER_PID=""
trap 'test -z "$SERVER_PID" || kill "$SERVER_PID" 2>/dev/null || true; rm -rf "$TMP"' EXIT

cat > "$TMP/fixture.py" <<'PY'
import socketserver, socket, threading, sys, time, os
logdir=sys.argv[1]
class H(socketserver.BaseRequestHandler):
 tls_count=0
 def handle(self):
  self.request.settimeout(10)
  data=self.request.recv(4096)
  if not data: return
  if data[:1] == b'\x16':
   H.tls_count += 1
   if H.tls_count == 1:
    time.sleep(.35); return
   self.request.sendall(b'\x16\x03\x04'); return
  while b'\r\n\r\n' not in data:
   x=self.request.recv(4096)
   if not x: return
   data+=x
  if data.startswith(b'CONNECT '):
   time.sleep(.35); return
  path=data.split(b' ',2)[1]
  agents=[line.split(b':',1)[1].strip() for line in data.split(b'\r\n')[1:] if line.lower().startswith(b'user-agent:')]
  assert len(agents)==1, agents
  ua=agents[0]
  open(os.path.join(logdir,'ua'),'ab').write(path+b'='+ua+b'\n')
  if path==b'/idle':
   time.sleep(.35); return
  if path==b'/redirect':
   time.sleep(.12)
   self.request.sendall(b'HTTP/1.1 302 Found\r\nLocation: /slow\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'); return
  if path==b'/slow':
   time.sleep(.14)
   self.request.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'); return
  if path==b'/drip':
   self.request.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\na')
   try:
    for part in b'bcdef':
     time.sleep(.045); self.request.sendall(bytes([part]))
   except (BrokenPipeError, ConnectionResetError): pass
   return
  if path==b'/status':
   self.request.sendall(b'HTTP/1.1 403 Forbidden\r\nContent-Length: 11\r\nConnection: close\r\n\r\nDENIED BODY'); return
  self.request.sendall(b'HTTP/1.1 302 Found\r\nLocation: /idle\r\nContent-Length: 0\r\nConnection: close\r\n\r\n')
class S(socketserver.ThreadingTCPServer): allow_reuse_address=True
s=S(('127.0.0.1',0),H)
open(os.path.join(logdir,'port'),'w').write(str(s.server_address[1]))
s.serve_forever()
PY
python3 "$TMP/fixture.py" "$TMP" & SERVER_PID=$!
for _ in $(seq 1 100); do test -s "$TMP/port" && break; sleep .02; done
PORT="$(cat "$TMP/port")"

cat > "$TMP/run.hydro" <<HYDRO
module_version 1, 0, 0
import "std/net/client.hydro" as client
import "std/net/tls.hydro" as tls
export struct E2EState
 scratch: client.FetchScratch
 body: [128]u8
 hdr: [2048]u8
end
region text
function eq(a: *const u8, b: *const u8, n: usize): bool
 local i: usize=0
 while i<n do if a[i] ~= b[i] then return false end; i += 1 end
 return true
end
function run_url(st: *E2EState, path: *const u8, plen: usize, idle: u32, total: u32, agent: *const u8, alen: usize, secure: bool, proxy: bool): (i64, u32)
 local url: [160]u8
 local base: *const u8 = "http://127.0.0.1:$PORT"
 local proxy_base: *const u8 = "http://127.0.0.1:$PORT"
 local bl: usize = $((17 + ${#PORT}))
 if secure then base="https://127.0.0.1:$PORT"; bl+=1 end
 local i: usize=0
 while i<bl do url[i]=base[i]; i+=1 end
 local j: usize=0
 while j<plen do url[bl+j]=path[j]; j+=1 end
 local req: client.FetchReq
 client.req_default(&req)
 req.url=&url[0]; req.url_len=bl+plen
 if proxy then req.proxy_url=proxy_base; req.proxy_url_len=$((17 + ${#PORT})) end
 req.idle_timeout_ms=idle; req.timeout_ms=total; req.connect_timeout_ms=300
 if proxy then req.connect_timeout_ms=40 end
 local tcfg: tls.TlsConfig
 if secure then
  tls.config_default(&tcfg)
  tcfg.verify_flags=tls.VERIFY_INSECURE_NO_VERIFY
  req.tls_cfg=&tcfg
 end
 local h: [1]client.HeaderKV
 if agent ~= (0 as *const u8) then
  h[0].name="uSER-aGENT"; h[0].name_len=10; h[0].val=agent; h[0].val_len=alen
  req.headers=&h[0]; req.header_count=1
 end
 local resp: client.FetchResp
 resp.body_buf=&st.body[0]; resp.body_cap=128; resp.hdr_buf=&st.hdr[0]; resp.hdr_cap=2048
 local rc: i64=client.fetch(&req,&resp,&st.scratch)
 return rc, resp.status
end
export function run_e2e(st: *E2EState): i64
 local rc, status = run_url(st,"/status",7,150,1000,0 as *const u8,0,false,false)
 if rc ~= 0 or status ~= 403 then return 1 end
 if not eq(&st.body[0],"DENIED BODY",11) then return 2 end
 local rc2, status2 = run_url(st,"/idle",5,80,500,0 as *const u8,0,false,false)
 if rc2 ~= client.ERR_IDLE_TIMEOUT then return 3 end
 local rc3, status3 = run_url(st,"/drip",5,110,175,0 as *const u8,0,false,false)
 if rc3 ~= client.ERR_TOTAL_TIMEOUT then return 4 end
 local rc_tls, status_tls = run_url(st,"/tls-stall",10,80,500,0 as *const u8,0,true,false)
 if rc_tls ~= client.ERR_IDLE_TIMEOUT then return 5 end
 local rc_trunc, status_trunc = run_url(st,"/tls-trunc",10,200,1000,0 as *const u8,0,true,false)
 if rc_trunc ~= client.ERR_TLS then return 8 end
 local rc_proxy, status_proxy = run_url(st,"/tls-stall",10,220,800,0 as *const u8,0,true,true)
 if rc_proxy ~= client.ERR_CONNECT_TIMEOUT then return 6 end
 local rc4, status4 = run_url(st,"/status",7,150,1000,"Agent-Override",14,false,false)
 if rc4 ~= 0 or status4 ~= 403 then return 7 end
 local rc5, status5 = run_url(st,"/redirect",9,500,210,"Agent-Override",14,false,false)
 if rc5 ~= client.ERR_TOTAL_TIMEOUT then return 9 end
 return 0
end
end
HYDRO
"${HYDRO:-./hydro}" compile --reproducible "$TMP/run.hydro" -o "$TMP/client_e2e.asm"
cp tests/fixtures/net/client.asm "$TMP/main.asm"
"$SAPPHIRE" build --target sysv_x64 "$TMP/main.asm" -o "$TMP/run"
chmod +x "$TMP/run"
timeout 12 "$TMP/run"
grep -q '^/status=Sapphire$' "$TMP/ua"
grep -q '^/status=Agent-Override$' "$TMP/ua"
grep -q '^/idle=Sapphire$' "$TMP/ua"
grep -q '^/slow=Agent-Override$' "$TMP/ua"
echo 'PASS: loopback idle/total/status/body/default-UA/override-UA'

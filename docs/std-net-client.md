# Network client deadlines and HTTP identity

`std/net/client.hydro` provides finite limits on every `fetch` from the first connection attempt through redirects, TLS version retries, and the final response body.

## `FetchReq` fields

- `connect_timeout_ms` (default `5000`): maximum time for each DNS/connect attempt, including a proxy tunnel or TCP connect. A nonzero value overrides the default.
- `idle_timeout_ms` (default `5000`): rolling maximum time without I/O progress. HTTP/1, HTTP/2 and TLS reset the interval as data is transferred. QUIC tracks incoming traffic so retransmissions cannot hide an unresponsive peer.
- `timeout_ms` (default `30000`): absolute total deadline shared by the complete fetch, all redirects, and protocol/version retries. Zero selects the finite default.

`req_default` initializes all three fields. The request layout changes from 112 to 120 bytes; existing `timeout_ms` remains at offset 108 for source-level field compatibility, but callers embedding a raw C layout must add the two new `u32` fields and recompile. `TlsConn` also grows from 87808 to 87824 bytes to store the inherited idle interval and absolute total deadline.

Timeout results are distinct:

- `ERR_CONNECT_TIMEOUT = -12`
- `ERR_IDLE_TIMEOUT = -13`
- `ERR_TOTAL_TIMEOUT = -14`

`ERR_TIMEOUT = -10` remains available as a legacy constant. New code should use `ERR_TOTAL_TIMEOUT`.

## HTTP User-Agent and status responses

The client adds `User-Agent: Sapphire` unless the request already contains a case-insensitive `User-Agent` header. Set that header in `FetchReq.headers` to override it for every negotiated HTTP version and redirect hop. `std/net/http.asm`'s legacy `build_request` uses the same default identity.

A completed HTTP error response is still a normal `fetch` result (`OK`) with `FetchResp.status` set. Its headers and body are retained in the caller-provided buffers, so a `403` or other status body can be inspected without discarding it.

## Limits

- Deadlines use monotonic milliseconds and are checked before and after bounded poll waits.
- `net.resolve_ipv4_timeout(host, ms)` returns network-order IPv4, `-110` on timeout (including zero), or `-1` on failure. Linux and Darwin bound the UDP wait; local resolver configuration file reads remain synchronous. Windows waits on a worker that owns a copy of the name and releases its storage on completion even if the caller has timed out.
- Roots that emit `tls.text` also need `std/os/poll.asm` and `std/os/time.asm` text and their platform dependencies. `tls.client_handshake_fd_timed` expects a nonblocking descriptor, an idle interval and an absolute monotonic deadline in milliseconds. The legacy handshake remains available for blocking callers.
- Connect timeout is per attempt; the total deadline is never reset by a TLS fallback or redirect.
- TLS close-notify is best-effort and cannot extend the fetch deadline.
- QUIC's advertised idle timeout is aligned with the requested rolling idle interval, while the local absolute deadline remains authoritative.

Runtime coverage is in `tests/test_std_net_client_timeouts.sh`; it uses only a local loopback server and checks slow idle, rolling-progress total expiry, TLS handshake idle, HTTP error-body preservation, and default/overridden User-Agent values.

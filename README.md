# Schannel TLS tunnel for old Windows apps

Adds TLS to applications that only speak plain TCP, using Windows' own TLS
library (Schannel, through .NET `SslStream`). No third-party software.

**Destination already speaks TLS** (HTTPS, LDAPS, SMTPS, ...) - only the
client side is needed:

```
old client --plain--> 127.0.0.1:8443 [tlstunnel] --TLS 1.2--> server:443
```

**Destination is old too** - one tunnel on each machine:

```
CLIENT MACHINE                                    SERVER MACHINE
old client --plain--> 127.0.0.1:8443 [tlstunnel] ==TLS 1.2==> :9443 [tlstunnel --server] --plain--> 127.0.0.1:5000 old server
```

Plain traffic only ever travels over loopback inside each machine.

## Does the OS support it?

| OS | Schannel TLS 1.2 | .NET |
|---|---|---|
| XP / Server 2003 | **No** - use a gateway machine or stunnel instead | - |
| Server 2008 SP2 | after update KB4019276 + `enable-tls12.bat` | 4.6 |
| Windows 7 / 2008 R2 SP1 | after `enable-tls12.bat` | 4.8 |
| 8.1 / 2012 R2 and newer | yes | 4.8 |

Windows 7 / 2008 R2 Schannel has no ECDHE-RSA with AES-GCM ciphers. A modern
server that only allows those will refuse the handshake (the log shows it).
Two old machines talking to each other through tlstunnel agree on what they
both have.

## Files

| File | What it does |
|---|---|
| `tlstunnel.cs` | The tunnel: client or server mode, console app and Windows service in one exe |
| `build.bat` | Compiles `tlstunnel.exe` with the csc.exe that ships with .NET 4.x |
| `enable-tls12.bat` | Registry: TLS 1.2 for Schannel (client + server) and .NET strong crypto (admin, reboot) |
| `install-service.bat` | Creates and starts a service for one tunnel (admin) |
| `uninstall-service.bat` | Stops and removes it (admin) |
| `make-test-cert.ps1` | Self-signed test certificate for the server side (run on Windows 10 / 2016+) |
| `test-http.ps1` | Sends one HTTP request through the tunnel (testing against a web server) |

## Options

```
tlstunnel.exe <listenPort> <remoteHost> <remotePort> [options]
  --server <thumbprint>  server mode: accept TLS with this certificate (Local Computer > Personal)
  --bind <ip>            address to listen on (default 127.0.0.1 client, 0.0.0.0 server)
  --console              run in this window instead of as a service
  --no-revocation        client mode: skip the revocation check (offline networks)
```

## Test 1 - client side against any HTTPS site

1. Copy the folder to the old machine, e.g. `C:\tlstunnel`.
2. As Administrator: `enable-tls12.bat`, then reboot (not needed on 8.1/2012 R2+).
3. `build.bat`
4. `tlstunnel.exe 8443 www.example.com 443 --console`
5. In a second window:
   ```
   powershell -ExecutionPolicy Bypass -File test-http.ps1 -Port 8443 -HostName www.example.com
   ```
   Expect `HTTP/1.0 200 OK` (or a redirect). The tunnel window shows the
   protocol and cipher, e.g. `Tls12, Aes256 256`.

## Test 2 - both sides (old server app too)

Example: the old server app listens on port 5000, clients reach the server as
`app.example.com`, the tunnel uses port 9443.

**Certificate** - the name clients connect to must be in it.
- Test: on a Windows 10 / 2016+ machine run
  `make-test-cert.ps1 -DnsName app.example.com`. Import the `.pfx` on the
  server into *Local Computer > Personal* and the `.cer` on each client into
  *Local Computer > Trusted Root Certification Authorities*.
- Real use: a certificate from your internal CA (clients already trust it).

**Server machine** (enable-tls12.bat + reboot + build.bat first):
```
tlstunnel.exe 9443 127.0.0.1 5000 --server <thumbprint> --console
```
- Open TCP 9443 in Windows Firewall, only from the client machines.
- Make the old app listen on 127.0.0.1 only, or block port 5000 from the
  network - otherwise clients can still go around the tunnel in plain text.

**Client machine:**
```
tlstunnel.exe 8443 app.example.com 9443 --console
```
Point the old client app at `127.0.0.1:8443`. Both tunnel windows log the
connection.

## Install as services

```
client:  install-service.bat TlsTunnel-App    8443 app.example.com 9443
server:  install-service.bat TlsTunnel-AppSrv 9443 127.0.0.1 5000 --server <thumbprint>
```

One service per tunnel. Logs go to `tlstunnel.log` next to the exe. Services
run as LocalSystem, which can read the certificate's private key.

## If the client app's address cannot be changed

Add the server's name to `C:\Windows\System32\drivers\etc\hosts` as
`127.0.0.1` and make the client tunnel listen on the app's original port. The
tunnel's `remoteHost` must then be another name for the server (or its IP),
or it will connect to itself - and that name must be in the certificate.

## Troubleshooting

- `The remote certificate is invalid according to the validation procedure`
  (client): the root CA is missing on the client (common for newer public
  roots such as ISRG Root X1 on old machines) or the name is not in the
  certificate. Import the root CA; do not disable validation.
- Handshake hangs or fails on a network without internet access: the
  revocation check cannot reach the CRL. Add `--no-revocation` on the client,
  or publish your CA's CRL where the machine can reach it.
- `The client and server cannot communicate, because they do not possess a
  common algorithm`: TLS 1.2 not enabled (enable-tls12.bat + reboot) on one
  side, or no shared cipher.
- Server: `certificate ... not found` / `has no private key`: import the
  `.pfx` (not the `.cer`) into *Local Computer* (not *Current User*) > Personal.
  Copying the thumbprint from the certificate dialog can paste a hidden
  character first - tlstunnel strips it, but retype it if in doubt.

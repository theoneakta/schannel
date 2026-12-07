# Schannel TLS tunnel for old Windows apps

Adds TLS to an application that only speaks plain TCP, using Windows' own
TLS library (Schannel, through .NET `SslStream`). No third-party software.

```
old app --plain--> 127.0.0.1:<listenPort> --TLS 1.2 (Schannel)--> server:<port>
```

## Does the OS support it?

| OS | Schannel TLS 1.2 | .NET |
|---|---|---|
| XP / Server 2003 | **No** - use a gateway machine or stunnel instead | - |
| Server 2008 SP2 | after update KB4019276 + `enable-tls12.bat` | 4.6 |
| Windows 7 / 2008 R2 SP1 | after `enable-tls12.bat` | 4.8 |
| 8.1 / 2012 R2 and newer | yes | 4.8 |

Windows 7 / 2008 R2 Schannel has no ECDHE-RSA with AES-GCM ciphers. A server
that only allows modern ciphers will refuse the handshake - the log will
show it.

## Files

| File | What it does |
|---|---|
| `tlstunnel.cs` | The tunnel (console app and Windows service in one exe) |
| `build.bat` | Compiles `tlstunnel.exe` with the csc.exe that ships with .NET 4.x |
| `enable-tls12.bat` | Registry: TLS 1.2 for Schannel clients + .NET strong crypto (admin, reboot) |
| `install-service.bat` | Creates and starts a service for one destination (admin) |
| `uninstall-service.bat` | Stops and removes it (admin) |
| `test-http.ps1` | Sends one HTTP request through the tunnel (for testing with a web server) |

## Test

1. Copy the folder to the old machine, e.g. `C:\tlstunnel`.
2. As Administrator: `enable-tls12.bat`, then reboot (not needed on 8.1/2012 R2+).
3. `build.bat`
4. Run in a window against any HTTPS site first:
   ```
   tlstunnel.exe 8443 www.example.com 443 --console
   ```
5. In a second window:
   ```
   powershell -ExecutionPolicy Bypass -File test-http.ps1 -Port 8443 -HostName www.example.com
   ```
   You should see `HTTP/1.0 200 OK` (or a redirect). The tunnel window shows
   the protocol and cipher it negotiated, e.g. `Tls12, Aes256 256`.
6. Then try the real destination and point the old app at `127.0.0.1:<listenPort>`.

## Install as a service

```
install-service.bat TlsTunnel-App 8443 app.example.com 443
```

One service per destination - for a second server, install a second service
with another name and port. Logs go to `tlstunnel.log` next to the exe.

## If the app's address cannot be changed

Add the server's name to `C:\Windows\System32\drivers\etc\hosts` as
`127.0.0.1`, and make the tunnel listen on the app's original port. The
tunnel's `remoteHost` must then be the server's **IP** (or another name), or
it will connect to itself. Note: with an IP, the certificate must contain
that IP, or the name check fails.

## Certificate problems

- `The remote certificate is invalid according to the validation procedure`:
  the root CA is missing on the old machine (common for newer public roots,
  e.g. ISRG Root X1) or the name does not match. Import the root CA into
  *Local Computer > Trusted Root Certification Authorities*. Do not disable
  validation.
- Handshake hangs or fails on a network without internet access: the
  revocation check cannot reach the CRL. Add `--no-revocation`, or publish
  your CA's CRL where the machine can reach it.
- `The client and server cannot communicate, because they do not possess a
  common algorithm`: TLS 1.2 not enabled (step 2 + reboot), or no shared
  cipher (see the Windows 7 note above).

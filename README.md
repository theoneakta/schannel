# Schannel TLS tunnel for old Windows apps

Some old applications send their traffic over the network **unencrypted**
and cannot be changed. `tlstunnel` encrypts that traffic for them, without
touching the application.

It uses **Schannel**, the encryption (TLS) library built into every Windows
version - the same one Internet Explorer, RDP and IIS use. Nothing to
install besides this tool, which you compile on the machine itself.

## Words used here

| Word | Meaning |
|---|---|
| **Client machine** | The computer running the old app that *starts* the connection |
| **Server machine** | The computer the old app connects *to* |
| **TLS** | The encryption standard (what HTTPS uses). Only TLS 1.2 and 1.3 are still considered safe |
| **Schannel** | Windows' built-in TLS library. Old Windows versions have TLS 1.2 switched off by default |
| **Certificate** | Proves the server is the real one. The server holds it with its private key; clients must trust whoever issued it |
| **Thumbprint** | The certificate's ID, shown in the certificate's *Details* tab |
| **Loopback (127.0.0.1)** | "This same computer". Traffic to it never leaves the machine, so plain text there is safe |

## How it works

The old app is pointed at `127.0.0.1` instead of the server. `tlstunnel`
receives the plain traffic there, encrypts it, and sends it on.

**Case A - the server already speaks TLS** (an HTTPS site, LDAPS, SMTPS...):
only the client machine needs `tlstunnel`.

```
CLIENT MACHINE                                                SERVER MACHINE
old app --plain--> 127.0.0.1:8443 [tlstunnel] ===TLS===> server:443 (already TLS)
```

**Case B - the server app is old too** (no TLS either): `tlstunnel` runs on
both machines. The server side decrypts and hands the traffic to the old
server app over loopback.

```
CLIENT MACHINE                                                SERVER MACHINE
old app --plain--> 127.0.0.1:8443 [tlstunnel] ===TLS===> :9443 [tlstunnel --server] --plain--> 127.0.0.1:5000 old app
```

Not sure which case? If the app's server address starts with `https://`, or
its documentation mentions SSL/TLS, it is case A. Otherwise case B.

The examples below use: old server app on port **5000**, tunnel port
**9443**, client tunnel port **8443**, server name **app.example.com**.
Replace them with your own.

---

## Client machine

### What each Windows version needs

| Client Windows | Works? | Do this first | .NET Framework |
|---|---|---|---|
| XP / Server 2003 | **No** - Schannel there has no TLS 1.2 | Not possible. Put the tunnel on a newer machine next to it (a gateway), or use stunnel (OpenSSL) | - |
| Server 2008 SP2 | Yes | Install update **KB4019276**, run `enable-tls12.bat`, reboot | Install 4.6 |
| Windows 7 SP1 / Server 2008 R2 SP1 | Yes | Run `enable-tls12.bat`, reboot | Install 4.8 (they only ship 3.5) |
| Windows 8.1 / Server 2012 R2 | Yes | Nothing | Built in |
| Windows 10 / 11, Server 2016 - 2025 | Yes | Nothing | Built in |

**Root certificate:** the client must trust whoever issued the server's
certificate. Old machines often lack newer public root certificates (for
example *ISRG Root X1*, used by Let's Encrypt). With your own CA or a test
certificate, import its `.cer` into **Local Computer > Trusted Root
Certification Authorities** (`certlm.msc`).

### Steps

1. Copy this folder to the client, e.g. `C:\tlstunnel`.
2. Do what the table says for your Windows version.
3. Run `build.bat`. It creates `tlstunnel.exe`.
4. Test it in a window (see below).
5. Install it as a service (as Administrator):
   ```
   case A:  install-service.bat TlsTunnel-App 8443 app.example.com 443
   case B:  install-service.bat TlsTunnel-App 8443 app.example.com 9443
   ```
6. In the old app, change the server address to `127.0.0.1` and the port to
   `8443`. (Can't change it? See [below](#if-the-client-apps-address-cannot-be-changed).)

### Test the client side alone

Against any public HTTPS site, before the real server is ready:

```
tlstunnel.exe 8443 www.example.com 443 --console
```

In a second window:

```
powershell -ExecutionPolicy Bypass -File test-http.ps1 -Port 8443 -HostName www.example.com
```

You should see `HTTP/1.0 200 OK` (or a redirect). The tunnel window shows
what was negotiated, e.g. `Tls12, Aes256 256`. Press Ctrl+C to stop.

---

## Server machine

Only for **case B**. In case A the server already does TLS - skip this part.

### What each Windows version needs

| Server Windows | Works? | Do this first | .NET Framework |
|---|---|---|---|
| Server 2003 | **No** - Schannel there has no TLS 1.2 | Not possible. Put the tunnel on a newer machine in front of it | - |
| Server 2008 SP2 | Yes, TLS 1.2 | Install update **KB4019276**, run `enable-tls12.bat`, reboot | Install 4.6 |
| Server 2008 R2 SP1 | Yes, TLS 1.2 | Run `enable-tls12.bat`, reboot | Install 4.8 |
| Server 2012 R2 | Yes, TLS 1.2 | Nothing | Built in |
| Server 2016 / 2019 | Yes, TLS 1.2 | Optional: `setup-server2025.ps1` (firewall + cipher check) | Built in |
| Server 2022 / **2025** | Yes, TLS 1.2 **and 1.3** | `setup-server2025.ps1` (firewall + cipher check). **Do not** run `enable-tls12.bat` | Built in (4.8.1 on 2025) |

### The certificate

The server needs a certificate whose name is the name clients connect to
(`app.example.com`), stored with its private key in **Local Computer >
Personal** (`certlm.msc`).

- **For real use:** request one from your internal CA. Clients already trust it.
- **For testing:** on a Windows 10 / Server 2016 or newer machine, as Administrator:
  ```
  powershell -ExecutionPolicy Bypass -File make-test-cert.ps1 -DnsName app.example.com -Ecdsa
  ```
  It prints the thumbprint and writes two files:
  - `tlstunnel-test.pfx` (certificate **with** private key) - for the server.
    Not needed if you ran the script on the server itself.
  - `tlstunnel-test.cer` (public part only) - import on **every client** into
    *Trusted Root Certification Authorities*.

**RSA or ECDSA?** If any client is **Windows 7 / Server 2008 R2**, use
**ECDSA** (`-Ecdsa`, or ask your CA for an ECDSA P-256 certificate). Those
clients can only reach a strong cipher suite with an ECDSA certificate. With
RSA they fall back to older CBC suites, which a modern server may refuse.
For newer clients either kind works.

### Steps

1. Copy this folder to the server, e.g. `C:\tlstunnel`.
2. Do what the table says for your Windows version.
3. Put the certificate in place (above) and note its thumbprint.
4. Run `build.bat`.
5. **Firewall** - two rules:
   - allow the tunnel port (9443) **only from the client machines**;
   - block the old app's port (5000) from the network, so nobody can go
     around the tunnel in plain text. The tunnel still reaches the app over
     loopback.

   On Server 2016 and newer, `setup-server2025.ps1` does both (as Administrator):
   ```
   powershell -ExecutionPolicy Bypass -File setup-server2025.ps1 -TunnelPort 9443 -AppPort 5000 -AllowFrom 192.0.2.10,192.0.2.0/24
   ```
   It also checks that the cipher suites old clients need are turned on. If
   it reports some as `OFF` and old clients fail with *no common algorithm*,
   run it again with `-EnableWin7Suites` and reboot.
   On older servers, create the two rules in *Windows Firewall with Advanced
   Security*.

   If other machines still use the old app port directly during a
   migration, wait with the block rule (or delete `tlstunnel block app`)
   until they are moved.
6. Test it in a window:
   ```
   tlstunnel.exe 9443 127.0.0.1 5000 --server <thumbprint> --console
   ```
   Start the client side too and use the old app. Both windows log the
   connection.
7. Install it as a service (as Administrator):
   ```
   install-service.bat TlsTunnel-AppSrv 9443 127.0.0.1 5000 --server <thumbprint>
   ```

**TLS 1.3 (Server 2022 / 2025 only):** add `--tls13` if some clients are
also new Windows. Old clients still get TLS 1.2, new ones get 1.3. If every
client is old, leave it off.

---

## Files

| File | Client | Server | What it does |
|---|:-:|:-:|---|
| `tlstunnel.cs` | ✔ | ✔ | The tunnel itself (source code) |
| `build.bat` | ✔ | ✔ | Compiles `tlstunnel.exe` with the compiler built into .NET 4.x |
| `enable-tls12.bat` | old Windows | old Windows | Turns on TLS 1.2 in Schannel and .NET (2008 / 2008 R2 / 7 only). Admin, then reboot |
| `install-service.bat` | ✔ | ✔ | Installs and starts the tunnel as a Windows service. Admin |
| `uninstall-service.bat` | ✔ | ✔ | Stops and removes that service. Admin |
| `test-http.ps1` | ✔ | | Sends one web request through the client tunnel, for testing |
| `make-test-cert.ps1` | | ✔ | Makes a test certificate. Runs on Windows 10 / Server 2016 or newer |
| `setup-server2025.ps1` | | ✔ | Firewall rules + cipher suite check. Server 2016 or newer, admin |

## All options

```
tlstunnel.exe <listenPort> <remoteHost> <remotePort> [options]

  client (default):  listens on 127.0.0.1:<listenPort>, sends TLS to <remoteHost>:<remotePort>
  server (--server): listens on all addresses on <listenPort>, sends plain to <remoteHost>:<remotePort>

  --server <thumbprint>  server mode, using this certificate from Local Computer > Personal
  --bind <ip>            listen on this address instead (default 127.0.0.1 client, 0.0.0.0 server)
  --console              run in this window instead of as a service (for testing)
  --no-revocation        client: skip the certificate revocation check (networks without internet)
  --tls13                also allow TLS 1.3 (Windows 11 / Server 2022 / 2025 only)
```

Each tunnel is one service with its own name and port. A second server means
a second service. Logs go to `tlstunnel.log` next to `tlstunnel.exe`.

## If the client app's address cannot be changed

If the app has the server **name** built in, add that name to
`C:\Windows\System32\drivers\etc\hosts` pointing to `127.0.0.1`, and make the
client tunnel listen on the app's original port. The tunnel must then reach
the server by a different name (or its IP), otherwise it connects to itself -
and that other name must also be in the server's certificate.

If the app has a server **IP address** built in, this tool cannot redirect it.

## Troubleshooting

Look in `tlstunnel.log` (or the console window) on **both** machines first.

**On the client:**

| Message | Cause | Fix |
|---|---|---|
| `The remote certificate is invalid according to the validation procedure` | The client does not trust the certificate's issuer, or the name does not match | Import the issuer's `.cer` into *Local Computer > Trusted Root*. Use the exact name that is in the certificate. Never switch validation off |
| `The client and server cannot communicate, because they do not possess a common algorithm` | TLS 1.2 is off on one side, or no cipher suite in common | Run `enable-tls12.bat` + reboot on old Windows. On a Server 2016+ server, run `setup-server2025.ps1 ... -EnableWin7Suites` + reboot. Use an ECDSA certificate for Windows 7 clients |
| Connection hangs, then fails, on a network without internet | The revocation check cannot reach the internet | Add `--no-revocation`, or publish your CA's revocation list inside the network |
| `No connection could be made` | Server down, wrong port, or firewall | Check the server tunnel is running and the firewall allows this client |

**On the server:**

| Message | Cause | Fix |
|---|---|---|
| `certificate ... not found in Local Computer > Personal` | Wrong store or thumbprint | Import into *Local Computer* (not *Current User*) > *Personal*. Retype the thumbprint: copying it from the certificate window can add a hidden character |
| `certificate ... has no private key` | The `.cer` was imported instead of the `.pfx` | Import the `.pfx` |
| `No connection could be made` when a client connects | The old server app is not running, or not on that port | Start the app, check the port given after `127.0.0.1` |

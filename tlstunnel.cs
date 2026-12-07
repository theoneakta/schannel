// tlstunnel - adds TLS (Windows Schannel, via SslStream) between two machines whose apps only speak plain TCP.
//
// Client mode (default), on the machine running the old client app:
//   old app --plain--> 127.0.0.1:<listenPort> --TLS 1.2--> <remoteHost>:<remotePort>
//
// Server mode (--server <thumbprint>), on the machine running the old server app:
//   network --TLS 1.2--> <bind>:<listenPort> --plain--> <remoteHost>:<remotePort>  (usually 127.0.0.1:<appPort>)
//
// Uses C# 5 / .NET Framework 4.x only, so it builds with the csc.exe that ships with Windows .NET.
//
// Usage:
//   tlstunnel.exe <listenPort> <remoteHost> <remotePort> [options]
//     --server <thumbprint>  server mode: accept TLS with this certificate (Local Computer > Personal)
//     --bind <ip>            address to listen on (default: 127.0.0.1 client, 0.0.0.0 server)
//     --console              run in this window instead of as a Windows service
//     --no-revocation        client mode: skip the certificate revocation check (offline networks)
//     --tls13                also allow TLS 1.3 (only on Windows 11 / Server 2022 and newer)

using System;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.ServiceProcess;
using System.Threading;

class TlsTunnel : ServiceBase
{
    const SslProtocols Tls12 = (SslProtocols)3072;    // TLS 1.2 (enum name missing in .NET 4.0)
    const SslProtocols Tls13 = (SslProtocols)12288;   // TLS 1.3 (enum name missing before .NET 4.8)

    static SslProtocols protocols = Tls12;

    static int listenPort, remotePort;
    static string remoteHost;
    static IPAddress bindAddress;
    static bool checkRevocation = true;
    static bool consoleMode;
    static string serverThumbprint;          // set = server mode
    static X509Certificate2 serverCert;
    static readonly object logLock = new object();
    TcpListener listener;

    TlsTunnel() { ServiceName = "TlsTunnel"; }

    static bool ServerMode { get { return serverThumbprint != null; } }

    static int Main(string[] args)
    {
        if (args.Length < 3)
        {
            Console.WriteLine("tlstunnel <listenPort> <remoteHost> <remotePort> [--server <thumbprint>] [--bind <ip>] [--console] [--no-revocation] [--tls13]");
            return 1;
        }
        listenPort = int.Parse(args[0]);
        remoteHost = args[1];
        remotePort = int.Parse(args[2]);
        for (int i = 3; i < args.Length; i++)
        {
            if (args[i] == "--console") consoleMode = true;
            else if (args[i] == "--no-revocation") checkRevocation = false;
            else if (args[i] == "--tls13") protocols = Tls12 | Tls13;
            else if (args[i] == "--server" && i + 1 < args.Length) serverThumbprint = args[++i];
            else if (args[i] == "--bind" && i + 1 < args.Length) bindAddress = IPAddress.Parse(args[++i]);
            else { Console.WriteLine("Unknown option: " + args[i]); return 1; }
        }
        if (bindAddress == null) bindAddress = ServerMode ? IPAddress.Any : IPAddress.Loopback;

        TlsTunnel svc = new TlsTunnel();
        if (consoleMode)
        {
            svc.OnStart(null);
            Console.WriteLine("Ctrl+C to stop.");
            Thread.Sleep(Timeout.Infinite);
        }
        else
        {
            ServiceBase.Run(svc);
        }
        return 0;
    }

    protected override void OnStart(string[] a)
    {
        if (ServerMode) serverCert = LoadCert(serverThumbprint);
        listener = new TcpListener(bindAddress, listenPort);
        listener.Start();
        Thread t = new Thread(AcceptLoop);
        t.IsBackground = true;
        t.Start();
        if (ServerMode)
            Log("server mode: TLS on " + bindAddress + ":" + listenPort + " -> plain " + remoteHost + ":" + remotePort
                + ", cert " + serverCert.Subject + " (expires " + serverCert.NotAfter.ToString("yyyy-MM-dd") + ")"
                + (protocols == Tls12 ? ", TLS 1.2" : ", TLS 1.2 + 1.3"));
        else
            Log("client mode: plain on " + bindAddress + ":" + listenPort + " -> TLS " + remoteHost + ":" + remotePort
                + " (revocation check " + (checkRevocation ? "on" : "off") + ")"
                + (protocols == Tls12 ? ", TLS 1.2" : ", TLS 1.2 + 1.3"));
    }

    protected override void OnStop()
    {
        listener.Stop();
        Log("stopped");
    }

    // Certificate with private key from Local Computer > Personal.
    static X509Certificate2 LoadCert(string thumbprint)
    {
        string tp = thumbprint.Replace(" ", "").Replace("‎", "").ToUpperInvariant();
        X509Store store = new X509Store(StoreName.My, StoreLocation.LocalMachine);
        store.Open(OpenFlags.ReadOnly);
        try
        {
            X509Certificate2Collection found = store.Certificates.Find(X509FindType.FindByThumbprint, tp, false);
            if (found.Count == 0)
                throw new Exception("certificate " + tp + " not found in Local Computer > Personal");
            if (!found[0].HasPrivateKey)
                throw new Exception("certificate " + tp + " has no private key");
            return found[0];
        }
        finally { store.Close(); }
    }

    void AcceptLoop()
    {
        while (true)
        {
            TcpClient client;
            try { client = listener.AcceptTcpClient(); }
            catch { return; }   // listener stopped
            ThreadPool.QueueUserWorkItem(delegate
            {
                if (ServerMode) HandleServer(client); else HandleClient(client);
            });
        }
    }

    // Client mode: plain in from the local app, TLS out to the server.
    static void HandleClient(TcpClient client)
    {
        TcpClient server = null;
        SslStream tls = null;
        string peer = client.Client.RemoteEndPoint.ToString();
        try
        {
            server = new TcpClient(remoteHost, remotePort);
            // Default validation: full Windows certificate chain + name must match remoteHost.
            tls = new SslStream(server.GetStream(), false);
            tls.AuthenticateAsClient(remoteHost, null, protocols, checkRevocation);
            Log(peer + " connected: " + Describe(tls) + ", cert " + new X509Certificate2(tls.RemoteCertificate).Subject);
            Relay(client.GetStream(), tls);
        }
        catch (Exception e) { Log(peer + " error: " + Messages(e)); }
        finally
        {
            if (tls != null) try { tls.Close(); } catch { }
            if (server != null) try { server.Close(); } catch { }
            try { client.Close(); } catch { }
        }
    }

    // Server mode: TLS in from the network, plain out to the local app.
    static void HandleServer(TcpClient client)
    {
        TcpClient app = null;
        SslStream tls = null;
        string peer = client.Client.RemoteEndPoint.ToString();
        try
        {
            tls = new SslStream(client.GetStream(), false);
            tls.ReadTimeout = 30000;   // handshake must finish in time
            tls.AuthenticateAsServer(serverCert, false, protocols, false);
            tls.ReadTimeout = Timeout.Infinite;
            app = new TcpClient(remoteHost, remotePort);
            Log(peer + " connected: " + Describe(tls));
            Relay(app.GetStream(), tls);
        }
        catch (Exception e) { Log(peer + " error: " + Messages(e)); }
        finally
        {
            if (tls != null) try { tls.Close(); } catch { }
            if (app != null) try { app.Close(); } catch { }
            try { client.Close(); } catch { }
        }
    }

    static string Describe(SslStream tls)
    {
        return tls.SslProtocol + ", " + tls.CipherAlgorithm + " " + tls.CipherStrength
            + ", hash " + tls.HashAlgorithm + ", kx " + tls.KeyExchangeAlgorithm;
    }

    static string Messages(Exception e)
    {
        string msg = e.Message;
        for (Exception inner = e.InnerException; inner != null; inner = inner.InnerException)
            msg += " / " + inner.Message;
        return msg;
    }

    // Copies both directions until either side closes.
    static void Relay(Stream plain, Stream tls)
    {
        Thread up = new Thread(delegate() { Pump(plain, tls); });
        up.IsBackground = true;
        up.Start();
        Pump(tls, plain);
    }

    // Copies one direction until it ends, then closes both sides so the other direction ends too.
    static void Pump(Stream from, Stream to)
    {
        byte[] buf = new byte[16384];
        try
        {
            int n;
            while ((n = from.Read(buf, 0, buf.Length)) > 0)
            {
                to.Write(buf, 0, n);
                to.Flush();
            }
        }
        catch { }
        finally
        {
            try { to.Close(); } catch { }
            try { from.Close(); } catch { }
        }
    }

    static void Log(string msg)
    {
        string line = DateTime.Now.ToString("s") + " " + msg;
        lock (logLock)
        {
            if (consoleMode) Console.WriteLine(line);
            try
            {
                File.AppendAllText(AppDomain.CurrentDomain.BaseDirectory + "tlstunnel.log",
                    line + Environment.NewLine);
            }
            catch { }
        }
    }
}

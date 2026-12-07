// tlstunnel - adds TLS (Windows Schannel, via SslStream) to an old app that only speaks plain TCP.
//
//   old app --plain--> 127.0.0.1:<listenPort> --TLS 1.2--> <remoteHost>:<remotePort>
//
// Uses C# 5 / .NET Framework 4.x only, so it builds with the csc.exe that ships with Windows .NET.
//
// Usage:
//   tlstunnel.exe <listenPort> <remoteHost> <remotePort> [--console] [--no-revocation]
//     --console        run in this window instead of as a Windows service
//     --no-revocation  skip the certificate revocation check (offline networks)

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
    const SslProtocols Tls12 = (SslProtocols)3072;   // TLS 1.2 (enum name missing in .NET 4.0)

    static int listenPort, remotePort;
    static string remoteHost;
    static bool checkRevocation = true;
    static bool consoleMode;
    static readonly object logLock = new object();
    TcpListener listener;

    TlsTunnel() { ServiceName = "TlsTunnel"; }

    static int Main(string[] args)
    {
        if (args.Length < 3)
        {
            Console.WriteLine("tlstunnel <listenPort> <remoteHost> <remotePort> [--console] [--no-revocation]");
            return 1;
        }
        listenPort = int.Parse(args[0]);
        remoteHost = args[1];
        remotePort = int.Parse(args[2]);
        for (int i = 3; i < args.Length; i++)
        {
            if (args[i] == "--console") consoleMode = true;
            else if (args[i] == "--no-revocation") checkRevocation = false;
        }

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
        listener = new TcpListener(IPAddress.Loopback, listenPort);   // loopback only, never the LAN
        listener.Start();
        Thread t = new Thread(AcceptLoop);
        t.IsBackground = true;
        t.Start();
        Log("listening on 127.0.0.1:" + listenPort + " -> " + remoteHost + ":" + remotePort
            + " (revocation check " + (checkRevocation ? "on" : "off") + ")");
    }

    protected override void OnStop()
    {
        listener.Stop();
        Log("stopped");
    }

    void AcceptLoop()
    {
        while (true)
        {
            TcpClient client;
            try { client = listener.AcceptTcpClient(); }
            catch { return; }   // listener stopped
            ThreadPool.QueueUserWorkItem(delegate { Handle(client); });
        }
    }

    static void Handle(TcpClient client)
    {
        TcpClient server = null;
        SslStream tls = null;
        string peer = client.Client.RemoteEndPoint.ToString();
        try
        {
            server = new TcpClient(remoteHost, remotePort);
            // Default validation: full Windows certificate chain + name must match remoteHost.
            tls = new SslStream(server.GetStream(), false);
            tls.AuthenticateAsClient(remoteHost, null, Tls12, checkRevocation);

            Log(peer + " connected: " + tls.SslProtocol + ", " + tls.CipherAlgorithm + " " + tls.CipherStrength
                + ", hash " + tls.HashAlgorithm + ", kx " + tls.KeyExchangeAlgorithm
                + ", cert " + new X509Certificate2(tls.RemoteCertificate).Subject);

            Stream plain = client.GetStream();
            SslStream s = tls;
            Thread up = new Thread(delegate() { Pump(plain, s); });
            up.IsBackground = true;
            up.Start();
            Pump(s, plain);
        }
        catch (Exception e)
        {
            string msg = e.Message;
            for (Exception inner = e.InnerException; inner != null; inner = inner.InnerException)
                msg += " / " + inner.Message;
            Log(peer + " error: " + msg);
        }
        finally
        {
            if (tls != null) try { tls.Close(); } catch { }
            if (server != null) try { server.Close(); } catch { }
            try { client.Close(); } catch { }
        }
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

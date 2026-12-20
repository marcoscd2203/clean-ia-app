using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

// Un servidor de mentira para las pruebas: contesta en 127.0.0.1 lo que se le carga y anota lo que le piden.
public sealed class ServidorFalso : IDisposable
{
    private readonly TcpListener listener = new TcpListener(IPAddress.Loopback, 0);
    private volatile bool closed;
    public readonly Dictionary<string, string> Answers = new Dictionary<string, string>(); // Renglones separados por \n.
    public readonly Dictionary<string, int> Codes = new Dictionary<string, int>();
    public readonly List<string> Requests = new List<string>();
    public volatile string Head = ""; // Encabezados del último pedido.
    public volatile int Delay; // Milisegundos entre renglones.
    public volatile bool Cut;  // Corta la conexión por la mitad.
    public volatile int Broken; // Veces que el cliente se fue antes de terminar.

    public ServidorFalso()
    {
        listener.Start();
        var thread = new Thread(Listen); thread.IsBackground = true; thread.Start();
    }

    public int Port { get { return ((IPEndPoint)listener.LocalEndpoint).Port; } }
    public string[] Taken() { lock (Requests) { var all = Requests.ToArray(); Requests.Clear(); return all; } }

    private void Listen()
    {
        while (!closed)
        {
            TcpClient client;
            try { client = listener.AcceptTcpClient(); } catch (Exception) { return; }
            ThreadPool.QueueUserWorkItem(delegate { try { Serve(client); } catch (Exception) { Broken++; } finally { client.Close(); } });
        }
    }

    private void Serve(TcpClient client)
    {
        client.NoDelay = true;
        NetworkStream stream = client.GetStream();
        var head = new StringBuilder();
        while (!head.ToString().EndsWith("\r\n\r\n")) { int b = stream.ReadByte(); if (b < 0) return; head.Append((char)b); }
        string text = head.ToString(); Head = text; string path = text.Split(' ')[1]; int length = 0;
        foreach (string line in text.Split('\n')) if (line.StartsWith("Content-Length:", StringComparison.OrdinalIgnoreCase)) length = int.Parse(line.Substring(15).Trim());
        if (text.IndexOf("100-continue", StringComparison.OrdinalIgnoreCase) >= 0) Write(stream, "HTTP/1.1 100 Continue\r\n\r\n");
        var body = new byte[length]; int got = 0;
        while (got < length) { int n = stream.Read(body, got, length - got); if (n <= 0) return; got += n; }
        lock (Requests) Requests.Add(path + " " + Encoding.UTF8.GetString(body));
        string answer; int code;
        if (!Answers.TryGetValue(path, out answer)) { Write(stream, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); return; }
        if (!Codes.TryGetValue(path, out code)) code = 200;
        Write(stream, "HTTP/1.1 " + code + " X\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n");
        string[] lines = answer.Split('\n');
        for (int i = 0; i < lines.Length; i++)
        {
            if (Cut && i == lines.Length / 2) return;
            if (i > 0 && Delay > 0) Thread.Sleep(Delay);
            byte[] data = Encoding.UTF8.GetBytes(lines[i] + "\n");
            Write(stream, data.Length.ToString("x") + "\r\n"); stream.Write(data, 0, data.Length); Write(stream, "\r\n");
        }
        Write(stream, "0\r\n\r\n");
    }

    private static void Write(Stream stream, string text) { byte[] data = Encoding.ASCII.GetBytes(text); stream.Write(data, 0, data.Length); }
    public void Dispose() { closed = true; listener.Stop(); }
}

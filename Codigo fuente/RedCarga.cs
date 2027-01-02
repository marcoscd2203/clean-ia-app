using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Threading;

// Cuánto tarda en contestar internet en reposo, bajando y subiendo. Si sube mucho con la conexión ocupada, los juegos y las llamadas se traban aunque la velocidad sea buena.
// Usa el servidor de pruebas de velocidad de Cloudflare: recibe datos al azar y tu dirección de internet, como cualquier página. Solo a pedido.
public sealed class NetStage { public string Name = ""; public double Ms = -1, Worst = -1, Mbps = -1; public int Sent, Lost; public long Bytes; }
public sealed class LoadedNet
{
    public NetStage Rest, Down, Up; public long Bytes { get { return Down.Bytes + Up.Bytes; } }
    public static string Server = "https://speed.cloudflare.com", Target = "1.1.1.1"; public const long Most = 150L << 20;

    // Cuánto sube la respuesta. Hasta 30 ms más no se nota; con 100 o más, una llamada ya se corta.
    public static string Grade(NetStage rest, NetStage busy) { if (rest.Ms < 0 || busy.Ms < 0 || busy.Bytes == 0) return ""; double more = busy.Ms - rest.Ms, lost = busy.Sent == 0 ? 0 : 100.0 * busy.Lost / busy.Sent; return more >= 100 || lost >= 10 ? "Mal" : more >= 30 || lost >= 3 ? "Mirar" : "Bien"; }
    public string DownGrade { get { return Grade(Rest, Down); } }
    public string UpGrade { get { return Grade(Rest, Up); } }
    // El tope que le deja lugar a lo demás: el más grande de la lista que no pase del 80 % de lo que sube. Cero si ni el más chico entra.
    public static int Cap(double mbps, int[] caps) { return caps.Where(one => one <= mbps * 0.8).DefaultIfEmpty(0).Max(); }
    public string Advice()
    {
        if (UpGrade == "" && DownGrade == "") return "No pude medir con la conexión ocupada. Probá de nuevo en un rato."; bool up = UpGrade == "Mal" || UpGrade == "Mirar", down = DownGrade == "Mal" || DownGrade == "Mirar";
        if (up) return "Cuando algo sube archivos, internet tarda más en contestar: se traban los juegos y las llamadas. Un límite de subida a la nube y a las copias lo evita." + (down ? " También pasa al bajar: eso se arregla en el módem, con la opción QoS o SQM." : "");
        return down ? "Cuando algo baja archivos, internet tarda más en contestar. Poné las descargas de juegos en otro horario, o activá QoS o SQM en el módem si lo tiene." : "Aunque la conexión esté ocupada, internet contesta rápido. No hace falta cambiar nada.";
    }

    private static NetStage Listen(string name, int seconds, Func<bool> busy)
    {
        var made = new NetStage { Name = name }; var all = new List<double>(); Stopwatch clock = Stopwatch.StartNew();
        using (var ping = new Ping()) while (clock.Elapsed.TotalSeconds < seconds && busy())
        {
            made.Sent++; try { PingReply reply = ping.Send(Target, 1000); if (reply.Status == IPStatus.Success) all.Add(reply.RoundtripTime); else made.Lost++; } catch (Exception) { made.Lost++; } Thread.Sleep(120);
        }
        if (all.Count > 0) { all.Sort(); made.Ms = all[all.Count / 2]; made.Worst = all[Math.Min(all.Count - 1, (int)(all.Count * 0.95))]; } return made;
    }
    private static NetStage Busy(string name, int seconds, bool upload)
    {
        long moved = 0; bool stop = false; int lanes = 4, alive = lanes; var open = new List<HttpWebRequest>(); byte[] block = new byte[65536]; new Random().NextBytes(block); Stopwatch clock = Stopwatch.StartNew();
        for (int i = 0; i < lanes; i++) new Thread(() =>
        {
            try
            {
                // Un pedido que se corta por el límite de velocidad del servidor termina esa vía; las demás siguen.
                while (!Volatile.Read(ref stop) && Interlocked.Read(ref moved) < Most)
                {
                    long size = upload ? 8L << 20 : 25L << 20; var one = (HttpWebRequest)WebRequest.Create(Server + (upload ? "/__up" : "/__down?bytes=" + size)); one.Timeout = one.ReadWriteTimeout = 10000; one.AllowAutoRedirect = false; one.ServicePoint.ConnectionLimit = 8; one.ServicePoint.Expect100Continue = false; lock (open) open.Add(one);
                    if (upload)
                    {
                        one.Method = "POST"; one.ContentType = "application/octet-stream"; one.ContentLength = size; one.AllowWriteStreamBuffering = false;
                        using (Stream to = one.GetRequestStream()) for (long sent = 0; sent < size && !Volatile.Read(ref stop); sent += block.Length) { to.Write(block, 0, block.Length); if (Interlocked.Add(ref moved, block.Length) >= Most) Volatile.Write(ref stop, true); }
                        if (!Volatile.Read(ref stop)) one.GetResponse().Close();
                    }
                    else using (WebResponse answer = one.GetResponse()) using (Stream from = answer.GetResponseStream()) { var mine = new byte[65536]; int got; while (!Volatile.Read(ref stop) && (got = from.Read(mine, 0, mine.Length)) > 0) if (Interlocked.Add(ref moved, got) >= Most) Volatile.Write(ref stop, true); }
                }
            }
            catch (Exception) { } finally { Interlocked.Decrement(ref alive); }
        }) { IsBackground = true }.Start();
        // El primer segundo la conexión todavía toma velocidad: no cuenta.
        Thread.Sleep(1000); NetStage made = Listen(name, seconds, () => Volatile.Read(ref alive) > 0 && !Volatile.Read(ref stop)); double spent = clock.Elapsed.TotalSeconds; Volatile.Write(ref stop, true); lock (open) foreach (HttpWebRequest one in open) try { one.Abort(); } catch (Exception) { }
        made.Bytes = Interlocked.Read(ref moved); if (made.Bytes > 0) made.Mbps = made.Bytes * 8 / 1e6 / spent; return made;
    }
    public static LoadedNet Measure(Action<string> says, int seconds = 7)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; var made = new LoadedNet(); says("Midiendo la respuesta en reposo…"); made.Rest = Listen("En reposo", 4, () => true); if (made.Rest.Ms < 0) throw new InvalidOperationException("No pude llegar a internet, o tu red no deja hacer esta prueba.");
        says("Bajando datos de prueba…"); made.Down = Busy("Bajando", seconds, false); Thread.Sleep(1500); says("Subiendo datos de prueba…"); made.Up = Busy("Subiendo", seconds, true); return made;
    }
}

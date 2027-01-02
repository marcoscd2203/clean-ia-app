using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

// La vida del SSD, leída del propio disco NVMe. Solo lee: es la consulta estándar de estado, sin permisos de administrador ni controlador propio.
public sealed class DiskLife { public int Heat, Wear, Spare; public double Written, Read; public long Hours, Cuts, Errors, Cycles; public bool Warns; }
public sealed class LifePoint { public DateTime Date; public int Wear, Heat; public double Written; public long Hours, Errors; }

public static class DiskLives
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint how, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool DeviceIoControl(SafeFileHandle device, uint code, byte[] input, int inputSize, byte[] output, int outputSize, out int got, IntPtr overlapped);

    // Nada si no es NVMe o no contesta.
    public static DiskLife Ask(string number)
    {
        const int head = 8, ask = 40, page = 512; using (SafeFileHandle disk = CreateFileW(@"\\.\PhysicalDrive" + number, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
        {
            if (disk.IsInvalid) return null; var data = new byte[head + ask + page]; Action<int, int> put = (at, value) => BitConverter.GetBytes(value).CopyTo(data, at);
            // Propiedad 50 (datos del protocolo), NVMe, página de registro 2: estado y desgaste.
            put(0, 50); put(4, 0); put(8, 3); put(12, 2); put(16, 2); put(20, 0); put(24, ask); put(28, page); int got; if (!DeviceIoControl(disk, 0x2D1400, data, data.Length, data, data.Length, out got, IntPtr.Zero) || got < head + ask + page) return null;
            var log = new byte[page]; Array.Copy(data, head + BitConverter.ToInt32(data, head + 16), log, 0, page); return Parse(log);
        }
    }
    // Un punto por día y por disco, hasta dos años.
    public static List<Hashtable> Add(object old, DiskLife life, DateTime now)
    {
        List<Hashtable> all = Read_.Tables(old); all.RemoveAll(one => Read_.When(one["Fecha"]).Date == now.Date); all.Add(new Hashtable { { "Fecha", now.ToString("o") }, { "Desgaste", life.Wear }, { "Calor", life.Heat }, { "Escrito", life.Written }, { "Horas", life.Hours }, { "Errores", life.Errors } }); return Read_.Last(all, 730);
    }
    public static List<LifePoint> Points(object saved) { return Read_.Tables(saved).ConvertAll(one => new LifePoint { Date = Read_.When(one["Fecha"]), Wear = Read_.Int(one["Desgaste"]), Heat = Read_.Int(one["Calor"]), Written = Read_.Number(one["Escrito"]), Hours = Data.Long(one["Horas"]), Errors = Data.Long(one["Errores"]) }); }
    // Años que le quedan al ritmo de toda su vida, contando las horas que estuvo prendido. Con menos de 3 % no alcanza para calcular: -1.
    public static double Years(DiskLife life) { return life.Wear < 3 || life.Hours < 500 ? -1 : life.Wear >= 100 ? 0 : life.Hours * (100.0 - life.Wear) / life.Wear / 8766; }
    // Cuánto escribió por día, entre el primer y el último punto de los últimos 30 días. -1: falta historia.
    public static double Daily(List<LifePoint> points) { if (points.Count < 2) return -1; LifePoint last = points[points.Count - 1], first = points.Find(one => (last.Date - one.Date).TotalDays <= 31); double days = (last.Date - first.Date).TotalDays; return days < 2 || last.Written < first.Written ? -1 : (last.Written - first.Written) / days; }
    public static string Say(DiskLife life, List<LifePoint> points)
    {
        double years = Years(life), daily = Daily(points); string text = "escribió " + Data.Size((long)life.Written) + "; " + life.Hours.ToString("N0") + " h prendido"; if (daily >= 0) text += "; " + Data.Size((long)daily) + " por día"; if (years > 10) text += "; a este ritmo le quedan más de 10 años"; else if (years >= 1) text += "; a este ritmo le quedan " + Convert.ToInt32(years) + " años o más de uso seguido"; else if (years >= 0) text += "; le queda menos de un año a este ritmo"; return text;
    }
    public static int Hottest() { int most = 0; for (int i = 0; i < 8; i++) try { DiskLife one = Ask(i.ToString()); if (one != null) most = Math.Max(most, one.Heat); } catch (Exception) { } return most; }
    private static double Big(byte[] log, int at) { return BitConverter.ToUInt64(log, at) + BitConverter.ToUInt64(log, at + 8) * 18446744073709551616.0; }
    public static DiskLife Parse(byte[] log)
    {
        int kelvin = BitConverter.ToUInt16(log, 1); if (kelvin < 200 || kelvin > 450) return null;
        // Cada unidad de lectura y escritura son 1000 bloques de 512 bytes.
        return new DiskLife { Warns = log[0] != 0, Heat = kelvin - 273, Spare = log[3], Wear = log[5], Read = Big(log, 32) * 512000, Written = Big(log, 48) * 512000, Cycles = (long)Big(log, 112), Hours = (long)Big(log, 128), Cuts = (long)Big(log, 144), Errors = (long)Big(log, 160) };
    }
}

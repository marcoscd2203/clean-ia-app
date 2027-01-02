using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Threading;

// Cuánta luz gasta la PC. La placa de video de NVIDIA informa lo suyo; un portátil a batería, lo de toda la máquina. Lo demás es una estimación, con un mínimo y un máximo, y se dice.
public sealed class PowerPart { public string Name = "", How = ""; public double Low, High; public bool Measured; }
public sealed class PowerUse
{
    public List<PowerPart> Parts = new List<PowerPart>(); public bool Whole; public int Cpu;
    public double Low { get { return Parts.Sum(one => one.Low); } }
    public double High { get { return Parts.Sum(one => one.High); } }
    public double Middle { get { return (Low + High) / 2; } }

    // card y whole: watts medidos, o menos de cero si nadie los informa. gpu: uso de la placa, en porcentaje.
    public static PowerUse Of(double card, double whole, double cpu, double gpu, int threads, bool portable)
    {
        var made = new PowerUse { Cpu = (int)Math.Round(cpu) }; double load = Math.Max(0, Math.Min(100, cpu)) / 100;
        if (whole > 0) { made.Whole = true; made.Parts.Add(new PowerPart { Name = "Toda la PC", How = "Medido por la batería", Low = whole, High = whole, Measured = true }); return made; }
        if (card >= 0) made.Parts.Add(new PowerPart { Name = "Placa de video", How = "Medido por la placa", Low = card, High = card, Measured = true });
        else { double busy = Math.Max(0, Math.Min(100, gpu)) / 100; made.Parts.Add(new PowerPart { Name = "Placa de video", How = "Estimado: esta placa no lo informa", Low = portable ? 2 : 5, High = portable ? 8 + 60 * busy : 25 + 200 * busy }); }
        // Con pocos hilos en uso la frecuencia sube: el gasto crece más rápido que el uso.
        double top = portable ? Math.Min(60, 15 + threads * 2) : Math.Max(45, Math.Min(200, 35 + threads * 5)), curve = Math.Pow(load, 0.8);
        made.Parts.Add(new PowerPart { Name = "Procesador", How = "Estimado por su uso", Low = (portable ? 2 : 8) + 0.5 * top * curve, High = (portable ? 6 : 25) + top * curve });
        made.Parts.Add(new PowerPart { Name = "Placa madre, memoria, discos y fuente", How = "Estimado", Low = portable ? 4 : 22, High = portable ? 12 : 60 }); return made;
    }
    public static double Cost(double watts, double hours, double days, double price) { return watts * hours * days / 1000 * price; }

    // Lo que informa la batería mientras se descarga. Enchufada no dice nada.
    private static double Battery()
    {
        string[] names = "DischargeRate,Discharging".Split(','); double sum = 0; try { foreach (Hashtable one in WinQuery.Ask(@"root\wmi", "SELECT * FROM BatteryStatus", names)) if (one[names[1]] is bool && (bool)one[names[1]]) sum += WinQuery.Long(one[names[0]]) / 1000.0; } catch (Exception) { } return sum > 0 && sum < 500 ? sum : -1;
    }
    public static PowerUse Measure(int seconds)
    {
        bool portable = false; try { portable = WinQuery.Ask(@"root\cimv2", "SELECT PCSystemType FROM Win32_ComputerSystem", "PCSystemType").Exists(one => WinQuery.Long(one["PCSystemType"]) == 2); } catch (Exception) { }
        var card = new List<double>(); var cpu = new List<double>(); var gpu = new List<double>();
        using (var eyes = new Sensors()) for (int i = 0; i < seconds; i++)
        {
            Thread.Sleep(1000); Dictionary<string, double> now = eyes.Read(null); double value;
            if (now.TryGetValue("gpu-watts", out value)) card.Add(value); if (now.TryGetValue("cpu-uso", out value)) cpu.Add(value); if (now.TryGetValue("gpu-uso", out value)) gpu.Add(value);
        }
        return Of(card.Count > 0 ? card.Average() : -1, portable ? Battery() : -1, cpu.Count > 0 ? cpu.Average() : 0, gpu.Count > 0 ? gpu.Average() : 0, Environment.ProcessorCount, portable);
    }
}

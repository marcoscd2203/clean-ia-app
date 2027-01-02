using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;

// La cola de ComfyUI: cuántas imágenes se están generando y cuántas esperan. Se pregunta por su propia dirección, dentro de la PC.
public sealed class AiQueue
{
    public int Id, Running, Pending; public string Name = "";
    public int Total { get { return Running + Pending; } }
    public static AiQueue Of(string answer) { try { var queue = Data.Parse(answer) as Hashtable; if (queue == null || !queue.ContainsKey("queue_running") || !queue.ContainsKey("queue_pending")) return null; return new AiQueue { Running = Data.Many(queue["queue_running"]).Length, Pending = Data.Many(queue["queue_pending"]).Length }; } catch (Exception) { return null; } }
    // Todas las que contesten. Vacío: ComfyUI no está abierto, o no responde.
    public static List<AiQueue> Read()
    {
        var made = new List<AiQueue>(); foreach (IdleModel one in VideoRoom.Models()) { if (!Programs.Like(one.Name, "^python")) continue; foreach (int port in GameBooster.Ports(one.Id)) { AiQueue queue = null; try { queue = Of(VideoRoom.Ask(port, "/queue", "")); } catch (Exception) { } if (queue == null) continue; queue.Id = one.Id; queue.Name = one.Name; made.Add(queue); break; } } return made;
    }
}

// Espera a que termine lo que se está generando. left: lo que falta; -1, no se sabe. Un hueco corto entre una imagen y la siguiente no cuenta como terminar.
public sealed class AiWait
{
    public string Then = ""; public int Left = -1, Most; public bool Began; private int quiet;
    public bool Feed(int left)
    {
        if (left < 0) return false; Left = left; if (left > 0) { Began = true; quiet = 0; Most = Math.Max(Most, left); return false; } return Began && ++quiet >= 3;
    }
}

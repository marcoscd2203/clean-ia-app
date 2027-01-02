using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

// Límite de subida por programa. Lo aplica el propio Windows (directivas de calidad de servicio), así que vale también con NitroSweep cerrado.
// Medido: frena lo que sube y no toca a los demás programas. Lo que baja no se puede limitar así; con un tope muy bajo el programa queda sin conexión, por eso hay un mínimo.

public sealed class UploadChoice { public string Name = "", Path = ""; public bool Limited, Open; }

public static class UploadLimits
{
    private const string space = @"root\StandardCimv2", kind = "MSFT_NetQosPolicySettingData", sign = "NitroSweep ";
    public static readonly int[] Caps = { 1, 2, 5, 10, 20, 50 };

    public static List<Hashtable> Saved(Hashtable settings) { return Read_.Tables(settings["LimitesSubida"]).FindAll(one => Read_.Text(one["Ruta"]).Length > 0); }
    public static int Cap(Hashtable settings) { int cap = (int)Data.Long(settings["TopeSubida"]); return Array.IndexOf(Caps, cap) >= 0 ? cap : 5; }

    // Lo que está abierto y no es de Windows, primero lo que ya tiene límite.
    public static List<UploadChoice> Choices(Hashtable settings)
    {
        var found = new Dictionary<string, UploadChoice>(StringComparer.OrdinalIgnoreCase); foreach (Hashtable one in Saved(settings)) found[Read_.Text(one["Ruta"])] = new UploadChoice { Name = Read_.Text(one["Nombre"]), Path = Read_.Text(one["Ruta"]), Limited = true };
        foreach (Process one in Process.GetProcesses())
            using (one) try
            {
                string path = GameBooster.PathOf(one.Id) ?? ""; if (path.Length == 0 || Programs.OfWindows(path) || Programs.Ours(one.ProcessName) || !Allowed(path)) continue; UploadChoice made;
                if (!found.TryGetValue(path, out made)) found[path] = made = new UploadChoice { Name = Programs.Title(path, one.ProcessName), Path = path }; made.Open = true;
            } catch (Exception) { }
        var all = new List<UploadChoice>(found.Values); all.Sort((a, b) => a.Limited != b.Limited ? (a.Limited ? -1 : 1) : string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase)); return all;
    }

    // Deja limitados justo esos, a ese tope. Un solo pedido de permiso. Devuelve el motivo si no se pudo, o nada.
    public static string Apply(string folder, List<UploadChoice> chosen, int cap, Func<object[], string[]> ask = null)
    {
        Hashtable settings = Options.Read(folder); var items = new List<object>(); var keep = new List<object>();
        foreach (Hashtable one in Saved(settings)) if (!chosen.Exists(x => Programs.Same(x.Path, Read_.Text(one["Ruta"])))) items.Add(new Hashtable { { "Ruta", one["Ruta"] }, { "Tope", 0 } });
        foreach (UploadChoice one in chosen) { items.Add(new Hashtable { { "Ruta", one.Path }, { "Tope", cap } }); keep.Add(new Hashtable { { "Nombre", one.Name }, { "Ruta", one.Path } }); }
        if (items.Count == 0) return ""; string[] errors; try { errors = ask != null ? ask(items.ToArray()) : Raised.Ask(folder, "subida", items.ToArray()); } catch (Exception) { return "no diste permiso"; }
        string bad = Array.Find(errors, one => !string.IsNullOrEmpty(one)) ?? "";
        // Lo que no se pudo poner no queda anotado, y lo que no se pudo sacar sigue en la lista para volver a probar.
        var saved = new List<object>(); for (int i = 0; i < items.Count; i++)
        {
            string path = Read_.Text(((Hashtable)items[i])["Ruta"]); bool on = Data.Long(((Hashtable)items[i])["Tope"]) > 0, ok = i < errors.Length && string.IsNullOrEmpty(errors[i]);
            if (on == ok) { object entry = keep.Find(x => Programs.Same(Read_.Text(((Hashtable)x)["Ruta"]), path)); if (entry == null) entry = Saved(settings).Find(x => Programs.Same(Read_.Text(x["Ruta"]), path)); if (entry != null) saved.Add(entry); }
        }
        Options.Put(folder, "TopeSubida", cap); Options.Put(folder, "LimitesSubida", saved.ToArray()); Records.Log(folder, "Límite de subida", saved.Count == 1 ? "1 programa" : saved.Count + " programas", 0, saved.Count > 0 ? cap + " Mbit/s" : ""); return bad;
    }
    // Saca esos y deja los demás.
    public static string Drop(string folder, List<string> paths, Func<object[], string[]> ask = null)
    {
        Hashtable settings = Options.Read(folder); List<Hashtable> stay = Saved(settings).FindAll(one => !paths.Exists(x => Programs.Same(x, Read_.Text(one["Ruta"])))); return Apply(folder, stay.ConvertAll(one => new UploadChoice { Name = Read_.Text(one["Nombre"]), Path = Read_.Text(one["Ruta"]), Limited = true }), Cap(settings), ask);
    }
    public static string Clear(string folder) { return Saved(Options.Read(folder)).Count == 0 ? "" : Apply(folder, new List<UploadChoice>(), Cap(Options.Read(folder))); }

    // ---- Con permiso de administrador

    public static bool Allowed(string path) { return Regex.IsMatch(path ?? "", @"^[A-Za-z]:\\[^""*?<>|/]+\.exe$", RegexOptions.IgnoreCase); }
    public static string NameOf(string path) { uint hash = 2166136261; unchecked { foreach (byte one in Encoding.UTF8.GetBytes(path.ToLowerInvariant())) hash = (hash ^ one) * 16777619; } return sign + Path.GetFileNameWithoutExtension(path) + " " + hash.ToString("x8"); }
    // Una regla por programa, con el nombre de la app adelante: no toca las que haya puesto otro.
    public static void Set(string path, int cap)
    {
        if (!Allowed(path) || (cap != 0 && Array.IndexOf(Caps, cap) < 0)) throw new InvalidOperationException("Límite no permitido."); string name = NameOf(path);
        object service = Com.Call(Com.New("WbemScripting.SWbemLocator"), "ConnectServer", ".", space); var old = new List<object>(); foreach (object one in (IEnumerable)Com.Call(service, "InstancesOf", kind)) if (string.Equals(Text(one, "Name"), name, StringComparison.OrdinalIgnoreCase)) old.Add(one);
        foreach (object one in old) Com.Call(one, "Delete_"); if (cap == 0) return;
        object rule = Com.Call(Com.Call(service, "Get", kind), "SpawnInstance_"); Put(rule, "Name", name); Put(rule, "AppPathNameMatchCondition", path); Put(rule, "ThrottleRateAction", (cap * 1000000L).ToString()); Com.Call(rule, "Put_");
    }
    private static object Property(object one, string name) { return Com.Call(Com.Get(one, "Properties_"), "Item", name, 0); }
    private static string Text(object one, string name) { return Convert.ToString(Com.Get(Property(one, name), "Value")); }
    private static void Put(object one, string name, object value) { object slot = Property(one, name); slot.GetType().InvokeMember("Value", System.Reflection.BindingFlags.SetProperty, null, slot, new[] { value }); }
}

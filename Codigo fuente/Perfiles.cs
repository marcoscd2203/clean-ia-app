using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using Microsoft.Win32;

// Perfiles por actividad. Manda uno solo: el primero de la lista que se cumpla. Juego y trabajo ya tienen su modo, así que mientras uno de esos manda, acá no se cambia nada.
// Lo que había antes se anota en perfil.json antes de tocarlo. Como el archivo queda, si la app se corta lo repone la próxima vez; y el guardián puede seguir lo que empezó la ventana.
public sealed class ProfileKind { public string Id = "", Name = "", What = ""; public bool Quiet, Fast, Save; }
public sealed class Profiles
{
    public static readonly ProfileKind[] All = {
        new ProfileKind { Id = "juego", Name = "Juego", What = "Lo maneja el modo juego, en la página Juegos." },
        new ProfileKind { Id = "trabajo", Name = "Trabajo", What = "Lo empezás vos desde «Modo trabajo», en Herramientas." },
        new ProfileKind { Id = "grabar", Name = "Grabación", What = "Calla los avisos de Windows, para que no salgan en el video.", Quiet = true },
        new ProfileKind { Id = "llamada", Name = "Videollamada", What = "Calla los avisos de Windows mientras dura la llamada.", Quiet = true },
        new ProfileKind { Id = "render", Name = "Render", What = "Pone el plan de energía de alto rendimiento. Con batería, no.", Fast = true },
        new ProfileKind { Id = "ia", Name = "IA generando", What = "Pone el plan de energía de alto rendimiento. A ese programa no lo freno ni lo cierro.", Fast = true },
        new ProfileKind { Id = "bateria", Name = "Batería", What = "Pone el plan de ahorro de energía hasta que la enchufes.", Save = true },
        new ProfileKind { Id = "mantenimiento", Name = "Mantenimiento", What = "Con la PC sin uso, hago de a una las tareas pesadas. Ya funciona solo." } };
    // Los que la persona puede encender.
    public static readonly string[] Own = { "grabar", "llamada", "render", "ia", "bateria" };
    private const string Saver = "a1841308-3541-4fab-bc81-f71556f20b4a", High = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c", none = "sin valor";
    private static readonly object gate = new object(); private readonly string file;
    public string ToastKey = @"Software\Microsoft\Windows\CurrentVersion\PushNotifications";
    public Func<string> Get = () => WindowsValue.Get(new TweakValue { Kind = "Plan" }, "").Data; public Action<string> Set = plan => WindowsValue.Set(new TweakValue { Kind = "Plan", Data = plan }, ""); public Func<string, bool> Has = plan => PcProfile.Read().Plans.ContainsKey(plan);
    public Profiles(string folder) { file = Path.Combine(folder, "perfil.json"); }

    // Cuál manda. El orden es el de la lista: lo que más se nota si se interrumpe va primero, y la batería antes que nada que gaste de más.
    public static string Choose(bool playing, bool working, Doing now, bool battery, bool idle)
    {
        if (playing || now.Kind == "juego") return "juego"; if (working) return "trabajo"; if (now.Kind == "grabar" || now.Kind == "llamada") return now.Kind; if (battery) return "bateria"; if (now.Kind == "render" || now.Kind == "ia") return now.Kind; return idle ? "mantenimiento" : "";
    }
    public string Current { get { return Read_.Text(Data.Read(file)["Perfil"]); } }

    // Deja puesto el que manda y nada del anterior. Devuelve el que quedó puesto, o vacío.
    public string Turn(string chosen, ICollection<string> wanted)
    {
        lock (gate)
        {
            string now = Current; bool mine = Array.IndexOf(Own, chosen) >= 0 && wanted.Contains(chosen); if (mine && now == chosen) return now; if (now.Length > 0) Undo(); if (!mine) return "";
            ProfileKind one = Array.Find(All, x => x.Id == chosen); var state = new Hashtable(StringComparer.OrdinalIgnoreCase) { { "Perfil", chosen }, { "Desde", DateTime.Now.ToString("o") } }; string plan = one.Fast ? High : one.Save ? Saver : "";
            if (plan.Length > 0) try { string before = Get(); if (!Programs.Same(before, plan) && Has(plan)) { state["Plan"] = before; state["Puesto"] = plan; } } catch (Exception) { }
            if (one.Quiet) { object old = Toast(); if (!(old is int && (int)old == 0)) state["Avisos"] = old == null ? none : Convert.ToString(old, CultureInfo.InvariantCulture); }
            Data.Update(file, was => state); if (Read_.Text(state["Puesto"]).Length > 0) try { Set(plan); } catch (Exception) { } if (Read_.Text(state["Avisos"]).Length > 0) Toast(0); return chosen;
        }
    }
    public bool Stop() { lock (gate) { if (Current.Length == 0) return false; Undo(); return true; } }
    // Si en el medio lo cambiaste vos, no se toca.
    private void Undo()
    {
        Hashtable state = Data.Read(file); string put = Read_.Text(state["Puesto"]), told = Read_.Text(state["Avisos"]);
        if (put.Length > 0) try { if (Programs.Same(Get(), put)) Set(Read_.Text(state["Plan"])); } catch (Exception) { }
        if (told.Length > 0) { object now = Toast(); if (now is int && (int)now == 0) Toast(told == none ? null : (object)int.Parse(told, CultureInfo.InvariantCulture)); } File.Delete(file);
    }
    private object Toast() { using (RegistryKey key = Registry.CurrentUser.OpenSubKey(ToastKey)) return key == null ? null : key.GetValue("ToastEnabled"); }
    private void Toast(object value) { using (RegistryKey key = Registry.CurrentUser.CreateSubKey(ToastKey)) if (value == null) key.DeleteValue("ToastEnabled", false); else key.SetValue("ToastEnabled", value, RegistryValueKind.DWord); }

    // Una vuelta, con lo que ya midió quien llama: la usan la ventana y el guardián.
    public static string Step(string folder, ICollection<string> wanted, bool playing)
    {
        var made = new Profiles(folder); if (wanted.Count == 0) { made.Stop(); return ""; } bool working = File.Exists(Path.Combine(folder, "trabajo.json")), battery = System.Windows.Forms.SystemInformation.PowerStatus.PowerLineStatus == System.Windows.Forms.PowerLineStatus.Offline;
        return made.Turn(Choose(playing || File.Exists(Path.Combine(folder, "juego.json")), working, Activity.Now, battery, Presence.IdleSeconds() >= 300), wanted);
    }
}

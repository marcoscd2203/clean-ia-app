// El Asistente en C#: contesta preguntas sobre esta PC con Gemini, de Google, a través del servidor de la app (carpeta «servidor»).
// No cambia nada: a lo sumo propone abrir algo de una lista fija o un plan que la persona revisa. Acá no hay ninguna clave.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;

public sealed class AskKey { public string Kind = "", Key = ""; }
public sealed class AskDrive { public string Letter = ""; public long Free, Bytes; public int? Days; }
public sealed class AskSession { public string Name = ""; public int Minutes, Fps, Low, Cpu, Memory, Quieted; }
public sealed class AskTurn { public bool Mine, Failed, Done; public string Text = "", Action = ""; public List<AskKey> Items = new List<AskKey>(); }
public sealed class AskAnswer { public string Text = "", Action = ""; public List<string> Codes = new List<string>(); public List<AskKey> Items = new List<AskKey>(); public bool Cancelled, Cut; }
// Una cosa del plan, ya buscada en las listas de la app. Source: el renglón de esa lista.
public sealed class AskItem { public string Kind = "", Id = "", Group = "", Name = "", Note = ""; public long Bytes; public bool Admin; public object Source; }

// Lo que la ventana ya sabe de la PC, para no analizar todo en cada pregunta.
public sealed class AskData
{
    public bool Analyzed, GameMode, Sleep, Auto, StartDetail; public int? Score; public int Kept; public long KeptBytes;
    public List<AskDrive> Drives = new List<AskDrive>(); public List<DiskState> Health = new List<DiskState>(); public List<CacheRow> Caches = new List<CacheRow>(); public List<Suggestion> Ideas = new List<Suggestion>(); public List<AppInfo> Apps = new List<AppInfo>(); public List<StartupEntry> Starts = new List<StartupEntry>(); public List<TweakState> Tweaks; public List<string[]> Games = new List<string[]>(); public Dictionary<string, string> Security;
    // Lo que trae una revisión va primero. Codes se llena con lo que se puede poner en un plan: Gemini elige códigos, nunca nombres.
    public List<string> Extra = new List<string>(); public Dictionary<string, AskKey> Codes;
    // Lo que no tiene código (Windows, la seguridad, desinstalar) no se puede pedir.
    public string Mark(string letter, string kind, string key)
    {
        if (Codes == null) return ""; foreach (var one in Codes) if (one.Value.Kind == kind && Programs.Same(one.Value.Key, key)) return " [" + one.Key + "]";
        string id = letter + (1 + Codes.Keys.Count(one => one.StartsWith(letter, StringComparison.Ordinal))); Codes[id] = new AskKey { Kind = kind, Key = key }; return " [" + id + "]";
    }
    public List<string> Failing() { return Health.Where(one => one.State == "Atención" || one.State == "Mal").SelectMany(one => one.Letters).Where(one => !string.IsNullOrEmpty(one)).Select(one => one.TrimEnd(':', '\\')).ToList(); }
}

// Un pedido en marcha: se puede cortar desde la ventana.
public sealed class AskJob
{
    public volatile bool Cancel; public volatile string Text = "", Partial = ""; public LocalModel Local; internal volatile HttpWebRequest Request; public Action Changed;
    public void Stop() { Cancel = true; HttpWebRequest now = Request; if (now != null) try { now.Abort(); } catch (Exception) { } }
    internal void Tell(string text, bool partial) { if (partial) Partial = text; else Text = text; Action say = Changed; if (say != null) say(); }
}

public static class Assistant
{
    // Lo único que puede proponer. Cada cosa abre una página o un análisis, que muestra todo y pregunta antes de tocar algo.
    public static readonly string[,] Actions = {
        { "plan", "Ver el plan", "preparar en un solo paso lo que la persona pidió: limpiar, optimizar, sacar programas del arranque, preparar la PC para jugar o dormir lo que no se usa" },
        { "limpieza", "Abrir Limpieza", "borrar cachés y temporales, que los programas vuelven a crear" }, { "sugerencias", "Abrir Sugerencias", "revisar archivos grandes, repetidos, modelos e instaladores que no se usan" },
        { "aplicaciones", "Abrir Aplicaciones", "desinstalar programas que no se usan" }, { "arranque", "Abrir Arranque", "elegir qué programas se abren solos con Windows" }, { "analizar-pc", "Analizar mi PC", "ver el plan de mejoras de velocidad de esta PC y elegir cuáles aplicar" },
        { "optimizar", "Abrir Optimizar", "ver los ajustes de Windows uno por uno, o deshacerlos" }, { "procesos", "Qué trabaja de fondo", "ver qué programas trabajan de fondo y cuáles dormir" }, { "memoria", "Qué usa la memoria", "ver cuánta memoria usa cada programa" },
        { "juegos", "Abrir Juegos", "activar el modo juego o preparar Windows para jugar" }, { "disco", "Abrir Disco", "ver qué carpetas ocupan más espacio o llevarlas a otro disco" }, { "salud", "Salud de los discos", "ver si un disco está fallando" },
        { "cuarentena", "Abrir Cuarentena", "recuperar algo que se quitó" }, { "historial", "Abrir Historial", "ver cuánto se liberó y cómo viene el espacio" } };
    public static string ButtonOf(string id) { for (int i = 0; i < Actions.GetLength(0); i++) if (Actions[i, 0] == id) return Actions[i, 1]; return null; }

    // ---- Permiso. Versión de lo que se le cuenta a la persona antes de empezar: se acepta una sola vez, y subirla no vuelve a preguntar.
    // 2: la charla y los planes. 3: además, la ayuda sola en Optimizar, Juegos y cada partida.
    public const int Terms = 3; public const int MaxContext = 11900, MaxInput = 11900;
    public static bool Accepted(Hashtable settings) { return Data.Long(settings["AsistentePermiso"]) >= 2; }
    // Con un modelo de esta PC no se le pregunta solo a nadie: ni a Gemini, ni se carga el modelo sin que la persona pregunte.
    public static bool Alone(Hashtable settings) { return LocalModel.Of(settings["AsistenteLocal"]) == null && !(settings["GeminiAyuda"] is bool && !(bool)settings["GeminiAyuda"]) && Data.Long(settings["AsistentePermiso"]) >= 3; }

    // ---- Servidor: un Worker de Cloudflare con la clave de Gemini, las instrucciones y los límites. Las pruebas ponen uno de mentira.

    public static string Server = "https://clean-ia-app.david-conde2203.workers.dev";
    public static string Limit(string text, int most) { return text.Length <= most ? text : text.Substring(0, most - 1) + "…"; }
    private static HttpWebRequest Request(string context, string said, int timeout = 90000)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; var made = (HttpWebRequest)WebRequest.Create(Server + "/v2/preguntar");
        // No sigue redirecciones a otro lado.
        made.AllowAutoRedirect = false; made.Timeout = made.ReadWriteTimeout = timeout; byte[] bytes = Encoding.UTF8.GetBytes(Data.Write(new Hashtable { { "contexto", Limit(context, MaxContext) }, { "entrada", Limit(said, MaxInput) } }));
        made.Method = "POST"; made.ContentType = "application/json"; made.ContentLength = bytes.Length; try { using (Stream to = made.GetRequestStream()) to.Write(bytes, 0, bytes.Length); } catch (Exception fault) { throw new InvalidOperationException(ErrorOf(fault)); } return made;
    }
    // El código del servidor, o el de Google si falló en medio de la respuesta, contado para que se entienda.
    public static string Reason(int status, string code)
    {
        switch (code)
        {
            case "limite_minuto": return "Hiciste muchas preguntas seguidas. Esperá un minuto y probá de nuevo.";
            case "limite_dia": return "Llegaste al límite de preguntas de hoy. Mañana podés seguir.";
            case "limite_total": return "El asistente llegó a su límite de hoy entre todos los que lo usan. Probá mañana.";
            case "limite_google": return "Gemini llegó a su límite de uso. Esperá un rato y probá de nuevo.";
            case "pais": return "El asistente no está disponible en tu país: Google no lo permite con esta versión.";
            case "sin_clave": case "clave_rechazada": return "El asistente no está disponible por ahora. El resto de la app anda igual.";
            case "safety": case "recitation": case "language": case "prohibited_content": case "spii": case "blocklist": case "content_blocked": return "Gemini no quiso contestar eso. Preguntalo de otra forma.";
        }
        if (status == 429 || Programs.Like(code, "rate_limit|quota|too_many|RESOURCE_EXHAUSTED")) return "Gemini llegó a su límite de uso. Esperá un rato y probá de nuevo."; if (status == 404 || status == 405 || code == "pedido") return "Esta versión de la app ya no se entiende con el asistente. Buscá actualizaciones en Ajustes.";
        if (status >= 500 || Programs.Like(code, "service_unavailable|api_error|UNAVAILABLE|gateway_timeout|deadline")) return "El asistente está saturado. Probá de nuevo en un momento."; return "El asistente contestó con un error" + (status != 0 ? " (" + status + ")" : code.Length > 0 ? " (" + code + ")" : "") + ". Probá de nuevo.";
    }
    private static string CodeOf(object table) { var all = table as Hashtable; var error = all == null ? null : all["error"] as Hashtable; return error == null ? "" : Convert.ToString(error["code"], CultureInfo.InvariantCulture); }
    private static string ErrorOf(Exception fault)
    {
        Exception at = fault; while (at != null && !(at is WebException)) at = at.InnerException; var web = at as WebException; if (web == null) return fault is IOException || fault.InnerException is IOException ? "Se cortó la conexión con el asistente. Probá de nuevo." : fault.Message;
        if (web.Response != null) { string code = ""; try { using (var reader = new StreamReader(web.Response.GetResponseStream(), Encoding.UTF8)) code = CodeOf(Data.Parse(reader.ReadToEnd())); } catch (Exception) { } int status = (int)((HttpWebResponse)web.Response).StatusCode; web.Response.Close(); return Reason(status, code); }
        return web.Status == WebExceptionStatus.Timeout ? "El asistente tardó demasiado. Probá de nuevo." : "No pude llegar al asistente. Fijate que haya internet.";
    }
    // Lee la respuesta a medida que llega. Si se corta antes del último aviso, es un error.
    private static void Events(HttpWebRequest request, AskJob job, Action<Hashtable> each)
    {
        job.Request = request;
        try
        {
            if (job.Cancel) return; bool finished = false;
            using (WebResponse answer = request.GetResponse()) using (var reader = new StreamReader(answer.GetResponseStream(), Encoding.UTF8))
            {
                string line; while ((line = reader.ReadLine()) != null)
                {
                    if (job.Cancel) return; if (!line.StartsWith("data:", StringComparison.Ordinal)) continue; string text = line.Substring(5).Trim(); if (text.Length == 0 || text == "[DONE]") continue; var part = Data.Parse(text) as Hashtable; if (part == null) continue;
                    if (part["error"] != null) throw new InvalidOperationException(Reason(0, CodeOf(part))); if (part["event_type"] as string == "interaction.completed") finished = true; each(part);
                }
                if (!finished && !job.Cancel) throw new InvalidOperationException("Se cortó la conexión con el asistente. Probá de nuevo.");
            }
        }
        catch (Exception fault) { if (!job.Cancel) throw new InvalidOperationException(ErrorOf(fault)); }
        finally { job.Request = null; }
    }

    // ---- Qué sabe de esta PC

    private static string Dot(string text) { return (text ?? "").TrimEnd('.'); }
    private static string Join(IEnumerable<string> some, string with = ", ") { return string.Join(with, some.ToArray()); }
    private static string CategoryOf(string id) { string[] one = Cleaner.Categories.Concat(Suggester.Categories).FirstOrDefault(x => x[0] == id); return one == null ? id : one[1]; }
    // Frases completas y cuentas ya hechas, porque los modelos a veces suman mal o mezclan números juntos. Sin rutas ni nombres de archivos.
    public static string Context(string folder, AskData data, SystemFacts facts, SystemLoad load, MemoryUse memory, List<ProgramRow> idle)
    {
        var lines = new List<string>(); lines.AddRange(data.Extra.Where(one => one.Length > 0)); if (data.StartDetail) lines.AddRange(StartLines(folder, data));
        if (facts != null)
        {
            lines.Add("PC: " + facts.Windows + ", " + Data.Size(facts.Ram) + " de memoria (" + Data.Size(facts.FreeRam) + " libres), procesador de " + facts.Cores + " hilos al " + facts.Cpu + " %, Windows en " + (string.IsNullOrEmpty(facts.Disk) ? "un disco" : facts.Disk) + "."); lines.Add("Encendida hace " + facts.Up + " días sin reiniciar.");
            if (load != null && load.Level == 0) lines.Add("Carga: liviana. No hay un motivo claro para que ande lenta" + (load.Reasons.Count > 0 ? "; lo único para revisar es que " + Join(load.Reasons) : "") + "."); else if (load != null) lines.Add("Carga: " + load.Name + (load.Reasons.Count > 0 ? ", porque " + Join(load.Reasons) : "") + ".");
            List<HiddenLimit> limits = (facts.Limits ?? new List<HiddenLimit>()).FindAll(one => one.Bad); if (limits.Count > 0) lines.Add("Frenos del equipo que no arregla un ajuste: " + Join(limits.Select(one => Dot(one.What)), "; ") + ".");
        }
        List<string> failing = data.Failing();
        foreach (AskDrive one in data.Drives) lines.Add("Disco " + one.Letter.TrimEnd(':') + ": " + Data.Size(one.Free) + " libres de " + Data.Size(one.Bytes) + " (" + Convert.ToInt32(100.0 * one.Free / Math.Max(1, one.Bytes)) + " % libre)" + (one.Days > 0 ? "; a este ritmo se llena en " + one.Days + " días" : "") + (failing.Exists(x => Programs.Same(x, one.Letter.TrimEnd(':', '\\'))) ? "; está fallando, NO sirve para guardar nada" : "") + ".");
        foreach (DiskState one in data.Health)
        {
            string name = Join(one.Letters, " ").Replace(":", ""); lines.Add("Salud del disco " + name + " (" + one.Kind + "): " + one.State + (one.Notes.Count > 0 ? " (" + Join(one.Notes, "; ") + ")" : "") + ".");
            if (one.State == "Atención" || one.State == "Mal") lines.Add("AVISO, solo si preguntan por los discos: el " + name + " puede fallar. Hay que copiar lo importante que está en " + name + " a otro disco, y no guardar nada nuevo en " + name + ".");
        }
        if (data.Analyzed)
        {
            List<CacheRow> caches = data.Caches.Where(one => one.Bytes >= 10485760).OrderByDescending(one => one.Bytes).ToList();
            lines.Add("Limpieza: " + Data.Size(caches.Sum(one => one.Bytes)) + " en cachés y temporales" + (caches.Count > 0 ? ". Los que más ocupan: " + Join(caches.Take(12).Select(one => one.Entry.Name + " " + Data.Size(one.Bytes) + (one.Open ? " (abierta ahora)" : "") + (string.IsNullOrEmpty(one.Entry.Admin) ? data.Mark("c", "Cache", one.Entry.Name) : ""))) : "") + ".");
            var groups = data.Ideas.GroupBy(one => one.Category).Select(g => new { Id = g.Key, Count = g.Count(), Bytes = g.Sum(x => x.Bytes), Sure = g.Count(x => x.Confidence == "Alta") }).OrderByDescending(g => g.Bytes).ToList();
            lines.Add("Sugerencias: " + (groups.Count == 0 ? "ninguna" : Join(groups.Select(g => CategoryOf(g.Id) + ": " + Data.Size(g.Bytes) + " en " + g.Count + " elementos" + (g.Sure > 0 ? ", " + g.Sure + " de confianza alta" + data.Mark("s", "Sugerencia", g.Id) : "")), "; ")) + ".");
            List<AppInfo> apps = data.Apps.OrderByDescending(one => one.Bytes).ToList(); long total = apps.Sum(one => one.Bytes);
            lines.Add("Programas que no se usan: " + (apps.Count == 0 ? "ninguno" : apps.Count + (total > 0 ? " que ocupan " + Data.Size(total) + " en total" : "") + ": " + Join(apps.Take(6).Select(one => one.Name + (one.Bytes > 0 ? " " + Data.Size(one.Bytes) : "")))) + (apps.Count > 6 ? " y " + (apps.Count - 6) + " más" : "") + ".");
            List<string> spare = data.Starts.Where(one => one.Spare && !one.Careful).Select(one => one.Name).ToList();
            lines.Add("Arranque: " + data.Starts.Count + " programas se abren solos" + (data.Starts.Count > 0 ? ": " + Join(data.Starts.Take(20).Select(one => one.Name + (!string.IsNullOrEmpty(one.Id) && !one.Careful ? data.Mark("r", "Arranque", one.Id) : ""))) : "") + (spare.Count > 0 ? ". Conviene apagar: " + Join(spare) : "") + ".");
        }
        else lines.Add("Limpieza, sugerencias, programas y arranque: todavía se están analizando.");
        if (data.Score > 0) lines.Add("Puntaje en Optimizar: " + data.Score + " de 100. Baja por lo que pesa en la PC y por lo que falta ajustar.");
        if (data.Tweaks != null && data.Tweaks.Count > 0)
        {
            List<TweakState> advised = data.Tweaks.FindAll(one => one.State == "Recomendado"), games = data.Tweaks.FindAll(one => Array.IndexOf(Games.Tweaks, one.Id) >= 0 && one.State != "Bien");
            lines.Add(advised.Count == 0 ? "Optimizar: no hay ajustes pendientes que convenga cambiar." : "Mejoras que convienen en Optimizar: " + Join(advised.Select(one => one.Name + (one.Group != "Seguridad" ? data.Mark("m", "Ajuste", one.Id) : "") + " (" + Dot(one.What) + ")"), "; ") + ".");
            lines.Add("Preparar Windows para jugar: " + (games.Count > 0 ? "falta " + Join(games.Select(one => one.Name + data.Mark("m", "Ajuste", one.Id))) : "ya está hecho") + ".");
        }
        if (data.Games.Count > 0) lines.Add("Juegos: " + data.Games.Count + ": " + Join(data.Games.Take(12).Select(one => one[0] + (one[1].Length > 0 ? " (última vez " + one[1] + ")" : ""))) + "."); else if (data.Analyzed) lines.Add("Juegos: todavía no encontré ninguno.");
        if (memory != null) lines.Add("Lo que más memoria usa ahora: " + Join(memory.Programs.Take(6).Select(one => one.Title + " " + Data.Size(one.Memory))) + ".");
        if (idle != null && idle.Count > 0) lines.Add("Abiertos de fondo que conviene dormir: " + Join(idle.Take(8).Select(one => one.Title + " " + Data.Size(one.Bytes))) + ".");
        if (data.Security != null) lines.Add("Defender: " + data.Security["defender"] + ". Actualizaciones de Windows: " + data.Security["actualizaciones"] + "."); lines.Add("Cuarentena: " + data.Kept + " elementos, " + Data.Size(data.KeptBytes) + ".");
        lines.Add("En esta app: modo juego " + (data.GameMode ? "activado" : "apagado" + data.Mark("j", "Modo", "juego")) + ", dormir lo que no se usa " + (data.Sleep ? "activado" : "apagado" + data.Mark("d", "Modo", "dormir")) + ", optimizar solo " + (data.Auto ? "activado" : "apagado") + "."); return Hide(Join(lines, "\n"));
    }
    // Por las dudas: si un nombre trae una ruta o la cuenta de Windows, no va. Puede tener espacios: se corta recién donde termina el dato.
    public static string Hide(string text)
    {
        text = Regex.Replace(text, @"(?m)(\b[A-Za-z]:|\\)\\[^,;()\n]*?(?=\.\s+\p{Lu}|[,;()\n]|\.?$)", "(ruta)"); if (Environment.UserName.Length >= 3) text = Regex.Replace(text, @"(?i)\b" + Regex.Escape(Environment.UserName) + @"\b", "(usuario)");
        text = Regex.Replace(text, @"(?i)\b" + Regex.Escape(Environment.MachineName) + @"\b", "(equipo)"); return Regex.Replace(text, @"[\w.+-]+@[\w-]+\.[\w.-]+\w", "(correo)");
    }
    // El resumen como se muestra en «Qué ve», en el idioma de la app. A Gemini le llega siempre en español, que es como están escritas sus instrucciones.
    public static string[] Shown(string text)
    {
        string[] lines = (text ?? "").Replace("\r", "").Split('\n'); if (!Idioma.English) return lines; const string ideas = "Sugerencias";
        // Las sugerencias, de a una: juntas repiten las mismas palabras y no se sabe dónde termina cada una.
        return lines.Select(line => line.StartsWith(ideas + ": ", StringComparison.Ordinal) && line.Contains("; ") ? Idioma.T(ideas) + ": " + Join(line.Substring(ideas.Length + 2).TrimEnd('.').Split(new[] { "; " }, StringSplitOptions.None).Select(Idioma.T), "; ") + "." : Idioma.T(line))
            .Select(line => new[] { "(ruta)", "(usuario)", "(equipo)", "(correo)" }.Aggregate(line, (made, one) => made.Replace(one, Idioma.T(one))))
            // «Servicios de Windows 277 MB»: el nombre va pegado al tamaño.
            .Select(line => Regex.Replace(line, @"(?<=: |, )([^,:;]+?)(?= \d[\d.,]* (?:B|KB|MB|GB|TB)\b)", one => Idioma.T(one.Value))).ToArray();
    }
    // Programa por programa, con lo que hace falta para decidir.
    private static IEnumerable<string> StartLines(string folder, AskData data)
    {
        BootReport boot = null; try { boot = BootBook.Report(folder); } catch (Exception) { }
        yield return boot == null ? "Todavía no hay arranques medidos: no se sabe cuántos segundos demora cada programa." : "Último arranque medido: Windows quedó tranquilo a los " + boot.Seconds + " segundos de mostrar el escritorio." + (boot.Before != null ? " Los primeros que medí tardaban " + boot.Before + " segundos y los últimos, " + boot.Now + "." : "");
        if (data.Starts.Count == 0) { yield return "Ningún programa se abre solo con Windows."; yield break; } yield return "Programas que se abren solos, primero los que más procesador usan al prender:";
        foreach (StartupEntry one in data.Starts.OrderByDescending(x => x.Delay ?? 0).ThenBy(x => x.Name).Take(30))
        {
            var notes = new List<string>(); if (one.Delay != null) notes.Add("usa " + one.Delay.Value.ToString("0.#") + " segundos de procesador al prender");
            string why = one.Careful ? "es de Windows, de la seguridad o del sonido: hay que dejarlo activado" : (one.Reason ?? "").StartsWith("Su programa ya no existe", StringComparison.Ordinal) ? "su programa ya no existe" : one.Spare ? "hace mucho que no se usa" : one.Level == "Mucho" ? "se usa mucho: conviene dejarlo activado" : one.Level == "Poco" ? "se usa poco" : "";
            if (why.Length > 0) notes.Add(why); yield return "- " + one.Name + (!string.IsNullOrEmpty(one.Id) && !one.Careful ? data.Mark("r", "Arranque", one.Id) : "") + (notes.Count > 0 ? ": " + Join(notes, "; ") : "") + ".";
        }
    }
    // Los datos se miran de nuevo en cada pregunta: lo que dice el asistente tiene que ser de ahora.
    public static string Fresh(string folder, AskData data)
    {
        SystemFacts facts = null; SystemLoad load = null; MemoryUse memory = null; List<ProgramRow> idle = null; try { facts = SystemFacts.Read(folder, data.Starts, null, null); load = SystemLoad.Of(facts); } catch (Exception) { } try { memory = MemoryUse.Read(6); } catch (Exception) { }
        if (data.Tweaks == null) try { data.Tweaks = new Tweaker(folder).States(); } catch (Exception) { } try { idle = SleepAI.Report(folder, ProcessBoard.Measure(1000, false)).FindAll(one => one.State == "Sin usar" && one.Choice != null && one.Choice.Sleep); } catch (Exception) { } return Context(folder, data, facts, load, memory, idle);
    }

    // ---- Revisiones: Gemini acompaña a las funciones de la app. No cambia nada: a lo sumo arma un plan que la persona revisa y confirma.

    public static readonly Dictionary<string, string> Reviews = new Dictionary<string, string> {
        { "optimizar", "NitroSweep acaba de analizar la velocidad de mi PC. En 2 o 3 frases cortas decime qué es lo que más la frena y armá el plan con lo que más velocidad le da, primero lo que más se nota. No propongas lo que ya está hecho." },
        { "juegos", "Quiero el mejor rendimiento posible en juegos: más FPS, menos tirones y menos demora. Con los datos de mi PC, de la placa de video y de mis juegos, decime en 3 o 4 frases cortas qué limita más el rendimiento al jugar y armá el plan con todo lo que ayude, primero lo que más se nota en los juegos: el modo juego, dormir lo que no se usa, los ajustes de Windows para jugar y sacar del arranque lo que pesa. No propongas lo que ya está hecho." },
        { "arranque", "Quiero que Windows prenda más rápido. Con la lista de programas que se abren solos y lo que midió NitroSweep, decime en 4 o 5 frases cortas, con sus nombres, cuáles conviene desactivar y por qué, y cuáles conviene dejar activados y por qué. No propongas desactivar la seguridad, el sonido ni los controladores, ni lo que se usa mucho. Armá el plan solo con los que conviene desactivar, primero el que más demora. Si está bien así, decilo y no armes un plan." },
        { "partida", "Terminé de jugar. Con lo que midió NitroSweep en la partida, decime en 3 o 4 frases cortas qué limitó el rendimiento y armá el plan para que la próxima partida ande mejor, primero lo que más FPS da. No propongas lo que ya está hecho." } };
    // Más datos para jugar: el equipo, qué conviene mejorar, los FPS medidos y la partida que terminó.
    public static List<string> GameLines(string folder, AskSession session, Func<UpgradeFacts> look = null)
    {
        var lines = new List<string>(); if (session != null) lines.Add("Partida recién terminada: " + session.Name + ", " + session.Minutes + " minutos con el modo juego" + (session.Fps > 0 ? ". FPS en promedio: " + session.Fps + "; en los peores momentos: " + session.Low : ". No se midieron los FPS: en Juegos se activan con «Activar FPS»") + ". Procesador en promedio al " + session.Cpu + " %, memoria hasta el " + session.Memory + " %" + (session.Quieted > 0 ? ". Frené " + session.Quieted + " programas de fondo mientras jugaba" : "") + ".");
        try
        {
            UpgradeFacts pc = look != null ? look() : UpgradeFacts.Read(folder); lines.Add("Equipo para jugar: procesador " + pc.Pc.Processor + ", placa de video " + (pc.Pc.Card.Length > 0 ? pc.Pc.Card : "sin datos") + ", " + pc.Pc.Ram + " GB de memoria en " + pc.Pc.Modules + " módulos" + (pc.Pc.Slots > 0 ? " (" + pc.Pc.Slots + " ranuras)" : "") + (pc.Portable ? ", es una portátil" : "") + ".");
            lines.Add("Qué conviene mejorar del equipo: " + Join(Upgrade.Advice(pc).Select(one => one.Part + ": " + one.State + " (" + Dot(one.What) + ")"), "; ") + ".");
        }
        catch (Exception) { }
        try { List<FpsTest> tests = FpsBook.Tests(FpsBook.Read(folder)).Take(3).ToList(); if (tests.Count > 0) lines.Add("FPS medidos con y sin modo juego: " + Join(tests.Select(FpsBook.Say), " ")); } catch (Exception) { } return lines;
    }
    public static AskAnswer Review(string folder, string kind, AskData data, AskSession session, AskJob job, Func<AskData, string> look = null, Func<UpgradeFacts> pc = null)
    {
        string question; if (!Reviews.TryGetValue(kind, out question)) throw new InvalidOperationException("No sé qué revisar."); data.Extra = kind == "optimizar" || kind == "arranque" ? new List<string>() : GameLines(folder, session, pc); data.StartDetail = kind == "arranque"; AskAnswer made = Ask(folder, question, new List<AskTurn>(), data, job, look);
        // En la página Arranque el plan es solo del arranque.
        if (kind == "arranque") { made.Items = made.Items.FindAll(one => one.Kind == "Arranque"); if (made.Items.Count == 0) made.Action = ""; } return made;
    }

    // ---- Preguntar

    // El texto de la respuesta mientras el JSON todavía está llegando.
    public static string Partial(string json)
    {
        Match found = Regex.Match(json, "\"respuesta\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\u[0-9a-fA-F]{4}|\\\\[^u])*)"); if (!found.Success) return "";
        return Regex.Replace(found.Groups[1].Value, @"\\(?:u([0-9a-fA-F]{4})|(.))", m => { if (m.Groups[1].Success) return ((char)Convert.ToInt32(m.Groups[1].Value, 16)).ToString(); string c = m.Groups[2].Value; return c == "n" ? "\n" : c == "t" ? " " : c == "r" || c == "b" || c == "f" ? "" : c; });
    }
    // Sin las marcas de Markdown ni los códigos del plan, que algunos modelos ponen igual.
    public static string Clean(string text)
    {
        text = Regex.Replace(text.Replace("\r", ""), @"\*\*|__|`", ""); text = Regex.Replace(text, @"(?m)^\s*#{1,6}\s+", ""); text = Regex.Replace(text, @" ?[\[(][a-z]\d{1,2}(?:(?:, ?| y )[a-z]\d{1,2})*[\])]", ""); text = Regex.Replace(text, @"(?m)^\s*[-*]\s+", "•  "); return Regex.Replace(text, "\n{3,}", "\n\n").Trim();
    }
    // Qué contestó y qué propone. Lo que no está en la lista de acciones no vale.
    public static AskAnswer Read(string text)
    {
        text = Regex.Replace(text, "(?s)<think>.*?(</think>|$)", "").Trim(); var made = new AskAnswer(); string json = Regex.Replace(text, @"^```(?:json)?\s*|\s*```$", ""); if (!json.StartsWith("{", StringComparison.Ordinal)) { made.Text = Clean(text); return made; }
        made.Text = Clean(Partial(json)); Match action = Regex.Match(json, "\"accion\"\\s*:\\s*\"([a-z-]+)\""), list = Regex.Match(json, "\"elementos\"\\s*:\\s*\\[([^\\]]*)\\]"); if (action.Success && ButtonOf(action.Groups[1].Value) != null) made.Action = action.Groups[1].Value;
        if (made.Action == "plan" && list.Success) made.Codes = Regex.Matches(list.Groups[1].Value, "\"([a-z]\\d{1,2})\"").Cast<Match>().Select(m => m.Groups[1].Value).Distinct().ToList(); return made;
    }
    // La charla viaja entera en cada pedido, porque no se le pide a Google que la guarde. Va solo lo último.
    public static string Input(string question, List<AskTurn> before)
    {
        List<AskTurn> turns = before.FindAll(one => one.Text.Length > 0 && !one.Failed); if (turns.Count == 0) return question; return "Lo anterior de la charla:\n" + Join(turns.Skip(Math.Max(0, turns.Count - 6)).Select(one => (one.Mine ? "Persona" : "Asistente") + ": " + Limit(one.Text, 1200)), "\n") + "\n\nPregunta de ahora: " + question;
    }
    // Lo escribe la app, no el modelo: probando con un modelo chico, 1 de 2 veces sugirió guardar las fotos en el disco que fallaba.
    public static string DiskWarning(AskData data, string question, string answer)
    {
        List<string> bad = data.Failing(); if (bad.Count == 0) return ""; if (!Regex.IsMatch(answer, @"\b(" + Join(bad, "|") + @")\b") && !Programs.Like(question + " " + answer, "disco|guard|copi|respald|backup|fotos|mover|pasar|disk|save|copy|photo|move")) return "";
        return bad.Count == 1 ? "Ojo: Windows dice que el disco " + bad[0] + " puede fallar. Copiá lo importante a otro disco y no guardes nada nuevo ahí." : "Ojo: Windows dice que los discos " + Join(bad, " y ") + " pueden fallar. Copiá lo importante a otro y no guardes nada nuevo ahí.";
    }
    private sealed class Figure { public string Text, Unit; public double Value; }
    private static List<Figure> Figures(string text)
    {
        var made = new List<Figure>(); foreach (Match m in Regex.Matches(text, @"(\d+(?:[.,]\d+)?)\s*(GB|MB|KB|TB|gigas?|megas?|%|días?|days?|grados?|degrees?|°)", RegexOptions.IgnoreCase))
        {
            string unit = m.Groups[2].Value.ToLowerInvariant(); double times = 1; if (unit == "gb" || unit.StartsWith("giga")) { unit = "b"; times = 1024; } else if (unit == "tb") { unit = "b"; times = 1048576; } else if (unit == "mb" || unit.StartsWith("mega")) unit = "b"; else if (unit == "kb") { unit = "b"; times = 1 / 1024.0; } else if (unit[0] == 'd') unit = "d"; else if (unit[0] == 'g' || unit == "°") unit = "g";
            made.Add(new Figure { Text = m.Value, Unit = unit, Value = times * double.Parse(m.Groups[1].Value.Replace(',', '.'), CultureInfo.InvariantCulture) });
        }
        return made;
    }
    // Cantidades con unidad que no salen de los datos (se acepta redondear). Los modelos a veces inventan o juntan cifras.
    public static List<string> Invented(string answer, string known) { List<Figure> real = Figures(known); return Figures(answer).FindAll(one => !real.Exists(x => x.Unit == one.Unit && Math.Abs(x.Value - one.Value) <= 0.05 * x.Value + (one.Unit == "b" ? 0.5 : 0))).ConvertAll(one => one.Text); }

    public static AskAnswer Ask(string folder, string question, List<AskTurn> before, AskData data, AskJob job, Func<AskData, string> look = null)
    {
        question = question.Trim(); if (question.Length == 0) throw new InvalidOperationException("Escribí una pregunta."); job.Tell("Mirando cómo está tu PC…", false); data.Codes = new Dictionary<string, AskKey>(StringComparer.OrdinalIgnoreCase);
        if (Programs.Like(question, @"arranque|se abren? sol[oa]s?|\bprend|al iniciar|startup|boot")) data.StartDetail = true; string context = look != null ? look(data) : Fresh(folder, data); if (job.Cancel) return new AskAnswer { Cancelled = true };
        // El servidor pide las respuestas en español: con la app en inglés se lo aclaro acá.
        job.Tell(job.Local == null ? "Pensando…" : "Cargando el modelo en tu PC y pensando…", false); string said = Input(question, before); if (Idioma.English) said += "\n\n(Answer in English, not in Spanish.)"; string known = context + " " + question + " " + Join(before.Where(one => one.Mine || one.Done).Select(one => one.Text), " "); bool doubt = false; string final = ""; var made = new AskAnswer();
        // Si da una cifra que no está en los datos, se le pide una vez más; si insiste, se avisa.
        for (int turn = 1; turn <= 2; turn++)
        {
            var raw = new StringBuilder(); Stopwatch painted = Stopwatch.StartNew(); final = "";
            if (job.Local != null) final = LocalChat.Talk(job.Local, context, said, job, text => { raw.Append(text); if (painted.ElapsedMilliseconds >= 80) { job.Tell(Clean(Partial(raw.ToString())), true); painted.Restart(); } });
            else Events(Request(context, said), job, part =>
            {
                string kind = part["event_type"] as string; var delta = part["delta"] as Hashtable; if (kind == "step.delta" && delta != null && delta["type"] as string == "text") raw.Append(delta["text"] as string); if (kind == "interaction.completed") { var end = part["interaction"] as Hashtable; final = end == null ? "" : end["status"] as string; }
                if (painted.ElapsedMilliseconds >= 80) { job.Tell(Clean(Partial(raw.ToString())), true); painted.Restart(); }
            });
            made = Read(raw.ToString()); if (job.Cancel) break; List<string> wrong = Invented(made.Text, known); doubt = wrong.Count > 0; if (!doubt) break;
            if (turn == 1) said += "\n\nTu respuesta anterior fue: " + Limit(made.Text, 1500) + "\nEstas cifras no están en los DATOS: " + Join(wrong) + ". Contestá de nuevo la misma pregunta usando solo cifras copiadas de los DATOS, sin mencionar esta corrección.";
        }
        string warning = DiskWarning(data, question, made.Text); if (warning.Length > 0 && made.Text.Length > 0 && !job.Cancel) made.Text += "\n\n" + warning; if (doubt && made.Text.Length > 0) made.Text += "\n\nNo pude confirmar alguna de estas cifras: mirala en su página.";
        if (made.Text.Length == 0 && !job.Cancel) throw new InvalidOperationException(job.Local == null ? "Gemini no contestó nada. Probá de nuevo." : "El modelo no contestó nada. Probá de nuevo o elegí otro en «Quién contesta».");
        // Solo lo que de verdad estaba en la lista. Un plan sin nada adentro no se ofrece.
        made.Items = made.Codes.Where(data.Codes.ContainsKey).Select(one => data.Codes[one]).ToList(); if (job.Cancel || (made.Action == "plan" && made.Items.Count == 0)) made.Action = ""; made.Cancelled = job.Cancel; made.Cut = final == "incomplete"; return made;
    }

    // ---- El plan: de lo elegido a cosas de verdad. Todo sale de las listas de la app, con los mismos cuidados que en cada página.

    public static List<AskItem> Plan(List<AskKey> chosen, List<CacheRow> rows, List<Suggestion> ideas, List<StartupEntry> starts, List<TweakState> tweaks, Hashtable settings)
    {
        Func<string, string, bool> has = (kind, key) => chosen.Exists(one => one.Kind == kind && Programs.Same(one.Key, key)); Func<string, bool> on = name => settings[name] is bool && (bool)settings[name]; var made = new List<AskItem>();
        foreach (CacheRow one in rows) if (one.Bytes > 0 && string.IsNullOrEmpty(one.Entry.Admin) && has("Cache", one.Entry.Name)) made.Add(new AskItem { Kind = "Cache", Id = "cache|" + one.Entry.Name, Group = "Limpieza", Name = one.Entry.Name, Note = one.Open ? "Está abierta: si no la cerrás antes, la salto." : "Se vuelve a crear sola.", Bytes = one.Bytes, Source = one });
        foreach (Suggestion one in ideas) if (one.Confidence == "Alta" && has("Sugerencia", one.Category)) made.Add(new AskItem { Kind = "Sugerencia", Id = "sugerencia|" + one.Id, Group = one.Unify ? "Unificar" : "A la cuarentena", Name = one.Name, Note = one.Reason + ".", Bytes = one.Bytes, Source = one });
        foreach (StartupEntry one in starts) if (one.On && !one.Careful && has("Arranque", one.Id)) made.Add(new AskItem { Kind = "Arranque", Id = "arranque|" + one.Id, Group = "Arranque", Name = "Que " + one.Name + " no se abra solo", Note = string.IsNullOrEmpty(one.Reason) ? "Sigue instalado: lo abrís cuando lo necesites." : one.Reason, Admin = one.Admin, Source = one });
        foreach (TweakState one in tweaks) if (one.State != "Bien" && one.Group != "Seguridad" && has("Ajuste", one.Id)) made.Add(new AskItem { Kind = "Ajuste", Id = one.Id, Group = one.Group, Name = one.Name, Note = one.Cost, Admin = one.Admin, Source = one });
        if (has("Modo", "dormir") && !on("DormirFondo")) made.Add(new AskItem { Kind = "Modo", Id = "dormir", Group = "Segundo plano", Name = "Dormir lo que no uso", Note = "Lo que no usás trabaja al mínimo, sin cerrarse. Se despierta al abrirlo." });
        if (has("Modo", "juego") && !on("ModoJuego")) made.Add(new AskItem { Kind = "Modo", Id = "juego", Group = "Juegos", Name = "Activar el modo juego", Note = "Al abrir un juego, lo demás trabaja al mínimo." + (on("Bandeja") ? "" : " Activa también el piloto automático, que limpia lo seguro.") }); return made;
    }
    public sealed class PlanDone { public List<CacheResult> Clean = new List<CacheResult>(); public List<Suggestion> Moved = new List<Suggestion>(); public long MovedBytes; public int Kept, Joined; public List<TweakResult> Changes = new List<TweakResult>(); public List<string> Failed = new List<string>(); public List<TweakState> Tweaks; public int Modes; }
    // all: también lo que la persona destildó, para que la IA local aprenda.
    public static PlanDone Run(string folder, List<AskItem> all, List<AskItem> chosen, int level, Action<string> says)
    {
        var made = new PlanDone(); List<CacheEntry> rows = chosen.Where(one => one.Kind == "Cache").Select(one => ((CacheRow)one.Source).Entry).ToList(); if (rows.Count > 0) made.Clean = new Cleaner(folder).Clean(rows, "Manual", says); List<Suggestion> ideas = chosen.Where(one => one.Kind == "Sugerencia").Select(one => (Suggestion)one.Source).ToList();
        if (ideas.Count > 0) { var by = new Suggester(folder); foreach (Suggestion one in ideas) { says("Moviendo " + one.Name + "…"); try { long bytes = by.Apply(one, "Manual"); if (one.Unify) made.Joined++; else { made.Kept++; made.MovedBytes += bytes; } made.Moved.Add(one); } catch (Exception fault) { made.Failed.Add(one.Name + " (" + fault.Message + ")"); } } if (made.Moved.Count > 0) Suggester.Decide(folder, made.Moved, true); }
        List<string> ids = chosen.FindAll(one => one.Kind == "Ajuste" || one.Kind == "Arranque").ConvertAll(one => one.Id);
        if (ids.Count > 0) made.Changes = SystemAnalysis.Apply(folder, all.FindAll(one => one.Kind == "Ajuste" || one.Kind == "Arranque").ConvertAll(one => new PlanItem { Kind = one.Kind, Id = one.Id, Group = one.Group, Name = one.Name, Cost = one.Note, Admin = one.Admin, Start = one.Source as StartupEntry }), ids, level, says);
        made.Failed.AddRange(made.Changes.FindAll(one => !one.Ok).ConvertAll(one => one.Name + " (" + one.Why + ")")); made.Modes = chosen.Count(one => one.Kind == "Modo"); says("Revisando los ajustes…"); made.Tweaks = new Tweaker(folder).States(); return made;
    }
    public static string Say(PlanDone done)
    {
        var parts = new List<string>(); if (done.Clean.Count > 0) parts.Add("Liberé " + Data.Size(done.Clean.Sum(one => one.Bytes)) + "."); if (done.Kept > 0) parts.Add("Moví " + done.Kept + " a la cuarentena (" + Data.Size(done.MovedBytes) + ")."); if (done.Joined > 0) parts.Add("Unifiqué " + done.Joined + " repetidos.");
        int changes = done.Changes.Count(one => one.Ok) + done.Modes; if (changes > 0) parts.Add("Hice " + changes + (changes == 1 ? " cambio" : " cambios") + " en Windows y la app."); List<string> skipped = done.Clean.Where(one => one.Skipped).Select(one => one.Name).Distinct().ToList(); if (skipped.Count > 0) parts.Add("Salté " + Join(skipped) + ": estaba en uso.");
        if (done.Failed.Count > 0) parts.Add("No pude con " + Join(done.Failed) + "."); if (done.Changes.Exists(one => one.Ok && one.Restart == "equipo")) parts.Add("Reiniciá la compu para terminar."); else if (done.Changes.Exists(one => one.Ok && one.Restart == "sesion")) parts.Add("Cerrá la sesión y volvé a entrar para terminar.");
        if (parts.Count == 0) parts.Add("No hizo falta cambiar nada."); return Join(parts, " ");
    }
}

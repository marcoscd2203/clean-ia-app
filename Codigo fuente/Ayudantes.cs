using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

// ---------------------------------------------------------------- Ventana y tema

// El idioma. Los textos de los scripts ya vienen traducidos (Traducir.ps1); acá se traducen, al mostrarlas,
// las palabras que el programa usa también por dentro: nombres de páginas, estados, columnas.
public static class Idioma
{
    // Una frase con datos: los pedazos fijos en español y la traducción, con {0}, {1}… donde van los datos.
    private sealed class Phrase { public string[] Fixed; public string English; public int Letters; }
    private static System.Collections.Generic.Dictionary<string, string> words;
    private static System.Collections.Generic.List<Phrase> phrases = new System.Collections.Generic.List<Phrase>();
    private static readonly System.Collections.Generic.Dictionary<string, string> known = new System.Collections.Generic.Dictionary<string, string>(StringComparer.Ordinal);
    private static readonly System.Text.RegularExpressions.Regex hole = new System.Text.RegularExpressions.Regex(@"\{\d\}");
    public static bool English { get { return words != null; } }
    public static System.Globalization.CultureInfo Culture { get { return System.Globalization.CultureInfo.GetCultureInfo(English ? "en-US" : "es-AR"); } }

    // Un renglón por texto: español, tabulación, inglés. Vacío: español.
    public static void Load(string table)
    {
        lock (known) known.Clear();
        if (string.IsNullOrEmpty(table)) { words = null; phrases = new System.Collections.Generic.List<Phrase>(); return; }
        var read = new System.Collections.Generic.Dictionary<string, string>(StringComparer.Ordinal); var made = new System.Collections.Generic.List<Phrase>();
        foreach (string line in table.Split('\n'))
        {
            string[] pair = line.TrimEnd('\r').Split('\t'); if (pair.Length != 2) continue;
            string from = pair[0].Replace("\\n", "\n"), to = pair[1].Replace("\\n", "\n"); read[from] = to;
            if (!hole.IsMatch(from)) continue;
            var one = new Phrase { Fixed = hole.Split(from), English = to }; foreach (string part in one.Fixed) foreach (char c in part) if (char.IsLetter(c)) one.Letters++;
            // «{0} de {1}» aparece en cualquier texto: solo, no alcanza para saber que es esa frase.
            if (one.Letters >= 4) made.Add(one);
        }
        // La que más letras tiene en común es la más precisa.
        made.Sort((a, b) => b.Letters.CompareTo(a.Letters)); phrases = made; words = read;
    }

    public static string T(string text) { return words == null || string.IsNullOrEmpty(text) ? text : Find(text, 0); }

    private static string Find(string text, int depth)
    {
        string found; var table = words; if (table == null) return text; if (table.TryGetValue(text, out found)) return found;
        if (depth > 6 || text.Length > 6000) return text;
        lock (known) if (known.TryGetValue(text, out found)) return found;
        found = Near(text) ?? Fill(text, depth) ?? Bare(text, depth) ?? Pieces(text, depth);
        lock (known) { if (known.Count > 3000) known.Clear(); known[text] = found; }
        return found;
    }

    // «Listo.» cuando la frase conocida es «Listo», y «5 orígenes» cuando es « orígenes».
    private static string Near(string text)
    {
        string found; if (text.EndsWith(".", StringComparison.Ordinal) && words.TryGetValue(text.Substring(0, text.Length - 1), out found)) return found + ".";
        int at = 0; while (at < text.Length && (char.IsDigit(text[at]) || text[at] == '.' || text[at] == ',')) at++;
        if (at > 0 && at < text.Length && words.TryGetValue(text.Substring(at), out found)) return text.Substring(0, at) + found;
        if (at > 0 && at < text.Length - 1 && text[at] == ' ' && words.TryGetValue(text.Substring(at + 1), out found)) return text.Substring(0, at + 1) + found;
        // «en» solo es muy corto para reconocer una frase; adelante de una cantidad, sí.
        if (text.Length > 3 && text.StartsWith("en ", StringComparison.Ordinal) && char.IsDigit(text[3]) && (found = Near(text.Substring(3))) != null) return "in " + found;
        return null;
    }
    // Una frase conocida entera, sin partirla. Nada, si no lo es.
    private static string Whole(string text, int depth)
    {
        string found; if (depth > 6) return null; return words.TryGetValue(text, out found) ? found : Near(text) ?? Fill(text, depth) ?? Bare(text, depth);
    }
    private static string Bare(string text, int depth)
    {
        string found = text.EndsWith(".", StringComparison.Ordinal) ? Fill(text.Substring(0, text.Length - 1), depth) : null; return found == null ? null : found + ".";
    }

    private static string Fill(string text, int depth)
    {
        foreach (Phrase one in phrases)
        {
            string[] parts = one.Fixed; string last = parts[parts.Length - 1];
            if (!text.StartsWith(parts[0], StringComparison.Ordinal) || !text.EndsWith(last, StringComparison.Ordinal)) continue;
            int at = parts[0].Length, end = text.Length - last.Length; if (end < at) continue; var data = new string[parts.Length - 1]; bool fits = true;
            for (int i = 1; i < parts.Length - 1 && fits; i++) { int next = text.IndexOf(parts[i], at, end - at, StringComparison.Ordinal); if (next < 0) fits = false; else { data[i - 1] = text.Substring(at, next - at); at = next + parts[i].Length; } }
            if (!fits) continue; data[data.Length - 1] = text.Substring(at, end - at);
            // Si el dato del final trae otra oración, son dos frases seguidas y no una: lo que sigue se traduce aparte.
            string rest = ""; int cut = last.StartsWith(".", StringComparison.Ordinal) ? data[data.Length - 1].IndexOf(". ", StringComparison.Ordinal) : -1;
            if (cut >= 0) { if (last != "." || one.Letters < 20) continue; rest = data[data.Length - 1].Substring(cut + 1) + "."; data[data.Length - 1] = data[data.Length - 1].Substring(0, cut); }
            return hole.Replace(one.English, m => { int i = m.Value[1] - '0'; return i < data.Length ? Part(data[i], depth + 1) : ""; }) + Part(rest, depth + 1);
        }
        return null;
    }

    // Un texto suelto que viene de juntar otros: por renglones, por oraciones o por la lista que arma.
    private static string Pieces(string text, int depth)
    {
        foreach (string mark in new[] { "\n", ". ", " · ", "; ", ": ", ", ", " (" })
        {
            if (text.IndexOf(mark, StringComparison.Ordinal) < 0) continue; string[] all = text.Split(new[] { mark }, StringSplitOptions.None); bool changed = false; var made = new System.Collections.Generic.List<string>(); string lead = mark == ". " ? " " : mark;
            for (int i = 0; i < all.Length; i++)
            {
                // Hay frases que llevan adentro el mismo separador: primero se prueban los pedazos juntos.
                if (mark == ": " || mark == " · ")
                {
                    string joined = null; int next = Math.Min(all.Length, i + 4); for (; next > i + 1; next--) if (next - i < all.Length && (joined = Whole(string.Join(mark, all, i, next - i), depth + 1)) != null) break;
                    if (joined != null) { made.Add(joined); i = next - 1; changed = true; continue; }
                }
                // El punto es parte de la oración.
                bool dot = mark == ". " && i < all.Length - 1, tail = mark == " (" && i > 0 && all[i].EndsWith(")", StringComparison.Ordinal); string was = all[i], now;
                // Y otras empiezan con él: « · la IA estima {0} %».
                string led = i == 0 || was.Length == 0 ? null : Whole(lead + was + (dot ? "." : ""), depth + 1); if (led != null && led.StartsWith(lead, StringComparison.Ordinal)) { now = led.Substring(lead.Length); if (dot && now.EndsWith(".", StringComparison.Ordinal)) now = now.Substring(0, now.Length - 1); }
                else if (tail) now = Part(was.Substring(0, was.Length - 1), depth + 1) + ")"; else if (dot) { now = Part(was + ".", depth + 1); if (now == was + ".") now = Part(was, depth + 1); else if (now.EndsWith(".", StringComparison.Ordinal)) now = now.Substring(0, now.Length - 1); } else now = Part(was, depth + 1);
                made.Add(now); changed |= now != was;
            }
            if (changed) return string.Join(mark, made.ToArray());
        }
        return text;
    }

    private static string Part(string text, int depth)
    {
        string found = Find(text, depth); if (found != text) return found; string bare = text.Trim(); if (bare.Length == 0 || bare.Length == text.Length) return text;
        int at = text.IndexOf(bare, StringComparison.Ordinal); return text.Substring(0, at) + Find(bare, depth) + text.Substring(at + bare.Length);
    }
}

// Las ayudas que aparecen al apoyar el mouse, en el idioma elegido.
public class Hints : ToolTip { public new void SetToolTip(Control on, string text) { base.SetToolTip(on, Idioma.T(text)); } }

public class TextLabel : Label { public override string Text { get { return base.Text; } set { base.Text = Idioma.T(value); } } }

public static class WindowAppearance
{
    private const int ImmersiveDarkMode = 20;
    private const int WindowCornerPreference = 33;

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
    private static extern int SetWindowTheme(IntPtr window, string appName, string idList);

    public static IMessageFilter GuardWorkInput(IntPtr window)
    {
        var guard = new WorkInputGuard(window);
        Application.AddMessageFilter(guard);
        return guard;
    }

    public static void SetDarkTitleBar(IntPtr window, bool dark)
    {
        int enabled = dark ? 1 : 0;
        DwmSetWindowAttribute(window, ImmersiveDarkMode, ref enabled, sizeof(int));
        int round = 2;
        DwmSetWindowAttribute(window, WindowCornerPreference, ref round, sizeof(int));
    }

    // Oculta la ventana sin dejar de dibujarla: así aparece de una vez, ya completa.
    public static void SetCloaked(IntPtr window, bool cloaked)
    {
        int value = cloaked ? 1 : 0;
        DwmSetWindowAttribute(window, 13, ref value, sizeof(int));
    }

    [DllImport("user32.dll")]
    private static extern bool RedrawWindow(IntPtr window, IntPtr area, IntPtr region, int flags);

    // Dibuja ya mismo la ventana y todo lo que tiene adentro.
    public static void PaintNow(IntPtr window) { RedrawWindow(window, IntPtr.Zero, IntPtr.Zero, 0x1 | 0x4 | 0x80 | 0x100 | 0x400); }

    // Frena el dibujo mientras se cambian varias cosas y después las muestra juntas.
    public static void HoldPainting(IntPtr window) { SendMessage(window, 0x0B, IntPtr.Zero, IntPtr.Zero); }
    public static void ReleasePainting(IntPtr window) { SendMessage(window, 0x0B, (IntPtr)1, IntPtr.Zero); PaintNow(window); }

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr window, int message, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "SendMessageW")]
    private static extern IntPtr SendText(IntPtr window, int message, IntPtr wParam, string text);

    // Texto de ayuda que se ve mientras una caja está vacía.
    public static void SetCue(IntPtr textBox, string text) { SendText(textBox, 0x1501, (IntPtr)1, text); }

    // Tema visual de Windows para un control (por ejemplo DarkMode_CFD en combos).
    public static void SetTheme(IntPtr control, string name)
    {
        SetWindowTheme(control, name, null);
    }

    // Barras de desplazamiento y casillas oscuras en listas.
    public static void SetControlTheme(IntPtr control, bool dark)
    {
        SetWindowTheme(control, dark ? "DarkMode_Explorer" : "Explorer", null);
        IntPtr header = SendMessage(control, 0x101F, IntPtr.Zero, IntPtr.Zero);
        if (header != IntPtr.Zero)
            SetWindowTheme(header, dark ? "DarkMode_ItemsView" : "ItemsView", null);
    }
}

internal sealed class WorkInputGuard : IMessageFilter
{
    private readonly IntPtr window;

    internal WorkInputGuard(IntPtr window)
    {
        this.window = window;
    }

    [DllImport("user32.dll")]
    private static extern bool IsChild(IntPtr parent, IntPtr child);

    public bool PreFilterMessage(ref Message message)
    {
        int id = message.Msg;
        bool input = (id >= 0x100 && id <= 0x109) ||
                     (id >= 0x200 && id <= 0x20E) || id == 0x7B;
        return input && (message.HWnd == window || IsChild(window, message.HWnd));
    }
}

// ---------------------------------------------------------------- Papelera

public static class DriveRecycleBin
{
    [StructLayout(LayoutKind.Sequential)]
    public struct Usage
    {
        public uint StructSize;
        public long Bytes;
        public long Items;
    }

    public class PurgeResult
    {
        public long Bytes { get; set; }
        public int Items { get; set; }
        public int Failed { get; set; }
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SHQueryRecycleBin(string root, ref Usage usage);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SHEmptyRecycleBin(IntPtr parent, string root, uint flags);

    public static Usage Query(string root)
    {
        var usage = new Usage { StructSize = (uint)Marshal.SizeOf(typeof(Usage)) };
        Marshal.ThrowExceptionForHR(SHQueryRecycleBin(root, ref usage));
        return usage;
    }

    public static void Empty(IntPtr parent, string root)
    {
        int result = SHEmptyRecycleBin(parent, root, 1);
        const int Cancelled = unchecked((int)0x800704C7);
        const int Empty = unchecked((int)0x8000FFFF);
        if (result != Cancelled && result != Empty)
            Marshal.ThrowExceptionForHR(result);
    }

    // Cuánto borraría PurgeOlderThan, sin tocar nada.
    public static PurgeResult MeasureOlderThan(string root, int days)
    {
        var result = new PurgeResult();
        string sid = System.Security.Principal.WindowsIdentity.GetCurrent().User.Value;
        string folder = Path.Combine(root, "$Recycle.Bin", sid);
        if (!Directory.Exists(folder))
            return result;
        DateTime limit = DateTime.UtcNow.AddDays(-days);
        foreach (string info in Directory.GetFiles(folder, "$I*"))
        {
            try
            {
                using (var reader = new BinaryReader(File.OpenRead(info)))
                {
                    long version = reader.ReadInt64();
                    if (version != 1 && version != 2)
                        continue;
                    long size = reader.ReadInt64();
                    if (DateTime.FromFileTimeUtc(reader.ReadInt64()) > limit)
                        continue;
                    result.Items++;
                    result.Bytes += Math.Max(0, size);
                }
            }
            catch (IOException) { result.Failed++; }
            catch (UnauthorizedAccessException) { result.Failed++; }
        }
        return result;
    }

    // Borra de la Papelera del usuario actual lo que se eliminó hace más de "days" días,
    // igual que el Sensor de almacenamiento de Windows. Cada elemento es un par $I (datos) y $R (contenido).
    public static PurgeResult PurgeOlderThan(string root, int days)
    {
        var result = new PurgeResult();
        string sid = System.Security.Principal.WindowsIdentity.GetCurrent().User.Value;
        string folder = Path.Combine(root, "$Recycle.Bin", sid);
        if (!Directory.Exists(folder))
            return result;
        DateTime limit = DateTime.UtcNow.AddDays(-days);
        foreach (string info in Directory.GetFiles(folder, "$I*"))
        {
            try
            {
                long size;
                DateTime deleted;
                using (var reader = new BinaryReader(File.OpenRead(info)))
                {
                    long version = reader.ReadInt64();
                    if (version != 1 && version != 2)
                        continue;
                    size = reader.ReadInt64();
                    deleted = DateTime.FromFileTimeUtc(reader.ReadInt64());
                }
                if (deleted > limit)
                    continue;
                string content = Path.Combine(folder, "$R" + Path.GetFileName(info).Substring(2));
                if (Directory.Exists(content))
                {
                    string failed = FileTools.DeleteTree(content);
                    if (failed != null) throw new IOException(failed);
                }
                else if (File.Exists(content))
                {
                    File.SetAttributes(content, FileAttributes.Normal);
                    File.Delete(content);
                }
                File.Delete(info);
                result.Items++;
                result.Bytes += Math.Max(0, size);
            }
            catch (IOException) { result.Failed++; }
            catch (UnauthorizedAccessException) { result.Failed++; }
        }
        return result;
    }

    // IFileOperation preserves the Shell's Recycle Bin behavior for large files.
    [ComImport]
    [Guid("947AAB5F-0A5C-4C13-B4D6-4BF7836FC9F8")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IFileOperation
    {
        void Advise(IntPtr sink, out uint cookie);
        void Unadvise(uint cookie);
        void SetOperationFlags(uint flags);
        void SetProgressMessage([MarshalAs(UnmanagedType.LPWStr)] string message);
        void SetProgressDialog(IntPtr dialog);
        void SetProperties(IntPtr properties);
        void SetOwnerWindow(IntPtr parent);
        void ApplyPropertiesToItem(IntPtr item);
        void ApplyPropertiesToItems(IntPtr items);
        void RenameItem(IntPtr item, [MarshalAs(UnmanagedType.LPWStr)] string name, IntPtr sink);
        void RenameItems(IntPtr items, [MarshalAs(UnmanagedType.LPWStr)] string name);
        void MoveItem(IntPtr item, IntPtr destination, [MarshalAs(UnmanagedType.LPWStr)] string name, IntPtr sink);
        void MoveItems(IntPtr items, IntPtr destination);
        void CopyItem(IntPtr item, IntPtr destination, [MarshalAs(UnmanagedType.LPWStr)] string name, IntPtr sink);
        void CopyItems(IntPtr items, IntPtr destination);
        void DeleteItem(IntPtr item, IntPtr sink);
        void DeleteItems(IntPtr items);
        void NewItem(IntPtr destination, uint attributes, [MarshalAs(UnmanagedType.LPWStr)] string name,
            [MarshalAs(UnmanagedType.LPWStr)] string template, IntPtr sink);
        void PerformOperations();
        void GetAnyOperationsAborted([MarshalAs(UnmanagedType.Bool)] out bool aborted);
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int SHCreateItemFromParsingName(string path, IntPtr context, ref Guid interfaceId,
        out IntPtr item);

    public static void Recycle(IntPtr parent, string path)
    {
        var shellItemId = new Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE");
        IntPtr item;
        Marshal.ThrowExceptionForHR(SHCreateItemFromParsingName(path, IntPtr.Zero, ref shellItemId, out item));
        try
        {
            var classId = new Guid("3AD05575-8857-4850-9277-11B85BDB8E09");
            var operation = (IFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(classId));
            try
            {
                const uint silent = 0x0004;
                const uint noConfirmation = 0x0010;
                const uint noConnectedElements = 0x2000;
                const uint warnBeforePermanentDelete = 0x4000;
                const uint recycleOnDelete = 0x00080000;
                operation.SetOwnerWindow(parent);
                operation.SetOperationFlags(silent | noConfirmation | noConnectedElements |
                    warnBeforePermanentDelete | recycleOnDelete);
                operation.DeleteItem(item, IntPtr.Zero);
                operation.PerformOperations();
                bool aborted;
                operation.GetAnyOperationsAborted(out aborted);
                if (aborted || File.Exists(path) || Directory.Exists(path))
                    throw new IOException(Idioma.T("Windows no pudo enviar el elemento a la Papelera."));
            }
            finally { Marshal.ReleaseComObject(operation); }
        }
        finally { Marshal.Release(item); }
    }
}

// ---------------------------------------------------------------- Uso del disco

public static class DriveUsage
{
    public class Entry
    {
        public string Path { get; set; }
        public long Bytes { get; set; }
        public int Files { get; set; }
        public bool Directory { get; set; }
    }

    public class Result
    {
        public string Folder { get; set; }
        public long Used { get; set; }
        public int Skipped { get; set; }
        public List<Entry> Entries { get; private set; }

        public Result()
        {
            Entries = new List<Entry>();
        }
    }

    public static Task<Result> ScanAsync(string folder)
    {
        return Task.Run(() => Scan(folder));
    }

    // Un archivo con varios enlaces duros (WinSxS y System32, por ejemplo) aparece en varias carpetas con el
    // mismo identificador de archivo. Se lista cada carpeta con su identificador y se cuenta cada archivo una vez.
    private struct Item
    {
        public string Name;
        public FileAttributes Attributes;
        public long Length;
        public long Id;
    }

    private const uint FileListDirectory = 0x1;
    private const uint ShareAll = 0x7;
    private const uint OpenExisting = 3;
    private const uint BackupSemantics = 0x02000000;
    private const int FileIdBothDirectoryInfo = 10;
    private const int ErrorNoMoreFiles = 18;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string name, uint access, uint share,
        IntPtr security, uint disposition, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandleEx(Microsoft.Win32.SafeHandles.SafeFileHandle handle, int infoClass,
        IntPtr buffer, uint size);

    // null: la unidad no da identificadores de archivo (unidades de red, algunos sistemas de archivos).
    private static List<Item> ListFolder(string folder)
    {
        using (var handle = CreateFileW(folder, FileListDirectory, ShareAll, IntPtr.Zero, OpenExisting, BackupSemantics, IntPtr.Zero))
        {
            if (handle.IsInvalid) throw Failure(Marshal.GetLastWin32Error(), folder);
            const int size = 64 * 1024;
            IntPtr buffer = Marshal.AllocHGlobal(size);
            try
            {
                var items = new List<Item>();
                while (true)
                {
                    if (!GetFileInformationByHandleEx(handle, FileIdBothDirectoryInfo, buffer, size))
                    {
                        int error = Marshal.GetLastWin32Error();
                        if (error == ErrorNoMoreFiles) return items;
                        if (error == 1 || error == 50 || error == 87) return null;
                        throw Failure(error, folder);
                    }
                    int offset = 0;
                    while (true)
                    {
                        IntPtr entry = IntPtr.Add(buffer, offset);
                        int nameBytes = Marshal.ReadInt32(entry, 60);
                        string name = Marshal.PtrToStringUni(IntPtr.Add(entry, 104), nameBytes / 2);
                        if (name != "." && name != "..")
                        {
                            items.Add(new Item
                            {
                                Name = name,
                                Length = Marshal.ReadInt64(entry, 40),
                                Attributes = (FileAttributes)Marshal.ReadInt32(entry, 56),
                                Id = Marshal.ReadInt64(entry, 96)
                            });
                        }
                        int next = Marshal.ReadInt32(entry, 0);
                        if (next == 0) break;
                        offset += next;
                    }
                }
            }
            finally { Marshal.FreeHGlobal(buffer); }
        }
    }

    private static Exception Failure(int error, string folder)
    {
        if (error == 5) return new UnauthorizedAccessException(folder);
        return new IOException(folder, new System.ComponentModel.Win32Exception(error));
    }

    // true la primera vez que aparece un archivo. Sin identificador (0 o -1) siempre se cuenta.
    private static bool FirstTime(HashSet<long> seen, long id)
    {
        if (id == 0 || id == -1) return true;
        return seen.Add(id);
    }

    private static void MeasureFolder(string folder, HashSet<long> seen, Entry entry, Result result)
    {
        var folders = new Stack<string>();
        folders.Push(folder);
        while (folders.Count > 0)
        {
            string current = folders.Pop();
            List<Item> items;
            try { items = ListFolder(current); }
            catch (IOException) { result.Skipped++; continue; }
            catch (UnauthorizedAccessException) { result.Skipped++; continue; }
            if (items == null) { result.Skipped++; continue; }
            foreach (Item item in items)
            {
                if ((item.Attributes & FileAttributes.ReparsePoint) != 0) { result.Skipped++; continue; }
                if ((item.Attributes & FileAttributes.Directory) != 0) { folders.Push(Path.Combine(current, item.Name)); continue; }
                if (!FirstTime(seen, item.Id)) continue;
                entry.Bytes += item.Length;
                entry.Files++;
            }
        }
    }

    private static Result Scan(string folder)
    {
        var directory = new DirectoryInfo(folder);
        List<Item> top;
        try { top = ListFolder(directory.FullName); }
        catch (IOException) { top = null; }
        if (top == null) return ScanPlain(directory);

        var result = new Result { Folder = directory.FullName };
        var seen = new HashSet<long>();
        // Primero los archivos sueltos y después las carpetas, para que el resultado no dependa del orden.
        foreach (Item item in top)
        {
            if ((item.Attributes & FileAttributes.ReparsePoint) != 0) { result.Skipped++; continue; }
            if ((item.Attributes & FileAttributes.Directory) != 0) continue;
            var entry = new Entry { Path = Path.Combine(directory.FullName, item.Name), Directory = false };
            if (FirstTime(seen, item.Id)) { entry.Bytes = item.Length; entry.Files = 1; }
            result.Entries.Add(entry);
        }
        foreach (Item item in top)
        {
            if ((item.Attributes & (FileAttributes.ReparsePoint | FileAttributes.Directory)) != FileAttributes.Directory) continue;
            var entry = new Entry { Path = Path.Combine(directory.FullName, item.Name), Directory = true };
            MeasureFolder(entry.Path, seen, entry, result);
            result.Entries.Add(entry);
        }
        Finish(result, directory);
        return result;
    }

    private static void Finish(Result result, DirectoryInfo directory)
    {
        result.Entries.Sort((left, right) => right.Bytes.CompareTo(left.Bytes));
        string root = Path.GetPathRoot(directory.FullName);
        if (string.Equals(root, directory.FullName, StringComparison.OrdinalIgnoreCase))
        {
            var drive = new DriveInfo(root);
            result.Used = drive.TotalSize - drive.TotalFreeSpace;
        }
        else
        {
            foreach (var entry in result.Entries)
                result.Used += entry.Bytes;
        }
    }

    // Recorrido de antes, para unidades que no dan identificadores de archivo.
    private static Result ScanPlain(DirectoryInfo directory)
    {
        var result = new Result { Folder = directory.FullName };
        foreach (FileSystemInfo item in directory.EnumerateFileSystemInfos())
        {
            if ((item.Attributes & FileAttributes.ReparsePoint) != 0)
            {
                result.Skipped++;
                continue;
            }
            try
            {
                var dir = item as DirectoryInfo;
                var entry = new Entry { Path = item.FullName, Directory = dir != null };
                if (dir == null)
                {
                    entry.Bytes = ((FileInfo)item).Length;
                    entry.Files = 1;
                }
                else
                {
                    var size = FileTools.Measure(dir.FullName, 0);
                    entry.Bytes = size.Bytes;
                    entry.Files = size.Files;
                    result.Skipped += size.Skipped;
                }
                result.Entries.Add(entry);
            }
            catch (IOException) { result.Skipped++; }
            catch (UnauthorizedAccessException) { result.Skipped++; }
        }
        Finish(result, directory);
        return result;
    }
}

// ---------------------------------------------------------------- Archivos

public static class FileTools
{
    public class SizeInfo
    {
        public long Bytes { get; set; }
        public int Files { get; set; }
        public int Skipped { get; set; }
        public DateTime LastUse { get; set; }
    }

    public class DeleteResult
    {
        public long Bytes { get; set; }
        public int Files { get; set; }
        public int Failed { get; set; }
        public string FirstError { get; set; }
    }

    private static bool IsLink(FileSystemInfo item)
    {
        return (item.Attributes & FileAttributes.ReparsePoint) != 0;
    }

    private static DateTime LastUseOf(FileSystemInfo item)
    {
        DateTime write = item.LastWriteTimeUtc;
        DateTime access = item.LastAccessTimeUtc;
        return access > write ? access : write;
    }

    // Mide una carpeta o archivo sin seguir enlaces. minAgeDays > 0 cuenta solo archivos sin modificar en ese plazo.
    public static SizeInfo Measure(string path, int minAgeDays)
    {
        var info = new SizeInfo { LastUse = DateTime.MinValue };
        DateTime limit = DateTime.UtcNow.AddDays(-minAgeDays);
        if (File.Exists(path))
        {
            var file = new FileInfo(path);
            if (minAgeDays <= 0 || file.LastWriteTimeUtc <= limit)
            {
                info.Bytes = file.Length;
                info.Files = 1;
            }
            info.LastUse = LastUseOf(file);
            return info;
        }
        var folders = new Stack<DirectoryInfo>();
        folders.Push(new DirectoryInfo(path));
        while (folders.Count > 0)
        {
            try
            {
                foreach (FileSystemInfo child in folders.Pop().EnumerateFileSystemInfos())
                {
                    if (IsLink(child)) { info.Skipped++; continue; }
                    var folder = child as DirectoryInfo;
                    if (folder != null) { folders.Push(folder); continue; }
                    var file = (FileInfo)child;
                    DateTime use = LastUseOf(file);
                    if (use > info.LastUse) info.LastUse = use;
                    if (minAgeDays > 0 && file.LastWriteTimeUtc > limit) continue;
                    info.Bytes += file.Length;
                    info.Files++;
                }
            }
            catch (IOException) { info.Skipped++; }
            catch (UnauthorizedAccessException) { info.Skipped++; }
        }
        return info;
    }

    // Un enlace adentro de una carpeta. Tipo: «union» (junction), «simbolico» u «otro» (no se sabe copiar).
    public class FolderLink { public string Path; public string Kind; public string Target; public bool Directory; }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string name, uint access, uint share,
        IntPtr security, uint disposition, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DeviceIoControl(Microsoft.Win32.SafeHandles.SafeFileHandle handle, uint code, IntPtr input, int inputSize,
        byte[] output, int outputSize, out int returned, IntPtr overlapped);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.I1)]
    private static extern bool CreateSymbolicLinkW(string link, string target, int flags);

    // Los enlaces que hay adentro de una carpeta, sin entrar en ellos. Path es relativo a root.
    public static List<FolderLink> FindLinks(string root)
    {
        var found = new List<FolderLink>();
        root = new DirectoryInfo(root).FullName.TrimEnd('\\');
        var folders = new Stack<DirectoryInfo>();
        folders.Push(new DirectoryInfo(root));
        while (folders.Count > 0)
            foreach (FileSystemInfo child in folders.Pop().GetFileSystemInfos())
            {
                var folder = child as DirectoryInfo;
                if (!IsLink(child)) { if (folder != null) folders.Push(folder); continue; }
                FolderLink link = ReadLink(child.FullName);
                link.Directory = folder != null;
                link.Path = child.FullName.Substring(root.Length + 1);
                found.Add(link);
            }
        return found;
    }

    private static FolderLink ReadLink(string path)
    {
        var link = new FolderLink { Kind = "otro" };
        // Sin pedir acceso al contenido, sin seguir el enlace (OPEN_REPARSE_POINT) y admitiendo carpetas (BACKUP_SEMANTICS).
        using (var handle = CreateFileW(path, 0, 7, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero))
        {
            var data = new byte[16 * 1024];
            int size;
            if (handle.IsInvalid || !DeviceIoControl(handle, 0x000900A8, IntPtr.Zero, 0, data, data.Length, out size, IntPtr.Zero)) return link;
            uint tag = BitConverter.ToUInt32(data, 0);
            bool symbolic = tag == 0xA000000C;
            if (!symbolic && tag != 0xA0000003) return link;
            string target = System.Text.Encoding.Unicode.GetString(data, (symbolic ? 20 : 16) + BitConverter.ToUInt16(data, 8), BitConverter.ToUInt16(data, 10));
            if (target.StartsWith("\\??\\UNC\\")) target = "\\\\" + target.Substring(8);
            else if (target.StartsWith("\\??\\")) target = target.Substring(4);
            // Una unidad montada en una carpeta no es un enlace que se pueda copiar.
            if (target.StartsWith("Volume{", StringComparison.OrdinalIgnoreCase)) return link;
            link.Target = target;
            link.Kind = symbolic ? "simbolico" : "union";
        }
        return link;
    }

    // false: Windows no dio permiso. Con el modo de desarrollador activado no hace falta ser administrador.
    public static bool CreateSymbolicLink(string path, string target, bool directory)
    {
        return CreateSymbolicLinkW(path, target, directory ? 3 : 2);
    }

    // Borra definitivamente los archivos de una caché. Un archivo abierto por otra aplicación se deja como está.
    public static DeleteResult DeleteFiles(string root, int minAgeDays)
    {
        return DeleteFiles(root, minAgeDays, new string[0]);
    }

    private static void DeleteOne(FileInfo file, DeleteResult result)
    {
        try
        {
            long length = file.Length;
            if ((file.Attributes & FileAttributes.ReadOnly) != 0)
                file.Attributes &= ~FileAttributes.ReadOnly;
            // Sin compartir lectura ni escritura: si otro proceso lo tiene abierto, falla y se omite.
            using (new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.Delete))
                File.Delete(file.FullName);
            result.Bytes += length;
            result.Files++;
        }
        catch (Exception error)
        {
            if (!(error is IOException) && !(error is UnauthorizedAccessException)) throw;
            result.Failed++;
            if (result.FirstError == null) result.FirstError = file.FullName + " — " + error.Message;
        }
    }

    private static void DeleteBatch(List<FileInfo> files, DeleteResult result)
    {
        if (files.Count < 8) foreach (FileInfo file in files) DeleteOne(file, result);
        else
        {
            var fault = new Exception[1];
            System.Threading.Tasks.Parallel.ForEach(files, new System.Threading.Tasks.ParallelOptions { MaxDegreeOfParallelism = Math.Max(1, Math.Min(4, Environment.ProcessorCount / 2)) }, () => new DeleteResult(), (file, state, own) =>
            {
                try { DeleteOne(file, own); } catch (Exception error) { lock (fault) if (fault[0] == null) fault[0] = error; state.Stop(); }
                return own;
            }, own => { lock (result) { result.Bytes += own.Bytes; result.Files += own.Files; result.Failed += own.Failed; if (result.FirstError == null) result.FirstError = own.FirstError; } });
            if (fault[0] != null) { files.Clear(); throw fault[0]; }
        }
        files.Clear();
    }

    // Se pregunta antes de cada archivo, solo en el hilo que lo puso: una caché de miles de archivos también se puede cortar a la mitad.
    [ThreadStatic] public static Func<bool> Go;

    // root: una carpeta o un solo archivo. excluded: carpetas (rutas completas) que no se tocan.
    public static DeleteResult DeleteFiles(string root, int minAgeDays, string[] excluded)
    {
        var result = new DeleteResult();
        if (File.Exists(root))
        {
            var only = new FileInfo(root);
            if (!IsLink(only) && (only.Attributes & FileAttributes.System) == 0 && (minAgeDays <= 0 || only.LastWriteTimeUtc <= DateTime.UtcNow.AddDays(-minAgeDays))) DeleteOne(only, result);
            return result;
        }
        var skip = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string path in excluded ?? new string[0])
            skip.Add(path.TrimEnd('\\'));
        DateTime limit = DateTime.UtcNow.AddDays(-minAgeDays);
        var folders = new Stack<DirectoryInfo>();
        var visited = new List<DirectoryInfo>();
        var batch = new List<FileInfo>();
        folders.Push(new DirectoryInfo(root));
        while (folders.Count > 0)
        {
            DirectoryInfo current = folders.Pop();
            visited.Add(current);
            FileSystemInfo[] children;
            try { children = current.GetFileSystemInfos(); }
            catch (IOException) { continue; }
            catch (UnauthorizedAccessException) { continue; }
            foreach (FileSystemInfo child in children)
            {
                if (IsLink(child)) continue;
                var folder = child as DirectoryInfo;
                if (folder != null) { if (!skip.Contains(folder.FullName)) folders.Push(folder); continue; }
                var file = (FileInfo)child;
                if ((file.Attributes & FileAttributes.System) != 0) continue;
                if (minAgeDays > 0 && file.LastWriteTimeUtc > limit) continue;
                // Borra de a cuatro a la vez, en tandas chicas. Si hay que cortar, termina la tanda y para.
                if (Go != null && !Go()) { DeleteBatch(batch, result); return result; }
                batch.Add(file);
                if (batch.Count >= 64) DeleteBatch(batch, result);
            }
        }
        DeleteBatch(batch, result);
        // Quita subcarpetas vacías, nunca la raíz de la caché.
        for (int index = visited.Count - 1; index > 0; index--)
        {
            try { visited[index].Delete(false); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        return result;
    }

    // Borra una carpeta entera, también lo marcado como solo lectura: Directory.Delete se frena ahí con «Acceso denegado».
    // Sigue aunque algo falle y no entra en los enlaces: quita el enlace y deja su destino. Devuelve null o el primer error.
    public static string DeleteTree(string path)
    {
        string error = null;
        var root = new DirectoryInfo(path);
        if (!root.Exists) return null;
        if (!IsLink(root))
        {
            try
            {
                foreach (FileSystemInfo child in root.GetFileSystemInfos())
                {
                    if (child is DirectoryInfo) { string inner = DeleteTree(child.FullName); if (error == null) error = inner; continue; }
                    try { if (!IsLink(child)) child.Attributes = FileAttributes.Normal; child.Delete(); }
                    catch (IOException e) { if (error == null) error = child.FullName + " \u2014 " + e.Message; }
                    catch (UnauthorizedAccessException e) { if (error == null) error = child.FullName + " \u2014 " + e.Message; }
                }
            }
            catch (IOException e) { if (error == null) error = path + " \u2014 " + e.Message; }
            catch (UnauthorizedAccessException e) { if (error == null) error = path + " \u2014 " + e.Message; }
        }
        if (error != null) return error;
        try
        {
            if (!IsLink(root)) root.Attributes = FileAttributes.Directory;
            root.Delete(false);
        }
        catch (IOException e) { return path + " \u2014 " + e.Message; }
        catch (UnauthorizedAccessException e) { return path + " \u2014 " + e.Message; }
        return null;
    }

    // ---- Carpetas que se limpian por bloques: cada subcarpeta (o archivo suelto) es una unidad y se va entera si nadie la toca
    // hace idleDays. Así no se rompe por la mitad algo en uso. containers: carpetas que no son unidades, sino que las contienen.
    // Lo demás sigue la regla archivo por archivo de minAgeDays (0: no se toca).

    private static DateTime NewestOf(FileSystemInfo item)
    {
        // Lo descomprimido conserva fechas viejas: cuenta también cuándo llegó acá.
        DateTime write = item.LastWriteTimeUtc, created = item.CreationTimeUtc;
        return created > write ? created : write;
    }

    private static List<FileSystemInfo> UnitsOf(string root, string[] containers, string[] excluded)
    {
        var inner = new HashSet<string>(containers ?? new string[0], StringComparer.OrdinalIgnoreCase);
        var skip = new HashSet<string>(excluded ?? new string[0], StringComparer.OrdinalIgnoreCase);
        var units = new List<FileSystemInfo>();
        var pending = new Stack<DirectoryInfo>();
        pending.Push(new DirectoryInfo(root));
        while (pending.Count > 0)
        {
            FileSystemInfo[] children;
            try { children = pending.Pop().GetFileSystemInfos(); }
            catch (IOException) { continue; }
            catch (UnauthorizedAccessException) { continue; }
            foreach (FileSystemInfo child in children)
            {
                if (IsLink(child) || skip.Contains(child.FullName)) continue;
                var folder = child as DirectoryInfo;
                if (folder != null && inner.Contains(folder.FullName)) pending.Push(folder);
                else
                {
                    // Si adentro hay algo que no se toca, la unidad entera se deja.
                    bool holds = false;
                    foreach (string path in skip) if (path.StartsWith(child.FullName + "\\", StringComparison.OrdinalIgnoreCase)) holds = true;
                    if (!holds) units.Add(child);
                }
            }
        }
        return units;
    }

    // Un documento abierto desde un correo o un comprimido queda entre los temporales, y puede ser la única copia con tus cambios.
    private static readonly HashSet<string> documents = new HashSet<string>(new[] { ".doc", ".docx", ".docm", ".rtf", ".odt", ".xls", ".xlsx", ".xlsm", ".ods", ".ppt", ".pptx", ".odp",
        ".psd", ".psb", ".xcf", ".kra", ".clip", ".sai", ".sai2", ".ai", ".indd", ".cdr", ".blend", ".prproj", ".aep", ".dwg", ".skp", ".flp", ".als", ".kdbx" }, StringComparer.OrdinalIgnoreCase);

    // Suma los archivos de una unidad. idle: nadie la tocó desde idleLimit. Si algo no se puede leer, no se da por quieta.
    private static SizeInfo ReadUnit(FileSystemInfo unit, DateTime idleLimit, DateTime ageLimit, bool byAge, List<FileInfo> files, out bool idle)
    {
        var all = new SizeInfo(); var old = new SizeInfo();
        var oldFiles = new List<FileInfo>();
        idle = true;
        var pending = new Stack<FileSystemInfo>();
        pending.Push(unit);
        while (pending.Count > 0)
        {
            FileSystemInfo item = pending.Pop();
            DateTime time = NewestOf(item);
            var folder = item as DirectoryInfo;
            if (folder != null)
            {
                if (folder.CreationTimeUtc > idleLimit) idle = false;
                try { foreach (FileSystemInfo child in folder.GetFileSystemInfos()) { if (IsLink(child)) idle = false; else pending.Push(child); } }
                catch (IOException) { idle = false; }
                catch (UnauthorizedAccessException) { idle = false; }
                continue;
            }
            var file = (FileInfo)item;
            if (documents.Contains(file.Extension)) { idle = false; continue; }
            if (time > idleLimit || (file.Attributes & FileAttributes.System) != 0) idle = false;
            all.Bytes += file.Length; all.Files++; files.Add(file);
            if (byAge && time <= ageLimit && (file.Attributes & FileAttributes.System) == 0) { old.Bytes += file.Length; old.Files++; oldFiles.Add(file); }
        }
        if (idle) return all;
        files.Clear(); files.AddRange(oldFiles);
        return old;
    }

    public static SizeInfo MeasureUnits(string root, int idleDays, int minAgeDays, string[] containers, string[] excluded)
    {
        var info = new SizeInfo { LastUse = DateTime.MinValue };
        DateTime idleLimit = DateTime.UtcNow.AddDays(-idleDays), ageLimit = DateTime.UtcNow.AddDays(-minAgeDays);
        foreach (FileSystemInfo unit in UnitsOf(root, containers, excluded))
        {
            bool idle;
            SizeInfo size = ReadUnit(unit, idleLimit, ageLimit, minAgeDays > 0, new List<FileInfo>(), out idle);
            info.Bytes += size.Bytes; info.Files += size.Files;
        }
        return info;
    }

    private static bool InUse(FileInfo file)
    {
        try { using (new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.Delete)) return false; }
        catch (IOException) { return true; }
        catch (UnauthorizedAccessException) { return true; }
    }

    public static DeleteResult DeleteUnits(string root, int idleDays, int minAgeDays, string[] containers, string[] excluded)
    {
        var result = new DeleteResult();
        DateTime idleLimit = DateTime.UtcNow.AddDays(-idleDays), ageLimit = DateTime.UtcNow.AddDays(-minAgeDays);
        foreach (FileSystemInfo unit in UnitsOf(root, containers, excluded))
        {
            bool idle;
            var files = new List<FileInfo>();
            ReadUnit(unit, idleLimit, ageLimit, minAgeDays > 0, files, out idle);
            if (files.Count == 0 && !idle) continue;
            // Un solo archivo abierto alcanza para saber que alguien la está usando: no se toca nada de ella.
            FileInfo busy = files.Find(InUse);
            if (busy != null)
            {
                result.Failed++;
                if (result.FirstError == null) result.FirstError = busy.FullName + " — " + Idioma.T("en uso");
                continue;
            }
            foreach (FileInfo file in files)
            {
                try
                {
                    long length = file.Length;
                    if ((file.Attributes & FileAttributes.ReadOnly) != 0) file.Attributes &= ~FileAttributes.ReadOnly;
                    File.Delete(file.FullName);
                    result.Bytes += length; result.Files++;
                }
                catch (Exception error)
                {
                    if (!(error is IOException) && !(error is UnauthorizedAccessException)) throw;
                    result.Failed++;
                    if (result.FirstError == null) result.FirstError = file.FullName + " — " + error.Message;
                }
            }
            if (idle && unit is DirectoryInfo) DeleteEmptyTree((DirectoryInfo)unit);
        }
        return result;
    }

    private static void DeleteEmptyTree(DirectoryInfo folder)
    {
        try
        {
            foreach (DirectoryInfo child in folder.GetDirectories()) if (!IsLink(child)) DeleteEmptyTree(child);
            if ((folder.Attributes & FileAttributes.ReadOnly) != 0) folder.Attributes &= ~FileAttributes.ReadOnly;
            folder.Delete(false);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    // Barrera de la limpieza: ruta completa, en un disco propio, fuera de Windows y sin accesos directos de carpeta en el camino.
    // Ante cualquier duda, no.
    public static bool SafePath(string path, string[] roots, string windowsPrefix) { return SafePath(path, roots, windowsPrefix, null); }

    // plain: carpetas ya revisadas en esta misma pasada, ellas y todo lo de arriba, sin accesos directos.
    private static bool SafePath(string path, string[] roots, string windowsPrefix, HashSet<string> plain)
    {
        if (string.IsNullOrEmpty(path)) return false;
        try
        {
            // Solo rutas completas; con GetFullPath, «C:\Temp\..\Windows» se compara como «C:\Windows».
            if (!Path.IsPathRooted(path) || path.StartsWith("\\\\", StringComparison.Ordinal)) return false;
            path = Path.GetFullPath(path);
            string root = Path.GetPathRoot(path); bool known = false;
            foreach (string one in roots) if (string.Equals(one, root, StringComparison.OrdinalIgnoreCase)) known = true;
            if (!known || path.TrimEnd('\\').Equals(root.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)) return false;
            if ((path.TrimEnd('\\') + "\\").StartsWith(windowsPrefix, StringComparison.OrdinalIgnoreCase)) return false;
            var checkedNow = new List<string>();
            for (string part = path; !string.IsNullOrEmpty(part); part = Path.GetDirectoryName(part))
            {
                if (plain != null && plain.Contains(part)) break;
                if (!File.Exists(part) && !Directory.Exists(part)) continue;
                if ((File.GetAttributes(part) & FileAttributes.ReparsePoint) != 0) return false;
                checkedNow.Add(part);
            }
            // Recién acá se sabe que todo el camino está limpio.
            if (plain != null) plain.UnionWith(checkedNow);
            return true;
        }
        catch (Exception) { return false; }
    }

    private static readonly string[] ownFolders = { "Desktop", "Documents", "Pictures", "Music", "Videos", "Downloads", "Saved Games", "Contacts", "Favorites",
        ".ssh", ".gnupg", ".android\\avd", ".claude\\projects", ".codex\\sessions" };

    // Barrera de la limpieza: ¿esa carpeta es tuya, o adentro tiene algo tuyo? Si la ruta no se entiende, se la trata como tuya.
    public static bool PersonalPath(string path, bool installed, string profile, string localData, string roamingData, string downloads)
    {
        if (string.IsNullOrEmpty(path)) return true;
        string full;
        try { full = Path.GetFullPath(path).TrimEnd('\\') + "\\"; } catch (Exception) { return true; }
        var yours = new List<string>();
        foreach (Environment.SpecialFolder folder in new[] { Environment.SpecialFolder.Desktop, Environment.SpecialFolder.MyDocuments, Environment.SpecialFolder.MyPictures, Environment.SpecialFolder.MyMusic, Environment.SpecialFolder.MyVideos })
            yours.Add(Environment.GetFolderPath(folder));
        yours.Add(downloads); yours.Add(Environment.GetEnvironmentVariable("OneDrive"));
        foreach (string name in ownFolders) yours.Add(profile + "\\" + name);
        var shared = new[] { profile, Path.GetDirectoryName(localData), localData, roamingData, Environment.GetEnvironmentVariable("ProgramData"), Environment.GetEnvironmentVariable("ProgramFiles"), Environment.GetEnvironmentVariable("ProgramFiles(x86)") };
        foreach (string folder in yours) if (!string.IsNullOrEmpty(folder) && (folder.TrimEnd('\\') + "\\").StartsWith(full, StringComparison.OrdinalIgnoreCase)) return true;
        foreach (string folder in shared) if (!string.IsNullOrEmpty(folder) && (folder.TrimEnd('\\') + "\\").StartsWith(full, StringComparison.OrdinalIgnoreCase)) return true;
        if (installed) return false;
        foreach (string folder in yours) if (!string.IsNullOrEmpty(folder) && full.StartsWith(folder.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }

    // Lo que pasa las tres barreras, en el mismo orden: segura, no personal y fuera de «Nunca tocar».
    public static List<string> CleanPaths(string[] paths, bool installed, string[] roots, string windowsPrefix, string profile, string localData, string roamingData, string downloads, string[] excluded)
    {
        var kept = new List<string>(); var plain = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string path in paths)
        {
            if (!SafePath(path, roots, windowsPrefix, plain) || PersonalPath(path, installed, profile, localData, roamingData, downloads)) continue;
            bool never = false;
            foreach (string one in excluded)
            {
                if (one == null) continue;
                string prefix = one.TrimEnd('\\');
                if (path.Equals(prefix, StringComparison.OrdinalIgnoreCase) || path.StartsWith(prefix + "\\", StringComparison.OrdinalIgnoreCase)) never = true;
            }
            if (!never) kept.Add(path);
        }
        return kept;
    }

    // Busca perfiles Chromium o Electron (carpetas con GPUCache, Code Cache o Cache\Cache_Data).
    public static List<string> FindChromiumProfiles(string root, int maxDepth, string[] skipNames)
    {
        var found = new List<string>();
        if (!Directory.Exists(root)) return found;
        var skip = new HashSet<string>(skipNames, StringComparer.OrdinalIgnoreCase);
        var pending = new Queue<KeyValuePair<DirectoryInfo, int>>();
        pending.Enqueue(new KeyValuePair<DirectoryInfo, int>(new DirectoryInfo(root), 0));
        int visited = 0;
        while (pending.Count > 0 && visited < 80000)
        {
            var current = pending.Dequeue();
            visited++;
            DirectoryInfo[] children;
            try { children = current.Key.GetDirectories(); }
            catch (IOException) { continue; }
            catch (UnauthorizedAccessException) { continue; }
            bool profile = false;
            foreach (DirectoryInfo child in children)
            {
                if (child.Name.Equals("GPUCache", StringComparison.OrdinalIgnoreCase) ||
                    child.Name.Equals("Code Cache", StringComparison.OrdinalIgnoreCase) ||
                    (child.Name.Equals("Cache", StringComparison.OrdinalIgnoreCase) &&
                     Directory.Exists(Path.Combine(child.FullName, "Cache_Data"))))
                {
                    profile = true;
                    break;
                }
            }
            // Se sigue bajando: hay apps con perfiles anidados (Codex\web\Codex\Default).
            if (profile && current.Value > 0)
                found.Add(current.Key.FullName);
            if (current.Value >= maxDepth) continue;
            foreach (DirectoryInfo child in children)
            {
                if (IsLink(child) || skip.Contains(child.Name)) continue;
                pending.Enqueue(new KeyValuePair<DirectoryInfo, int>(child, current.Value + 1));
            }
        }
        return found;
    }

    // Recorre carpetas a lo ancho hasta maxDepth. classify devuelve una etiqueta para las carpetas que
    // interesan (y no se baja dentro de ellas) o null para seguir buscando.
    private static List<string> FindFolders(string root, int maxDepth, string[] skipNames, int limit, Func<DirectoryInfo, string> classify)
    {
        var found = new List<string>();
        if (!Directory.Exists(root)) return found;
        var skip = new HashSet<string>(skipNames ?? new string[0], StringComparer.OrdinalIgnoreCase);
        var pending = new Queue<KeyValuePair<DirectoryInfo, int>>();
        pending.Enqueue(new KeyValuePair<DirectoryInfo, int>(new DirectoryInfo(root), 0));
        int visited = 0;
        while (pending.Count > 0 && visited < limit)
        {
            var current = pending.Dequeue();
            visited++;
            string tag = null;
            try { tag = classify(current.Key); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            if (tag != null) { found.Add(tag + "|" + current.Key.FullName); continue; }
            if (current.Value >= maxDepth) continue;
            DirectoryInfo[] children;
            try { children = current.Key.GetDirectories(); }
            catch (IOException) { continue; }
            catch (UnauthorizedAccessException) { continue; }
            foreach (DirectoryInfo child in children)
            {
                if (IsLink(child) || skip.Contains(child.Name)) continue;
                if ((child.Attributes & FileAttributes.System) != 0 && (child.Attributes & FileAttributes.Hidden) != 0) continue;
                pending.Enqueue(new KeyValuePair<DirectoryInfo, int>(child, current.Value + 1));
            }
        }
        return found;
    }

    // Instalaciones de ComfyUI ("comfyui|ruta") y de Stable Diffusion WebUI o Forge ("webui|ruta").
    public static List<string> FindAIInstalls(string root, int maxDepth, string[] skipNames)
    {
        return FindFolders(root, maxDepth, skipNames, 60000, folder =>
        {
            string path = folder.FullName;
            if (File.Exists(Path.Combine(path, "main.py")) && Directory.Exists(Path.Combine(path, "comfy")) &&
                Directory.Exists(Path.Combine(path, "models"))) return "comfyui";
            if (File.Exists(Path.Combine(path, "webui.py")) && Directory.Exists(Path.Combine(path, "modules")) &&
                Directory.Exists(Path.Combine(path, "models"))) return "webui";
            return null;
        });
    }

    // Entornos virtuales de Python: carpetas con pyvenv.cfg.
    public static List<string> FindVirtualEnvs(string root, int maxDepth, string[] skipNames)
    {
        return FindFolders(root, maxDepth, skipNames, 60000, folder =>
            File.Exists(Path.Combine(folder.FullName, "pyvenv.cfg")) ? "venv" : null);
    }

    // Carpetas de proyectos de programación ("node|ruta", "rust|ruta", "dotnet|ruta"...): las reconoce por su archivo de
    // proyecto. No entra en un proyecto encontrado: lo de adentro es suyo.
    public static List<string> FindProjects(string root, int maxDepth, string[] skipNames)
    {
        return FindFolders(root, maxDepth, skipNames, 80000, folder =>
        {
            // Una sola lectura de la carpeta: preguntar por cada archivo eran quince consultas al disco.
            int best = projectFiles.Length; string kind = null;
            foreach (var file in folder.EnumerateFiles())
                for (int i = 0; i < best; i++)
                {
                    string mark = projectFiles[i][0];
                    if (mark[0] == '*' ? !file.Extension.Equals(mark.Substring(1), StringComparison.OrdinalIgnoreCase) : !file.Name.Equals(mark, StringComparison.OrdinalIgnoreCase)) continue;
                    best = i; kind = projectFiles[i][1]; break;
                }
            return kind;
        });
    }

    // Qué archivo delata cada tipo de proyecto, del que más pesa al que menos.
    private static readonly string[][] projectFiles = {
        new[] { "package.json", "node" }, new[] { "Cargo.toml", "rust" }, new[] { "pom.xml", "maven" },
        new[] { "build.gradle", "gradle" }, new[] { "build.gradle.kts", "gradle" }, new[] { "settings.gradle", "gradle" }, new[] { "settings.gradle.kts", "gradle" },
        new[] { "*.sln", "dotnet" }, new[] { "*.csproj", "dotnet" }, new[] { "*.fsproj", "dotnet" }, new[] { "*.vbproj", "dotnet" },
        new[] { "pyproject.toml", "python" }, new[] { "setup.py", "python" } };

    // El texto que un PNG guarda en sus fragmentos tEXt e iTXt (ComfyUI deja ahí el workflow y el prompt).
    // Lee solo hasta la imagen: los fragmentos de texto van antes. Si no es un PNG, devuelve "".
    public static string PngText(string path, int maxBytes)
    {
        var text = new System.Text.StringBuilder();
        try
        {
            using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 65536))
            using (var reader = new BinaryReader(stream))
            {
                byte[] signature = reader.ReadBytes(8);
                if (signature.Length < 8 || signature[0] != 0x89 || signature[1] != 0x50 || signature[2] != 0x4E || signature[3] != 0x47)
                    return "";
                long read = 8;
                while (stream.Position + 8 <= stream.Length && read < maxBytes)
                {
                    byte[] head = reader.ReadBytes(8);
                    int length = (head[0] << 24) | (head[1] << 16) | (head[2] << 8) | head[3];
                    string type = System.Text.Encoding.ASCII.GetString(head, 4, 4);
                    if (length < 0 || type == "IDAT" || type == "IEND") break;
                    if ((type == "tEXt" || type == "iTXt") && length <= maxBytes)
                    {
                        byte[] data = reader.ReadBytes(length);
                        text.Append(System.Text.Encoding.UTF8.GetString(data)).Append('\n');
                        stream.Seek(4, SeekOrigin.Current);
                    }
                    else
                        stream.Seek((long)length + 4, SeekOrigin.Current);
                    read += length + 12;
                }
            }
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        return text.ToString();
    }

    // Cuándo se tocó por última vez el código de un proyecto: el archivo más nuevo, sin mirar lo que se genera solo
    // (dependencias, compilados, cachés). Devuelve la fecha y el archivo, o MinValue si no hay nada.
    public class ProjectActivity { public DateTime LastChange; public string File; }

    public static ProjectActivity LastSourceChange(string root, string[] skipNames, int limit)
    {
        var result = new ProjectActivity { LastChange = DateTime.MinValue, File = null };
        var skip = new HashSet<string>(skipNames ?? new string[0], StringComparer.OrdinalIgnoreCase);
        var pending = new Stack<DirectoryInfo>();
        pending.Push(new DirectoryInfo(root));
        int seen = 0;
        while (pending.Count > 0 && seen < limit)
        {
            DirectoryInfo folder = pending.Pop();
            FileSystemInfo[] children;
            try { children = folder.GetFileSystemInfos(); }
            catch (IOException) { continue; }
            catch (UnauthorizedAccessException) { continue; }
            foreach (FileSystemInfo child in children)
            {
                if ((child.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                var dir = child as DirectoryInfo;
                if (dir != null)
                {
                    // De .git solo cuenta su registro: cada commit, cambio de rama o pull lo actualiza.
                    if (string.Equals(dir.Name, ".git", StringComparison.OrdinalIgnoreCase))
                    {
                        var head = new FileInfo(Path.Combine(dir.FullName, "logs", "HEAD"));
                        if (head.Exists && head.LastWriteTimeUtc > result.LastChange) { result.LastChange = head.LastWriteTimeUtc; result.File = head.FullName; }
                        continue;
                    }
                    if (!skip.Contains(dir.Name)) pending.Push(dir);
                    continue;
                }
                seen++;
                if (child.LastWriteTimeUtc > result.LastChange) { result.LastChange = child.LastWriteTimeUtc; result.File = child.FullName; }
            }
        }
        return result;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct FileIdInfo
    {
        public uint Attributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
        public uint VolumeSerial, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle file, out FileIdInfo info);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateHardLink(string link, string existing, IntPtr security);

    private static FileIdInfo IdOf(string path)
    {
        using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
        {
            FileIdInfo info;
            if (!GetFileInformationByHandle(stream.SafeFileHandle, out info))
                throw new IOException("No pude leer la identidad de " + path, Marshal.GetHRForLastWin32Error());
            return info;
        }
    }

    // Verdadero si las dos rutas ya son el mismo archivo (enlace duro).
    public static bool SameFile(string left, string right)
    {
        FileIdInfo a = IdOf(left), b = IdOf(right);
        return a.VolumeSerial == b.VolumeSerial && a.IndexHigh == b.IndexHigh && a.IndexLow == b.IndexLow;
    }

    // Reemplaza copy por un enlace duro a original. Los dos deben estar en la misma unidad y ser idénticos.
    // Si algo falla, copy queda como estaba.
    public static long ReplaceWithHardLink(string original, string copy)
    {
        if (!string.Equals(Path.GetPathRoot(Path.GetFullPath(original)), Path.GetPathRoot(Path.GetFullPath(copy)), StringComparison.OrdinalIgnoreCase))
            throw new IOException(Idioma.T("Los archivos están en unidades distintas."));
        if (SameFile(original, copy)) return 0;
        if (!SameContent(original, copy)) throw new IOException(Idioma.T("Los archivos ya no son idénticos."));
        long length = new FileInfo(copy).Length;
        string temp = copy + ".cleania-enlace";
        string old = copy + ".cleania-viejo";
        if (File.Exists(temp)) File.Delete(temp);
        if (!CreateHardLink(temp, original, IntPtr.Zero))
            throw new IOException(Idioma.T("Windows no permitió crear el enlace") + " (" + Marshal.GetLastWin32Error() + ").");
        try
        {
            // Si la copia está abierta, este paso falla y no se cambia nada.
            File.Move(copy, old);
        }
        catch
        {
            File.Delete(temp);
            throw;
        }
        try { File.Move(temp, copy); }
        catch
        {
            File.Move(old, copy);
            File.Delete(temp);
            throw;
        }
        try
        {
            File.SetAttributes(old, FileAttributes.Normal);
            File.Delete(old);
        }
        catch (IOException) { return 0; }
        catch (UnauthorizedAccessException) { return 0; }
        return length;
    }

    // Huella rápida: tamaño + 1 MB del inicio, del medio y del final.
    public static string SampleHash(string path)
    {
        const int Block = 1 << 20;
        using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
        using (var sha = SHA256.Create())
        {
            long length = stream.Length;
            byte[] buffer = new byte[Block];
            byte[] header = BitConverter.GetBytes(length);
            sha.TransformBlock(header, 0, header.Length, null, 0);
            foreach (long offset in new long[] { 0, Math.Max(0, length / 2 - Block / 2), Math.Max(0, length - Block) })
            {
                stream.Position = offset;
                int read = stream.Read(buffer, 0, Block);
                sha.TransformBlock(buffer, 0, read, null, 0);
            }
            sha.TransformFinalBlock(new byte[0], 0, 0);
            return BitConverter.ToString(sha.Hash).Replace("-", "");
        }
    }

    // Comparación completa, byte a byte, antes de tratar un archivo como duplicado.
    public static bool SameContent(string left, string right)
    {
        const int Block = 4 << 20;
        using (var a = new FileStream(left, FileMode.Open, FileAccess.Read, FileShare.Read, Block, FileOptions.SequentialScan))
        using (var b = new FileStream(right, FileMode.Open, FileAccess.Read, FileShare.Read, Block, FileOptions.SequentialScan))
        {
            if (a.Length != b.Length) return false;
            byte[] x = new byte[Block];
            byte[] y = new byte[Block];
            while (true)
            {
                int read = a.Read(x, 0, Block);
                if (read == 0) return true;
                int offset = 0;
                while (offset < read)
                {
                    int got = b.Read(y, offset, read - offset);
                    if (got == 0) return false;
                    offset += got;
                }
                for (int i = 0; i < read; i++)
                    if (x[i] != y[i]) return false;
            }
        }
    }
}

// ---------------------------------------------------------------- Orden de listas

public sealed class ListViewSorter : IComparer
{
    public int Column { get; set; }
    public bool Descending { get; set; }

    public int Compare(object left, object right)
    {
        var a = (ListViewItem)left;
        var b = (ListViewItem)right;
        int result;
        if (Column >= a.SubItems.Count || Column >= b.SubItems.Count)
            result = 0;
        else
        {
            object keyA = a.SubItems[Column].Tag;
            object keyB = b.SubItems[Column].Tag;
            var comparable = keyA as IComparable;
            if (comparable != null && keyB != null && keyA.GetType() == keyB.GetType())
                result = comparable.CompareTo(keyB);
            else
                result = string.Compare(a.SubItems[Column].Text, b.SubItems[Column].Text, StringComparison.CurrentCultureIgnoreCase);
        }
        return Descending ? -result : result;
    }
}

// ---------------------------------------------------------------- Controles modernos

internal static class Shapes
{
    // El otro extremo de los degradés: el mismo color, corrido hacia el azul.
    public static Color Partner(Color color) { return Motion.Mix(color, Color.FromArgb(0x2C, 0x7E, 0xF0), 0.35f); }

    public static GraphicsPath Rounded(RectangleF bounds, float radius)
    {
        var path = new GraphicsPath();
        float d = Math.Min(radius * 2, Math.Min(bounds.Width, bounds.Height));
        if (d <= 0.5f)
        {
            path.AddRectangle(bounds);
            return path;
        }
        path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
        path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
        path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
        path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }
}

// Animaciones cortas de los controles. Un solo reloj, que anda únicamente mientras algo se mueve.
public static class Motion
{
    // Las apaga el usuario en Ajustes, y también las capturas. En un escritorio remoto van a los saltos: no se usan.
    public static bool Off;
    private static System.Windows.Forms.Timer clock;
    private static readonly List<MotionValue> moving = new List<MotionValue>();
    private static readonly System.Diagnostics.Stopwatch watch = System.Diagnostics.Stopwatch.StartNew();

    internal static double Now { get { return watch.Elapsed.TotalMilliseconds; } }
    public static int Active { get { return moving.Count; } }

    internal static bool CanMove(Control owner)
    {
        return !Off && !SystemInformation.TerminalServerSession && owner.IsHandleCreated && !owner.IsDisposed && owner.Visible;
    }

    internal static void Add(MotionValue value)
    {
        if (!moving.Contains(value)) moving.Add(value);
        if (clock == null) { clock = new System.Windows.Forms.Timer { Interval = Sleeper.Weak ? 30 : 15 }; clock.Tick += delegate { Step(); }; }
        clock.Start();
    }

    private static void Step()
    {
        foreach (MotionValue value in moving.ToArray()) if (!value.Step()) moving.Remove(value);
        if (moving.Count == 0) clock.Stop();
    }

    internal static Color Mix(Color a, Color b, float t)
    {
        return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
    }
}

// Un número que va de a poco hacia donde se le pide y vuelve a dibujar su control.
public sealed class MotionValue
{
    private readonly Control owner;
    private float from;
    private double last, spent;
    private int time;
    public float Now { get; private set; }
    public float Target { get; private set; }
    public Action Changed;
    // Milisegundos entre un dibujo y otro, para lo que se mueve todo el tiempo. En 0 dibuja cada cuadro.
    public int Pace; private double told;

    public MotionValue(Control owner) { this.owner = owner; }

    public void Go(float target, int milliseconds)
    {
        if (target == Target && Now != Target && Motion.CanMove(owner)) return;
        Target = target;
        if (Now == target || !Motion.CanMove(owner)) { Set(target); return; }
        from = Now; time = Math.Max(1, milliseconds); last = -1; spent = 0;
        Motion.Add(this);
    }

    // Arranca de un valor y va hacia otro, por ejemplo una barra que se llena al aparecer.
    public void Play(float start, float target, int milliseconds) { Now = Target = start; Go(target, milliseconds); }

    private void Set(float value) { Now = Target = value; Tell(); }
    private void Tell() { if (Changed != null) Changed(); else owner.Invalidate(); }

    internal bool Step()
    {
        if (Now == Target) return false;
        if (!Motion.CanMove(owner)) { if (owner.IsDisposed) Now = Target; else Set(Target); return false; }
        // El tiempo corre desde el primer cuadro y un cuadro lento cuenta como uno corto: si la página tarda en armarse, la animación
        // no se gasta sin que se vea.
        double now = Motion.Now;
        if (last < 0) { last = now; return true; }
        spent += Math.Min(60, now - last); last = now;
        double part = Math.Min(1, spent / time), eased = 1 - Math.Pow(1 - part, 3);
        Now = part >= 1 ? Target : from + (Target - from) * (float)eased;
        if (part < 1 && now - told < Pace) return true;
        told = now; Tell();
        return part < 1;
    }
}

// Animaciones para lo que arma PowerShell: diálogos que aparecen, mensajes que se encienden y números que cuentan.
// Todas respetan las animaciones apagadas en Ajustes (Motion.Off) y el escritorio remoto: ahí el cambio es directo.
public static class Flourish
{
    private sealed class Glow { public MotionValue Value; public Color From, To; }
    private sealed class Counter { public MotionValue Value; public long From, To; public string Before = "", After = "", Final = ""; public bool Known; }
    private static readonly System.Runtime.CompilerServices.ConditionalWeakTable<Control, Glow> glows = new System.Runtime.CompilerServices.ConditionalWeakTable<Control, Glow>();
    private static readonly System.Runtime.CompilerServices.ConditionalWeakTable<Control, Counter> counters = new System.Runtime.CompilerServices.ConditionalWeakTable<Control, Counter>();

    private static bool Quiet { get { return Motion.Off || SystemInformation.TerminalServerSession; } }

    // El diálogo sube apenas mientras se aclara. Se pide antes de mostrarlo.
    public static void Rise(Form dialog)
    {
        if (Quiet) return;
        dialog.Opacity = 0;
        dialog.Shown += delegate
        {
            int top = dialog.Top, lift = Math.Max(6, dialog.Font.Height / 2);
            dialog.Top = top + lift;
            var watch = System.Diagnostics.Stopwatch.StartNew();
            var clock = new System.Windows.Forms.Timer { Interval = 15 };
            clock.Tick += delegate
            {
                if (dialog.IsDisposed) { clock.Dispose(); return; }
                double part = Math.Min(1, watch.Elapsed.TotalMilliseconds / 170), eased = 1 - Math.Pow(1 - part, 3);
                dialog.Opacity = part >= 1 ? 1 : eased;
                dialog.Top = top + (int)Math.Round(lift * (1 - eased));
                if (part >= 1) { clock.Stop(); clock.Dispose(); }
            };
            clock.Start();
        };
    }

    // Un menú se aclara al abrirse. Se pide una sola vez por menú.
    public static void Unfold(ToolStripDropDown menu)
    {
        System.Windows.Forms.Timer clock = null;
        var watch = new System.Diagnostics.Stopwatch();
        Action stop = delegate { if (clock != null) { clock.Dispose(); clock = null; } menu.Opacity = 1; };
        menu.Opening += delegate { if (!Quiet) menu.Opacity = 0.05; };
        menu.Opened += delegate
        {
            stop();
            if (Quiet) return;
            menu.Opacity = 0.05; watch.Restart();
            clock = new System.Windows.Forms.Timer { Interval = 15 };
            clock.Tick += delegate
            {
                if (menu.IsDisposed) { if (clock != null) clock.Dispose(); clock = null; return; }
                double part = Math.Min(1, watch.Elapsed.TotalMilliseconds / 140);
                if (part >= 1) stop(); else menu.Opacity = 1 - Math.Pow(1 - part, 3) * 0.95;
            };
            clock.Start();
        };
        menu.Closed += delegate { stop(); };
    }

    // Un mensaje nuevo se enciende desde el color del fondo, para que se note que cambió.
    public static void Light(Control label, Color to)
    {
        Glow glow = glows.GetValue(label, delegate(Control key)
        {
            var made = new Glow { Value = new MotionValue(key) };
            made.Value.Changed = delegate { if (!key.IsDisposed) key.ForeColor = Motion.Mix(made.From, made.To, made.Value.Now); };
            return made;
        });
        glow.To = to;
        glow.From = label.Parent != null ? label.Parent.BackColor : label.BackColor;
        if (Quiet || !Motion.CanMove(label)) { label.ForeColor = to; glow.Value.Play(1f, 1f, 1); return; }
        glow.Value.Play(0f, 1f, 320);
    }

    // Cuenta desde el valor anterior hasta el nuevo; al terminar queda el texto exacto. $shown es cómo se escribe el número
    // adentro de $text (por ejemplo «48,2 GB» en «48,2 GB libres de 931 GB»).
    public static void Count(Control label, long bytes, string text, string shown)
    {
        Counter counter = counters.GetValue(label, delegate(Control key)
        {
            var made = new Counter { Value = new MotionValue(key) };
            made.Value.Changed = delegate
            {
                if (key.IsDisposed) return;
                if (made.Value.Now >= 1f) { key.Text = made.Final; return; }
                double now = made.From + (made.To - made.From) * (double)made.Value.Now;
                key.Text = made.Before + HistoryChart.FormatBytes(Math.Max(0, now)) + made.After;
            };
            return made;
        });
        int at = string.IsNullOrEmpty(shown) || text == null ? -1 : text.IndexOf(shown, StringComparison.Ordinal);
        bool moves = counter.Known && counter.To != bytes && at >= 0 && !Quiet && Motion.CanMove(label);
        counter.From = counter.Known ? counter.To : bytes; counter.To = bytes; counter.Known = true; counter.Final = text ?? "";
        if (!moves) { counter.Value.Play(1f, 1f, 1); label.Text = counter.Final; return; }
        counter.Before = text.Substring(0, at); counter.After = text.Substring(at + shown.Length);
        counter.Value.Play(0f, 1f, 650);
    }

    // Un texto que no es un número (por ejemplo «…» mientras analiza): corta la cuenta en curso.
    public static void Put(Control label, string text)
    {
        Counter counter;
        if (counters.TryGetValue(label, out counter)) { counter.Final = text ?? ""; counter.Value.Play(1f, 1f, 1); }
        label.Text = text;
    }
}

// Tapa la página que se abre con el color de fondo y se va aclarando: la página nueva aparece de a poco.
// Barra de desplazamiento propia, encima de la de Windows: la oscura de Windows es más negra que las tarjetas y se ve como una franja.
// La de Windows sigue abajo y manda; esta solo copia su posición y le pasa los movimientos.
public sealed class SlimScroll : Control
{
    [StructLayout(LayoutKind.Sequential)] private struct Info { public int Size; public uint Mask; public int Min, Max; public uint Page; public int Pos, Track; }
    [StructLayout(LayoutKind.Sequential)] private struct Area { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] private struct Bar { public int Size; public Area Box; public int Line, ThumbTop, ThumbBottom, Reserved; public int S0, S1, S2, S3, S4, S5; }
    [StructLayout(LayoutKind.Sequential)] private struct Spot { public int X, Y; }
    [DllImport("user32.dll")] private static extern bool GetScrollInfo(IntPtr window, int bar, ref Info info);
    [DllImport("user32.dll")] private static extern bool GetScrollBarInfo(IntPtr window, int part, ref Bar info);
    [DllImport("user32.dll")] private static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32.dll")] private static extern IntPtr SendMessage(IntPtr window, int message, IntPtr w, IntPtr l);
    [DllImport("user32.dll", EntryPoint = "SendMessage")] private static extern IntPtr SendSpot(IntPtr window, int message, IntPtr w, ref Spot spot);

    private sealed class Hook : NativeWindow
    {
        private readonly SlimScroll owner;
        public Hook(SlimScroll owner) { this.owner = owner; }
        protected override void WndProc(ref Message m)
        {
            base.WndProc(ref m);
            switch (m.Msg)
            {
                // Dibujo, tamaño, posición, estilo, desplazamiento, rueda y teclas. 0x47 llega cuando ya se mostró u ocultó; 0x18, antes.
                case 0x000F: case 0x0085: case 0x0005: case 0x0003: case 0x0047: case 0x007D: case 0x0115: case 0x020A: case 0x0100: case 0x1014: owner.Sync(); break;
            }
        }
    }

    private static readonly Dictionary<Control, SlimScroll> all = new Dictionary<Control, SlimScroll>();
    private readonly Control target;
    private readonly Hook hook;
    private readonly MotionValue over;
    private Info info;
    private Color thumb = Color.Gray;
    private bool shown, syncing, dragging;
    private int dragFrom, dragPos;

    // Se puede llamar cada vez que cambia el tema: la barra es una sola por control.
    public static void Attach(Control target, Color thumb)
    {
        // Una tabla o una fila acomodan todo lo que tienen adentro: ahí la barra ocuparía un lugar.
        if (target.Parent == null || target.Parent is TableLayoutPanel || target.Parent is FlowLayoutPanel) return;
        SlimScroll bar;
        if (!all.TryGetValue(target, out bar)) { bar = new SlimScroll(target); all[target] = bar; }
        bar.thumb = thumb; bar.Sync(); bar.Invalidate();
    }

    private SlimScroll(Control target)
    {
        this.target = target; hook = new Hook(this); over = new MotionValue(this);
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
        SetStyle(ControlStyles.Selectable, false);
        TabStop = false; Visible = false; AccessibleRole = AccessibleRole.None;
        Place(true);
        target.HandleCreated += (s, e) => { hook.AssignHandle(target.Handle); Sync(); };
        target.VisibleChanged += (s, e) => Sync();
        target.HandleDestroyed += (s, e) => hook.ReleaseHandle();
        target.Disposed += (s, e) => { all.Remove(target); hook.ReleaseHandle(); Dispose(); };
        if (target.IsHandleCreated) hook.AssignHandle(target.Handle);
    }

    // Justo por encima de su control: ni tapa lo que va arriba ni queda abajo.
    private void Place(bool first)
    {
        Control home = target.Parent;
        home.SuspendLayout();
        try
        {
            if (Parent != home) home.Controls.Add(this);
            int mine = home.Controls.GetChildIndex(this), his = home.Controls.GetChildIndex(target);
            if (mine > his) home.Controls.SetChildIndex(this, his);
        }
        finally { home.ResumeLayout(false); }
    }

    private void Sync()
    {
        if (syncing || IsDisposed || target.IsDisposed || !target.IsHandleCreated || target.Parent == null) return;
        syncing = true;
        try
        {
            const int visible = 0x10000000, vertical = 0x00200000;
            int style = GetWindowLong(target.Handle, -16);
            var now = new Info { Size = Marshal.SizeOf(typeof(Info)), Mask = 0x17 };
            var bar = new Bar { Size = Marshal.SizeOf(typeof(Bar)) };
            bool show = (style & visible) != 0 && (style & vertical) != 0 && GetScrollInfo(target.Handle, 1, ref now) && now.Max - now.Min + 1 > now.Page && GetScrollBarInfo(target.Handle, unchecked((int)0xFFFFFFFB), ref bar) && bar.Box.Right > bar.Box.Left;
            if (show)
            {
                Rectangle box = target.Parent.RectangleToClient(Rectangle.FromLTRB(bar.Box.Left, bar.Box.Top, bar.Box.Right, bar.Box.Bottom));
                target.Parent.SuspendLayout();
                try { if (Bounds != box) Bounds = box; } finally { target.Parent.ResumeLayout(false); }
                if (BackColor != target.BackColor) BackColor = target.BackColor;
                Place(false);
            }
            if (show != shown) { shown = show; target.Parent.SuspendLayout(); try { Visible = show; } finally { target.Parent.ResumeLayout(false); } }
            if (now.Pos != info.Pos || now.Max != info.Max || now.Min != info.Min || now.Page != info.Page) { info = now; Invalidate(); }
        }
        finally { syncing = false; }
    }

    private Rectangle Thumb()
    {
        int total = info.Max - info.Min + 1, gap = Math.Max(3, Width / 5), room = Height - 2 * gap;
        if (total <= info.Page || room < 8) return Rectangle.Empty;
        int size = Math.Min(room, Math.Max(Width * 2, (int)((long)room * info.Page / total)));
        int top = gap + (int)((long)(room - size) * (info.Pos - info.Min) / Math.Max(1, total - (int)info.Page));
        return new Rectangle(0, top, Width, size);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.Clear(BackColor);
        Rectangle place = Thumb();
        if (place.IsEmpty) return;
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        float wide = Width * (0.24f + 0.2f * over.Now);
        var box = new RectangleF((Width - wide) / 2f, place.Y, wide, place.Height);
        using (var path = Shapes.Rounded(box, wide / 2f))
        using (var fill = new SolidBrush(Motion.Mix(Motion.Mix(BackColor, thumb, 0.55f), thumb, over.Now)))
            e.Graphics.FillPath(fill, path);
    }

    protected override void OnMouseEnter(EventArgs e) { over.Go(1f, 120); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { if (!dragging) over.Go(0f, 180); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button != MouseButtons.Left) return;
        Rectangle place = Thumb();
        if (place.IsEmpty) return;
        if (e.Y >= place.Top && e.Y < place.Bottom) { dragging = true; dragFrom = e.Y; dragPos = info.Pos; Capture = true; }
        else ScrollTo(info.Pos + (e.Y < place.Top ? -1 : 1) * (int)info.Page);
    }
    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (!dragging) return;
        int room = Height - 2 * Math.Max(3, Width / 5) - Thumb().Height;
        if (room > 0) ScrollTo(dragPos + (int)Math.Round((double)(e.Y - dragFrom) * (info.Max - info.Min + 1 - (int)info.Page) / room));
    }
    protected override void OnMouseUp(MouseEventArgs e) { dragging = false; if (!ClientRectangle.Contains(e.Location)) over.Go(0f, 180); base.OnMouseUp(e); }
    protected override void OnMouseCaptureChanged(EventArgs e) { if (!Capture) dragging = false; base.OnMouseCaptureChanged(e); }
    protected override void WndProc(ref Message m)
    {
        // La rueda sobre la barra mueve la lista.
        if (m.Msg == 0x020A && target.IsHandleCreated) { m.Result = SendMessage(target.Handle, m.Msg, m.WParam, m.LParam); return; }
        base.WndProc(ref m);
    }

    public void ScrollTo(int position)
    {
        Sync();
        position = Math.Max(info.Min, Math.Min(info.Max + 1 - (int)info.Page, position));
        if (position == info.Pos) return;
        var list = target as ListView; var panel = target as ScrollableControl; var text = target as RichTextBox;
        if (list != null)
        {
            // En una lista sin grupos Windows cuenta renglones; con grupos o con íconos, puntos.
            int step = list.View == View.Details && !(list.ShowGroups && list.Groups.Count > 0) && list.Items.Count > 0 ? list.GetItemRect(0).Height : 1;
            SendMessage(list.Handle, 0x1014, IntPtr.Zero, (IntPtr)((position - info.Pos) * step));
        }
        else if (text != null) { var spot = new Spot(); SendSpot(text.Handle, 0x04DD, IntPtr.Zero, ref spot); spot.Y = position; SendSpot(text.Handle, 0x04DE, IntPtr.Zero, ref spot); }
        else if (panel != null) panel.AutoScrollPosition = new Point(-panel.AutoScrollPosition.X, position);
        Sync();
    }
    public static SlimScroll Of(Control target) { SlimScroll bar; return all.TryGetValue(target, out bar) ? bar : null; }
    // Para las capturas: DrawToBitmap dibuja al revés lo que está uno encima de otro y taparía la barra. En pantalla no pasa.
    public static void DrawOver(Bitmap picture, Control window, Point origin)
    {
        foreach (SlimScroll bar in all.Values)
        {
            if (!bar.Visible || bar.TopLevelControl != window) continue;
            Point at = bar.PointToScreen(Point.Empty);
            using (var mine = new Bitmap(bar.Width, bar.Height))
            using (Graphics g = Graphics.FromImage(picture))
            {
                // Lo que queda fuera de la vista no se dibuja, igual que en la pantalla.
                for (Control up = bar.Parent; up != null && up != window; up = up.Parent) { Rectangle seen = up.RectangleToScreen(up.ClientRectangle); seen.Offset(-origin.X, -origin.Y); g.IntersectClip(seen); }
                bar.DrawToBitmap(mine, bar.ClientRectangle); g.DrawImageUnscaled(mine, at.X - origin.X, at.Y - origin.Y);
            }
        }
    }
    public bool Showing { get { return shown; } }
    public int Position { get { return info.Pos; } }
}

public sealed class PageFade : Control
{
    private readonly MotionValue veil;

    public PageFade()
    {
        SetStyle(ControlStyles.Selectable, false);
        TabStop = false; Visible = false; AccessibleRole = AccessibleRole.None;
        veil = new MotionValue(this);
        veil.Changed = delegate { if (IsHandleCreated) SetLayeredWindowAttributes(Handle, 0, (byte)(veil.Now * 255), 2); if (veil.Now == 0) Visible = false; };
    }

    [DllImport("user32.dll")]
    private static extern bool SetLayeredWindowAttributes(IntPtr window, int key, byte alpha, int flags);

    // Ventana con transparencia que además deja pasar los clics.
    protected override CreateParams CreateParams { get { CreateParams p = base.CreateParams; p.ExStyle |= 0x80000 | 0x20; return p; } }

    public void Cover()
    {
        if (Motion.Off || Parent == null || SystemInformation.TerminalServerSession) return;
        BackColor = Parent.BackColor;
        Bounds = Parent.ClientRectangle;
        Visible = true;
        BringToFront();
        SetLayeredWindowAttributes(Handle, 0, 235, 2);
    }

    public void Reveal() { if (Visible) veil.Play(0.92f, 0f, 190); }
}

// Tarjeta con esquinas redondeadas. BackColor es el color de la tarjeta; las esquinas toman el del contenedor.
// Al cambiar de tema: una foto de la ventana como estaba se desvanece encima de la nueva.
public sealed class Dissolve : Control
{
    [DllImport("user32.dll")] private static extern bool SetLayeredWindowAttributes(IntPtr window, int key, byte alpha, int flags);
    [DllImport("user32.dll")] private static extern bool PrintWindow(IntPtr window, IntPtr target, uint flags);
    private readonly MotionValue veil;
    private readonly Bitmap picture;

    private Dissolve(Bitmap picture)
    {
        this.picture = picture;
        SetStyle(ControlStyles.Selectable, false);
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.Opaque, true);
        TabStop = false; AccessibleRole = AccessibleRole.None;
        veil = new MotionValue(this);
        veil.Changed = delegate { if (IsHandleCreated) SetLayeredWindowAttributes(Handle, 0, (byte)(veil.Now * 255), 2); if (veil.Now == 0f && IsHandleCreated) BeginInvoke((Action)Dispose); };
    }

    protected override CreateParams CreateParams { get { CreateParams p = base.CreateParams; p.ExStyle |= 0x80000 | 0x20; return p; } }
    protected override void OnPaint(PaintEventArgs e) { e.Graphics.DrawImageUnscaled(picture, 0, 0); }
    protected override void Dispose(bool all) { base.Dispose(all); if (all) picture.Dispose(); }

    // Devuelve null si no hay nada que animar.
    public static Dissolve Take(Form window)
    {
        if (!Motion.CanMove(window) || window.WindowState == FormWindowState.Minimized || window.ClientSize.Width < 1) return null;
        var picture = new Bitmap(window.ClientSize.Width, window.ClientSize.Height, PixelFormat.Format32bppRgb);
        bool good;
        using (Graphics g = Graphics.FromImage(picture)) { IntPtr dc = g.GetHdc(); try { good = PrintWindow(window.Handle, dc, 3); } finally { g.ReleaseHdc(dc); } }
        if (!good) { picture.Dispose(); return null; }
        var veil = new Dissolve(picture) { Bounds = new Rectangle(Point.Empty, picture.Size) };
        window.Controls.Add(veil); veil.BringToFront();
        SetLayeredWindowAttributes(veil.Handle, 0, 255, 2);
        veil.Update();
        return veil;
    }
    public void Go() { veil.Play(1f, 0f, 320); }
}

// Una página larga que se desplaza suave. La rueda la mueve aunque el puntero esté sobre una opción, un número o una lista
// desplegable cerrada (antes se trababa ahí o cambiaba el número sin querer), y tocar una opción no la hace saltar.
public class SmoothScrollPanel : Panel, IMessageFilter
{
    [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(Point point);
    private readonly System.Windows.Forms.Timer glide = new System.Windows.Forms.Timer { Interval = 15 };
    private int target;
    private bool filtering;

    public SmoothScrollPanel()
    {
        AutoScroll = true;
        SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
        glide.Tick += delegate { Step(); };
    }

    // Lo que está a la vista, contado desde arriba.
    private int Offset { get { return -AutoScrollPosition.Y; } }
    private int Most { get { return Math.Max(0, DisplayRectangle.Height - ClientSize.Height); } }

    // Sin esto, al tocar una casilla que asoma a medias la página salta para mostrarla entera.
    protected override Point ScrollToControl(Control activeControl) { return DisplayRectangle.Location; }

    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); if (!filtering) { Application.AddMessageFilter(this); filtering = true; } }
    protected override void OnHandleDestroyed(EventArgs e) { if (filtering) { Application.RemoveMessageFilter(this); filtering = false; } glide.Stop(); base.OnHandleDestroyed(e); }

    public bool PreFilterMessage(ref Message m)
    {
        if (m.Msg != 0x020A || !Visible || !IsHandleCreated) return false;
        if (!Takes(Control.FromChildHandle(WindowFromPoint(Cursor.Position)))) return false;
        if (!VerticalScroll.Visible) return true;
        int delta = (short)((long)m.WParam >> 16);
        // Lo mismo que avanza Windows por cada muesca: tres renglones, o lo que se haya elegido en Configuración.
        int lines = SystemInformation.MouseWheelScrollLines;
        int notch = lines <= 0 ? ClientSize.Height - Font.Height * 2 : lines * Font.Height * 2;
        ScrollBy(-delta * notch / 120);
        return true;
    }

    // ¿La rueda sobre este control mueve la página? Lo que tiene su propia barra (listas, textos largos) y una lista desplegable
    // abierta se desplazan solos; una opción, un número o una lista cerrada, no.
    public bool Takes(Control over)
    {
        if (over == null || over != this && !Contains(over)) return false;
        for (Control c = over; c != null && c != this; c = c.Parent)
        {
            var combo = c as ComboBox; if (combo != null && combo.DroppedDown) return false;
            if (c is ListView || c is ListBox || c is TreeView || c is RichTextBox || (c is TextBoxBase && ((TextBoxBase)c).Multiline)) return false;
            var inner = c as ScrollableControl; if (inner != null && inner.AutoScroll && inner.VerticalScroll.Visible) return false;
        }
        return true;
    }

    public void ScrollBy(int pixels)
    {
        int from = glide.Enabled ? target : Offset;
        target = Math.Max(0, Math.Min(Most, from + pixels));
        if (Motion.Off) { glide.Stop(); AutoScrollPosition = new Point(0, target); return; }
        if (!glide.Enabled) glide.Start();
    }

    // Recorre un tercio de lo que falta en cada paso: arranca rápido y frena al llegar.
    private void Step()
    {
        int now = Offset, left = target - now;
        if (left == 0 || target > Most) { glide.Stop(); return; }
        int move = left / 3; if (move == 0) move = Math.Sign(left);
        AutoScrollPosition = new Point(0, now + move);
        if (Offset == now || Offset == target) glide.Stop();
    }

    protected override void OnScroll(ScrollEventArgs se) { glide.Stop(); base.OnScroll(se); }

    protected override void Dispose(bool disposing) { if (disposing) glide.Dispose(); base.Dispose(disposing); }
}

public class CardPanel : Panel
{
    private Color borderColor = Color.Gainsboro;
    public int Radius { get; set; }
    public Color BorderColor { get { return borderColor; } set { borderColor = value; Invalidate(); } }

    // Para las tarjetas que se tocan: el borde toma el color de la app al pasar el mouse.
    public Color HoverBorder { get; set; }
    private readonly MotionValue lift;
    private void Watch(object sender, EventArgs e) { lift.Go(HoverBorder != Color.Empty && IsHandleCreated && ClientRectangle.Contains(PointToClient(MousePosition)) ? 1f : 0f, 140); }
    protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); Watch(this, e); }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); Watch(this, e); }
    protected override void OnControlAdded(ControlEventArgs e) { base.OnControlAdded(e); e.Control.MouseEnter += Watch; e.Control.MouseLeave += Watch; }

    public CardPanel()
    {
        lift = new MotionValue(this);
        Radius = 12;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        Color outside = Parent != null ? Parent.BackColor : SystemColors.Control;
        using (var brush = new SolidBrush(outside))
            e.Graphics.FillRectangle(brush, ClientRectangle);
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        // Con sombra abajo y el borde de arriba más claro, como si le diera la luz: la tarjeta se despega del fondo.
        bool dark = outside.GetBrightness() < 0.5f; Color line = lift.Now > 0 ? Motion.Mix(borderColor, HoverBorder, lift.Now) : borderColor;
        var bounds = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 3.5f);
        if (bounds.Width < 2 || bounds.Height < 2) return;
        for (int i = 2; i > 0; i--)
            using (var shade = Shapes.Rounded(new RectangleF(bounds.X, bounds.Y + i, bounds.Width, bounds.Height), Radius)) using (var ink = new SolidBrush(Color.FromArgb(dark ? 70 : 13, Color.Black))) e.Graphics.FillPath(ink, shade);
        using (var path = Shapes.Rounded(bounds, Radius))
        using (var fill = new SolidBrush(BackColor))
        using (var glow = new LinearGradientBrush(new RectangleF(0, -1, Width, Height + 2), Motion.Mix(line, Color.White, dark ? 0.16f : 0.4f), line, 90f))
        using (var pen = new Pen(glow, 1f + 0.6f * lift.Now))
        {
            e.Graphics.FillPath(fill, path);
            e.Graphics.DrawPath(pen, path);
        }
    }
}

// Agranda o achica de una vez todo lo que ya está armado: letras, márgenes, filas, columnas y tamaños.
// Recuerda la medida original de cada cosa: ir y volver muchas veces no la corre ni un píxel.
public static class UiZoom
{
    private sealed class Kept { public readonly Dictionary<string, float> Base = new Dictionary<string, float>(); public readonly Dictionary<string, int> Put = new Dictionary<string, int>(); }
    private sealed class Plan { public Control Item; public Action Do; }
    private static readonly System.Runtime.CompilerServices.ConditionalWeakTable<object, Kept> memory = new System.Runtime.CompilerServices.ConditionalWeakTable<object, Kept>();
    private static Action screen;

    // Tamaño de la ventana la primera vez: en un monitor grande no arranca como una estampilla.
    public static Size Usual(Size area, float scale)
    {
        float grow = Math.Max(1f, Math.Min(area.Width * 0.55f / (1180 * scale), area.Height * 0.72f / (760 * scale)));
        return new Size((int)(1180 * scale * grow), (int)(760 * scale * grow));
    }

    public static void WatchScreen(Control form, Action changed)
    {
        screen = changed;
        Microsoft.Win32.SystemEvents.DisplaySettingsChanged += delegate { try { if (form.IsHandleCreated && !form.IsDisposed) form.BeginInvoke(screen); } catch (InvalidOperationException) { } };
    }

    private static int Next(object owner, string what, int now, float from, float to)
    {
        if (now == 0) return 0;
        Kept kept = memory.GetOrCreateValue(owner); int put; float real;
        if (!kept.Put.TryGetValue(what, out put) || put != now || !kept.Base.TryGetValue(what, out real)) real = now / from;
        int next = (int)Math.Round(real * to); kept.Base[what] = real; kept.Put[what] = next;
        return next;
    }
    private static Padding Next(object owner, string what, Padding now, float from, float to)
    {
        return new Padding(Next(owner, what + "l", now.Left, from, to), Next(owner, what + "t", now.Top, from, to), Next(owner, what + "r", now.Right, from, to), Next(owner, what + "b", now.Bottom, from, to));
    }

    public static void Apply(Control[] roots, float from, float to, Dictionary<Font, Font> fonts)
    {
        var plans = new List<Plan>(); var hosts = new List<Control>(); var scrolls = new List<KeyValuePair<ScrollableControl, int>>();
        foreach (Control root in roots) Walk(root, from, to, fonts, plans, hosts, scrolls);
        foreach (Control host in hosts) host.SuspendLayout();
        try { foreach (Plan plan in plans) plan.Do(); }
        finally { for (int i = hosts.Count - 1; i >= 0; i--) hosts[i].ResumeLayout(false); foreach (Control root in roots) root.PerformLayout(); foreach (Control host in hosts) host.PerformLayout(); }
        foreach (var one in scrolls) one.Key.AutoScrollPosition = new Point(0, (int)(one.Value * to / from));
    }

    private static void Walk(Control c, float from, float to, Dictionary<Font, Font> fonts, List<Plan> plans, List<Control> hosts, List<KeyValuePair<ScrollableControl, int>> scrolls)
    {
        if (c is SlimScroll || c is PageFade) return;
        var scroll = c as ScrollableControl;
        if (scroll != null && scroll.AutoScroll && scroll.AutoScrollPosition.Y != 0) { scrolls.Add(new KeyValuePair<ScrollableControl, int>(scroll, -scroll.AutoScrollPosition.Y)); scroll.AutoScrollPosition = Point.Empty; }
        Font font; bool swap = fonts.TryGetValue(c.Font, out font);
        bool natural = c is ModernButton && c.Size == c.GetPreferredSize(Size.Empty);
        Padding padding = Next(c, "p", c.Padding, from, to), margin = Next(c, "m", c.Margin, from, to);
        var most = new Size(Next(c, "xw", c.MaximumSize.Width, from, to), Next(c, "xh", c.MaximumSize.Height, from, to));
        var least = new Size(Next(c, "nw", c.MinimumSize.Width, from, to), Next(c, "nh", c.MinimumSize.Height, from, to));
        int left = Next(c, "x", c.Left, from, to), top = Next(c, "y", c.Top, from, to), width = Next(c, "w", c.Width, from, to), height = Next(c, "h", c.Height, from, to);
        bool auto = c.AutoSize;
        var more = new List<Action>();
        var flags = System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.Public;
        foreach (var each in c.GetType().GetProperties(flags))
        {
            var info = each;
            if (!info.CanWrite || !info.CanRead || info.GetIndexParameters().Length > 0 || info.Name == "Font") continue;
            if (info.PropertyType == typeof(Font)) { var now = info.GetValue(c, null) as Font; Font next; if (now != null && fonts.TryGetValue(now, out next)) more.Add(() => info.SetValue(c, next, null)); }
            else if (info.PropertyType == typeof(int) && info.Name == "Radius") { int next = Next(c, "r", (int)info.GetValue(c, null), from, to); more.Add(() => info.SetValue(c, next, null)); }
            else if (info.PropertyType == typeof(float) && (info.Name == "Zoom" || info.Name == "Scaling")) { float next = (float)Math.Round((float)info.GetValue(c, null) * to / from, 3); more.Add(() => info.SetValue(c, next, null)); }
        }
        foreach (var each in c.GetType().GetFields(flags))
        {
            var info = each;
            if (info.FieldType == typeof(Font)) { var now = info.GetValue(c) as Font; Font next; if (now != null && fonts.TryGetValue(now, out next)) more.Add(() => info.SetValue(c, next)); }
            else if (info.FieldType == typeof(float) && info.Name == "Zoom") { float next = (float)Math.Round((float)info.GetValue(c) * to / from, 3); more.Add(() => info.SetValue(c, next)); }
        }
        var list = c as ListView;
        if (list != null)
        {
            foreach (ColumnHeader each in list.Columns) { var column = each; int wide = Next(column, "w", column.Width, from, to); more.Add(() => column.Width = wide); }
            var rows = list.SmallImageList;
            if (rows != null && rows.ImageSize.Width == 1) { int tall = Math.Min(256, Next(rows, "h", rows.ImageSize.Height, from, to)); more.Add(() =>
                {
                    // Al cambiarle las imágenes, Windows destilda todo: se anota lo tildado y se repone.
                    var ticked = new List<ListViewItem>(); if (list.CheckBoxes) foreach (ListViewItem one in list.CheckedItems) ticked.Add(one);
                    rows.ImageSize = new Size(1, tall); list.SmallImageList = null; list.SmallImageList = rows; foreach (ListViewItem one in ticked) one.Checked = true;
                }); }
        }
        var table = c as ModernList;
        if (table != null && table.Wanted != null)
        {
            var widths = new int[table.Wanted.Length];
            for (int i = 0; i < widths.Length; i++) widths[i] = Next(c, "c" + i, table.Wanted[i], from, to);
            more.Add(() => table.Wanted = widths);
        }
        var combo = c as ComboBox;
        if (combo != null) { int tall = Next(combo, "i", combo.ItemHeight, from, to); more.Add(() => combo.ItemHeight = tall); }
        plans.Add(new Plan { Item = c, Do = () => {
            if (swap) c.Font = font;
            foreach (Action one in more) one();
            c.Padding = padding; c.Margin = margin;
            if (c.MinimumSize != least) c.MinimumSize = least;
            if (c.MaximumSize != most) c.MaximumSize = most;
            if (natural) { Size size = c.GetPreferredSize(Size.Empty); c.SetBounds(left, top, size.Width, size.Height); }
            else if (auto) c.Location = new Point(left, top);
            else c.SetBounds(left, top, width, height);
            c.Invalidate();
        } });
        // Los controles propios acomodan solos lo que llevan adentro.
        if (!(c is Panel)) return;
        hosts.Add(c);
        foreach (Control child in c.Controls) Walk(child, from, to, fonts, plans, hosts, scrolls);
    }
}

// La sección de Juegos con lo arreglado y lo que falta, una lista al lado de la otra. En una ventana angosta, una debajo de la otra.
public class FixBoard : Control
{
    private const int Most = 5;
    private readonly string[][] rows = { new string[0], new string[0], new string[0], new string[0] };
    private bool ready; private int wanted;
    public Font SmallFont { get; set; }
    public Font StrongFont { get; set; }
    public string DoneTitle { get; set; }
    public string LeftTitle { get; set; }
    public string DoneEmpty { get; set; }
    public string LeftEmpty { get; set; }
    public string Notice { get; set; }
    public Color MutedColor { get; set; }
    public Color GoodColor { get; set; }
    public Color WarnColor { get; set; }
    public Color LineColor { get; set; }
    public int Wanted { get { return wanted; } }
    public event EventHandler HeightWanted;

    public FixBoard()
    {
        SmallFont = StrongFont = Font; Cursor = Cursors.Hand;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
    }

    public void SetRows(string[] done, string[] doneText, string[] left, string[] leftText)
    {
        rows[0] = done ?? new string[0]; rows[1] = doneText ?? new string[0]; rows[2] = left ?? new string[0]; rows[3] = leftText ?? new string[0]; ready = true;
        AccessibleName = LeftTitle + ": " + string.Join(", ", rows[2]) + ". " + DoneTitle + ": " + string.Join(", ", rows[0]);
        Measure(); Invalidate();
    }

    private float Z { get { return Font.Height / 22f; } }
    private bool Stacked { get { return Width < 620 * Z; } }
    private int RowHeight { get { return Font.Height + SmallFont.Height + (int)(8 * Z); } }
    private int Tall(int side) { int count = rows[side * 2].Length; return StrongFont.Height + (int)(10 * Z) + RowHeight * Math.Max(1, Math.Min(Most, count)) + (count > Most ? SmallFont.Height + (int)(6 * Z) : 0); }
    private void Measure()
    {
        int next = !ready ? Font.Height + (int)(14 * Z) : Stacked ? Tall(0) + Tall(1) + (int)(12 * Z) : Math.Max(Tall(0), Tall(1));
        if (next == wanted) return;
        wanted = next; if (HeightWanted != null) HeightWanted(this, EventArgs.Empty);
    }
    protected override void OnSizeChanged(EventArgs e) { base.OnSizeChanged(e); if (Width > 0) Measure(); }

    private void Side(Graphics g, int side, Rectangle area)
    {
        string[] names = rows[side * 2], texts = rows[side * 2 + 1]; Color tone = side == 0 ? GoodColor : WarnColor; float z = Z;
        var flags = TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;
        TextRenderer.DrawText(g, (side == 0 ? DoneTitle : LeftTitle) + "  " + names.Length, StrongFont, new Rectangle(area.X, area.Y, area.Width, StrongFont.Height), tone, flags);
        int top = area.Y + StrongFont.Height + (int)(10 * z), indent = (int)(30 * z);
        if (names.Length == 0) { TextRenderer.DrawText(g, side == 0 ? DoneEmpty : LeftEmpty, SmallFont, new Rectangle(area.X, top, area.Width, SmallFont.Height), MutedColor, flags); return; }
        for (int i = 0; i < Math.Min(Most, names.Length); i++, top += RowHeight)
        {
            float size = 18 * z; var dot = new RectangleF(area.X + 1, top + (RowHeight - size) / 2f - 3 * z, size, size);
            using (var fill = new SolidBrush(Color.FromArgb(48, tone))) g.FillEllipse(fill, dot);
            using (var pen = new Pen(tone, 1.8f * z)) { pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
                float x = dot.X, y = dot.Y, u = size / 18f;
                if (side == 0) g.DrawLines(pen, new[] { new PointF(x + 5 * u, y + 9.5f * u), new PointF(x + 8 * u, y + 12.5f * u), new PointF(x + 13 * u, y + 6 * u) });
                else { g.DrawLine(pen, x + 9 * u, y + 4.8f * u, x + 9 * u, y + 9.6f * u); using (var end = new SolidBrush(tone)) g.FillEllipse(end, x + 7.8f * u, y + 11.8f * u, 2.4f * u, 2.4f * u); } }
            TextRenderer.DrawText(g, names[i], Font, new Rectangle(area.X + indent, top, area.Width - indent, Font.Height), ForeColor, flags);
            TextRenderer.DrawText(g, i < texts.Length ? texts[i] : "", SmallFont, new Rectangle(area.X + indent, top + Font.Height, area.Width - indent, SmallFont.Height), MutedColor, flags);
        }
        if (names.Length > Most) TextRenderer.DrawText(g, "+ " + (names.Length - Most), SmallFont, new Rectangle(area.X + indent, top, area.Width - indent, SmallFont.Height), MutedColor, flags);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(BackColor); g.SmoothingMode = SmoothingMode.AntiAlias;
        if (!ready) { TextRenderer.DrawText(g, Notice, SmallFont, new Rectangle(0, 0, Width, SmallFont.Height + 4), MutedColor, TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix); return; }
        int gap = (int)(36 * Z);
        if (Stacked) { Side(g, 1, new Rectangle(0, 0, Width, Height)); Side(g, 0, new Rectangle(0, Tall(1) + (int)(12 * Z), Width, Height)); return; }
        int half = (Width - gap) / 2;
        Side(g, 0, new Rectangle(0, 0, half, Height)); Side(g, 1, new Rectangle(half + gap, 0, half, Height));
        using (var pen = new Pen(LineColor)) g.DrawLine(pen, half + gap / 2, 2, half + gap / 2, Height - 4);
    }
}

public class ModernButton : Control, IButtonControl
{
    public override string Text { get { return base.Text; } set { base.Text = Idioma.T(value); } }
    private bool armed;
    private readonly MotionValue hover, press, chosen, wave, sheen;
    private Point touched;
    private Color accentColor = Color.SeaGreen, onAccentColor = Color.White, surfaceColor = Color.White,
        hoverColor = Color.Gainsboro, borderColor = Color.Silver, mutedColor = Color.Gray;
    private bool accent, selected;
    private string glyph = "";

    public DialogResult DialogResult { get; set; }
    public int Radius { get; set; }
    public Font GlyphFont { get; set; }
    public string Glyph { get { return glyph; } set { glyph = value ?? ""; Invalidate(); } }
    private bool compact;
    // Solo el ícono: lo usan las barras cuando no entran todos los botones.
    public bool Compact { get { return compact; } set { if (compact == value) return; compact = value && glyph.Length > 0; Size = GetPreferredSize(Size.Empty); Invalidate(); } }
    public bool Accent { get { return accent; } set { accent = value; Invalidate(); } }
    // Para grupos de botones donde uno queda elegido.
    public bool Selected { get { return selected; } set { selected = value; chosen.Go(value ? 1f : 0f, 160); Invalidate(); } }
    public Color AccentColor { get { return accentColor; } set { accentColor = value; Invalidate(); } }
    public Color OnAccentColor { get { return onAccentColor; } set { onAccentColor = value; Invalidate(); } }
    public Color SurfaceColor { get { return surfaceColor; } set { surfaceColor = value; Invalidate(); } }
    public Color HoverColor { get { return hoverColor; } set { hoverColor = value; Invalidate(); } }
    public Color BorderColor { get { return borderColor; } set { borderColor = value; Invalidate(); } }
    public Color MutedColor { get { return mutedColor; } set { mutedColor = value; Invalidate(); } }

    public ModernButton()
    {
        hover = new MotionValue(this); press = new MotionValue(this); chosen = new MotionValue(this); wave = new MotionValue(this); sheen = new MotionValue(this);
        // Para los lectores de pantalla es un botón, y su nombre es el texto aunque se vea solo el ícono.
        AccessibleRole = AccessibleRole.PushButton;
        Radius = 8;
        Padding = new Padding(16, 7, 16, 7);
        Cursor = Cursors.Hand;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint | ControlStyles.Selectable |
                 ControlStyles.StandardClick, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
    }

    public void NotifyDefault(bool value) { }

    public void PerformClick()
    {
        if (CanSelect || Enabled) OnClick(EventArgs.Empty);
    }

    protected override void OnClick(EventArgs e)
    {
        Form form = FindForm();
        if (form != null && DialogResult != DialogResult.None) form.DialogResult = DialogResult;
        base.OnClick(e);
    }

    public override Size GetPreferredSize(Size proposed)
    {
        Size text = TextRenderer.MeasureText(Text, Font);
        if (compact) { int side = Math.Max(text.Height + Padding.Vertical, 34); return new Size(side + 6, side); }
        int width = text.Width + Padding.Horizontal;
        if (glyph.Length > 0 && GlyphFont != null)
            width += TextRenderer.MeasureText(glyph, GlyphFont).Width + 2;
        return new Size(Math.Max(width, 40), Math.Max(text.Height + Padding.Vertical, 34));
    }

    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); if (AutoSize) Size = GetPreferredSize(Size.Empty); Invalidate(); }
    protected override void OnFontChanged(EventArgs e) { base.OnFontChanged(e); if (AutoSize) Size = GetPreferredSize(Size.Empty); }
    protected override void OnEnabledChanged(EventArgs e) { base.OnEnabledChanged(e); Invalidate(); }
    protected override void OnMouseEnter(EventArgs e) { hover.Go(1f, 130); if (accent && Enabled) sheen.Play(0f, 1f, 700); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover.Go(0f, 180); press.Go(0f, 140); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { press.Go(1f, 60); touched = e.Location; wave.Play(0f, 1f, 480); Focus(); Invalidate(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { press.Go(0f, 160); base.OnMouseUp(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { armed = false; Invalidate(); base.OnLostFocus(e); }

    protected override bool IsInputKey(Keys keyData)
    {
        return keyData == Keys.Enter || keyData == Keys.Space || base.IsInputKey(keyData);
    }

    // La tecla tiene que apretarse acá: si se apretó en otra ventana y se suelta en esta, no cuenta.
    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) armed = true;
        base.OnKeyDown(e);
    }

    protected override void OnKeyUp(KeyEventArgs e)
    {
        if (armed && (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space)) { armed = false; PerformClick(); }
        base.OnKeyUp(e);
    }

    private static Color Blend(Color a, Color b, float amount)
    {
        return Color.FromArgb(
            (int)(a.R + (b.R - a.R) * amount), (int)(a.G + (b.G - a.G) * amount), (int)(a.B + (b.B - a.B) * amount));
    }

    // La onda sale de donde se hizo clic; en los botones de color, un brillo pasa al acercar el mouse.
    private void DrawLights(Graphics g, GraphicsPath path, Color ink)
    {
        bool rings = wave.Now > 0f && wave.Now < 1f, shines = accent && sheen.Now > 0f && sheen.Now < 1f;
        if (!rings && !shines) return;
        GraphicsState saved = g.Save();
        g.SetClip(path, CombineMode.Intersect);
        if (rings)
        {
            float far = (float)Math.Sqrt(Math.Pow(Math.Max(touched.X, Width - touched.X), 2) + Math.Pow(Math.Max(touched.Y, Height - touched.Y), 2)), r = far * wave.Now;
            using (var ring = new SolidBrush(Color.FromArgb((int)(70 * (1 - wave.Now)), ink))) g.FillEllipse(ring, touched.X - r, touched.Y - r, 2 * r, 2 * r);
        }
        if (shines)
        {
            float band = Math.Max(24f, Height * 0.9f), at = -band + (Width + band) * sheen.Now;
            using (var light = new LinearGradientBrush(new RectangleF(at - 1, 0, band + 2, Math.Max(1, Height)), Color.Transparent, Color.Transparent, 0f))
            {
                light.InterpolationColors = new ColorBlend { Positions = new[] { 0f, 0.5f, 1f }, Colors = new[] { Color.FromArgb(0, 255, 255, 255), Color.FromArgb(75, 255, 255, 255), Color.FromArgb(0, 255, 255, 255) } };
                g.FillRectangle(light, at, 0, band, Height);
            }
        }
        g.Restore(saved);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Color outside = Parent != null ? Parent.BackColor : SystemColors.Control;
        e.Graphics.Clear(outside);
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        Color back, fore, border;
        if (!Enabled)
        {
            back = surfaceColor; fore = mutedColor; border = borderColor;
        }
        else if (accent)
        {
            back = Blend(Blend(accentColor, onAccentColor, 0.12f * hover.Now), Color.Black, 0.18f * press.Now);
            fore = onAccentColor; border = back;
        }
        else
        {
            back = Blend(Blend(surfaceColor, hoverColor, Math.Max(hover.Now, chosen.Now)), ForeColor, 0.08f * press.Now);
            fore = Blend(ForeColor, accentColor, chosen.Now); border = Blend(borderColor, accentColor, Math.Max(chosen.Now, 0.45f * hover.Now));
        }
        // Al apretarlo se hunde apenas.
        float sink = press.Now * 1.2f;
        var bounds = new RectangleF(0.5f + sink, 0.5f + sink, Width - 1.5f - sink * 2, Height - 1.5f - sink * 2);
        using (var path = Shapes.Rounded(bounds, Radius))
        using (var fill = new SolidBrush(back))
        using (var pen = new Pen(Focused && ShowFocusCues ? (accent ? fore : accentColor) : border, Focused && ShowFocusCues ? 1.6f : 1f))
        {
            if (Enabled && accent && Width > 2) using (var wash = new LinearGradientBrush(new RectangleF(-1, -1, Width + 2, Height + 2), back, Shapes.Partner(back), 0f)) e.Graphics.FillPath(wash, path);
            else e.Graphics.FillPath(fill, path);
            if (Enabled) DrawLights(e.Graphics, path, fore);
            e.Graphics.DrawPath(pen, path);
        }
        var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
        if (compact && GlyphFont != null)
            TextRenderer.DrawText(e.Graphics, glyph, GlyphFont, ClientRectangle, fore, flags & ~TextFormatFlags.EndEllipsis);
        else if (glyph.Length > 0 && GlyphFont != null)
        {
            Size g = TextRenderer.MeasureText(glyph, GlyphFont);
            Size t = TextRenderer.MeasureText(Text, Font);
            int total = g.Width + t.Width;
            int left = (Width - total) / 2;
            TextRenderer.DrawText(e.Graphics, glyph, GlyphFont, new Rectangle(left, 0, g.Width, Height), fore, flags);
            TextRenderer.DrawText(e.Graphics, Text, Font, new Rectangle(left + g.Width, 0, t.Width + 2, Height), fore, flags);
        }
        else
            TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, fore, flags);
    }
}

// Botón de la barra lateral: ícono, texto y marca de sección activa.
public class NavButton : Control
{
    public override string Text { get { return base.Text; } set { base.Text = Idioma.T(value); } }
    private bool selected, armed;
    private readonly MotionValue hover, chosen, beat, hop;
    private static WeakReference before;
    private int side;
    private string badge = "";
    private string glyph = "";
    private Color accentColor = Color.SeaGreen, hoverColor = Color.Gainsboro, selectedColor = Color.Honeydew, mutedColor = Color.Gray;

    // El color de la página: tiñe el cuadradito del ícono, y es el mismo que lleva arriba de la página.
    public Color Hue { get; set; }
    public Color OnAccentColor { get; set; }
    public Font GlyphFont { get; set; }
    public string Glyph { get { return glyph; } set { glyph = value ?? ""; Invalidate(); } }
    // Menú plegado: solo el ícono, y un punto donde iría el número.
    private bool rail;
    public bool Rail { get { return rail; } set { if (rail == value) return; rail = value; Invalidate(); } }
    // El número late cuando cambia.
    public string Badge { get { return badge; } set { string next = value ?? ""; if (next == badge) return; badge = next; if (next.Length > 0) beat.Play(0f, 1f, 450); Invalidate(); } }
    public bool Selected { get { return selected; } set { if (selected == value) return; selected = value; if (value) { From(); hop.Play(0f, 1f, 420); } chosen.Go(value ? 1f : 0f, value ? 220 : 140); Invalidate(); } }
    public Color AccentColor { get { return accentColor; } set { accentColor = value; Invalidate(); } }
    public Color HoverColor { get { return hoverColor; } set { hoverColor = value; Invalidate(); } }
    public Color SelectedColor { get { return selectedColor; } set { selectedColor = value; Invalidate(); } }
    public Color MutedColor { get { return mutedColor; } set { mutedColor = value; Invalidate(); } }

    // La marca llega desde donde estaba la página anterior: de arriba o de abajo.
    private void From()
    {
        var last = before != null ? before.Target as NavButton : null;
        side = last == null || last == this || last.IsDisposed ? 0 : Math.Sign(last.Top - Top);
        before = new WeakReference(this);
    }

    public NavButton()
    {
        hover = new MotionValue(this); chosen = new MotionValue(this); beat = new MotionValue(this); hop = new MotionValue(this);
        Cursor = Cursors.Hand;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint | ControlStyles.Selectable, true);
    }

    protected override void OnMouseEnter(EventArgs e) { hover.Go(1f, 120); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover.Go(0f, 180); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { armed = false; Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys keyData) { return keyData == Keys.Enter || keyData == Keys.Space || base.IsInputKey(keyData); }
    protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) armed = true; base.OnKeyDown(e); }
    protected override void OnKeyUp(KeyEventArgs e)
    {
        if (armed && (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space)) { armed = false; OnClick(EventArgs.Empty); }
        base.OnKeyUp(e);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Color outside = Parent != null ? Parent.BackColor : SystemColors.Control;
        var g = e.Graphics; g.Clear(outside); g.SmoothingMode = SmoothingMode.AntiAlias;
        // Las medidas se eligieron con la pantalla al 125 %, donde la letra mide 22 de alto: siguen a la letra.
        float z = Font.Height / 22f;
        float over = Focused && ShowFocusCues ? 1f : hover.Now, mark = chosen.Now;
        bool dark = outside.GetBrightness() < 0.5f;
        Color hue = Hue.IsEmpty ? accentColor : Hue, on = OnAccentColor.IsEmpty ? outside : OnAccentColor;
        var bounds = new RectangleF(4 * z, 1.5f, Width - 8 * z, Height - 3f);
        if (over > 0) using (var path = Shapes.Rounded(bounds, 9 * z)) using (var fill = new SolidBrush(Motion.Mix(outside, hoverColor, over * (1 - mark)))) g.FillPath(fill, path);
        if (mark > 0.02f)
        {
            // La página elegida es una pastilla de color. Llega desde el lado de la página anterior.
            var pill = bounds; pill.Y += side * (1 - mark) * Height * 0.4f;
            using (var path = Shapes.Rounded(pill, 9 * z))
            using (var fill = new LinearGradientBrush(new RectangleF(pill.X - 1, pill.Y - 1, pill.Width + 2, pill.Height + 2), Color.FromArgb((int)(255 * mark), accentColor), Color.FromArgb((int)(255 * mark), Shapes.Partner(accentColor)), 0f))
                g.FillPath(fill, path);
        }
        // El ícono va en un cuadradito teñido, y da un saltito al elegir la página.
        float jump = hop.Now > 0f && hop.Now < 1f ? (float)(4 * z * Math.Sin(Math.PI * hop.Now)) : 0f, side2 = Math.Min(Height - 5f, 25 * z);
        var tile = new RectangleF(rail ? (Width - side2) / 2f : 10 * z, (Height - side2) / 2f - jump, side2, side2);
        Color sign = Motion.Mix(dark ? Motion.Mix(hue, Color.White, 0.25f) : Motion.Mix(hue, Color.Black, 0.18f), on, mark);
        using (var path = Shapes.Rounded(tile, 7 * z)) using (var fill = new SolidBrush(Motion.Mix(Motion.Mix(outside, hue, dark ? 0.2f : 0.15f), Motion.Mix(accentColor, on, 0.16f), mark))) g.FillPath(fill, path);
        if (glyph.Length > 0)
        {
            var spot = Rectangle.Round(tile); spot.Inflate((int)(6 * z), (int)(6 * z)); if (z > 1.15f) spot.Y += 1;
            TextRenderer.DrawText(g, glyph, GlyphFont ?? Font, spot, sign, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoClipping | TextFormatFlags.NoPadding);
        }
        if (rail)
        {
            if (string.IsNullOrEmpty(Badge)) return;
            float dot = (8 + (beat.Now < 1f ? 3f * (float)Math.Sin(Math.PI * beat.Now) : 0f)) * z;
            var at = new RectangleF(tile.Right - dot * 0.55f, Math.Max(0, tile.Y - dot * 0.3f), dot, dot);
            using (var ring = new SolidBrush(outside)) g.FillEllipse(ring, at.X - 1.5f * z, at.Y - 1.5f * z, dot + 3 * z, dot + 3 * z);
            using (var fill = new SolidBrush(accentColor)) g.FillEllipse(fill, at);
            return;
        }
        Color ink = Motion.Mix(ForeColor, on, mark);
        var flags = TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
        // El texto se corre apenas al pasar el mouse.
        int left = (int)Math.Round(tile.Right + 7 * z + 3 * z * over * (1 - mark));
        int right = Width - (int)Math.Round(11 * z);
        if (!string.IsNullOrEmpty(Badge))
        {
            Size size = TextRenderer.MeasureText(Badge, Font);
            float tall = Math.Min(22 * z, Height - 5f);
            var pill = new RectangleF(right - size.Width - 8 * z, (Height - tall) / 2f, size.Width + 8 * z, tall);
            float grow = beat.Now < 1f ? 2.5f * (float)Math.Sin(Math.PI * beat.Now) : 0f;
            pill.Inflate(grow, grow);
            using (var path = Shapes.Rounded(pill, pill.Height / 2f)) using (var fill = new SolidBrush(Motion.Mix(hoverColor, on, mark))) g.FillPath(fill, path);
            TextRenderer.DrawText(g, Badge, Font, Rectangle.Round(pill), Motion.Mix(ForeColor, dark ? on.GetBrightness() < 0.5f ? Color.White : accentColor : accentColor, mark), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
            right = (int)(pill.X - 4 * z);
        }
        TextRenderer.DrawText(g, Text, Font, new Rectangle(left, 0, Math.Max(0, right - left), Height), ink, flags);
    }
}

// El ícono grande de arriba de cada página, con el color de esa página.
public class HeaderTile : Control
{
    private string glyph = "";
    public string Glyph { get { return glyph; } set { glyph = value ?? ""; Invalidate(); } }
    public Color Hue { get; set; }
    public HeaderTile() { SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); TabStop = false; }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent != null ? Parent.BackColor : BackColor); g.SmoothingMode = SmoothingMode.AntiAlias;
        var box = new RectangleF(1, 1, Width - 3, Height - 3); Color hue = Hue.IsEmpty ? Color.Teal : Hue;
        using (var path = Shapes.Rounded(box, Width * 0.27f))
        {
            using (var fill = new LinearGradientBrush(new RectangleF(0, 0, Width, Height), Motion.Mix(hue, Color.White, 0.12f), Motion.Mix(hue, Color.FromArgb(0x1B, 0x1F, 0x4A), 0.38f), 55f)) g.FillPath(fill, path);
            GraphicsState saved = g.Save(); g.SetClip(path);
            using (var shine = new SolidBrush(Color.FromArgb(26, Color.White))) g.FillEllipse(shine, -Width * 0.3f, -Height * 0.75f, Width * 1.5f, Height * 1.2f);
            g.Restore(saved);
            using (var edge = new Pen(Color.FromArgb(60, Color.White))) g.DrawPath(edge, path);
        }
        TextRenderer.DrawText(g, glyph, Font, ClientRectangle, Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
    }
}

// Barra de uso con esquinas redondeadas.
// Cartel de la página Juegos: siempre oscuro, con luces de neón, en los dos temas.
public class GameHero : Panel
{
    private bool active;
    private string heading = "", detail = "", state = "";
    // Al empezar una partida se encienden las luces y el punto late una vez; al abrir la página las franjas entran desde la izquierda.
    private readonly MotionValue lit, sweep, pulse;
    public bool Active { get { return active; } set { if (value && !active) pulse.Play(0f, 1f, 1100); active = value; lit.Go(value ? 1f : 0f, 650); Invalidate(); } }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) sweep.Play(0f, 1f, 750); }
    public string Heading { get { return heading; } set { heading = value; AccessibleName = value; Invalidate(); } }
    public string Detail { get { return detail; } set { detail = value; Invalidate(); } }
    public string State { get { return state; } set { state = value; Invalidate(); } }
    public Font HeadingFont { get; set; }
    public Font SmallFont { get; set; }
    public int TextWidth { get; set; }
    // Lugar de abajo que ocupan los botones cuando el cartel es angosto.
    public int Foot { get; set; }
    public float Scaling { get; set; }
    public static readonly Color Violet = Color.FromArgb(0xA8, 0x55, 0xF7), Cyan = Color.FromArgb(0x22, 0xD3, 0xEE), Pink = Color.FromArgb(0xF4, 0x3F, 0x9E), Night = Color.FromArgb(0x10, 0x0B, 0x1E);

    public GameHero()
    {
        lit = new MotionValue(this); sweep = new MotionValue(this); pulse = new MotionValue(this); sweep.Play(1f, 1f, 1);
        Scaling = 1; BackColor = Night;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : Night);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        float k = Scaling;
        var box = new RectangleF(1, 1, Width - 3, Height - 3);
        using (var path = Shapes.Rounded(box, 12 * k))
        {
            using (var back = new LinearGradientBrush(box, Color.FromArgb(0x24, 0x10, 0x46), Night, 0f)) g.FillPath(back, path);
            GraphicsState saved = g.Save();
            g.SetClip(path);
            // Franjas inclinadas, más vivas con un juego en marcha.
            int glow = (int)((30 + 40 * lit.Now) * sweep.Now);
            for (int i = 0; i < 4; i++)
            {
                float x = Width * 0.40f + i * 46 * k - (1 - sweep.Now) * (160 + 60 * i) * k;
                using (var brush = new SolidBrush(Color.FromArgb(glow - i * (glow / 5), i % 2 == 0 ? Violet : Cyan)))
                    g.FillPolygon(brush, new[] { new PointF(x + 70 * k, 0), new PointF(x + 88 * k, 0), new PointF(x + 18 * k, Height), new PointF(x, Height) });
            }
            g.Restore(saved);
            using (var edge = new LinearGradientBrush(box, Motion.Mix(Violet, Pink, lit.Now), Cyan, 0f)) using (var pen = new Pen(edge, (1.2f + 0.8f * lit.Now) * k)) g.DrawPath(pen, path);
        }
        var flags = TextFormatFlags.Left | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis;
        int left = (int)(24 * k), room = TextWidth > 0 ? TextWidth : Width - 2 * left;
        Color tone = Motion.Mix(Cyan, Pink, lit.Now);
        if (pulse.Now > 0f && pulse.Now < 1f)
        {
            float r = (4 + 9 * pulse.Now) * k;
            using (var halo = new SolidBrush(Color.FromArgb((int)(150 * (1 - pulse.Now)), tone))) g.FillEllipse(halo, left + 4 * k - r, 29 * k - r, 2 * r, 2 * r);
        }
        using (var dot = new SolidBrush(tone)) g.FillEllipse(dot, left, 25 * k, 8 * k, 8 * k);
        TextRenderer.DrawText(g, Idioma.T(state), SmallFont ?? Font, new Rectangle(left + (int)(14 * k), (int)(18 * k), room - (int)(14 * k), (int)(22 * k)), tone, flags | TextFormatFlags.VerticalCenter);
        TextRenderer.DrawText(g, heading, HeadingFont ?? Font, new Rectangle(left - (int)(3 * k), (int)(42 * k), room, (int)(44 * k)), Color.White, flags | TextFormatFlags.VerticalCenter);
        TextRenderer.DrawText(g, detail, Font, new Rectangle(left, (int)(90 * k), room, Height - Foot - (int)(98 * k)), Color.FromArgb(0xC9, 0xC2, 0xDE), (flags & ~TextFormatFlags.EndEllipsis) | TextFormatFlags.WordBreak);
    }
}

// Medidor de la página Juegos: un número y una barra en segmentos.
public class GameMeter : Control
{
    private int level; private string caption = "", number = "";
    private readonly MotionValue shown;
    public int Level { get { return level; } set { level = Math.Max(0, Math.Min(100, value)); shown.Go(level, 500); } }
    public string Caption { get { return caption; } set { caption = value; Invalidate(); } }
    public string Number { get { return number; } set { if (number == value) return; number = value; AccessibleName = caption + ": " + value; Invalidate(); } }
    public Color Tone { get; set; }
    public Font NumberFont { get; set; }
    public float Scaling { get; set; }

    public GameMeter()
    {
        shown = new MotionValue(this);
        Scaling = 1; Tone = GameHero.Cyan; AccessibleRole = AccessibleRole.Indicator;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : GameHero.Night);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        float k = Scaling;
        using (var path = Shapes.Rounded(new RectangleF(1, 1, Width - 3, Height - 3), 10 * k))
        using (var back = new SolidBrush(Color.FromArgb(0x16, 0x10, 0x28))) using (var pen = new Pen(Color.FromArgb(120, Tone), k)) { g.FillPath(back, path); g.DrawPath(pen, path); }
        int pad = (int)(14 * k);
        var flags = TextFormatFlags.NoPrefix | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis;
        var line = new Rectangle(pad, (int)(8 * k), Width - 2 * pad, (int)(30 * k));
        int wide = TextRenderer.MeasureText(number, NumberFont ?? Font).Width;
        TextRenderer.DrawText(g, number, NumberFont ?? Font, line, Color.White, flags | TextFormatFlags.Right);
        // Si el nombre no entra al lado del número, va en dos renglones.
        string name = Idioma.T(caption); int side = line.Width - wide;
        var over = TextFormatFlags.NoPrefix | TextFormatFlags.WordBreak;
        if (TextRenderer.MeasureText(g, name, Font, Size.Empty, TextFormatFlags.NoPrefix).Width + 2 * k <= side) TextRenderer.DrawText(g, name, Font, new Rectangle(line.X, line.Y, side, line.Height), Color.FromArgb(0xB7, 0xAE, 0xD0), flags);
        else TextRenderer.DrawText(g, name, Font, new Rectangle(line.X, (int)(6 * k), side, (int)(42 * k)), Color.FromArgb(0xB7, 0xAE, 0xD0), over);
        const int parts = 16;
        float gap = 3 * k, width = (Width - 2 * pad - gap * (parts - 1)) / parts, top = Height - 20 * k;
        for (int i = 0; i < parts; i++)
            using (var brush = new SolidBrush(i * 100 < shown.Now * parts ? Tone : Color.FromArgb(0x33, 0x29, 0x4D)))
                g.FillRectangle(brush, pad + i * (width + gap), top, width, 8 * k);
    }
}

// Un puntaje de 0 a 100 en un anillo. Sin valor muestra solo la pista.
public class ScoreRing : Control
{
    private int score = -1;
    private Color trackColor = Color.Gainsboro;
    private Color inkColor = Color.Black;

    private readonly MotionValue shown, flash;
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible && score > 0) shown.Play(0, score, 750); }
    public int Score { get { return score; } set { int was = score; score = Math.Max(-1, Math.Min(100, value)); if (was >= 0 && score > was) flash.Play(0f, 1f, 1300); AccessibleName = score < 0 ? Idioma.T("Sin puntaje") : score + " / 100"; shown.Go(Math.Max(0, score), 750); Invalidate(); } }
    public Color TrackColor { get { return trackColor; } set { trackColor = value; Invalidate(); } }
    public Color InkColor { get { return inkColor; } set { inkColor = value; Invalidate(); } }

    public ScoreRing()
    {
        shown = new MotionValue(this); flash = new MotionValue(this);
        AccessibleRole = AccessibleRole.Indicator;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : BackColor);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        int side = Math.Min(Width, Height);
        float thick = side * 0.1f;
        var box = new RectangleF((Width - side) / 2f + thick / 2 + 1, (Height - side) / 2f + thick / 2 + 1, side - thick - 2, side - thick - 2);
        using (var pen = new Pen(trackColor, thick)) g.DrawEllipse(pen, box);
        if (score > 0 && shown.Now > 0.5f)
            // Si el puntaje subió, el anillo se ilumina una vez.
            using (var pen = new Pen(flash.Now > 0f && flash.Now < 1f ? Motion.Mix(ForeColor, Color.White, 0.55f * (float)Math.Sin(Math.PI * flash.Now)) : ForeColor, thick) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawArc(pen, box, -90, 3.6f * shown.Now);
        TextRenderer.DrawText(g, score < 0 ? "…" : ((int)Math.Round(shown.Now)).ToString(), Font, ClientRectangle, inkColor,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
    }
}

public class UsageBar : Control
{
    private double value;
    private Color trackColor = Color.Gainsboro;

    private readonly MotionValue shown, shine;
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) shown.Play(0, (float)value, 600); }
    public double Value
    {
        get { return value; }
        set
        {
            double was = this.value; this.value = Math.Max(0, Math.Min(1, value)); shown.Go((float)this.value, 600);
            // Se liberó espacio: un destello recorre la barra.
            if (was > 0 && was - this.value > 0.0005) shine.Play(0f, 1f, 1100);
        }
    }
    public Color TrackColor { get { return trackColor; } set { trackColor = value; Invalidate(); } }

    public UsageBar()
    {
        shown = new MotionValue(this); shine = new MotionValue(this);
        AccessibleRole = AccessibleRole.ProgressBar;
        Height = 10;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Color outside = Parent != null ? Parent.BackColor : SystemColors.Control;
        e.Graphics.Clear(outside);
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        float radius = Height / 2f;
        using (var path = Shapes.Rounded(new RectangleF(0, 0, Width - 1, Height - 1), radius))
        using (var fill = new SolidBrush(trackColor))
            e.Graphics.FillPath(fill, path);
        float width = (float)((Width - 1) * shown.Now);
        if (width >= 1)
        {
            using (var path = Shapes.Rounded(new RectangleF(0, 0, Math.Max(width, Height), Height - 1), radius))
            using (var fill = new SolidBrush(ForeColor))
            {
                e.Graphics.FillPath(fill, path);
                if (shine.Now > 0f && shine.Now < 1f)
                {
                    float band = Math.Max(24f, Width * 0.18f), at = -band + (width + band) * shine.Now;
                    using (var light = new LinearGradientBrush(new RectangleF(at - 1, 0, band + 2, Math.Max(1, Height)), Color.Transparent, Color.Transparent, 0f))
                    {
                        light.InterpolationColors = new ColorBlend { Positions = new[] { 0f, 0.5f, 1f }, Colors = new[] { Color.FromArgb(0, 255, 255, 255), Color.FromArgb(190, 255, 255, 255), Color.FromArgb(0, 255, 255, 255) } };
                        e.Graphics.SetClip(path);
                        e.Graphics.FillRectangle(light, at, 0, band, Height);
                        e.Graphics.ResetClip();
                    }
                }
            }
        }
    }
}

public sealed class CleanupProgressBar : Control
{
    private readonly System.Windows.Forms.Timer animation;
    private readonly MotionValue shown;
    private int position;
    private int total;
    private Color trackColor = Color.Gainsboro;

    public int Value { get; private set; }
    public Color TrackColor { get { return trackColor; } set { trackColor = value; Invalidate(); } }

    public CleanupProgressBar()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
        shown = new MotionValue(this);
        animation = new System.Windows.Forms.Timer();
        animation.Interval = 33;
        animation.Tick += (sender, args) =>
        {
            position = (position + 7) % Math.Max(1, Width + Width / 4);
            Invalidate();
        };
    }

    public void Begin(int maximum)
    {
        total = maximum;
        Value = position = 0;
        shown.Play(0, 0, 1);
        if (total == 0)
            animation.Start();
        else
            animation.Stop();
        Invalidate();
    }

    public void Advance(int processed)
    {
        if (total == 0) return;
        Value = Math.Min(processed, total);
        shown.Go((float)Value / total, 220);
    }

    public void End()
    {
        animation.Stop();
    }

    protected override void OnPaint(PaintEventArgs args)
    {
        Color outside = Parent != null ? Parent.BackColor : SystemColors.Control;
        args.Graphics.Clear(outside);
        args.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        float radius = Height / 2f;
        using (var path = Shapes.Rounded(new RectangleF(0, 0, Width - 1, Height - 1), radius))
        using (var fill = new SolidBrush(trackColor))
            args.Graphics.FillPath(fill, path);
        int width = total == 0 ? Width / 4 : (int)(Width * shown.Now);
        int left = total == 0 ? position - width : 0;
        if (width <= 0) return;
        args.Graphics.SetClip(new Rectangle(0, 0, Width, Height));
        using (var path = Shapes.Rounded(new RectangleF(left, 0, Math.Max(width, Height), Height - 1), radius))
        using (var fill = new SolidBrush(ForeColor))
            args.Graphics.FillPath(fill, path);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
            animation.Dispose();
        base.Dispose(disposing);
    }
}

// Reconoce la misma foto con otro tamaño o calidad. Cada foto se resume en dos huellas de 64 bits y una grilla
// de colores; el resumen queda guardado, así que la segunda vez es rápida.
public sealed class PhotoInfo
{
    public string Path, Taken = "";
    public long Length, Stamp;
    public int Width, Height;
    public ulong Across, Down;
    public byte[] Colors = new byte[48];
    public bool Flat;
    public long Pixels { get { return (long)Width * Height; } }
}

public sealed class PhotoPair { public PhotoInfo Keep, Copy; }

public static class PhotoIndex
{
    public static PhotoInfo Read(string path)
    {
        var file = new System.IO.FileInfo(path);
        var info = new PhotoInfo { Path = path, Length = file.Length, Stamp = file.LastWriteTimeUtc.Ticks };
        using (var stream = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite | System.IO.FileShare.Delete))
        using (Image image = WicPhoto.Handles(path) ? WicPhoto.Load(path, info) : Image.FromStream(stream, false, false))
        using (var small = new Bitmap(36, 36, System.Drawing.Imaging.PixelFormat.Format24bppRgb))
        {
            int turn = 1;
            foreach (int id in image.PropertyIdList)
            {
                if (id == 0x0112) { byte[] value = image.GetPropertyItem(id).Value; if (value.Length >= 2) turn = BitConverter.ToUInt16(value, 0); }
                if (id == 0x9003) info.Taken = System.Text.Encoding.ASCII.GetString(image.GetPropertyItem(id).Value).Trim('\0', ' ').Replace('\t', ' ');
            }
            using (Graphics g = Graphics.FromImage(small))
            {
                g.Clear(Color.White);
                g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(image, new Rectangle(0, 0, 36, 36));
            }
            if (turn == 3) small.RotateFlip(RotateFlipType.Rotate180FlipNone);
            if (turn == 6) small.RotateFlip(RotateFlipType.Rotate90FlipNone);
            if (turn == 8) small.RotateFlip(RotateFlipType.Rotate270FlipNone);
            bool side = turn == 6 || turn == 8;
            info.Width = side ? image.Height : image.Width;
            info.Height = side ? image.Width : image.Height;
            Summarize(small, info);
        }
        return info;
    }

    // Un cuadro de un video, para compararlo igual que una foto.
    public static PhotoInfo Describe(Image image)
    {
        var info = new PhotoInfo { Path = "", Width = image.Width, Height = image.Height };
        using (var small = new Bitmap(36, 36, System.Drawing.Imaging.PixelFormat.Format24bppRgb))
        {
            using (Graphics g = Graphics.FromImage(small))
            {
                g.Clear(Color.White);
                g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(image, new Rectangle(0, 0, 36, 36));
            }
            Summarize(small, info);
        }
        return info;
    }

    private static void Summarize(Bitmap small, PhotoInfo info)
    {
        var light = new double[9, 9];
        var colors = new double[4, 4, 3];
        double sum = 0, squares = 0;
        for (int y = 0; y < 36; y++)
            for (int x = 0; x < 36; x++)
            {
                Color c = small.GetPixel(x, y);
                double l = 0.299 * c.R + 0.587 * c.G + 0.114 * c.B;
                light[y / 4, x / 4] += l / 16;
                sum += l; squares += l * l;
                colors[y / 9, x / 9, 0] += c.R / 81.0; colors[y / 9, x / 9, 1] += c.G / 81.0; colors[y / 9, x / 9, 2] += c.B / 81.0;
            }
        double mean = sum / 1296;
        int steps = 0;
        for (int y = 0; y < 8; y++)
            for (int x = 0; x < 8; x++)
            {
                double right = light[y, x + 1] - light[y, x], below = light[y + 1, x] - light[y, x];
                if (right > 0) info.Across |= 1UL << (y * 8 + x);
                if (below > 0) info.Down |= 1UL << (y * 8 + x);
                if (Math.Abs(right) > 3) steps++;
                if (Math.Abs(below) > 3) steps++;
            }
        // Una hoja casi en blanco o un fondo liso se parecen a cualquier otro: no se comparan.
        info.Flat = squares / 1296 - mean * mean < 64 || steps < 40;
        for (int y = 0; y < 4; y++)
            for (int x = 0; x < 4; x++)
                for (int k = 0; k < 3; k++) info.Colors[(y * 4 + x) * 3 + k] = (byte)Math.Max(0, Math.Min(255, Math.Round(colors[y, x, k])));
    }

    private static int Bits(ulong value) { int count = 0; while (value != 0) { value &= value - 1; count++; } return count; }

    public static bool Similar(PhotoInfo a, PhotoInfo b)
    {
        if (a.Flat || b.Flat || a.Height == 0 || b.Height == 0) return false;
        // Dos fotos sacadas en momentos distintos son dos fotos, aunque se parezcan (una ráfaga, por ejemplo).
        if (a.Taken != "" && b.Taken != "" && a.Taken != b.Taken) return false;
        double shape = ((double)a.Width / a.Height) / ((double)b.Width / b.Height);
        if (shape < 0.97 || shape > 1.03) return false;
        if (Bits(a.Across ^ b.Across) + Bits(a.Down ^ b.Down) > 10) return false;
        int total = 0, worst = 0;
        for (int i = 0; i < 48; i++) { int gap = Math.Abs(a.Colors[i] - b.Colors[i]); total += gap; worst = Math.Max(worst, gap); }
        return total <= 48 * 6 && worst <= 24;
    }

    private static string Save(PhotoInfo p)
    {
        return string.Join("\t", new[] { p.Path, p.Length.ToString(), p.Stamp.ToString(), p.Width.ToString(), p.Height.ToString(),
            p.Across.ToString("X"), p.Down.ToString("X"), Convert.ToBase64String(p.Colors), p.Taken, p.Flat ? "1" : "0" });
    }

    private static PhotoInfo Load(string line)
    {
        string[] part = line.Split('\t');
        if (part.Length != 10) return null;
        try
        {
            var hex = System.Globalization.NumberStyles.HexNumber;
            var info = new PhotoInfo { Path = part[0], Length = long.Parse(part[1]), Stamp = long.Parse(part[2]), Width = int.Parse(part[3]), Height = int.Parse(part[4]),
                Across = ulong.Parse(part[5], hex), Down = ulong.Parse(part[6], hex), Colors = Convert.FromBase64String(part[7]), Taken = part[8], Flat = part[9] == "1" };
            return info.Colors.Length == 48 ? info : null;
        }
        catch (FormatException) { return null; }
        catch (OverflowException) { return null; }
    }

    public static PhotoPair[] FindSimilar(string[] paths, string cacheFile, System.Collections.IDictionary progress)
    {
        var known = new Dictionary<string, PhotoInfo>(StringComparer.OrdinalIgnoreCase);
        try { foreach (string line in System.IO.File.ReadAllLines(cacheFile)) { PhotoInfo old = Load(line); if (old != null) known[old.Path] = old; } }
        catch (System.IO.IOException) { }
        var photos = new List<PhotoInfo>();
        if (progress != null) progress["Total"] = paths.Length;
        for (int i = 0; i < paths.Length; i++)
        {
            if (progress != null) progress["Hecho"] = i + 1;
            try
            {
                var file = new System.IO.FileInfo(paths[i]);
                PhotoInfo info;
                if (!known.TryGetValue(paths[i], out info) || info.Length != file.Length || info.Stamp != file.LastWriteTimeUtc.Ticks) info = Read(paths[i]);
                photos.Add(info);
            }
            catch (Exception) { }  // Dañada, en uso o con un formato que Windows no conoce: no se compara.
        }
        if (progress != null) progress["Total"] = 0;
        try { System.IO.File.WriteAllLines(cacheFile, photos.ConvertAll<string>(Save).ToArray()); } catch (System.IO.IOException) { }
        // Primero la de más resolución; con la misma, la que más pesa; si no, la más vieja.
        photos.Sort(delegate(PhotoInfo a, PhotoInfo b)
        {
            int order = b.Pixels.CompareTo(a.Pixels);
            if (order == 0) order = b.Length.CompareTo(a.Length);
            return order != 0 ? order : a.Stamp.CompareTo(b.Stamp);
        });
        var pairs = new List<PhotoPair>();
        var used = new bool[photos.Count];
        for (int i = 0; i < photos.Count; i++)
        {
            if (used[i] || photos[i].Flat) continue;
            for (int j = i + 1; j < photos.Count; j++)
            {
                if (used[j] || !Similar(photos[i], photos[j])) continue;
                // Las idénticas ya aparecen como duplicados, donde se comparan byte por byte.
                try { if (photos[i].Length == photos[j].Length && FileTools.SameContent(photos[i].Path, photos[j].Path)) continue; }
                catch (System.IO.IOException) { continue; }
                used[j] = true;
                pairs.Add(new PhotoPair { Keep = photos[i], Copy = photos[j] });
            }
        }
        return pairs.ToArray();
    }
}

// Lista con encabezado del color del tema, orden por columna y texto cuando está vacía.
public class ModernList : ListView
{
    private readonly ListViewSorter sorter = new ListViewSorter();
    private Color headerBack = Color.WhiteSmoke, headerFore = Color.DimGray, lineColor = Color.Gainsboro, mutedColor = Color.Gray;
    private string emptyText = "";
    private bool hideChecks;
    private MotionValue enter;

    // La fila se enciende y se apaga de a poco al pasar el mouse. Lo elegido y lo tildado se animan solo si fue con el mouse: al
    // volver a llenar la lista o al bajar con las flechas cambia directo.
    private readonly MotionValue warm, cool, pick, tick;
    private int cooling = -1, picked = -1, ticked = -1;
    private void Redraw(int index) { if (IsHandleCreated && index >= 0 && index < Items.Count) Invalidate(Items[index].Bounds); }
    private MotionValue RowMotion(Func<int> index) { var made = new MotionValue(this); made.Changed = delegate { Redraw(index()); }; return made; }
    protected Color RowColor(ListViewItem item, int index)
    {
        Color rest = index == hover ? Motion.Mix(BackColor, HoverColor, warm.Now) : index == cooling ? Motion.Mix(BackColor, HoverColor, cool.Now) : BackColor;
        return !item.Selected ? rest : index == picked ? Motion.Mix(HoverColor, SelectedColor, pick.Now) : SelectedColor;
    }
    protected override void OnItemSelectionChanged(ListViewItemSelectionChangedEventArgs e)
    {
        if (e.IsSelected) { picked = e.ItemIndex; if (MouseButtons != MouseButtons.None) pick.Play(0f, 1f, 220); else pick.Play(1f, 1f, 1); }
        base.OnItemSelectionChanged(e);
    }
    protected override void OnItemChecked(ItemCheckedEventArgs e)
    {
        if (MouseButtons != MouseButtons.None && e.Item.Checked) { ticked = e.Item.Index; tick.Play(0f, 1f, 200); } else if (ticked == e.Item.Index) ticked = -1;
        base.OnItemChecked(e);
    }

    // Las filas aparecen de arriba hacia abajo al abrir la página. Solo las que se ven: con miles cuesta lo mismo.
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) Appear(); }
    public void Appear()
    {
        if (Items.Count == 0) return;
        if (enter == null) enter = new MotionValue(this);
        enter.Play(0f, 1f, 460);
    }
    protected void Veil(Graphics g, Rectangle row)
    {
        if (enter == null || enter.Now >= 1f) return;
        float place = Math.Max(0f, Math.Min(1f, row.Y / (float)Math.Max(1, ClientSize.Height)));
        // Parejo de punta a punta: con el frenado de las otras animaciones las de abajo aparecían junto con las de arriba.
        float part = 1f - (float)Math.Pow(1f - enter.Now, 1.0 / 3);
        float seen = Math.Max(0f, Math.Min(1f, part * 1.7f - place * 0.7f));
        if (seen >= 1f) return;
        using (var cover = new SolidBrush(Color.FromArgb((int)(255 * (1f - seen)), BackColor))) g.FillRectangle(cover, row);
    }
    // Para una lista que a veces es solo para mirar: las casillas no se ven ni se dejan marcar.
    public bool HideChecks { get { return hideChecks; } set { hideChecks = value; Invalidate(); } }
    protected override void OnItemCheck(ItemCheckEventArgs e) { if (hideChecks) e.NewValue = CheckState.Unchecked; base.OnItemCheck(e); }

    public Color HeaderBack { get { return headerBack; } set { headerBack = value; Invalidate(); } }
    public Color HeaderFore { get { return headerFore; } set { headerFore = value; Invalidate(); } }
    public Color LineColor { get { return lineColor; } set { lineColor = value; Invalidate(); } }
    public Color MutedColor { get { return mutedColor; } set { mutedColor = value; Invalidate(); } }
    public string EmptyText { get { return emptyText; } set { emptyText = value ?? ""; Invalidate(); } }
    // Con dibujo o con explicación, el texto de la lista vacía va al medio y más grande.
    private string emptyHint = "";
    public string EmptyHint { get { return emptyHint; } set { emptyHint = value ?? ""; Invalidate(); } }
    public string EmptyGlyph { get; set; }
    public Font GlyphFont { get; set; }
    // Columna que se estira para llenar el ancho (-1 = ninguna).
    public int FillColumn { get; set; }
    // Columnas que se guardan, en este orden, cuando el nombre queda sin lugar.
    public int[] Spare { get; set; }
    // Columna de explicaciones: letra chica y hasta dos renglones (-1 = ninguna).
    public int DetailColumn { get; set; }
    // Dato que va en chico debajo del nombre, si el nombre entra en un renglón. -1: no hay.
    public int SubtitleColumn { get; set; }
    public Color HoverColor { get; set; }
    public Color SelectedColor { get; set; }
    public Color AccentColor { get; set; }
    public Font StrongFont { get; set; }
    public Font SmallFont { get; set; }
    public float Zoom { get; set; }
    protected int hover = -1;

    protected int Px(double value) { return (int)Math.Round(value * Zoom); }

    public ModernList()
    {
        warm = RowMotion(() => hover); cool = RowMotion(() => cooling); pick = RowMotion(() => picked); tick = RowMotion(() => ticked);
        View = View.Details;
        FullRowSelect = true;
        HideSelection = false;
        BorderStyle = BorderStyle.None;
        HeaderStyle = ColumnHeaderStyle.Clickable;
        OwnerDraw = true;
        DoubleBuffered = true;
        FillColumn = -1;
        DetailColumn = -1;
        SubtitleColumn = -1;
        Zoom = 1; HoverColor = Color.Gainsboro; SelectedColor = Color.LightGray; AccentColor = Color.SeaGreen;
        ListViewItemSorter = null;
    }

    public void SortBy(int column, bool descending)
    {
        sorter.Column = column;
        sorter.Descending = descending;
        ListViewItemSorter = sorter;
        Sort();
    }

    // Ancho que eligió el usuario (o el inicial) de cada columna: de ahí se parte siempre, para poder volver a agrandarlas.
    private int[] wanted;
    private bool fitting;

    protected override void OnColumnWidthChanged(ColumnWidthChangedEventArgs e)
    {
        base.OnColumnWidthChanged(e);
        // Windows también avisa al recrear la lista (cambio de tema): solo cuenta si la está arrastrando el usuario.
        if (!fitting && MouseButtons == MouseButtons.Left && wanted != null && e.ColumnIndex < wanted.Length) wanted[e.ColumnIndex] = Columns[e.ColumnIndex].Width;
    }

    [DllImport("user32.dll")] private static extern bool ShowScrollBar(IntPtr window, int bar, bool show);
    [DllImport("user32.dll")] private static extern int GetWindowLong(IntPtr window, int index);
    public bool HasHorizontalBar { get { return IsHandleCreated && (GetWindowLong(Handle, -16) & 0x100000) != 0; } }

    // El ancho que pide cada columna, antes de repartir el lugar.
    public int[] Wanted { get { return wanted; } set { wanted = value; FitColumns(); } }

    public void FitColumns()
    {
        if (fitting || FillColumn < 0 || FillColumn >= Columns.Count) return;
        if (wanted == null || wanted.Length != Columns.Count)
        {
            wanted = new int[Columns.Count];
            for (int i = 0; i < wanted.Length; i++) wanted[i] = Columns[i].Width;
        }
        var widths = (int[])wanted.Clone();
        int used = 0;
        for (int i = 0; i < widths.Length; i++) if (i != FillColumn) used += widths[i];
        // Si el nombre queda apretado, cede primero la columna más ancha de las otras.
        int room = ClientSize.Width - 2, missing = Math.Min(wanted[FillColumn], Px(room < Px(560) ? 190 : 230)) - (room - used);
        for (int gone = 0; ; gone++)
        {
            int least = 0;
            for (int i = 0; i < widths.Length; i++) if (i != FillColumn) least += Math.Min(widths[i], Px(105));
            if (Spare == null || gone >= Spare.Length || room - least >= Px(210)) break;
            used -= widths[Spare[gone]]; missing -= widths[Spare[gone]]; widths[Spare[gone]] = 0;
        }
        while (missing > 0)
        {
            int widest = -1;
            for (int i = 0; i < widths.Length; i++)
                if (i != FillColumn && widths[i] > Px(105) && (widest < 0 || widths[i] > widths[widest])) widest = i;
            if (widest < 0) break;
            int cut = Math.Min(missing, Math.Min(Px(20), widths[widest] - Px(105)));
            if (cut <= 0) break;
            widths[widest] -= cut; used -= cut; missing -= cut;
        }
        // Si sobra mucho, la explicación se lleva una parte: así se lee en un renglón.
        int spare = room - used - wanted[FillColumn];
        if (spare > 0 && DetailColumn > 0 && DetailColumn != FillColumn && DetailColumn < widths.Length) { int share = spare * 3 / 5; widths[DetailColumn] += share; used += share; }
        widths[FillColumn] = Math.Max(Px(110), room - used);
        fitting = true;
        try { for (int i = 0; i < widths.Length; i++) if (Columns[i].Width != widths[i]) Columns[i].Width = widths[i]; }
        finally { fitting = false; }
        // Windows deja la barra horizontal puesta aunque las columnas ya entren.
        int sum = 0; foreach (int one in widths) sum += one;
        if (IsHandleCreated && sum <= ClientSize.Width) ShowScrollBar(Handle, 0, false);
    }

    // Al achicarse puede aparecer la barra vertical después de acomodar las columnas: se acomodan otra vez con el ancho final.
    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e); FitColumns();
        if (IsHandleCreated && !IsDisposed) BeginInvoke(new MethodInvoker(FitColumns));
    }

    protected override void OnColumnClick(ColumnClickEventArgs e)
    {
        bool descending = sorter.Column == e.Column && ListViewItemSorter != null ? !sorter.Descending : true;
        SortBy(e.Column, descending);
        base.OnColumnClick(e);
    }

    protected override void OnDrawColumnHeader(DrawListViewColumnHeaderEventArgs e)
    {
        using (var back = new SolidBrush(headerBack))
            e.Graphics.FillRectangle(back, e.Bounds);
        // Rellena también la zona a la derecha de la última columna.
        if (e.ColumnIndex == Columns.Count - 1)
            using (var back = new SolidBrush(headerBack))
                e.Graphics.FillRectangle(back, e.Bounds.Right, e.Bounds.Top, Math.Max(0, ClientSize.Width - e.Bounds.Right + 40), e.Bounds.Height);
        string text = Idioma.T(e.Header.Text);
        if (ListViewItemSorter != null && sorter.Column == e.ColumnIndex)
            text += sorter.Descending ? "  \u2193" : "  \u2191";
        var bounds = new Rectangle(e.Bounds.X + 8, e.Bounds.Y, e.Bounds.Width - 12, e.Bounds.Height);
        var flags = TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix |
            (e.Header.TextAlign == HorizontalAlignment.Right ? TextFormatFlags.Right : TextFormatFlags.Left);
        TextRenderer.DrawText(e.Graphics, text, Font, bounds, headerFore, flags);
        using (var pen = new Pen(lineColor))
            e.Graphics.DrawLine(pen, e.Bounds.Left, e.Bounds.Bottom - 1, e.Bounds.Right + ClientSize.Width, e.Bounds.Bottom - 1);
    }

    // Todo se dibuja acá: en tema oscuro Windows deja nombres negros, una selección gris y líneas entre columnas.
    protected override void OnDrawItem(DrawListViewItemEventArgs e) { if (View == View.Details) DrawRow(e); else e.DrawDefault = true; }

    private void DrawRow(DrawListViewItemEventArgs e)
    {
        for (int i = 0; i < Columns.Count; i++) DrawCell(e.Graphics, e.Item, e.ItemIndex, i);
        Rectangle row = GetItemRect(e.ItemIndex);
        Veil(e.Graphics, new Rectangle(row.X, row.Y, Math.Max(row.Width, ClientSize.Width), row.Height));
    }

    // Se dibuja por fila y otra vez por columna: entre una cosa y la otra Windows pinta encima su color de selección,
    // y al pasar el mouse a veces avisa solo de la fila.
    protected override void OnDrawSubItem(DrawListViewSubItemEventArgs e)
    {
        DrawCell(e.Graphics, e.Item, e.ItemIndex, e.ColumnIndex);
        // Las medidas de la primera columna que da Windows son las de toda la fila.
        Veil(e.Graphics, e.ColumnIndex == 0 ? new Rectangle(e.Bounds.X, e.Bounds.Y, Columns[0].Width, e.Bounds.Height) : e.Bounds);
    }

    private void DrawCell(Graphics g, ListViewItem item, int index, int column)
    {
        if (column >= item.SubItems.Count) return;
        Rectangle row = GetItemRect(index);
        int x = row.X;
        for (int i = 0; i < column; i++) x += Columns[i].Width;
        int width = Columns[column].Width;
        var area = new Rectangle(x, row.Y, column == Columns.Count - 1 ? Math.Max(width, ClientSize.Width - x) : width, row.Height);
        using (var back = new SolidBrush(RowColor(item, index))) g.FillRectangle(back, area);
        using (var pen = new Pen(LineColor)) g.DrawLine(pen, area.Left, area.Bottom - 1, area.Right, area.Bottom - 1);
        var cell = new Rectangle(x + Px(8), row.Y, width - Px(16), row.Height);
        if (column == 0)
        {
            if (item.Selected) using (var mark = new SolidBrush(AccentColor)) 
            {
                float tall = index == picked ? area.Height * pick.Now : area.Height;
                g.FillRectangle(mark, area.Left, area.Top + (area.Height - tall) / 2, Px(3), tall);
            }
            int lead = DrawLead(g, item, cell);
            cell.X += lead; cell.Width -= lead;
        }
        if (cell.Width < 8) return;
        Font font = column == 0 ? StrongFont ?? Font : column == DetailColumn ? SmallFont ?? Font : Font;
        string text = Idioma.T(item.SubItems[column].Text);
        var flags = TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding |
            (Columns[column].TextAlign == HorizontalAlignment.Right ? TextFormatFlags.Right : TextFormatFlags.Left);
        string under = column == 0 && SubtitleColumn >= 0 && SubtitleColumn < item.SubItems.Count ? item.SubItems[SubtitleColumn].Text : "";
        if (under.Length > 0 && TextRenderer.MeasureText(g, text, font, new Size(10000, font.Height), TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding | TextFormatFlags.SingleLine).Width <= cell.Width)
        {
            Font small = SmallFont ?? Font;
            int top = row.Y + (row.Height - font.Height - small.Height) / 2;
            TextRenderer.DrawText(g, text, font, new Rectangle(cell.X, top, cell.Width, font.Height), item.ForeColor, flags | TextFormatFlags.SingleLine);
            TextRenderer.DrawText(g, under, small, new Rectangle(cell.X, top + font.Height, cell.Width, small.Height), MutedColor, flags | TextFormatFlags.SingleLine);
            return;
        }
        if ((column == 0 && row.Height > font.Height * 2) || column == DetailColumn)
        {
            // Hasta dos renglones, centrados en la fila.
            flags |= TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl;
            // El alto de dos renglones lo dice Windows: con algunas letras es un poco más que el doble.
            int height = Math.Min(TextRenderer.MeasureText(g, "A\nA", font, Size.Empty, flags).Height, TextRenderer.MeasureText(g, text, font, new Size(cell.Width, 0), flags).Height);
            // Si el segundo renglón no entra entero, Windows no lo dibuja y el primero queda corrido: mejor uno solo, centrado.
            if (height > row.Height) { height = font.Height; flags = (flags & ~(TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl)) | TextFormatFlags.SingleLine; }
            cell.Y += (row.Height - height) / 2; cell.Height = height;
        }
        else flags |= TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine;
        TextRenderer.DrawText(g, text, font, cell, column == 0 || item.UseItemStyleForSubItems ? item.ForeColor : item.SubItems[column].ForeColor, flags);
    }

    private void DrawEmpty(Graphics g, Rectangle bounds)
    {
        var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix;
        Font title = StrongFont ?? Font, small = SmallFont ?? Font;
        string hint = Idioma.T(emptyHint), text = Idioma.T(emptyText);
        int width = Math.Min(bounds.Width, Px(460)), left = bounds.X + (bounds.Width - width) / 2;
        bool glyph = !string.IsNullOrEmpty(EmptyGlyph) && GlyphFont != null;
        int icon = glyph ? GlyphFont.Height + Px(10) : 0, head = TextRenderer.MeasureText(g, text, title, new Size(width, 0), flags).Height;
        int foot = hint.Length > 0 ? TextRenderer.MeasureText(g, hint, small, new Size(width, 0), flags).Height + Px(6) : 0;
        // Si no entra todo, lo primero que se va es el dibujo.
        if (icon + head + foot > bounds.Height) { icon = 0; glyph = false; }
        int top = bounds.Y + Math.Max(0, (bounds.Height - icon - head - foot) / 2 - Px(20));
        if (glyph) TextRenderer.DrawText(g, EmptyGlyph, GlyphFont, new Rectangle(bounds.X, top, bounds.Width, icon), AccentColor, TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.NoPrefix);
        TextRenderer.DrawText(g, text, title, new Rectangle(left, top + icon, width, head), ForeColor, flags);
        if (foot > 0) TextRenderer.DrawText(g, hint, small, new Rectangle(left, top + icon + head + Px(6), width, foot), mutedColor, flags);
    }

    // Lo que va antes del nombre: acá la casilla; las listas con íconos agregan el suyo. Devuelve cuánto lugar ocupa.
    protected virtual int DrawLead(Graphics g, ListViewItem item, Rectangle cell)
    {
        if (!CheckBoxes || hideChecks) return 0;
        int side = Px(18);
        DrawCheck(g, new Rectangle(cell.X + Px(2), cell.Y + (cell.Height - side) / 2, side, side), item.Checked, item.Index == ticked ? tick.Now : 1f);
        return side + Px(12);
    }

    // grow: de 0 a 1, mientras la tilde crece.
    protected void DrawCheck(Graphics g, Rectangle box, bool on, float grow = 1f)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var path = Shapes.Rounded(new RectangleF(box.X + 0.5f, box.Y + 0.5f, box.Width - 1, box.Height - 1), Px(4)))
        using (var fill = new SolidBrush(on ? Motion.Mix(BackColor, AccentColor, grow) : BackColor))
        using (var pen = new Pen(on ? AccentColor : mutedColor))
        {
            g.FillPath(fill, path);
            g.DrawPath(pen, path);
        }
        if (!on || grow < 0.05f) return;
        GraphicsState flat = g.Save();
        float cx = box.X + box.Width / 2f, cy = box.Y + box.Height / 2f;
        g.TranslateTransform(cx, cy); g.ScaleTransform(grow, grow); g.TranslateTransform(-cx, -cy);
        using (var pen = new Pen(BackColor.GetBrightness() < 0.5f ? Color.FromArgb(0x0B, 0x23, 0x1C) : Color.White, Math.Max(1.6f, Zoom * 1.8f)))
            g.DrawLines(pen, new[] { new PointF(box.X + box.Width * 0.24f, box.Y + box.Height * 0.52f),
                new PointF(box.X + box.Width * 0.43f, box.Y + box.Height * 0.70f), new PointF(box.X + box.Width * 0.77f, box.Y + box.Height * 0.31f) });
        g.Restore(flat);
    }

    // ---- Títulos de los grupos. Windows no los adapta al tema oscuro.

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct NotifyHeader { public IntPtr Window, Id; public int Code; }

    [StructLayout(LayoutKind.Sequential)]
    private struct ListCustomDraw
    {
        public NotifyHeader Header; public int Stage; public IntPtr Dc; public NativeRect Area; public IntPtr Item;
        public int State; public IntPtr Param; public int TextColor, BackColor, SubItem, ItemType;
    }

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr window, int message, IntPtr wParam, ref NativeRect area);

    private static readonly System.Reflection.PropertyInfo GroupId =
        typeof(ListViewGroup).GetProperty("ID", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic);

    private bool DrawGroupTitle(ref Message m)
    {
        if (m.Msg != 0x204E || GroupId == null || Marshal.ReadInt32(m.LParam, IntPtr.Size * 2) != -12) return false;
        var info = (ListCustomDraw)Marshal.PtrToStructure(m.LParam, typeof(ListCustomDraw));
        // 1 = por dibujar; tipo 1 = grupo.
        if (info.Stage != 1 || info.ItemType != 1) return false;
        ListViewGroup group = null;
        foreach (ListViewGroup candidate in Groups) if ((int)GroupId.GetValue(candidate, null) == info.Item.ToInt64()) group = candidate;
        var area = new NativeRect { Top = 1 };
        if (group == null || SendMessage(Handle, 0x1062, info.Item, ref area) == IntPtr.Zero) return false;
        using (Graphics g = Graphics.FromHdc(info.Dc))
        {
            var bounds = Rectangle.FromLTRB(0, area.Top, ClientSize.Width, area.Bottom);
            using (var back = new SolidBrush(BackColor)) g.FillRectangle(back, bounds);
            string text = Idioma.T(group.Header) + "  (" + group.Items.Count + ")";
            var flags = TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.NoPadding;
            bounds.X += Px(10);
            TextRenderer.DrawText(g, text, SmallFont ?? Font, bounds, group.Name == "Rec" ? AccentColor : MutedColor, flags);
            int from = bounds.X + TextRenderer.MeasureText(g, text, SmallFont ?? Font, Size.Empty, flags).Width + Px(10), middle = bounds.Y + bounds.Height / 2;
            using (var pen = new Pen(LineColor)) if (from < ClientSize.Width - Px(10)) g.DrawLine(pen, from, middle, ClientSize.Width - Px(10), middle);
        }
        // 4 = ya está dibujado.
        m.Result = (IntPtr)4;
        return true;
    }

    // ---- Mouse

    protected virtual ListViewItem ItemUnder(Point point) { return View == View.Details ? GetItemAt(Px(20), point.Y) : null; }

    private void SetHover(int index)
    {
        if (index == hover) return;
        int old = hover; hover = index;
        cooling = old; cool.Play(old >= 0 ? warm.Now : 0f, 0f, 240); warm.Play(0f, 1f, 130);
        if (old >= 0 && old < Items.Count) Invalidate(Items[old].Bounds);
        if (hover >= 0 && hover < Items.Count) Invalidate(Items[hover].Bounds);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        ListViewItem over = ItemUnder(e.Location);
        SetHover(over == null ? -1 : over.Index);
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); SetHover(-1); }

    protected static Point PointOf(Message m)
    {
        long value = m.LParam.ToInt64();
        return new Point((short)(value & 0xFFFF), (short)((value >> 16) & 0xFFFF));
    }

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern IntPtr AskHeader(IntPtr window, int message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")]
    private static extern bool GetClientRect(IntPtr window, out NativeRect area);

    // Donde no hay filas (al final y entre un grupo y otro) Windows sigue dibujando las líneas de las columnas.
    private void ClearBelow(Graphics g)
    {
        if (View != View.Details || Items.Count > 400) return;
        int bottom = 0;
        using (var back = new SolidBrush(BackColor))
        {
            if (Items.Count == 0)
            {
                NativeRect header;
                IntPtr window = AskHeader(Handle, 0x101F, IntPtr.Zero, IntPtr.Zero);
                if (HeaderStyle != ColumnHeaderStyle.None && window != IntPtr.Zero && GetClientRect(window, out header)) bottom = header.Bottom;
            }
            else
            {
                var tops = new HashSet<int>(); var ends = new List<int>();
                for (int i = 0; i < Items.Count; i++) { Rectangle row = GetItemRect(i); tops.Add(row.Top); ends.Add(row.Bottom); bottom = Math.Max(bottom, row.Bottom); }
                foreach (int end in ends) if (end > 0 && end < bottom && !tops.Contains(end)) g.FillRectangle(back, 0, end, ClientSize.Width, Px(4));
            }
            if (bottom < ClientSize.Height) g.FillRectangle(back, 0, bottom, ClientSize.Width, ClientSize.Height - bottom);
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (DrawGroupTitle(ref m)) return;
        // Windows está por mostrar la ayuda de una fila.
        if (Idioma.English && m.Msg == 0x204E && Marshal.ReadInt32(m.LParam, IntPtr.Size * 2) == -158) { int row = Marshal.ReadInt32(m.LParam, IntPtr.Size == 8 ? 44 : 24); if (row >= 0 && row < Items.Count) Items[row].ToolTipText = Idioma.T(Items[row].ToolTipText); }
        // La casilla la dibujo yo, así que el clic sobre ella también lo atiendo yo.
        if ((m.Msg == 0x0201 || m.Msg == 0x0203) && CheckBoxes && !hideChecks && View == View.Details)
        {
            Point point = PointOf(m);
            ListViewItem item = point.X < Px(34) ? GetItemAt(Px(20), point.Y) : null;
            if (item != null)
            {
                Focus();
                SelectedItems.Clear();
                item.Selected = true; item.Focused = true;
                item.Checked = !item.Checked;
                m.Result = IntPtr.Zero;
                return;
            }
        }
        base.WndProc(ref m);
        // Si se dibuja a mitad de un vaciado, Windows ya no tiene las filas y .NET todavía sí: se saltea, porque enseguida se dibuja de nuevo.
        try
        {
            if (m.Msg == 0x000F) using (Graphics g = CreateGraphics()) ClearBelow(g);
            if (m.Msg == 0x0317) using (Graphics g = Graphics.FromHdc(m.WParam)) ClearBelow(g);
        }
        catch (ArgumentException) { }
        if ((m.Msg == 0x000F || m.Msg == 0x0317) && Items.Count == 0 && emptyText.Length > 0)
        {
            using (Graphics g = m.Msg == 0x0317 ? Graphics.FromHdc(m.WParam) : CreateGraphics())
            {
                var bounds = new Rectangle(24, 48, Math.Max(0, ClientSize.Width - 48), Math.Max(0, ClientSize.Height - 72));
                if (string.IsNullOrEmpty(EmptyGlyph) && emptyHint.Length == 0)
                    TextRenderer.DrawText(g, Idioma.T(emptyText), Font, bounds, mutedColor, TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.WordBreak);
                else DrawEmpty(g, bounds);
            }
        }
    }
}

// ---------------------------------------------------------------- Íconos de las aplicaciones

public static class AppIcons
{
    [StructLayout(LayoutKind.Sequential)]
    private struct NativeSize { public int Width; public int Height; }

    [StructLayout(LayoutKind.Sequential)]
    private struct BitmapInfo
    {
        public int Size, Width, Height; public short Planes, BitCount;
        public int Compression, SizeImage, XPels, YPels, ClrUsed, ClrImportant, Colors;
    }

    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItemImageFactory
    {
        [PreserveSig]
        int GetImage(NativeSize size, int flags, out IntPtr bitmap);
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    private static extern void SHCreateItemFromParsingName(string path, IntPtr context, [MarshalAs(UnmanagedType.LPStruct)] Guid id,
        [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory item);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int PrivateExtractIconsW(string file, int index, int width, int height, IntPtr[] icons, IntPtr ids, int count, int flags);
    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr icon);
    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(IntPtr handle);
    [DllImport("gdi32.dll")]
    private static extern int GetDIBits(IntPtr dc, IntPtr bitmap, int start, int lines, byte[] bits, ref BitmapInfo info, int usage);

    // sources: rutas posibles separadas por saltos de línea, de la mejor a la peor. Cada una es «archivo|índice» o «shell:AppsFolder\…».
    // Devuelve null si ninguna tiene ícono. No ejecuta nada: solo lee el dibujo.
    public static Bitmap Load(string sources, int size)
    {
        foreach (string source in (sources ?? "").Split('\n'))
        {
            if (source.Length == 0) continue;
            try
            {
                Bitmap found = source.StartsWith("texto:", StringComparison.Ordinal) ? FromText(source.Substring(6), size)
                    : source.StartsWith("shell:", StringComparison.OrdinalIgnoreCase) ? FromShell(source, size) : FromFile(source, size);
                if (found != null) return found;
            }
            catch (Exception) { }
        }
        return null;
    }

    // «C++|#00599C»: un cuadro de ese color con el texto.
    private static Bitmap FromText(string source, int size)
    {
        int cut = source.LastIndexOf('|');
        var bitmap = new Bitmap(size, size, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bitmap)) DrawTile(g, new Rectangle(0, 0, size, size), source.Substring(0, cut), ColorTranslator.FromHtml(source.Substring(cut + 1)));
        return bitmap;
    }

    public static void DrawTile(Graphics g, Rectangle bounds, string text, Color color)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        float height = bounds.Height * (text.Length < 2 ? 0.5f : text.Length == 2 ? 0.42f : text.Length == 3 ? 0.36f : 0.28f);
        using (var path = Shapes.Rounded(bounds, bounds.Width * 0.2f))
        using (var fill = new SolidBrush(color))
        using (var font = new Font("Segoe UI", height, FontStyle.Bold, GraphicsUnit.Pixel))
        using (var center = new StringFormat(StringFormatFlags.NoWrap) { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
        {
            g.FillPath(fill, path);
            g.DrawString(text, font, Brushes.White, bounds, center);
        }
    }

    // Iniciales de las dos primeras palabras.
    public static string Initials(string name)
    {
        string text = ""; bool start = true;
        foreach (char c in name ?? "")
        {
            if (!char.IsLetterOrDigit(c)) { start = true; continue; }
            if (start && (text.Length == 0 || char.IsLetter(c))) text += char.ToUpper(c);
            if (text.Length == 2) break;
            start = false;
        }
        return text.Length == 0 ? "?" : text;
    }

    private static readonly string[] tones = { "#4F7A6F", "#5B6FA3", "#8A6A9E", "#A0705A", "#6B7F45", "#4A7F94", "#9A5F74" };

    // Siempre el mismo color para el mismo nombre.
    public static Color ToneOf(string name)
    {
        int sum = 0;
        foreach (char c in name ?? "") sum = (sum * 31 + c) % 100003;
        return ColorTranslator.FromHtml(tones[sum % tones.Length]);
    }

    private static Bitmap FromFile(string source, int size)
    {
        int index = 0, cut = source.LastIndexOf('|');
        string file = source;
        if (cut >= 0) { int.TryParse(source.Substring(cut + 1), out index); file = source.Substring(0, cut); }
        // Las rutas de red pueden trabar la lista varios segundos.
        if (file.StartsWith(@"\\") || !File.Exists(file)) return null;
        var icons = new IntPtr[1];
        int count = PrivateExtractIconsW(file, index, size, size, icons, IntPtr.Zero, 1, 0);
        if (count <= 0 || icons[0] == IntPtr.Zero) return null;
        try { using (Icon icon = Icon.FromHandle(icons[0])) return icon.ToBitmap(); }
        finally { DestroyIcon(icons[0]); }
    }

    private static Bitmap FromShell(string path, int size)
    {
        IShellItemImageFactory item = null;
        IntPtr handle = IntPtr.Zero;
        try
        {
            SHCreateItemFromParsingName(path, IntPtr.Zero, typeof(IShellItemImageFactory).GUID, out item);
            // 4 = ícono, no miniatura.
            if (item.GetImage(new NativeSize { Width = size, Height = size }, 4, out handle) != 0) return null;
            int width, height;
            using (var plain = Image.FromHbitmap(handle)) { width = plain.Width; height = plain.Height; }
            // FromHbitmap pierde la transparencia: se copian los puntos tal cual, de arriba hacia abajo.
            var info = new BitmapInfo { Size = 40, Width = width, Height = -height, Planes = 1, BitCount = 32 };
            var bits = new byte[width * height * 4];
            using (var screen = Graphics.FromHwnd(IntPtr.Zero))
            {
                IntPtr dc = screen.GetHdc();
                try { if (GetDIBits(dc, handle, 0, height, bits, ref info, 0) == 0) return null; }
                finally { screen.ReleaseHdc(dc); }
            }
            bool visible = false;
            for (int i = 3; i < bits.Length && !visible; i += 4) visible = bits[i] != 0;
            if (!visible) for (int i = 3; i < bits.Length; i += 4) bits[i] = 255;
            using (var raw = new Bitmap(width, height, PixelFormat.Format32bppPArgb))
            {
                BitmapData data = raw.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.WriteOnly, raw.PixelFormat);
                for (int y = 0; y < height; y++) Marshal.Copy(bits, y * width * 4, IntPtr.Add(data.Scan0, y * data.Stride), width * 4);
                raw.UnlockBits(data);
                return new Bitmap(raw);
            }
        }
        finally
        {
            if (handle != IntPtr.Zero) DeleteObject(handle);
            if (item != null) Marshal.ReleaseComObject(item);
        }
    }
}

// Lista de aplicaciones con tres vistas: lista, cuadrícula e íconos grandes.
// Columnas: nombre, uso, último uso, tamaño y opinión. El Name de cada fila identifica su ícono.
public class AppList : ModernList
{
    private readonly Dictionary<string, Bitmap> icons = new Dictionary<string, Bitmap>();
    private readonly Dictionary<string, float> brightness = new Dictionary<string, float>();
    private readonly HashSet<string> pending = new HashSet<string>();
    // Lo que ya leyó el otro hilo y falta pasar a la lista.
    private readonly Dictionary<string, KeyValuePair<string, Bitmap>> ready = new Dictionary<string, KeyValuePair<string, Bitmap>>();
    private string layout = "Lista";
    private readonly HashSet<string> marked = new HashSet<string>();

    // Casillas propias: las de Windows no existen en la vista de tarjetas.
    public bool AllowMarks { get; set; }
    public event EventHandler MarkedChanged;
    public int IconCount { get { return icons.Count; } }

    // Lado del dibujo en la vista de lista. Las filas sin Name no llevan ícono.
    public int IconSide { get; set; }
    // Al ordenar por otra columna, que los grupos sigan.
    public bool KeepGroups { get; set; }

    public AppList() { DetailColumn = 4; IconSide = 38; }

    public string LayoutName
    {
        get { return layout; }
        set
        {
            layout = value == "Cuadricula" || value == "Iconos" ? value : "Lista";
            hover = -1;
            if (layout == "Lista") { View = View.Details; FitColumns(); }
            else
            {
                TileSize = layout == "Iconos" ? new Size(Px(156), Px(168)) : new Size(Px(276), Px(84));
                View = View.Tile;
            }
            Invalidate();
            if (SelectedItems.Count > 0) SelectedItems[0].EnsureVisible();
        }
    }

    // De dónde salió cada ícono y cuándo se buscó: si el programa cambió, o no se encontró nada, se vuelve a leer.
    private readonly Dictionary<string, string> origins = new Dictionary<string, string>();
    private readonly Dictionary<string, DateTime> missed = new Dictionary<string, DateTime>();
    public static int RetrySeconds = 20;

    private bool NeedsIcon(string key, string source)
    {
        Bitmap icon; string origin; DateTime when;
        if (!icons.TryGetValue(key, out icon)) return true;
        if (!origins.TryGetValue(key, out origin) || origin != source) return true;
        return icon == null && source.Length > 0 && (!missed.TryGetValue(key, out when) || (DateTime.UtcNow - when).TotalSeconds >= RetrySeconds);
    }

    // Los íconos se leen en otros hilos: la lista aparece enseguida y se van completando.
    // Uno por disco: si uno está dormido o es lento, los programas de los demás no lo esperan.
    public void LoadIcons(string[] keys, string[] sources, bool wait)
    {
        TakeReady();
        var disks = new Dictionary<string, List<KeyValuePair<string, string>>>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < keys.Length; i++)
        {
            string source = sources[i] ?? "";
            if (!NeedsIcon(keys[i], source) || !pending.Add(keys[i])) continue;
            string disk = source.Length > 1 && source[1] == ':' ? source.Substring(0, 1) : "";
            List<KeyValuePair<string, string>> work;
            if (!disks.TryGetValue(disk, out work)) disks[disk] = work = new List<KeyValuePair<string, string>>();
            work.Add(new KeyValuePair<string, string>(keys[i], source));
        }
        if (disks.Count == 0) return;
        int size = Px(72);
        if (!IsHandleCreated) CreateHandle();
        var threads = new List<Thread>();
        foreach (var list in disks.Values)
        {
            var work = list;
            var thread = new Thread(() =>
            {
                for (int i = 0; i < work.Count; i++)
                {
                    Bitmap icon = AppIcons.Load(work[i].Value, size);
                    lock (ready) ready[work[i].Key] = new KeyValuePair<string, Bitmap>(work[i].Value, icon);
                    if (wait || (i % 6 != 5 && i < work.Count - 1)) continue;
                    // Si la ventana no puede recibir el aviso no se pierde nada: quedan en «ready» y se toman después.
                    try { BeginInvoke((Action)TakeReady); } catch (InvalidOperationException) { }
                }
            });
            thread.IsBackground = true;
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            threads.Add(thread);
        }
        if (wait) { foreach (var thread in threads) thread.Join(); TakeReady(); }
    }

    private void TakeReady()
    {
        lock (ready)
        {
            if (ready.Count == 0) return;
            foreach (var entry in ready)
            {
                Bitmap old, fresh = entry.Value.Value;
                pending.Remove(entry.Key);
                origins[entry.Key] = entry.Value.Key;
                if (fresh == null) missed[entry.Key] = DateTime.UtcNow; else missed.Remove(entry.Key);
                icons.TryGetValue(entry.Key, out old);
                // Si ahora no se pudo leer, sigue el dibujo que ya había.
                if (fresh == null && old != null) continue;
                icons[entry.Key] = fresh; brightness.Remove(entry.Key);
                if (old != null) old.Dispose();
            }
            ready.Clear();
        }
        Invalidate();
    }

    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) TakeReady(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TakeReady(); }

    private float Brightness(string key, Bitmap icon)
    {
        float value;
        if (brightness.TryGetValue(key, out value)) return value;
        double sum = 0, weight = 0;
        int step = Math.Max(1, icon.Width / 24);
        for (int y = 0; y < icon.Height; y += step)
            for (int x = 0; x < icon.Width; x += step)
            {
                Color c = icon.GetPixel(x, y);
                sum += (0.3 * c.R + 0.59 * c.G + 0.11 * c.B) / 255 * c.A; weight += c.A;
            }
        value = weight == 0 ? 0.5f : (float)(sum / weight);
        brightness[key] = value;
        return value;
    }

    // Sin ícono propio se dibuja un cuadro con las iniciales.
    private void DrawIcon(Graphics g, ListViewItem item, Rectangle bounds)
    {
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        Bitmap icon;
        if (!icons.TryGetValue(item.Name, out icon))
        {
            // Todavía se está leyendo: se guarda el lugar.
            using (var path = Shapes.Rounded(bounds, bounds.Width * 0.2f))
            using (var fill = new SolidBrush(LineColor)) g.FillPath(fill, path);
            return;
        }
        if (icon != null)
        {
            // Un ícono todo blanco sobre fondo claro (o todo negro sobre oscuro) no se vería: va sobre una placa.
            float light = Brightness(item.Name, icon);
            bool dark = BackColor.GetBrightness() < 0.5f;
            if (dark ? light < 0.12f : light > 0.9f)
            {
                using (var path = Shapes.Rounded(bounds, bounds.Width * 0.2f))
                using (var fill = new SolidBrush(dark ? Color.FromArgb(0xE8, 0xEE, 0xEC) : Color.FromArgb(0x2E, 0x37, 0x35))) g.FillPath(fill, path);
                int inset = bounds.Width / 7;
                bounds = Rectangle.Inflate(bounds, -inset, -inset);
            }
            g.DrawImage(icon, bounds);
            return;
        }
        AppIcons.DrawTile(g, bounds, AppIcons.Initials(item.Text), AppIcons.ToneOf(item.Text));
    }

    protected override void OnDrawItem(DrawListViewItemEventArgs e)
    {
        if (View != View.Tile) { base.OnDrawItem(e); return; }
        Graphics g = e.Graphics;
        ListViewItem item = e.Item;
        Rectangle area = e.Bounds;
        using (var back = new SolidBrush(BackColor)) g.FillRectangle(back, area);
        area = Rectangle.Inflate(area, -Px(3), -Px(3));
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var path = Shapes.Rounded(new RectangleF(area.X + 0.5f, area.Y + 0.5f, area.Width - 1, area.Height - 1), Px(8)))
        using (var fill = new SolidBrush(RowColor(item, e.ItemIndex)))
        using (var pen = new Pen(item.Selected ? AccentColor : LineColor))
        {
            g.FillPath(fill, path);
            g.DrawPath(pen, path);
        }
        string use = Idioma.T(item.SubItems[1].Text), last = item.SubItems[2].Text, size = item.SubItems[3].Text;
        Color useColor = item.SubItems[1].ForeColor;
        var flags = TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
        Font strong = StrongFont ?? Font, small = SmallFont ?? Font;
        bool isMarked = marked.Contains(item.Name);
        // La casilla aparece al pasar el mouse o cuando ya hay alguna marcada.
        bool showMark = AllowMarks && (isMarked || marked.Count > 0 || item.Selected || e.ItemIndex == hover);
        if (layout == "Iconos")
        {
            int icon = Px(72), inside = area.Width - Px(16);
            DrawIcon(g, item, new Rectangle(area.X + (area.Width - icon) / 2, area.Y + Px(12), icon, icon));
            var name = new Rectangle(area.X + Px(8), area.Y + Px(90), inside, strong.Height * 2);
            TextRenderer.DrawText(g, item.Text, strong, name, ForeColor, flags | TextFormatFlags.HorizontalCenter | TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl);
            var foot = new Rectangle(area.X + Px(8), area.Bottom - small.Height - Px(7), inside, small.Height);
            TextRenderer.DrawText(g, use == "\u2014" ? size : use, small, foot, useColor, flags | TextFormatFlags.HorizontalCenter);
            if (showMark) DrawCheck(g, MarkBox(item), isMarked);
            g.SmoothingMode = SmoothingMode.Default;
            Veil(g, e.Bounds);
            return;
        }
        int side = Px(48);
        DrawIcon(g, item, new Rectangle(area.X + Px(12), area.Y + (area.Height - side) / 2, side, side));
        int left = area.X + Px(72), width = area.Right - left - Px(10), top = area.Y + (area.Height - strong.Height - small.Height * 2 - Px(4)) / 2;
        TextRenderer.DrawText(g, item.Text, strong, new Rectangle(left, top, width, strong.Height), ForeColor, flags);
        top += strong.Height + Px(2);
        TextRenderer.DrawText(g, use == "\u2014" ? Idioma.T("Componente") : Idioma.T("Uso: ") + use.ToLower(), small, new Rectangle(left, top, width, small.Height), useColor, flags);
        top += small.Height + Px(2);
        string detail = last == "\u2014" ? size : size == "\u2014" ? last : last + " \u00B7 " + size;
        TextRenderer.DrawText(g, detail, small, new Rectangle(left, top, width, small.Height), MutedColor, flags);
        if (showMark) DrawCheck(g, MarkBox(item), isMarked);
        g.SmoothingMode = SmoothingMode.Default;
        Veil(g, e.Bounds);
    }

    protected override ListViewItem ItemUnder(Point point) { return View == View.Tile ? TileAt(point) : base.ItemUnder(point); }

    private ListViewItem TileAt(Point point)
    {
        if (View != View.Tile) return null;
        foreach (ListViewItem item in Items) if (item.Bounds.Contains(point)) return item;
        return null;
    }

    private Rectangle MarkBox(ListViewItem item)
    {
        Rectangle area = item.Bounds;
        int side = Px(18);
        if (View == View.Details) return new Rectangle(area.X + Px(10), area.Y + (area.Height - side) / 2, side, side);
        return new Rectangle(area.Right - side - Px(11), area.Y + Px(11), side, side);
    }

    protected override int DrawLead(Graphics g, ListViewItem item, Rectangle cell)
    {
        int used = base.DrawLead(g, item, cell), side = Px(IconSide);
        if (item.Name.Length == 0) return used;
        if (AllowMarks)
        {
            int box = Px(18);
            DrawCheck(g, new Rectangle(cell.X + Px(2), cell.Y + (cell.Height - box) / 2, box, box), marked.Contains(item.Name));
            used = box + Px(12);
        }
        DrawIcon(g, item, new Rectangle(cell.X + used + Px(2), cell.Y + (cell.Height - side) / 2, side, side));
        return used + side + Px(IconSide < 38 ? 10 : 14);
    }

    public string[] Marked { get { var all = new string[marked.Count]; marked.CopyTo(all); return all; } }

    public void SetMarked(string name, bool on)
    {
        if (!(on ? marked.Add(name) : marked.Remove(name))) return;
        Invalidate();
        if (MarkedChanged != null) MarkedChanged(this, EventArgs.Empty);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyCode != Keys.Space || !AllowMarks || SelectedItems.Count == 0) return;
        SetMarked(SelectedItems[0].Name, !marked.Contains(SelectedItems[0].Name));
        e.Handled = true;
    }

    protected override void OnColumnClick(ColumnClickEventArgs e)
    {
        // Los grupos son por uso: con otro orden se muestra una sola lista.
        if (Groups.Count > 0 && !KeepGroups) ShowGroups = e.Column == 1;
        base.OnColumnClick(e);
    }

    protected override void WndProc(ref Message m)
    {
        // Windows solo toma el clic sobre su propio ícono y texto: acá vale toda la tarjeta.
        if (m.Msg == 0x0201 || m.Msg == 0x0203 || m.Msg == 0x0204)
        {
            Point point = PointOf(m);
            ListViewItem item = ItemUnder(point);
            if (item != null)
            {
                Rectangle box = MarkBox(item);
                box.Inflate(Px(7), Px(7));
                bool mark = AllowMarks && m.Msg != 0x0204 && box.Contains(point);
                if (mark || View == View.Tile)
                {
                    Focus();
                    item.Selected = true; item.Focused = true;
                    if (mark) SetMarked(item.Name, !marked.Contains(item.Name));
                    if (m.Msg != 0x0204) { m.Result = IntPtr.Zero; return; }
                    Rectangle spot = GetItemRect(item.Index, ItemBoundsPortion.Icon);
                    int x = spot.Left + spot.Width / 2, y = spot.Top + spot.Height / 2;
                    if (spot.Width > 0) m.LParam = (IntPtr)((y << 16) | (x & 0xFFFF));
                }
            }
        }
        base.WndProc(ref m);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) foreach (Bitmap icon in icons.Values) if (icon != null) icon.Dispose();
        base.Dispose(disposing);
    }
}

// ---------------------------------------------------------------- Atajo global y modo no molestar

// Atajo de teclado que funciona aunque la ventana esté oculta.
public sealed class GlobalHotKey : NativeWindow, IDisposable
{
    private const int WM_HOTKEY = 0x0312;
    private const int Id = 0x4C49;
    private bool registered;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);

    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr window, int id);

    public event EventHandler Pressed;

    // modifiers: 1 Alt, 2 Ctrl, 4 Shift, 8 Windows. Devuelve falso si otro programa ya usa la combinación.
    public bool Register(uint modifiers, Keys key)
    {
        if (Handle == IntPtr.Zero) CreateHandle(new CreateParams());
        if (registered) { UnregisterHotKey(Handle, Id); registered = false; }
        registered = RegisterHotKey(Handle, Id, modifiers | 0x4000, (uint)key);
        return registered;
    }

    public void Unregister()
    {
        if (registered) UnregisterHotKey(Handle, Id);
        registered = false;
    }

    protected override void WndProc(ref Message message)
    {
        if (message.Msg == WM_HOTKEY && (int)message.WParam == Id && Pressed != null) Pressed(this, EventArgs.Empty);
        base.WndProc(ref message);
    }

    public void Dispose()
    {
        Unregister();
        if (Handle != IntPtr.Zero) DestroyHandle();
    }
}

// Mira cuál es la última versión publicada sin usar la API de GitHub, que acepta 60 consultas por hora:
// la página «latest» contesta con la dirección de esa versión.
public static class ReleaseProbe
{
    public static System.Threading.Tasks.Task<string> Latest(string url)
    {
        return System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            System.Net.ServicePointManager.SecurityProtocol |= (System.Net.SecurityProtocolType)3072; // TLS 1.2
            var request = (System.Net.HttpWebRequest)System.Net.WebRequest.Create(url);
            request.Method = "HEAD"; request.AllowAutoRedirect = false; request.UserAgent = "CleanIAApp"; request.Timeout = 15000;
            try { using (var response = request.GetResponse()) return response.Headers["Location"] ?? ""; }
            catch (System.Net.WebException) { return ""; }
        });
    }
}

// Efectos visuales de Windows. Se cambian por su función propia: así valen al instante, sin cerrar la sesión.
public static class WindowsEffects
{
    [StructLayout(LayoutKind.Sequential)]
    private struct AnimationInfo { public uint Size; public int MinAnimate; }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SystemParametersInfo(uint action, uint param, ref int value, uint update);
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SystemParametersInfo(uint action, uint param, IntPtr value, uint update);
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SystemParametersInfo(uint action, uint param, ref AnimationInfo value, uint update);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr SendMessageTimeout(IntPtr window, int message, IntPtr wParam, string lParam, int flags, int wait, out IntPtr result);

    // «controles,ventanas»: 1 con animaciones, 0 sin.
    public static string GetAnimations()
    {
        int client = 0;
        var windows = new AnimationInfo { Size = (uint)Marshal.SizeOf(typeof(AnimationInfo)) };
        if (!SystemParametersInfo(0x1042, 0, ref client, 0) || !SystemParametersInfo(0x48, windows.Size, ref windows, 0)) throw new System.ComponentModel.Win32Exception();
        return (client != 0 ? "1" : "0") + "," + (windows.MinAnimate != 0 ? "1" : "0");
    }

    public static void SetAnimations(bool client, bool windows)
    {
        var info = new AnimationInfo { Size = (uint)Marshal.SizeOf(typeof(AnimationInfo)), MinAnimate = windows ? 1 : 0 };
        // 3: lo guarda en el perfil y avisa a los programas abiertos.
        if (!SystemParametersInfo(0x1043, 0, (IntPtr)(client ? 1 : 0), 3) || !SystemParametersInfo(0x49, info.Size, ref info, 3)) throw new System.ComponentModel.Win32Exception();
    }

    // Avisa que cambiaron los ajustes, sin esperar a los programas colgados.
    public static void Announce()
    {
        IntPtr ignored;
        SendMessageTimeout((IntPtr)0xFFFF, 0x1A, IntPtr.Zero, "ImmersiveColorSet", 2, 200, out ignored);
    }
}

public static class Presence
{
    [DllImport("shell32.dll")]
    private static extern int SHQueryUserNotificationState(out int state);

    // Verdadero con un juego o un video en pantalla completa o una presentación.
    public static bool IsBusy()
    {
        int state;
        if (SHQueryUserNotificationState(out state) != 0) return false;
        // 2 ocupado (pantalla completa), 3 Direct3D a pantalla completa, 4 presentación.
        return state == 2 || state == 3 || state == 4;
    }

    // El juego maneja la pantalla él solo: cambiarle la frecuencia lo sacaría de adelante.
    public static bool OwnsScreen() { int state; return SHQueryUserNotificationState(out state) == 0 && state == 3; }

    [StructLayout(LayoutKind.Sequential)]
    private struct LastInputInfo { public uint Size; public uint Time; }

    [DllImport("user32.dll")]
    private static extern bool GetLastInputInfo(ref LastInputInfo info);

    // Segundos desde que tocaste el teclado o el mouse por última vez.
    public static int IdleSeconds()
    {
        var info = new LastInputInfo();
        info.Size = (uint)Marshal.SizeOf(info);
        if (!GetLastInputInfo(ref info)) return 0;
        return (int)(unchecked((uint)Environment.TickCount - info.Time) / 1000);
    }
}

// Para el modo juego: qué hay en primer plano, y pasar los demás programas a segundo plano. Usa solo funciones públicas de Windows.
public static class GameBooster
{
    public sealed class Front { public int Id; public string Path; public bool FullScreen; }

    [StructLayout(LayoutKind.Sequential)] private struct Box { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] private struct Throttling { public uint Version, ControlMask, StateMask; }
    [StructLayout(LayoutKind.Sequential)] private struct MemoryStatus { public uint Length, Load; public ulong TotalPhys, AvailPhys, TotalPage, AvailPage, TotalVirtual, AvailVirtual, AvailExtended; }
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr window, out Box box);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int id);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern IntPtr OpenProcess(uint access, bool inherit, int id);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern bool QueryFullProcessImageName(IntPtr process, uint flags, System.Text.StringBuilder name, ref int size);
    [DllImport("kernel32.dll")] private static extern uint GetPriorityClass(IntPtr process);
    [DllImport("kernel32.dll")] private static extern bool SetPriorityClass(IntPtr process, uint priority);
    [DllImport("kernel32.dll")] private static extern bool GetProcessTimes(IntPtr process, out long created, out long exited, out long kernel, out long user);
    [DllImport("kernel32.dll")] private static extern bool SetProcessInformation(IntPtr process, int kind, ref uint data, int size);
    [DllImport("kernel32.dll")] private static extern bool SetProcessInformation(IntPtr process, int kind, ref Throttling data, int size);
    [DllImport("kernel32.dll")] private static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    [DllImport("kernel32.dll")] private static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);

    private const uint Query = 0x1000, SetInfo = 0x200, Normal = 0x20, AboveNormal = 0x8000, BelowNormal = 0x4000;
    private static long lastIdle, lastTotal;

    public static string PathOf(int id)
    {
        IntPtr handle = OpenProcess(Query, false, id);
        if (handle == IntPtr.Zero) return "";
        try { var text = new System.Text.StringBuilder(1024); int size = text.Capacity; return QueryFullProcessImageName(handle, 0, text, ref size) ? text.ToString() : ""; }
        finally { CloseHandle(handle); }
    }

    public static long BornAt(int id)
    {
        IntPtr handle = OpenProcess(Query, false, id);
        if (handle == IntPtr.Zero) return 0;
        try { long created, b, c, d; return GetProcessTimes(handle, out created, out b, out c, out d) ? created : 0; }
        finally { CloseHandle(handle); }
    }

    public static Front Foreground()
    {
        IntPtr window = GetForegroundWindow();
        var front = new Front { Path = "" };
        if (window == IntPtr.Zero) return front;
        GetWindowThreadProcessId(window, out front.Id);
        front.Path = PathOf(front.Id);
        Box box;
        if (GetWindowRect(window, out box))
        {
            // Una ventana maximizada se pasa del borde; una a pantalla completa coincide justo.
            Rectangle screen = Screen.FromHandle(window).Bounds;
            front.FullScreen = box.Left == screen.Left && box.Top == screen.Top && box.Right == screen.Right && box.Bottom == screen.Bottom;
        }
        return front;
    }

    [DllImport("kernel32.dll")] private static extern bool GetProcessInformation(IntPtr process, int kind, ref uint data, int size);
    [DllImport("kernel32.dll")] private static extern bool GetProcessInformation(IntPtr process, int kind, ref Throttling data, int size);

    private const uint Idle = 0x40, DidSaving = 0x100000, DidMemory = 0x200000, DidDisk = 0x400000, DidVideo = 0x800000, DidCores = 0x1000000; public const uint DidCede = 0x2000000;
    [DllImport("ntdll.dll")] private static extern int NtSetInformationProcess(IntPtr process, int kind, ref int data, int size);
    [DllImport("ntdll.dll", EntryPoint = "NtQueryInformationProcess")] private static extern int NtQueryNumber(IntPtr process, int kind, ref int data, int size, IntPtr used);
    [DllImport("gdi32.dll")] private static extern int D3DKMTSetProcessSchedulingPriorityClass(IntPtr process, int kind);
    [DllImport("gdi32.dll")] private static extern int D3DKMTGetProcessSchedulingPriorityClass(IntPtr process, out int kind);
    [DllImport("kernel32.dll")] private static extern bool GetSystemCpuSetInformation(byte[] data, int size, out int needed, IntPtr process, uint flags);
    [DllImport("kernel32.dll")] private static extern bool SetProcessDefaultCpuSets(IntPtr process, uint[] ids, uint count);
    [DllImport("kernel32.dll")] private static extern bool GetProcessDefaultCpuSets(IntPtr process, uint[] ids, uint count, out uint needed);
    [DllImport("psapi.dll")] private static extern bool EmptyWorkingSet(IntPtr process);

    [StructLayout(LayoutKind.Sequential)] private struct Listener { public uint State, LocalAddress, LocalPort, RemoteAddress, RemotePort; public int Owner; }
    [DllImport("iphlpapi.dll")] private static extern uint GetExtendedTcpTable(IntPtr table, ref int size, bool order, int family, int kind, uint reserved);
    [DllImport("powrprof.dll")] private static extern uint PowerSetActiveOverlayScheme(Guid mode);
    [DllImport("powrprof.dll")] private static extern uint PowerGetEffectiveOverlayScheme(out Guid mode);

    // El «Modo de energía» de Configuración, que va por encima del plan. Vacío: este Windows no lo tiene.
    public static string PowerMode() { try { Guid mode; return PowerGetEffectiveOverlayScheme(out mode) == 0 ? mode.ToString() : ""; } catch (EntryPointNotFoundException) { return ""; } }
    public static bool SetPowerMode(string mode) { try { return PowerSetActiveOverlayScheme(new Guid(mode)) == 0; } catch (EntryPointNotFoundException) { return false; } }

    // Cuánta memoria de la placa de video tiene ocupada cada programa: número de proceso y bytes.
    public static Dictionary<int, long> VideoUse()
    {
        var all = new Dictionary<int, long>();
        try
        {
            foreach (System.Collections.DictionaryEntry entry in new System.Diagnostics.PerformanceCounterCategory("GPU Process Memory").ReadCategory()["Dedicated Usage"])
            {
                var found = System.Text.RegularExpressions.Regex.Match((string)entry.Key, @"pid_(\d+)"); if (!found.Success) continue;
                int id = int.Parse(found.Groups[1].Value); long was; all.TryGetValue(id, out was);
                all[id] = was + ((System.Diagnostics.InstanceData)entry.Value).RawValue;
            }
        }
        catch (Exception) { }
        return all;
    }

    // Los puertos en los que un programa atiende pedidos.
    public static int[] Ports(int id)
    {
        int size = 0; GetExtendedTcpTable(IntPtr.Zero, ref size, false, 2, 3, 0);
        IntPtr table = Marshal.AllocHGlobal(size += 4096); var ports = new List<int>();
        try
        {
            if (GetExtendedTcpTable(table, ref size, false, 2, 3, 0) != 0) return new int[0];
            int count = Marshal.ReadInt32(table), row = Marshal.SizeOf(typeof(Listener));
            for (int i = 0; i < count; i++)
            {
                var one = (Listener)Marshal.PtrToStructure(new IntPtr(table.ToInt64() + 4 + i * row), typeof(Listener)); if (one.Owner != id) continue;
                int port = (int)((one.LocalPort & 0xFF) << 8 | (one.LocalPort >> 8 & 0xFF)); if (!ports.Contains(port)) ports.Add(port);
            }
        }
        finally { Marshal.FreeHGlobal(table); }
        return ports.ToArray();
    }

    // Los núcleos que les quedan a los demás programas mientras jugás: los de bajo consumo si el procesador tiene; si no, un tercio, los últimos.
    // Vacío: hay muy pocos para repartir. $data: lo que informa Windows, 32 bytes por procesador lógico.
    public static uint[] SpareCores() { int size; GetSystemCpuSetInformation(null, 0, out size, IntPtr.Zero, 0); if (size <= 0) return new uint[0]; var data = new byte[size]; return GetSystemCpuSetInformation(data, size, out size, IntPtr.Zero, 0) ? PickSpare(data) : new uint[0]; }
    public static uint[] PickSpare(byte[] data)
    {
        var all = new List<int[]>();
        for (int at = 0; at + 20 <= data.Length; )
        {
            int size = BitConverter.ToInt32(data, at); if (size < 20) break;
            // Los que otro programa o Windows apartaron para sí no se usan.
            if (BitConverter.ToInt32(data, at + 4) == 0 && (data[at + 19] & 2) == 0) all.Add(new[] { BitConverter.ToInt32(data, at + 8), BitConverter.ToInt16(data, at + 12) * 256 + data[at + 15], data[at + 18] });
            at += size;
        }
        var cores = new List<int>(); int low = int.MaxValue, high = 0;
        foreach (var one in all) { if (!cores.Contains(one[1])) cores.Add(one[1]); low = Math.Min(low, one[2]); high = Math.Max(high, one[2]); }
        var picked = new List<uint>();
        if (cores.Count < 4) return picked.ToArray();
        if (high > low) { foreach (var one in all) if (one[2] == low) picked.Add((uint)one[0]); if (picked.Count >= 2) return picked.ToArray(); picked.Clear(); }
        int take = Math.Max(1, cores.Count / 3);
        for (int i = cores.Count - 1; i >= 0 && (take > 0 || picked.Count < 2); i--, take--) foreach (var one in all) if (one[1] == cores[i]) picked.Add((uint)one[0]);
        return picked.ToArray();
    }

    // Además de frenarlo, le saca del camino al juego lo que comparten: el disco, la placa de video y los núcleos. Devuelve qué cambió.
    // Lo que el programa ya tenía elegido se respeta. Al terminar, Restore lo deshace.
    public static uint Yield(int id, uint[] cores)
    {
        IntPtr handle = OpenProcess(Query | SetInfo, false, id);
        if (handle == IntPtr.Zero) return 0;
        uint done = 0;
        try
        {
            int now = 0, low = 1;
            if (NtQueryNumber(handle, 33, ref now, 4, IntPtr.Zero) == 0 && now == 2 && NtSetInformationProcess(handle, 33, ref low, 4) == 0) done |= DidDisk;
            try { if (D3DKMTGetProcessSchedulingPriorityClass(handle, out now) == 0 && now == 2 && D3DKMTSetProcessSchedulingPriorityClass(handle, 1) == 0) done |= DidVideo; } catch (EntryPointNotFoundException) { }
        }
        finally { CloseHandle(handle); }
        if (cores != null && cores.Length > 0 && Cores(id, cores, true)) done |= DidCores;
        return done;
    }

    private static bool Cores(int id, uint[] cores, bool onlyIfFree)
    {
        IntPtr handle = OpenProcess(Query | 0x2000, false, id);
        if (handle == IntPtr.Zero) return false;
        try
        {
            uint has;
            if (onlyIfFree && (!GetProcessDefaultCpuSets(handle, null, 0, out has) || has != 0)) return false;
            return SetProcessDefaultCpuSets(handle, cores, cores == null ? 0 : (uint)cores.Length);
        }
        catch (EntryPointNotFoundException) { return false; }
        finally { CloseHandle(handle); }
    }

    // Disco (2 normal), placa (2 normal), núcleos reservados y prioridad: para las pruebas.
    public static int[] Shape(int id)
    {
        IntPtr handle = OpenProcess(Query | SetInfo, false, id);
        if (handle == IntPtr.Zero) return new int[0];
        try { int disk = -1, video = -1; uint has = 0; NtQueryNumber(handle, 33, ref disk, 4, IntPtr.Zero); D3DKMTGetProcessSchedulingPriorityClass(handle, out video); GetProcessDefaultCpuSets(handle, null, 0, out has); return new[] { disk, video, (int)has, (int)GetPriorityClass(handle) }; }
        finally { CloseHandle(handle); }
    }

    // Le pide a Windows que saque de la memoria lo que un programa no está usando. Vuelve solo cuando lo necesita.
    public static bool Trim(int id)
    {
        IntPtr handle = OpenProcess(Query | 0x100, false, id);
        if (handle == IntPtr.Zero) return false;
        try { return EmptyWorkingSet(handle); } finally { CloseHandle(handle); }
    }

    public static long TotalMemory()
    {
        var status = new MemoryStatus(); status.Length = (uint)Marshal.SizeOf(status);
        return GlobalMemoryStatusEx(ref status) ? (long)status.TotalPhys : 0;
    }

    public static long FreeMemory()
    {
        var status = new MemoryStatus(); status.Length = (uint)Marshal.SizeOf(status);
        return GlobalMemoryStatusEx(ref status) ? (long)status.AvailPhys : 0;
    }

    [StructLayout(LayoutKind.Sequential)] private struct ImageOf { public IntPtr Id; public ushort Length, Room; public IntPtr Text; }
    [DllImport("ntdll.dll")] private static extern int NtQuerySystemInformation(int kind, ref ImageOf data, int size, out int needed);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern int QueryDosDevice(string drive, System.Text.StringBuilder target, int size);

    // De los servicios y del antivirus, Windows no deja abrir el proceso, pero sí dice qué archivo es. Solo para mostrar su ícono y su nombre.
    public static string FileOf(int id)
    {
        string path = PathOf(id); if (path.Length > 0) return path;
        var data = new ImageOf { Id = (IntPtr)id, Room = 1040, Text = Marshal.AllocHGlobal(1040) };
        try
        {
            int needed; if (NtQuerySystemInformation(88, ref data, Marshal.SizeOf(typeof(ImageOf)), out needed) != 0 || data.Length == 0) return "";
            path = Marshal.PtrToStringUni(data.Text, data.Length / 2);
        }
        finally { Marshal.FreeHGlobal(data.Text); }
        foreach (var drive in DriveInfo.GetDrives())
        {
            string letter = drive.Name.Substring(0, 2); var target = new System.Text.StringBuilder(260);
            if (QueryDosDevice(letter, target, 260) == 0) continue;
            string device = target + "\\"; if (path.StartsWith(device, StringComparison.OrdinalIgnoreCase)) return letter + "\\" + path.Substring(device.Length);
        }
        return "";
    }

    // Tiempo de procesador usado hasta ahora, en segundos.
    public static double Spent(int id)
    {
        IntPtr handle = OpenProcess(Query, false, id);
        if (handle == IntPtr.Zero) return 0;
        try { long a, b, kernel, user; return GetProcessTimes(handle, out a, out b, out kernel, out user) ? (kernel + user) / 1e7 : 0; }
        finally { CloseHandle(handle); }
    }

    // Windows le pasa la prioridad baja a lo que abre un programa frenado: sin esto, un juego abierto desde ahí nacería frenado y quedaría así.
    private sealed class Slow { public long Born, Since; public int Times; }
    private static readonly Dictionary<int, Slow> slowed = new Dictionary<int, Slow>();
    [StructLayout(LayoutKind.Sequential)] private struct Basic { public IntPtr Exit, Peb, Affinity, Priority, Id, Parent; }
    [DllImport("ntdll.dll")] private static extern int NtQueryInformationProcess(IntPtr process, int kind, ref Basic data, int size, IntPtr used);

    private static bool Inherited(IntPtr handle, int id)
    {
        var info = new Basic();
        if (NtQueryInformationProcess(handle, 0, ref info, Marshal.SizeOf(typeof(Basic)), IntPtr.Zero) != 0) return false;
        long born = BornAt(id);
        lock (slowed) { Slow parent; return slowed.TryGetValue(info.Parent.ToInt32(), out parent) && born >= parent.Since; }
    }

    // Le devuelve lo normal a un programa que nació frenado por culpa de quien lo abrió. A los que se frenaron a propósito no los toca.
    public static bool Heal(int id)
    {
        lock (slowed) { Slow own; if (slowed.Count == 0 || (slowed.TryGetValue(id, out own) && own.Times > 0 && own.Born == BornAt(id))) return false; }
        IntPtr handle = OpenProcess(Query, false, id);
        if (handle == IntPtr.Zero) return false;
        try { uint now = GetPriorityClass(handle); if ((now != BelowNormal && now != Idle) || !Inherited(handle, id)) return false; } finally { CloseHandle(handle); }
        Set(id, Normal | DidMemory | DidDisk | DidVideo | DidCores);
        return true;
    }

    public static int HealAll()
    {
        lock (slowed) if (slowed.Count == 0) return 0;
        int count = 0;
        foreach (var process in System.Diagnostics.Process.GetProcesses()) { try { if (process.Id > 4 && Heal(process.Id)) count++; } catch { } finally { process.Dispose(); } }
        return count;
    }

    // Devuelve la prioridad que tenía más qué se le cambió, o 0 si no lo tocó (prioridad especial, o Windows no deja).
    public static uint Quiet(int id)
    {
        IntPtr handle = OpenProcess(Query | SetInfo, false, id);
        if (handle == IntPtr.Zero) return 0;
        try
        {
            uint before = GetPriorityClass(handle), done = before;
            if (before != Normal && before != AboveNormal && before != BelowNormal && before != Idle) return 0;
            if ((before == Normal || before == AboveNormal) && !SetPriorityClass(handle, BelowNormal)) return 0;
            long born = BornAt(id); bool again;
            lock (slowed)
            {
                Slow mine; again = slowed.TryGetValue(id, out mine) && mine.Born == born;
                if (!again) slowed[id] = mine = new Slow { Born = born, Since = DateTime.UtcNow.ToFileTimeUtc() };
                else if (mine.Times == 0) again = false;
                mine.Times++;
            }
            if (!again && before == BelowNormal && Inherited(handle, id)) done = Normal | DidMemory;
            // Lo que el programa ya había elegido para sí mismo se respeta.
            uint memory = 0;
            if (GetProcessInformation(handle, 0, ref memory, 4) && memory == 5) { memory = 1; if (SetProcessInformation(handle, 0, ref memory, 4)) done |= DidMemory; }
            var saving = new Throttling { Version = 1 };
            if (GetProcessInformation(handle, 4, ref saving, Marshal.SizeOf(typeof(Throttling))) && (saving.ControlMask & 1) == 0)
            {
                // Además de gastar menos, que no despierte al procesador a cada rato con un reloj más fino que el de Windows (Windows 11).
                saving = new Throttling { Version = 1, ControlMask = 5, StateMask = 5 };
                if (!SetProcessInformation(handle, 4, ref saving, Marshal.SizeOf(typeof(Throttling)))) { saving = new Throttling { Version = 1, ControlMask = 1, StateMask = 1 }; if (!SetProcessInformation(handle, 4, ref saving, Marshal.SizeOf(typeof(Throttling)))) saving.StateMask = 0; }
                if (saving.StateMask != 0) done |= DidSaving;
            }
            return done;
        }
        finally { CloseHandle(handle); }
    }

    // Solo cede el turno: sigue usando todo el procesador que sobre, pero no le gana a lo que está adelante. Restore lo deja como estaba.
    public static uint Cede(int id)
    {
        IntPtr handle = OpenProcess(Query | SetInfo, false, id);
        if (handle == IntPtr.Zero) return 0;
        try
        {
            uint before = GetPriorityClass(handle);
            if ((before != Normal && before != AboveNormal) || !SetPriorityClass(handle, BelowNormal)) return 0;
            long born = BornAt(id);
            lock (slowed) { Slow mine; if (!slowed.TryGetValue(id, out mine) || mine.Born != born) slowed[id] = mine = new Slow { Born = born, Since = DateTime.UtcNow.ToFileTimeUtc() }; mine.Times++; }
            return before | DidCede;
        }
        finally { CloseHandle(handle); }
    }

    // Un escalón más abajo, para un juego que va lento: trabaja solo con lo que sobra. Restore lo deja como estaba.
    public static bool Press(int id)
    {
        IntPtr handle = OpenProcess(Query | SetInfo, false, id);
        if (handle == IntPtr.Zero) return false;
        try { return GetPriorityClass(handle) == BelowNormal && SetPriorityClass(handle, Idle); } finally { CloseHandle(handle); }
    }

    public static void Restore(int id, uint done)
    {
        lock (slowed) { Slow mine; if (slowed.TryGetValue(id, out mine) && mine.Times > 0) mine.Times--; }
        Set(id, done);
    }

    private static void Set(int id, uint done)
    {
        IntPtr handle = OpenProcess(Query | SetInfo, false, id);
        if (handle == IntPtr.Zero) return;
        try
        {
            uint priority = done & 0xFFFFF;
            uint current = GetPriorityClass(handle);
            if ((priority == Normal || priority == AboveNormal || priority == BelowNormal) && (current == BelowNormal || current == Idle) && current != priority) SetPriorityClass(handle, priority);
            uint memory = 5;
            var free = new Throttling { Version = 1 };
            if ((done & DidMemory) != 0) SetProcessInformation(handle, 0, ref memory, 4);
            if ((done & DidSaving) != 0) SetProcessInformation(handle, 4, ref free, Marshal.SizeOf(typeof(Throttling)));
            int usual = 2;
            if ((done & DidDisk) != 0) NtSetInformationProcess(handle, 33, ref usual, 4);
            if ((done & DidVideo) != 0) D3DKMTSetProcessSchedulingPriorityClass(handle, 2);
        }
        finally { CloseHandle(handle); }
        if ((done & DidCores) != 0) Cores(id, null, false);
    }

    // Uso del procesador desde la última vez que se preguntó.
    public static int Cpu()
    {
        long idle, kernel, user;
        if (!GetSystemTimes(out idle, out kernel, out user)) return 0;
        long total = kernel + user, spent = total - lastTotal, rest = idle - lastIdle;
        lastTotal = total; lastIdle = idle;
        return spent <= 0 ? 0 : (int)Math.Max(0, Math.Min(100, 100 - 100 * rest / spent));
    }

    public static int Memory()
    {
        var status = new MemoryStatus(); status.Length = (uint)Marshal.SizeOf(status);
        return GlobalMemoryStatusEx(ref status) ? (int)status.Load : 0;
    }
}

// Duerme los programas que nadie está mirando: prioridad baja, modo de eficiencia de Windows y memoria que se cede primero. No los cierra ni
// los congela. Se despiertan en el momento en que pasan adelante: Windows avisa el cambio de ventana, no hay que estar preguntando.
public static class Sleeper
{
    private sealed class Nap { public int Id; public long Born; public uint Done; public string Name, Path; public DateTime Since, Trimmed; public long Peak, Floor; public int Warm; public HashSet<string> Chain; public bool Soft { get { return (Done & GameBooster.DidCede) != 0; } } }
    private delegate void FrontChanged(IntPtr hook, uint kind, IntPtr window, int obj, int child, uint thread, uint time);
    private delegate bool WindowFound(IntPtr window, IntPtr data);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] private struct Entry { public uint Size, Usage; public int Id; public IntPtr Heap; public uint Module, Threads; public int Parent; public int Priority; public uint Flags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string File; }
    [DllImport("user32.dll")] private static extern IntPtr SetWinEventHook(uint from, uint to, IntPtr module, FrontChanged action, int process, uint thread, uint flags);
    [DllImport("user32.dll")] private static extern bool UnhookWinEvent(IntPtr hook);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int id);
    [DllImport("user32.dll")] private static extern bool EnumWindows(WindowFound action, IntPtr data);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr window);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr window, int kind, out int value, int size);
    [DllImport("kernel32.dll")] private static extern IntPtr CreateToolhelp32Snapshot(uint flags, int id);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern bool Process32FirstW(IntPtr snapshot, ref Entry entry);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern bool Process32NextW(IntPtr snapshot, ref Entry entry);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(uint access, bool inherit, int id);
    [DllImport("psapi.dll")] private static extern bool EmptyWorkingSet(IntPtr process);

    private static readonly object gate = new object();
    private static readonly Dictionary<int, Nap> naps = new Dictionary<int, Nap>();
    private static readonly Dictionary<string, DateTime> used = new Dictionary<string, DateTime>(StringComparer.OrdinalIgnoreCase);
    private static System.Text.RegularExpressions.Regex keep, helpers, gaming;
    // De estos se sabe que su trabajo de fondo no es algo que se esté esperando.
    private static readonly System.Text.RegularExpressions.Regex chores = new System.Text.RegularExpressions.Regex("^(chrome|msedge.*|brave|firefox|opera.*|vivaldi)$|updat|crash|telemetry|helper", System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.CultureInvariant);
    private struct Mark { public double Spent, Bytes; public DateTime When; }
    private static Dictionary<int, Mark> marks = new Dictionary<int, Mark>();

    [StructLayout(LayoutKind.Sequential)] private struct IoUse { public ulong Reads, Writes, Others, ReadBytes, WriteBytes, OtherBytes; }
    [DllImport("kernel32.dll")] private static extern bool GetProcessIoCounters(IntPtr process, out IoUse use);
    private static double Moved(int id)
    {
        IntPtr handle = OpenProcess(0x1000, false, id); if (handle == IntPtr.Zero) return 0;
        try { IoUse use; return GetProcessIoCounters(handle, out use) ? (double)use.ReadBytes + use.WriteBytes + use.OtherBytes : 0; } finally { CloseHandle(handle); }
    }

    // Más de medio núcleo, o más de 1 MB por segundo de disco y red, desde la vuelta anterior: está haciendo algo en serio, aunque no se sepa qué.
    private static bool IsWorking(int id, string name, long born, DateTime now, Dictionary<int, Mark> next, out double cores)
    {
        double spent = GameBooster.Spent(id), moved = Moved(id); next[id] = new Mark { Spent = spent, Bytes = moved, When = now };
        Mark last;
        if (!marks.TryGetValue(id, out last) || last.Spent > spent || (now - last.When).TotalSeconds < 5) last = new Mark { Spent = 0, When = DateTime.FromFileTimeUtc(born) };
        double seconds = (now - last.When).TotalSeconds; cores = seconds > 0 ? (spent - last.Spent) / seconds : 0;
        if (chores.IsMatch(name)) return false;
        return seconds > 0 && ((spent - last.Spent) / seconds > 0.5 || (moved - last.Bytes) / seconds > 1048576);
    }
    private static string windows = "", file = "";
    private static FrontChanged action;
    private static IntPtr hook;
    private static int sweeping;

    public static int Count { get { lock (gate) { int count = 0; foreach (var nap in naps.Values) if (!nap.Soft) count++; return count; } } }
    public static string[] Names { get { return Those(false); } }
    // Los que trabajan fuerte sin ventana y le ceden el turno a lo que estás usando.
    public static string[] Yielding { get { return Those(true); } }
    private static string[] Those(bool soft) { lock (gate) { var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase); foreach (var nap in naps.Values) if (nap.Soft == soft) names.Add(nap.Name); var list = new string[names.Count]; names.CopyTo(list); return list; } }

    // A quién no pedirle que ceda: juegos, sonido, voz, impresoras y el programa de IA. Vacío, a nadie se le pide.
    private static System.Text.RegularExpressions.Regex mates;
    public static void Courtesy(string never) { lock (gate) mates = string.IsNullOrEmpty(never) ? null : new System.Text.RegularExpressions.Regex(never, System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.CultureInvariant); }
    private static bool CanYield(string name, string path)
    {
        return mates != null && path.Length > 3 && path[1] == ':' && !path.StartsWith(windows, StringComparison.OrdinalIgnoreCase) && !gaming.IsMatch(path) && !mates.IsMatch(name) && !avoid.Contains(name) && !spare.Contains(name);
    }

    public static void Configure(string keepNames, string helperNames, string windowsFolder, string stateFile)
    {
        var options = System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.CultureInvariant;
        keep = new System.Text.RegularExpressions.Regex(keepNames, options); helpers = new System.Text.RegularExpressions.Regex(helperNames, options);
        gaming = new System.Text.RegularExpressions.Regex(@"\\(Windows Defender|WindowsApps\\Microsoft\.(Gaming|Xbox))", options);
        windows = windowsFolder; file = stateFile;
    }

    // Lo que la IA necesita para aprender: a quién hubo que despertar enseguida, quién se puso a trabajar y quién durmió horas sin que lo extrañaran.
    private static HashSet<string> avoid = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    private static readonly Dictionary<string, DateTime> still = new Dictionary<string, DateTime>(StringComparer.OrdinalIgnoreCase);
    private static readonly List<string> notes = new List<string>();
    private static void Note(string kind, string name, string path) { string line = kind + "|" + name + "|" + path; if (notes.Count < 200 && !notes.Contains(line)) notes.Add(line); }
    public static string[] TakeNotes() { lock (gate) { var list = notes.ToArray(); notes.Clear(); return list; } }
    public static void Avoid(string[] names) { lock (gate) avoid = new HashSet<string>(names ?? new string[0], StringComparer.OrdinalIgnoreCase); }

    // Los programas abiertos que se podrían dormir, como nombre|ruta. Sobre estos decide la IA.
    public static string[] Candidates()
    {
        int session; using (var me = System.Diagnostics.Process.GetCurrentProcess()) session = me.SessionId;
        var found = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var process in System.Diagnostics.Process.GetProcesses())
        {
            try
            {
                if (process.SessionId != session) continue;
                string path = GameBooster.PathOf(process.Id); if (path.Length == 0) continue;
                string name = Path.GetFileNameWithoutExtension(path);
                if (!found.ContainsKey(name) && CanSleep(name, path)) found[name] = name + "|" + path;
            }
            catch { } finally { process.Dispose(); }
        }
        var list = new string[found.Count]; found.Values.CopyTo(list, 0); return list;
    }

    // Hay que llamarlo desde el hilo de la ventana: es el que recibe los avisos.
    public static void Watch(bool on)
    {
        if (on && hook == IntPtr.Zero) { action = OnFront; hook = SetWinEventHook(3, 3, IntPtr.Zero, action, 0, 0, 0); }
        else if (!on && hook != IntPtr.Zero) { UnhookWinEvent(hook); hook = IntPtr.Zero; }
    }

    private static void OnFront(IntPtr h, uint kind, IntPtr window, int obj, int child, uint thread, uint time)
    {
        try { int id; GetWindowThreadProcessId(window, out id); string path = GameBooster.PathOf(id); if (path.Length > 0) { string name = Path.GetFileNameWithoutExtension(path); UseWatch.Front(name, path, DateTime.Now); Wake(name); } GameBooster.Heal(id); } catch { }
    }

    // Despierta al programa y a todo lo que abrió.
    public static void Wake(string name)
    {
        lock (gate)
        {
            DateTime now = DateTime.UtcNow; used[name] = now;
            var ids = new List<int>();
            foreach (var nap in naps.Values) if (string.Equals(nap.Name, name, StringComparison.OrdinalIgnoreCase) || nap.Chain.Contains(name)) ids.Add(nap.Id);
            foreach (int id in ids) { var nap = naps[id]; if (!nap.Soft && (now - nap.Since).TotalMinutes < 15) Note("pronto", nap.Name, nap.Path); WakeOne(nap); naps.Remove(id); still.Remove(nap.Name); }
            if (ids.Count > 0) Save();
        }
    }

    public static void WakeAll() { lock (gate) { foreach (var nap in naps.Values) WakeOne(nap); naps.Clear(); Save(); } GameBooster.HealAll(); }
    private static void WakeOne(Nap nap) { try { if (GameBooster.BornAt(nap.Id) == nap.Born) GameBooster.Restore(nap.Id, nap.Done); } catch { } }

    // Cada cambio queda anotado: si la app se corta, la próxima vez los despierta.
    private static void Save()
    {
        try
        {
            if (naps.Count == 0) { File.Delete(file); return; }
            var lines = new List<string>();
            foreach (var nap in naps.Values) lines.Add(nap.Id + "|" + nap.Born + "|" + nap.Done);
            File.WriteAllLines(file, lines.ToArray());
        }
        catch { }
    }

    public static void Repair()
    {
        lock (gate)
        {
            try
            {
                if (naps.Count > 0 || !File.Exists(file)) return;
                foreach (string line in File.ReadAllLines(file)) { var part = line.Split('|'); if (part.Length == 3) WakeOne(new Nap { Id = int.Parse(part[0]), Born = long.Parse(part[1]), Done = uint.Parse(part[2]) }); }
                File.Delete(file);
            }
            catch { }
        }
    }

    // Programas con alguna ventana a la vista: ni minimizada ni oculta.
    public static HashSet<string> Visible()
    {
        var ids = new HashSet<int>();
        EnumWindows((window, data) =>
        {
            int cloaked, id;
            if (IsWindowVisible(window) && !IsIconic(window) && (DwmGetWindowAttribute(window, 14, out cloaked, 4) != 0 || cloaked == 0)) { GetWindowThreadProcessId(window, out id); ids.Add(id); }
            return true;
        }, IntPtr.Zero);
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (int id in ids) { string path = GameBooster.PathOf(id); if (path.Length > 0) names.Add(Path.GetFileNameWithoutExtension(path)); }
        names.Remove("explorer");
        return names;
    }

    public static bool CanSleep(string name, string path)
    {
        return path.Length > 3 && path[1] == ':' && !keep.IsMatch(name) && !gaming.IsMatch(path) &&
            (helpers.IsMatch(name) || !path.StartsWith(windows, StringComparison.OrdinalIgnoreCase));
    }

    public static Task SweepAsync(int minutes, int tightAt) { return SweepAsync(minutes, tightAt, false); }
    public static Task SweepAsync(int minutes, int tightAt, bool close) { return Task.Run(() => { try { Sweep(minutes, tightAt); if (close) CloseUnused(CloseDays, 30); } catch { } }); }

    // Cada cuánto y con qué fuerza. Con un programa pesado adelante o la PC cargada, enseguida: lo que estás usando va primero.
    public sealed class Pace { public int Minutes = 5, Tight = 25; public string Why = ""; }
    // Una PC con poco para repartir: 8 GB de memoria o menos, o cuatro núcleos.
    public static readonly bool Weak = GameBooster.TotalMemory() <= 9126805504L || Environment.ProcessorCount <= 4;
    // Minutos desde que entraste a Windows: lo que tiene de vida el escritorio. El reloj de la PC no sirve, porque con el inicio rápido no vuelve a cero.
    public static double SinceLogon()
    {
        long first = 0; foreach (var process in System.Diagnostics.Process.GetProcessesByName("explorer")) using (process) { long born = GameBooster.BornAt(process.Id); if (born > 0 && (first == 0 || born < first)) first = born; }
        return first == 0 ? 9999 : (DateTime.UtcNow - DateTime.FromFileTimeUtc(first)).TotalMinutes;
    }
    public static Pace Plan(bool auto, string heavy, int memory, double background) { return Plan(auto, heavy, memory, background, Weak, SinceLogon()); }
    public static Pace Plan(bool auto, string heavy, int memory, double background, bool weak, double up)
    {
        if (!auto) return new Pace();
        if (!string.IsNullOrEmpty(heavy)) return new Pace { Minutes = 1, Tight = 50, Why = "pesado" };
        if (memory >= (weak ? 60 : 70)) return new Pace { Minutes = 2, Tight = weak ? 50 : 40, Why = "memoria" };
        // Recién prendida se abre todo junto: lo que nadie está mirando espera.
        if (up < 10) return new Pace { Minutes = 1, Tight = weak ? 40 : 25, Why = "arranque" };
        if (background >= 15) return new Pace { Minutes = 2, Why = "procesador" };
        return weak ? new Pace { Minutes = 3, Tight = 35, Why = "justa" } : new Pace();
    }

    // ---- Cerrar lo que no se usa. Solo programas sin ninguna ventana, que duermen hace rato y que no usás hace días: a la vista no se pierde nada.
    // Lo de $sleepKeep (impresoras, la nube, descargas, juegos, sonido, antivirus) no llega a dormirse, así que tampoco se cierra.
    public const int CloseDays = 7;
    private static HashSet<string> spare = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    private static readonly Dictionary<string, int> tries = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
    private static readonly List<string> closed = new List<string>();
    [DllImport("user32.dll")] private static extern bool PostMessageW(IntPtr window, int message, IntPtr a, IntPtr b);
    public static void NoClose(string[] names) { lock (gate) spare = new HashSet<string>(names ?? new string[0], StringComparer.OrdinalIgnoreCase); }
    // Un renglón por programa cerrado: nombre|ruta|memoria|días sin usarlo.
    public static string[] TakeClosed() { lock (gate) { var list = closed.ToArray(); closed.Clear(); return list; } }

    public static int CloseUnused(int days, int minutes)
    {
        var ready = new Dictionary<string, List<Nap>>(StringComparer.OrdinalIgnoreCase); DateTime now = DateTime.UtcNow;
        var open = ProcessBoard.WithWindow(); var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (int id in open) { string path = GameBooster.PathOf(id); if (path.Length > 0) names.Add(Path.GetFileNameWithoutExtension(path)); }
        lock (gate)
        {
            foreach (var nap in naps.Values)
            {
                if (nap.Soft) continue;
                List<Nap> list; if (!ready.TryGetValue(nap.Name, out list)) ready[nap.Name] = list = new List<Nap>();
                list.Add(nap);
            }
            foreach (string name in new List<string>(ready.Keys))
            {
                int unused = UseWatch.Unused(name, DateTime.Now), times; tries.TryGetValue(name, out times);
                bool leave = unused < days || times >= 2 || spare.Contains(name) || avoid.Contains(name) || helpers.IsMatch(name) || names.Contains(name);
                // Todo el programa tiene que estar dormido hace rato, y nadie que lo haya abierto puede tener una ventana.
                foreach (var nap in ready[name]) if ((now - nap.Since).TotalMinutes < minutes || nap.Chain.Overlaps(names)) leave = true;
                if (leave) ready.Remove(name);
            }
        }
        int count = 0;
        foreach (var one in ready)
        {
            var mine = new HashSet<int>(); foreach (var nap in one.Value) mine.Add(nap.Id);
            bool all = true; long memory = 0;
            foreach (var process in System.Diagnostics.Process.GetProcessesByName(one.Key)) using (process) { if (!mine.Contains(process.Id)) all = false; try { memory += process.PrivateMemorySize64; } catch { } }
            if (!all) continue;
            // Primero se le pide; si a los cinco segundos sigue, se lo termina.
            EnumWindows((window, data) => { int id; GetWindowThreadProcessId(window, out id); if (mine.Contains(id)) PostMessageW(window, 0x10, IntPtr.Zero, IntPtr.Zero); return true; }, IntPtr.Zero);
            bool gone = true; var limit = DateTime.UtcNow.AddSeconds(5);
            foreach (var nap in one.Value)
                try
                {
                    if (GameBooster.BornAt(nap.Id) != nap.Born) continue;
                    using (var process = System.Diagnostics.Process.GetProcessById(nap.Id))
                        if (!process.WaitForExit((int)Math.Max(1, (limit - DateTime.UtcNow).TotalMilliseconds)))
                        {
                            // En esos segundos pudo abrir una ventana, por ejemplo para preguntar algo: entonces se queda.
                            if (ProcessBoard.WithWindow().Contains(nap.Id)) { gone = false; break; }
                            process.Kill(); gone &= process.WaitForExit(3000);
                        }
                }
                catch (ArgumentException) { } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { gone = false; }
            lock (gate)
            {
                int times; tries.TryGetValue(one.Key, out times); tries[one.Key] = times + 1;
                if (!gone) continue;
                closed.Add(one.Key + "|" + one.Value[0].Path + "|" + memory + "|" + UseWatch.Unused(one.Key, DateTime.Now)); count++;
                foreach (int id in mine) naps.Remove(id); Save();
            }
        }
        return count;
    }

    // Los que duermen, para la copia que sigue: así no hay que despertarlos y dormirlos de nuevo.
    public static string[] Pack()
    {
        lock (gate)
        {
            var list = new List<string>();
            foreach (var nap in naps.Values) { var chain = new string[nap.Chain.Count]; nap.Chain.CopyTo(chain); list.Add(string.Join("|", new[] { nap.Id.ToString(), nap.Born.ToString(), nap.Done.ToString(), nap.Since.Ticks.ToString(), nap.Trimmed.Ticks.ToString(), nap.Name, nap.Path, string.Join(";", chain) })); }
            return list.ToArray();
        }
    }
    public static void Unpack(string[] lines)
    {
        lock (gate)
        {
            foreach (string line in lines ?? new string[0])
            {
                string[] part = (line ?? "").Split('|'); int id; long born, since, trimmed; uint done;
                if (part.Length != 8 || !int.TryParse(part[0], out id) || !long.TryParse(part[1], out born) || !uint.TryParse(part[2], out done) || !long.TryParse(part[3], out since) || !long.TryParse(part[4], out trimmed) || naps.ContainsKey(id) || born == 0 || GameBooster.BornAt(id) != born) continue;
                naps[id] = new Nap { Id = id, Born = born, Done = done, Since = new DateTime(since, DateTimeKind.Utc), Trimmed = new DateTime(trimmed, DateTimeKind.Utc), Name = part[5], Path = part[6], Chain = new HashSet<string>(part[7].Split(new[] { ';' }, StringSplitOptions.RemoveEmptyEntries), StringComparer.OrdinalIgnoreCase) };
            }
            Save();
        }
    }

    // ---- A quién sacarle memoria. Vaciarlos a todos por igual hace trabajar al disco por nada: conviene empezar por los que más devuelven,
    // parar cuando ya alcanza y no insistir con el que la vuelve a llenar enseguida, porque ese la está usando.
    public sealed class Room { public int Id, Unused, Rebounds; public string Name = ""; public long Bytes; }
    public const long LeastRoom = 2097152;
    public static List<Room> Choose(List<Room> all, long need)
    {
        var some = all.FindAll(one => one.Bytes >= LeastRoom); some.Sort((a, b) => { int by = Worth(b).CompareTo(Worth(a)); return by != 0 ? by : a.Id.CompareTo(b.Id); });
        // Un programa dormido no devuelve todo lo que ocupa: parte la comparte con otros.
        var picked = new List<Room>(); double sum = 0; foreach (var one in some) { if (sum >= need) break; picked.Add(one); sum += 0.7 * one.Bytes; }
        return picked;
    }
    private static double Worth(Room one) { return one.Bytes * (1 + Math.Min(7, one.Unused) / 7.0) / (1 + one.Rebounds); }
    // Minutos hasta volver a pedirle memoria al mismo: media hora, y cuatro veces más por cada vez que la recuperó. Como mucho, un día.
    public static double Patience(int rebounds) { return Math.Min(1440, 30 * Math.Pow(4, rebounds)); }
    // ¿Volvió a llenar lo que se le sacó?
    public static bool Rebounded(long peak, long floor, long now) { return peak - floor >= LeastRoom && now - floor >= 0.6 * (peak - floor); }
    private static readonly Dictionary<string, int> rebounds = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
    public static int Rebounds(string name) { lock (gate) { int count; return rebounds.TryGetValue(name, out count) ? count : 0; } }
    public static bool Ready { get { return keep != null; } }
    private static uint[] spareCores;
    [StructLayout(LayoutKind.Sequential)] private struct MemoryUse_ { public uint Size, Faults; public UIntPtr Peak, Now, PeakPaged, Paged, PeakOther, Other, File, PeakFile; }
    [DllImport("psapi.dll")] private static extern bool GetProcessMemoryInfo(IntPtr process, ref MemoryUse_ data, uint size);
    private static long InMemory(int id)
    {
        IntPtr handle = OpenProcess(0x1000, false, id); if (handle == IntPtr.Zero) return 0;
        try { var data = new MemoryUse_(); data.Size = (uint)Marshal.SizeOf(data); return GetProcessMemoryInfo(handle, ref data, data.Size) ? (long)data.Now.ToUInt64() : 0; } finally { CloseHandle(handle); }
    }

    private static long released;
    // Memoria que devolvieron los dormidos desde la última vez que se preguntó.
    public static long TakeReleased() { return Interlocked.Exchange(ref released, 0); }

    // Duerme lo que lleva esos minutos sin usarse. Con poca memoria libre, además le pide a Windows que le saque la que no está usando.
    public static int Sweep(int minutes, int tightAt)
    {
        if (Interlocked.Exchange(ref sweeping, 1) == 1) return 0;
        try
        {
            int own, session; using (var me = System.Diagnostics.Process.GetCurrentProcess()) { own = me.Id; session = me.SessionId; }
            var visible = Visible();
            var parents = new Dictionary<int, Entry>();
            IntPtr snapshot = CreateToolhelp32Snapshot(2, 0);
            if (snapshot == new IntPtr(-1)) return 0;
            try { var entry = new Entry(); entry.Size = (uint)Marshal.SizeOf(typeof(Entry)); if (Process32FirstW(snapshot, ref entry)) do parents[entry.Id] = entry; while (Process32NextW(snapshot, ref entry)); }
            finally { CloseHandle(snapshot); }
            int load = GameBooster.Memory(); bool tight = load > 100 - tightAt; long room = GameBooster.FreeMemory(); int shrunk = 0; DateTime today = DateTime.Now;
            DateTime now = DateTime.UtcNow; int added = 0; var next = new Dictionary<int, Mark>(); var rooms = new List<Room>(); var judged = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            // Cuánto falta para volver a tener margen, con un poco de más: así no hay que repetirlo en la vuelta que sigue. Con 100 lo pidió la persona: todo lo que se pueda.
            bool all = tightAt >= 100; long need = all || !tight ? long.MaxValue : (long)(GameBooster.TotalMemory() * Math.Min(1.0, (tightAt + 5) / 100.0)) - room;
            lock (gate)
            {
                foreach (int id in new List<int>(naps.Keys)) if (!parents.ContainsKey(id) || GameBooster.BornAt(id) != naps[id].Born) naps.Remove(id);
                // Una ventana que volvió a la vista sin pasar adelante también cuenta como uso.
                foreach (string name in visible) { used[name] = now; UseWatch.Seen(name, null, today); }
                foreach (int id in new List<int>(naps.Keys)) { var nap = naps[id]; double cores;
                    bool needed = visible.Contains(nap.Name) || nap.Chain.Overlaps(visible), working = IsWorking(id, nap.Name, nap.Born, now, next, out cores);
                    // Al que cede se lo deja ceder mientras trabaje fuerte y no lo tengas a la vista. Si se calmó, sigue el camino de todos.
                    if (nap.Soft) { if (cores < 0.2 || visible.Contains(nap.Name) || !CanYield(nap.Name, nap.Path)) { WakeOne(nap); naps.Remove(id); } continue; }
                    if (needed || working || avoid.Contains(nap.Name))
                    {
                        if (working) Note("trabajo", nap.Name, nap.Path); else if (needed && (now - nap.Since).TotalMinutes < 15) Note("pronto", nap.Name, nap.Path);
                        WakeOne(nap); naps.Remove(id); still.Remove(nap.Name);
                    }
                    else
                    {
                        Rested(nap.Name, nap.Path, now);
                        // Falta memoria y este sigue dormido: también cede la suya. Cada tanto: repetirlo seguido haría trabajar al disco.
                        // Si no falta, la cede una sola vez: pronto el que casi no usás, y a la media hora los demás si la PC va por la mitad.
                        int unused = UseWatch.Unused(nap.Name, today); bool rare = unused >= 3; double asleep = (now - nap.Since).TotalMinutes, since = (now - nap.Trimmed).TotalMinutes;
                        // ¿Sirvió lo de la vez pasada? Si ya la recuperó, la próxima se espera más; si no, se le perdona una.
                        int times; rebounds.TryGetValue(nap.Name, out times);
                        if (nap.Peak > 0 && since >= 2)
                        {
                            bool again = Rebounded(nap.Peak, nap.Floor, InMemory(id)); if (again || since >= 30) { nap.Peak = 0; if (judged.Add(nap.Name)) { times = again ? Math.Min(4, times + 1) : Math.Max(0, times - 1); rebounds[nap.Name] = times; } }
                        }
                        if (all ? times < 2 : tight ? since >= Patience(times) : nap.Trimmed == DateTime.MinValue && times < 2 && (rare ? asleep >= 10 : load >= 50 && asleep >= 30)) rooms.Add(new Room { Id = id, Name = nap.Name, Bytes = InMemory(id), Unused = unused, Rebounds = times });
                        // Duerme pero sigue gastando: a los núcleos que sobran, lejos de lo que estás usando.
                        nap.Warm = cores > 0.05 ? nap.Warm + 1 : 0; if (nap.Warm == 2) { if (spareCores == null) spareCores = GameBooster.SpareCores(); nap.Done |= GameBooster.Yield(id, spareCores); }
                    }
                }
                foreach (var entry in parents.Values)
                {
                    if (entry.Id == own || entry.Id <= 4 || naps.ContainsKey(entry.Id) || next.ContainsKey(entry.Id)) continue;
                    int its; if (!ProcessIdToSessionId(entry.Id, out its) || its != session) continue;
                    string path = GameBooster.PathOf(entry.Id); if (path.Length == 0) continue;
                    string name = Path.GetFileNameWithoutExtension(path);
                    long born = GameBooster.BornAt(entry.Id); bool sleeps = CanSleep(name, path), yields = born != 0 && !visible.Contains(name) && CanYield(name, path); double cores = 0;
                    if (!sleeps && !yields) continue;
                    bool working = born != 0 && IsWorking(entry.Id, name, born, now, next, out cores);
                    if (yields && cores > 0.5)
                    {
                        uint ceded = GameBooster.Cede(entry.Id);
                        if (ceded != 0) naps[entry.Id] = new Nap { Id = entry.Id, Born = born, Done = ceded, Name = name, Path = path, Since = now, Chain = new HashSet<string>(StringComparer.OrdinalIgnoreCase) };
                        if (ceded != 0 || !sleeps) { still.Remove(name); continue; }
                    }
                    if (!sleeps) continue;
                    // Al que no usás hace días no hace falta esperarlo.
                    int patience = UseWatch.Unused(name, today) >= 3 ? Math.Min(minutes, 1) : minutes;
                    if (born == 0 || (now - DateTime.FromFileTimeUtc(born)).TotalMinutes < patience) continue;
                    if (working) { still.Remove(name); continue; }
                    // Lo que abrió un programa en uso también está en uso. Y si lo abrió uno protegido, se respeta.
                    var chain = new HashSet<string>(StringComparer.OrdinalIgnoreCase); bool busy = false; Entry up = entry;
                    for (int i = 0; i < 12; i++)
                    {
                        string each = Path.GetFileNameWithoutExtension(up.File); DateTime last;
                        if (i > 0 && (each.Equals("explorer", StringComparison.OrdinalIgnoreCase) || each.Equals("svchost", StringComparison.OrdinalIgnoreCase) || each.Equals("services", StringComparison.OrdinalIgnoreCase))) break;
                        if (i > 0) { chain.Add(each); if (keep.IsMatch(each)) busy = true; }
                        if (visible.Contains(each) || (used.TryGetValue(each, out last) && (now - last).TotalMinutes < patience)) busy = true;
                        Entry above; if (busy || !parents.TryGetValue(up.Parent, out above) || above.Id == up.Id || above.Id <= 4) break;
                        up = above;
                    }
                    if (busy) { still.Remove(name); continue; }
                    // Al que se deja despierto también se lo mira: si pasa horas sin usarse, la IA lo reconsidera.
                    if (avoid.Contains(name)) { Rested(name, path, now); continue; }
                    uint done = GameBooster.Quiet(entry.Id);
                    if (done == 0) continue;
                    // El disco y la placa de video también son primero para lo que estás usando. Al despertar vuelve todo.
                    done |= GameBooster.Yield(entry.Id, null);
                    naps[entry.Id] = new Nap { Id = entry.Id, Born = born, Done = done, Name = name, Path = path, Since = now, Chain = chain }; added++;
                    int spent; rebounds.TryGetValue(name, out spent); if (tight && spent < 2) rooms.Add(new Room { Id = entry.Id, Name = name, Bytes = InMemory(entry.Id), Unused = UseWatch.Unused(name, today), Rebounds = spent });
                }
                foreach (var one in Choose(rooms, need)) { var nap = naps[one.Id]; Shrink(one.Id); nap.Peak = one.Bytes; nap.Floor = InMemory(one.Id); nap.Trimmed = now; shrunk++; }
                marks = next; Save();
            }
            if (shrunk > 0) Interlocked.Add(ref released, Math.Max(0, GameBooster.FreeMemory() - room));
            GameBooster.HealAll();
            return added;
        }
        finally { Interlocked.Exchange(ref sweeping, 0); }
    }

    // Dos horas sin que nadie lo necesite: una señal a favor de dormirlo.
    private static void Rested(string name, string path, DateTime now)
    {
        DateTime since;
        if (!still.TryGetValue(name, out since)) still[name] = now;
        else if ((now - since).TotalHours >= 2) { Note("descanso", name, path); still[name] = now; }
    }

    [DllImport("kernel32.dll")] private static extern bool ProcessIdToSessionId(int id, out int session);
    private static void Shrink(int id) { IntPtr handle = OpenProcess(0x500, false, id); if (handle == IntPtr.Zero) return; try { EmptyWorkingSet(handle); } finally { CloseHandle(handle); } }
}

// Que el programa casi no se note: memoria mínima en la bandeja y trabajo de fondo con prioridad baja.
public static class Frugal
{
    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentProcess();

    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentThread();

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetProcessWorkingSetSize(IntPtr process, IntPtr min, IntPtr max);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetThreadPriority(IntPtr thread, int priority);

    private const int ThreadModeBackgroundBegin = 0x00010000;
    private const int ThreadModeBackgroundEnd = 0x00020000;

    // Junta la basura, sin sacar de la memoria lo que la ventana está usando.
    public static void Collect()
    {
        GC.Collect();
        GC.WaitForPendingFinalizers();
        // Sin esto, lo grande que ya no se usa deja huecos que Windows no recupera.
        System.Runtime.GCSettings.LargeObjectHeapCompactionMode = System.Runtime.GCLargeObjectHeapCompactionMode.CompactOnce;
        GC.Collect();
    }

    // Además le devuelve a Windows las páginas que no se usan. Vuelven solas si hacen falta.
    public static long Trim()
    {
        Collect();
        SetProcessWorkingSetSize(GetCurrentProcess(), new IntPtr(-1), new IntPtr(-1));
        return System.Diagnostics.Process.GetCurrentProcess().WorkingSet64;
    }

    // Prioridad baja de CPU, disco y memoria para el hilo actual: si usás la compu, vos vas primero.
    public static bool BeginBackground()
    {
        return SetThreadPriority(GetCurrentThread(), ThreadModeBackgroundBegin);
    }

    public static bool EndBackground()
    {
        return SetThreadPriority(GetCurrentThread(), ThreadModeBackgroundEnd);
    }
}

// ---------------------------------------------------------------- Controles de formulario con el aspecto de la app

public class ModernCheck : CheckBox
{
    public override string Text { get { return base.Text; } set { base.Text = Idioma.T(value); } }
    public Color AccentColor { get; set; }
    public Color BorderColor { get; set; }
    public Color MutedColor { get; set; }
    private bool over;
    private readonly MotionValue tick;
    protected override void OnCheckedChanged(EventArgs e) { base.OnCheckedChanged(e); tick.Go(Checked ? 1f : 0f, 170); }

    public ModernCheck()
    {
        tick = new MotionValue(this);
        AccentColor = Color.SeaGreen; BorderColor = Color.Gray; MutedColor = Color.Gray;
        Cursor = Cursors.Hand;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
    }

    private int Side { get { return Font.Height - 2; } }

    public override Size GetPreferredSize(Size proposed)
    {
        Size text = TextRenderer.MeasureText(Text, Font, Size.Empty, TextFormatFlags.NoPrefix);
        // Con un ancho máximo, el texto sigue en otro renglón.
        int room = MaximumSize.Width - Side - 8;
        if (MaximumSize.Width > 0 && text.Width > room && room > 0)
        {
            text = TextRenderer.MeasureText(Text, Font, new Size(room, 0), TextFormatFlags.NoPrefix | TextFormatFlags.WordBreak);
            return new Size(MaximumSize.Width, text.Height + 4);
        }
        return new Size(Side + 8 + text.Width, Math.Max(text.Height, Side) + 4);
    }

    protected override void OnMouseEnter(EventArgs e) { over = true; base.OnMouseEnter(e); Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { over = false; base.OnMouseLeave(e); Invalidate(); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(BackColor);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        int side = Side;
        bool lines = Height > Font.Height * 2;
        var box = new RectangleF(0.5f, lines ? 2.5f : (Height - side) / 2f, side - 1, side - 1);
        Color edge = !Enabled ? BorderColor : Checked || over || (Focused && ShowFocusCues) ? AccentColor : MutedColor;
        using (var path = Shapes.Rounded(box, side * 0.24f))
        using (var fill = new SolidBrush(Enabled ? Motion.Mix(BackColor, AccentColor, tick.Now) : BackColor))
        using (var pen = new Pen(edge, 1.2f)) { g.FillPath(fill, path); g.DrawPath(pen, path); }
        if (tick.Now > 0.05f)
        {
            // La tilde crece desde el medio de la casilla.
            GraphicsState flat = g.Save();
            g.TranslateTransform(box.X + box.Width / 2, box.Y + box.Height / 2); g.ScaleTransform(tick.Now, tick.Now); g.TranslateTransform(-box.X - box.Width / 2, -box.Y - box.Height / 2);
            using (var pen = new Pen(BackColor.GetBrightness() < 0.5f ? Color.FromArgb(0x0B, 0x23, 0x1C) : Color.White, Math.Max(1.6f, side / 9f)))
                g.DrawLines(pen, new[] { new PointF(box.X + side * 0.24f, box.Y + side * 0.50f),
                    new PointF(box.X + side * 0.42f, box.Y + side * 0.68f), new PointF(box.X + side * 0.75f, box.Y + side * 0.30f) });
            g.Restore(flat);
        }
        TextRenderer.DrawText(g, Text, Font, new Rectangle(side + 6, lines ? 2 : 0, Width - side - 6, Height), Enabled ? ForeColor : MutedColor,
            TextFormatFlags.Left | TextFormatFlags.NoPrefix | (lines ? TextFormatFlags.WordBreak : TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis));
    }
}

// Lista desplegable: el marco, el texto y la flecha los dibuja la app, porque Windows deja un borde blanco en tema oscuro.
public class ModernCombo : ComboBox
{
    public Color BorderColor { get; set; }
    public Color AccentColor { get; set; }
    public Color HoverColor { get; set; }
    public Color MutedColor { get; set; }
    private readonly MotionValue warm, turn;

    public ModernCombo()
    {
        // Dibuja encima, sin pedirle a Windows que repinte: así no titila.
        Action face = delegate { if (IsHandleCreated && Visible) using (Graphics g = Graphics.FromHwnd(Handle)) DrawFace(g); };
        warm = new MotionValue(this) { Changed = face }; turn = new MotionValue(this) { Changed = face };
        DropDownStyle = ComboBoxStyle.DropDownList;
        DrawMode = DrawMode.OwnerDrawFixed;
        FlatStyle = FlatStyle.Flat;
        BorderColor = Color.Silver; AccentColor = Color.SeaGreen; HoverColor = Color.Gainsboro; MutedColor = Color.Gray;
    }

    protected override void OnDrawItem(DrawItemEventArgs e)
    {
        if (e.Index < 0) return;
        bool chosen = (e.State & DrawItemState.Selected) != 0;
        using (var back = new SolidBrush(chosen ? HoverColor : BackColor)) e.Graphics.FillRectangle(back, e.Bounds);
        var area = new Rectangle(e.Bounds.X + 8, e.Bounds.Y, e.Bounds.Width - 10, e.Bounds.Height);
        TextRenderer.DrawText(e.Graphics, Idioma.T(GetItemText(Items[e.Index])), Font, area, ForeColor,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis);
    }

    protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); warm.Go(1f, 130); }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); warm.Go(0f, 180); }
    // La flecha se da vuelta mientras la lista está abierta.
    protected override void OnDropDown(EventArgs e) { base.OnDropDown(e); turn.Go(1f, 180); }
    protected override void OnDropDownClosed(EventArgs e) { base.OnDropDownClosed(e); turn.Go(0f, 180); }

    // Al desplazar Ajustes con la rueda se cambiaba una opción sin querer: la rueda solo cuenta con la lista abierta.
    protected override void OnMouseWheel(MouseEventArgs e)
    {
        var handled = e as HandledMouseEventArgs;
        if (!DroppedDown && handled != null) handled.Handled = true;
        base.OnMouseWheel(e);
    }

    private void DrawFace(Graphics target)
    {
        if (Width < 4 || Height < 4) return;
        // Con un Bitmap el texto de GDI pierde el suavizado y parece negrita.
        using (BufferedGraphics buffer = BufferedGraphicsManager.Current.Allocate(target, ClientRectangle))
        {
            Graphics g = buffer.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : BackColor);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (var path = Shapes.Rounded(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), 7))
            using (var fill = new SolidBrush(Enabled ? Motion.Mix(BackColor, HoverColor, warm.Now) : BackColor))
            using (var pen = new Pen(Focused || DroppedDown ? AccentColor : BorderColor)) { g.FillPath(fill, path); g.DrawPath(pen, path); }
            float x = Width - Height / 2f - 2, y = Height / 2f, d = Height / 8f, dip = d / 2 * (1 - 2 * turn.Now);
            using (var pen = new Pen(MutedColor, 1.6f))
                g.DrawLines(pen, new[] { new PointF(x - d, y - dip), new PointF(x, y + dip), new PointF(x + d, y - dip) });
            TextRenderer.DrawText(g, SelectedIndex >= 0 ? Idioma.T(GetItemText(SelectedItem)) : "", Font, new Rectangle(8, 0, Width - Height - 6, Height),
                Enabled ? ForeColor : MutedColor, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis);
            buffer.Render(target);
        }
    }

    protected override void WndProc(ref Message m)
    {
        base.WndProc(ref m);
        if (m.Msg == 0x000F) using (Graphics g = Graphics.FromHwnd(Handle)) DrawFace(g);
        if (m.Msg == 0x0317) using (Graphics g = Graphics.FromHdc(m.WParam)) DrawFace(g);
    }
}

// Número con − y +. Se puede escribir, usar las flechas o dejar apretado un botón.
public class ModernNumber : Control
{
    private readonly TextBox box = new TextBox();
    private readonly System.Windows.Forms.Timer repeat = new System.Windows.Forms.Timer();
    private decimal current, low, high = 100;
    private int step, over;
    public Color BorderColor { get; set; }
    public Color AccentColor { get; set; }
    public Color HoverColor { get; set; }
    public Color MutedColor { get; set; }
    public event EventHandler ValueChanged;

    public decimal Minimum { get { return low; } set { low = value; if (current < low) Value = low; } }
    public decimal Maximum { get { return high; } set { high = value; if (current > high) Value = high; } }
    public decimal Value
    {
        get { return current; }
        set
        {
            value = Math.Max(low, Math.Min(high, Math.Round(value)));
            box.Text = value.ToString("0");
            if (value == current) return;
            current = value;
            Invalidate();
            if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
        }
    }

    public ModernNumber()
    {
        BorderColor = Color.Silver; AccentColor = Color.SeaGreen; HoverColor = Color.Gainsboro; MutedColor = Color.Gray;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
        SetStyle(ControlStyles.Selectable, false);
        box.BorderStyle = BorderStyle.None; box.TextAlign = HorizontalAlignment.Center; box.Text = "0"; box.MaxLength = 5;
        box.KeyPress += delegate(object s, KeyPressEventArgs e) { if (!char.IsDigit(e.KeyChar) && !char.IsControl(e.KeyChar)) e.Handled = true; };
        box.KeyDown += delegate(object s, KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Up) { Commit(); Value++; e.Handled = true; }
            if (e.KeyCode == Keys.Down) { Commit(); Value--; e.Handled = true; }
            if (e.KeyCode == Keys.Enter) { Commit(); e.SuppressKeyPress = true; }
        };
        box.GotFocus += delegate { Invalidate(); };
        box.LostFocus += delegate { Commit(); Invalidate(); };
        repeat.Tick += delegate { repeat.Interval = 60; Value += step; };
        Controls.Add(box);
    }

    private void Commit() { decimal typed; Value = decimal.TryParse(box.Text, out typed) ? typed : current; }

    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        box.SetBounds(Height, (Height - box.PreferredHeight) / 2 + 1, Math.Max(10, Width - 2 * Height), box.PreferredHeight);
    }

    protected override void OnFontChanged(EventArgs e) { base.OnFontChanged(e); box.Font = Font; PerformLayout(); }
    protected override void OnBackColorChanged(EventArgs e) { base.OnBackColorChanged(e); box.BackColor = BackColor; }
    protected override void OnForeColorChanged(EventArgs e) { base.OnForeColorChanged(e); box.ForeColor = ForeColor; }

    private int SideOf(int x) { return x < Height ? -1 : x >= Width - Height ? 1 : 0; }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        int side = SideOf(e.X);
        if (side != over) { over = side; Cursor = side == 0 ? Cursors.Default : Cursors.Hand; Invalidate(); }
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); over = 0; Invalidate(); }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        step = e.Button == MouseButtons.Left ? SideOf(e.X) : 0;
        if (step == 0) return;
        Commit(); Value += step; repeat.Interval = 400; repeat.Start();
    }

    protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); repeat.Stop(); }
    protected override void Dispose(bool disposing) { if (disposing) repeat.Dispose(); base.Dispose(disposing); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : BackColor);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var path = Shapes.Rounded(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), 7))
        using (var fill = new SolidBrush(BackColor))
        using (var pen = new Pen(box.Focused ? AccentColor : BorderColor)) { g.FillPath(fill, path); g.DrawPath(pen, path); }
        float y = Height / 2f, d = Height / 8f;
        foreach (int side in new[] { -1, 1 })
        {
            float x = side < 0 ? Height / 2f : Width - Height / 2f;
            bool able = side < 0 ? current > low : current < high;
            using (var pen = new Pen(!able ? BorderColor : over == side ? AccentColor : ForeColor, 1.5f))
            {
                g.DrawLine(pen, x - d, y, x + d, y);
                if (side > 0) g.DrawLine(pen, x, y - d, x, y + d);
            }
        }
    }
}

// ---------------------------------------------------------------- Cerrar y volver a abrir aplicaciones

// Cierra con el Administrador de reinicio de Windows, como los instaladores: los navegadores lo toman como un
// apagado y guardan todas sus ventanas. Nunca fuerza: si la app pregunta algo, se queda abierta.
public sealed class AppCloser : IDisposable
{
    [StructLayout(LayoutKind.Sequential)]
    private struct UniqueProcess { public int Id; public System.Runtime.InteropServices.ComTypes.FILETIME Start; }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmStartSession(out uint session, int flags, System.Text.StringBuilder key);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmRegisterResources(uint session, uint files, string[] names, uint count,
        [In] UniqueProcess[] processes, uint services, string[] serviceNames);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmShutdown(uint session, uint flags, IntPtr progress);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmRestart(uint session, int flags, IntPtr progress);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmEndSession(uint session);

    private delegate bool WindowVisitor(IntPtr window, IntPtr data);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(WindowVisitor visitor, IntPtr data);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out int process);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr window);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowTextLengthW(IntPtr window);

    [DllImport("dwmapi.dll")]
    private static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int size);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint access, bool inherit, int process);

    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(IntPtr handle);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetApplicationUserModelId(IntPtr process, ref uint length, System.Text.StringBuilder id);

    private uint session;
    private bool open;

    // Procesos que tienen ventanas. visibleOnly: solo las que ve el usuario (con título y no ocultas por Windows).
    public static int[] WithWindows(int[] processes, bool visibleOnly)
    {
        var wanted = new HashSet<int>(processes);
        var found = new HashSet<int>();
        EnumWindows(delegate(IntPtr window, IntPtr data)
        {
            int owner;
            GetWindowThreadProcessId(window, out owner);
            if (!wanted.Contains(owner)) return true;
            if (visibleOnly)
            {
                int cloaked;
                if (!IsWindowVisible(window) || GetWindowTextLengthW(window) == 0) return true;
                if (DwmGetWindowAttribute(window, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
            }
            found.Add(owner);
            return true;
        }, IntPtr.Zero);
        var result = new int[found.Count];
        found.CopyTo(result);
        return result;
    }

    // Identificador de una app de la Store; vacío si es un programa común.
    public static string StoreId(int process)
    {
        IntPtr handle = OpenProcess(0x1000, false, process);
        if (handle == IntPtr.Zero) return "";
        try
        {
            uint length = 512;
            var id = new System.Text.StringBuilder((int)length);
            return GetApplicationUserModelId(handle, ref length, id) == 0 ? id.ToString() : "";
        }
        finally { CloseHandle(handle); }
    }

    // Pide el cierre y espera la respuesta (Windows da hasta 30 segundos). Devuelve 0 si se cerraron todos.
    public int Close(int[] processes)
    {
        var list = new List<UniqueProcess>();
        foreach (int id in processes)
        {
            try
            {
                using (var process = System.Diagnostics.Process.GetProcessById(id))
                {
                    long start = process.StartTime.ToFileTime();
                    var item = new UniqueProcess { Id = id };
                    item.Start.dwLowDateTime = (int)(start & 0xFFFFFFFF);
                    item.Start.dwHighDateTime = (int)(start >> 32);
                    list.Add(item);
                }
            }
            catch (ArgumentException) { }
            catch (InvalidOperationException) { }
        }
        if (list.Count == 0) return 0;
        int error = RmStartSession(out session, 0, new System.Text.StringBuilder(64));
        if (error != 0) return error;
        open = true;
        error = RmRegisterResources(session, 0, null, (uint)list.Count, list.ToArray(), 0, null);
        return error != 0 ? error : RmShutdown(session, 0, IntPtr.Zero);
    }

    // Vuelve a abrir las que le dejaron dicho a Windows cómo hacerlo (navegadores, Office). El resto las abre el motor.
    public int Restart() { return open ? RmRestart(session, 0, IntPtr.Zero) : 0; }

    public void Dispose()
    {
        if (open) RmEndSession(session);
        open = false;
    }
}

// ---------------------------------------------------------------- Miniaturas

// La misma miniatura que muestra el Explorador: sirve para fotos, videos y PDF.
public static class ShellThumbnail
{
    [StructLayout(LayoutKind.Sequential)]
    private struct NativeSize { public int Width; public int Height; }

    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItemImageFactory
    {
        [PreserveSig]
        int GetImage(NativeSize size, int flags, out IntPtr bitmap);
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    private static extern void SHCreateItemFromParsingName(string path, IntPtr context, [MarshalAs(UnmanagedType.LPStruct)] Guid id,
        [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory item);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(IntPtr handle);

    // Devuelve null si Windows no sabe mostrar ese archivo.
    public static Bitmap Get(string path, int width, int height)
    {
        IShellItemImageFactory item = null;
        IntPtr handle = IntPtr.Zero;
        try
        {
            SHCreateItemFromParsingName(path, IntPtr.Zero, typeof(IShellItemImageFactory).GUID, out item);
            var size = new NativeSize { Width = width, Height = height };
            // 1 = puede ser más grande; 8 = solo la miniatura, sin caer en el ícono.
            if (item.GetImage(size, 1 | 8, out handle) != 0 && item.GetImage(size, 1, out handle) != 0) return null;
            using (var shared = Image.FromHbitmap(handle)) return new Bitmap(shared);
        }
        catch (Exception) { return null; }
        finally
        {
            if (handle != IntPtr.Zero) DeleteObject(handle);
            if (item != null) Marshal.ReleaseComObject(item);
        }
    }
}

// ---------------------------------------------------------------- Página Rendimiento

// Lo que comparten las piezas de la página: cómo se dibuja una serie que avanza y los colores.
public static class PerfPaint
{
    // Una curva que pasa por todos los puntos y nunca se va más arriba ni más abajo de ellos: no inventa picos.
    public static GraphicsPath Curve(double[] values, RectangleF plot, double top, float slide, float grow, int length)
    {
        var path = new GraphicsPath(); if (values.Length < 2) return path;
        float step = plot.Width / (length - 1); int many = values.Length; var points = new PointF[many]; var lean = new float[many];
        for (int i = 0; i < many; i++) points[i] = new PointF(plot.Right - (many - 1 - i) * step + slide * step, plot.Bottom - (float)(Math.Max(0, Math.Min(1, values[i] / top))) * plot.Height * grow);
        // La inclinación en cada punto: plana en los picos y, si no, el promedio armónico de los dos lados.
        for (int i = 1; i < many - 1; i++) { float a = points[i].Y - points[i - 1].Y, b = points[i + 1].Y - points[i].Y; lean[i] = a * b <= 0 ? 0 : 2 * a * b / (a + b); }
        for (int i = 1; i < many; i++) path.AddBezier(points[i - 1], new PointF(points[i - 1].X + step / 3, points[i - 1].Y + lean[i - 1] / 3), new PointF(points[i].X - step / 3, points[i].Y - lean[i] / 3), points[i]);
        return path;
    }

    // Relleno que se apaga hacia abajo, un resplandor suave y la línea encima.
    public static void Area(Graphics g, GraphicsPath line, RectangleF plot, Color hue, float width, bool glow)
    {
        if (line.PointCount < 2) return;
        PointF[] points = line.PathPoints;
        using (var area = (GraphicsPath)line.Clone())
        using (var fill = new LinearGradientBrush(new RectangleF(plot.X, plot.Y - 2, Math.Max(1, plot.Width), plot.Height + 4), Color.FromArgb(105, hue), Color.FromArgb(4, hue), LinearGradientMode.Vertical))
        {
            fill.WrapMode = WrapMode.TileFlipXY;
            area.AddLine(points[points.Length - 1], new PointF(points[points.Length - 1].X, plot.Bottom)); area.AddLine(new PointF(points[points.Length - 1].X, plot.Bottom), new PointF(points[0].X, plot.Bottom)); area.CloseFigure();
            g.FillPath(fill, area);
        }
        if (glow) using (var pen = new Pen(Color.FromArgb(38, hue), width * 4) { LineJoin = LineJoin.Round }) g.DrawPath(pen, line);
        using (var pen = new Pen(hue, width) { LineJoin = LineJoin.Round, StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawPath(pen, line);
    }

    public static string Text(double value, string unit) { return unit == "%" || unit == "rpm" ? Math.Round(value).ToString("0") + " " + unit : PerfMonitor.Bits(value); }
}

// Una pieza de la PC: ícono, número que cuenta y su último minuto en chico. Se elige con un clic, con Enter o con las flechas.
public class PerfTile : Control
{
    private double[] values = new double[0]; private double top = 100, amount = -1; private bool chosen;
    private readonly MotionValue number, slide, appear, pick, lift;
    public string Unit = "%", Glyph = ""; public Font ValueFont, SmallFont, GlyphFont; public float Zoom = 1; public int Order;
    public Color Hue = Color.Teal, MutedColor = Color.Gray, BorderColor = Color.Gainsboro;
    public bool Chosen { get { return chosen; } set { if (chosen == value) return; chosen = value; pick.Go(value ? 1f : 0f, 260); AccessibilityNotifyClients(AccessibleEvents.StateChange, -1); Invalidate(); } }

    public PerfTile()
    {
        number = new MotionValue(this); slide = new MotionValue(this); appear = new MotionValue(this); pick = new MotionValue(this); lift = new MotionValue(this); appear.Play(1f, 1f, 1); number.Pace = slide.Pace = 30;
        // Con cada lectura se mueve solo la línea de abajo: el resto no se vuelve a dibujar.
        slide.Changed = delegate { Invalidate(new Rectangle(0, Height - (int)(37 * Zoom), Width, (int)(37 * Zoom))); };
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint | ControlStyles.Selectable, true);
        TabStop = true; Cursor = Cursors.Hand; AccessibleRole = AccessibleRole.RadioButton;
    }

    // value en negativo: esta PC no lo informa.
    public void Show(double[] series, double most, double value, bool fresh)
    {
        values = series ?? new double[0]; top = Math.Max(1e-9, most); bool known = amount >= 0; amount = value;
        AccessibleName = Idioma.T(Text) + ": " + (value < 0 ? Idioma.T("Sin datos") : PerfPaint.Text(value, Unit));
        if (known) number.Go((float)Math.Max(0, value), 600); else number.Play(0f, (float)Math.Max(0, value), 700);
        if (fresh && values.Length > 1) slide.Play(1f, 0f, 700); else Invalidate();
    }

    // Entran de a una, de izquierda a derecha.
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) appear.Play(0f, 1f, 420 + 130 * Order); }
    protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); lift.Go(1f, 160); }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); lift.Go(0f, 200); }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); Focus(); }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }
    protected override bool IsInputKey(Keys key) { return key == Keys.Left || key == Keys.Right || base.IsInputKey(key); }
    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { OnClick(EventArgs.Empty); e.Handled = true; }
        else if ((e.KeyCode == Keys.Left || e.KeyCode == Keys.Right) && Parent != null)
            foreach (Control next in Parent.Controls) { var tile = next as PerfTile; if (tile != null && tile.Order == Order + (e.KeyCode == Keys.Right ? 1 : -1)) { tile.Focus(); tile.OnClick(EventArgs.Empty); e.Handled = true; break; } }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics; float k = Zoom, seen = appear.Now; Color page = Parent != null ? Parent.BackColor : BackColor;
        g.Clear(page); g.SmoothingMode = SmoothingMode.AntiAlias;
        // Entra desde abajo y se aclara; al pasar el mouse sube un poquito.
        float drop = (1 - seen) * 14 * k + (1 - lift.Now) * 2 * k; var box = new RectangleF(1, 1 + drop, Width - 3, Height - 4 - 2 * k);
        Color face = Motion.Mix(page, Motion.Mix(BackColor, Hue, 0.10f * pick.Now), seen), ink = Motion.Mix(face, ForeColor, seen), muted = Motion.Mix(face, MutedColor, seen), hue = Motion.Mix(face, Hue, seen);
        using (var path = Shapes.Rounded(box, 12 * k))
        {
            using (var fill = new SolidBrush(face)) g.FillPath(fill, path);
            var plot = new RectangleF(box.X, box.Bottom - 34 * k, box.Width, 30 * k); GraphicsState kept = g.Save(); g.SetClip(path);
            using (var line = PerfPaint.Curve(values, plot, top, slide.Now, seen, PerfMonitor.Length)) PerfPaint.Area(g, line, new RectangleF(plot.X, plot.Y, plot.Width, plot.Height + 4 * k), hue, 1.6f * k, false);
            g.Restore(kept);
            float strong = Math.Max(pick.Now, lift.Now * 0.55f);
            using (var pen = new Pen(Motion.Mix(Motion.Mix(face, BorderColor, seen), hue, strong), (1 + pick.Now) * k)) g.DrawPath(pen, path);
            if (Focused && ShowFocusCues) using (var ring = Shapes.Rounded(RectangleF.Inflate(box, -4 * k, -4 * k), 9 * k)) using (var pen = new Pen(ink, k) { DashStyle = DashStyle.Dot }) g.DrawPath(pen, ring);
        }
        if (e.ClipRectangle.Top >= Height - (int)(37 * k)) return;
        var flags = TextFormatFlags.NoPrefix | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
        int x = (int)(12 * k), y = (int)(box.Y + 9 * k), side = (int)(24 * k), left = x;
        // Angosta, el ícono deja su lugar al nombre.
        if (Width > 118 * k)
        {
            using (var badge = Shapes.Rounded(new RectangleF(x, y, side, side), 7 * k)) using (var fill = new SolidBrush(Motion.Mix(face, hue, 0.18f))) g.FillPath(fill, badge);
            // Las letras de Windows no traen un ventilador.
            if (Glyph == "ventilador") { GraphicsState at = g.Save(); g.TranslateTransform(x + side / 2f, y + side / 2f); using (var brush = new SolidBrush(hue)) { for (int i = 0; i < 4; i++) { using (var wing = new GraphicsPath()) { wing.AddBezier(0, 0, -1 * k, -4 * k, -1 * k, -8 * k, 3 * k, -8 * k); wing.AddBezier(3 * k, -8 * k, 6.5f * k, -7.5f * k, 5 * k, -2 * k, 0, 0); g.FillPath(brush, wing); } g.RotateTransform(90); } g.FillEllipse(brush, -2 * k, -2 * k, 4 * k, 4 * k); } g.Restore(at); }
            else TextRenderer.DrawText(g, Glyph, GlyphFont ?? Font, new Rectangle(x, y, side, side + (int)k), hue, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            left += side + (int)(8 * k);
        }
        TextRenderer.DrawText(g, Idioma.T(Text), SmallFont ?? Font, new Rectangle(left, y, Width - left - (int)(6 * k), side), muted, flags);
        string shown = amount < 0 ? "—" : PerfPaint.Text(number.Now, Unit); int room = Width - x - (int)(8 * k); Font big = ValueFont ?? Font;
        if (TextRenderer.MeasureText(shown, big, Size.Empty, TextFormatFlags.NoPadding).Width > room) big = Font; if (TextRenderer.MeasureText(shown, big, Size.Empty, TextFormatFlags.NoPadding).Width > room) big = SmallFont ?? Font;
        TextRenderer.DrawText(g, shown, big, new Rectangle(x - (int)k, y + side + (int)(3 * k), room, (int)(32 * k)), ink, flags);
    }
}

// Una animación propia para cada pieza, adentro de un anillo que se llena con el uso. Se mueve más rápido cuanto más trabaja.
//   cpu: un chip que recibe datos, con un cuadrito por hilo encendido según su uso.   ram: un módulo cuyos chips se llenan con lo ocupado.
//   gpu: una figura en 3D, que es lo que dibuja la placa.   disco: bloques que se leen y se escriben.   red: un globo con lo que baja y lo que sube.
public class PerfScene : Control
{
    private bool spinning, hot; private double amount = -1, phase, last, drawn; private string state = ""; private double[] cores = new double[0], lit = new double[0];
    private readonly System.Windows.Forms.Timer clock = new System.Windows.Forms.Timer { Interval = 15 }; private readonly MotionValue ring, number, turn;
    public string Unit = "%", Part = "cpu"; public Font ValueFont, SmallFont; public float Zoom = 1; public Color Hue = Color.Teal, MutedColor = Color.Gray, TrackColor = Color.Gainsboro, WarnColor = Color.Orange;
    // Se mueve solo mientras se mide y con las animaciones encendidas.
    public bool Spinning { get { return spinning; } set { spinning = value; Sync(); } }
    public bool Turning { get { return clock.Enabled; } }
    public double Phase { get { return phase; } set { phase = value; Invalidate(); } }

    public PerfScene()
    {
        ring = new MotionValue(this); number = new MotionValue(this); turn = new MotionValue(this); turn.Play(1f, 1f, 1); ring.Pace = number.Pace = 30; clock.Tick += delegate { Turn(); };
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); AccessibleRole = AccessibleRole.Indicator;
    }

    // load: el uso de cada hilo, para el chip.
    public void Show(string part, double share, double value, string unit, string word, bool tight, double[] load, bool switched)
    {
        bool known = amount >= 0 && !switched; Part = part; amount = value; Unit = unit; state = word ?? ""; hot = tight; share = Math.Max(0, Math.Min(100, share)); cores = load ?? new double[0];
        if (lit.Length != cores.Length || !clock.Enabled) lit = (double[])cores.Clone();
        AccessibleName = value < 0 ? Idioma.T("Sin datos") : PerfPaint.Text(value, unit) + ", " + state;
        if (switched) turn.Play(0f, 1f, 600); ring.Go((float)share, 700);
        if (known) number.Go((float)Math.Max(0, value), 600); else number.Play(0f, (float)Math.Max(0, value), 700);
        Sync(); Invalidate();
    }

    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Sync(); if (Visible) { float to = ring.Target; ring.Play(0f, to, 900); } }
    protected override void Dispose(bool all) { if (all) clock.Dispose(); base.Dispose(all); }
    private void Sync() { bool go = spinning && amount >= 0 && Motion.CanMove(this); if (clock.Enabled != go) { clock.Enabled = go; last = Motion.Now; } }

    // Avanza por el tiempo que pasó y no por cuántas veces la llaman: el reloj de Windows no es parejo y se movía a los saltos.
    private void Turn()
    {
        if (!Motion.CanMove(this)) { clock.Stop(); return; }
        double now = Motion.Now, gone = Math.Min(100, now - last); last = now; phase = (phase + gone / 1000 * (0.35 + 1.65 * ring.Now / 100)) % 100000;
        for (int i = 0; i < lit.Length; i++) lit[i] += (cores[i] - lit[i]) * Math.Min(1, gone / 260);
        if (now - drawn >= 28) { drawn = now; Invalidate(Disc()); }
    }

    private Rectangle Disc() { int side = (int)Math.Max(20, Math.Min(Width - 8 * Zoom, Height - 74 * Zoom)); return new Rectangle((Width - side) / 2, (int)(4 * Zoom), side, side); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics; float k = Zoom; Color page = Parent != null ? Parent.BackColor : BackColor; g.Clear(page); var disc = Disc();
        g.SmoothingMode = SmoothingMode.AntiAlias; float thick = 7 * k; var arc = RectangleF.Inflate(disc, -thick / 2 - k, -thick / 2 - k); Color tone = hot ? WarnColor : Hue; float sweep = 360 * ring.Now / 100 * turn.Now;
        // El anillo se dibuja siempre, también cuando cambia solo lo de adentro: comparten las esquinas y antes quedaba mordido.
        using (var pen = new Pen(TrackColor, thick)) g.DrawEllipse(pen, arc);
        if (sweep > 0.5f)
        {
            using (var pen = new Pen(Color.FromArgb(45, tone), thick * 1.9f) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawArc(pen, arc, -90, sweep);
            using (var pen = new Pen(tone, thick) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawArc(pen, arc, -90, sweep);
        }
        float r = disc.Width / 2f - thick * 1.5f - 6 * k; if (r > 8)
        {
            GraphicsState kept = g.Save(); g.TranslateTransform(disc.X + disc.Width / 2f, disc.Y + disc.Height / 2f); float grow = 0.86f + 0.14f * turn.Now; g.ScaleTransform(grow, grow);
            if (Part == "ram") Memory(g, r, page); else if (Part == "gpu") Figure(g, r, page); else if (Part == "disco") Blocks(g, r, page); else if (Part == "red") Globe(g, r, page); else Chip(g, r, page);
            g.Restore(kept);
        }
        if (e.ClipRectangle.Bottom <= disc.Bottom) return;
        var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding | TextFormatFlags.EndEllipsis;
        string shown = amount < 0 ? "—" : PerfPaint.Text(number.Now, Unit); Font big = ValueFont ?? Font; if (TextRenderer.MeasureText(shown, big, Size.Empty, TextFormatFlags.NoPadding).Width > Width) big = Font;
        TextRenderer.DrawText(g, shown, big, new Rectangle(0, disc.Bottom + (int)(4 * k), Width, (int)(40 * k)), ForeColor, flags);
        Font small = SmallFont ?? Font; int wide = TextRenderer.MeasureText(state, small, Size.Empty, TextFormatFlags.NoPadding).Width, dot = (int)(7 * k), left = (Width - wide - dot - (int)(6 * k)) / 2, line = disc.Bottom + (int)(44 * k);
        if (state != "") { using (var brush = new SolidBrush(tone)) g.FillEllipse(brush, left, line + (22 * k - dot) / 2, dot, dot); TextRenderer.DrawText(g, state, small, new Rectangle(left + dot + (int)(6 * k), line, wide + 4, (int)(22 * k)), hot ? WarnColor : MutedColor, flags & ~TextFormatFlags.HorizontalCenter); }
    }

    // Un número fijo entre 0 y 1 para cada cosa que se mueve a su ritmo.
    private static double Seed(int i) { double x = Math.Sin(i * 12.9898 + 4.1) * 43758.5453; return x - Math.Floor(x); }
    private static void Box(Graphics g, Color color, float x, float y, float w, float h, float round) { if (w <= 0 || h <= 0) return; using (var path = Shapes.Rounded(new RectangleF(x, y, w, h), Math.Min(round, Math.Min(w, h) / 2))) using (var brush = new SolidBrush(color)) g.FillPath(brush, path); }
    private static void Dot(Graphics g, Color color, float x, float y, float r, float glow) { using (var soft = new SolidBrush(Color.FromArgb((int)(55 * glow), color))) g.FillEllipse(soft, x - r * 2.2f, y - r * 2.2f, r * 4.4f, r * 4.4f); using (var brush = new SolidBrush(Color.FromArgb((int)(255 * glow), color))) g.FillEllipse(brush, x - r, y - r, r * 2, r * 2); }

    private void Chip(Graphics g, float r, Color page)
    {
        float half = r * 0.50f, end = r * 0.88f; Color bright = Motion.Mix(Hue, Color.White, 0.35f);
        using (var wire = new Pen(Motion.Mix(page, Hue, 0.38f), r * 0.022f)) using (var pin = new Pen(Motion.Mix(page, Hue, 0.75f), r * 0.05f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
            for (int side = 0; side < 4; side++)
                for (int i = 0; i < 5; i++)
                {
                    // Cada pista sale derecha y se abre un poco hacia afuera; los datos entran por unas y salen por otras.
                    int id = side * 5 + i; float at = (i - 2) * half * 0.36f, wideAt = at * 1.45f, stop = (float)Math.Sqrt(Math.Max(0, end * end - wideAt * wideAt));
                    PointF a = new PointF(at, -half * 1.04f), b = new PointF(at, -half * 1.2f), c = new PointF(wideAt, -half * 1.36f), d = new PointF(wideAt, -stop);
                    GraphicsState kept = g.Save(); g.RotateTransform(90 * side); g.DrawLines(wire, new[] { b, c, d }); g.DrawLine(pin, a, b);
                    double part = (phase * (0.5 + 0.5 * Seed(id)) + Seed(id + 40)) % 1; if (id % 3 == 0) part = 1 - part;
                    float y = d.Y + (float)part * (c.Y - d.Y); Dot(g, bright, wideAt, y, r * 0.026f, (float)Math.Sin(part * Math.PI));
                    g.Restore(kept);
                }
        Box(g, Motion.Mix(page, Hue, 0.55f), -half, -half, half * 2, half * 2, r * 0.09f); Box(g, Motion.Mix(page, Hue, 0.16f), -half + r * 0.025f, -half + r * 0.025f, half * 2 - r * 0.05f, half * 2 - r * 0.05f, r * 0.07f);
        int many = Math.Max(1, lit.Length), across = (int)Math.Ceiling(Math.Sqrt(many)), down = (many + across - 1) / across; float room = half * 1.72f, w = room / across, h = room / down, gap = Math.Min(w, h) * 0.16f;
        for (int i = 0; i < many; i++)
        {
            float load = lit.Length == 0 ? ring.Now / 100 : (float)Math.Max(0, Math.Min(1, lit[i] / 100)), beat = 0.06f * (float)Math.Sin(phase * 4 + i * 1.3);
            Box(g, Motion.Mix(Motion.Mix(page, Hue, 0.28f), bright, Math.Max(0, Math.Min(1, load * 1.1f + beat * (0.3f + load)))), -room / 2 + i % across * w + gap / 2, -room / 2 + i / across * h + gap / 2, w - gap, h - gap, r * 0.03f);
        }
    }

    private void Memory(Graphics g, float r, Color page)
    {
        float w = r * 1.62f, h = r * 0.66f, x = -w / 2, y = -h * 0.62f; Color bright = Motion.Mix(Hue, Color.White, 0.3f), gold = Motion.Mix(page, Color.FromArgb(232, 184, 74), 0.85f); double share = ring.Now / 100 * 8;
        Box(g, Motion.Mix(page, Hue, 0.55f), x, y, w, h, r * 0.05f); Box(g, Motion.Mix(page, Hue, 0.20f), x + r * 0.02f, y + r * 0.02f, w - r * 0.04f, h - r * 0.04f, r * 0.04f);
        // Los contactos, con la muesca de un módulo de verdad.
        for (int i = 0; i < 26; i++) if (i != 14) Box(g, gold, x + w * 0.03f + i * w * 0.94f / 26, y + h * 0.94f, w * 0.94f / 26 * 0.62f, h * 0.17f, 1);
        float cell = w * 0.96f / 8, chipW = cell * 0.76f, chipH = h * 0.64f, top = y + h * 0.13f;
        for (int i = 0; i < 8; i++)
        {
            float left = x + w * 0.02f + i * cell + (cell - chipW) / 2, full = (float)Math.Max(0, Math.Min(1, share - i)); Box(g, Motion.Mix(page, Color.Black, 0.35f), left, top, chipW, chipH, r * 0.02f);
            // El que se está llenando respira.
            if (full > 0 && full < 1) full = (float)Math.Max(0.04, Math.Min(1, full + 0.05 * Math.Sin(phase * 5)));
            float high = (chipH - r * 0.03f) * full; if (high > 1) Box(g, Motion.Mix(Hue, bright, 0.35f + 0.35f * (float)Math.Sin(phase * 3 - i * 0.8)), left + r * 0.015f, top + chipH - r * 0.015f - high, chipW - r * 0.03f, high, r * 0.012f);
        }
        // Los datos suben desde la placa hasta los chips, y otros bajan.
        for (int i = 0; i < 14; i++)
        {
            double part = (phase * (0.45 + 0.5 * Seed(i)) + Seed(i + 20)) % 1; bool up = i % 3 != 0; float px = x + w * (0.06f + 0.88f * (float)Seed(i + 60)), from = y + h * 1.18f, to = r * 0.80f, py = from + (to - from) * (float)(up ? 1 - part : part);
            if (px * px + py * py > r * r * 0.86f) continue; Dot(g, up ? bright : Hue, px, py, r * 0.026f, (float)Math.Sin(part * Math.PI));
        }
        // Un brillo que recorre el módulo.
        double pass = phase * 0.45 % 1.6; if (pass < 1) { float sx = x + (float)pass * w; GraphicsState kept = g.Save(); g.SetClip(new RectangleF(x, y, w, h)); using (var brush = new LinearGradientBrush(new RectangleF(sx - r * 0.2f, y, r * 0.4f, h), Color.Transparent, Color.Transparent, 0f)) { brush.InterpolationColors = new ColorBlend { Colors = new[] { Color.FromArgb(0, Color.White), Color.FromArgb(60, Color.White), Color.FromArgb(0, Color.White) }, Positions = new[] { 0f, 0.5f, 1f } }; g.FillRectangle(brush, sx - r * 0.19f, y, r * 0.38f, h); } g.Restore(kept); }
    }

    // Un icosaedro: doce puntas y veinte caras, con luz fija. Gira en dos ejes.
    private static readonly double[][] corners = Corners(); private static readonly int[][] faces = Faces();
    private static double[][] Corners() { double t = (1 + Math.Sqrt(5)) / 2, n = Math.Sqrt(1 + t * t); var all = new List<double[]>(); foreach (int a in new[] { -1, 1 }) foreach (int b in new[] { -1, 1 }) { all.Add(new[] { 0, a / n, b * t / n }); all.Add(new[] { a / n, b * t / n, 0 }); all.Add(new[] { a * t / n, 0, b / n }); } return all.ToArray(); }
    private static double Far(double[] a, double[] b) { double x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2]; return x * x + y * y + z * z; }
    private static int[][] Faces() { var all = new List<int[]>(); for (int a = 0; a < 12; a++) for (int b = a + 1; b < 12; b++) for (int c = b + 1; c < 12; c++) if (Far(corners[a], corners[b]) < 1.2 && Far(corners[b], corners[c]) < 1.2 && Far(corners[a], corners[c]) < 1.2) all.Add(new[] { a, b, c }); return all.ToArray(); }

    private void Figure(Graphics g, float r, Color page)
    {
        double a = phase * 0.9, b = 0.45 + 0.35 * Math.Sin(phase * 0.37); var spun = new double[12][]; var flat = new PointF[12]; float size = r * 0.70f; Color bright = Motion.Mix(Hue, Color.White, 0.72f), dark = Motion.Mix(page, Hue, 0.30f);
        for (int i = 0; i < 12; i++) { var p = corners[i]; double x = p[0] * Math.Cos(a) + p[2] * Math.Sin(a), z = p[2] * Math.Cos(a) - p[0] * Math.Sin(a), y = p[1] * Math.Cos(b) - z * Math.Sin(b); z = z * Math.Cos(b) + p[1] * Math.Sin(b); spun[i] = new[] { x, y, z }; double near = 3.4 / (3.4 - z); flat[i] = new PointF((float)(x * near * size), (float)(y * near * size)); }
        // El piso de una escena 3D: una grilla que viene hacia adelante.
        using (var pen = new Pen(Color.FromArgb(70, Hue), Math.Max(1, r * 0.014f)))
        {
            GraphicsState kept = g.Save(); using (var round = new GraphicsPath()) { round.AddEllipse(-r, -r, r * 2, r * 2); g.SetClip(round, CombineMode.Intersect); }
            float sky = r * 0.42f; for (int i = -5; i <= 5; i++) g.DrawLine(pen, i * r * 0.13f, sky, i * r * 0.52f, r);
            for (int i = 0; i < 5; i++) { double deep = (i + phase * 0.8 % 1) / 5; float y = sky + (r - sky) * (float)(deep * deep); g.DrawLine(pen, -r, y, r, y); }
            g.Restore(kept);
        }
        using (var glow = new SolidBrush(Color.FromArgb(26, Hue))) g.FillEllipse(glow, -r * 0.86f, -r * 0.86f, r * 1.72f, r * 1.72f);
        using (var edge = new Pen(Motion.Mix(Hue, Color.White, 0.45f), Math.Max(1, r * 0.013f)) { LineJoin = LineJoin.Round })
            foreach (var face in faces)
            {
                double[] p = spun[face[0]], q = spun[face[1]], s = spun[face[2]]; double nx = p[0] + q[0] + s[0], ny = p[1] + q[1] + s[1], nz = p[2] + q[2] + s[2], long_ = Math.Sqrt(nx * nx + ny * ny + nz * nz); nx /= long_; ny /= long_; nz /= long_;
                PointF u = flat[face[0]], v = flat[face[1]], w = flat[face[2]]; if (nz * 3.4 < 0.7947) continue; // Las caras de atrás no se ven.
                double light = Math.Max(0, -0.45 * nx - 0.62 * ny + 0.64 * nz); Color tone = light < 0.6 ? Motion.Mix(dark, Hue, (float)(light / 0.6)) : Motion.Mix(Hue, bright, (float)((light - 0.6) / 0.4));
                using (var brush = new SolidBrush(tone)) g.FillPolygon(brush, new[] { u, v, w }); g.DrawPolygon(edge, new[] { u, v, w });
            }
    }

    private void Blocks(Graphics g, float r, Color page)
    {
        const int many = 7; float half = r * 0.62f, cell = half * 2 / many, gap = cell * 0.18f, busy = 0.12f + 0.88f * Math.Min(1, ring.Now / 60); Color bright = Motion.Mix(Hue, Color.White, 0.35f), idle = Motion.Mix(page, Hue, 0.22f);
        Box(g, Motion.Mix(page, Hue, 0.5f), -half * 1.13f, -half * 1.13f, half * 2.26f, half * 2.26f, r * 0.1f); Box(g, Motion.Mix(page, Hue, 0.1f), -half * 1.13f + r * 0.022f, -half * 1.13f + r * 0.022f, half * 2.26f - r * 0.044f, half * 2.26f - r * 0.044f, r * 0.08f);
        double head = phase * 0.55 % 1 * many * many;
        for (int i = 0; i < many * many; i++)
        {
            // La lectura recorre los bloques en orden y deja una estela; otros sueltos se encienden al escribir.
            int row = i / many, col = row % 2 == 0 ? i % many : many - 1 - i % many; double behind = (head - i + many * many) % (many * many); float glow = (float)Math.Max(0, 1 - behind / 9), own = (float)Math.Pow(Math.Max(0, Math.Sin(phase * (1.2 + 2 * Seed(i)) + 6.28 * Seed(i + 90))), 6) * busy;
            Box(g, Motion.Mix(idle, bright, Math.Max(glow, own)), -half + col * cell + gap / 2, -half + row * cell + gap / 2, cell - gap, cell - gap, cell * 0.2f);
        }
    }

    private void Globe(Graphics g, float r, Color page)
    {
        float ball = r * 0.60f; Color bright = Motion.Mix(Hue, Color.White, 0.35f); double spin = phase * 0.7;
        using (var fill = new LinearGradientBrush(new RectangleF(-ball - 1, -ball - 1, ball * 2 + 2, ball * 2 + 2), Motion.Mix(page, Hue, 0.50f), Motion.Mix(page, Hue, 0.14f), 60f)) g.FillEllipse(fill, -ball, -ball, ball * 2, ball * 2);
        using (var line = new Pen(Color.FromArgb(150, Motion.Mix(Hue, Color.White, 0.2f)), Math.Max(1, r * 0.016f)))
        {
            foreach (double lat in new[] { -0.6, 0.0, 0.6 }) { float w = ball * (float)Math.Cos(Math.Asin(lat)), y = ball * (float)lat; g.DrawLine(line, -w, y, w, y); }
            // Los meridianos de adelante: medio óvalo cada uno, según cuánto giró.
            for (int i = 0; i < 6; i++) { double turnAt = (spin + i * Math.PI / 6) % Math.PI; float wide = ball * (float)Math.Cos(turnAt); if (Math.Abs(wide) < 0.6f) { g.DrawLine(line, 0, -ball, 0, ball); continue; } g.DrawArc(line, -Math.Abs(wide), -ball, Math.Abs(wide) * 2, ball * 2, wide > 0 ? -90 : 90, 180); }
        }
        using (var edge = new Pen(Hue, r * 0.03f)) g.DrawEllipse(edge, -ball, -ball, ball * 2, ball * 2);
        // Lo que baja llega al globo y lo que sube se va, por dos órbitas inclinadas.
        for (int orbit = 0; orbit < 2; orbit++)
        {
            GraphicsState kept = g.Save(); g.RotateTransform(orbit == 0 ? -28 : 32); float w = r * 0.88f, h = r * 0.26f; using (var path = new Pen(Color.FromArgb(60, Hue), Math.Max(1, r * 0.012f))) g.DrawArc(path, -w, -h, w * 2, h * 2, 0, 180);
            for (int i = 0; i < 4; i++) { double part = (phase * 0.42 + i / 4.0 + orbit * 0.12) % 1, angle = Math.PI * (orbit == 0 ? part : 1 - part); Dot(g, bright, w * (float)Math.Cos(angle), h * (float)Math.Sin(angle), r * 0.036f, (float)Math.Sin(part * Math.PI)); }
            g.Restore(kept);
        }
    }
}

// Todos los ventiladores de la PC, cada uno girando según sus vueltas de verdad: el que da el doble de vueltas gira el doble de rápido en la pantalla.
// Van 45 veces más despacio que en la realidad: a su velocidad el ojo los vería quietos o girando al revés.
public class PerfFans : Control
{
    private const int Frames = 24, Across = 6; private const double Slower = 45;
    public static string Folder;
    private static Bitmap sheet; private static bool looked;
    private sealed class Wheel { public PcFan Fan; public double Place, Speed; public MotionValue Number; }
    private List<Wheel> wheels = new List<Wheel>(); private Bitmap[] ready; private Bitmap frame; private int readySide; private Color readyHue, readyPage; private bool spinning; private double last;
    private readonly System.Windows.Forms.Timer clock = new System.Windows.Forms.Timer { Interval = 15 }; private readonly MotionValue appear;
    public Font ValueFont, SmallFont, StrongFont; public float Zoom = 1; public Color Hue = Color.Teal, MutedColor = Color.Gray, TrackColor = Color.Gainsboro, WarnColor = Color.Orange; public string EmptyText = "";
    public int Count { get { return wheels.Count; } }
    public bool Spinning { get { return spinning; } set { spinning = value; Sync(); } }
    public bool Turning { get { return clock.Enabled; } }

    public PerfFans()
    {
        appear = new MotionValue(this); appear.Play(1f, 1f, 1); clock.Tick += delegate { Turn(); };
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); AccessibleRole = AccessibleRole.List;
    }

    // Grados por segundo en la pantalla. Sin las vueltas, se calcula por el porcentaje: a pleno, unas 3000.
    public static double Pace(PcFan fan) { double rpm = fan.Rpm >= 0 ? fan.Rpm : Math.Max(0, fan.Percent) * 30; return rpm * 6 / Slower; }
    // La placa de video apaga los suyos cuando está fría y es normal; en los demás hay que mirar.
    public static string State(PcFan fan) { return Idioma.T(fan.Spinning ? "Girando" : fan.Board ? "Parado" : "Parado: no hace falta"); }

    // La velocidad que eligió el usuario, o el porcentaje que informa la placa de video.
    public static string Fixed(PcFan fan)
    {
        if (fan.Knob != null && fan.Knob.Wanted >= 0) return " · " + (fan.Knob.Hot ? Idioma.T("a pleno por calor") : Idioma.T("fijo") + " " + fan.Knob.Real + " %");
        return fan.Rpm > 0 && fan.Percent > 0 ? " · " + fan.Percent.ToString("0") + " %" : "";
    }

    public void SetFans(PcFan[] fans)
    {
        var next = new List<Wheel>(); var said = new List<string>(); bool same = fans.Length == wheels.Count;
        for (int i = 0; i < fans.Length; i++)
        {
            var wheel = wheels.Find(w => w.Fan.Name == fans[i].Name) ?? new Wheel { Number = new MotionValue(this) { Pace = 60 }, Place = i * 3.7 % Frames }; same = same && wheels[i] == wheel;
            wheel.Fan = fans[i]; double value = fans[i].Rpm >= 0 ? fans[i].Rpm : Math.Max(0, fans[i].Percent); if (wheel.Number.Target <= 0) wheel.Number.Play(0f, (float)value, 700); else wheel.Number.Go((float)value, 600);
            next.Add(wheel); said.Add(fans[i].Name + ": " + fans[i].Speed + ", " + State(fans[i]) + Fixed(fans[i]));
        }
        wheels = next; AccessibleName = said.Count == 0 ? EmptyText : string.Join("; ", said.ToArray()); Sync(); Invalidate();
    }

    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Sync(); if (Visible) appear.Play(0f, 1f, 500); }
    protected override void Dispose(bool all) { if (all) { clock.Dispose(); Drop(); } base.Dispose(all); }
    private void Drop() { if (ready != null) foreach (var one in ready) one.Dispose(); ready = null; if (frame != null) frame.Dispose(); frame = null; }
    private void Sync()
    {
        bool can = Motion.CanMove(this), go = spinning && can && wheels.Exists(w => w.Fan.Spinning || w.Speed > 1); if (clock.Enabled != go) { clock.Enabled = go; last = Motion.Now; }
        if (!go) foreach (var wheel in wheels) wheel.Speed = 0;
    }

    private void Turn()
    {
        if (!Motion.CanMove(this)) { clock.Stop(); return; }
        double now = Motion.Now, gone = Math.Min(100, now - last); last = now; var area = Area(); bool any = false;
        for (int i = 0; i < wheels.Count; i++)
        {
            // Acelera y frena de a poco, como uno de verdad.
            var wheel = wheels[i]; wheel.Speed += (Pace(wheel.Fan) - wheel.Speed) * Math.Min(1, gone / 500); if (wheel.Speed < 1 && !wheel.Fan.Spinning) { wheel.Speed = 0; continue; }
            any = true; int before = (int)wheel.Place; wheel.Place = (wheel.Place + wheel.Speed * gone / 1000 / (40.0 / Frames)) % Frames; if ((int)wheel.Place != before) Invalidate(Square(i, area));
        }
        if (!any) clock.Stop();
    }

    // Cómo se reparten: ancho y alto de cada lugar, columnas, lado del ventilador y, en 1, con los textos al costado.
    // Se elige lo que deje el ventilador más grande. Con muchos, los textos pasan al costado y entran igual.
    private int[] Area()
    {
        int many = Math.Max(1, wheels.Count), best = 0, columns = 1, beside = 0, across = 1; float k = Zoom;
        for (int c = 1; c <= many; c++)
        {
            int rows = (many + c - 1) / c, under = (int)Math.Min(Width / c - 14 * k, Height / rows - Words * k), next = (int)Math.Min(Width / c - 128 * k, Height / rows - 8 * k);
            if (under > best) { best = under; columns = c; } if (next > beside) { beside = next; across = c; }
        }
        bool side = best < 88 * k && beside > best; if (side) { best = beside; columns = across; }
        best = (int)Math.Max(24 * k, Math.Min(best, (side ? 110 : 210) * k)); int down = (many + columns - 1) / columns; return new[] { Width / columns, Height / down, columns, best, side ? 1 : 0 };
    }
    private const int Words = 80;
    private Rectangle Square(int i, int[] area)
    {
        int columns = area[2], row = i / columns, side = area[3];
        // Con los textos al costado quedan en columnas; si no, los de una última fila incompleta van centrados.
        if (area[4] == 1) return new Rectangle(i % columns * area[0] + (int)(4 * Zoom), row * area[1] + (area[1] - side) / 2, side, side);
        int inRow = Math.Min(columns, wheels.Count - row * columns), start = (Width - inRow * area[0]) / 2;
        return new Rectangle(start + i % columns * area[0] + (area[0] - side) / 2, row * area[1] + Math.Max(0, (area[1] - side - (int)(Words * Zoom)) / 2), side, side);
    }

    private static Bitmap Sheet()
    {
        if (looked) return sheet; looked = true; string file = Folder == null ? null : Path.Combine(Folder, "Turbina.png");
        using (Stream data = file != null ? File.OpenRead(file) : System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("Icono.Turbina.png")) if (data != null) using (var full = new Bitmap(data)) sheet = new Bitmap(full);
        return sheet;
    }

    // Los cuadros y el marco en el tamaño y el color de ahora: se pintan una vez y después solo se copian.
    private void Prepare(int side, Color page)
    {
        if (ready != null && readySide == side && readyHue == Hue && readyPage == page) return;
        var from = Sheet(); if (from == null) return; Drop(); readySide = side; readyHue = Hue; readyPage = page; ready = new Bitmap[Frames]; int cell = from.Width / Across, blade = Blade(side); float boost = 1.25f; Color tint = Motion.Mix(Hue, Color.White, 0.25f);
        using (var dye = new System.Drawing.Imaging.ImageAttributes())
        {
            dye.SetWrapMode(WrapMode.TileFlipXY);
            dye.SetColorMatrix(new System.Drawing.Imaging.ColorMatrix(new[] { new[] { tint.R / 255f * boost, 0, 0, 0, 0 }, new[] { 0, tint.G / 255f * boost, 0, 0, 0 }, new[] { 0, 0, tint.B / 255f * boost, 0, 0 }, new float[] { 0, 0, 0, 1, 0 }, new float[] { 0, 0, 0, 0, 1 } }));
            for (int i = 0; i < Frames; i++)
            {
                // Primero su celda sola: achicando la hoja entera se metería el borde del cuadro vecino.
                ready[i] = new Bitmap(blade, blade, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
                using (var one = from.Clone(new Rectangle(i % Across * cell, i / Across * cell, cell, cell), System.Drawing.Imaging.PixelFormat.Format32bppPArgb)) using (var g = Graphics.FromImage(ready[i])) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.DrawImage(one, new Rectangle(0, 0, blade, blade), 0, 0, cell, cell, GraphicsUnit.Pixel, dye); }
            }
        }
        // El marco de un ventilador de gabinete, con sus cuatro tornillos.
        frame = new Bitmap(side, side, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(frame))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias; float s = side; Color body = Motion.Mix(page, Hue, 0.24f), rim = Motion.Mix(page, Hue, 0.55f);
            using (var path = Shapes.Rounded(new RectangleF(1, 1, s - 3, s - 3), s * 0.13f)) { using (var brush = new LinearGradientBrush(new RectangleF(0, 0, s, s), Motion.Mix(page, Hue, 0.32f), Motion.Mix(page, Hue, 0.15f), 50f)) g.FillPath(brush, path); using (var pen = new Pen(rim, Math.Max(1, s * 0.012f))) g.DrawPath(pen, path); }
            using (var hole = new SolidBrush(Motion.Mix(page, Color.Black, page.GetBrightness() < 0.5f ? 0.35f : 0.10f))) g.FillEllipse(hole, s * 0.045f, s * 0.045f, s * 0.91f, s * 0.91f); using (var pen = new Pen(rim, Math.Max(1, s * 0.014f))) g.DrawEllipse(pen, s * 0.045f, s * 0.045f, s * 0.91f, s * 0.91f);
            foreach (float x in new[] { 0.085f, 0.915f }) foreach (float y in new[] { 0.085f, 0.915f }) using (var brush = new SolidBrush(rim)) g.FillEllipse(brush, s * (x - 0.026f), s * (y - 0.026f), s * 0.052f, s * 0.052f);
        }
    }
    private static int Blade(int side) { return Math.Max(8, (int)(side * 0.87f)); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics; float k = Zoom; Color page = Parent != null ? Parent.BackColor : BackColor; g.Clear(page);
        if (wheels.Count == 0) { TextRenderer.DrawText(g, EmptyText, Font, ClientRectangle, MutedColor, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix); return; }
        var area = Area(); Prepare(area[3], page); var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding | TextFormatFlags.EndEllipsis;
        for (int i = 0; i < wheels.Count; i++)
        {
            var wheel = wheels[i]; var box = Square(i, area); int inset = (box.Width - Blade(box.Width)) / 2;
            if (ready != null && e.ClipRectangle.IntersectsWith(box)) { g.DrawImageUnscaled(frame, box.X, box.Y); g.DrawImageUnscaled(ready[Math.Min(Frames - 1, (int)wheel.Place)], box.X + inset, box.Y + inset); }
            bool next = area[4] == 1, low = next && area[1] < 62 * k; var words = next ? new Rectangle(box.Right + (int)(10 * k), i / area[2] * area[1], area[0] - box.Width - (int)(18 * k), area[1]) : new Rectangle(box.X + box.Width / 2 - area[0] / 2 + 2, box.Bottom + (int)(4 * k), area[0] - 4, (int)((Words - 4) * k)); if (!e.ClipRectangle.IntersectsWith(words)) continue;
            var fan = wheel.Fan; bool alarm = !fan.Spinning && fan.Board; string speed = fan.Rpm < 0 && fan.Percent < 0 ? "—" : wheel.Number.Now.ToString("0") + (fan.Rpm >= 0 ? " rpm" : " %"), state = State(fan) + Fixed(fan);
            Font small = SmallFont ?? Font, big = next ? StrongFont ?? Font : ValueFont ?? Font; if (TextRenderer.MeasureText("8888 rpm", big, Size.Empty, TextFormatFlags.NoPadding).Width > words.Width) big = StrongFont ?? Font;
            var place = next ? flags & ~TextFormatFlags.HorizontalCenter : flags; int bigHigh = (int)((next ? 22 : 34) * k), nameHigh = (int)(19 * k), top = next ? words.Y + (words.Height - nameHigh - bigHigh - (low ? 0 : (int)(20 * k))) / 2 : words.Y;
            TextRenderer.DrawText(g, fan.Name, small, new Rectangle(words.X, top, words.Width, nameHigh), MutedColor, place); TextRenderer.DrawText(g, speed, big, new Rectangle(words.X, top + nameHigh, words.Width, bigHigh), low && alarm ? WarnColor : ForeColor, place); if (low) continue;
            // Si el porcentaje no entra, alcanza con decir si gira.
            g.SmoothingMode = SmoothingMode.AntiAlias; int dot = (int)(7 * k), gap = dot + (int)(6 * k), wide = TextRenderer.MeasureText(state, small, Size.Empty, TextFormatFlags.NoPadding).Width + 2; if (wide > words.Width - gap) { state = Idioma.T(fan.Spinning ? "Girando" : "Parado"); wide = Math.Min(words.Width - gap, TextRenderer.MeasureText(state, small, Size.Empty, TextFormatFlags.NoPadding).Width + 2); }
            int left = next ? words.X : words.X + (words.Width - wide - gap) / 2, y = top + nameHigh + bigHigh;
            using (var brush = new SolidBrush(alarm ? WarnColor : fan.Spinning ? Hue : MutedColor)) g.FillEllipse(brush, left, y + (20 * k - dot) / 2, dot, dot); TextRenderer.DrawText(g, state, small, new Rectangle(left + gap, y, wide, (int)(20 * k)), alarm ? WarnColor : MutedColor, flags & ~TextFormatFlags.HorizontalCenter);
        }
    }
}

// Si algo anda bien o hay que mirarlo: un signo, un título y la explicación. El color nunca va solo.
public class PerfHealth : Control
{
    private string level = "Midiendo", title = "", text = ""; private readonly MotionValue change;
    public Font TitleFont; public float Zoom = 1; public Color MutedColor = Color.Gray, GoodColor = Color.SeaGreen, WarnColor = Color.Orange, BadColor = Color.Firebrick;
    public string Level { get { return level; } }
    public PerfHealth() { change = new MotionValue(this) { Pace = 30 }; change.Play(1f, 1f, 1); SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); AccessibleRole = AccessibleRole.StaticText; }
    // state: Bien, Revisar, Problema, Nada o Midiendo.
    public void Show(string state, string heading, string words) { if (state == level && heading == title && words == text) return; bool other = state != level; level = state; title = heading ?? ""; text = words ?? ""; AccessibleName = title + ". " + text; if (other) change.Play(0f, 1f, 450); Invalidate(); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics; float k = Zoom; Color page = Parent != null ? Parent.BackColor : BackColor; g.Clear(page); g.SmoothingMode = SmoothingMode.AntiAlias;
        Color tone = level == "Bien" ? GoodColor : level == "Revisar" ? WarnColor : level == "Problema" ? BadColor : MutedColor; float side = 46 * k, x = 3 * k, y = 4 * k, m = side / 2, grow = 0.7f + 0.3f * change.Now;
        using (var soft = new SolidBrush(Motion.Mix(page, tone, 0.18f))) g.FillEllipse(soft, x, y, side, side); GraphicsState kept = g.Save(); g.TranslateTransform(x + m, y + m); g.ScaleTransform(grow, grow);
        using (var pen = new Pen(tone, 3.4f * k) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
        {
            if (level == "Bien") g.DrawLines(pen, new[] { new PointF(-9 * k, 0.5f * k), new PointF(-3 * k, 7 * k), new PointF(9 * k, -6 * k) });
            else if (level == "Revisar") { g.DrawLine(pen, 0, -9 * k, 0, 2 * k); g.DrawLine(pen, 0, 9 * k, 0, 9.1f * k); }
            else if (level == "Problema") { g.DrawLine(pen, -7 * k, -7 * k, 7 * k, 7 * k); g.DrawLine(pen, 7 * k, -7 * k, -7 * k, 7 * k); }
            else for (int i = -1; i <= 1; i++) g.DrawLine(pen, i * 8 * k, 0, i * 8 * k, 0.1f);
        }
        g.Restore(kept); int left = (int)(62 * k), wide = Math.Max(1, Width - left - (int)(4 * k)); var flags = TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding | TextFormatFlags.WordBreak; Font strong = TitleFont ?? Font;
        int high = TextRenderer.MeasureText(title, strong, new Size(wide, 0), flags).Height; TextRenderer.DrawText(g, title, strong, new Rectangle(left, (int)(2 * k), wide, high), ForeColor, flags);
        TextRenderer.DrawText(g, text, Font, new Rectangle(left, (int)(6 * k) + high, wide, Math.Max(1, Height - high - (int)(6 * k))), MutedColor, flags | TextFormatFlags.EndEllipsis);
    }
}

// Los dibujos del tutorial para conectar los ventiladores del gabinete. Todo se dibuja en un lienzo de 420 x 300 y se escala.
public class FanGuide : Control
{
    public const int Steps = 7;
    private int step; private double at; private readonly System.Diagnostics.Stopwatch watch = System.Diagnostics.Stopwatch.StartNew();
    private readonly System.Windows.Forms.Timer clock = new System.Windows.Forms.Timer { Interval = 33 };
    public float Zoom = 1; public Font SmallFont, StrongFont; public Color MutedColor = Color.Gray, LineColor = Color.Gainsboro, GoodColor = Color.SeaGreen, WarnColor = Color.Orange, BadColor = Color.Firebrick, PowerColor = Color.DarkOrange;
    private readonly string[] Names = { Idioma.T("Módulo"), Idioma.T("Fuente"), Idioma.T("Placa madre"), "", Idioma.T("Gabinete") };
    public int Step { get { return step; } set { step = Math.Max(0, Math.Min(Steps - 1, value)); watch.Restart(); at = 0; Sync(); Invalidate(); } }
    public bool Moving { get { return clock.Enabled; } }

    public FanGuide()
    {
        clock.Tick += delegate { at = watch.Elapsed.TotalSeconds; Invalidate(); };
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); AccessibleRole = AccessibleRole.Graphic;
    }
    private void Sync() { clock.Enabled = Visible && IsHandleCreated && !Motion.Off; }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Sync(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Sync(); }
    protected override void Dispose(bool disposing) { if (disposing) clock.Dispose(); base.Dispose(disposing); }

    // Cuánto falta para que el enchufe entre: baja, se queda puesto y vuelve a empezar. Sin animaciones queda casi adentro.
    private float Gap() { if (!clock.Enabled) return 0.35f; double t = at % 3.2; if (t > 1.3) return t > 2.9 ? (float)((t - 2.9) / 0.3) : 0; double p = t / 1.3; return (float)(1 - p * p * (3 - 2 * p)); }
    private float Angle(double speed) { return clock.Enabled ? (float)(at * speed % 360) : 12; }

    private void Box(Graphics g, float x, float y, float w, float h, float r, Color fill, Color line) { using (var path = Shapes.Rounded(new RectangleF(x, y, w, h), r)) { using (var b = new SolidBrush(fill)) g.FillPath(b, path); using (var p = new Pen(line, 1.6f)) g.DrawPath(p, path); } }
    private void Words(Graphics g, string text, float x, float y, Color color, bool strong) { Font font = strong ? StrongFont ?? Font : SmallFont ?? Font; using (var format = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) using (var brush = new SolidBrush(color)) { GraphicsState kept = g.Save(); g.TranslateTransform(x, y); float back = 1 / scale; g.ScaleTransform(back, back); g.DrawString(text, font, brush, 0, 0, format); g.Restore(kept); } }
    private float scale = 1;

    private void Fan(Graphics g, float x, float y, float r, float turn)
    {
        Color page = Under(); Box(g, x - r, y - r, 2 * r, 2 * r, r * 0.2f, Motion.Mix(page, ForeColor, 0.1f), Motion.Mix(page, ForeColor, 0.42f));
        using (var hole = new SolidBrush(page)) g.FillEllipse(hole, x - r * 0.88f, y - r * 0.88f, r * 1.76f, r * 1.76f);
        GraphicsState kept = g.Save(); g.TranslateTransform(x, y); g.RotateTransform(turn);
        using (var blade = new SolidBrush(GoodColor)) for (int i = 0; i < 7; i++) { using (var path = new GraphicsPath()) { path.AddBezier(0, 0, r * 0.1f, -r * 0.5f, r * 0.3f, -r * 0.7f, r * 0.5f, -r * 0.62f); path.AddBezier(r * 0.5f, -r * 0.62f, r * 0.5f, -r * 0.4f, r * 0.3f, -r * 0.15f, 0, 0); g.FillPath(blade, path); } g.RotateTransform(360f / 7); }
        g.Restore(kept); using (var hub = new SolidBrush(Motion.Mix(page, ForeColor, 0.6f))) g.FillEllipse(hub, x - r * 0.2f, y - r * 0.2f, r * 0.4f, r * 0.4f);
    }
    // Un cable, con puntos que lo recorren para que se vea hacia dónde va.
    private void Cable(Graphics g, Color color, bool flow, PointF a, PointF b, PointF c, PointF d)
    {
        using (var pen = new Pen(Color.FromArgb(70, color), 7) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawBezier(pen, a, b, c, d); using (var pen = new Pen(color, 3) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawBezier(pen, a, b, c, d);
        if (!flow) return; using (var dot = new SolidBrush(ForeColor)) for (int i = 0; i < 3; i++) { double t = ((clock.Enabled ? at * 0.45 : 0.15) + i / 3.0) % 1, s = 1 - t; float x = (float)(s * s * s * a.X + 3 * s * s * t * b.X + 3 * s * t * t * c.X + t * t * t * d.X), y = (float)(s * s * s * a.Y + 3 * s * s * t * b.Y + 3 * s * t * t * c.Y + t * t * t * d.Y); g.FillEllipse(dot, x - 3, y - 3, 6, 6); }
    }
    // El conector de la placa: las patitas y, atrás, la lengüeta que guía el enchufe. missing: el lugar sin patita.
    private void Header(Graphics g, float x, float y, float u, int pins, int missing, Color color)
    {
        Color page = Under(), steel = Motion.Mix(page, Color.Goldenrod, 0.85f); float w = u * pins; Box(g, x - w / 2, y, w, u * 0.9f, 3, Motion.Mix(page, color, 0.35f), color); if (missing == -1) Box(g, x - w / 2 + u * 0.25f, y - u * 0.95f, u * 1.9f, u * 0.95f, 2, Motion.Mix(page, color, 0.2f), color);
        using (var pen = new Pen(steel, u * 0.16f)) for (int i = 0; i < pins; i++) if (i != missing) g.DrawLine(pen, x - w / 2 + (i + 0.5f) * u, y - u * 0.8f, x - w / 2 + (i + 0.5f) * u, y);
    }
    private void Plug(Graphics g, float x, float y, float u, int holes, int blind, Color cable)
    {
        Color page = Under(); float w = u * holes; Box(g, x - w / 2, y, w, u * 1.3f, 3, Motion.Mix(page, ForeColor, 0.75f), ForeColor);
        using (var hole = new SolidBrush(page)) for (int i = 0; i < holes; i++) if (i != blind) g.FillRectangle(hole, x - w / 2 + (i + 0.32f) * u, y + u * 0.45f, u * 0.36f, u * 0.85f);
        using (var pen = new Pen(cable, u * 0.24f) { StartCap = LineCap.Round }) for (int i = 0; i < holes; i++) if (i != blind) g.DrawLine(pen, x - w / 2 + (i + 0.5f) * u, y - u * 1.6f, x - w / 2 + (i + 0.5f) * u, y);
    }
    private void Arrow(Graphics g, float x, float y, Color color) { using (var pen = new Pen(color, 4) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round }) { g.DrawLine(pen, x, y - 16, x, y + 14); g.DrawLines(pen, new[] { new PointF(x - 9, y + 5), new PointF(x, y + 14), new PointF(x + 9, y + 5) }); } }
    private void Sign(Graphics g, float x, float y, bool good) { using (var back = new SolidBrush(good ? GoodColor : BadColor)) g.FillEllipse(back, x - 14, y - 14, 28, 28); using (var pen = new Pen(Color.White, 3.6f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round }) if (good) g.DrawLines(pen, new[] { new PointF(x - 6, y), new PointF(x - 2, y + 5), new PointF(x + 7, y - 5) }); else { g.DrawLine(pen, x - 5, y - 5, x + 5, y + 5); g.DrawLine(pen, x + 5, y - 5, x - 5, y + 5); } }
    private void Hub(Graphics g, float x, float y, float w, float h)
    {
        Color page = Under(); Box(g, x, y, w, h, 7, Motion.Mix(page, ForeColor, 0.16f), Motion.Mix(page, ForeColor, 0.6f)); int many = 5; float room = w / many;
        for (int i = 0; i < many; i++) Box(g, x + i * room + room * 0.2f, y + h * 0.18f, room * 0.6f, h * 0.24f, 2, page, Motion.Mix(page, ForeColor, 0.6f)); Words(g, Names[0], x + w / 2, y + h * 0.7f, ForeColor, true);
    }
    private void Supply(Graphics g, float x, float y, float w, float h) { Color page = Under(); Box(g, x, y, w, h, 6, Motion.Mix(page, PowerColor, 0.2f), PowerColor); Words(g, Names[1], x + w / 2, y + h / 2, ForeColor, true); }
    private void Mother(Graphics g, float x, float y, float w, float h)
    {
        Color page = Under(), line = Motion.Mix(page, GoodColor, 0.7f); Box(g, x, y, w, h, 7, Motion.Mix(page, GoodColor, 0.13f), line); Box(g, x + w * 0.24f, y + h * 0.2f, w * 0.34f, w * 0.34f, 4, Motion.Mix(page, ForeColor, 0.2f), Motion.Mix(page, ForeColor, 0.5f));
        for (int i = 0; i < 2; i++) Box(g, x + w * (0.72f + 0.12f * i), y + h * 0.14f, w * 0.06f, h * 0.42f, 2, Motion.Mix(page, ForeColor, 0.25f), Motion.Mix(page, ForeColor, 0.45f)); Box(g, x + w * 0.12f, y + h * 0.66f, w * 0.6f, h * 0.05f, 2, Motion.Mix(page, ForeColor, 0.25f), Motion.Mix(page, ForeColor, 0.45f));
    }
    private Color Under() { return Parent != null ? Motion.Mix(Parent.BackColor, ForeColor, 0.035f) : BackColor; }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics; g.Clear(Parent != null ? Parent.BackColor : BackColor); g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        Color page = Under(); using (var path = Shapes.Rounded(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), 12 * Zoom)) using (var b = new SolidBrush(page)) g.FillPath(b, path);
        scale = Math.Min(Width / 420f, Height / 300f); if (scale <= 0) return; g.TranslateTransform((Width - 420 * scale) / 2, (Height - 300 * scale) / 2); g.ScaleTransform(scale, scale); float gap = Gap(); Color signal = GoodColor, plain = Motion.Mix(page, ForeColor, 0.6f);
        if (step == 0)
        {
            // Todo junto: los ventiladores van al módulo, y del módulo salen un cable a la fuente y otro a la placa madre.
            for (int i = 0; i < 3; i++) Cable(g, plain, true, new PointF(76, 56 + 84 * i), new PointF(120, 56 + 84 * i), new PointF(120, 140), new PointF(160, 132 + 8 * i));
            Cable(g, PowerColor, true, new PointF(215, 240), new PointF(215, 215), new PointF(205, 200), new PointF(205, 172)); Mother(g, 284, 34, 118, 172); Cable(g, signal, true, new PointF(246, 140), new PointF(276, 140), new PointF(290, 188), new PointF(318, 188));
            for (int i = 0; i < 3; i++) Fan(g, 48, 56 + 84 * i, 32, Angle(170)); Hub(g, 158, 108, 90, 66); Supply(g, 170, 240, 90, 40); Words(g, Names[2], 343, 222, ForeColor, true); Header(g, 322, 186, 8, 4, -1, signal);
        }
        else if (step == 1)
        {
            // La llave de la fuente en O y el cable de la pared afuera.
            Box(g, 40, 62, 200, 176, 12, Motion.Mix(page, ForeColor, 0.12f), plain); Words(g, Names[1], 140, 86, ForeColor, true); Box(g, 64, 116, 54, 84, 8, page, plain); Box(g, 70, 156, 42, 38, 5, Motion.Mix(page, BadColor, 0.75f), BadColor); using (var pen = new Pen(Color.White, 3.4f)) g.DrawEllipse(pen, 84, 168, 14, 14); using (var pen = new Pen(MutedColor, 3.4f)) g.DrawLine(pen, 91, 128, 91, 144);
            Box(g, 144, 128, 74, 58, 8, page, plain); using (var pin = new SolidBrush(plain)) { g.FillRectangle(pin, 160, 146, 7, 22); g.FillRectangle(pin, 177, 140, 7, 22); g.FillRectangle(pin, 194, 146, 7, 22); }
            float off = 26 + 44 * (1 - gap); Box(g, 226 + off, 132, 58, 50, 8, Motion.Mix(page, ForeColor, 0.75f), ForeColor); using (var pen = new Pen(ForeColor, 8) { StartCap = LineCap.Round }) g.DrawBezier(pen, 284 + off, 157, 330 + off, 157, 330, 250, 420, 262); Sign(g, 258 + off, 108, false);
        }
        else if (step == 2)
        {
            for (int i = 0; i < 3; i++) { float x = 90 + 120 * i, y = 150 - 34 * (i == 2 ? gap : 0); Cable(g, plain, false, new PointF(x, 92), new PointF(x, 110), new PointF(x, 112), new PointF(x, y)); Fan(g, x, 56, 40, i == 2 ? 12 : Angle(150)); }
            Hub(g, 50, 184, 320, 84); for (int i = 0; i < 3; i++) Plug(g, 90 + 120 * i, 172 - 34 * (i == 2 ? gap : 0), 11, 4, -1, plain); Arrow(g, 374, 150, signal);
        }
        else if (step == 3)
        {
            Supply(g, 30, 30, 130, 78); Cable(g, PowerColor, true, new PointF(160, 70), new PointF(250, 70), new PointF(250, 90), new PointF(250, 132 - 34 * gap)); Hub(g, 110, 196, 280, 80);
            // El conector SATA de corriente: chato, ancho y con forma de L.
            Box(g, 198, 172, 104, 26, 4, Motion.Mix(page, PowerColor, 0.3f), PowerColor); using (var pin = new SolidBrush(Color.Goldenrod)) for (int i = 0; i < 15; i++) g.FillRectangle(pin, 206 + i * 6, 162, 3, 12);
            float y = 130 - 34 * gap; Box(g, 194, y, 112, 30, 4, Motion.Mix(page, ForeColor, 0.78f), ForeColor); Words(g, "SATA", 250, y + 15, page, true); Arrow(g, 336, 140, PowerColor);
        }
        else if (step == 4)
        {
            Mother(g, 22, 30, 170, 240); Header(g, 62, 46, 9, 4, -1, BadColor); Words(g, "CPU_FAN", 64, 65, BadColor, false); Sign(g, 112, 52, false);
            Header(g, 62, 238, 9, 4, -1, signal); Words(g, "SYS_FAN", 130, 240, signal, true); using (var pen = new Pen(Color.FromArgb(150, signal), 2) { DashStyle = DashStyle.Dash }) { g.DrawEllipse(pen, 34, 212, 56, 52); g.DrawLine(pen, 86, 225, 213, 190); }
            Box(g, 214, 30, 186, 240, 12, page, signal); Header(g, 307, 204, 28, 4, -1, signal); Plug(g, 307, 144 - 46 * gap, 28, 4, -1, plain); Arrow(g, 382, 130, signal); Words(g, "SYS_FAN / CHA_FAN", 307, 250, ForeColor, true);
        }
        else if (step == 5)
        {
            for (int i = 0; i < 2; i++)
            {
                float x = 20 + 196 * i; Color tone = i == 0 ? GoodColor : BadColor; Box(g, x, 24, 184, 252, 12, page, tone); Header(g, x + 92, 176, 28, 4, i == 0 ? 2 : -2, tone);
                Plug(g, x + 92, 108 - (i == 0 ? 30 * gap : 26), 28, 4, 2, i == 0 ? GoodColor : plain); Words(g, i == 0 ? "5V · ARGB" : "12V · RGB", x + 92, 224, ForeColor, true); Words(g, Idioma.T(i == 0 ? "3 pines" : "4 pines"), x + 92, 250, MutedColor, false); Sign(g, x + 160, 48, i == 0);
            }
        }
        else
        {
            Fan(g, 118, 150, 84, Angle(240)); Box(g, 232, 70, 164, 118, 10, Motion.Mix(page, ForeColor, 0.1f), plain); Box(g, 242, 80, 144, 98, 4, page, Motion.Mix(page, ForeColor, 0.2f)); Fan(g, 274, 129, 22, Angle(240)); Words(g, Names[4], 340, 112, MutedColor, false); Words(g, "940 rpm", 340, 136, ForeColor, true);
            using (var stand = new SolidBrush(plain)) { g.FillRectangle(stand, 306, 188, 16, 22); g.FillRectangle(stand, 280, 210, 68, 6); } Sign(g, 388, 72, true);
        }
    }
}

// El último minuto de la pieza elegida, en grande: se desliza con cada lectura. Con el mouse encima dice el valor exacto de ese momento.
public class PerfChart : Control
{
    private double[] first = new double[0], second = new double[0], cores = new double[0], oldCores = new double[0]; private string[] names = new string[0], facts = new string[0]; private string heading = "", detail = "", unit = "%"; private int hover = -1;
    private readonly MotionValue slide, reveal, ceiling;
    public Font HeadingFont, SmallFont, StrongFont; public float Zoom = 1; public Color Hue = Color.Teal, MutedColor = Color.Gray, LineColor = Color.Gainsboro, TrackColor = Color.Gainsboro; public string EmptyText = "";

    public PerfChart()
    {
        slide = new MotionValue(this); reveal = new MotionValue(this); ceiling = new MotionValue(this); reveal.Play(1f, 1f, 1); ceiling.Play(100f, 100f, 1); slide.Pace = 30; slide.Changed = delegate { Invalidate(Moving()); };
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); AccessibleRole = AccessibleRole.Chart;
    }

    public void SetTexts(string title, string text, string[] labels, string[] values) { heading = title ?? ""; detail = text ?? ""; names = labels ?? new string[0]; facts = values ?? new string[0]; var said = new List<string> { heading, detail }; for (int i = 0; i < names.Length; i++) said.Add(names[i] + ": " + facts[i]); AccessibleName = string.Join("; ", said.ToArray()); Invalidate(); }

    // two: solo la red, que tiene lo que baja y lo que sube. top: el tope del gráfico.
    public void Show(double[] one, double[] two, double top, string measure, double[] load, bool fresh, bool switched)
    {
        first = one ?? new double[0]; second = two ?? new double[0]; unit = measure; if (first.Length < 2 || switched) hover = -1;
        var next = load ?? new double[0]; oldCores = !switched && cores.Length == next.Length ? cores : new double[next.Length]; cores = next;
        if (switched) { reveal.Play(0f, 1f, 800); ceiling.Play((float)top, (float)top, 1); slide.Play(0f, 0f, 1); }
        else { ceiling.Go((float)top, 500); if (fresh && first.Length > 1) slide.Play(1f, 0f, 700); }
        Invalidate();
    }

    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) reveal.Play(0f, 1f, 900); }
    protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); var plot = Plot(); int at = -1; if (plot.Contains(e.Location) && first.Length > 1) at = Math.Max(0, Math.Min(PerfMonitor.Length - 1, (int)Math.Round((plot.Right - e.X) / (plot.Width / (PerfMonitor.Length - 1))))); if (at >= first.Length) at = -1; if (at != hover) { hover = at; Invalidate(); } }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover = -1; Invalidate(); }

    private bool HasCores { get { return cores.Length > 0 && Height > 250 * Zoom; } }
    private RectangleF Plot() { float k = Zoom, top = 56 * k, bottom = 70 * k + (HasCores ? 44 * k : 0); return new RectangleF(2 * k, top, Math.Max(1, Width - 4 * k), Math.Max(1, Height - top - bottom)); }

    // Lo que cambia con cada cuadro: la línea y los núcleos.
    private Rectangle Moving() { var plot = Plot(); int top = (int)(plot.Top - 9 * Zoom); return new Rectangle(0, top, Width, Math.Max(1, (int)(Height - 42 * Zoom) - top)); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics; float k = Zoom; Color back = Parent != null ? Parent.BackColor : BackColor; g.Clear(back); g.SmoothingMode = SmoothingMode.AntiAlias; bool whole = !Moving().Contains(e.ClipRectangle);
        Font small = SmallFont ?? Font; var flags = TextFormatFlags.NoPrefix | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding; var plot = Plot();
        if (whole)
        {
            int legend = second.Length > 0 ? Legend(g, small, flags, k) : 0;
            TextRenderer.DrawText(g, heading, HeadingFont ?? Font, new Rectangle(0, 0, Width - legend, (int)(26 * k)), ForeColor, flags);
            TextRenderer.DrawText(g, detail, small, new Rectangle(0, (int)(25 * k), Width - legend, (int)(20 * k)), MutedColor, flags);
        }
        double top = Math.Max(1e-9, ceiling.Now);
        using (var grid = new Pen(LineColor, 1)) for (int i = 0; i <= 4; i++) { float y = plot.Bottom - plot.Height * i / 4; if (i % 2 == 0 || plot.Height > 110 * k) g.DrawLine(grid, plot.Left, y, plot.Right, y); }
        if (first.Length < 2) TextRenderer.DrawText(g, EmptyText, Font, Rectangle.Round(plot), MutedColor, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
        else
        {
            GraphicsState kept = g.Save(); float from = plot.Right - plot.Width * reveal.Now; g.SetClip(new RectangleF(from, plot.Top - 8 * k, plot.Right - from + 8 * k, plot.Height + 9 * k));
            using (var line = PerfPaint.Curve(first, plot, top, slide.Now, 0.35f + 0.65f * reveal.Now, PerfMonitor.Length)) PerfPaint.Area(g, line, plot, Hue, 2 * k, true);
            if (second.Length > 1) using (var line = PerfPaint.Curve(second, plot, top, slide.Now, 0.35f + 0.65f * reveal.Now, PerfMonitor.Length)) using (var pen = new Pen(MutedColor, 1.8f * k) { DashStyle = DashStyle.Dash, LineJoin = LineJoin.Round }) g.DrawPath(pen, line);
            g.Restore(kept);
            // El tope va sobre el gráfico, con el fondo detrás, para que la línea no lo tape.
            Scale(g, small, PerfPaint.Text(ceiling.Target, unit), plot.Top, plot, back, flags, k);
            int at = hover >= 0 && hover < first.Length ? hover : 0; float step = plot.Width / (PerfMonitor.Length - 1), x = plot.Right - at * step - 5 * k * (at == 0 ? 1 : 0), dotY = plot.Bottom - (float)Math.Min(1, first[first.Length - 1 - at] / top) * plot.Height;
            if (reveal.Now >= 1)
            {
                if (hover >= 0) using (var guide = new Pen(MutedColor, 1) { DashStyle = DashStyle.Dot }) g.DrawLine(guide, x, plot.Top, x, plot.Bottom);
                // Un latido con cada lectura.
                else if (slide.Now > 0) { float r = (5 + 11 * (1 - slide.Now)) * k; using (var halo = new SolidBrush(Color.FromArgb((int)(90 * slide.Now), Hue))) g.FillEllipse(halo, x - r, dotY - r, 2 * r, 2 * r); }
                float d = 4.5f * k; using (var ringed = new SolidBrush(back)) g.FillEllipse(ringed, x - d - 2 * k, dotY - d - 2 * k, 2 * d + 4 * k, 2 * d + 4 * k); using (var dot = new SolidBrush(Hue)) g.FillEllipse(dot, x - d, dotY - d, 2 * d, 2 * d);
                if (hover >= 0) Tip(g, small, at, x, plot, back, k);
            }
        }
        int under = (int)(plot.Bottom + 3 * k);
        TextRenderer.DrawText(g, Idioma.T("Hace 1 minuto"), small, new Rectangle((int)plot.Left, under, Width / 2, (int)(18 * k)), MutedColor, flags); TextRenderer.DrawText(g, Idioma.T("Ahora"), small, new Rectangle(Width / 2, under, (int)plot.Right - Width / 2, (int)(18 * k)), MutedColor, flags | TextFormatFlags.Right);
        if (HasCores) DrawCores(g, plot.Bottom + 28 * k, plot, k);
        if (whole) DrawFacts(g, small, flags, k);
    }

    private void Scale(Graphics g, Font font, string text, float y, RectangleF plot, Color back, TextFormatFlags flags, float k)
    {
        Size size = TextRenderer.MeasureText(text, font, Size.Empty, TextFormatFlags.NoPadding); var box = new Rectangle((int)plot.Left, (int)(y + 3 * k), size.Width + (int)(8 * k), size.Height);
        using (var brush = new SolidBrush(Color.FromArgb(190, back))) g.FillRectangle(brush, box); box.X += (int)(2 * k); TextRenderer.DrawText(g, text, font, box, MutedColor, flags);
    }

    private int Legend(Graphics g, Font font, TextFormatFlags flags, float k)
    {
        string down = Idioma.T("Descarga"), up = Idioma.T("Subida"); int a = TextRenderer.MeasureText(down, font, Size.Empty, TextFormatFlags.NoPadding).Width, b = TextRenderer.MeasureText(up, font, Size.Empty, TextFormatFlags.NoPadding).Width, mark = (int)(18 * k), gap = (int)(6 * k), x = Width - a - b - 2 * mark - 5 * gap, high = (int)(26 * k);
        using (var pen = new Pen(Hue, 2.5f * k)) g.DrawLine(pen, x, high / 2, x + mark, high / 2); TextRenderer.DrawText(g, down, font, new Rectangle(x + mark + gap, 0, a + 4, high), ForeColor, flags); int next = x + mark + 3 * gap + a;
        using (var pen = new Pen(MutedColor, 1.8f * k) { DashStyle = DashStyle.Dash }) g.DrawLine(pen, next, high / 2, next + mark, high / 2); TextRenderer.DrawText(g, up, font, new Rectangle(next + mark + gap, 0, b + 4, high), ForeColor, flags);
        return Width - x + 2 * gap;
    }

    private void Tip(Graphics g, Font font, int at, float x, RectangleF plot, Color back, float k)
    {
        string text = PerfPaint.Text(first[first.Length - 1 - at], unit); if (second.Length > at) text = Idioma.T("Descarga") + " " + text + " · " + Idioma.T("Subida") + " " + PerfPaint.Text(second[second.Length - 1 - at], unit);
        text += " · " + (at == 0 ? Idioma.T("Ahora") : string.Format(Idioma.T("hace {0} s"), at)); Size size = TextRenderer.MeasureText(text, font, Size.Empty, TextFormatFlags.NoPadding);
        var box = new RectangleF(0, plot.Top + 6 * k, size.Width + 20 * k, size.Height + 10 * k); box.X = Math.Max(plot.Left, Math.Min(plot.Right - box.Width, x - box.Width / 2));
        using (var path = Shapes.Rounded(box, 6 * k)) using (var fill = new SolidBrush(back)) using (var pen = new Pen(Hue, k)) { g.FillPath(fill, path); g.DrawPath(pen, path); }
        TextRenderer.DrawText(g, text, font, Rectangle.Round(box), ForeColor, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
    }

    // Una barrita por núcleo, que sube y baja con su trabajo.
    private void DrawCores(Graphics g, float y, RectangleF plot, float k)
    {
        float gap = (cores.Length > 24 ? 2 : 4) * k, wide = (plot.Width - gap * (cores.Length - 1)) / cores.Length, high = 32 * k; if (wide < 1) return; float moved = 1 - slide.Now;
        for (int i = 0; i < cores.Length; i++)
        {
            float load = (float)(oldCores[i] + (cores[i] - oldCores[i]) * moved) / 100 * reveal.Now, x = plot.Left + i * (wide + gap); var cell = new RectangleF(x, y, wide, high);
            using (var path = Shapes.Rounded(cell, Math.Min(4 * k, wide / 2))) using (var track = new SolidBrush(TrackColor)) using (var fill = new SolidBrush(Hue)) { g.FillPath(track, path); GraphicsState kept = g.Save(); g.SetClip(path); g.FillRectangle(fill, x, y + high * (1 - load), wide, high * load); g.Restore(kept); }
        }
    }

    private void DrawFacts(Graphics g, Font small, TextFormatFlags flags, float k)
    {
        if (names.Length == 0) return; float y = Height - 40 * k, wide = Width / (float)names.Length;
        for (int i = 0; i < names.Length; i++) { int x = (int)(i * wide), room = (int)(wide - 8 * k); TextRenderer.DrawText(g, names[i], small, new Rectangle(x, (int)y, room, (int)(18 * k)), MutedColor, flags); TextRenderer.DrawText(g, facts[i], StrongFont ?? Font, new Rectangle(x, (int)(y + 17 * k), room, (int)(22 * k)), ForeColor, flags); }
    }
}

// Los programas que más usan la pieza elegida. Al cambiar de puesto, cada renglón viaja hasta el nuevo.
public class PerfRows : Control
{
    private sealed class Row { public string Name, Text; public float Share, FromShare, FromPlace; }
    private List<Row> rows = new List<Row>(); private readonly MotionValue move;
    public Font SmallFont; public float Zoom = 1; public Color Hue = Color.Teal, MutedColor = Color.Gray, TrackColor = Color.Gainsboro; public string EmptyText = "";
    public int Count { get { return rows.Count; } }

    public PerfRows() { move = new MotionValue(this) { Pace = 30 }; move.Play(1f, 1f, 1); SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); AccessibleRole = AccessibleRole.List; }

    // shares: de 0 a 1. fresh en falso: se cambió de pieza y las barras arrancan de cero.
    public void SetRows(string[] names, string[] texts, double[] shares, bool fresh)
    {
        float part = move.Now; var next = new List<Row>(); var said = new List<string>();
        for (int i = 0; i < names.Length; i++)
        {
            int was = fresh ? rows.FindIndex(r => r.Name == names[i]) : -1; var old = was < 0 ? null : rows[was];
            next.Add(new Row { Name = names[i], Text = texts[i], Share = (float)Math.Max(0, Math.Min(1, shares[i])), FromShare = old == null ? 0 : old.FromShare + (old.Share - old.FromShare) * part, FromPlace = old == null ? names.Length : old.FromPlace + (was - old.FromPlace) * part }); said.Add(names[i] + ": " + texts[i]);
        }
        bool same = fresh && next.Count == rows.Count; for (int i = 0; same && i < next.Count; i++) same = next[i].Name == rows[i].Name && next[i].Text == rows[i].Text; if (same) return;
        rows = next; AccessibleName = said.Count == 0 ? EmptyText : string.Join("; ", said.ToArray()); move.Play(0f, 1f, 600); Invalidate();
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) { foreach (var row in rows) row.FromShare = 0; move.Play(0f, 1f, 800); } }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics; float k = Zoom; g.Clear(Parent != null ? Parent.BackColor : BackColor);
        if (rows.Count == 0) { TextRenderer.DrawText(g, EmptyText, Font, ClientRectangle, MutedColor, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix); return; }
        g.SmoothingMode = SmoothingMode.AntiAlias; var flags = TextFormatFlags.NoPrefix | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
        float high = 28 * k; int name = (int)(Width * 0.36f), text = (int)(86 * k); float left = name + 12 * k, wide = Math.Max(1, Width - left - text - 12 * k);
        for (int i = rows.Count - 1; i >= 0; i--)
        {
            var row = rows[i]; float y = (row.FromPlace + (i - row.FromPlace) * move.Now) * high, share = row.FromShare + (row.Share - row.FromShare) * move.Now; if (y > Height) continue;
            TextRenderer.DrawText(g, row.Name, Font, new Rectangle((int)(3 * k), (int)y, name, (int)high), ForeColor, flags); TextRenderer.DrawText(g, row.Text, SmallFont ?? Font, new Rectangle(Width - text, (int)y, text, (int)high), ForeColor, flags | TextFormatFlags.Right);
            var track = new RectangleF(left, y + high / 2 - 4 * k, wide, 8 * k); using (var path = Shapes.Rounded(track, 4 * k)) using (var brush = new SolidBrush(TrackColor)) g.FillPath(brush, path);
            if (share <= 0) continue; var bar = new RectangleF(left, track.Y, Math.Max(8 * k, wide * share), track.Height);
            using (var path = Shapes.Rounded(bar, 4 * k)) using (var brush = new LinearGradientBrush(new RectangleF(bar.X - 1, bar.Y, bar.Width + 2, bar.Height), Motion.Mix(Hue, Parent != null ? Parent.BackColor : BackColor, 0.45f), Hue, LinearGradientMode.Horizontal)) g.FillPath(brush, path);
        }
    }
}

// ---------------------------------------------------------------- Gráficos

// Una sola serie: línea (espacio libre en el tiempo) o barras (liberado por mes).
// Al pasar el mouse muestra el valor exacto.
public class HistoryChart : Control
{
    private double[] values = new double[0];
    private string[] labels = new string[0];
    private string[] details = new string[0];
    private double[] positions = new double[0];
    private int hover = -1;
    private readonly MotionValue grow;
    // Las barras crecen y la línea se dibuja de izquierda a derecha, al abrir la página y con datos nuevos.
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) grow.Play(0f, 1f, 650); }

    public bool Bars { get; set; }
    public string EmptyText { get; set; }
    public Color LineColor { get; set; }
    public Color MutedColor { get; set; }
    public Color AccentColor { get; set; }
    public Font SmallFont { get; set; }

    public HistoryChart()
    {
        grow = new MotionValue(this); grow.Play(1f, 1f, 1);
        EmptyText = "";
        LineColor = Color.Gainsboro; MutedColor = Color.Gray; AccentColor = Color.SeaGreen;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
    }

    // labels: texto del eje; details: texto al pasar el mouse; positions: de 0 a 1 en el eje horizontal (solo línea).
    public void SetData(double[] newValues, string[] newLabels, string[] newDetails, double[] newPositions)
    {
        values = newValues ?? new double[0];
        labels = newLabels ?? new string[0];
        details = Array.ConvertAll(newDetails ?? new string[0], one => Idioma.T(one));
        positions = newPositions ?? new double[0];
        hover = -1;
        AccessibleName = string.Join("; ", details.Length > 60 ? new string[0] : details);
        Invalidate();
    }

    public static string FormatBytes(double bytes)
    {
        string[] units = { "B", "KB", "MB", "GB", "TB" };
        int unit = 0;
        while (bytes >= 1024 && unit < units.Length - 1) { bytes /= 1024; unit++; }
        return bytes.ToString(bytes >= 100 || bytes == Math.Floor(bytes) ? "N0" : "N1") + " " + units[unit];
    }

    // Un paso redondo en la unidad en la que se lee el valor (1, 2, 5, 10… GB).
    private static double NiceStep(double range, int lines)
    {
        double raw = Math.Max(range, 1) / lines, unit = 1;
        while (raw / unit >= 1024) unit *= 1024;
        double scaled = raw / unit, power = Math.Pow(10, Math.Floor(Math.Log10(Math.Max(scaled, 1))));
        foreach (double nice in new double[] { 1, 2, 5, 10 })
            if (scaled <= nice * power) return nice * power * unit;
        return 10 * power * unit;
    }

    private RectangleF Plot()
    {
        float left = Font.Height * 4.2f, bottom = Font.Height * 1.7f;
        return new RectangleF(left, Font.Height * 1.4f, Math.Max(1, Width - left - Font.Height), Math.Max(1, Height - bottom - Font.Height * 1.4f));
    }

    private float XOf(int index, RectangleF plot)
    {
        if (Bars) return plot.Left + plot.Width * (index + 0.5f) / values.Length;
        return plot.Left + plot.Width * (float)(index < positions.Length ? positions[index] : 0);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        Color back = Parent != null ? Parent.BackColor : BackColor;
        g.Clear(back);
        Font small = SmallFont ?? Font;
        double top = 0;
        foreach (double v in values) top = Math.Max(top, v);
        if (values.Length < (Bars ? 1 : 2) || (Bars && top <= 0))
        {
            TextRenderer.DrawText(g, EmptyText, Font, ClientRectangle, MutedColor,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak);
            return;
        }
        RectangleF plot = Plot();
        double low = 0;
        if (!Bars)
        {
            // Una línea puede empezar en otro valor: lo que importa es cómo cambia.
            low = double.MaxValue;
            foreach (double v in values) low = Math.Min(low, v);
            double room = Math.Max((top - low) * 0.15, top * 0.02);
            low = Math.Max(0, low - room); top += room;
        }
        // En un gráfico bajo entran menos renglones: si no, los números del eje se pisan.
        double step = NiceStep(top - low, Math.Max(1, Math.Min(4, (int)(plot.Height / (small.Height * 1.5f)) - 1)));
        low = Math.Floor(low / step) * step;
        top = Math.Ceiling(top / step) * step;
        using (var grid = new Pen(LineColor, 1))
            for (double v = low; v <= top + step / 2; v += step)
            {
                float y = plot.Bottom - (float)((v - low) / (top - low)) * plot.Height;
                g.DrawLine(grid, plot.Left, y, plot.Right, y);
                TextRenderer.DrawText(g, FormatBytes(v), small, new Rectangle(0, (int)y - small.Height / 2, (int)plot.Left - 8, small.Height + 2),
                    MutedColor, TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            }

        g.SmoothingMode = SmoothingMode.AntiAlias;
        int lastRight = int.MinValue;
        if (Bars)
        {
            float slot = plot.Width / values.Length, width = Math.Min(slot * 0.55f, Font.Height * 2.4f);
            for (int i = 0; i < values.Length; i++)
            {
                float height = (float)(values[i] / top) * plot.Height * grow.Now, x = XOf(i, plot);
                if (height >= 1)
                {
                    var bar = new RectangleF(x - width / 2, plot.Bottom - height, width, height);
                    float radius = Math.Min(4f, height / 2);
                    Color color = hover >= 0 && hover != i ? Color.FromArgb(140, AccentColor) : AccentColor;
                    using (var brush = new SolidBrush(color))
                    using (var path = Shapes.Rounded(new RectangleF(bar.X, bar.Y, bar.Width, bar.Height), radius))
                    {
                        g.FillPath(brush, path);
                        if (height > radius * 2) g.FillRectangle(brush, bar.X, bar.Bottom - radius, bar.Width, radius);
                    }
                }
                string text = FormatBytes(values[i]);
                Size size = TextRenderer.MeasureText(text, small);
                TextRenderer.DrawText(g, text, small, new Point((int)(x - size.Width / 2f), (int)(plot.Bottom - height - size.Height - 1)), values[i] > 0 ? ForeColor : MutedColor);
            }
        }
        else
        {
            var points = new PointF[values.Length];
            for (int i = 0; i < values.Length; i++)
                points[i] = new PointF(XOf(i, plot), plot.Bottom - (float)((values[i] - low) / (top - low)) * plot.Height);
            if (grow.Now < 1f) g.SetClip(new RectangleF(0, 0, plot.Left + (plot.Width + 8) * grow.Now, Height));
            using (var pen = new Pen(AccentColor, 2f) { LineJoin = LineJoin.Round }) g.DrawLines(pen, points);
            int mark = hover >= 0 ? hover : values.Length - 1;
            if (hover >= 0)
                using (var guide = new Pen(MutedColor, 1) { DashStyle = DashStyle.Dot }) g.DrawLine(guide, points[mark].X, plot.Top, points[mark].X, plot.Bottom);
            using (var ring = new SolidBrush(back)) g.FillEllipse(ring, points[mark].X - 6, points[mark].Y - 6, 12, 12);
            using (var dot = new SolidBrush(AccentColor)) g.FillEllipse(dot, points[mark].X - 4, points[mark].Y - 4, 8, 8);
            g.ResetClip();
        }
        for (int i = 0; i < labels.Length && i < values.Length; i++)
        {
            if (string.IsNullOrEmpty(labels[i])) continue;
            Size size = TextRenderer.MeasureText(labels[i], small);
            int x = (int)Math.Max(plot.Left - 4, Math.Min(plot.Right - size.Width + 4, XOf(i, plot) - size.Width / 2f));
            if (x < lastRight + 6) continue;
            TextRenderer.DrawText(g, labels[i], small, new Point(x, (int)plot.Bottom + 6), MutedColor);
            lastRight = x + size.Width;
        }
        if (hover >= 0 && hover < details.Length)
        {
            Size size = TextRenderer.MeasureText(details[hover], small);
            int x = (int)Math.Max(plot.Left, Math.Min(plot.Right - size.Width - 12, XOf(hover, plot) - size.Width / 2f - 6));
            var box = new Rectangle(x, 0, size.Width + 12, size.Height + 6);
            using (var fill = new SolidBrush(back)) g.FillRectangle(fill, box);
            using (var border = new Pen(LineColor)) g.DrawRectangle(border, box);
            TextRenderer.DrawText(g, details[hover], small, new Point(box.X + 6, box.Y + 3), ForeColor);
        }
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        int best = -1;
        float distance = float.MaxValue;
        RectangleF plot = Plot();
        if (e.X >= plot.Left - 10)
            for (int i = 0; i < values.Length; i++)
            {
                float d = Math.Abs(XOf(i, plot) - e.X);
                if (d < distance) { distance = d; best = i; }
            }
        if (best != hover) { hover = best; Invalidate(); }
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover = -1; Invalidate(); }
}

// ---------------------------------------------------------------- Mapa del disco

public sealed class TreeMapItem
{
    public string Key { get; set; }
    public string Label { get; set; }
    public string Detail { get; set; }
    public long Value { get; set; }
    public bool Folder { get; set; }
    internal RectangleF Area;
}

// Rectángulos proporcionales al tamaño. Lo muy chico se junta en uno solo, que no se puede elegir.
public class TreeMap : Control
{
    private List<TreeMapItem> items = new List<TreeMapItem>();
    private TreeMapItem hover, selected;
    private readonly ToolTip tip = new ToolTip();

    public string EmptyText { get; set; }
    public Color AccentColor { get; set; }
    public Color MutedColor { get; set; }
    public Font SmallFont { get; set; }
    public event EventHandler SelectionChanged;
    public event EventHandler ItemActivate;

    public TreeMap()
    {
        EmptyText = ""; AccentColor = Color.SeaGreen; MutedColor = Color.Gray;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw |
                 ControlStyles.UserPaint | ControlStyles.Selectable, true);
        TabStop = true;
        AccessibleRole = AccessibleRole.List;
        AccessibleName = Idioma.T("Mapa del disco");
    }

    public string SelectedKey { get { return selected == null ? null : selected.Key; } }
    public TreeMapItem[] Items { get { return items.ToArray(); } }
    public RectangleF AreaOf(int index) { return items[index].Area; }

    // Menos del 0,3 % del total, o más allá de max, va a «Otros».
    public void SetItems(TreeMapItem[] values, int max)
    {
        var sorted = new List<TreeMapItem>();
        double total = 0;
        foreach (TreeMapItem item in values ?? new TreeMapItem[0]) if (item.Value > 0) { sorted.Add(item); total += item.Value; }
        sorted.Sort((a, b) => b.Value.CompareTo(a.Value));
        items = new List<TreeMapItem>();
        long rest = 0; int count = 0;
        foreach (TreeMapItem item in sorted)
        {
            if (items.Count < max && item.Value >= total * 0.003) items.Add(item);
            else { rest += item.Value; count++; }
        }
        if (count > 0) items.Add(new TreeMapItem { Label = Idioma.T("Otros") + " (" + count + ")", Detail = HistoryChart.FormatBytes(rest), Value = rest });
        hover = selected = null;
        tip.SetToolTip(this, null);
        Arrange();
        Invalidate();
    }

    protected override void OnSizeChanged(EventArgs e) { Arrange(); base.OnSizeChanged(e); }

    // Reparto «squarified»: cada tira suma rectángulos mientras queden más parecidos a un cuadrado.
    private void Arrange()
    {
        var space = new RectangleF(0, 0, Width, Height);
        double left = 0;
        foreach (TreeMapItem item in items) { left += item.Value; item.Area = RectangleF.Empty; }
        int start = 0;
        while (start < items.Count && space.Width >= 1 && space.Height >= 1 && left > 0)
        {
            double scale = (double)space.Width * space.Height / left, side = Math.Min(space.Width, space.Height);
            double sum = 0, worst = double.MaxValue;
            int end = start;
            while (end < items.Count)
            {
                double next = sum + items[end].Value * scale;
                double big = items[start].Value * scale, small = items[end].Value * scale;
                double ratio = Math.Max(side * side * big / (next * next), next * next / (side * side * small));
                if (ratio > worst) break;
                worst = ratio; sum = next; end++;
            }
            bool wide = space.Width >= space.Height;
            float thick = (float)(sum / side), offset = 0;
            for (int i = start; i < end; i++)
            {
                float length = (float)(items[i].Value * scale / sum * side);
                items[i].Area = wide ? new RectangleF(space.X, space.Y + offset, thick, length) : new RectangleF(space.X + offset, space.Y, length, thick);
                offset += length;
                left -= items[i].Value;
            }
            space = wide ? new RectangleF(space.X + thick, space.Y, space.Width - thick, space.Height)
                         : new RectangleF(space.X, space.Y + thick, space.Width, space.Height - thick);
            start = end;
        }
    }

    private static Color Blend(Color a, Color b, double part)
    {
        return Color.FromArgb((int)(a.R + (b.R - a.R) * part), (int)(a.G + (b.G - a.G) * part), (int)(a.B + (b.B - a.B) * part));
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(BackColor);
        if (items.Count == 0)
        {
            TextRenderer.DrawText(g, EmptyText, Font, ClientRectangle, MutedColor,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak);
            return;
        }
        Font small = SmallFont ?? Font;
        double top = Math.Max(1, items[0].Value);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        foreach (TreeMapItem item in items)
        {
            var box = new RectangleF(item.Area.X + 1, item.Area.Y + 1, item.Area.Width - 3, item.Area.Height - 3);
            if (box.Width < 1 || box.Height < 1) continue;
            Color fill = item.Folder ? Blend(BackColor, AccentColor, 0.14 + 0.24 * Math.Sqrt(item.Value / top)) : Blend(BackColor, MutedColor, 0.18);
            if (item == hover && item.Key != null) fill = Blend(fill, ForeColor, 0.10);
            using (var brush = new SolidBrush(fill))
            using (var path = Shapes.Rounded(box, 4))
            {
                g.FillPath(brush, path);
                if (item == selected) using (var pen = new Pen(AccentColor, Focused ? 3 : 2)) g.DrawPath(pen, path);
            }
            int pad = Math.Max(4, Font.Height / 3);
            var text = new Rectangle((int)box.X + pad, (int)box.Y + pad, (int)box.Width - 2 * pad, Font.Height + 2);
            if (text.Width < Font.Height * 2 || box.Height < Font.Height + 2 * pad) continue;
            const TextFormatFlags flags = TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.NoPadding;
            TextRenderer.DrawText(g, item.Label, Font, text, ForeColor, flags);
            if (box.Height < Font.Height + small.Height + 2 * pad + 2) continue;
            text.Offset(0, Font.Height + 2);
            TextRenderer.DrawText(g, item.Detail, small, text, ForeColor, flags);
        }
    }

    private TreeMapItem At(Point point)
    {
        foreach (TreeMapItem item in items) if (item.Area.Contains(point)) return item;
        return null;
    }

    private void Choose(TreeMapItem item)
    {
        if (item != null && item.Key == null) item = null;
        if (item == selected) return;
        selected = item;
        AccessibleDescription = item == null ? null : item.Label + ", " + item.Detail;
        Invalidate();
        if (SelectionChanged != null) SelectionChanged(this, EventArgs.Empty);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        TreeMapItem item = At(e.Location);
        if (item == hover) return;
        hover = item;
        tip.SetToolTip(this, item == null ? null : (item.Key ?? item.Label) + "\n" + item.Detail);
        Invalidate();
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover = null; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { Focus(); Choose(At(e.Location)); base.OnMouseDown(e); }
    protected override void OnMouseDoubleClick(MouseEventArgs e)
    {
        base.OnMouseDoubleClick(e);
        if (e.Button == MouseButtons.Left) Activate();
    }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }

    private void Activate() { if (selected != null && ItemActivate != null) ItemActivate(this, EventArgs.Empty); }

    protected override bool IsInputKey(Keys key)
    {
        return key == Keys.Left || key == Keys.Right || key == Keys.Up || key == Keys.Down || key == Keys.Enter || base.IsInputKey(key);
    }

    // Las flechas recorren de mayor a menor; Enter abre la carpeta.
    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        int step = e.KeyCode == Keys.Right || e.KeyCode == Keys.Down ? 1 : e.KeyCode == Keys.Left || e.KeyCode == Keys.Up ? -1 : 0;
        if (e.KeyCode == Keys.Enter) { e.Handled = true; Activate(); }
        if (step == 0 || items.Count == 0) return;
        e.Handled = true;
        int index = selected == null ? (step > 0 ? 0 : items.Count - 1) : items.IndexOf(selected) + step;
        if (index >= 0 && index < items.Count && items[index].Key != null) Choose(items[index]);
    }

    protected override void Dispose(bool disposing) { if (disposing) tip.Dispose(); base.Dispose(disposing); }
}

// El símbolo de la app: una N con una estela que termina en estrella, dentro de un anillo que se llena. El .ico (Crear-Icono.ps1) y la pantalla de carga salen de acá.
// Las capas (carpeta Icono) están hechas en GIMP; el anillo se dibuja entre medio porque se mueve. Por debajo de 40 píxeles se usa un dibujo propio, más simple.
public static class AppMark
{
    private static Color Mix(Color a, Color b, float t)
    {
        t = Math.Max(0f, Math.Min(1f, t));
        return Color.FromArgb((int)(a.A + (b.A - a.A) * t), (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
    }

    // Cuadrado de esquinas continuas (superelipse): más suave que uno con esquinas redondeadas.
    private static GraphicsPath Squircle(RectangleF box)
    {
        var points = new PointF[240];
        for (int i = 0; i < points.Length; i++)
        {
            double angle = 2 * Math.PI * i / points.Length, c = Math.Cos(angle), s = Math.Sin(angle);
            points[i] = new PointF(
                (float)(box.X + box.Width / 2 + Math.Sign(c) * Math.Pow(Math.Abs(c), 2 / 5.0) * box.Width / 2),
                (float)(box.Y + box.Height / 2 + Math.Sign(s) * Math.Pow(Math.Abs(s), 2 / 5.0) * box.Height / 2));
        }
        var path = new GraphicsPath();
        path.AddPolygon(points);
        return path;
    }

    // Destello de cuatro puntas con lados curvos.
    private static GraphicsPath Spark(float x, float y, float radius)
    {
        float waist = radius * 0.13f;
        var path = new GraphicsPath();
        path.AddBezier(x, y - radius, x + waist * 0.7f, y - waist * 2.2f, x + waist * 2.2f, y - waist * 0.7f, x + radius, y);
        path.AddBezier(x + radius, y, x + waist * 2.2f, y + waist * 0.7f, x + waist * 0.7f, y + waist * 2.2f, x, y + radius);
        path.AddBezier(x, y + radius, x - waist * 0.7f, y + waist * 2.2f, x - waist * 2.2f, y + waist * 0.7f, x - radius, y);
        path.AddBezier(x - radius, y, x - waist * 2.2f, y - waist * 0.7f, x - waist * 0.7f, y - waist * 2.2f, x, y - radius);
        path.CloseFigure();
        return path;
    }

    // La N, la estela y la estrella están dibujadas sobre una grilla de 1254 de lado, centrada en (Cx, Cy).
    private const float Grid = 1254f, Cx = 627f, Cy = 640f, StarX = 1110f, StarY = 370f;

    private static GraphicsPath Shape(Matrix place, Action<GraphicsPath> build)
    {
        var path = new GraphicsPath(FillMode.Winding);
        build(path);
        path.CloseFigure();
        path.Transform(place);
        return path;
    }

    private static void LeftLeg(GraphicsPath p)
    {
        p.AddBezier(287, 308, 291, 294, 301, 287, 316, 287);
        p.AddLine(316, 287, 510, 287);
        p.AddBezier(510, 287, 530, 287, 547, 292, 557, 306);
        p.AddBezier(557, 306, 526, 290, 500, 308, 484, 345);
        p.AddBezier(484, 345, 462, 396, 440, 452, 420, 512);
        p.AddLine(420, 512, 272, 960);
        p.AddLine(272, 960, 55, 1030);
    }

    private static void Fold(GraphicsPath p)
    {
        p.AddBezier(420, 512, 440, 452, 462, 396, 484, 345);
        p.AddBezier(484, 345, 500, 308, 526, 290, 557, 306);
        p.AddLine(557, 306, 712, 567);
        p.AddLine(712, 567, 618, 850);
    }

    private static void RightLeg(GraphicsPath p)
    {
        p.AddBezier(810, 292, 815, 279, 825, 272, 839, 272);
        p.AddLine(839, 272, 1034, 272);
        p.AddBezier(1034, 272, 975, 400, 950, 660, 858, 972);
        p.AddBezier(858, 972, 853, 989, 844, 997, 828, 997);
        p.AddLine(828, 997, 585, 997);
        p.AddBezier(585, 997, 650, 790, 720, 540, 810, 292);
    }

    private static void Trail(GraphicsPath p)
    {
        p.AddBezier(55, 1030, 190, 915, 400, 925, 640, 826);
        p.AddBezier(640, 826, 860, 735, 1030, 600, 1088, 430);
        p.AddLine(1088, 430, 1100, 446);
        p.AddBezier(1100, 446, 1050, 660, 860, 835, 660, 930);
        p.AddBezier(660, 930, 450, 1025, 260, 985, 55, 1030);
    }

    private static readonly Dictionary<string, Bitmap> layers = new Dictionary<string, Bitmap>();

    // Con la app compilada las capas van adentro del .exe; Crear-Icono.ps1 dice en qué carpeta están.
    public static string Folder;

    private static Bitmap Layer(string name, int side)
    {
        lock (layers)
        {
            string key = name + side;
            Bitmap ready;
            if (layers.TryGetValue(key, out ready)) return ready;
            string file = Folder == null ? null : Path.Combine(Folder, name + ".png");
            using (Stream data = file != null ? File.OpenRead(file) : System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("Icono." + name + ".png"))
            {
                if (data == null) return null;
                using (var full = new Bitmap(data))
                {
                    ready = new Bitmap(side, side, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
                    using (Graphics g = Graphics.FromImage(ready))
                    using (var wrap = new System.Drawing.Imaging.ImageAttributes())
                    {
                        wrap.SetWrapMode(WrapMode.TileFlipXY);
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        g.DrawImage(full, new Rectangle(0, 0, side, side), 0, 0, full.Width, full.Height, GraphicsUnit.Pixel, wrap);
                    }
                }
            }
            return layers[key] = ready;
        }
    }

    private static readonly Dictionary<string, Bitmap> placed = new Dictionary<string, Bitmap>();
    private static readonly Dictionary<Bitmap, Rectangle> inks = new Dictionary<Bitmap, Rectangle>();

    // Una capa en su lugar. La pantalla de carga la pide en cada cuadro: se ajusta una sola vez y después se copia tal cual.
    private static void Put(Graphics g, string name, Bitmap picture, RectangleF box)
    {
        Bitmap ready; int x = (int)Math.Floor(box.X) - 2, y = (int)Math.Floor(box.Y) - 2;
        using (Matrix now = g.Transform) if (!now.IsIdentity) { g.DrawImage(picture, box); return; }
        lock (layers)
        {
            string key = name + box.Width + "|" + box.Height + "|" + (box.X - x) + "|" + (box.Y - y);
            if (!placed.TryGetValue(key, out ready))
            {
                ready = new Bitmap((int)Math.Ceiling(box.Width) + 6, (int)Math.Ceiling(box.Height) + 6, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
                using (Graphics f = Graphics.FromImage(ready))
                {
                    f.InterpolationMode = InterpolationMode.HighQualityBicubic; f.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    f.DrawImage(picture, new RectangleF(box.X - x, box.Y - y, box.Width, box.Height));
                }
                placed[key] = ready;
            }
        }
        GraphicsState saved = g.Save();
        g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
        g.DrawImage(ready, new Rectangle(x, y, ready.Width, ready.Height), 0, 0, ready.Width, ready.Height, GraphicsUnit.Pixel);
        g.Restore(saved);
    }

    // Solo la parte pintada de una capa: la estrella ocupa una esquina, y el resto es transparente.
    private static void PutInk(Graphics g, Bitmap picture, RectangleF box)
    {
        Rectangle ink;
        lock (layers)
            if (!inks.TryGetValue(picture, out ink))
            {
                int left = picture.Width, top = picture.Height, right = -1, bottom = -1;
                for (int y = 0; y < picture.Height; y++)
                    for (int x = 0; x < picture.Width; x++)
                        if (picture.GetPixel(x, y).A > 0) { left = Math.Min(left, x); right = Math.Max(right, x); top = Math.Min(top, y); bottom = Math.Max(bottom, y); }
                ink = right < 0 ? Rectangle.Empty : Rectangle.Intersect(Rectangle.FromLTRB(left - 3, top - 3, right + 4, bottom + 4), new Rectangle(0, 0, picture.Width, picture.Height));
                inks[picture] = ink;
            }
        if (ink.IsEmpty) return;
        float kx = box.Width / picture.Width, ky = box.Height / picture.Height;
        // Se recorta el lienzo y no la imagen: recortar la imagen la corría medio punto.
        GraphicsState saved = g.Save();
        g.SetClip(new RectangleF(box.X + ink.X * kx, box.Y + ink.Y * ky, ink.Width * kx, ink.Height * ky), CombineMode.Intersect);
        g.DrawImage(picture, box);
        g.Restore(saved);
    }

    // filled: cuánto del anillo está lleno (0 a 1). pulse: tamaño de la estrella (1 es el normal).
    public static void Draw(Graphics g, RectangleF box, float filled, float pulse)
    {
        GraphicsState saved = g.Save();
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        float size = box.Width;
        int side = (int)Math.Round(size * g.Transform.Elements[0]);
        Bitmap back = size < 40 ? null : Layer("Fondo", side), letter = back == null ? null : Layer("Letra", side), star = back == null ? null : Layer("Estrella", side);
        if (letter == null || star == null) DrawSimple(g, box, pulse);
        else
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            Put(g, "Fondo", back, box);
            // Las capas tienen un margen del 2 % y la N va al 80 %. El anillo pasa justo por la estrella.
            float k = size * 0.96f / Grid * 0.80f, cx = box.X + size / 2, cy = box.Y + size / 2;
            float sx = (StarX - Cx) * k, sy = (StarY - Cy) * k;
            DrawRing(g, cx, cy, (float)Math.Sqrt(sx * sx + sy * sy), size * 0.033f, (float)(Math.Atan2(sy, sx) * 180 / Math.PI), Math.Max(0f, Math.Min(1f, filled)));
            Put(g, "Letra", letter, box);
            // La estrella crece y se achica desde su centro.
            g.TranslateTransform(cx + sx, cy + sy); g.ScaleTransform(pulse, pulse); g.TranslateTransform(-cx - sx, -cy - sy);
            PutInk(g, star, box);
        }
        g.Restore(saved);
    }

    // Entrada animada para la pantalla de carga. t: segundos desde que empezó; desde IntroLength queda igual que Draw.
    // Un cometa recorre la estela de abajo hacia la estrella y va dibujando la N a su paso. Al llegar, la estrella se
    // enciende con un destello y una onda, y recién ahí aparece el anillo que muestra la carga.
    public const float IntroLength = 1.5f;
    private const float CometStart = 0.18f, CometEnd = 0.86f;

    private static float Clamp(float v) { return Math.Max(0f, Math.Min(1f, v)); }
    private static float EaseOut(float v) { v = Clamp(v); return 1 - (1 - v) * (1 - v) * (1 - v); }
    private static float EaseInOut(float v) { v = Clamp(v); return v < 0.5f ? 4 * v * v * v : 1 - (float)Math.Pow(-2 * v + 2, 3) / 2; }
    private static float Back(float v) { v = Clamp(v); const float c = 1.9f; return 1 + (c + 1) * (float)Math.Pow(v - 1, 3) + c * (float)Math.Pow(v - 1, 2); }

    // La línea central de la estela, sobre la grilla: dos curvas y el último tramo hasta la estrella.
    private static PointF TrailPoint(float u)
    {
        u = Clamp(u);
        if (u < 0.5f) return Bezier(new PointF(55, 1030), new PointF(190, 915), new PointF(400, 925), new PointF(640, 826), u * 2);
        if (u < 0.9f) return Bezier(new PointF(640, 826), new PointF(860, 735), new PointF(1030, 600), new PointF(1088, 430), (u - 0.5f) / 0.4f);
        float w = (u - 0.9f) / 0.1f;
        return new PointF(1088 + (StarX - 1088) * w, 430 + (StarY - 430) * w);
    }

    private static PointF Bezier(PointF a, PointF b, PointF c, PointF d, float t)
    {
        float s = 1 - t;
        return new PointF(s * s * s * a.X + 3 * s * s * t * b.X + 3 * s * t * t * c.X + t * t * t * d.X, s * s * s * a.Y + 3 * s * s * t * b.Y + 3 * s * t * t * c.Y + t * t * t * d.Y);
    }

    private static void DrawFaded(Graphics g, Bitmap picture, RectangleF box, float alpha)
    {
        alpha = Clamp(alpha);
        if (alpha <= 0.003f) return;
        if (alpha >= 0.997f) { g.DrawImage(picture, box); return; }
        using (var fade = new System.Drawing.Imaging.ImageAttributes())
        {
            fade.SetColorMatrix(new System.Drawing.Imaging.ColorMatrix { Matrix33 = alpha });
            g.DrawImage(picture, new[] { box.Location, new PointF(box.Right, box.Top), new PointF(box.Left, box.Bottom) }, new RectangleF(0, 0, picture.Width, picture.Height), GraphicsUnit.Pixel, fade);
        }
    }

    public static void DrawIntro(Graphics g, RectangleF box, float filled, float pulse, float t, Color backColor)
    {
        if (t >= IntroLength) { Draw(g, box, filled, pulse); return; }
        float size = box.Width;
        int side = (int)Math.Round(size * g.Transform.Elements[0]);
        Bitmap back = size < 40 ? null : Layer("Fondo", side), letter = back == null ? null : Layer("Letra", side), star = back == null ? null : Layer("Estrella", side);
        if (letter == null || star == null) { Draw(g, box, filled, pulse); return; }
        GraphicsState saved = g.Save();
        g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        float k = size * 0.96f / Grid * 0.80f, cx = box.X + size / 2, cy = box.Y + size / 2;
        Func<PointF, PointF> place = p => new PointF(cx + (p.X - Cx) * k, cy + (p.Y - Cy) * k);
        PointF starAt = place(new PointF(StarX, StarY));
        float comet = EaseInOut((t - CometStart) / (CometEnd - CometStart)), lit = t - CometEnd;

        // 1. Un halo que respira detrás y el fondo que aparece con un pequeño rebote.
        float glow = Clamp(t / 0.35f) * (0.55f + (lit > 0 ? 0.45f * (float)Math.Exp(-lit * 5) : 0)) * (1 - EaseInOut((t - 1.05f) / (IntroLength - 1.05f)));
        using (var halo = new GraphicsPath())
        {
            float r = size * (0.78f + 0.12f * EaseOut(t / 0.6f));
            halo.AddEllipse(cx - r, cy - r, r * 2, r * 2);
            using (var brush = new PathGradientBrush(halo) { CenterColor = Color.FromArgb((int)(90 * glow), 0, 245, 218), SurroundColors = new[] { Color.FromArgb(0, backColor) } })
                g.FillPath(brush, halo);
        }
        float grow = 0.62f + 0.38f * Back(t / 0.45f);
        // Terminado el rebote queda en su lugar, y ahí las capas ya ajustadas se copian tal cual.
        if (Math.Abs(grow - 1) > 0.0005f) { g.TranslateTransform(cx, cy); g.ScaleTransform(grow, grow); g.TranslateTransform(-cx, -cy); }
        if (t / 0.22f >= 0.997f) Put(g, "Fondo", back, box); else DrawFaded(g, back, box, t / 0.22f);

        // 2. La N se va descubriendo en diagonal, detrás del cometa.
        if (comet > 0)
        {
            float d = comet * 2.15f * size - 0.15f * size;
            using (var reveal = new GraphicsPath())
            {
                float x1 = box.Left - size, x2 = box.Right + size, bottom = box.Bottom + 3 * size;
                reveal.AddPolygon(new[] { new PointF(x1, x1 - box.Left + box.Bottom - d), new PointF(x2, x2 - box.Left + box.Bottom - d), new PointF(x2, bottom), new PointF(x1, bottom) });
                Region before = g.Clip;
                g.SetClip(reveal, CombineMode.Intersect);
                Put(g, "Letra", letter, box);
                g.Clip = before;
            }
        }

        // 3. El cometa con su cola de chispas.
        if (comet > 0 && lit < 0.12f)
        {
            float fade = lit > 0 ? 1 - lit / 0.12f : 1;
            for (int i = 14; i >= 0; i--)
            {
                float u = comet - i * 0.018f;
                if (u < 0) continue;
                PointF p = place(TrailPoint(u));
                float r = size * (0.055f - i * 0.0034f), a = fade * (1 - i / 15f);
                using (var spark = new SolidBrush(Color.FromArgb((int)(220 * a), i < 3 ? Color.White : Color.FromArgb(120, 255, 236))))
                    g.FillEllipse(spark, p.X - r, p.Y - r, r * 2, r * 2);
            }
            PointF head = place(TrailPoint(comet));
            using (var core = new GraphicsPath())
            {
                float r = size * 0.16f;
                core.AddEllipse(head.X - r, head.Y - r, r * 2, r * 2);
                using (var brush = new PathGradientBrush(core) { CenterColor = Color.FromArgb((int)(230 * fade), 255, 255, 255), SurroundColors = new[] { Color.FromArgb(0, 0, 245, 218) } })
                    g.FillPath(brush, core);
            }
        }

        // 4. La estrella se enciende: crece con rebote, larga cuatro rayos y una onda.
        if (lit > 0)
        {
            float rays = (float)Math.Exp(-lit * 6f);
            using (var ray = new SolidBrush(Color.FromArgb((int)(200 * rays), 255, 255, 255)))
                for (int i = 0; i < 4; i++)
                {
                    double angle = Math.PI / 4 + i * Math.PI / 2;
                    float len = size * (0.12f + 0.3f * EaseOut(lit / 0.3f)), wide = size * 0.03f * rays;
                    float dx = (float)Math.Cos(angle), dy = (float)Math.Sin(angle);
                    g.FillPolygon(ray, new[] { starAt, new PointF(starAt.X + dx * len * 0.5f - dy * wide, starAt.Y + dy * len * 0.5f + dx * wide), new PointF(starAt.X + dx * len, starAt.Y + dy * len), new PointF(starAt.X + dx * len * 0.5f + dy * wide, starAt.Y + dy * len * 0.5f - dx * wide) });
                }
            float wave = EaseOut(lit / 0.5f), wr = size * 0.55f * wave;
            if (wave < 1)
                using (var ring = new Pen(Color.FromArgb((int)(200 * (1 - wave)), 150, 255, 238), size * 0.03f * (1 - wave) + 0.5f))
                    g.DrawEllipse(ring, starAt.X - wr, starAt.Y - wr, wr * 2, wr * 2);
            float pop = Back(lit / 0.4f) * pulse;
            GraphicsState inner = g.Save();
            g.TranslateTransform(starAt.X, starAt.Y); g.ScaleTransform(pop, pop); g.TranslateTransform(-starAt.X, -starAt.Y);
            PutInk(g, star, box);
            g.Restore(inner);
        }
        g.Restore(saved);

        // 5. El anillo aparece ya encendida la estrella: el dibujo completo, cada vez más visible, encima.
        float settle = Clamp((t - CometEnd - 0.25f) / (IntroLength - CometEnd - 0.25f));
        if (settle > 0)
            using (var full = new Bitmap(Math.Max(1, (int)Math.Ceiling(box.Width * g.Transform.Elements[0])), Math.Max(1, (int)Math.Ceiling(box.Height * g.Transform.Elements[0])), System.Drawing.Imaging.PixelFormat.Format32bppPArgb))
            {
                using (Graphics f = Graphics.FromImage(full))
                {
                    float z = g.Transform.Elements[0];
                    f.ScaleTransform(z, z);
                    Draw(f, new RectangleF(0, 0, box.Width, box.Height), filled, pulse);
                }
                DrawFaded(g, full, box, EaseInOut(settle));
            }
    }

    private static void DrawRing(Graphics g, float cx, float cy, float radius, float width, float first, float filled)
    {
        using (var track = new Pen(Color.FromArgb(34, 170, 255, 240), width))
            g.DrawEllipse(track, cx - radius, cy - radius, radius * 2, radius * 2);
        if (filled <= 0.002f) return;
        Color from = Color.FromArgb(150, 255, 238), to = Color.FromArgb(38, 176, 162);
        int steps = Math.Max(2, (int)(120 * filled));
        float sweep = 360f * filled / steps;
        for (int i = 0; i < steps; i++)
            using (var pen = new Pen(Mix(from, to, (float)i / steps), width))
                g.DrawArc(pen, cx - radius, cy - radius, radius * 2, radius * 2, first + i * sweep, sweep + (i < steps - 1 ? 1.2f : 0f));
        double end = (first + 360 * filled) * Math.PI / 180;
        float ex = cx + (float)Math.Cos(end) * radius, ey = cy + (float)Math.Sin(end) * radius;
        using (var tip = new SolidBrush(to)) g.FillEllipse(tip, ex - width / 2, ey - width / 2, width, width);
    }

    private static void DrawSimple(Graphics g, RectangleF box, float pulse)
    {
        float size = box.Width;
        using (GraphicsPath body = Squircle(box))
        using (var fill = new LinearGradientBrush(RectangleF.Inflate(box, 1, 1), Color.FromArgb(18, 92, 88), Color.FromArgb(6, 8, 26), 60f)) g.FillPath(fill, body);
        float k = size / Grid * 0.98f, left = box.X + size / 2 - Cx * k, top = box.Y + size / 2 - 632f * k;
        using (var place = new Matrix(k, 0, 0, k, left, top))
        using (GraphicsPath leg = Shape(place, LeftLeg), fold = Shape(place, Fold), right = Shape(place, RightLeg), trail = Shape(place, Trail))
        using (GraphicsPath star = Spark(left + StarX * k, top + StarY * k, size * 0.135f * pulse))
        using (var gap = new Pen(Color.FromArgb(8, 24, 38), size * 0.045f) { LineJoin = LineJoin.Round })
        using (var teal = new SolidBrush(Color.FromArgb(0, 245, 218)))
        using (var dim = new SolidBrush(Color.FromArgb(2, 158, 146)))
        using (var white = new SolidBrush(Color.White))
        {
            g.FillPath(dim, fold); g.FillPath(teal, leg); g.FillPath(teal, right);
            g.DrawPath(gap, trail); g.FillPath(white, trail); g.FillPath(white, star);
        }
    }

    public static Bitmap Render(int size, float filled)
    {
        // Se dibuja más grande y se reduce: a 16 píxeles la diferencia se nota.
        int scale = size <= 64 ? 8 : 4;
        using (var big = new Bitmap(size * scale, size * scale, System.Drawing.Imaging.PixelFormat.Format32bppPArgb))
        {
            using (Graphics g = Graphics.FromImage(big))
            {
                g.ScaleTransform(scale, scale);
                Draw(g, new RectangleF(size * 0.02f, size * 0.02f, size * 0.96f, size * 0.96f), filled, 1f);
            }
            var result = new Bitmap(size, size, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(result))
            using (var wrap = new System.Drawing.Imaging.ImageAttributes())
            {
                wrap.SetWrapMode(WrapMode.TileFlipXY);
                g.CompositingMode = CompositingMode.SourceCopy; g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(big, new Rectangle(0, 0, size, size), 0, 0, big.Width, big.Height, GraphicsUnit.Pixel, wrap);
            }
            return result;
        }
    }
}

// Pantalla de carga: un cuadro chico en el centro, con el símbolo llenándose y lo que la app está haciendo. Vive en su
// propio hilo, así se mueve parejo aunque el principal esté armando la ventana.
public static class Splash
{
    private static SplashForm window;
    private static Thread thread;
    private static readonly object gate = new object();
    // Todas las que siguen en pantalla, y si todavía se quiere el cartel: así ninguna queda sin quien la cierre.
    private static readonly List<SplashForm> alive = new List<SplashForm>();
    private static bool wanted;
    // Solo para las pruebas: simula una PC lenta, en la que armar el cartel tarda.
    public static int SlowStart;

    public static bool IsOpen { get { return window != null; } }
    public static int Alive { get { lock (gate) return alive.Count; } }

    // Sin la entrada animada: lo pide quien apagó las animaciones en Ajustes.
    public static bool Calm;

    public static void Open(string version, bool dark, Icon icon)
    {
        var ready = new ManualResetEvent(false);
        lock (gate)
        {
            // Una sola a la vez, aunque la anterior todavía se esté armando.
            if (window != null || (thread != null && thread.IsAlive)) return;
            wanted = true;
            thread = new Thread(() =>
            {
                SplashForm created = null;
                try
                {
                    if (SlowStart > 0) Thread.Sleep(SlowStart);
                    created = new SplashForm(version, dark, icon);
                    var handle = created.Handle;
                    // Se anota recién cuando existe. Antes se anotaba después de esperarla 3 segundos: si tardaba más (la primera
                    // vez después de actualizar, mientras el antivirus revisa el programa nuevo) quedaba sin anotar, nadie la
                    // cerraba y se abría otra. Si ya la pidieron cerrar mientras se armaba, se va sola.
                    bool keep;
                    lock (gate) { alive.Add(created); keep = wanted; if (keep) window = created; }
                    if (!keep) created.Finish();
                    ready.Set();
                    Application.Run(created);
                }
                catch (Exception) { }
                finally
                {
                    ready.Set();
                    lock (gate) { if (created != null) alive.Remove(created); if (window == created) window = null; }
                    if (created != null) created.Dispose();
                }
            });
            thread.SetApartmentState(ApartmentState.STA);
            thread.IsBackground = true;
            thread.Start();
        }
        ready.WaitOne(3000);
    }

    // part: cuánto avanzó el armado de la ventana (0 a 1).
    public static void Report(double part, string text)
    {
        SplashForm target = window;
        if (target != null) target.Report(part, text);
    }

    // El avance del análisis se lee directo de su tabla compartida (Texto y Avance).
    public static void Watch(Hashtable progress)
    {
        SplashForm target = window;
        if (target != null) target.Watched = progress;
    }

    public static void Close()
    {
        SplashForm[] targets;
        lock (gate) { wanted = false; window = null; targets = alive.ToArray(); }
        foreach (SplashForm target in targets) target.Finish();
    }

    public static Bitmap Preview(string version, bool dark, float filled, string text)
    {
        return Preview(version, dark, filled, text, AppMark.IntroLength + 1);
    }

    // moment: segundos de la entrada animada, para ver cada parte.
    public static Bitmap Preview(string version, bool dark, float filled, string text, float moment)
    {
        using (var form = new SplashForm(version, dark, null))
        {
            var picture = new Bitmap(form.ClientSize.Width, form.ClientSize.Height);
            using (Graphics g = Graphics.FromImage(picture)) form.Draw(g, filled, 1f, text, moment);
            return picture;
        }
    }
}

internal sealed class SplashForm : Form
{
    private readonly System.Windows.Forms.Timer clock = new System.Windows.Forms.Timer();
    private readonly System.Diagnostics.Stopwatch watch = System.Diagnostics.Stopwatch.StartNew();
    private readonly Font name, small;
    private readonly string version;
    private readonly bool dark;
    private readonly float scale;
    private double built, shown, last;
    private string stage = Idioma.T("Iniciando…");
    private volatile bool closing;
    private double closingAt, introAt, introClock;
    private readonly bool calm;

    public volatile Hashtable Watched;

    public SplashForm(string version, bool dark, Icon icon)
    {
        this.version = version; this.dark = dark;
        calm = Splash.Calm || Motion.Off || SystemInformation.TerminalServerSession;
        using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) scale = g.DpiX / 96f;
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.Manual;
        Text = "NitroSweep PC Optimizer";
        if (icon != null) Icon = icon;
        BackColor = dark ? Color.FromArgb(24, 32, 36) : Color.White;
        ClientSize = new Size((int)(320 * scale), (int)(292 * scale));
        Rectangle area = Screen.PrimaryScreen.Bounds;
        Location = new Point(area.X + (area.Width - Width) / 2, area.Y + (area.Height - Height) / 2);
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
        name = new Font("Segoe UI Semibold", 14f); small = new Font("Segoe UI", 9f);
        Opacity = 0;
        // Mientras se ve este cartel la app está cargando: dibujar menos seguido le deja el procesador a eso.
        clock.Interval = Sleeper.Weak ? 40 : 15;
        clock.Tick += (sender, args) => { if (!closing && clock.Interval < 30 && introClock >= AppMark.IntroLength) clock.Interval = 30; Step(); };
        clock.Start();
    }

    protected override CreateParams CreateParams
    {
        get { CreateParams p = base.CreateParams; p.ClassStyle |= 0x20000; return p; } // Sombra.
    }

    protected override void OnHandleCreated(EventArgs args)
    {
        base.OnHandleCreated(args);
        WindowAppearance.SetDarkTitleBar(Handle, dark); // También redondea las esquinas.
    }

    public void Report(double part, string text)
    {
        lock (clock) { if (part > built) built = part; if (!string.IsNullOrEmpty(text)) stage = text; }
    }

    public void Finish() { closing = true; }

    private double Target(out string text)
    {
        double part, work = 0;
        lock (clock) { part = built; text = stage; }
        Hashtable progress = Watched;
        if (progress != null)
        {
            object said = progress["Texto"], done = progress["Avance"];
            if (said is string && ((string)said).Length > 0) text = (string)said;
            if (done != null) work = Convert.ToDouble(done);
        }
        return Math.Min(1, part * 0.4 + work * 0.6);
    }

    private void Step()
    {
        double now = watch.Elapsed.TotalSeconds, delta = Math.Min(0.1, now - last);
        last = now;
        string text;
        // Por si nadie la cierra: la ventana de la app aparece a los 15 segundos aunque falte el análisis.
        if (!closing && now > 60) closing = true;
        double target = closing ? 1 : Target(out text);
        // Si la app ya está lista, la entrada no la demora: corre al triple de rápido.
        introClock += delta * (closing ? 3 : 1);
        // Se acerca de a poco al avance real: nunca salta ni vuelve para atrás.
        shown += Math.Max(0, target - shown) * (1 - Math.Exp(-delta * (closing ? 16 : 5)));
        if (closing)
        {
            if (closingAt == 0) closingAt = now;
            if (!calm && introClock < AppMark.IntroLength) { Invalidate(); return; }
            if (introAt == 0) introAt = now;
            double left = 1 - (now - introAt - 0.12) / 0.16;
            if (left <= 0) { clock.Stop(); Close(); return; }
            if (left < 1) Opacity = left;
        }
        else if (Opacity < 1) Opacity = Math.Min(1, now / 0.14);
        Invalidate();
    }

    private static float Ease(double v) { v = Math.Max(0, Math.Min(1, v)); return (float)(1 - Math.Pow(1 - v, 3)); }

    private Color Toward(Color color, float amount)
    {
        return Color.FromArgb((int)(BackColor.R + (color.R - BackColor.R) * amount), (int)(BackColor.G + (color.G - BackColor.G) * amount), (int)(BackColor.B + (color.B - BackColor.B) * amount));
    }

    // Estelas finas que cruzan el fondo en la dirección del logo: la sensación de velocidad. Fijas, para que no salten.
    private static readonly float[][] streaks = { new[] { 0.10f, 0.9f, 0.55f }, new[] { 0.35f, 0.6f, 0.8f }, new[] { 0.62f, 0.25f, 0.65f }, new[] { 0.85f, 0.75f, 0.9f }, new[] { 0.22f, 0.15f, 0.7f }, new[] { 0.5f, 0.95f, 0.6f }, new[] { 0.75f, 0.45f, 0.75f } };

    private void DrawStreaks(Graphics g, float moment)
    {
        float w = ClientSize.Width, h = ClientSize.Height, len = 70 * scale;
        double dx = Math.Cos(-0.6), dy = Math.Sin(-0.6);
        float strength = 0.35f + 0.65f * (float)Math.Exp(-Math.Max(0, moment - 0.9) * 1.5);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        foreach (float[] s in streaks)
        {
            double travel = ((s[0] + moment * s[2] * 0.55) % 1.0) * (w + h) * 1.1 - h * 0.3;
            float x = (float)(travel), y = h * s[1] + (float)(travel * dy / dx * 0.35);
            var from = new PointF(x, y); var to = new PointF(x + (float)(dx * len * s[2]), y + (float)(dy * len * s[2]));
            int alpha = (int)((dark ? 46 : 60) * strength * s[2]);
            using (var brush = new LinearGradientBrush(new PointF(from.X - 1, from.Y), to, Color.FromArgb(0, 0, 200, 180), Color.FromArgb(alpha, 0, 200, 180)))
            using (var pen = new Pen(brush, 1.6f * scale) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                g.DrawLine(pen, from, to);
        }
    }

    public void Draw(Graphics g, float filled, float pulse, string text)
    {
        Draw(g, filled, pulse, text, AppMark.IntroLength + 1);
    }

    public void Draw(Graphics g, float filled, float pulse, string text, float moment)
    {
        g.Clear(BackColor);
        DrawStreaks(g, moment);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        float side = 112 * scale;
        AppMark.DrawIntro(g, new RectangleF((ClientSize.Width - side) / 2, 38 * scale, side, side), filled, pulse, moment, BackColor);
        Color ink = dark ? Color.FromArgb(232, 238, 236) : Color.FromArgb(27, 38, 35), muted = dark ? Color.FromArgb(163, 176, 172) : Color.FromArgb(94, 107, 103);
        const TextFormatFlags center = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;
        int margin = (int)(22 * scale), width = ClientSize.Width - margin * 2;
        // El nombre sube y aparece cuando se enciende la estrella; después el resto, uno tras otro.
        float title = Ease((moment - 0.75) / 0.4), sub = Ease((moment - 0.9) / 0.4), state = Ease((moment - 1.05) / 0.35);
        int lift = (int)((1 - title) * 10 * scale);
        TextRenderer.DrawText(g, "NitroSweep", name, new Rectangle(margin, (int)(166 * scale) + lift, width, (int)(30 * scale)), Toward(ink, title), BackColor, center);
        TextRenderer.DrawText(g, "PC Optimizer · " + version, small, new Rectangle(margin, (int)(195 * scale) + (int)((1 - sub) * 8 * scale), width, (int)(20 * scale)), Toward(muted, sub), BackColor, center);
        TextRenderer.DrawText(g, text, small, new Rectangle(margin, (int)(236 * scale), width, (int)(22 * scale)), Toward(ink, state), BackColor, center);
        using (var line = new Pen(dark ? Color.FromArgb(44, 56, 61) : Color.FromArgb(221, 228, 226)))
            if (Environment.OSVersion.Version.Build < 22000) g.DrawRectangle(line, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
    }

    protected override void OnPaint(PaintEventArgs args)
    {
        string text;
        Target(out text);
        if (closing) text = Idioma.T("Listo");
        float moment = calm ? AppMark.IntroLength + 1 : (float)introClock;
        Draw(args.Graphics, (float)shown, 1f + 0.07f * (float)Math.Sin(watch.Elapsed.TotalSeconds * 3.2), text, moment);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) { clock.Dispose(); name.Dispose(); small.Dispose(); }
        base.Dispose(disposing);
    }
}

// Fotos que .NET no sabe abrir pero Windows sí (HEIC y WebP), con los códecs que ya tiene instalados.
public static class WicPhoto
{
    [ComImport, Guid("cacaf262-9370-4615-a13b-9f5539da4c0a")] private class ImagingFactory { }
    [ComImport, Guid("ec5ec8a9-c395-4314-9c77-54d7a935ff70"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IFactory { IDecoder CreateDecoderFromFilename([MarshalAs(UnmanagedType.LPWStr)] string file, IntPtr vendor, uint access, int options); }
    [ComImport, Guid("9edde9e7-8dee-47ea-99df-e6faf2ed44bf"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDecoder
    {
        void QueryCapability(); void Initialize(); void GetContainerFormat(); void GetDecoderInfo(); void CopyPalette(); void GetMetadataQueryReader();
        void GetPreview(); void GetColorContexts(); void GetThumbnail(); void GetFrameCount(); IFrame GetFrame(uint index);
    }
    [ComImport, Guid("3b16811b-6a43-4ec9-a813-3d930c13b940"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IFrame
    {
        void GetSize(out uint width, out uint height); void GetPixelFormat(out Guid format); void GetResolution(out double x, out double y); void CopyPalette(IntPtr palette);
        void CopyPixels(IntPtr rectangle, uint stride, uint size, IntPtr buffer); IQuery GetMetadataQueryReader();
    }
    [ComImport, Guid("00000120-a8f2-4877-ba0a-fd2b6645fb94"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ISource
    {
        void GetSize(out uint width, out uint height); void GetPixelFormat(out Guid format); void GetResolution(out double x, out double y); void CopyPalette(IntPtr palette);
        void CopyPixels(IntPtr rectangle, uint stride, uint size, IntPtr buffer);
    }
    [ComImport, Guid("30989668-e1c9-4597-b395-458eedb808df"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IQuery { void GetContainerFormat(out Guid format); void GetLocation(uint length, IntPtr text, out uint used); [PreserveSig] int GetMetadataByName([MarshalAs(UnmanagedType.LPWStr)] string name, IntPtr value); }

    [DllImport("windowscodecs.dll", PreserveSig = false)] private static extern void WICConvertBitmapSource(ref Guid format, ISource source, out ISource result);
    [DllImport("ole32.dll")] private static extern int PropVariantClear(IntPtr value);

    public static bool Handles(string path)
    {
        string kind = System.IO.Path.GetExtension(path).ToLowerInvariant();
        return kind == ".heic" || kind == ".heif" || kind == ".webp";
    }

    // Falla si a Windows le falta el códec: quien llama saltea esa foto.
    public static Bitmap Load(string path, PhotoInfo info)
    {
        object factory = new ImagingFactory(); IDecoder decoder = null; IFrame frame = null; ISource pixels = null;
        try
        {
            decoder = ((IFactory)factory).CreateDecoderFromFilename(path, IntPtr.Zero, 0x80000000, 0);
            frame = decoder.GetFrame(0);
            info.Taken = Taken(frame);
            var format = new Guid("6fddc324-4e03-4bfe-b185-3d77768dc90f"); // 32 bits, BGRA
            WICConvertBitmapSource(ref format, (ISource)frame, out pixels);
            uint width, height; pixels.GetSize(out width, out height);
            var bitmap = new Bitmap((int)width, (int)height, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
            try
            {
                var data = bitmap.LockBits(new Rectangle(0, 0, bitmap.Width, bitmap.Height), System.Drawing.Imaging.ImageLockMode.WriteOnly, bitmap.PixelFormat);
                try { pixels.CopyPixels(IntPtr.Zero, (uint)data.Stride, (uint)(data.Stride * data.Height), data.Scan0); }
                finally { bitmap.UnlockBits(data); }
                return bitmap;
            }
            catch { bitmap.Dispose(); throw; }
        }
        finally { foreach (object item in new[] { pixels, frame, decoder, factory }) if (item != null) Marshal.ReleaseComObject(item); }
    }

    // Cuándo se sacó, como lo escribe la cámara: dos fotos de una ráfaga se parecen, pero son dos.
    private static string Taken(IFrame frame)
    {
        IQuery query = null; IntPtr value = Marshal.AllocCoTaskMem(32);
        try
        {
            query = frame.GetMetadataQueryReader();
            foreach (string name in new[] { "/ifd/exif/{ushort=36867}", "/app1/ifd/exif/{ushort=36867}" })
            {
                for (int i = 0; i < 32; i += 8) Marshal.WriteInt64(value, i, 0);
                if (query.GetMetadataByName(name, value) != 0) continue;
                short kind = Marshal.ReadInt16(value);
                string text = kind == 30 ? Marshal.PtrToStringAnsi(Marshal.ReadIntPtr(value, 8)) : kind == 31 ? Marshal.PtrToStringUni(Marshal.ReadIntPtr(value, 8)) : "";
                PropVariantClear(value);
                if (!string.IsNullOrEmpty(text)) return text.Trim('\0', ' ').Replace('\t', ' ');
            }
        }
        catch (Exception) { }  // Sin datos de la cámara.
        finally { Marshal.FreeCoTaskMem(value); if (query != null) Marshal.ReleaseComObject(query); }
        return "";
    }
}

// ---------------------------------------------------------------- Motor en C#: las partes del análisis que en PowerShell más tardaban

// Solo leen y devuelven datos. Qué se puede tocar lo siguen decidiendo las reglas de Motor.ps1 (Test-SafePath, Test-PersonalPath).
public static class Engine
{
    // --- Accesos directos

    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] private class ShellLink { }

    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellLink
    {
        [PreserveSig] int GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] System.Text.StringBuilder file, int size, IntPtr data, uint flags);
    }

    [ComImport, Guid("0000010b-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IPersistFile
    {
        void GetClassID(out Guid id);
        [PreserveSig] int IsDirty();
        [PreserveSig] int Load([MarshalAs(UnmanagedType.LPWStr)] string file, uint mode);
    }

    public sealed class Shortcut { public string Path, Name, Target; }

    // Abrir un acceso directo cuesta casi 1 ms y casi nunca cambian: mientras el archivo sea el mismo, se recuerda adónde lleva.
    private static readonly Dictionary<string, KeyValuePair<string, string>> targets = new Dictionary<string, KeyValuePair<string, string>>(StringComparer.OrdinalIgnoreCase);

    private static string KnownTarget(FileInfo file)
    {
        string mark = file.LastWriteTimeUtc.Ticks + "|" + file.CreationTimeUtc.Ticks + "|" + file.Length;
        KeyValuePair<string, string> known;
        lock (targets) { if (targets.TryGetValue(file.FullName, out known) && known.Key == mark) return known.Value; }
        string target = TargetOf(file.FullName);
        // Lo que no se pudo leer se vuelve a probar la próxima vez.
        if (target != null) lock (targets) { if (targets.Count > 5000) targets.Clear(); targets[file.FullName] = new KeyValuePair<string, string>(mark, target); }
        return target;
    }

    // Los accesos directos de una carpeta y de las que tiene adentro. Los que no se pueden leer no están.
    public static List<Shortcut> Shortcuts(string root)
    {
        var found = new List<Shortcut>();
        var pending = new Stack<string>();
        pending.Push(root);
        while (pending.Count > 0)
        {
            string folder = pending.Pop();
            FileInfo[] files; string[] children;
            try { files = new DirectoryInfo(folder).GetFiles("*.lnk"); children = Directory.GetDirectories(folder); }
            catch (Exception) { continue; }
            foreach (FileInfo file in files)
            {
                string target = KnownTarget(file);
                if (target != null) found.Add(new Shortcut { Path = file.FullName, Name = System.IO.Path.GetFileNameWithoutExtension(file.Name), Target = target });
            }
            for (int i = children.Length - 1; i >= 0; i--)
            {
                try { if ((File.GetAttributes(children[i]) & FileAttributes.ReparsePoint) == 0) pending.Push(children[i]); } catch (Exception) { }
            }
        }
        return found;
    }

    public static string TargetOf(string file)
    {
        object link = null;
        try
        {
            link = new ShellLink();
            if (((IPersistFile)link).Load(file, 0) != 0) return null;
            var text = new System.Text.StringBuilder(1024);
            return ((IShellLink)link).GetPath(text, text.Capacity, IntPtr.Zero, 0) == 0 ? text.ToString() : "";
        }
        catch (Exception) { return null; }
        finally { if (link != null) Marshal.ReleaseComObject(link); }
    }

    // --- Aplicaciones del menú Inicio: lo mismo que Get-StartApps

    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItem
    {
        [PreserveSig] int BindToHandler(IntPtr context, [MarshalAs(UnmanagedType.LPStruct)] Guid handler, [MarshalAs(UnmanagedType.LPStruct)] Guid id, [MarshalAs(UnmanagedType.Interface)] out IEnumShellItems items);
        [PreserveSig] int GetParent(out IShellItem parent);
        [PreserveSig] int GetDisplayName(uint kind, out IntPtr name);
    }

    [ComImport, Guid("70629033-e363-4a28-a567-0db78006e6d7"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IEnumShellItems { [PreserveSig] int Next(uint count, out IShellItem item, out uint fetched); }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SHCreateItemFromParsingName(string path, IntPtr context, [MarshalAs(UnmanagedType.LPStruct)] Guid id, [MarshalAs(UnmanagedType.Interface)] out IShellItem item);

    public sealed class StartEntry { public string Name, AppID; }

    private static string NameOf(IShellItem item, uint kind)
    {
        IntPtr text;
        if (item.GetDisplayName(kind, out text) != 0 || text == IntPtr.Zero) return "";
        try { return Marshal.PtrToStringUni(text); } finally { Marshal.FreeCoTaskMem(text); }
    }

    // Vacío si Windows no la dio: ahí se usa Get-StartApps.
    public static StartEntry[] StartEntries()
    {
        var found = new List<StartEntry>();
        IShellItem folder = null; IEnumShellItems items = null;
        try
        {
            if (SHCreateItemFromParsingName("shell:AppsFolder", IntPtr.Zero, typeof(IShellItem).GUID, out folder) != 0) return found.ToArray();
            if (folder.BindToHandler(IntPtr.Zero, new Guid("94f60519-2850-4924-aa5a-d15e84868039"), typeof(IEnumShellItems).GUID, out items) != 0) return found.ToArray();
            IShellItem item; uint fetched;
            while (items.Next(1, out item, out fetched) == 0 && fetched == 1)
            {
                try
                {
                    string id = NameOf(item, 0x80018001);
                    if (id.Length > 0) found.Add(new StartEntry { Name = NameOf(item, 0), AppID = id });
                }
                finally { Marshal.ReleaseComObject(item); }
            }
        }
        catch (Exception) { found.Clear(); }
        finally { if (items != null) Marshal.ReleaseComObject(items); if (folder != null) Marshal.ReleaseComObject(folder); }
        // Por nombre, como las da Windows: de una familia con varias, vale la primera.
        found.Sort((a, b) => { int by = string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase); return by != 0 ? by : string.CompareOrdinal(a.AppID, b.AppID); });
        return found.ToArray();
    }

    // --- Uso de cada aplicación

    // Los programas abiertos, cada uno una vez.
    public static string[] Running()
    {
        var found = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var process in System.Diagnostics.Process.GetProcesses())
            using (process) { string path = GameBooster.PathOf(process.Id); if (path.Length > 0) found.Add(path); }
        var list = new string[found.Count]; found.CopyTo(list); return list;
    }

    public static bool AnyInside(string[] paths, string prefix)
    {
        foreach (string path in paths) if (path != null && path.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }

    private static readonly System.Text.RegularExpressions.Regex notUse = new System.Text.RegularExpressions.Regex(
        @"(unins\w*|uninstall\w*|desinstalar|setup|update\w*|maintenancetool)\.exe$", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
    private static readonly System.Text.RegularExpressions.Regex storeKey = new System.Text.RegularExpressions.Regex(
        @"_[a-z0-9]{13}!", System.Text.RegularExpressions.RegexOptions.IgnoreCase);

    // Qué registros de uso son de esta aplicación. «starts» dice, por identificador del menú Inicio, el nombre reducido de cada una.
    public static int[] UsesOf(string[] keys, string prefix, string[] family, string[] programs, string package, string token, Hashtable starts)
    {
        var found = new List<int>();
        for (int i = 0; i < keys.Length; i++)
        {
            string key = keys[i];
            bool mine = false;
            if (key.Length > 3 && key[1] == ':')
            {
                if (family != null && family.Length == 2)
                    mine = key.IndexOf(family[0], StringComparison.OrdinalIgnoreCase) > 0 && key.IndexOf(family[1], StringComparison.OrdinalIgnoreCase) > 0;
                else if (!string.IsNullOrEmpty(prefix) && key.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) mine = !notUse.IsMatch(key);
                else if (programs != null) foreach (string program in programs) if (string.Equals(program, key, StringComparison.OrdinalIgnoreCase)) { mine = true; break; }
            }
            else if (!string.IsNullOrEmpty(package)) mine = key.StartsWith(package + "!", StringComparison.OrdinalIgnoreCase);
            else if (token.Length >= 3) mine = string.Equals(starts[key] as string, token, StringComparison.OrdinalIgnoreCase) && !storeKey.IsMatch(key);
            if (mine) found.Add(i);
        }
        return found.ToArray();
    }

    // --- Modelos de IA

    private static readonly HashSet<string> closed = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "node_modules", ".git", ".venv", "venv", "env", "site-packages", "AppData", "$RECYCLE.BIN", "System Volume Information", "LimpiadorIA.Cuarentena", "NitroSweep - Copias" };

    private static bool Excluded(string path, string[] excluded)
    {
        foreach (string one in excluded)
        {
            string prefix = one.TrimEnd('\\');
            if (path.Equals(prefix, StringComparison.OrdinalIgnoreCase) || path.StartsWith(prefix + "\\", StringComparison.OrdinalIgnoreCase)) return true;
        }
        return false;
    }

    // Los archivos de modelos de 100 MB o más. No entra en enlaces, proyectos ni carpetas excluidas.
    public static List<FileInfo> ModelFiles(string[] roots, string[] excluded, string[] extensions)
    {
        var files = new List<FileInfo>();
        var kinds = new HashSet<string>(extensions, StringComparer.OrdinalIgnoreCase);
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        excluded = excluded ?? new string[0];
        foreach (string root in roots)
        {
            var pending = new Stack<string>();
            pending.Push(root);
            while (pending.Count > 0)
            {
                string folder = pending.Pop();
                if (seen.Contains(folder) || Excluded(folder, excluded)) continue;
                seen.Add(folder);
                FileSystemInfo[] children;
                try { children = new DirectoryInfo(folder).GetFileSystemInfos(); } catch (Exception) { continue; }
                foreach (var child in children)
                {
                    if ((child.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                    var file = child as FileInfo;
                    if (file == null) { if (!closed.Contains(child.Name) && !Directory.Exists(child.FullName + "\\.git")) pending.Push(child.FullName); }
                    else if (file.Length >= 100L * 1024 * 1024 && kinds.Contains(file.Extension)) files.Add(file);
                }
            }
        }
        return files;
    }

    public sealed class ModelUse { public int Workflows, Images; public bool[] Used; }

    // Qué modelos nombran los workflows y las imágenes. Lee de a un archivo y lo suelta: juntar todo el texto ocupaba cientos de MB.
    public static ModelUse ModelsUsed(string[] names, string[] folders, string output, int maxImages, int maxBytes)
    {
        var result = new ModelUse { Used = new bool[names.Length] };
        // El nombre sin extensión alcanza: si aparece el completo, también aparece este.
        var stems = new string[names.Length];
        for (int i = 0; i < names.Length; i++) stems[i] = Path.GetFileNameWithoutExtension(names[i]);
        var finder = new Finder(stems, result.Used);
        foreach (string folder in folders)
        {
            if (!Directory.Exists(folder)) continue;
            foreach (var json in new DirectoryInfo(folder).EnumerateFiles("*.json", SearchOption.AllDirectories))
            {
                if (json.Length > 20L * 1024 * 1024) continue;
                string text;
                try { text = File.ReadAllText(json.FullName); } catch (Exception) { continue; }
                result.Workflows++;
                finder.Look(text);
            }
        }
        if (Directory.Exists(output))
        {
            var images = new List<KeyValuePair<DateTime, string>>();
            foreach (var png in new DirectoryInfo(output).EnumerateFiles("*.png", SearchOption.AllDirectories)) images.Add(new KeyValuePair<DateTime, string>(png.LastWriteTimeUtc, png.FullName));
            images.Sort((a, b) => b.Key.CompareTo(a.Key));
            for (int i = 0; i < images.Count && i < maxImages; i++)
            {
                string text = FileTools.PngText(images[i].Value, maxBytes);
                if (text.Length == 0) continue;
                result.Images++;
                finder.Look(text);
            }
        }
        return result;
    }

    // Busca todos los nombres de una pasada (Aho-Corasick): de a uno, con cien modelos se leía cien veces cada workflow.
    private sealed class Finder
    {
        private readonly List<Dictionary<char, int>> next = new List<Dictionary<char, int>>();
        private readonly List<int> back = new List<int>();
        private readonly List<List<int>> ends = new List<List<int>>();
        private readonly int[] first = new int[char.MaxValue + 1];
        private readonly char[] lower = new char[char.MaxValue + 1];
        private readonly bool[] used;

        private int Add() { next.Add(new Dictionary<char, int>()); back.Add(0); ends.Add(null); return next.Count - 1; }

        public Finder(string[] words, bool[] used)
        {
            this.used = used;
            for (int c = 0; c <= char.MaxValue; c++) lower[c] = char.ToLowerInvariant((char)c);
            Add();
            for (int i = 0; i < words.Length; i++)
            {
                int at = 0;
                foreach (char raw in words[i]) { char c = lower[raw]; int to; if (!next[at].TryGetValue(c, out to)) { to = Add(); next[at][c] = to; } at = to; }
                if (ends[at] == null) ends[at] = new List<int>();
                ends[at].Add(i);
            }
            var line = new Queue<int>();
            foreach (var step in next[0]) { first[step.Key] = step.Value; line.Enqueue(step.Value); }
            while (line.Count > 0)
            {
                int at = line.Dequeue();
                foreach (var step in next[at])
                {
                    back[step.Value] = Step(back[at], step.Key);
                    line.Enqueue(step.Value);
                }
            }
        }

        private int Step(int at, char c)
        {
            int to;
            while (at != 0) { if (next[at].TryGetValue(c, out to)) return to; at = back[at]; }
            return first[c];
        }

        public void Look(string text)
        {
            Mark(0);
            int at = 0;
            foreach (char raw in text)
            {
                char c = lower[raw];
                at = at == 0 ? first[c] : Step(at, c);
                for (int end = at; end != 0; end = back[end]) if (ends[end] != null) Mark(end);
            }
        }

        private void Mark(int at) { if (ends[at] != null) foreach (int i in ends[at]) used[i] = true; }
    }

    // --- Programas que ya no están

    private static readonly System.Text.RegularExpressions.Regex passing = new System.Text.RegularExpressions.Regex(
        @"\\(WindowsApps|Temp|Package Cache|Downloads|Descargas)\\|(unins\w*|setup[^\\]*|install[^\\]*|update[^\\]*)\.exe$", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
    private static readonly System.Text.RegularExpressions.Regex onlyNumbers = new System.Text.RegularExpressions.Regex(@"^[\d\.]+$");

    // De los programas que Windows recuerda, los que no existen más: nombre reducido y qué registro lo prueba. dates[i] es 0 si no se sabe.
    public static Dictionary<string, int> Gone(string[] paths, long[] dates, string windows, string[] generic)
    {
        var gone = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var alive = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var skip = new HashSet<string>(generic, StringComparer.OrdinalIgnoreCase);
        var drives = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < paths.Length; i++)
        {
            string path = paths[i];
            if (!path.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || path.StartsWith(windows, StringComparison.OrdinalIgnoreCase) || passing.IsMatch(path)) continue;
            string folder, name, root;
            try { folder = Path.GetDirectoryName(path); name = Path.GetFileNameWithoutExtension(path); root = Path.GetPathRoot(path); } catch (ArgumentException) { continue; } catch (PathTooLongException) { continue; }
            // Con la unidad desenchufada no sé si el programa sigue ahí.
            bool plugged;
            if (!drives.TryGetValue(root, out plugged)) { plugged = Directory.Exists(root); drives[root] = plugged; }
            if (!plugged) continue;
            string parent = Path.GetFileName(folder);
            bool there = File.Exists(path) || Directory.Exists(folder);
            foreach (string token in new[] { Token(name), onlyNumbers.IsMatch(parent) ? "" : Token(parent) })
            {
                if (token.Length < 4 || skip.Contains(token)) continue;
                // Si el programa existe en algún lado (se mudó o se actualizó), no es un resto.
                if (there) { alive.Add(token); continue; }
                int old;
                if (!gone.TryGetValue(token, out old) || dates[i] > dates[old]) gone[token] = i;
            }
        }
        foreach (string token in alive) gone.Remove(token);
        return gone;
    }

    private static System.Text.RegularExpressions.Regex Rule(string text) { return new System.Text.RegularExpressions.Regex(text, System.Text.RegularExpressions.RegexOptions.IgnoreCase); }
    private static readonly System.Text.RegularExpressions.Regex inBrackets = Rule(@"\([^)]*\)"), versionPart = Rule(@"\b(versi[oó]n|version|v)?\s*\d+(\.\d+)+\S*"),
        bitsPart = Rule(@"\b(x64|x86|64-bit|32-bit)\b"), spaces = Rule(@"\s+"), innoTail = Rule("_is1$"), installerName = Rule("^(unins|uninst|setup|update)"),
        companyWords = Rule(@"\b(inc|llc|ltd|limited|corp|corporation|co|gmbh|s\.?a\.?|s\.?r\.?l\.?|bv|ab|team|the|project|foundation|technologies|company)\b\.?");

    // El nombre de una aplicación sin versión, bits ni aclaraciones entre paréntesis.
    public static string CleanName(string name)
    {
        if (name == null) return "";
        string clean = spaces.Replace(bitsPart.Replace(versionPart.Replace(inBrackets.Replace(name, " "), " "), " "), " ").Trim(' ', '-', '_');
        return clean.Length > 0 ? clean : name.Trim();
    }

    public static string CompanyToken(string publisher) { return Token(companyWords.Replace(publisher ?? "", " ")); }

    // Con qué nombres se reconoce lo que es de una aplicación: seguros, probables y de su empresa.
    public sealed class AppNames { public string[] Strong, Weak, Company; }

    public static AppNames Identity(string shortName, string key, bool store, string publisher, string folder, string[] programs, string[] roots, string[] generic)
    {
        var skip = new HashSet<string>(generic, StringComparer.OrdinalIgnoreCase);
        var strong = new List<string>(); var weak = new List<string>(); var company = new List<string>();
        strong.Add(Token(shortName));
        if (!store && !(key ?? "").StartsWith("{", StringComparison.Ordinal)) strong.Add(Token(CleanName(innoTail.Replace(key ?? "", ""))));
        company.Add(CompanyToken(publisher));
        if (!store && !string.IsNullOrEmpty(folder))
            foreach (string root in roots)
            {
                if (string.IsNullOrEmpty(root) || !folder.StartsWith(root + "\\", StringComparison.OrdinalIgnoreCase)) continue;
                var parts = new List<string>();
                foreach (string part in folder.Substring(root.Length + 1).Split('\\')) { string token = Token(part); if (!skip.Contains(token)) parts.Add(token); }
                if (parts.Count >= 1) weak.Add(parts[parts.Count - 1]);
                if (parts.Count >= 2) company.Add(parts[0]);
                break;
            }
        foreach (string program in programs) weak.Add(Token(Path.GetFileNameWithoutExtension(program)));
        var sure = Useful(strong, skip, null);
        return new AppNames { Strong = sure.ToArray(), Weak = Useful(weak, skip, sure).ToArray(), Company = Useful(company, null, null).ToArray() };
    }

    // Sin los que no dicen nada: muy cortos, genéricos o de un instalador. Las empresas solo se filtran por largo.
    private static List<string> Useful(List<string> names, HashSet<string> skip, List<string> known)
    {
        var good = new List<string>();
        foreach (string name in names)
        {
            if (name.Length < 3 || good.Contains(name) || (known != null && known.Contains(name))) continue;
            if (skip != null && (skip.Contains(name) || installerName.IsMatch(name))) continue;
            good.Add(name);
        }
        return good;
    }

    // El nombre reducido a letras y números: lo mismo que ConvertTo-AppToken.
    public static string Token(string text)
    {
        if (string.IsNullOrEmpty(text)) return "";
        var clean = new System.Text.StringBuilder(text.Length);
        foreach (char raw in text.Normalize(System.Text.NormalizationForm.FormD))
        {
            char c = char.ToLowerInvariant(raw);
            if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) clean.Append(c);
        }
        return clean.ToString();
    }
}

// ---------------------------------------------------------------- Colores del tema

// Pinta un control y todo lo que tiene adentro con los colores del tema. En PowerShell eran 750 llamadas en cada apertura.
public static class Painter
{
    private sealed class Look
    {
        public Color Background, Sidebar, Surface, Border, Ink, Muted, Accent, OnAccent, Hover, Selected, Track, Warn, Danger;
        public bool Dark; public IDictionary Hues; public string Part;
    }

#if SOLA
    internal static object Bare(object value) { return value; }
#else
    // Solo en las pruebas, que se corren desde PowerShell: el programa se compila con SOLA y no lo carga.
    internal static object Bare(object value) { return value == null || value is Color || value is string ? value : Unwrap(value); }
    [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
    private static object Unwrap(object value) { var wrapped = value as System.Management.Automation.PSObject; return wrapped == null ? value : wrapped.BaseObject; }
#endif

    private static bool Is(string role, string name) { return string.Equals(role, name, StringComparison.OrdinalIgnoreCase); }

    public static Padding Pad(double scale, double left, double top, double right, double bottom)
    {
        return new Padding((int)Math.Round(left * scale), (int)Math.Round(top * scale), (int)Math.Round(right * scale), (int)Math.Round(bottom * scale));
    }

    public static void Paint(Control root, IDictionary colors, bool dark, IDictionary hues, string part)
    {
        if (root == null) return;
        Func<string, Color> c = name => (Color)Bare(colors[name]);
        var p = new Look { Dark = dark, Hues = hues, Part = part, Background = c("Background"), Sidebar = c("Sidebar"), Surface = c("Surface"), Border = c("Border"),
            Ink = c("Ink"), Muted = c("Muted"), Accent = c("Accent"), OnAccent = c("OnAccent"), Hover = c("Hover"), Selected = c("Selected"),
            Track = c("Track"), Warn = c("Warn"), Danger = c("Danger") };
        Paint(root, p);
    }

    private static Color Hue(Look p, string name, Color now)
    {
        object hue = p.Hues == null || name == null ? null : Bare(p.Hues[name]);
        return hue is Color ? (Color)hue : now;
    }

    private static void Paint(Control control, Look p)
    {
        if (control is SlimScroll || control is Dissolve) return;
        string role = Bare(control.Tag) as string ?? "";
        Color behind = control.Parent == null ? p.Background : control.Parent.BackColor;
        var panel = control as Panel;
        CardPanel card; NavButton nav; ModernButton button; ModernList list; ScoreRing ring; UsageBar bar; TreeMap map; PerfTile tile; PerfScene scene;
        PerfFans fans; PerfChart chart; PerfRows rows; PerfHealth health; FanGuide guide; FixBoard board; HistoryChart history; CleanupProgressBar progress;
        LinkLabel link; ModernCheck check; ModernCombo combo; ModernNumber number;
        if ((card = control as CardPanel) != null)
        {
            card.BackColor = Is(role, "field") ? p.Background : p.Surface;
            card.BorderColor = Is(role, "accent") ? p.Accent : p.Border;
            card.HoverBorder = Is(role, "tocable") ? p.Accent : Color.Empty;
        }
        else if ((nav = control as NavButton) != null)
        {
            nav.BackColor = p.Sidebar; nav.ForeColor = p.Ink; nav.AccentColor = p.Accent; nav.OnAccentColor = p.OnAccent;
            nav.HoverColor = p.Hover; nav.SelectedColor = p.Selected; nav.MutedColor = p.Muted;
        }
        else if ((button = control as ModernButton) != null)
        {
            // Sobre el cartel de Juegos, que es oscuro en los dos temas.
            bool game = Is(role, "game");
            button.BackColor = behind; button.ForeColor = game ? Color.White : p.Ink; button.AccentColor = game ? GameHero.Violet : p.Accent;
            button.OnAccentColor = game ? Color.White : p.OnAccent; button.SurfaceColor = game ? Color.FromArgb(0x24, 0x1A, 0x3D) : p.Surface;
            button.HoverColor = game ? Color.FromArgb(0x35, 0x28, 0x58) : p.Hover; button.BorderColor = game ? GameHero.Violet : p.Border; button.MutedColor = p.Muted;
        }
        else if (control is GameHero) control.BackColor = GameHero.Night;
        else if ((list = control as ModernList) != null)
        {
            list.BackColor = p.Surface; list.ForeColor = p.Ink; list.HeaderBack = p.Surface; list.HeaderFore = p.Muted; list.LineColor = p.Border;
            list.MutedColor = p.Muted; list.HoverColor = p.Hover; list.SelectedColor = p.Selected; list.AccentColor = p.Accent;
            WindowAppearance.SetControlTheme(list.Handle, p.Dark);
        }
        else if ((ring = control as ScoreRing) != null)
        {
            ring.BackColor = behind; ring.TrackColor = p.Track; ring.InkColor = p.Ink; ring.ForeColor = Is(role, "warn") ? p.Warn : p.Accent;
        }
        else if ((bar = control as UsageBar) != null)
        {
            bar.BackColor = behind; bar.TrackColor = p.Track; bar.ForeColor = Is(role, "warn") ? p.Warn : p.Accent;
        }
        else if ((map = control as TreeMap) != null)
        {
            map.BackColor = p.Surface; map.ForeColor = p.Ink; map.AccentColor = p.Accent; map.MutedColor = p.Muted; map.Invalidate();
        }
        else if ((tile = control as PerfTile) != null)
        {
            tile.BackColor = p.Surface; tile.ForeColor = p.Ink; tile.MutedColor = p.Muted; tile.Hue = Hue(p, tile.Name, tile.Hue); tile.BorderColor = p.Border; tile.Invalidate();
        }
        else if ((scene = control as PerfScene) != null)
        {
            scene.BackColor = behind; scene.ForeColor = p.Ink; scene.MutedColor = p.Muted; scene.Hue = Hue(p, p.Part, scene.Hue); scene.TrackColor = p.Track; scene.WarnColor = p.Warn; scene.Invalidate();
        }
        else if ((fans = control as PerfFans) != null)
        {
            fans.BackColor = behind; fans.ForeColor = p.Ink; fans.MutedColor = p.Muted; fans.Hue = Hue(p, "vent", fans.Hue); fans.TrackColor = p.Track; fans.WarnColor = p.Warn; fans.Invalidate();
        }
        else if ((chart = control as PerfChart) != null)
        {
            chart.BackColor = behind; chart.ForeColor = p.Ink; chart.MutedColor = p.Muted; chart.Hue = Hue(p, p.Part, chart.Hue); chart.TrackColor = p.Track; chart.LineColor = p.Border; chart.Invalidate();
        }
        else if ((rows = control as PerfRows) != null)
        {
            rows.BackColor = behind; rows.ForeColor = p.Ink; rows.MutedColor = p.Muted; rows.Hue = Hue(p, p.Part, rows.Hue); rows.TrackColor = p.Track; rows.Invalidate();
        }
        else if ((health = control as PerfHealth) != null)
        {
            health.BackColor = behind; health.ForeColor = p.Ink; health.MutedColor = p.Muted; health.GoodColor = p.Accent; health.WarnColor = p.Warn; health.BadColor = p.Danger; health.Invalidate();
        }
        else if ((guide = control as FanGuide) != null)
        {
            guide.BackColor = behind; guide.ForeColor = p.Ink; guide.MutedColor = p.Muted; guide.GoodColor = p.Accent; guide.WarnColor = p.Warn; guide.BadColor = p.Danger; guide.PowerColor = p.Warn; guide.Invalidate();
        }
        else if ((board = control as FixBoard) != null)
        {
            board.BackColor = behind; board.ForeColor = p.Ink; board.MutedColor = p.Muted; board.GoodColor = p.Accent; board.WarnColor = p.Warn; board.LineColor = p.Border; board.Invalidate();
        }
        else if ((history = control as HistoryChart) != null)
        {
            history.BackColor = behind; history.ForeColor = p.Ink; history.AccentColor = p.Accent; history.MutedColor = p.Muted; history.LineColor = p.Border;
        }
        else if ((progress = control as CleanupProgressBar) != null)
        {
            progress.BackColor = behind; progress.TrackColor = p.Track; progress.ForeColor = p.Accent;
        }
        else if ((link = control as LinkLabel) != null)
        {
            link.BackColor = Color.Transparent; link.LinkColor = p.Accent; link.ActiveLinkColor = p.Accent; link.VisitedLinkColor = p.Accent;
        }
        else if (control is Label)
        {
            control.BackColor = Color.Transparent;
            control.ForeColor = Is(role, "muted") ? p.Muted : Is(role, "accent") ? p.Accent : Is(role, "warn") ? p.Warn : Is(role, "danger") ? p.Danger : p.Ink;
        }
        else if ((check = control as ModernCheck) != null)
        {
            check.BackColor = behind; check.ForeColor = p.Ink; check.AccentColor = p.Accent; check.BorderColor = p.Border; check.MutedColor = p.Muted; check.Invalidate();
        }
        else if ((combo = control as ModernCombo) != null)
        {
            combo.BackColor = p.Background; combo.ForeColor = p.Ink; combo.AccentColor = p.Accent; combo.BorderColor = p.Border; combo.HoverColor = p.Hover; combo.MutedColor = p.Muted; combo.Invalidate();
        }
        else if ((number = control as ModernNumber) != null)
        {
            number.BackColor = p.Background; number.ForeColor = p.Ink; number.AccentColor = p.Accent; number.BorderColor = p.Border; number.HoverColor = p.Hover; number.MutedColor = p.Muted; number.Invalidate();
            return; // Su caja de texto toma los colores sola.
        }
        else if (control is RichTextBox)
        {
            control.BackColor = p.Surface; control.ForeColor = p.Ink; WindowAppearance.SetControlTheme(control.Handle, p.Dark);
        }
        else if (control is CheckBox) { control.BackColor = behind; control.ForeColor = p.Ink; }
        else if (control is ComboBox || control is NumericUpDown || control is TextBox || control is ListBox)
        {
            control.BackColor = p.Background; control.ForeColor = p.Ink;
            if (control is ComboBox) WindowAppearance.SetTheme(control.Handle, p.Dark ? "DarkMode_CFD" : "CFD");
            else WindowAppearance.SetControlTheme(control.Handle, p.Dark);
        }
        else if (control is PictureBox) control.BackColor = Color.Transparent;
        else if (panel != null)
        {
            panel.BackColor = Is(role, "sidebar") ? p.Sidebar : Is(role, "page") ? p.Background : behind;
            if (panel.AutoScroll) WindowAppearance.SetTheme(panel.Handle, p.Dark ? "DarkMode_Explorer" : "Explorer");
        }
        if (control is ModernList || control is RichTextBox || (panel != null && panel.AutoScroll)) SlimScroll.Attach(control, p.Muted);
        // Copia de la lista: la barra de un hijo se agrega mientras se recorre.
        var children = new Control[control.Controls.Count]; control.Controls.CopyTo(children, 0);
        foreach (Control child in children) Paint(child, p);
    }
}

// ---------------------------------------------------------------- Lecturas rápidas del equipo

public static class PcLook
{
    [StructLayout(LayoutKind.Sequential)] private struct PropertyKey { public Guid Set; public uint Id; }
    [DllImport("kernel32.dll")] private static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    [DllImport("kernel32.dll")] private static extern uint GetActiveProcessorCount(ushort group);
    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)] private static extern int CM_Locate_DevNodeW(out uint node, string id, uint flags);
    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)] private static extern int CM_Get_DevNode_PropertyW(uint node, ref PropertyKey key, out uint type, byte[] data, ref uint size, uint flags);

#if !SOLA
    // Lo que devuelve ConvertFrom-Json, en tablas y listas comunes. Pasa con cada archivo de datos que se lee.
    public static object Table(object value)
    {
        var wrapped = value as System.Management.Automation.PSObject;
        if (wrapped != null)
        {
            if (wrapped.BaseObject is System.Management.Automation.PSCustomObject)
            {
                var table = new Hashtable(StringComparer.CurrentCultureIgnoreCase);
                foreach (var property in wrapped.Properties) table[property.Name] = Table(property.Value);
                return table;
            }
            value = wrapped.BaseObject;
        }
        if (value is string || value is IDictionary) return value;
        var many = value as IEnumerable;
        if (many == null) return value;
        var list = new List<object>();
        foreach (object item in many) list.Add(Table(item));
        return list.ToArray();
    }
#endif

    public static int Cores() { int all = (int)GetActiveProcessorCount(0xFFFF); return all > 0 ? all : Environment.ProcessorCount; }

    // Hora, tiempo libre, tiempo total y lo que gastó esta app: con dos lecturas sale el uso del procesador.
    public static long[] Times()
    {
        long idle, kernel, user;
        if (!GetSystemTimes(out idle, out kernel, out user)) return new long[4];
        using (var own = System.Diagnostics.Process.GetCurrentProcess()) return new[] { DateTime.UtcNow.Ticks, idle, kernel + user, own.TotalProcessorTime.Ticks };
    }

    // Uso del procesador desde esa lectura, de 0 a 100, sin contar a esta app. Si pasó muy poco tiempo, espera lo que falta.
    public static int Percent(long[] since, int milliseconds)
    {
        int left = milliseconds - (int)Math.Min(int.MaxValue, Math.Max(0, (DateTime.UtcNow.Ticks - since[0]) / TimeSpan.TicksPerMillisecond));
        if (left > 0) Thread.Sleep(Math.Min(left, milliseconds));
        return Use(since, Times());
    }

    public static int Use(long[] before, long[] after)
    {
        long total = after[2] - before[2]; if (total <= 0) return 0;
        long busy = total - (after[1] - before[1]) - (after[3] - before[3]);
        return (int)Math.Round(100.0 * Math.Max(0, Math.Min(total, busy)) / total);
    }

    // Líneas PCI Express de una placa: las que usa ahora y las que admite. Cero: no se pudo leer.
    public static int[] Lanes(string id)
    {
        var found = new int[2]; uint node;
        if (string.IsNullOrEmpty(id) || CM_Locate_DevNodeW(out node, id, 0) != 0) return found;
        for (int i = 0; i < 2; i++)
        {
            var key = new PropertyKey { Set = new Guid("3ab22e31-8264-4b4e-9af5-a8d2d8e33e62"), Id = i == 0 ? 10u : 12u };
            var data = new byte[8]; uint size = 8, type;
            if (CM_Get_DevNode_PropertyW(node, ref key, out type, data, ref size, 0) == 0 && size >= 4) found[i] = BitConverter.ToInt32(data, 0);
        }
        return found;
    }
}

// ---------------------------------------------------------------- Las piezas de la ventana

// La ventana arma cientos de piezas al abrir. Acá se crean y se acomodan; qué va en cada página lo sigue diciendo Limpiador-IA.ps1.
public static class Maker
{
    // La escala de ahora: la de Windows por el tamaño propio. La pone la ventana cada vez que cambia.
    public static double Scale = 1;
    public static ToolTip Tips;
    // Lo que un cartel le pide a la ventana: más lugar para el de versión nueva, y acomodar la página de nuevo.
    public static Action<int> UpdateRoom;
    public static Action PageLayout;
    private static bool compacting;

    public static int S(double value) { return (int)Math.Round(value * Scale); }
    private static Padding Pad(double left, double top, double right, double bottom) { return Painter.Pad(Scale, left, top, right, bottom); }

    public static TextLabel Label(string text, Font font, string role, bool auto)
    {
        var label = new TextLabel();
        label.AutoSize = auto;
        label.Font = font;
        label.Text = text;
        label.Tag = role;
        label.UseMnemonic = false;
        label.BackColor = Color.Transparent;
        return label;
    }

    public static ModernButton Button(string text, string glyph, bool accent, Font font, Font icons)
    {
        var button = new ModernButton();
        button.Font = font;
        button.GlyphFont = icons;
        button.Glyph = glyph;
        button.Accent = accent;
        button.Radius = S(8);
        button.Padding = Pad(14, 7, 14, 7);
        button.Margin = Pad(8, 0, 0, 0);
        button.Text = text;
        button.Size = button.GetPreferredSize(Size.Empty);
        return button;
    }

    public static CardPanel Card(double padding, string role)
    {
        var card = new CardPanel();
        card.Radius = S(13);
        card.Padding = Pad(padding, padding, padding, padding);
        card.Tag = role;
        return card;
    }

    public static Panel Box(DockStyle dock, double height, string role)
    {
        var panel = new Panel();
        panel.Dock = dock;
        if (height != 0) panel.Height = S(height);
        panel.Tag = role;
        return panel;
    }

    public static FlowLayoutPanel Flow(DockStyle dock)
    {
        var flow = new FlowLayoutPanel();
        flow.Dock = dock;
        flow.AutoSize = true;
        flow.AutoSizeMode = AutoSizeMode.GrowAndShrink;
        flow.WrapContents = false;
        flow.Margin = new Padding(0);
        return flow;
    }

    public static ModernCombo Combo(double width, Font font)
    {
        var combo = new ModernCombo();
        combo.Font = font;
        combo.ItemHeight = S(24);
        combo.Width = S(width);
        return combo;
    }

    // De a uno y al frente: Windows Forms acomoda los acoplados en ese orden.
    public static void Stack(Control parent, Control[] controls)
    {
        foreach (Control control in controls) { parent.Controls.Add(control); control.BringToFront(); }
    }

    // Muestra u oculta un bloque acoplado sin que cambie de lugar: al aparecer por primera vez, Windows Forms lo reordena.
    public static void Show(Control control, bool visible)
    {
        Control.ControlCollection siblings = control.Parent.Controls;
        var order = new Control[siblings.Count];
        siblings.CopyTo(order, 0);
        control.Visible = visible;
        for (int i = 0; i < order.Length; i++) if (siblings.GetChildIndex(order[i]) != i) siblings.SetChildIndex(order[i], i);
    }

    // Tarjeta de Ajustes: lo que no entra a lo ancho sigue en otro renglón, y lo de abajo se corre. Las medidas del principio se
    // guardan para poder volver; con otro tamaño de letra se agrandan todas juntas.
    private sealed class CardItem { public Control Control; public double Shift; }
    private sealed class CardRow { public double Top; public readonly List<CardItem> Items = new List<CardItem>(); }
    private sealed class CardPlan { public double Height; public readonly List<CardRow> Rows = new List<CardRow>(); }
    private static readonly Dictionary<Control, CardPlan> cards = new Dictionary<Control, CardPlan>();

    public static void ZoomCards(double times)
    {
        foreach (CardPlan plan in cards.Values)
        {
            plan.Height *= times;
            foreach (CardRow row in plan.Rows) { row.Top *= times; foreach (CardItem item in row.Items) item.Shift *= times; }
        }
    }

    // room: el ancho ya decidido para algunas etiquetas, las que tienen un número al lado.
    public static void CardFlow(Control card, IDictionary room)
    {
        CardPlan plan;
        if (!cards.TryGetValue(card, out plan))
        {
            plan = new CardPlan { Height = card.Height };
            var order = new List<Control>();
            foreach (Control control in card.Controls)
            {
                int at = order.Count; while (at > 0 && order[at - 1].Top > control.Top) at--;
                order.Insert(at, control);
            }
            CardRow last = null;
            foreach (Control control in order)
            {
                if (last == null || control.Top - last.Top > S(12)) { last = new CardRow { Top = control.Top }; plan.Rows.Add(last); }
                last.Items.Add(new CardItem { Control = control, Shift = control.Top - last.Top });
            }
            cards[card] = plan; card.Disposed += delegate { cards.Remove(card); };
        }
        int push = 0;
        foreach (CardRow row in plan.Rows)
        {
            int grow = 0;
            foreach (CardItem item in row.Items)
            {
                Control control = item.Control; int one, tall;
                control.Top = (int)Math.Round(row.Top + item.Shift + push);
                object given = room == null ? null : room[control]; int wide = given == null ? 0 : Convert.ToInt32(Painter.Bare(given));
                var most = new Size(Math.Max(S(120), wide != 0 ? wide : card.Width - control.Left - S(22)), 0);
                var flow = control as FlowLayoutPanel;
                if (flow != null)
                {
                    flow.WrapContents = true; flow.MaximumSize = most; one = 0;
                    foreach (Control child in flow.Controls) one = Math.Max(one, child.Height + child.Margin.Vertical);
                    one += flow.Padding.Vertical;
                }
                else if ((control is Label && control.AutoSize) || control is ModernCheck)
                {
                    control.MaximumSize = most;
                    one = TextRenderer.MeasureText("Ag", control.Font).Height + (control is ModernCheck ? 4 : 0);
                }
                else continue;
                tall = control.GetPreferredSize(most).Height;
                if (tall - one > 4) grow = Math.Max(grow, tall - one);
            }
            push += grow;
        }
        int high = (int)Math.Round(plan.Height + push);
        if (card.Height != high) card.Height = high;
    }

    private static int Room(Control flow)
    {
        int wide = 0;
        foreach (Control control in flow.Controls) wide += control.Width + control.Margin.Horizontal;
        return wide;
    }

    private static void Hint(ModernButton button)
    {
        if (Tips != null && string.IsNullOrEmpty(Tips.GetToolTip(button))) Tips.SetToolTip(button, button.Text);
    }

    // Si los botones de una barra no entran, los secundarios quedan solo con su ícono (y el texto al pasar el mouse).
    // Con all, si aun así no entran, el principal también.
    public static void Compact(Control flow, int room, bool all)
    {
        if (flow == null || compacting) return;
        var buttons = new List<ModernButton>(); var main = new List<ModernButton>();
        foreach (Control control in flow.Controls)
        {
            var button = control as ModernButton;
            if (button != null && !string.IsNullOrEmpty(button.Glyph)) (button.Accent ? main : buttons).Add(button);
        }
        if (buttons.Count == 0) return;
        compacting = true;
        try
        {
            int wide = 0;
            var there = new Control[flow.Controls.Count];
            flow.Controls.CopyTo(there, 0);
            foreach (Control control in there)
            {
                var button = control as ModernButton;
                bool was = button != null && button.Compact;
                if (was) button.Compact = false;
                wide += control.Width + control.Margin.Horizontal;
                if (was) button.Compact = true;
            }
            bool tight = wide > room;
            foreach (ModernButton button in buttons) { if (button.Compact != tight) button.Compact = tight; Hint(button); }
            if (!all) return;
            foreach (ModernButton button in main) if (button.Compact) button.Compact = false;
            if (Room(flow) > room) foreach (ModernButton button in main) { button.Compact = true; Hint(button); }
        }
        finally { compacting = false; }
    }

    // Contenido de un aviso o una tarjeta baja: ícono, título, texto y botones. El texto se acomoda al lugar que dejan los botones.
    public static void Banner(Control card, string glyph, Font icons, Control title, Control text, Control flow)
    {
        card.Padding = Pad(18, 10, 16, 10);
        TextLabel icon = Label(glyph, icons, "accent", false);
        icon.Dock = DockStyle.Left; icon.Width = S(44); icon.TextAlign = ContentAlignment.MiddleLeft;
        Panel side = Box(DockStyle.Right, 0, "");
        flow.Dock = DockStyle.None; flow.Padding = new Padding(0);
        side.Controls.Add(flow);
        side.Width = flow.PreferredSize.Width + S(8);
        side.Resize += delegate
        {
            if (side.Dock == DockStyle.Bottom) return;
            Control inner = side.Controls[0];
            inner.Location = new Point(S(8), Math.Max(0, (int)Math.Round((side.Height - inner.Height) / 2.0)));
        };
        flow.SizeChanged += delegate { if (flow.Parent.Dock != DockStyle.Bottom) flow.Parent.Width = flow.Width + S(8); };
        side.Name = "Botones";
        // Al texto le quedan al menos 340. Si ni con los botones chicos llega a 250, los botones pasan abajo.
        card.Resize += delegate
        {
            Control buttons = side.Controls[0];
            Compact(buttons, card.Width - S(426), false);
            bool below = card.Width - S(86) - buttons.PreferredSize.Width < S(250) && card.Width < S(560);
            if (below) { Compact(buttons, card.Width - S(86), false); side.Height = buttons.PreferredSize.Height + S(8); }
            DockStyle wanted = below ? DockStyle.Bottom : DockStyle.Right;
            if (side.Dock != wanted) { side.Dock = wanted; if (!below) side.Width = buttons.Width + S(8); }
            if (below) buttons.Location = new Point(S(40), S(8));
        };
        var body = new TableLayoutPanel();
        body.Dock = DockStyle.Fill; body.ColumnCount = 1;
        body.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        var labels = new List<Control>();
        if (title != null) labels.Add(title);
        if (text != null) labels.Add(text);
        // Renglones vacíos arriba y abajo: el texto queda centrado a lo alto.
        body.RowCount = labels.Count + 2;
        body.RowStyles.Add(new RowStyle(SizeType.Percent, 50));
        for (int i = 0; i < labels.Count; i++)
        {
            body.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            labels[i].AutoSize = true; labels[i].Anchor = AnchorStyles.Left | AnchorStyles.Right; labels[i].Margin = Pad(0, 1, 0, 1);
            body.Controls.Add(labels[i], 0, i + 1);
        }
        body.RowStyles.Add(new RowStyle(SizeType.Percent, 50));
        // Con poco ancho el texto ocupa más renglones: el cartel crece lo que haga falta.
        // El alto de siempre se guarda sin escala: con la letra más grande tiene que crecer también.
        double low = card.Height / Scale;
        body.Layout += delegate
        {
            Control parent = body.Parent;
            if (parent == null || body.Width < 50) return;
            int need = parent.Padding.Vertical;
            foreach (Control label in body.Controls)
                need += (label.Name == "Fino" && !label.AutoSize ? label.Height : label.GetPreferredSize(new Size(body.Width, 0)).Height) + label.Margin.Vertical;
            need = Math.Max(S(low), need);
            if (side.Dock == DockStyle.Bottom) need += side.Height;
            // El cartel de versión nueva llena su lugar: el que cambia de alto es el lugar, y después de acomodar.
            if (parent.Dock == DockStyle.Fill) { if (UpdateRoom != null) UpdateRoom(need); }
            else if (parent.Height != need) { parent.Height = need; if (PageLayout != null) PageLayout(); }
        };
        Stack(card, new Control[] { side, icon, body });
    }
}

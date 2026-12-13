using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Windows.Forms;

// ---------------------------------------------------------------- Ventana y tema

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

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr window, int message, IntPtr wParam, IntPtr lParam);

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
                    Directory.Delete(content, true);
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
                    throw new IOException("Windows no pudo enviar el elemento a la Papelera.");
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

    private static Result Scan(string folder)
    {
        var directory = new DirectoryInfo(folder);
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

    // Borra definitivamente los archivos de una caché. Un archivo abierto por otra aplicación se deja como está.
    public static DeleteResult DeleteFiles(string root, int minAgeDays)
    {
        return DeleteFiles(root, minAgeDays, new string[0]);
    }

    // excluded: carpetas (rutas completas) que no se tocan.
    public static DeleteResult DeleteFiles(string root, int minAgeDays, string[] excluded)
    {
        var result = new DeleteResult();
        var skip = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string path in excluded ?? new string[0])
            skip.Add(path.TrimEnd('\\'));
        DateTime limit = DateTime.UtcNow.AddDays(-minAgeDays);
        var folders = new Stack<DirectoryInfo>();
        var visited = new List<DirectoryInfo>();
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
        }
        // Quita subcarpetas vacías, nunca la raíz de la caché.
        for (int index = visited.Count - 1; index > 0; index--)
        {
            try { visited[index].Delete(false); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        return result;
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

// Tarjeta con esquinas redondeadas. BackColor es el color de la tarjeta; las esquinas toman el del contenedor.
public class CardPanel : Panel
{
    private Color borderColor = Color.Gainsboro;
    public int Radius { get; set; }
    public Color BorderColor { get { return borderColor; } set { borderColor = value; Invalidate(); } }

    public CardPanel()
    {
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
        var bounds = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
        using (var path = Shapes.Rounded(bounds, Radius))
        using (var fill = new SolidBrush(BackColor))
        using (var pen = new Pen(borderColor))
        {
            e.Graphics.FillPath(fill, path);
            e.Graphics.DrawPath(pen, path);
        }
    }
}

public class ModernButton : Control, IButtonControl
{
    private bool hover, pressed;
    private Color accentColor = Color.SeaGreen, onAccentColor = Color.White, surfaceColor = Color.White,
        hoverColor = Color.Gainsboro, borderColor = Color.Silver, mutedColor = Color.Gray;
    private bool accent;
    private string glyph = "";

    public DialogResult DialogResult { get; set; }
    public int Radius { get; set; }
    public Font GlyphFont { get; set; }
    public string Glyph { get { return glyph; } set { glyph = value ?? ""; Invalidate(); } }
    public bool Accent { get { return accent; } set { accent = value; Invalidate(); } }
    public Color AccentColor { get { return accentColor; } set { accentColor = value; Invalidate(); } }
    public Color OnAccentColor { get { return onAccentColor; } set { onAccentColor = value; Invalidate(); } }
    public Color SurfaceColor { get { return surfaceColor; } set { surfaceColor = value; Invalidate(); } }
    public Color HoverColor { get { return hoverColor; } set { hoverColor = value; Invalidate(); } }
    public Color BorderColor { get { return borderColor; } set { borderColor = value; Invalidate(); } }
    public Color MutedColor { get { return mutedColor; } set { mutedColor = value; Invalidate(); } }

    public ModernButton()
    {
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
        int width = text.Width + Padding.Horizontal;
        if (glyph.Length > 0 && GlyphFont != null)
            width += TextRenderer.MeasureText(glyph, GlyphFont).Width + 2;
        return new Size(Math.Max(width, 40), Math.Max(text.Height + Padding.Vertical, 34));
    }

    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); if (AutoSize) Size = GetPreferredSize(Size.Empty); Invalidate(); }
    protected override void OnFontChanged(EventArgs e) { base.OnFontChanged(e); if (AutoSize) Size = GetPreferredSize(Size.Empty); }
    protected override void OnEnabledChanged(EventArgs e) { base.OnEnabledChanged(e); Invalidate(); }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = pressed = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { pressed = true; Focus(); Invalidate(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { pressed = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

    protected override bool IsInputKey(Keys keyData)
    {
        return keyData == Keys.Enter || keyData == Keys.Space || base.IsInputKey(keyData);
    }

    protected override void OnKeyUp(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) PerformClick();
        base.OnKeyUp(e);
    }

    private static Color Blend(Color a, Color b, float amount)
    {
        return Color.FromArgb(
            (int)(a.R + (b.R - a.R) * amount), (int)(a.G + (b.G - a.G) * amount), (int)(a.B + (b.B - a.B) * amount));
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
            back = pressed ? Blend(accentColor, Color.Black, 0.18f) : hover ? Blend(accentColor, onAccentColor, 0.12f) : accentColor;
            fore = onAccentColor; border = back;
        }
        else
        {
            back = pressed ? Blend(hoverColor, ForeColor, 0.08f) : hover ? hoverColor : surfaceColor;
            fore = ForeColor; border = borderColor;
        }
        var bounds = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
        using (var path = Shapes.Rounded(bounds, Radius))
        using (var fill = new SolidBrush(back))
        using (var pen = new Pen(Focused && ShowFocusCues ? (accent ? fore : accentColor) : border, Focused && ShowFocusCues ? 1.6f : 1f))
        {
            e.Graphics.FillPath(fill, path);
            e.Graphics.DrawPath(pen, path);
        }
        var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
        if (glyph.Length > 0 && GlyphFont != null)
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
    private bool hover, selected;
    private string glyph = "";
    private Color accentColor = Color.SeaGreen, hoverColor = Color.Gainsboro, selectedColor = Color.Honeydew, mutedColor = Color.Gray;

    public Font GlyphFont { get; set; }
    public string Glyph { get { return glyph; } set { glyph = value ?? ""; Invalidate(); } }
    public string Badge { get; set; }
    public bool Selected { get { return selected; } set { selected = value; Invalidate(); } }
    public Color AccentColor { get { return accentColor; } set { accentColor = value; Invalidate(); } }
    public Color HoverColor { get { return hoverColor; } set { hoverColor = value; Invalidate(); } }
    public Color SelectedColor { get { return selectedColor; } set { selectedColor = value; Invalidate(); } }
    public Color MutedColor { get { return mutedColor; } set { mutedColor = value; Invalidate(); } }

    public NavButton()
    {
        Cursor = Cursors.Hand;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint | ControlStyles.Selectable, true);
    }

    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys keyData) { return keyData == Keys.Enter || keyData == Keys.Space || base.IsInputKey(keyData); }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); base.OnKeyUp(e); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Color outside = Parent != null ? Parent.BackColor : SystemColors.Control;
        e.Graphics.Clear(outside);
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var bounds = new RectangleF(4.5f, 1.5f, Width - 9f, Height - 3f);
        if (selected || hover || Focused)
        {
            using (var path = Shapes.Rounded(bounds, 8))
            using (var fill = new SolidBrush(selected ? selectedColor : hoverColor))
                e.Graphics.FillPath(fill, path);
        }
        if (selected)
        {
            using (var path = Shapes.Rounded(new RectangleF(5, Height / 2f - 9, 3.5f, 18), 1.75f))
            using (var fill = new SolidBrush(accentColor))
                e.Graphics.FillPath(fill, path);
        }
        var flags = TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
        int left = 20;
        if (GlyphFont != null && glyph.Length > 0)
        {
            TextRenderer.DrawText(e.Graphics, glyph, GlyphFont, new Rectangle(left, 0, 26, Height),
                selected ? accentColor : ForeColor, flags);
            left += 34;
        }
        int right = Width - 12;
        if (!string.IsNullOrEmpty(Badge))
        {
            Size size = TextRenderer.MeasureText(Badge, Font);
            var pill = new RectangleF(right - size.Width - 8, Height / 2f - 11, size.Width + 8, 22);
            using (var path = Shapes.Rounded(pill, 11))
            using (var fill = new SolidBrush(selected ? accentColor : hoverColor))
                e.Graphics.FillPath(fill, path);
            TextRenderer.DrawText(e.Graphics, Badge, Font, Rectangle.Round(pill),
                selected ? outside : ForeColor, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
            right = (int)pill.X - 4;
        }
        TextRenderer.DrawText(e.Graphics, Text, Font, new Rectangle(left, 0, Math.Max(0, right - left), Height), ForeColor, flags);
    }
}

// Barra de uso con esquinas redondeadas.
public class UsageBar : Control
{
    private double value;
    private Color trackColor = Color.Gainsboro;

    public double Value { get { return value; } set { this.value = Math.Max(0, Math.Min(1, value)); Invalidate(); } }
    public Color TrackColor { get { return trackColor; } set { trackColor = value; Invalidate(); } }

    public UsageBar()
    {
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
        float width = (float)((Width - 1) * value);
        if (width >= 1)
        {
            using (var path = Shapes.Rounded(new RectangleF(0, 0, Math.Max(width, Height), Height - 1), radius))
            using (var fill = new SolidBrush(ForeColor))
                e.Graphics.FillPath(fill, path);
        }
    }
}

public sealed class CleanupProgressBar : Control
{
    private readonly System.Windows.Forms.Timer animation;
    private int position;
    private int total;
    private Color trackColor = Color.Gainsboro;

    public int Value { get; private set; }
    public Color TrackColor { get { return trackColor; } set { trackColor = value; Invalidate(); } }

    public CleanupProgressBar()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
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
        Invalidate();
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
        int width = total == 0 ? Width / 4 : (int)((long)Width * Value / total);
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

// Lista con encabezado del color del tema, orden por columna y texto cuando está vacía.
public class ModernList : ListView
{
    private readonly ListViewSorter sorter = new ListViewSorter();
    private Color headerBack = Color.WhiteSmoke, headerFore = Color.DimGray, lineColor = Color.Gainsboro, mutedColor = Color.Gray;
    private string emptyText = "";

    public Color HeaderBack { get { return headerBack; } set { headerBack = value; Invalidate(); } }
    public Color HeaderFore { get { return headerFore; } set { headerFore = value; Invalidate(); } }
    public Color LineColor { get { return lineColor; } set { lineColor = value; Invalidate(); } }
    public Color MutedColor { get { return mutedColor; } set { mutedColor = value; Invalidate(); } }
    public string EmptyText { get { return emptyText; } set { emptyText = value ?? ""; Invalidate(); } }
    // Columna que se estira para llenar el ancho (-1 = ninguna).
    public int FillColumn { get; set; }

    public ModernList()
    {
        View = View.Details;
        FullRowSelect = true;
        HideSelection = false;
        BorderStyle = BorderStyle.None;
        HeaderStyle = ColumnHeaderStyle.Clickable;
        OwnerDraw = true;
        DoubleBuffered = true;
        FillColumn = -1;
        ListViewItemSorter = null;
    }

    public void SortBy(int column, bool descending)
    {
        sorter.Column = column;
        sorter.Descending = descending;
        ListViewItemSorter = sorter;
        Sort();
    }

    public void FitColumns()
    {
        if (FillColumn < 0 || FillColumn >= Columns.Count) return;
        int used = 0;
        for (int i = 0; i < Columns.Count; i++)
            if (i != FillColumn) used += Columns[i].Width;
        Columns[FillColumn].Width = Math.Max(120, ClientSize.Width - used - 2);
    }

    protected override void OnResize(EventArgs e) { base.OnResize(e); FitColumns(); }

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
        string text = e.Header.Text;
        if (ListViewItemSorter != null && sorter.Column == e.ColumnIndex)
            text += sorter.Descending ? "  \u2193" : "  \u2191";
        var bounds = new Rectangle(e.Bounds.X + 8, e.Bounds.Y, e.Bounds.Width - 12, e.Bounds.Height);
        var flags = TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix |
            (e.Header.TextAlign == HorizontalAlignment.Right ? TextFormatFlags.Right : TextFormatFlags.Left);
        TextRenderer.DrawText(e.Graphics, text, Font, bounds, headerFore, flags);
        using (var pen = new Pen(lineColor))
            e.Graphics.DrawLine(pen, e.Bounds.Left, e.Bounds.Bottom - 1, e.Bounds.Right + ClientSize.Width, e.Bounds.Bottom - 1);
    }

    protected override void OnDrawItem(DrawListViewItemEventArgs e) { e.DrawDefault = true; }
    protected override void OnDrawSubItem(DrawListViewSubItemEventArgs e) { e.DrawDefault = true; }

    protected override void WndProc(ref Message m)
    {
        base.WndProc(ref m);
        if (m.Msg == 0x000F && Items.Count == 0 && emptyText.Length > 0)
        {
            using (Graphics g = CreateGraphics())
            {
                var bounds = new Rectangle(24, 48, Math.Max(0, ClientSize.Width - 48), Math.Max(0, ClientSize.Height - 72));
                TextRenderer.DrawText(g, emptyText, Font, bounds, mutedColor,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.WordBreak);
            }
        }
    }
}

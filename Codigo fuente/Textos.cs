using System;
using System.Collections.Generic;
using System.Text;

// Saca de los archivos en C# los textos que se pueden llegar a mostrar. Lo usa Traducir.ps1 al compilar; no viaja en la app.
// Una suma de pedazos es una sola frase, con {0}, {1}… donde van los datos: "Moví " + n + " a la cuarentena" es «Moví {0} a la cuarentena».
public static class Textos
{
    private struct Piece { public char Kind; public string Text; } // t: texto, s: signo, w: palabra

    public static string[] Read(string code)
    {
        var made = new List<string>(); List<Piece> all = Cut(code); int at = 0; while (at < all.Count) { Group(all, ref at, made); at++; } return made.ToArray();
    }

    private static List<Piece> Cut(string c)
    {
        var all = new List<Piece>(); int i = 0;
        while (i < c.Length)
        {
            char x = c[i], y = i + 1 < c.Length ? c[i + 1] : '\0';
            if (char.IsWhiteSpace(x)) i++;
            else if (x == '/' && y == '/') { while (i < c.Length && c[i] != '\n') i++; }
            else if (x == '/' && y == '*') { i = c.IndexOf("*/", i + 2, StringComparison.Ordinal); if (i < 0) break; i += 2; }
            else if (x == '@' && y == '"')
            {
                var text = new StringBuilder(); i += 2; while (i < c.Length) { if (c[i] == '"') { if (i + 1 < c.Length && c[i + 1] == '"') i++; else break; } text.Append(c[i++]); }
                i++; all.Add(new Piece { Kind = 'v', Text = text.ToString() });
            }
            else if (x == '"')
            {
                var text = new StringBuilder(); i++; while (i < c.Length && c[i] != '"') { if (c[i] == '\\') Escape(c, ref i, text); else text.Append(c[i++]); }
                i++; all.Add(new Piece { Kind = 't', Text = text.ToString() });
            }
            else if (x == '\'') { i++; while (i < c.Length && c[i] != '\'') i += c[i] == '\\' ? 2 : 1; i++; all.Add(new Piece { Kind = 'w', Text = "'" }); }
            else if (char.IsLetterOrDigit(x) || x == '_') { int from = i; while (i < c.Length && (char.IsLetterOrDigit(c[i]) || c[i] == '_')) i++; all.Add(new Piece { Kind = 'w', Text = c.Substring(from, i - from) }); }
            else { bool two = (x == '+' && (y == '+' || y == '=')) || (x == '=' && (y == '=' || y == '>')) || (x == '&' && y == '&') || (x == '|' && y == '|') || (x == '!' && y == '='); all.Add(new Piece { Kind = 's', Text = c.Substring(i, two ? 2 : 1) }); i += two ? 2 : 1; }
        }
        return all;
    }

    private static void Escape(string c, ref int i, StringBuilder text)
    {
        char what = c[i + 1]; i += 2;
        if (what == 'u') { text.Append((char)Convert.ToInt32(c.Substring(i, 4), 16)); i += 4; }
        else text.Append(what == 'n' ? '\n' : what == 't' ? '\t' : what == 'r' ? '\r' : what == '0' ? '\0' : what);
    }

    // De acá hasta que se cierra el paréntesis: lo de adentro de otros se lee aparte y en la frase queda como un dato.
    private static void Group(List<Piece> all, ref int at, List<string> made)
    {
        var sum = new List<string>(); var loose = new List<string>(); string only = null; int parts = 0;
        Action part = () => { sum.Add(parts == 1 ? only : null); if (parts != 1 || only == null) made.AddRange(loose); loose.Clear(); only = null; parts = 0; };
        Action end = () => { if (parts > 0 || sum.Count > 0) part(); Phrase(sum, made); sum.Clear(); };
        for (; at < all.Count; at++)
        {
            Piece one = all[at];
            if (one.Kind == 't') { parts++; only = one.Text; loose.Add(one.Text); continue; }
            if (one.Kind != 's') { if (one.Text == "return" || one.Text == "else" || one.Text == "case" || one.Text == "throw") end(); else { parts++; only = null; } continue; }
            if (one.Text == "(" || one.Text == "[" || one.Text == "{") { at++; Group(all, ref at, made); parts++; only = null; if (one.Text == "{") end(); continue; }
            if (one.Text == ")" || one.Text == "]" || one.Text == "}") break;
            if (one.Text == "+") { if (parts > 0) part(); continue; }
            if (",;?:=".IndexOf(one.Text[0]) >= 0 || one.Text == "+=" || one.Text == "&&" || one.Text == "||" || one.Text == "!=") { end(); continue; }
            parts++; only = null;
        }
        end();
    }

    private static void Phrase(List<string> sum, List<string> made)
    {
        var text = new StringBuilder(); int hole = 0; bool said = false, open = false;
        foreach (string one in sum) if (one != null) { text.Append(one); said = true; open = false; } else if (!open) { text.Append('{').Append(hole++).Append('}'); open = true; }
        if (said) made.Add(text.ToString());
    }
}

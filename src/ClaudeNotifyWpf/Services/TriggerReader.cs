using System;
using System.IO;
using System.Text.Json;
using ClaudeNotify.Models;

namespace ClaudeNotify.Services;

public static class TriggerReader
{
    public static NotifyEvent? Read(string path)
    {
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(path));
            var root = doc.RootElement;
            string tipo = root.TryGetProperty("tipo", out var t) ? (t.GetString() ?? "") : "";
            return new NotifyEvent
            {
                Tipo = tipo.Equals("Stop", StringComparison.OrdinalIgnoreCase)
                       ? TipoEvento.Terminou : TipoEvento.PrecisaResposta,
                Projeto = Get(root, "projeto"),
                Cwd = Get(root, "cwd"),
                Hora = Get(root, "hora"),
                Mensagem = root.TryGetProperty("mensagem", out var m) ? m.GetString() : null
            };
        }
        catch { return null; }
    }

    private static string Get(JsonElement e, string p) =>
        e.TryGetProperty(p, out var v) ? (v.GetString() ?? "") : "";
}

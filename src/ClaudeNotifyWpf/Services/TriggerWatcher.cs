using System;
using System.IO;
using ClaudeNotify.Models;

namespace ClaudeNotify.Services;

public sealed class TriggerWatcher : IDisposable
{
    public static string Folder =>
        Path.Combine(Path.GetTempPath(), "claude-notify");

    private readonly FileSystemWatcher _fsw;
    private readonly Action<NotifyEvent> _onEvent;
    private DateTime _last = DateTime.MinValue;

    public TriggerWatcher(Action<NotifyEvent> onEvent)
    {
        _onEvent = onEvent;
        Directory.CreateDirectory(Folder);
        LimparOrfaos();

        _fsw = new FileSystemWatcher(Folder, "*.json") { EnableRaisingEvents = true };
        _fsw.Created += (_, e) => Handle(e.FullPath);

        ProcessarExistentes();
    }

    // Processa gatilhos que já estavam na pasta antes do watcher subir (evita perder eventos).
    private void ProcessarExistentes()
    {
        try
        {
            foreach (var f in Directory.GetFiles(Folder, "*.json"))
            {
                var evt = TriggerReader.Read(f);
                TryDelete(f);
                if (evt != null) _onEvent(evt);
            }
        }
        catch { }
    }

    private void Handle(string path)
    {
        // debounce simples para rajadas
        var now = DateTime.Now;
        if ((now - _last).TotalMilliseconds < 300) { TryDelete(path); return; }
        _last = now;

        System.Threading.Thread.Sleep(50); // garante escrita concluída
        var evt = TriggerReader.Read(path);
        TryDelete(path);
        if (evt != null) _onEvent(evt);
    }

    private void LimparOrfaos()
    {
        try
        {
            foreach (var f in Directory.GetFiles(Folder, "*.json"))
                if ((DateTime.Now - File.GetCreationTime(f)).TotalMinutes > 2) TryDelete(f);
        }
        catch { }
    }

    private static void TryDelete(string p) { try { File.Delete(p); } catch { } }

    public void Dispose() => _fsw.Dispose();
}

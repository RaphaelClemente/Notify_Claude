using System.Diagnostics;

namespace ClaudeNotify.Services;

public static class VsCodeLauncher
{
    public static void Open(string cwd)
    {
        if (string.IsNullOrWhiteSpace(cwd)) return;

        var barra = cwd.Replace('\\', '/');   // p/ URI
        var backs = cwd.Replace('/', '\\');    // p/ Explorer / CLI

        // 1) CLI 'code' — jeito confiável de abrir uma PASTA no VS Code
        try
        {
            Process.Start(new ProcessStartInfo { FileName = "cmd.exe", Arguments = $"/c code \"{backs}\"", CreateNoWindow = true, UseShellExecute = false });
            return;
        }
        catch { }

        // 2) protocolo vscode:// (reserva)
        try
        {
            Process.Start(new ProcessStartInfo { FileName = "vscode://file/" + barra, UseShellExecute = true });
            return;
        }
        catch { }

        // 3) fallback: Explorer
        try { Process.Start(new ProcessStartInfo { FileName = backs, UseShellExecute = true }); }
        catch { }
    }
}

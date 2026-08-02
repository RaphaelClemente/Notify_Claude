using System;
using System.IO;
using System.Text.Json;

namespace ClaudeNotify.Services;

public sealed class Config
{
    public string Posicao { get; set; } = "inferior-centro";
    public int TimeoutTerminouSeg { get; set; } = 8;
    public bool Som { get; set; } = true;

    public static string ConfigPath =>
        Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "ClaudeNotify", "config.json");

    public static Config Load()
    {
        try
        {
            if (File.Exists(ConfigPath))
            {
                var json = File.ReadAllText(ConfigPath);
                return JsonSerializer.Deserialize<Config>(json,
                    new JsonSerializerOptions { PropertyNameCaseInsensitive = true }) ?? new Config();
            }
        }
        catch { /* config inválida -> usa padrão */ }
        return new Config();
    }
}

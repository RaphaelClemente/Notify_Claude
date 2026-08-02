namespace ClaudeNotify.Models;

public enum TipoEvento { Terminou, PrecisaResposta }

public sealed class NotifyEvent
{
    public TipoEvento Tipo { get; init; }
    public string Projeto { get; init; } = "";
    public string Cwd { get; init; } = "";
    public string Hora { get; init; } = "";
    public string? Mensagem { get; init; }

    public string Inicial =>
        string.IsNullOrWhiteSpace(Projeto) ? "?" : Projeto.Trim()[..1].ToUpperInvariant();
}

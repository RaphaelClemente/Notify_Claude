# Claude Notify (Windows) — Fase 1

Notificação visual no Windows 11 quando o **Claude Code** (rodando no VS Code) termina de
responder ou precisa de resposta. Card estilizado (terracota, arredondado, **sem borda**,
acima da barra de tarefas), com **som** e botão **Abrir VS Code**.

> **Stack:** WPF (.NET 8). Escolhido depois que a versão WinUI 3 se mostrou instável
> (crash de heap intermitente) e não permitia remover a borda da janela. O WPF é estável e,
> com `AllowsTransparency`, elimina a borda.

---

## Arquitetura (3 peças)

1. **`scripts/hook-bridge.ps1`** — chamado pelos hooks `Stop`/`Notification` do Claude Code.
   Lê o `cwd`/`message` do hook (stdin) e grava um arquivo de gatilho em
   `%TEMP%\claude-notify\<hora>.json`.
2. **App WPF** (`src/ClaudeNotifyWpf`) — roda em segundo plano (ícone na bandeja). Observa a
   pasta de gatilhos e mostra o card. Reaproveita **uma** janela (mostrar/esconder) — sem churn.
3. **`config.json`** (opcional) — `%APPDATA%\ClaudeNotify\config.json`: posição, timeout, som.

**Fluxo:** Claude termina/pergunta → hook grava gatilho → app mostra o card → você clica
"Abrir VS Code" (ou some sozinho) → toca um som.

---

## Instalação em uma máquina nova

```powershell
git clone https://github.com/<seu-usuario>/claude-notify-win.git
cd claude-notify-win
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1
```

O `install.ps1` faz tudo, detectando o caminho onde a pasta foi clonada:

1. compila em `dist\` (encerra a instância antiga, que trava o `.exe`);
2. registra os hooks `Stop`, `Notification` e `PreToolUse`/`AskUserQuestion` no
   `~/.claude/settings.json` — preservando hooks de terceiros e substituindo entradas
   antigas deste app (caminhos de outra máquina);
3. cria o atalho em `Startup`;
4. inicia o app.

É **idempotente**: rodar de novo não duplica hooks. Sempre grava um backup em
`settings.json.bak-notify`.

| Flag | Efeito |
|---|---|
| `-SelfContained` | Publica com o runtime embutido (~150 MB). Use se a máquina **não** tiver .NET. |
| `-NoBuild` | Só reconfigura hooks/atalho, usando o `dist\` existente. |
| `-NoStartup` | Não cria o atalho de inicialização. |
| `-NoLaunch` | Não inicia o app ao final. |

Para remover tudo (hooks, atalho, processo — mantém a pasta):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall.ps1
```

### Pré-requisitos

- **.NET SDK 8+** para compilar. WPF vem embutido — **não** precisa do Windows App SDK.
- **.NET Desktop Runtime 8+** para rodar (o `.csproj` usa `RollForward=Major`, então o app
  roda também em máquinas que só tenham .NET 9/10). Sem .NET nenhum, use `-SelfContained`.
- **VS Code** com o CLI `code` no PATH (o botão usa `code <pasta>`).

> Sessões do Claude Code abertas **antes** da instalação não carregam os hooks — use `/hooks`
> (recarrega) ou reinicie. Sessões novas já vêm com ele ativo.

## Uso

- **Fechar o app:** duplo-clique no ícone terracota da bandeja (ou botão direito → **Sair**).
- **Desligar o som:** crie `%APPDATA%\ClaudeNotify\config.json` com `{ "som": false }`.
- **Estados:** 🟢 "Claude terminou" (some em ~8s) · 🟧 "Claude precisa de você" (fica até clicar).

---

## Estrutura

```
claude-notify-win/
├── scripts/
│   ├── install.ps1                 # compila + hooks + startup (idempotente)
│   ├── uninstall.ps1               # remove hooks + startup
│   └── hook-bridge.ps1             # chamado pelos hooks; grava o gatilho
├── src/ClaudeNotifyWpf/
│   ├── ClaudeNotifyWpf.csproj      # WPF .NET 8 (AssemblyName = ClaudeNotify)
│   ├── App.xaml(.cs)               # bootstrap + bandeja + watcher + som
│   ├── CardWindow.xaml(.cs)        # o card (transparente, arredondado, base-centro)
│   ├── Models/NotifyEvent.cs
│   ├── Services/  Config, TriggerReader, TriggerWatcher, VsCodeLauncher
│   └── Assets/  claude-logo.png, tray.ico
└── docs/superpowers/  spec + plano
```

## Escopo

**Fase 1 (feita):** notificação estável + som + abrir VS Code + bandeja + hooks + autostart.
**Futuro:** pilha multi-projeto, contagem de tokens, botões Aprovar/Negar, injeção de resposta
de volta na sessão do Claude Code (exige extensão-ponte do VS Code). Ver `docs/superpowers/`.

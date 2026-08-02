# Claude Notify (Windows) — Fase 1 — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** App WinUI 3 em segundo plano que mostra um card estilizado (terracota/acrílico, acima da barra de tarefas) quando o Claude Code termina de responder ou precisa de resposta, com botão "Abrir VS Code".

**Architecture:** Hooks do Claude Code (`Stop`/`Notification`) chamam `hook-bridge.ps1`, que grava um JSON de gatilho em `%TEMP%\claude-notify\`. O app WinUI 3 (bandeja) observa a pasta com `FileSystemWatcher`, lê o evento e exibe uma janela borderless always-on-top centralizada acima da barra. Comunicação via arquivo (sem rede).

**Tech Stack:** .NET 8, WinUI 3 (Microsoft.WindowsAppSDK) unpackaged self-contained, H.NotifyIcon.WinUI (bandeja), PowerShell (hook-bridge).

> **Nota de verificação:** este é um app de GUI. As tarefas usam **verificação manual** (compilar + rodar + observar). Não há suíte de testes automatizada rodável para a parte de UI.

---

## Estrutura de arquivos

```
claude-notify-win/
├── src/ClaudeNotify/
│   ├── ClaudeNotify.csproj          # projeto WinUI 3 unpackaged
│   ├── app.manifest                 # DPI awareness
│   ├── App.xaml / App.xaml.cs       # bootstrap, tray, watcher
│   ├── Models/NotifyEvent.cs        # modelo do evento (tipo, projeto, cwd, hora, mensagem)
│   ├── Services/Config.cs           # leitura de config.json
│   ├── Services/TriggerReader.cs    # lê/parseia JSON de gatilho
│   ├── Services/TriggerWatcher.cs   # FileSystemWatcher + debounce + limpeza de órfãos
│   ├── Services/VsCodeLauncher.cs   # abre vscode://file/<cwd> com fallback
│   ├── Services/WindowPlacer.cs     # calcula posição (inferior-centro) e aplica
│   ├── Views/CardWindow.xaml/.cs    # a janela do card
│   └── Assets/config.default.json   # config padrão
├── scripts/hook-bridge.ps1          # ponte hook -> arquivo de gatilho
└── docs/superpowers/...             # spec + este plano
```

---

## Task 0: Esqueleto WinUI 3 que roda na bandeja

**Files:**
- Create: `src/ClaudeNotify/ClaudeNotify.csproj`
- Create: `src/ClaudeNotify/app.manifest`
- Create: `src/ClaudeNotify/App.xaml`, `src/ClaudeNotify/App.xaml.cs`

- [ ] **Step 1: `ClaudeNotify.csproj`**

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>WinExe</OutputType>
    <TargetFramework>net8.0-windows10.0.19041.0</TargetFramework>
    <TargetPlatformMinVersion>10.0.17763.0</TargetPlatformMinVersion>
    <RuntimeIdentifier>win-x64</RuntimeIdentifier>
    <UseWinUI>true</UseWinUI>
    <WindowsPackageType>None</WindowsPackageType>
    <WindowsAppSDKSelfContained>true</WindowsAppSDKSelfContained>
    <SelfContained>true</SelfContained>
    <Nullable>enable</Nullable>
    <LangVersion>latest</LangVersion>
    <ApplicationManifest>app.manifest</ApplicationManifest>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.WindowsAppSDK" Version="1.6.*" />
    <PackageReference Include="Microsoft.Windows.SDK.BuildTools" Version="10.0.*" />
    <PackageReference Include="H.NotifyIcon.WinUI" Version="2.1.*" />
  </ItemGroup>
  <ItemGroup>
    <Content Include="Assets\config.default.json"><CopyToOutputDirectory>PreserveNewest</CopyToOutputDirectory></Content>
  </ItemGroup>
</Project>
```

- [ ] **Step 2: `app.manifest`** (DPI awareness — card no lugar certo em telas com escala)

```xml
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2</dpiAwareness>
    </windowsSettings>
  </application>
</assembly>
```

- [ ] **Step 3: `App.xaml`**

```xml
<Application
    x:Class="ClaudeNotify.App"
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
    <Application.Resources>
        <ResourceDictionary>
            <ResourceDictionary.MergedDictionaries>
                <XamlControlsResources xmlns="using:Microsoft.UI.Xaml.Controls" />
            </ResourceDictionary.MergedDictionaries>
        </ResourceDictionary>
    </Application.Resources>
</Application>
```

- [ ] **Step 4: `App.xaml.cs`** (mínimo — sem janela visível ainda)

```csharp
using Microsoft.UI.Xaml;

namespace ClaudeNotify;

public partial class App : Application
{
    public App() => InitializeComponent();

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        // Fase 0: sem janela. Próximas tasks adicionam bandeja e watcher.
    }
}
```

- [ ] **Step 5: Compilar e rodar**

Run: `dotnet build src/ClaudeNotify/ClaudeNotify.csproj -c Debug`
Then: `dotnet run --project src/ClaudeNotify/ClaudeNotify.csproj`
Expected: compila sem erro; processo roda sem janela (encerra com Ctrl+C / Gerenciador de Tarefas). Se faltar workload, rode `dotnet workload install` conforme a mensagem.

- [ ] **Step 6: Commit** (após `git init` no `claude-notify-win/`)

```bash
git add -A && git commit -m "chore: esqueleto WinUI 3 unpackaged que compila e roda"
```

---

## Task 1: Modelo NotifyEvent + Config

**Files:**
- Create: `src/ClaudeNotify/Models/NotifyEvent.cs`
- Create: `src/ClaudeNotify/Services/Config.cs`
- Create: `src/ClaudeNotify/Assets/config.default.json`

- [ ] **Step 1: `NotifyEvent.cs`**

```csharp
namespace ClaudeNotify.Models;

public enum TipoEvento { Terminou, PrecisaResposta }

public sealed class NotifyEvent
{
    public TipoEvento Tipo { get; init; }
    public string Projeto { get; init; } = "";
    public string Cwd { get; init; } = "";
    public string Hora { get; init; } = "";
    public string? Mensagem { get; init; }
    public string Inicial => string.IsNullOrWhiteSpace(Projeto) ? "?" : Projeto.Trim()[..1].ToUpperInvariant();
}
```

- [ ] **Step 2: `config.default.json`**

```json
{ "posicao": "inferior-centro", "timeoutTerminouSeg": 8, "som": false }
```

- [ ] **Step 3: `Config.cs`**

```csharp
using System;
using System.IO;
using System.Text.Json;

namespace ClaudeNotify.Services;

public sealed class Config
{
    public string Posicao { get; set; } = "inferior-centro";
    public int TimeoutTerminouSeg { get; set; } = 8;
    public bool Som { get; set; } = false;

    public static string ConfigPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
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
```

- [ ] **Step 4: Verificação**

Compila (`dotnet build`). Sem UI ainda. `Config.Load()` retorna padrão quando o arquivo não existe.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: modelo NotifyEvent e leitura de config"
```

---

## Task 2: TriggerReader (parseia o JSON de gatilho)

**Files:**
- Create: `src/ClaudeNotify/Services/TriggerReader.cs`

Formato do gatilho (gravado pelo hook na Task 8): `{ "tipo": "Stop"|"Notification", "projeto": "...", "cwd": "...", "hora": "HH:mm", "mensagem": "..." }`

- [ ] **Step 1: `TriggerReader.cs`**

```csharp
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
                Tipo = tipo.Equals("Stop", System.StringComparison.OrdinalIgnoreCase)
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
```

- [ ] **Step 2: Verificação manual**

Crie um arquivo `%TEMP%\claude-notify\teste.json` com um evento e, num teste rápido (ou via a UI da Task 3), confirme que `TriggerReader.Read` devolve o objeto preenchido e não lança em JSON inválido (retorna null).

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "feat: leitura/parse do arquivo de gatilho"
```

---

## Task 3: CardWindow — visual (terracota/acrílico/borderless/always-on-top)

**Files:**
- Create: `src/ClaudeNotify/Views/CardWindow.xaml`, `CardWindow.xaml.cs`

- [ ] **Step 1: `CardWindow.xaml`** (layout do card conforme mockup)

```xml
<Window
    x:Class="ClaudeNotify.Views.CardWindow"
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
    <Grid x:Name="Root" Padding="16" CornerRadius="10" Width="380">
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Border Width="44" Height="44" CornerRadius="8" Background="#d97757" VerticalAlignment="Top">
            <TextBlock x:Name="AvatarText" Text="P" FontSize="20" FontWeight="Bold"
                       Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel Grid.Column="1" Margin="12,0,0,0" Spacing="4">
            <TextBlock x:Name="ProjetoText" Text="Projeto" FontSize="15" FontWeight="SemiBold"
                       Foreground="White"/>
            <TextBlock x:Name="StatusText" Text="Status" FontSize="13" Foreground="#d97757"
                       TextWrapping="Wrap"/>
            <TextBlock x:Name="HoraText" Text="" FontSize="11" Foreground="#9AA0A6" Margin="0,2,0,0"/>
            <Button x:Name="BtnAbrir" Content="Abrir VS Code" Margin="0,8,0,0"
                    Background="#d97757" Foreground="White" BorderThickness="0"
                    Click="BtnAbrir_Click"/>
        </StackPanel>
    </Grid>
</Window>
```

- [ ] **Step 2: `CardWindow.xaml.cs`** (backdrop acrílico, borderless, always-on-top, popular dados)

```csharp
using Microsoft.UI.Xaml;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml.Media;
using ClaudeNotify.Models;

namespace ClaudeNotify.Views;

public sealed partial class CardWindow : Window
{
    private NotifyEvent _evt = new();

    public CardWindow()
    {
        InitializeComponent();
        SystemBackdrop = new DesktopAcrylicBackdrop();

        var presenter = OverlappedPresenter.Create();
        presenter.IsAlwaysOnTop = true;
        presenter.IsResizable = false;
        presenter.IsMaximizable = false;
        presenter.IsMinimizable = false;
        presenter.SetBorderAndTitleBar(false, false);
        AppWindow.SetPresenter(presenter);
        AppWindow.IsShownInSwitchers = false;
    }

    public void Bind(NotifyEvent e)
    {
        _evt = e;
        AvatarText.Text = e.Inicial;
        ProjetoText.Text = string.IsNullOrWhiteSpace(e.Projeto) ? "(sem projeto)" : e.Projeto;
        HoraText.Text = e.Hora;
        if (e.Tipo == TipoEvento.Terminou)
        {
            StatusText.Text = "Claude terminou";
            StatusText.Foreground = new SolidColorBrush(Microsoft.UI.Colors.LightGreen);
        }
        else
        {
            StatusText.Text = "Claude precisa de você"
                + (string.IsNullOrWhiteSpace(e.Mensagem) ? "" : $": {e.Mensagem}");
            StatusText.Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xd9, 0x77, 0x57));
        }
        BtnAbrir.IsEnabled = !string.IsNullOrWhiteSpace(e.Cwd);
    }

    private void BtnAbrir_Click(object sender, RoutedEventArgs args) { /* Task 6 */ }
}
```

- [ ] **Step 3: Mostrar o card com um evento fixo (teste visual)**

Temporariamente, no `App.OnLaunched`, crie um `CardWindow`, chame `Bind(new NotifyEvent{ Tipo=TipoEvento.PrecisaResposta, Projeto="Controle Despesas", Hora="11:36", Mensagem="aprovar comando?" })` e `Activate()`.

Run: `dotnet run --project src/ClaudeNotify/ClaudeNotify.csproj`
Expected: aparece um card escuro translúcido, avatar terracota "C", "Controle Despesas", status terracota, botão "Abrir VS Code". (Posição/tamanho ainda tosco — ajustado na Task 4.)

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: CardWindow visual (acrilico, borderless, always-on-top)"
```

---

## Task 4: WindowPlacer — posição inferior-centro acima da barra

**Files:**
- Create: `src/ClaudeNotify/Services/WindowPlacer.cs`

- [ ] **Step 1: `WindowPlacer.cs`**

```csharp
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Windows.Graphics;

namespace ClaudeNotify.Services;

public static class WindowPlacer
{
    // Centraliza horizontalmente e ancora na base da work area (acima da barra de tarefas).
    public static void PlaceBottomCenter(Window window, int margemBaixo = 12)
    {
        var aw = window.AppWindow;
        var area = DisplayArea.GetFromWindowId(aw.Id, DisplayAreaFallback.Primary).WorkArea;
        int w = aw.Size.Width;
        int h = aw.Size.Height;
        int x = area.X + (area.Width - w) / 2;
        int y = area.Y + area.Height - h - margemBaixo;
        aw.Move(new PointInt32(x, y));
    }
}
```

- [ ] **Step 2: Chamar após Activate**

No teste da Task 3, após `Activate()`, chame `WindowPlacer.PlaceBottomCenter(card)`. Pode ser necessário chamar depois que o layout mediu o tamanho (ex.: no evento `Root.Loaded` ou após um pequeno delay via `DispatcherQueue`). Se o tamanho vier 0, defina `card.AppWindow.Resize(new SizeInt32(412, 150))` antes de posicionar.

- [ ] **Step 3: Verificação**

Run app. Expected: o card aparece **centralizado horizontalmente, logo acima da barra de tarefas**.

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: posicionamento inferior-centro do card"
```

---

## Task 5: Dismiss (timeout terminou / persiste precisa-de-você)

**Files:**
- Modify: `src/ClaudeNotify/Views/CardWindow.xaml.cs`

- [ ] **Step 1: Adicionar auto-dismiss no `Bind` conforme o tipo**

Adicione ao final de `Bind(...)`:

```csharp
        if (e.Tipo == TipoEvento.Terminou)
        {
            var timer = DispatcherQueue.CreateTimer();
            timer.Interval = System.TimeSpan.FromSeconds(_timeoutTerminouSeg);
            timer.IsRepeating = false;
            timer.Tick += (_, _) => { timer.Stop(); Close(); };
            timer.Start();
        }
        // PrecisaResposta: não fecha sozinho (fica até clique/fechar).
```

E um campo + setter: `private int _timeoutTerminouSeg = 8;` com `public void SetTimeout(int s) => _timeoutTerminouSeg = s;` (chamado com o valor da Config antes do `Bind`).

- [ ] **Step 2: Verificação**

Evento `Terminou` some sozinho após ~8s; evento `PrecisaResposta` permanece na tela.

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "feat: auto-dismiss por tipo de evento"
```

---

## Task 6: VsCodeLauncher — botão Abrir VS Code

**Files:**
- Create: `src/ClaudeNotify/Services/VsCodeLauncher.cs`
- Modify: `src/ClaudeNotify/Views/CardWindow.xaml.cs` (`BtnAbrir_Click`)

- [ ] **Step 1: `VsCodeLauncher.cs`**

```csharp
using System;
using System.Diagnostics;

namespace ClaudeNotify.Services;

public static class VsCodeLauncher
{
    public static void Open(string cwd)
    {
        if (string.IsNullOrWhiteSpace(cwd)) return;
        var uri = "vscode://file/" + cwd.Replace('\\', '/');
        try { Launch(uri); }
        catch
        {
            // fallback: abre a pasta no Explorer
            try { Launch(cwd); } catch { /* nada a fazer */ }
        }
    }

    private static void Launch(string target) =>
        Process.Start(new ProcessStartInfo { FileName = target, UseShellExecute = true });
}
```

- [ ] **Step 2: Ligar no clique** (substituir o corpo de `BtnAbrir_Click`)

```csharp
    private void BtnAbrir_Click(object sender, RoutedEventArgs args)
    {
        Services.VsCodeLauncher.Open(_evt.Cwd);
        Close();
    }
```

- [ ] **Step 3: Verificação**

Com um evento com `cwd` válido, clicar "Abrir VS Code" abre/foca o VS Code na pasta e o card fecha. Sem VS Code registrado, abre a pasta no Explorer.

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: botao Abrir VS Code (vscode://) com fallback"
```

---

## Task 7: TriggerWatcher — observar a pasta e exibir o card

**Files:**
- Create: `src/ClaudeNotify/Services/TriggerWatcher.cs`
- Modify: `src/ClaudeNotify/App.xaml.cs`

- [ ] **Step 1: `TriggerWatcher.cs`**

```csharp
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
    }

    private void Handle(string path)
    {
        // debounce simples (rajadas)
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
```

- [ ] **Step 2: Ligar no `App.xaml.cs`** (substituir `OnLaunched`)

```csharp
using Microsoft.UI.Dispatching;
using ClaudeNotify.Models;
using ClaudeNotify.Services;
using ClaudeNotify.Views;

// campos:
private TriggerWatcher? _watcher;
private CardWindow? _card;
private Config _config = Config.Load();
private DispatcherQueue? _dq;

protected override void OnLaunched(LaunchActivatedEventArgs args)
{
    _dq = DispatcherQueue.GetForCurrentThread();
    _watcher = new TriggerWatcher(evt => _dq!.TryEnqueue(() => Mostrar(evt)));
}

private void Mostrar(NotifyEvent evt)
{
    _card?.Close();                    // substitui card atual
    _card = new CardWindow();
    _card.SetTimeout(_config.TimeoutTerminouSeg);
    _card.Bind(evt);
    _card.Activate();
    WindowPlacer.PlaceBottomCenter(_card);
}
```

Remova o card de teste fixo da Task 3.

- [ ] **Step 3: Verificação end-to-end (manual)**

Com o app rodando, crie manualmente `%TEMP%\claude-notify\t1.json`:
```json
{ "tipo": "Notification", "projeto": "Controle Despesas", "cwd": "C:/Users/FAELZINHO/Documents/Codigos/Claude", "hora": "11:36", "mensagem": "aprovar comando?" }
```
Expected: o card aparece na posição certa; o arquivo é apagado. Crie outro com `"tipo":"Stop"` → card verde some em ~8s.

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: watcher da pasta de gatilhos exibindo o card"
```

---

## Task 8: Ícone na bandeja (sair)

**Files:**
- Modify: `src/ClaudeNotify/App.xaml.cs`

- [ ] **Step 1: Criar o TaskbarIcon (H.NotifyIcon) no `OnLaunched`**

```csharp
using H.NotifyIcon;

// campo:
private TaskbarIcon? _tray;

// no fim de OnLaunched:
_tray = new TaskbarIcon { ToolTipText = "Claude Notify" };
var menu = new Microsoft.UI.Xaml.Controls.MenuFlyout();
var sair = new Microsoft.UI.Xaml.Controls.MenuFlyoutItem { Text = "Sair" };
sair.Click += (_, _) => { _tray?.Dispose(); _watcher?.Dispose(); Exit(); };
menu.Items.Add(sair);
_tray.ContextFlyout = menu;
_tray.ForceCreate();
```

(Se `H.NotifyIcon.WinUI` pedir um ícone `.ico`, adicione `Assets/tray.ico` e referencie via `IconSource`. Ajuste conforme a versão do pacote.)

- [ ] **Step 2: Verificação**

App rodando mostra ícone na bandeja; menu "Sair" encerra o processo.

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "feat: icone na bandeja com opcao Sair"
```

---

## Task 9: hook-bridge.ps1

**Files:**
- Create: `scripts/hook-bridge.ps1`

- [ ] **Step 1: `hook-bridge.ps1`**

```powershell
param([ValidateSet('Stop','Notification')][string]$Tipo = 'Stop')

# Lê o JSON do hook no stdin (Claude Code envia cwd, message, etc.)
$raw = [Console]::In.ReadToEnd()
$cwd = ''; $msg = ''
try {
    $obj = $raw | ConvertFrom-Json
    if ($obj.cwd)     { $cwd = [string]$obj.cwd }
    if ($obj.message) { $msg = [string]$obj.message }
} catch { }

if (-not $cwd) { $cwd = (Get-Location).Path }
$projeto = Split-Path $cwd -Leaf

$dir = Join-Path $env:TEMP 'claude-notify'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$payload = [ordered]@{
    tipo     = $Tipo
    projeto  = $projeto
    cwd      = $cwd
    hora     = (Get-Date -Format 'HH:mm')
    mensagem = $msg
}
$file = Join-Path $dir ((Get-Date -Format 'yyyyMMddHHmmssfff') + '.json')
$json = $payload | ConvertTo-Json -Compress
[System.IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($false)))
```

- [ ] **Step 2: Verificação**

Run: `'{"cwd":"C:/Users/FAELZINHO/Documents/Codigos/Claude","message":"aprovar?"}' | powershell -NoProfile -File scripts/hook-bridge.ps1 -Tipo Notification`
Expected: cria um `.json` em `%TEMP%\claude-notify\` com os campos certos. Com o app rodando, o card aparece.

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "feat: hook-bridge.ps1 grava gatilho a partir do stdin do hook"
```

---

## Task 10: Configurar os hooks do Claude Code + teste end-to-end real

**Files:**
- Modify: `~/.claude/settings.json` (nível usuário) — usar a skill `update-config` para editar com segurança.

- [ ] **Step 1: Adicionar os hooks** (mesclar no `settings.json` existente; caminho absoluto do script)

```jsonc
"hooks": {
  "Stop": [
    { "hooks": [ { "type": "command",
      "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"C:\\Users\\FAELZINHO\\Documents\\Codigos\\Claude\\claude-notify-win\\scripts\\hook-bridge.ps1\" -Tipo Stop" } ] }
  ],
  "Notification": [
    { "hooks": [ { "type": "command",
      "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"C:\\Users\\FAELZINHO\\Documents\\Codigos\\Claude\\claude-notify-win\\scripts\\hook-bridge.ps1\" -Tipo Notification" } ] }
  ]
}
```

> Confirmar a sintaxe exata de hooks do Claude Code (matcher/formato) via a skill `update-config` ou o agente `claude-code-guide` antes de aplicar.

- [ ] **Step 2: Verificação end-to-end real**

Com o app rodando: abra o Claude Code no VS Code, mande um prompt, espere terminar → deve aparecer o card verde "Claude terminou". Provoque uma pergunta/permissão → card terracota "Claude precisa de você".

- [ ] **Step 3: Commit** (se versionar um exemplo de settings)

```bash
git add -A && git commit -m "docs: exemplo de configuracao dos hooks"
```

---

## Task 11 (opcional): Inicialização automática + build de release

- [ ] **Step 1:** `dotnet publish src/ClaudeNotify/ClaudeNotify.csproj -c Release -r win-x64` → gera o `.exe` self-contained.
- [ ] **Step 2:** Criar atalho do `.exe` em `shell:startup` (pasta Inicializar) para subir com o Windows.
- [ ] **Step 3:** Verificar que, após reiniciar, o app sobe sozinho e continua notificando.

---

## Notas / dívidas conscientes
- APIs específicas do WinUI 3 (presenter borderless, `DesktopAcrylicBackdrop`, H.NotifyIcon) podem exigir ajuste fino no primeiro compile — não foi possível compilar no ambiente do assistente.
- Injeção de resposta, pilha multi-projeto, tokens e Aprovar/Negar ficam para fases futuras (ver spec).
- Refino possível: só notificar `Stop` quando o VS Code não estiver em foco.

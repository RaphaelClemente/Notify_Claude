using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using Hardcodet.Wpf.TaskbarNotification;
using ClaudeNotify.Models;
using ClaudeNotify.Services;

namespace ClaudeNotify;

public partial class App : Application
{
    private TriggerWatcher? _watcher;
    private CardWindow? _card;
    private TaskbarIcon? _tray;
    private readonly Config _config = Config.Load();

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        ShutdownMode = ShutdownMode.OnExplicitShutdown;   // não sai quando o card fecha

        _card = new CardWindow();
        SetupTray();
        MostrarInfo("Claude Notify", "Monitorando…");
        _watcher = new TriggerWatcher(evt => Dispatcher.Invoke(() => Mostrar(evt)));
    }

    private void MostrarInfo(string titulo, string subtitulo)
    {
        if (_card == null) return;
        _card.BindInfo(titulo, subtitulo);
        _card.MostrarNaBase();
    }

    private void Mostrar(NotifyEvent evt)
    {
        if (_card == null) return;
        _card.SetTimeout(_config.TimeoutTerminouSeg);
        _card.Bind(evt);
        _card.MostrarNaBase();
        if (_config.Som) TocarSom(evt.Tipo);
    }

    private static void TocarSom(TipoEvento tipo)
    {
        try
        {
            if (tipo == TipoEvento.PrecisaResposta)
                System.Media.SystemSounds.Exclamation.Play();
            else
                System.Media.SystemSounds.Asterisk.Play();
        }
        catch { }
    }

    private void SetupTray()
    {
        _tray = new TaskbarIcon
        {
            ToolTipText = "Claude Notify — duplo clique para sair",
            IconSource = new BitmapImage(new Uri("pack://application:,,,/Assets/tray.ico"))
        };

        var menu = new ContextMenu();
        var sair = new MenuItem { Header = "Sair" };
        sair.Click += (_, _) => Quit();
        menu.Items.Add(sair);
        _tray.ContextMenu = menu;

        _tray.TrayMouseDoubleClick += (_, _) => Quit();
    }

    private void Quit()
    {
        try { _tray?.Dispose(); } catch { }
        try { _watcher?.Dispose(); } catch { }
        Shutdown();
    }
}

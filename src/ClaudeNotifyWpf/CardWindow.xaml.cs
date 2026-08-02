using System;
using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;
using ClaudeNotify.Models;
using ClaudeNotify.Services;

namespace ClaudeNotify;

public partial class CardWindow : Window
{
    private NotifyEvent _evt = new();
    private int _timeoutTerminouSeg = 8;
    private DispatcherTimer? _timer;

    private static readonly Brush Terracota = new SolidColorBrush(Color.FromRgb(0xD9, 0x77, 0x57));
    private static readonly Brush Verde = new SolidColorBrush(Color.FromRgb(0x90, 0xEE, 0x90));

    public CardWindow()
    {
        InitializeComponent();
    }

    public void SetTimeout(int s) => _timeoutTerminouSeg = s;

    public void Bind(NotifyEvent e)
    {
        PararTimer();
        _evt = e;
        BtnAbrir.Visibility = Visibility.Visible;
        ProjetoText.Text = string.IsNullOrWhiteSpace(e.Projeto) ? "(sem projeto)" : e.Projeto;
        HoraText.Text = e.Hora;

        if (e.Tipo == TipoEvento.Terminou)
        {
            StatusText.Text = "Claude terminou";
            StatusText.Foreground = Verde;
        }
        else
        {
            StatusText.Text = "Claude precisa de você"
                + (string.IsNullOrWhiteSpace(e.Mensagem) ? "" : $": {e.Mensagem}");
            StatusText.Foreground = Terracota;
        }

        BtnAbrir.IsEnabled = !string.IsNullOrWhiteSpace(e.Cwd);

        if (e.Tipo == TipoEvento.Terminou)
            Agendar(_timeoutTerminouSeg);   // "terminou" some; "precisa" fica até clicar
    }

    // Card informativo (ex.: "iniciado") — sem botão, some sozinho.
    public void BindInfo(string titulo, string subtitulo)
    {
        PararTimer();
        ProjetoText.Text = titulo;
        StatusText.Text = subtitulo;
        StatusText.Foreground = Verde;
        HoraText.Text = "";
        BtnAbrir.Visibility = Visibility.Collapsed;
        Agendar(4);
    }

    public void MostrarNaBase()
    {
        Show();
        UpdateLayout();   // garante ActualWidth/Height medidos
        var wa = SystemParameters.WorkArea;
        Left = wa.Left + (wa.Width - ActualWidth) / 2;   // centro horizontal
        Top = wa.Bottom - ActualHeight - 12;             // acima da barra
        Topmost = true;
    }

    private void Agendar(int seg)
    {
        PararTimer();
        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seg) };
        _timer.Tick += (_, _) => { PararTimer(); Hide(); };
        _timer.Start();
    }

    private void PararTimer()
    {
        if (_timer != null) { _timer.Stop(); _timer = null; }
    }

    private void BtnAbrir_Click(object sender, RoutedEventArgs e)
    {
        VsCodeLauncher.Open(_evt.Cwd);
        Hide();
    }
}

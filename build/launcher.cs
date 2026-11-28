// Essentials.exe - abre o Essentials.ps1 que está na mesma pasta, sem janela de console.
// O manifesto pede administrador, então o Windows mostra o UAC uma única vez.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Essentials")]
[assembly: AssemblyProduct("Essentials")]
[assembly: AssemblyCompany("JoaoLatczuk")]
[assembly: AssemblyCopyright("JoaoLatczuk")]
[assembly: AssemblyDescription("Instalador pós-formatação")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class Launcher
{
    [STAThread]
    static int Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "Essentials.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("Não encontrei o Essentials.ps1 em:\n" + dir +
                "\n\nO Essentials.exe precisa ficar na mesma pasta que o Essentials.ps1, o apps.json e a pasta lib.",
                "Essentials", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }

        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
            @"WindowsPowerShell\v1.0\powershell.exe");
        var psi = new ProcessStartInfo(ps,
            "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WorkingDirectory = dir
        };
        try { Process.Start(psi); }
        catch (Exception e)
        {
            MessageBox.Show("Não foi possível abrir o PowerShell:\n" + e.Message, "Essentials",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        return 0;
    }
}

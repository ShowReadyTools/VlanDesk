using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    private static int Main()
    {
        try
        {
            string script;
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("VlanDesk.Script"))
            using (var reader = new StreamReader(stream, Encoding.UTF8)) script = reader.ReadToEnd();
            // Script travels through a private redirected pipe, never a temporary file
            // or command-line argument. Only the fixed bootstrap is encoded.
            string bootstrap = "[Console]::InputEncoding = [Text.Encoding]::UTF8; " +
                "try { $source = [Console]::In.ReadToEnd(); & ([scriptblock]::Create($source)) } " +
                "catch { Add-Type -AssemblyName System.Windows.Forms; " +
                "[void][Windows.Forms.MessageBox]::Show($_.ToString(),'VlanDesk startup error'); exit 1 }";
            var start = new ProcessStartInfo();
            start.FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
                @"WindowsPowerShell\v1.0\powershell.exe");
            start.Arguments = "-NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand " +
                Convert.ToBase64String(Encoding.Unicode.GetBytes(bootstrap));
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            start.RedirectStandardInput = true;
            start.RedirectStandardOutput = true;
            start.RedirectStandardError = true;
            var errors = new StringBuilder();
            using (var process = new Process())
            {
                process.StartInfo = start;
                process.OutputDataReceived += delegate { };
                process.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
                { if (e.Data != null) { lock (errors) { if (errors.Length < 16000) errors.AppendLine(e.Data); } } };
                process.Start();
                process.BeginOutputReadLine(); process.BeginErrorReadLine();
                byte[] bytes = new UTF8Encoding(false).GetBytes(script);
                process.StandardInput.BaseStream.Write(bytes, 0, bytes.Length);
                process.StandardInput.BaseStream.Flush(); process.StandardInput.Close();
                process.WaitForExit();
                if (process.ExitCode != 0 && errors.Length > 0)
                    MessageBox.Show(errors.ToString(), "VlanDesk error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return process.ExitCode;
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "VlanDesk could not start", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}

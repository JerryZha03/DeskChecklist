using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

namespace DeskChecklist
{
    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            try
            {
                string root = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "DesktopChecklist");
                Directory.CreateDirectory(root);

                string ps1 = Path.Combine(root, "checklist.ps1");

                // 把内嵌脚本解出来（内容变了才写，避免无谓 IO）
                string embedded = ReadResource("checklist.ps1");
                bool needWrite = true;
                if (File.Exists(ps1))
                {
                    try { needWrite = File.ReadAllText(ps1, Encoding.UTF8) != embedded; }
                    catch { needWrite = true; }
                }
                if (needWrite)
                {
                    try
                    {
                        File.WriteAllText(ps1, embedded, new UTF8Encoding(true));
                    }
                    catch
                    {
                        // 目录不可写（只读介质 / 权限受限）时，若已有脚本就沿用它
                        if (!File.Exists(ps1)) throw;
                    }
                }

                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.System),
                    @"WindowsPowerShell\v1.0\powershell.exe");
                psi.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + ps1 + "\"";
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.WorkingDirectory = root;
                Process.Start(psi);
            }
            catch (Exception ex)
            {
                MessageBox.Show(ex.Message, "DeskChecklist", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        private static string ReadResource(string name)
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            string match = null;
            foreach (string n in asm.GetManifestResourceNames())
            {
                if (n.EndsWith(name, StringComparison.OrdinalIgnoreCase)) { match = n; break; }
            }
            if (match == null) throw new InvalidOperationException("embedded resource not found: " + name);

            using (Stream s = asm.GetManifestResourceStream(match))
            using (StreamReader r = new StreamReader(s, Encoding.UTF8, true))
            {
                return r.ReadToEnd();
            }
        }
    }
}

using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

namespace FolonLauncher
{
    static class Program
    {
        static string MyGames = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "My Games");
        static string LocalApp = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        static string GameDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');

        [STAThread]
        static int Main(string[] args)
        {
            if (args.Any(a => string.Equals(a, "--restore-steam", StringComparison.OrdinalIgnoreCase)))
            {
                if (IsFalloutRunning())
                {
                    MessageBox.Show("Fallout4.exe is currently running. Close the game before restoring profiles.", "Fallout: London Launcher", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return 1;
                }
                SwapPair(MyGames, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: false);
                SwapPair(LocalApp, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: false);
                return 0;
            }

            if (args.Length >= 2 && string.Equals(args[0], "--test-swap", StringComparison.OrdinalIgnoreCase))
            {
                string testRoot = args[1];
                string testDocs = Path.Combine(testRoot, "MyGames");
                string testLocal = Path.Combine(testRoot, "LocalApp");
                bool toLondon = args.Length < 3 || !string.Equals(args[2], "restore", StringComparison.OrdinalIgnoreCase);
                SwapPair(testDocs, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon);
                SwapPair(testLocal, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon);
                return 0;
            }

            if (IsFalloutRunning())
            {
                MessageBox.Show("Fallout4.exe is already running.", "Fallout: London Launcher", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return 1;
            }

            string f4se = Path.Combine(GameDir, "f4se_loader.exe");
            if (!File.Exists(f4se))
            {
                MessageBox.Show("f4se_loader.exe not found in:\n" + GameDir, "Fallout: London Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }

            bool swappedDocs = false;
            bool swappedLocal = false;
            try
            {
                swappedDocs = SwapPair(MyGames, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: true);
                swappedLocal = SwapPair(LocalApp, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: true);

                // Ensure Steam stays inside this isolated folder rather than jumping to original Steam install
                string appidTxt = Path.Combine(GameDir, "steam_appid.txt");
                if (File.Exists(Path.Combine(GameDir, "steam_api64.dll")) && !File.Exists(appidTxt))
                {
                    File.WriteAllText(appidTxt, "377160");
                }

                // Ensure plugins.txt enables LondonWorldSpace in active LocalAppData\Fallout4
                string localFo4 = Path.Combine(LocalApp, "Fallout4");
                Directory.CreateDirectory(localFo4);
                string pluginsTxt = Path.Combine(localFo4, "plugins.txt");
                if (!File.Exists(pluginsTxt) || !File.ReadAllText(pluginsTxt).Contains("LondonWorldSpace.esm"))
                {
                    string basePlugins = "*LondonWorldSpace.esm\r\n*LondonWorldSpace-DLCBlock.esp\r\n";
                    if (File.Exists(Path.Combine(GameDir, "Data", "FOLON_QuestBugfixes.esp")))
                    {
                        basePlugins += "*FOLON_QuestBugfixes.esp\r\n";
                    }
                    File.WriteAllText(pluginsTxt, basePlugins);
                }

                var psi = new ProcessStartInfo
                {
                    FileName = f4se,
                    Arguments = File.Exists(Path.Combine(GameDir, "steam_api64.dll")) ? "-forcesteamloader" : "",
                    WorkingDirectory = GameDir,
                    UseShellExecute = false
                };
                using (var p = Process.Start(psi))
                {
                    if (p != null) p.WaitForExit();
                }

                // Wait for Fallout4.exe spawned by f4se_loader to start and then exit
                for (int i = 0; i < 30 && !IsFalloutRunning(); i++)
                    Thread.Sleep(500);
                while (IsFalloutRunning())
                    Thread.Sleep(1500);
            }
            catch (Exception ex)
            {
                MessageBox.Show("Launcher error:\n" + ex.Message, "Fallout: London Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            finally
            {
                if (swappedDocs || Directory.Exists(Path.Combine(MyGames, "Fallout4_SteamCC")))
                    SwapPair(MyGames, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: false);
                if (swappedLocal || Directory.Exists(Path.Combine(LocalApp, "Fallout4_SteamCC")))
                    SwapPair(LocalApp, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: false);
            }
            return 0;
        }

        static bool IsFalloutRunning()
        {
            return Process.GetProcessesByName("Fallout4").Length > 0;
        }

        static bool SwapPair(string parent, string activeName, string steamBakName, string londonName, bool toLondon)
        {
            Directory.CreateDirectory(parent);
            string active = Path.Combine(parent, activeName);
            string steamBak = Path.Combine(parent, steamBakName);
            string london = Path.Combine(parent, londonName);

            if (toLondon)
            {
                if (!Directory.Exists(london) && Directory.Exists(steamBak))
                {
                    // Previous session crashed while London was active; active IS already London
                    return true;
                }
                if (Directory.Exists(active))
                {
                    if (Directory.Exists(steamBak))
                    {
                        // Merge/preserve safety: do not overwrite an existing backup; assume active is Steam if london exists -> rename uniquely
                        string rescue = steamBak + "_prev_" + DateTime.Now.ToString("yyyyMMddHHmmss");
                        Directory.Move(active, rescue);
                    }
                    else
                    {
                        Directory.Move(active, steamBak);
                    }
                }
                else
                {
                    Directory.CreateDirectory(steamBak);
                }

                if (Directory.Exists(london))
                    Directory.Move(london, active);
                else
                    Directory.CreateDirectory(active);
                return true;
            }
            else
            {
                if (Directory.Exists(steamBak))
                {
                    if (Directory.Exists(active))
                    {
                        if (Directory.Exists(london))
                        {
                            string rescue = london + "_prev_" + DateTime.Now.ToString("yyyyMMddHHmmss");
                            Directory.Move(london, rescue);
                        }
                        Directory.Move(active, london);
                    }
                    Directory.Move(steamBak, active);
                }
                return true;
            }
        }
    }
}


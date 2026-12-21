using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Fallout: London Standalone Launcher")]
[assembly: AssemblyDescription("Profile-isolating F4SE launcher for Fallout: London")]
[assembly: AssemblyProduct("Fallout: London Standalone Dual-Installer")]
[assembly: AssemblyVersion("1.1.4.0")]
[assembly: AssemblyFileVersion("1.1.4.0")]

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

            if (args.Length >= 2 && string.Equals(args[0], "--test-icon", StringComparison.OrdinalIgnoreCase))
            {
                int targetPid;
                if (!int.TryParse(args[1], out targetPid)) return 2;
                int holdMs = 3000;
                if (args.Length >= 3) int.TryParse(args[2], out holdMs);
                string testIco = Path.Combine(GameDir, "Fallout4_london_icon.ico");
                string testExe = Process.GetCurrentProcess().MainModule.FileName;
                using (var iconMgr = new TaskbarIconSession(testIco, testExe, "Fallout: London"))
                {
                    for (int i = 0; i < 40; i++)
                    {
                        if (iconMgr.ApplyToPid(targetPid) > 0) break;
                        Thread.Sleep(100);
                    }
                    if (iconMgr.AppliedCount == 0) return 3;
                    Thread.Sleep(holdMs);
                }
                return 0;
            }

            bool noProfileSwap = args.Any(a => string.Equals(a, "--no-profile-swap", StringComparison.OrdinalIgnoreCase));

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
            string icoPath = Path.Combine(GameDir, "Fallout4_london_icon.ico");
            string selfExe = Process.GetCurrentProcess().MainModule.FileName;
            try
            {
                if (!noProfileSwap)
                {
                    swappedDocs = SwapPair(MyGames, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: true);
                    swappedLocal = SwapPair(LocalApp, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: true);
                }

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

                using (var iconSession = new TaskbarIconSession(icoPath, selfExe, "Fallout: London"))
                {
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
                    for (int i = 0; i < 60 && !IsFalloutRunning(); i++)
                        Thread.Sleep(500);
                    while (IsFalloutRunning())
                    {
                        iconSession.ApplyToProcessName("Fallout4");
                        Thread.Sleep(iconSession.AppliedCount > 0 ? 1500 : 250);
                    }
                }
            }
            catch (Exception ex)
            {
                MessageBox.Show("Launcher error:\n" + ex.Message, "Fallout: London Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            finally
            {
                if (!noProfileSwap)
                {
                    if (swappedDocs || Directory.Exists(Path.Combine(MyGames, "Fallout4_SteamCC")))
                        SwapPair(MyGames, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: false);
                    if (swappedLocal || Directory.Exists(Path.Combine(LocalApp, "Fallout4_SteamCC")))
                        SwapPair(LocalApp, "Fallout4", "Fallout4_SteamCC", "Fallout4_London", toLondon: false);
                }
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

    /// <summary>
    /// Keeps loaded HICON handles alive while applying WM_SETICON and AppUserModel taskbar properties
    /// to target game windows so Windows Taskbar displays the top-hat Vault Boy icon instead of Fallout4.exe's.
    /// </summary>
    sealed class TaskbarIconSession : IDisposable
    {
        readonly string _icoPath;
        readonly string _exePath;
        readonly string _displayName;
        readonly HashSet<IntPtr> _styledHwnds = new HashSet<IntPtr>();
        IntPtr _hBig;
        IntPtr _hSmall;
        bool _iconsLoaded;

        public int AppliedCount { get { return _styledHwnds.Count; } }

        public TaskbarIconSession(string icoPath, string exePath, string displayName)
        {
            _icoPath = icoPath;
            _exePath = exePath;
            _displayName = displayName;
        }

        public void ApplyToProcessName(string processName)
        {
            foreach (var proc in Process.GetProcessesByName(processName))
            {
                try { ApplyToPid(proc.Id); }
                catch { }
                finally { proc.Dispose(); }
            }
        }

        public int ApplyToPid(int pid)
        {
            if (!_iconsLoaded) LoadIcons();
            int newlyStyled = 0;
            EnumWindows(delegate(IntPtr hwnd, IntPtr lParam)
            {
                if (_styledHwnds.Contains(hwnd)) return true;
                uint wpid;
                GetWindowThreadProcessId(hwnd, out wpid);
                if (wpid != (uint)pid) return true;
                if (!IsWindowVisible(hwnd)) return true;
                if (GetWindow(hwnd, GW_OWNER) != IntPtr.Zero) return true;

                if (ApplyToWindow(hwnd))
                {
                    _styledHwnds.Add(hwnd);
                    newlyStyled++;
                }
                return true;
            }, IntPtr.Zero);
            return newlyStyled;
        }

        void LoadIcons()
        {
            _iconsLoaded = true;
            if (string.IsNullOrEmpty(_icoPath) || !File.Exists(_icoPath)) return;
            _hBig = LoadImage(IntPtr.Zero, _icoPath, IMAGE_ICON, 256, 256, LR_LOADFROMFILE);
            if (_hBig == IntPtr.Zero)
                _hBig = LoadImage(IntPtr.Zero, _icoPath, IMAGE_ICON, 48, 48, LR_LOADFROMFILE);
            _hSmall = LoadImage(IntPtr.Zero, _icoPath, IMAGE_ICON, 16, 16, LR_LOADFROMFILE);
        }

        bool ApplyToWindow(IntPtr hwnd)
        {
            bool any = false;
            UIntPtr result;
            if (_hBig != IntPtr.Zero)
            {
                SendMessageTimeout(hwnd, WM_SETICON, (IntPtr)ICON_BIG, _hBig, SMTO_ABORTIFHUNG, 500, out result);
                any = true;
            }
            if (_hSmall != IntPtr.Zero)
            {
                SendMessageTimeout(hwnd, WM_SETICON, (IntPtr)ICON_SMALL, _hSmall, SMTO_ABORTIFHUNG, 500, out result);
                any = true;
            }

            try
            {
                Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
                object storeObj;
                int hr = SHGetPropertyStoreForWindow(hwnd, ref iid, out storeObj);
                if (hr == 0 && storeObj != null)
                {
                    IPropertyStore store = (IPropertyStore)storeObj;
                    try
                    {
                        Guid appUserModel = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
                        SetPropString(store, appUserModel, 5, "Fallout.London.Game");
                        if (!string.IsNullOrEmpty(_icoPath) && File.Exists(_icoPath))
                            SetPropString(store, appUserModel, 3, _icoPath + ",0");
                        if (!string.IsNullOrEmpty(_exePath))
                            SetPropString(store, appUserModel, 2, "\"" + _exePath + "\"");
                        if (!string.IsNullOrEmpty(_displayName))
                            SetPropString(store, appUserModel, 4, _displayName);
                        store.Commit();
                        any = true;
                    }
                    finally
                    {
                        Marshal.ReleaseComObject(store);
                    }
                }
            }
            catch { }

            return any;
        }

        static void SetPropString(IPropertyStore store, Guid fmtid, uint pid, string value)
        {
            PropertyKey pk = new PropertyKey { fmtid = fmtid, pid = pid };
            PropVariant pv = new PropVariant
            {
                vt = VT_LPWSTR,
                p = Marshal.StringToCoTaskMemUni(value)
            };
            try { store.SetValue(ref pk, ref pv); }
            finally { PropVariantClear(ref pv); }
        }

        public void Dispose()
        {
            if (_hBig != IntPtr.Zero) { DestroyIcon(_hBig); _hBig = IntPtr.Zero; }
            if (_hSmall != IntPtr.Zero) { DestroyIcon(_hSmall); _hSmall = IntPtr.Zero; }
        }

        const uint IMAGE_ICON = 1;
        const uint LR_LOADFROMFILE = 0x0010;
        const uint WM_SETICON = 0x0080;
        const int ICON_SMALL = 0;
        const int ICON_BIG = 1;
        const uint SMTO_ABORTIFHUNG = 0x0002;
        const uint GW_OWNER = 4;
        const ushort VT_LPWSTR = 31;

        delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);

        [DllImport("user32.dll", SetLastError = true)]
        static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll", SetLastError = true)]
        static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("user32.dll")]
        static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        static extern IntPtr GetWindow(IntPtr hWnd, uint uCmd);

        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr LoadImage(IntPtr hInst, string lpszName, uint uType, int cxDesired, int cyDesired, uint fuLoad);

        [DllImport("user32.dll")]
        static extern bool DestroyIcon(IntPtr hIcon);

        [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);

        [DllImport("shell32.dll")]
        static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object propertyStore);

        [DllImport("ole32.dll")]
        static extern int PropVariantClear(ref PropVariant pvar);

        [StructLayout(LayoutKind.Sequential)]
        struct PropertyKey
        {
            public Guid fmtid;
            public uint pid;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct PropVariant
        {
            public ushort vt;
            public ushort wReserved1;
            public ushort wReserved2;
            public ushort wReserved3;
            public IntPtr p;
            public IntPtr p2;
        }

        [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPropertyStore
        {
            int GetCount(out uint cProps);
            int GetAt(uint iProp, out PropertyKey pkey);
            int GetValue(ref PropertyKey key, out PropVariant pv);
            int SetValue(ref PropertyKey key, ref PropVariant pv);
            int Commit();
        }
    }
}


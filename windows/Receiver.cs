// SPDX-License-Identifier: GPL-2.0-only
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;

namespace Antenna {
    sealed class Channel {
        internal readonly string Name;
        internal readonly int Number, ServiceId;
        internal readonly bool Video;
        internal readonly List<int> Frequencies = new List<int>();
        internal string Key { get { return Number + "/" + Name.ToUpperInvariant(); } }
        public override string ToString() {
            return (Number == 0 ? "—" : Number.ToString()).PadLeft(3) + "     " + Name;
        }

        private Channel(string name, int number, int id, bool video) {
            Name = name; Number = number; ServiceId = id; Video = video;
        }

        internal static List<Channel> Parse(IEnumerable<string> lines) {
            var map = new Dictionary<string, Channel>();
            foreach (string line in lines) {
                var a = line.Split('\t');
                int f, id, n;
                if (a.Length != 6 || a[0] != "CH" || !int.TryParse(a[1], out f) ||
                    !int.TryParse(a[2], out id) || !int.TryParse(a[3], out n) ||
                    f < 174000 || f > 694000 || id < 1 || id > 65535 || n < 0 || n > 1023 ||
                    (a[4] != "0" && a[4] != "1") || string.IsNullOrWhiteSpace(a[5])) continue;
                var entry = new Channel(a[5].Trim(), n, id, a[4] == "1");
                Channel ch;
                if (!map.TryGetValue(entry.Key, out ch)) map[entry.Key] = ch = entry;
                if (id == ch.ServiceId && !ch.Frequencies.Contains(f)) ch.Frequencies.Add(f);
            }
            return map.Values.OrderBy(ch => ch.Number == 0 ? int.MaxValue : ch.Number)
                .ThenBy(ch => ch.Name).ToList();
        }
    }

    static class Files {
        internal static readonly string Root = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Antenna");
        internal static readonly string Firmware = Path.Combine(Root, "firmware");
        // Reuse earlier versions' files so upgrades retain channels and favorites.
        static string UserFile(string name, string oldName) {
            var legacy = Path.Combine(Root, oldName);
            return File.Exists(legacy) ? legacy : Path.Combine(Root, name);
        }
        internal static readonly string Stations = UserFile("Channels.tsv", "Canali.tsv");
        internal static readonly string Stars = UserFile("Favorites.txt", "Preferiti.txt");
        const string BaseUrl = "https://raw.githubusercontent.com/LibreELEC/dvb-firmware/" +
            "90261ae2934329f6ca84dd6c72d10d0777bf4b0e/firmware/";
        static readonly Dictionary<string,string> Images = new Dictionary<string,string> {
            {"drxd-a2-1.1.fw","fcf3665c18bbddaf9f0cc9250d14e7ab3ba5f5ffbf6d8f5d94d325645fac4f09"},
            {"drxd-b1-1.1.fw","ff314e564fa60fe7bdd97f91546888f23b059782b460cdde2ade22779cd34174"},
            {"xc3028-v27.fw","0d4cfd7974a19a94f4d42eb2d160d5a3e71cca1cfa61bd2cc063cf3f36ffd32e"}
        };
        static bool Valid(string file, string sha) {
            if (!File.Exists(file) || new FileInfo(file).Length > 70000) return false;
            using (var h = SHA256.Create())
            using (var f = File.OpenRead(file))
                return BitConverter.ToString(h.ComputeHash(f)).Replace("-","").ToLowerInvariant() == sha;
        }
        internal static bool Ready() {
            return Images.All(p => Valid(Path.Combine(Firmware, p.Key), p.Value));
        }
        internal static async Task Fetch() {
            Directory.CreateDirectory(Firmware);
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            using (var client = new WebClient()) {
                foreach (var pair in Images) {
                    var path = Path.Combine(Firmware, pair.Key);
                    if (Valid(path, pair.Value)) continue;
                    var tmp = path + "." + Guid.NewGuid() + ".part";
                    try {
                        await client.DownloadFileTaskAsync(new Uri(BaseUrl + pair.Key), tmp);
                        if (!Valid(tmp, pair.Value)) throw new InvalidDataException("SHA-256 mismatch for " + pair.Key);
                        Replace(tmp, path);
                    } finally { File.Delete(tmp); }
                }
            }
        }
        static void Replace(string tmp, string file) {
            if (File.Exists(file)) File.Replace(tmp, file, null);
            else File.Move(tmp, file);
        }
        internal static void Save(string path, IEnumerable<string> lines) {
            Directory.CreateDirectory(Root);
            var temp = path + "." + Guid.NewGuid();
            try {
                File.WriteAllLines(temp, lines, new UTF8Encoding(false));
                Replace(temp, path);
            } finally { File.Delete(temp); }
        }
        internal static string[] Load(string path) {
            return File.Exists(path) ? File.ReadAllLines(path, Encoding.UTF8) : new string[0];
        }
    }

    // The helper owns the USB interface. Its stdout is always a binary TS stream.
    sealed class Receiver : IDisposable {
        readonly Process process = new Process();
        internal Stream Transport { get { return process.StandardOutput.BaseStream; } }
        internal Receiver(string argument) {
            var exe = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "tuner.exe");
            var cfg = new ProcessStartInfo(exe, argument) {
                UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardInput = true, RedirectStandardOutput = true,
                RedirectStandardError = true, StandardErrorEncoding = Encoding.UTF8
            };
            cfg.EnvironmentVariables["ANTENNA_FW"] = Files.Firmware;
            process.StartInfo = cfg;
            try { process.Start(); } catch { process.Dispose(); throw; }
        }
        internal async Task<int> Monitor(Action<string> onLine) {
            string line;
            while ((line = await process.StandardError.ReadLineAsync()) != null) onLine(line);
            await Task.Run(() => process.WaitForExit());
            return process.ExitCode;
        }
        internal void Cancel() {
            try { process.StandardInput.Close(); } catch (IOException) {}
        }
        internal void WaitOrKill() {
            if (!process.WaitForExit(2200)) {
                try { process.Kill(); } catch (InvalidOperationException) {}
                process.WaitForExit();
            }
        }
        public void Dispose() { process.Dispose(); }
    }
}

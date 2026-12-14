// SPDX-License-Identifier: GPL-2.0-only
using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

namespace Antenna {
    static class Test {
        [STAThread] static int Main(string[] args) {
            try { return Verify(args); }
            catch (Exception ex) { Console.Error.WriteLine(ex); return 1; }
        }
        static int Verify(string[] args) {
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.ThrowException);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            using (var form = new MainWindow()) {
                form.Show();
                Application.DoEvents();
                if (!form.IsHandleCreated || !form.Visible) throw new Exception("The window did not open.");
                if (!form.Text.Contains("Pinnacle PCTV Hybrid Pro 330e") ||
                    !form.Controls.OfType<Panel>().SelectMany(p => p.Controls.OfType<Button>())
                         .Any(b => b.Text == "Scan for Channels"))
                    throw new Exception("Missing tuner model or English scan button.");
                Console.WriteLine("OK WinForms, tuner model and English controls");
            }
            var lines = File.ReadAllLines(args[2]);
            var actual = Channel.Parse(lines);
            if (actual.Count != 1 || actual[0].Name != "Antenna Test" ||
                actual[0].ServiceId != 101 || !actual[0].Video) throw new Exception("Unexpected DVB service.");
            var more = lines.Concat(lines.Select(x => x.Replace("546000", "666000")))
                            .Concat(new [] {"CH\t610000\t5\t5\t1\tTest 5", "CH\t-1\t0\t1\t1\tBad"});
            var parsed = Channel.Parse(more);
            if (parsed.Count != 2 || parsed[0].Number != 5 || parsed[1].Frequencies.Count != 2)
                throw new Exception("Channel sorting or grouping failed.");
            Console.WriteLine("OK PAT, PMT, SDT, channel list and alternative frequencies");
            using (var stream = File.OpenRead(args[1]))
            using (var player = new Player(stream, actual[0].ServiceId, IntPtr.Zero, args[0])) {
                player.Volume(0);
                for (int i=0; i<100; ++i) {
                    Thread.Sleep(100);
                    var s = player.Stats();
                    if (s[6] > 4 && s[7] > 4) {
                        Console.WriteLine("OK libVLC video={0}, audio={1}", s[6], s[7]);
                        return 0;
                    }
                }
                throw new Exception("Audio or video decoding failed.");
            }
        }
    }
}

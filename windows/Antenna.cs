// SPDX-License-Identifier: GPL-2.0-only
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace Antenna {
    sealed class MainWindow : Form {
        const int TunerNoSignal = 3; // Exit status from driver/tuner.c
        static readonly Color Ink = Color.FromArgb(16, 25, 36);
        static readonly Color Accent = Color.FromArgb(84, 226, 194);
        static readonly Color Slate = Color.FromArgb(32, 48, 65);
        readonly Panel side = new Panel(), controls = new Panel(), screen = new Panel();
        readonly TextBox query = new TextBox();
        readonly ListBox list = new ListBox();
        readonly Label info = new Label(), status = new Label(), count = new Label();
        readonly Button scan, firmware, star, mute, watch;
        readonly TrackBar volume = new TrackBar();
        readonly CheckBox favorites = new CheckBox();
        readonly ProgressBar progress = new ProgressBar();
        readonly System.Windows.Forms.Timer tick = new System.Windows.Forms.Timer();
        readonly SemaphoreSlim transition = new SemaphoreSlim(1);
        List<Channel> all = new List<Channel>();
        HashSet<string> stars = new HashSet<string>();
        Channel current;
        Receiver receiver;
        Player player;
        Task<int> monitor;
        bool scanning, closing, readyToClose, muted, full, fetching;
        FormWindowState previousState;
        Rectangle previousBounds;
        int attempt, lastFrame, stalled;

        static Button ButtonAt(Control parent, string caption, int x, int y, int width, Action action) {
            var b = new Button { Text = caption, Height = 34, Width = width, Left = x, Top = y,
                BackColor = Slate, ForeColor = Color.White, FlatStyle = FlatStyle.Flat, Cursor = Cursors.Hand };
            b.FlatAppearance.BorderSize = 0;
            b.Click += delegate { action(); };
            parent.Controls.Add(b);
            return b;
        }

        internal MainWindow() {
            Text = "Antenna — Pinnacle PCTV Hybrid Pro 330e";
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            StartPosition = FormStartPosition.CenterScreen;
            Font = new Font("Segoe UI", 10);
            ForeColor = Color.White;
            BackColor = Ink;
            KeyPreview = true;
            ClientSize = new Size(1160, 670);
            MinimumSize = new Size(1000, 550);
            AutoScaleMode = AutoScaleMode.Dpi;

            side.BackColor = Color.FromArgb(21, 31, 44);
            side.Dock = DockStyle.Left; side.Width = 280;
            side.Controls.Add(new Label { Text = "Antenna", AutoSize = true, Left = 14, Top = 14,
                ForeColor = Accent, Font = new Font(Font.FontFamily, 21, FontStyle.Bold) });
            side.Controls.Add(new Label { Text = "Search by name or number", AutoSize = true, Left = 17, Top = 62 });
            query.SetBounds(18, 88, 244, 30); query.BackColor = Slate; query.ForeColor = Color.White;
            query.AccessibleName = "Find Channel"; query.TextChanged += delegate { Filter(); };
            side.Controls.Add(query);
            favorites.SetBounds(18, 120, 244, 26); favorites.Text = "Favorites only";
            favorites.CheckedChanged += delegate { Filter(); }; side.Controls.Add(favorites);
            list.BackColor = side.BackColor; list.ForeColor = Color.White; list.BorderStyle = BorderStyle.None;
            list.IntegralHeight = false; list.Font = new Font("Segoe UI", 11);
            list.AccessibleName = "Channels"; list.DrawMode = DrawMode.OwnerDrawFixed; list.ItemHeight = 36;
            list.DrawItem += DrawStation;
            list.MouseClick += delegate(object sender, MouseEventArgs e) {
                if (list.IndexFromPoint(e.Location) != ListBox.NoMatches) PlaySelection();
            };
            list.KeyDown += delegate(object sender, KeyEventArgs e) {
                if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; PlaySelection(); }
            };
            query.KeyDown += delegate(object sender, KeyEventArgs e) {
                if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; PlaySelection(); }
            };
            side.Controls.Add(list);
            count.ForeColor = Color.LightSteelBlue; side.Controls.Add(count);
            scan = ButtonAt(side, "Scan for Channels", 16, 0, 248, StartScan);
            scan.BackColor = Color.FromArgb(20,114,101);
            firmware = ButtonAt(side, "Firmware", 16, 0, 248, Download);
            progress.Maximum = 36; progress.Visible = false; side.Controls.Add(progress);
            side.Resize += delegate { ResizeSide(); };
            controls.Height = 90; controls.Dock = DockStyle.Bottom;
            status.ForeColor = Accent; status.AutoEllipsis = true;
            controls.Controls.Add(status);
            ButtonAt(controls, "◀", 14, 43, 40, delegate { Step(-1); }).AccessibleName = "Previous Channel";
            watch = ButtonAt(controls, "Watch", 60, 43, 94, delegate {
                if (receiver != null) Stop(); else PlaySelection();
            });
            ButtonAt(controls, "▶", 160, 43, 40, delegate { Step(1); }).AccessibleName = "Next Channel";
            star = ButtonAt(controls, "☆ Favorite", 214, 43, 118, Favorite);
            mute = ButtonAt(controls, "Audio", 346, 43, 84, delegate { muted = !muted; Level(); });
            volume.SetBounds(435, 43, 118, 34); volume.TickStyle = TickStyle.None;
            volume.Maximum = 100; volume.Value = 55; volume.AccessibleName = "Volume";
            volume.Scroll += delegate { muted = false; Level(); };
            controls.Controls.Add(volume);
            ButtonAt(controls, "Full Screen", 560, 43, 119, Fullscreen);
            controls.Resize += delegate { status.SetBounds(16, 10, controls.Width - 30, 26); };
            screen.Dock = DockStyle.Fill; screen.BackColor = Color.Black;
            info.Font = new Font("Segoe UI", 14); info.Padding = new Padding(36);
            info.Dock = DockStyle.Fill; info.TextAlign = ContentAlignment.MiddleCenter;
            info.BackColor = Color.FromArgb(11,18,29); screen.Controls.Add(info);
            Controls.Add(screen); Controls.Add(controls); Controls.Add(side);
            ResizeSide();
            tick.Interval = 1000; tick.Tick += delegate { CheckPlayback(); };
            FormClosing += OnClose;
            all = Channel.Parse(Files.Load(Files.Stations));
            stars = new HashSet<string>(Files.Load(Files.Stars));
            Filter(); Home(); Level();
        }

        void ResizeSide() {
            int h = side.ClientSize.Height;
            list.SetBounds(12, 155, 256, Math.Max(50, h-285));
            count.SetBounds(17, h-124, 249, 24);
            progress.SetBounds(16, h-100, 248, 6);
            scan.Top = h-87; firmware.Top = h-45;
        }
        void DrawStation(object sender, DrawItemEventArgs e) {
            if (e.Index < 0 || e.Index >= list.Items.Count) return;
            var ch = (Channel)list.Items[e.Index];
            bool marked = (e.State & DrawItemState.Selected) != 0;
            using (var brush = new SolidBrush(marked ? Slate : list.BackColor)) e.Graphics.FillRectangle(brush, e.Bounds);
            string label = ch.ToString() + (stars.Contains(ch.Key) ? "  ★" : "");
            TextRenderer.DrawText(e.Graphics, label, list.Font, e.Bounds,
                ch == current ? Accent : Color.White,
                TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }
        void Filter() {
            var q = query.Text.Trim().Replace(" ", "");
            list.BeginUpdate(); list.Items.Clear();
            foreach (var ch in all) {
                if (favorites.Checked && !stars.Contains(ch.Key)) continue;
                if (ch.Name.Replace(" ","").IndexOf(q, StringComparison.OrdinalIgnoreCase) < 0 &&
                    !ch.Number.ToString().StartsWith(q)) continue;
                list.Items.Add(ch);
            }
            if (list.Items.Count > 0) list.SelectedIndex =
                current != null && list.Items.Contains(current) ? list.Items.IndexOf(current) : 0;
            list.EndUpdate();
            count.Text = list.Items.Count == 1 ? "1 channel available" : list.Items.Count + " channels available";
            star.Text = current != null && stars.Contains(current.Key) ? "★ Favorite" : "☆ Favorite";
        }
        void Favorite() {
            if (current == null) return;
            if (!stars.Add(current.Key)) stars.Remove(current.Key);
            try { Files.Save(Files.Stars, stars); } catch (Exception ex) { MessageBox.Show(this, ex.Message); }
            Filter();
        }
        void Message(string text) { info.Text = text; info.Visible = true; info.BringToFront(); }
        void Home() {
            status.Text = "Pinnacle PCTV Hybrid Pro 330e    ·    DVB-T";
            Message(all.Count == 0 ? "Connect your antenna and Pinnacle PCTV Hybrid Pro 330e.\n\nClick Scan for Channels to get started."
                                   : "Choose a channel to start watching or listening.");
        }
        void Level() {
            int value = muted ? 0 : volume.Value;
            mute.Text = value == 0 ? "Unmute" : "Audio " + value;
            if (player != null) player.Volume(value);
        }
        void Step(int delta) {
            if (list.Items.Count == 0 || scanning) return;
            list.SelectedIndex = (list.SelectedIndex + list.Items.Count + delta) % list.Items.Count;
            PlaySelection();
        }
        void PlaySelection() {
            var ch = list.SelectedItem as Channel;
            if (ch != null && !scanning) Switch(ch, 0, false);
        }
        void StartScan() {
            if (scanning) Stop();
            else Switch(null, 0, true);
        }
        void Stop() { Switch(null, 0, false); }

        async Task<bool> EnsureFirmware(bool explicitRequest) {
            if (Files.Ready()) {
                if (explicitRequest) MessageBox.Show(this, "All three firmware files are present and verified.");
                return true;
            }
            if (MessageBox.Show(this, "Download the three firmware files for the Pinnacle PCTV Hybrid Pro 330e from LibreELEC on GitHub? " +
                "Antenna will verify the files and save them in " + Files.Firmware + ".",
                "Pinnacle PCTV 330e Firmware", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes)
                return false;
            fetching = true; firmware.Enabled = scan.Enabled = watch.Enabled = false;
            status.Text = "Downloading and verifying firmware…";
            try { await Files.Fetch(); }
            finally {
                fetching = false; firmware.Enabled = scan.Enabled = watch.Enabled = true;
                status.Text = "Pinnacle PCTV Hybrid Pro 330e    ·    DVB-T";
            }
            if (explicitRequest) MessageBox.Show(this, "Firmware verified. You can now scan for channels.");
            return true;
        }
        async void Download() {
            if (fetching || receiver != null) return;
            try { await EnsureFirmware(true); } catch(Exception ex) { Message(ex.Message); }
        }
        async void Switch(Channel ch, int index, bool search) {
            if (closing || fetching) return;
            await transition.WaitAsync();
            try {
                await Release();
                Home();
                if (closing || (!search && ch == null) || !await EnsureFirmware(false) || closing) return;
                scanning = search; current = ch; attempt = index;
                string argument = search ? "scan" : ch.Frequencies[index].ToString();
                receiver = new Receiver(argument);
                var running = receiver;
                var lines = new List<string>();
                string error = null;
                scan.Text = search ? "Cancel Scan" : "Scan for Channels";
                watch.Text = "Stop"; firmware.Enabled = false;
                progress.Value = 0; progress.Visible = search;
                star.Text = ch != null && stars.Contains(ch.Key) ? "★ Favorite" : "☆ Favorite";
                list.Invalidate();
                Message(search ? "Scanning for DVB-T channels…" : ch.Name + "\n\nStarting the tuner…");
                status.Text = search ? "Scanning" : Station() + "    ·    Tuning";
                monitor = running.Monitor(delegate(string line) {
                    if (receiver != running) return;
                    if (line.StartsWith("ERROR ", StringComparison.Ordinal)) error = line.Substring("ERROR ".Length);
                    if (search && line.StartsWith("CH\t")) lines.Add(line);
                    if (search && line.StartsWith("SCAN ")) {
                        var parts = line.Split(' ');
                        progress.Value = int.Parse(parts[1])-1;
                        status.Text = String.Format("Frequency {0} of 36    ·    {1:0.0} MHz    ·    Found {2}",
                            parts[1], int.Parse(parts[2])/1000.0, lines.Count);
                    }
                });
                if (!search) {
                    player = new Player(running.Transport, ch.ServiceId, screen.Handle, null);
                    Level(); lastFrame = stalled = 0; tick.Start();
                }
                Observe(running, monitor, lines, delegate { return error; });
            } catch (Exception ex) {
                await ReleaseAfterError(ex.Message);
            } finally { transition.Release(); }
        }

        string Station() {
            return String.Format("{0}    ·    {1:0.0} MHz    ·    DVB-T", current.Name, current.Frequencies[attempt]/1000.0);
        }
        async void Observe(Receiver running, Task<int> result, List<string> lines, Func<string> error) {
            string failure = null; int code = -1;
            try { code = await result; failure = error(); } catch (Exception ex) { failure = ex.Message; }
            if (running != receiver || closing) return;
            await transition.WaitAsync();
            try {
                if (running != receiver || closing) return;
                bool wasScan = scanning;
                await Release();
                Home();
                if (wasScan && code == 0) {
                    var found = Channel.Parse(lines);
                    if (found.Count == 0) Message("No channels found. Check your antenna.\nYour previous list is unchanged.");
                    else {
                        Files.Save(Files.Stations, lines);
                        all = found; query.Clear(); favorites.Checked = false; Filter();
                        Message((all.Count == 1 ? "1 channel saved" : all.Count + " channels saved") + "\n\nSelect a channel to start watching or listening.");
                    }
                } else if (!wasScan && code == TunerNoSignal &&
                    attempt+1 < current.Frequencies.Count) Switch(current, attempt+1, false);
                else Message(failure ?? "The tuner stopped. Check the PCTV 330e and try again.");
            } catch (Exception ex) { Message(ex.Message); }
            finally { transition.Release(); }
        }
        void CheckPlayback() {
            if (player == null) return;
            int[] stats = player.Stats();
            int frames = current.Video ? stats[8] : stats[7];
            if (frames > lastFrame) {
                if (lastFrame == 0) {
                    Level();
                    status.Text = "●  LIVE    ·    " + Station();
                    if (current.Video) info.Visible = false;
                    else Message(current.Name + "\n\nLive radio");
                }
                lastFrame = frames; stalled = 0;
            } else if (++stalled >= 18) {
                tick.Stop();
                if (attempt + 1 < current.Frequencies.Count) Switch(current, attempt+1, false);
                else NoStream();
            }
        }
        async void NoStream() {
            var running = receiver;
            await transition.WaitAsync();
            try {
                if (receiver == running) await ReleaseAfterError("No stream. Check your antenna or choose another channel.");
            } finally { transition.Release(); }
        }
        async Task ReleaseAfterError(string text) { await Release(); Home(); Message(text); }
        async Task Release() {
            tick.Stop();
            var old = receiver; receiver = null;
            var media = player; player = null;
            var completion = monitor; monitor = null;
            if (old != null) {
                old.Cancel();
                // Stop the producer before joining VLC's blocking pipe reader.
                await Task.Run(delegate { old.WaitOrKill(); if (media != null) media.Dispose(); });
                try { if (completion != null) await completion; } catch (IOException) {}
                old.Dispose();
            }
            scanning = false; progress.Visible = false; scan.Text = "Scan for Channels";
            watch.Text = "Watch"; firmware.Enabled = true;
        }
        async void OnClose(object sender, FormClosingEventArgs e) {
            if (readyToClose) return;
            e.Cancel = true;
            if (closing) return;
            closing = true;
            await Task.Yield();
            await transition.WaitAsync();
            try { await Release(); } finally { readyToClose = true; transition.Release(); Close(); }
        }
        void Fullscreen() {
            if (!full) {
                previousState = WindowState; previousBounds = Bounds;
                var bounds = Screen.FromControl(this).Bounds;
                WindowState = FormWindowState.Normal; FormBorderStyle = FormBorderStyle.None;
                side.Visible = controls.Visible = false; Bounds = bounds;
            } else {
                FormBorderStyle = FormBorderStyle.Sizable;
                side.Visible = controls.Visible = true;
                Bounds = previousBounds; WindowState = previousState;
            }
            full = !full;
        }
        protected override bool ProcessCmdKey(ref Message msg, Keys key) {
            if (key == Keys.F11 || (key == Keys.Escape && full)) { Fullscreen(); return true; }
            if (key == Keys.PageUp || key == Keys.PageDown) { Step(key == Keys.PageUp ? -1 : 1); return true; }
            if (key == (Keys.Control | Keys.F)) { if(full) Fullscreen(); query.Focus(); return true; }
            if (key == (Keys.Control | Keys.M)) { muted = !muted; Level(); return true; }
            return base.ProcessCmdKey(ref msg, key);
        }
    }

    static class Program {
        [STAThread] static int Main(string[] args) {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try {
                using (var mutex = new Mutex(true, "Local\\Antenna.PCTV330e", out created)) {
                    if (!created) { MessageBox.Show("Antenna is already running."); return 0; }
                    Application.Run(new MainWindow());
                }
                return 0;
            } catch(Exception ex) { MessageBox.Show(ex.Message, "Antenna"); return 1; }
        }
        static bool created;
    }
}

// SPDX-License-Identifier: GPL-2.0-only
using System;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace Antenna {
    // libVLC 3.x x64. Keep the read delegate alive until the media has stopped.
    sealed class Player : IDisposable {
        const string Dll = "libvlc.dll";
        const CallingConvention C = CallingConvention.Cdecl;
        [UnmanagedFunctionPointer(C)]
        delegate IntPtr Reader(IntPtr opaque, IntPtr buffer, UIntPtr length);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr LoadLibraryEx(string path, IntPtr file, uint flags);
        [DllImport(Dll, CallingConvention=C)] static extern IntPtr libvlc_new(int argc, [In] string[] args);
        [DllImport(Dll, CallingConvention=C)] static extern IntPtr libvlc_media_new_callbacks(
            IntPtr vlc, IntPtr open, Reader read, IntPtr seek, IntPtr close, IntPtr opaque);
        [DllImport(Dll, CallingConvention=C)] static extern void libvlc_media_add_option(IntPtr m, string opt);
        [DllImport(Dll, CallingConvention=C)] static extern IntPtr libvlc_media_player_new_from_media(IntPtr m);
        [DllImport(Dll, CallingConvention=C)] static extern void libvlc_media_player_set_hwnd(IntPtr p, IntPtr hwnd);
        [DllImport(Dll, CallingConvention=C)] static extern int libvlc_media_player_play(IntPtr p);
        [DllImport(Dll, CallingConvention=C)] static extern int libvlc_audio_set_volume(IntPtr p, int volume);
        [DllImport(Dll, CallingConvention=C)] static extern void libvlc_audio_set_mute(IntPtr p, int mute);
        [DllImport(Dll, CallingConvention=C)] static extern int libvlc_media_get_stats(IntPtr m, [Out] int[] stats);
        [DllImport(Dll, CallingConvention=C)] static extern void libvlc_media_player_stop(IntPtr p);
        [DllImport(Dll, CallingConvention=C)] static extern void libvlc_media_player_release(IntPtr p);
        [DllImport(Dll, CallingConvention=C)] static extern void libvlc_media_release(IntPtr m);
        [DllImport(Dll, CallingConvention=C)] static extern void libvlc_release(IntPtr vlc);
        static bool loaded;
        static readonly IntPtr Nil = IntPtr.Zero;
        readonly Stream input;
        readonly Reader callback;
        readonly byte[] scratch = new byte[188*256];
        IntPtr vlc, media, player;

        static void Load(string overridePath) {
            if (loaded) return;
            var standard = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                                        "VideoLAN", "VLC");
            var dir = overridePath ?? (Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\VideoLAN\VLC",
                                                       "InstallDir", null) as string) ?? standard;
            string dll = Path.Combine(dir, Dll);
            if (!Path.IsPathRooted(dir) || !File.Exists(dll) ||
                LoadLibraryEx(dll, Nil, 0x1100) == Nil)
                throw new InvalidOperationException("Installa VLC 3 per Windows a 64 bit da videolan.org, poi riapri Antenna.");
            Environment.SetEnvironmentVariable("VLC_PLUGIN_PATH", Path.Combine(dir, "plugins"));
            loaded = true;
        }

        internal Player(Stream stream, int sid, IntPtr hwnd, string testVlc) {
            Load(testVlc);
            input = stream;
            callback = Read;
            string[] args = testVlc == null
                ? new[] {"--no-video-title-show","--no-osd","--no-metadata-network-access"}
                : new[] {"--vout=dummy","--aout=dummy","--avcodec-hw=none","--no-metadata-network-access"};
            try {
                vlc = libvlc_new(args.Length, args);
                Check(vlc);
                media = libvlc_media_new_callbacks(vlc, Nil, callback, Nil, Nil, Nil);
                Check(media);
                libvlc_media_add_option(media, ":demux=ts");
                libvlc_media_add_option(media, ":program=" + sid);
                libvlc_media_add_option(media, ":live-caching=650");
                player = libvlc_media_player_new_from_media(media);
                Check(player);
                if (hwnd != Nil) libvlc_media_player_set_hwnd(player, hwnd);
                if (libvlc_media_player_play(player) < 0) throw new IOException("Riproduzione non riuscita.");
            } catch { Dispose(); throw; }
        }
        static void Check(IntPtr ptr) {
            if (ptr == Nil) throw new IOException("Impossibile inizializzare VLC a 64 bit.");
        }
        IntPtr Read(IntPtr unused, IntPtr target, UIntPtr len) {
            try {
                int count = input.Read(scratch, 0, (int)Math.Min((ulong)scratch.Length, len.ToUInt64()));
                if (count > 0) Marshal.Copy(scratch, 0, target, count);
                return new IntPtr(count);
            } catch (Exception) { return new IntPtr(-1); }
        }
        internal void Volume(int value) {
            libvlc_audio_set_volume(player, value);
            libvlc_audio_set_mute(player, value == 0 ? 1 : 0);
        }
        // libvlc_media_stats_t consists of 15 consecutive 32-bit fields in VLC 3.
        internal int[] Stats() {
            var stats = new int[15];
            libvlc_media_get_stats(media, stats);
            return stats;
        }
        public void Dispose() {
            if (player != Nil) {
                libvlc_media_player_stop(player);
                libvlc_media_player_release(player);
                player = Nil;
            }
            if (media != Nil) { libvlc_media_release(media); media = Nil; }
            if (vlc != Nil) { libvlc_release(vlc); vlc = Nil; }
            GC.KeepAlive(callback);
        }
    }
}

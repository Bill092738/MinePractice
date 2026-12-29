using System;
using System.Runtime.InteropServices;

namespace MinePractice
{
    /// <summary>
    /// The system's "open a file" dialog, which Perspex alpha2 doesn't have:
    /// GTK's on Linux, the common dialog on Windows (untested there, like the
    /// rest of the Windows build).
    /// </summary>
    internal static class FilePicker
    {
        /// <summary>The full path of the file the player chose, or null.</summary>
        /// <param name="pattern">Which files to show, such as "*.mrpack".</param>
        public static string? Open(string title, string description, string pattern)
        {
#if PERSPEX_GTK
            var s = Strings.Current;
            var dialog = new Gtk.FileChooserDialog(title, null, Gtk.FileChooserAction.Open,
                s.Cancel, Gtk.ResponseType.Cancel, s.Open, Gtk.ResponseType.Accept);
            try
            {
                var filter = new Gtk.FileFilter { Name = description };
                filter.AddPattern(pattern);
                dialog.AddFilter(filter);
                dialog.Modal = true;
                return dialog.Run() == (int)Gtk.ResponseType.Accept ? dialog.Filename : null;
            }
            finally
            {
                dialog.Destroy();
            }
#else
            const int MaxPath = 32768;
            var buffer = Marshal.AllocHGlobal(MaxPath * 2);
            try
            {
                Marshal.WriteInt16(buffer, 0);
                var request = new OpenFileName
                {
                    StructSize = Marshal.SizeOf(typeof(OpenFileName)),
                    Filter = description + "\0" + pattern + "\0\0",
                    File = buffer,
                    MaxFile = MaxPath,
                    Title = title,
                    Flags = FileMustExist | PathMustExist | NoChangeDir | Explorer,
                };
                return GetOpenFileName(ref request) ? Marshal.PtrToStringUni(buffer) : null;
            }
            finally
            {
                Marshal.FreeHGlobal(buffer);
            }
#endif
        }

#if !PERSPEX_GTK
        private const int NoChangeDir = 0x8;
        private const int PathMustExist = 0x800;
        private const int FileMustExist = 0x1000;
        private const int Explorer = 0x80000;

        [DllImport("comdlg32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetOpenFileNameW")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetOpenFileName(ref OpenFileName request);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct OpenFileName
        {
            public int StructSize;
            public IntPtr Owner;
            public IntPtr Instance;
            public string Filter;
            public string? CustomFilter;
            public int MaxCustomFilter;
            public int FilterIndex;
            public IntPtr File;
            public int MaxFile;
            public string? FileTitle;
            public int MaxFileTitle;
            public string? InitialDir;
            public string Title;
            public int Flags;
            public short FileOffset;
            public short FileExtension;
            public string? DefaultExtension;
            public IntPtr CustomData;
            public IntPtr Hook;
            public string? TemplateName;
            public IntPtr Reserved;
            public int Reserved2;
            public int FlagsEx;
        }
#endif
    }
}

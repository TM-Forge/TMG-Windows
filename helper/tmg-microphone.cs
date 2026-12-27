// Owner: Time And Time Studio
// tmg-microphone — tiny Windows microphone helper for TMG Sound Tool.
// Uses the Windows multimedia waveIn API (winmm.dll) to list capture devices
// and stream raw 48 kHz mono s16le PCM to stdout. No external dependencies.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

static class TmgMicrophone
{
    const uint WAVE_MAPPER = 0xFFFFFFFF;
    const uint CALLBACK_FUNCTION = 0x00030000;
    const uint WIM_DATA = 0x3C0;
    const ushort WAVE_FORMAT_PCM = 1;
    const int SAMPLE_RATE = 48000;
    const int CHANNELS = 1;
    const int BITS = 16;
    const int BUFFER_COUNT = 8;
    const int BUFFER_MS = 20;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct WAVEINCAPS
    {
        public ushort wMid;
        public ushort wPid;
        public uint vDriverVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szPname;
        public uint dwFormats;
        public ushort wChannels;
        public ushort wReserved1;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    struct WAVEFORMATEX
    {
        public ushort wFormatTag;
        public ushort nChannels;
        public uint nSamplesPerSec;
        public uint nAvgBytesPerSec;
        public ushort nBlockAlign;
        public ushort wBitsPerSample;
        public ushort cbSize;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct WAVEHDR
    {
        public IntPtr lpData;
        public uint dwBufferLength;
        public uint dwBytesRecorded;
        public IntPtr dwUser;
        public uint dwFlags;
        public uint dwLoops;
        public IntPtr lpNext;
        public IntPtr reserved;
    }

    delegate void WaveInProc(IntPtr hwi, uint uMsg, IntPtr dwInstance, IntPtr dwParam1, IntPtr dwParam2);

    [DllImport("winmm.dll")]
    static extern uint waveInGetNumDevs();

    [DllImport("winmm.dll", CharSet = CharSet.Unicode)]
    static extern uint waveInGetDevCaps(UIntPtr uDeviceID, out WAVEINCAPS pwic, uint cbwic);

    [DllImport("winmm.dll")]
    static extern uint waveInOpen(out IntPtr phwi, uint uDeviceID, ref WAVEFORMATEX pwfx, WaveInProc dwCallback, IntPtr dwInstance, uint fdwOpen);

    [DllImport("winmm.dll")]
    static extern uint waveInPrepareHeader(IntPtr hwi, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    static extern uint waveInUnprepareHeader(IntPtr hwi, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    static extern uint waveInAddBuffer(IntPtr hwi, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    static extern uint waveInStart(IntPtr hwi);

    [DllImport("winmm.dll")]
    static extern uint waveInStop(IntPtr hwi);

    [DllImport("winmm.dll")]
    static extern uint waveInReset(IntPtr hwi);

    [DllImport("winmm.dll")]
    static extern uint waveInClose(IntPtr hwi);

    sealed class CaptureBuffer
    {
        public IntPtr Data;
        public IntPtr Header;
        public int Size;
    }

    static readonly List<CaptureBuffer> Buffers = new List<CaptureBuffer>();
    static readonly object OutputLock = new object();
    static Stream Output;
    static WaveInProc CallbackDelegate;
    static int HeaderSize = Marshal.SizeOf(typeof(WAVEHDR));

    static string EscapeJson(string value)
    {
        if (value == null) return "";
        StringBuilder sb = new StringBuilder();
        foreach (char ch in value)
        {
            if (ch == '\\') sb.Append("\\\\");
            else if (ch == '"') sb.Append("\\\"");
            else if (ch == '\n') sb.Append("\\n");
            else if (ch == '\r') sb.Append("\\r");
            else if (ch == '\t') sb.Append("\\t");
            else if (ch < 32) sb.Append(' ');
            else sb.Append(ch);
        }
        return sb.ToString();
    }

    static int ListDevices()
    {
        uint count = waveInGetNumDevs();
        StringBuilder sb = new StringBuilder();
        sb.Append('[');
        int written = 0;
        for (uint i = 0; i < count; i++)
        {
            WAVEINCAPS caps;
            uint capsSize = (uint)Marshal.SizeOf(typeof(WAVEINCAPS));
            if (waveInGetDevCaps((UIntPtr)i, out caps, capsSize) != 0) continue;
            string name = (caps.szPname ?? "").Trim();
            if (name.Length == 0) name = "Microphone " + i;
            if (written > 0) sb.Append(',');
            sb.Append("{\"index\":").Append(i).Append(",\"name\":\"").Append(EscapeJson(name)).Append("\"}");
            written++;
        }
        sb.Append(']');
        Console.WriteLine(sb.ToString());
        return 0;
    }

    static void WritePcm(IntPtr data, int length)
    {
        if (length <= 0) return;
        byte[] buffer = new byte[length];
        Marshal.Copy(data, buffer, 0, length);
        try
        {
            lock (OutputLock)
            {
                Output.Write(buffer, 0, length);
                Output.Flush();
            }
        }
        catch (IOException)
        {
            Environment.Exit(0);
        }
        catch (ObjectDisposedException)
        {
            Environment.Exit(0);
        }
    }

    static void OnWaveData(IntPtr hwi, uint uMsg, IntPtr dwInstance, IntPtr dwParam1, IntPtr dwParam2)
    {
        if (uMsg != WIM_DATA || dwParam1 == IntPtr.Zero) return;
        WAVEHDR header = (WAVEHDR)Marshal.PtrToStructure(dwParam1, typeof(WAVEHDR));
        int bytes = (int)header.dwBytesRecorded;
        if (bytes > 0) WritePcm(header.lpData, bytes);

        waveInUnprepareHeader(hwi, dwParam1, (uint)HeaderSize);
        header.dwBytesRecorded = 0;
        header.dwFlags = 0;
        Marshal.StructureToPtr(header, dwParam1, false);
        uint prep = waveInPrepareHeader(hwi, dwParam1, (uint)HeaderSize);
        if (prep == 0) waveInAddBuffer(hwi, dwParam1, (uint)HeaderSize);
    }

    static int Record(int deviceIndex)
    {
        WAVEFORMATEX fmt = new WAVEFORMATEX();
        fmt.wFormatTag = WAVE_FORMAT_PCM;
        fmt.nChannels = CHANNELS;
        fmt.nSamplesPerSec = SAMPLE_RATE;
        fmt.wBitsPerSample = BITS;
        fmt.nBlockAlign = (ushort)(CHANNELS * (BITS / 8));
        fmt.nAvgBytesPerSec = (uint)(SAMPLE_RATE * fmt.nBlockAlign);
        fmt.cbSize = 0;

        CallbackDelegate = new WaveInProc(OnWaveData);
        IntPtr hwi;
        uint device = deviceIndex < 0 ? WAVE_MAPPER : (uint)deviceIndex;
        uint rc = waveInOpen(out hwi, device, ref fmt, CallbackDelegate, IntPtr.Zero, CALLBACK_FUNCTION);
        if (rc != 0)
        {
            Console.Error.WriteLine("tmg-microphone: waveInOpen failed (" + rc + ")");
            return 1;
        }

        Output = Console.OpenStandardOutput();
        int bufferSize = SAMPLE_RATE * CHANNELS * (BITS / 8) * BUFFER_MS / 1000;
        for (int i = 0; i < BUFFER_COUNT; i++)
        {
            CaptureBuffer buf = new CaptureBuffer();
            buf.Size = bufferSize;
            buf.Data = Marshal.AllocHGlobal(bufferSize);
            buf.Header = Marshal.AllocHGlobal(HeaderSize);
            WAVEHDR hdr = new WAVEHDR();
            hdr.lpData = buf.Data;
            hdr.dwBufferLength = (uint)bufferSize;
            hdr.dwBytesRecorded = 0;
            hdr.dwFlags = 0;
            Marshal.StructureToPtr(hdr, buf.Header, false);
            rc = waveInPrepareHeader(hwi, buf.Header, (uint)HeaderSize);
            if (rc != 0)
            {
                Console.Error.WriteLine("tmg-microphone: waveInPrepareHeader failed (" + rc + ")");
                return 1;
            }
            rc = waveInAddBuffer(hwi, buf.Header, (uint)HeaderSize);
            if (rc != 0)
            {
                Console.Error.WriteLine("tmg-microphone: waveInAddBuffer failed (" + rc + ")");
                return 1;
            }
            Buffers.Add(buf);
        }

        rc = waveInStart(hwi);
        if (rc != 0)
        {
            Console.Error.WriteLine("tmg-microphone: waveInStart failed (" + rc + ")");
            return 1;
        }

        // Run until the parent process stops us (stdin closes or process is killed).
        try
        {
            Stream stdin = Console.OpenStandardInput();
            byte[] scratch = new byte[16];
            while (stdin.Read(scratch, 0, scratch.Length) > 0) { }
        }
        catch
        {
        }

        try { waveInStop(hwi); } catch { }
        try { waveInReset(hwi); } catch { }
        for (int i = 0; i < Buffers.Count; i++)
        {
            try { waveInUnprepareHeader(hwi, Buffers[i].Header, (uint)HeaderSize); } catch { }
            if (Buffers[i].Data != IntPtr.Zero) Marshal.FreeHGlobal(Buffers[i].Data);
            if (Buffers[i].Header != IntPtr.Zero) Marshal.FreeHGlobal(Buffers[i].Header);
        }
        try { waveInClose(hwi); } catch { }
        return 0;
    }

    static int Main(string[] args)
    {
        if (args.Length > 0 && args[0] == "--list") return ListDevices();
        if (args.Length >= 2 && args[0] == "--record")
        {
            int index;
            if (!int.TryParse(args[1], out index)) index = -1;
            return Record(index);
        }
        Console.Error.WriteLine("usage: tmg-microphone --list | --record <index>");
        return 2;
    }
}

using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Godot;

namespace MoodGDShowroom.DotNet;

public partial class GifEncoder : Node
{
    public const int MaxColors = 256;
    private static readonly int[] Bayer =
    {
        0, 8, 2, 10,
        12, 4, 14, 6,
        3, 11, 1, 9,
        15, 7, 13, 5,
    };

    private readonly object _gate = new();
    private List<byte[]> _frames = new();
    private int _width;
    private int _height;
    private int _delayCentiseconds = 4;
    private string _outputPath = "";
    private CancellationTokenSource _cts;
    private Task _task;
    private bool _done;
    private bool _ok;
    private bool _cancelled;
    private string _error = "";
    private long _bytesWritten;

    public void Begin(int width, int height, int delayCentiseconds)
    {
        Cancel();
        lock (_gate)
        {
            _frames = new List<byte[]>();
            _width = width;
            _height = height;
            _delayCentiseconds = Math.Clamp(delayCentiseconds, 2, 65535);
            _outputPath = "";
            _done = false;
            _ok = false;
            _cancelled = false;
            _error = "";
            _bytesWritten = 0;
        }
    }

    public bool AddFrameRgb(byte[] rgb)
    {
        lock (_gate)
        {
            if (_width <= 0 || _height <= 0 || rgb == null || rgb.Length != _width * _height * 3)
            {
                return false;
            }
            var copy = new byte[rgb.Length];
            Buffer.BlockCopy(rgb, 0, copy, 0, rgb.Length);
            _frames.Add(copy);
            return true;
        }
    }

    public Godot.Collections.Dictionary StartEncode(string outputPath)
    {
        List<byte[]> frames;
        int w;
        int h;
        int delay;
        CancellationTokenSource cts;

        lock (_gate)
        {
            if (_frames == null || _frames.Count == 0)
            {
                return new Godot.Collections.Dictionary
                {
                    ["ok"] = false,
                    ["error"] = "No frames queued for GIF encoding.",
                };
            }
            if (_width <= 0 || _height <= 0 || _width > 65535 || _height > 65535)
            {
                return new Godot.Collections.Dictionary
                {
                    ["ok"] = false,
                    ["error"] = "Invalid GIF dimensions.",
                };
            }
            frames = _frames;
            _frames = new List<byte[]>();
            w = _width;
            h = _height;
            delay = _delayCentiseconds;
            _outputPath = outputPath;
            _done = false;
            _ok = false;
            _cancelled = false;
            _error = "";
            _bytesWritten = 0;
            _cts = new CancellationTokenSource();
            cts = _cts;
        }

        _task = Task.Run(() => RunEncode(frames, w, h, delay, outputPath, cts.Token));
        return new Godot.Collections.Dictionary { ["ok"] = true };
    }

    public Godot.Collections.Dictionary PollStatus()
    {
        lock (_gate)
        {
            return new Godot.Collections.Dictionary
            {
                ["done"] = _done,
                ["ok"] = _ok,
                ["cancelled"] = _cancelled,
                ["error"] = _error,
                ["bytes"] = _bytesWritten,
            };
        }
    }

    public void Cancel()
    {
        CancellationTokenSource cts;
        Task task;
        string path;
        lock (_gate)
        {
            cts = _cts;
            task = _task;
            path = _outputPath;
            _frames.Clear();
        }
        if (cts != null)
        {
            try
            {
                cts.Cancel();
            }
            catch (ObjectDisposedException)
            {
            }
        }
        if (task != null)
        {
            try
            {
                task.Wait(2000);
            }
            catch
            {
            }
        }
        lock (_gate)
        {
            _cts?.Dispose();
            _cts = null;
            _task = null;
        }
        TryDelete(path + ".tmp");
        TryDelete(path);
    }

    public void Reset()
    {
        Cancel();
        lock (_gate)
        {
            _frames.Clear();
            _done = false;
            _ok = false;
            _cancelled = false;
            _error = "";
            _bytesWritten = 0;
        }
    }

    public override void _ExitTree()
    {
        Cancel();
    }

    private void RunEncode(List<byte[]> frames, int width, int height, int delayCs, string outputPath, CancellationToken token)
    {
        string tmpPath = outputPath + ".tmp";
        try
        {
            byte[] gifBytes = EncodeRgb(width, height, frames, delayCs, token);
            token.ThrowIfCancellationRequested();

            string dir = Path.GetDirectoryName(outputPath);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }
            File.WriteAllBytes(tmpPath, gifBytes);
            token.ThrowIfCancellationRequested();
            File.Move(tmpPath, outputPath, true);

            lock (_gate)
            {
                _ok = true;
                _bytesWritten = gifBytes.Length;
                _done = true;
            }
        }
        catch (OperationCanceledException)
        {
            TryDelete(tmpPath);
            TryDelete(outputPath);
            lock (_gate)
            {
                _cancelled = true;
                _ok = false;
                _error = "Turntable cancelled.";
                _done = true;
            }
        }
        catch (Exception ex)
        {
            TryDelete(tmpPath);
            lock (_gate)
            {
                _ok = false;
                _error = $"{ex.GetType().Name}: {ex.Message}";
                _done = true;
            }
        }
        finally
        {
            frames.Clear();
        }
    }

    private static void TryDelete(string path)
    {
        if (string.IsNullOrEmpty(path))
        {
            return;
        }
        try
        {
            if (File.Exists(path))
            {
                File.Delete(path);
            }
        }
        catch
        {
        }
    }

    public static byte[] EncodeRgb(int width, int height, IReadOnlyList<byte[]> frames, int delayCentiseconds, CancellationToken token)
    {
        int pixels = width * height;
        int[] palette = BuildPalette(frames, pixels, token);
        token.ThrowIfCancellationRequested();

        var exactColors = new HashSet<int>(palette);
        float dither = palette.Length < MaxColors ? 0f : MedianSpacing(palette);

        var packedFrames = new byte[frames.Count][];
        var po = new ParallelOptions { CancellationToken = token };
        Parallel.For(0, frames.Count, po, fIdx =>
        {
            byte[] rgb = frames[fIdx];
            var indices = new byte[pixels];
            var nearest = new Dictionary<int, byte>(1024);

            for (int p = 0; p < pixels; p++)
            {
                int o = p * 3;
                int r0 = rgb[o];
                int g0 = rgb[o + 1];
                int b0 = rgb[o + 2];
                int exact = (r0 << 16) | (g0 << 8) | b0;
                if (exactColors.Contains(exact))
                {
                    indices[p] = NearestColor(exact, palette, nearest);
                    continue;
                }
                if (dither > 0f)
                {
                    int x = p % width;
                    int y = p / width;
                    float shift = (Bayer[((y & 3) << 2) | (x & 3)] - 7.5f) * dither / 16f;
                    int r = Math.Clamp((int)MathF.Round(r0 + shift), 0, 255);
                    int g = Math.Clamp((int)MathF.Round(g0 + shift), 0, 255);
                    int b = Math.Clamp((int)MathF.Round(b0 + shift), 0, 255);
                    indices[p] = NearestColor((r << 16) | (g << 8) | b, palette, nearest);
                }
                else
                {
                    indices[p] = NearestColor(exact, palette, nearest);
                }
            }
            packedFrames[fIdx] = CompressLzw(indices);
        });

        token.ThrowIfCancellationRequested();

        using var stream = new MemoryStream(frames.Count * pixels / 4 + 1024);
        void WriteWord(int value)
        {
            stream.WriteByte((byte)(value & 0xff));
            stream.WriteByte((byte)((value >> 8) & 0xff));
        }

        stream.Write("GIF89a"u8);
        WriteWord(width);
        WriteWord(height);
        stream.WriteByte(0xf7);
        stream.WriteByte(0);
        stream.WriteByte(0);

        for (int i = 0; i < MaxColors; i++)
        {
            int c = i < palette.Length ? palette[i] : 0;
            stream.WriteByte((byte)((c >> 16) & 0xff));
            stream.WriteByte((byte)((c >> 8) & 0xff));
            stream.WriteByte((byte)(c & 0xff));
        }

        stream.Write(new byte[] { 0x21, 0xff, 0x0b });
        stream.Write("NETSCAPE2.0"u8);
        stream.Write(new byte[] { 0x03, 0x01, 0x00, 0x00, 0x00 });

        int clampedDelay = Math.Clamp(delayCentiseconds, 2, 65535);
        for (int f = 0; f < packedFrames.Length; f++)
        {
            byte[] packed = packedFrames[f];
            stream.Write(new byte[] { 0x21, 0xf9, 0x04, 0x04 });
            WriteWord(clampedDelay);
            stream.Write(new byte[] { 0x00, 0x00 });
            stream.WriteByte(0x2c);
            WriteWord(0);
            WriteWord(0);
            WriteWord(width);
            WriteWord(height);
            stream.WriteByte(0);
            stream.WriteByte(8);

            for (int at = 0; at < packed.Length; at += 255)
            {
                int chunk = Math.Min(255, packed.Length - at);
                stream.WriteByte((byte)chunk);
                stream.Write(packed, at, chunk);
            }
            stream.WriteByte(0);
        }

        stream.WriteByte(0x3b);
        return stream.ToArray();
    }

    private static byte NearestColor(int rgb, int[] palette, Dictionary<int, byte> cache)
    {
        if (cache.TryGetValue(rgb, out byte known))
        {
            return known;
        }
        int r = (rgb >> 16) & 0xff;
        int g = (rgb >> 8) & 0xff;
        int b = rgb & 0xff;
        int best = 0;
        int bestDist = int.MaxValue;
        for (int i = 0; i < palette.Length; i++)
        {
            int c = palette[i];
            int dr = r - ((c >> 16) & 0xff);
            int dg = g - ((c >> 8) & 0xff);
            int db = b - (c & 0xff);
            int dist = dr * dr * 3 + dg * dg * 4 + db * db * 2;
            if (dist < bestDist)
            {
                best = i;
                bestDist = dist;
                if (dist == 0)
                {
                    break;
                }
            }
        }
        byte result = (byte)best;
        cache[rgb] = result;
        return result;
    }

    private static float MedianSpacing(int[] palette)
    {
        if (palette.Length < 2)
        {
            return 0f;
        }
        var gaps = new List<float>(palette.Length);
        for (int i = 0; i < palette.Length; i++)
        {
            int a = palette[i];
            int ar = (a >> 16) & 0xff;
            int ag = (a >> 8) & 0xff;
            int ab = a & 0xff;
            float closest = float.MaxValue;
            for (int j = 0; j < palette.Length; j++)
            {
                if (i == j)
                {
                    continue;
                }
                int b = palette[j];
                int dr = ar - ((b >> 16) & 0xff);
                int dg = ag - ((b >> 8) & 0xff);
                int db = ab - (b & 0xff);
                float d = MathF.Sqrt(dr * dr + dg * dg + db * db);
                if (d < closest)
                {
                    closest = d;
                }
            }
            if (closest < float.MaxValue)
            {
                gaps.Add(closest);
            }
        }
        if (gaps.Count == 0)
        {
            return 0f;
        }
        gaps.Sort();
        return Math.Clamp(gaps[gaps.Count / 2], 2f, 24f);
    }

    private static int[] BuildPalette(IReadOnlyList<byte[]> frames, int pixels, CancellationToken token)
    {
        var seen = new HashSet<int>();
        long totalSamples = (long)frames.Count * pixels;
        int stride = (int)Math.Max(1, totalSamples / 400000);
        long counter = 0;
        for (int f = 0; f < frames.Count; f++)
        {
            token.ThrowIfCancellationRequested();
            byte[] rgb = frames[f];
            for (int p = 0; p < pixels; p++)
            {
                if (counter++ % stride == 0)
                {
                    int o = p * 3;
                    seen.Add((rgb[o] << 16) | (rgb[o + 1] << 8) | rgb[o + 2]);
                }
            }
        }
        if (seen.Count == 0)
        {
            return new[] { 0 };
        }
        if (seen.Count <= MaxColors)
        {
            var exact = seen.ToArray();
            Array.Sort(exact);
            return exact;
        }

        var boxes = new List<int[]>(MaxColors) { seen.ToArray() };
        while (boxes.Count < MaxColors)
        {
            token.ThrowIfCancellationRequested();
            int widest = -1;
            int channel = 0;
            int range = 0;
            for (int i = 0; i < boxes.Count; i++)
            {
                int[] box = boxes[i];
                if (box.Length < 2)
                {
                    continue;
                }
                for (int c = 0; c < 3; c++)
                {
                    int shift = 16 - c * 8;
                    int low = 255;
                    int high = 0;
                    for (int k = 0; k < box.Length; k++)
                    {
                        int v = (box[k] >> shift) & 0xff;
                        if (v < low) low = v;
                        if (v > high) high = v;
                    }
                    if (high - low > range)
                    {
                        widest = i;
                        channel = c;
                        range = high - low;
                    }
                }
            }
            if (widest < 0)
            {
                break;
            }
            int splitShift = 16 - channel * 8;
            int[] target = boxes[widest];
            Array.Sort(target, (a, b) => ((a >> splitShift) & 0xff).CompareTo((b >> splitShift) & 0xff));
            int mid = target.Length / 2;
            var left = new int[mid];
            var right = new int[target.Length - mid];
            Array.Copy(target, 0, left, 0, mid);
            Array.Copy(target, mid, right, 0, right.Length);
            boxes[widest] = left;
            boxes.Add(right);
        }

        var result = new int[boxes.Count];
        for (int i = 0; i < boxes.Count; i++)
        {
            int[] box = boxes[i];
            long r = 0, g = 0, b = 0;
            for (int k = 0; k < box.Length; k++)
            {
                int c = box[k];
                r += (c >> 16) & 0xff;
                g += (c >> 8) & 0xff;
                b += c & 0xff;
            }
            result[i] = ((int)(r / box.Length) << 16) | ((int)(g / box.Length) << 8) | (int)(b / box.Length);
        }
        return result;
    }

    private static byte[] CompressLzw(byte[] indices)
    {
        const int clear = 256;
        const int end = 257;
        const int tableSize = 8192;
        const int tableMask = tableSize - 1;

        var keys = new int[tableSize];
        var vals = new short[tableSize];
        Array.Fill(keys, -1);

        var output = new List<byte>(indices.Length / 2 + 64);
        int bitBuf = 0;
        int bitCount = 0;
        int codeWidth = 9;
        int nextCode = end + 1;

        void Emit(int code)
        {
            bitBuf |= code << bitCount;
            bitCount += codeWidth;
            while (bitCount >= 8)
            {
                output.Add((byte)(bitBuf & 0xff));
                bitBuf >>= 8;
                bitCount -= 8;
            }
        }

        Emit(clear);
        int current = indices[0];
        for (int i = 1; i < indices.Length; i++)
        {
            int symbol = indices[i];
            int key = (current << 8) | symbol;
            int slot = (key * 2654435761u > 0 ? (int)((uint)(key * 2654435761u) >> 19) : 0) & tableMask;
            int found = -1;
            while (true)
            {
                int k = keys[slot];
                if (k == -1)
                {
                    break;
                }
                if (k == key)
                {
                    found = vals[slot];
                    break;
                }
                slot = (slot + 1) & tableMask;
            }

            if (found >= 0)
            {
                current = found;
                continue;
            }

            Emit(current);
            if (nextCode < 4096)
            {
                keys[slot] = key;
                vals[slot] = (short)nextCode++;
                if (nextCode > (1 << codeWidth) && codeWidth < 12)
                {
                    codeWidth++;
                }
            }
            else
            {
                Emit(clear);
                Array.Fill(keys, -1);
                nextCode = end + 1;
                codeWidth = 9;
            }
            current = symbol;
        }

        Emit(current);
        Emit(end);
        if (bitCount > 0)
        {
            output.Add((byte)(bitBuf & 0xff));
        }
        return output.ToArray();
    }
}

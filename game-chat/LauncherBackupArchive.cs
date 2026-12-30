using System.Buffers.Binary;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

// Non-executing container codec. No live paths, process launches or UI here.
// The caller must separately validate the semantics of each restored record.
internal static class LauncherBackupArchive
{
    internal const int MaxEntryBytes = 4 * 1024 * 1024;
    internal const int MaxTotalBytes = 64 * 1024 * 1024;
    internal const int MaxEntries = 256;
    internal const int MaxArchiveBytes = MaxTotalBytes + 1024 * 1024;
    static readonly byte[] Magic = "TES3NPB2"u8.ToArray();
    const int SaltBytes = 16, NonceBytes = 12, TagBytes = 16;
    const int HeaderBytes = 8 + SaltBytes + NonceBytes;
    const int KdfRounds = 600_000;
    const string ManifestName = "manifest.json";
    static readonly Regex Portrait = new(
        @"\Aportraits/[0-9a-f]{32}\.png\z", RegexOptions.CultureInvariant);
    static readonly Regex Extension = new(
        @"\Aextensions/[0-9a-f]{64}/(?:metadata\.ini|data/[a-zA-Z0-9][a-zA-Z0-9_.-]{0,79}\.(?i:ini|json|txt|dat|cfg|csv))\z",
        RegexOptions.CultureInvariant);
    static readonly Regex Device = new(
        @"\A(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|\z)",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
    static readonly HashSet<string> PreferenceNames = new(StringComparer.Ordinal)
    {
        "preferences/map-window-bounds.ini",
        "preferences/chat-window-bounds.txt",
        "preferences/chat-display-mode.txt",
        "preferences/game-updates-position.txt",
        "preferences/game-updates-dismissed.txt"
    };

    internal static bool ValidPayloadName(string name)
    {
        if (name == "settings.ini" || name == "extension-inventory.ini" || name == "trainer/trainers-v1.txt" ||
            PreferenceNames.Contains(name) || Portrait.IsMatch(name))
            return true;
        return Extension.IsMatch(name) && !Device.IsMatch(name[(name.LastIndexOf('/') + 1)..]);
    }

    internal static bool IsProtected(ReadOnlySpan<byte> input) => input.StartsWith(Magic);

    // The protected format is deliberately NOT described as an encrypted ZIP.
    // It's an authenticated envelope containing a regular ZIP. The magic fixes
    // this format's KDF, key length, salt/nonce length and AES-GCM tag length.
    internal static byte[] Pack(IReadOnlyDictionary<string, byte[]> files, string? passcode)
    {
        ValidateFiles(files);
        byte[] inner;
        using (var stream = new MemoryStream())
        {
            using (var zip = new ZipArchive(stream, ZipArchiveMode.Create, true))
            {
                // Every payload is accounted for by an exact name, size and hash.
                var manifest = new Manifest(2, files.OrderBy(p => p.Key, StringComparer.Ordinal)
                    .Select(p => new Record(p.Key, p.Value.Length,
                        Convert.ToHexString(SHA256.HashData(p.Value)))).ToArray());
                WriteEntry(zip, ManifestName, JsonSerializer.SerializeToUtf8Bytes(manifest));
                foreach (var item in files.OrderBy(p => p.Key, StringComparer.Ordinal))
                    WriteEntry(zip, item.Key, item.Value);
            }
            inner = stream.ToArray();
        }
        if (inner.Length > MaxArchiveBytes)
        {
            CryptographicOperations.ZeroMemory(inner);
            throw new InvalidDataException("Archive exceeds size limit.");
        }
        if (passcode is null) return inner;
        byte[]? key = null;
        try
        {
            ValidatePasscode(passcode);
            var result = new byte[checked(HeaderBytes + inner.Length + TagBytes)];
            Magic.CopyTo(result, 0);
            RandomNumberGenerator.Fill(result.AsSpan(8, SaltBytes + NonceBytes));
            key = Rfc2898DeriveBytes.Pbkdf2(passcode, result.AsSpan(8, SaltBytes),
                KdfRounds, HashAlgorithmName.SHA256, 32);
            using var aes = new AesGcm(key, TagBytes);
            aes.Encrypt(result.AsSpan(8 + SaltBytes, NonceBytes), inner,
                result.AsSpan(HeaderBytes, inner.Length), result.AsSpan(HeaderBytes + inner.Length, TagBytes),
                result.AsSpan(0, HeaderBytes));
            return result;
        }
        finally
        {
            if (key is not null) CryptographicOperations.ZeroMemory(key);
            CryptographicOperations.ZeroMemory(inner);
        }
    }

    internal static Dictionary<string, byte[]> Unpack(byte[] input, string? passcode)
    {
        if (input.Length == 0 || input.Length > MaxArchiveBytes + HeaderBytes + TagBytes)
            throw new InvalidDataException("Invalid archive size.");
        if (!IsProtected(input))
        {
            if (passcode is not null || !input.AsSpan().StartsWith("PK\x03\x04"u8))
                throw new InvalidDataException("Unexpected archive format.");
            return ReadZip(input);
        }
        if (passcode is null)
            throw new CryptographicException("Passcode required.");
        ValidatePasscode(passcode);
        if (input.Length <= HeaderBytes + TagBytes)
            throw new InvalidDataException("Invalid protected archive.");
        byte[]? key = null;
        var inner = new byte[input.Length - HeaderBytes - TagBytes];
        try
        {
            key = Rfc2898DeriveBytes.Pbkdf2(passcode, input.AsSpan(8, SaltBytes),
                KdfRounds, HashAlgorithmName.SHA256, 32);
            using var aes = new AesGcm(key, TagBytes);
            aes.Decrypt(input.AsSpan(8 + SaltBytes, NonceBytes),
                input.AsSpan(HeaderBytes, inner.Length), input.AsSpan(HeaderBytes + inner.Length, TagBytes),
                inner, input.AsSpan(0, HeaderBytes));
            return ReadZip(inner);
        }
        finally
        {
            if (key is not null) CryptographicOperations.ZeroMemory(key);
            CryptographicOperations.ZeroMemory(inner);
        }
    }

    static void ValidatePasscode(string passcode)
    {
        // Never interpret empty protection as an unprotected archive.
        // UI should advise a long, unique passphrase.
        if (passcode.Length is < 1 or > 256 ||
            passcode.IndexOf('\0') >= 0 || Encoding.UTF8.GetByteCount(passcode) > 1024)
            throw new ArgumentException("Invalid passcode.");
    }

    static void ValidateFiles(IReadOnlyDictionary<string, byte[]> files)
    {
        if (files.Count is < 1 or > MaxEntries || !files.ContainsKey("settings.ini"))
            throw new InvalidDataException("Invalid archive payload count.");
        var distinct = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        long total = 0;
        foreach (var item in files)
        {
            if (!ValidPayloadName(item.Key) || !distinct.Add(item.Key) ||
                item.Value.Length > MaxEntryBytes || (total += item.Value.Length) > MaxTotalBytes)
                throw new InvalidDataException("Invalid archive payload.");
        }
    }

    static void WriteEntry(ZipArchive zip, string name, byte[] data)
    {
        var entry = zip.CreateEntry(name, CompressionLevel.Optimal);
        using var target = entry.Open();
        target.Write(data);
    }

    // Our writer emits ordinary single-disk ZIPs, not ZIP64. Reject oversized
    // central directories before ZipArchive allocates its entry collection.
    static void CheckZipEnd(byte[] input)
    {
        if (input.Length < 22 || input.Length > MaxArchiveBytes)
            throw new InvalidDataException("Invalid ZIP size.");
        var e = input.AsSpan(input.Length - 22);
        if (BinaryPrimitives.ReadUInt32LittleEndian(e) != 0x06054b50 ||
            BinaryPrimitives.ReadUInt16LittleEndian(e[4..]) != 0 ||
            BinaryPrimitives.ReadUInt16LittleEndian(e[6..]) != 0 ||
            BinaryPrimitives.ReadUInt16LittleEndian(e[20..]) != 0)
            throw new InvalidDataException("Unsupported ZIP layout.");
        int count = BinaryPrimitives.ReadUInt16LittleEndian(e[10..]);
        uint size = BinaryPrimitives.ReadUInt32LittleEndian(e[12..]);
        uint offset = BinaryPrimitives.ReadUInt32LittleEndian(e[16..]);
        if (count is < 2 or > MaxEntries + 1 ||
            BinaryPrimitives.ReadUInt16LittleEndian(e[8..]) != count ||
            size > 256 * 1024 || (long)offset + size != input.Length - 22)
            throw new InvalidDataException("Invalid ZIP central directory.");
        // Count the actual directory headers rather than trusting the footer.
        int position = checked((int)offset);
        for (int i = 0; i < count; i++)
        {
            if (position > input.Length - 22 - 46)
                throw new InvalidDataException("Truncated ZIP directory.");
            var header = input.AsSpan(position, 46);
            if (BinaryPrimitives.ReadUInt32LittleEndian(header) != 0x02014b50 ||
                BinaryPrimitives.ReadUInt16LittleEndian(header[34..]) != 0)
                throw new InvalidDataException("Invalid ZIP directory record.");
            position = checked(position + 46 + BinaryPrimitives.ReadUInt16LittleEndian(header[28..]) +
                BinaryPrimitives.ReadUInt16LittleEndian(header[30..]) +
                BinaryPrimitives.ReadUInt16LittleEndian(header[32..]));
        }
        if (position != input.Length - 22)
            throw new InvalidDataException("Invalid ZIP directory length.");
    }

    static Dictionary<string, byte[]> ReadZip(byte[] input)
    {
        CheckZipEnd(input);
        var result = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        byte[]? manifestBytes = null;
        try
        {
            using var stream = new MemoryStream(input, writable: false);
            using var zip = new ZipArchive(stream, ZipArchiveMode.Read);
            if (zip.Entries.Count is < 2 or > MaxEntries + 1)
                throw new InvalidDataException("Invalid archive entry count.");
            var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            long total = 0;
            foreach (var entry in zip.Entries)
            {
                // Never extract using entry.FullName. Only recognized relative
                // names are returned, and no directory or link is accepted.
                string name = entry.FullName;
                int attributes = entry.ExternalAttributes;
                int unixType = (attributes >> 16) & 0xf000;
                if (!names.Add(name) || (name != ManifestName && !ValidPayloadName(name)) ||
                    (attributes & 0x410) != 0 || (unixType != 0 && unixType != 0x8000) ||
                    entry.Length < 0 || entry.Length > MaxEntryBytes ||
                    (total += entry.Length) > MaxTotalBytes + MaxEntryBytes)
                    throw new InvalidDataException("Invalid ZIP entry.");
                var data = ReadExactlyBounded(entry);
                if (name == ManifestName) manifestBytes = data;
                else result.Add(name, data);
            }
            ValidateFiles(result);
            if (manifestBytes is null || manifestBytes.Length > 256 * 1024)
                throw new InvalidDataException("Missing or oversized manifest.");
            // Require exactly the schema that the exporter writes. In particular,
            // duplicate JSON names must not be collapsed by deserialization.
            using var document = JsonDocument.Parse(manifestBytes, new JsonDocumentOptions { MaxDepth = 8 });
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object || root.EnumerateObject().Count() != 2 ||
                root.GetProperty("Version").GetInt32() != 2)
                throw new InvalidDataException("Unsupported backup manifest.");
            var records = root.GetProperty("Files");
            if (records.ValueKind != JsonValueKind.Array || records.GetArrayLength() != result.Count)
                throw new InvalidDataException("Archive entries do not match manifest.");
            var listed = new HashSet<string>(StringComparer.Ordinal);
            foreach (var record in records.EnumerateArray())
            {
                if (record.ValueKind != JsonValueKind.Object || record.EnumerateObject().Count() != 3)
                    throw new InvalidDataException("Invalid manifest record.");
                string? name = record.GetProperty("Name").GetString();
                if (name is null || !listed.Add(name) || !result.TryGetValue(name, out var data) ||
                    record.GetProperty("Bytes").GetInt32() != data.Length ||
                    record.GetProperty("Sha256").GetString() != Convert.ToHexString(SHA256.HashData(data)))
                    throw new InvalidDataException("Archive integrity verification failed.");
            }
            return result;
        }
        catch
        {
            foreach (var data in result.Values) CryptographicOperations.ZeroMemory(data);
            throw;
        }
        finally
        {
            if (manifestBytes is not null) CryptographicOperations.ZeroMemory(manifestBytes);
        }
    }

    static byte[] ReadExactlyBounded(ZipArchiveEntry entry)
    {
        byte[] data = new byte[checked((int)entry.Length)];
        try
        {
            using var source = entry.Open();
            source.ReadExactly(data);
            if (source.ReadByte() != -1)
                throw new InvalidDataException("ZIP entry exceeds declared length.");
            return data;
        }
        catch
        {
            CryptographicOperations.ZeroMemory(data);
            throw;
        }
    }

    sealed record Manifest(int Version, Record[] Files);
    sealed record Record(string Name, int Bytes, string Sha256);

    // Disposable native fixture; uses synthetic data, no real settings or disk.
    internal static bool Check()
    {
        try
        {
            var fake = new Dictionary<string, byte[]>
            {
                ["settings.ini"] = "test profile; not a real password"u8.ToArray(),
                ["portraits/0123456789abcdef0123456789abcdef.png"] = new byte[] { 0, 1, 2, 255 },
                ["preferences/chat-display-mode.txt"] = "compact"u8.ToArray(),
                ["trainer/trainers-v1.txt"] = "ct-v1\t4638\t4639"u8.ToArray(),
                ["extensions/" + new string('a', 64) + "/data/user.ini"] = "a=b"u8.ToArray()
            };
            byte[] raw = Pack(fake, null), locked = Pack(fake, "test-only passphrase");
            bool Equal(Dictionary<string, byte[]> other) => other.Count == fake.Count &&
                fake.All(pair => other.TryGetValue(pair.Key, out var bytes) && bytes.SequenceEqual(pair.Value));
            if (IsProtected(raw) || !IsProtected(locked) ||
                !Equal(Unpack(raw, null)) || !Equal(Unpack(locked, "test-only passphrase")) ||
                locked.SequenceEqual(Pack(fake, "test-only passphrase")))
                return false;
            if (!Fails(() => Unpack(locked, null)) || !Fails(() => Unpack(locked, "wrong")) ||
                !Fails(() => Unpack(raw, "test")) || !Fails(() => Pack(fake, "")))
                return false;
            locked[^1] ^= 1;
            if (!Fails(() => Unpack(locked, "test-only passphrase"))) return false;
            // Reject path traversal, executable payloads, reserved device names,
            // case-folded duplicates and Unix symlinks without ever writing files.
            foreach (string name in new[] { "../settings.ini", "C:/settings.ini", "settings.ini:stream",
                "trainer/script.exe", "trainer/other.txt", "extensions/" + new string('a', 64) + "/data/script.exe",
                "extensions/" + new string('a', 64) + "/data/CON.ini" })
            {
                var invalid = new Dictionary<string, byte[]>(fake) { [name] = new byte[] { 1 } };
                if (!Fails(() => Pack(invalid, null))) return false;
            }
            foreach (var mutation in new[] { "duplicate", "traversal", "symlink", "hash" })
            {
                using var altered = new MemoryStream();
                altered.Write(raw);
                altered.Position = 0;
                using (var archive = new ZipArchive(altered, ZipArchiveMode.Update, true))
                {
                    if (mutation == "duplicate") WriteEntry(archive, "SETTINGS.INI", new byte[] { 1 });
                    else if (mutation == "traversal") WriteEntry(archive, "../outside", new byte[] { 1 });
                    else if (mutation == "symlink") archive.GetEntry("settings.ini")!.ExternalAttributes = unchecked((int)0xa0000000);
                    else
                    {
                        archive.GetEntry("settings.ini")!.Delete();
                        WriteEntry(archive, "settings.ini", "tampered"u8.ToArray());
                    }
                }
                if (!Fails(() => Unpack(altered.ToArray(), null))) return false;
            }
            return true;
        }
        catch { return false; }
    }

    static bool Fails(Action action)
    {
        try { action(); return false; }
        catch { return true; }
    }
}

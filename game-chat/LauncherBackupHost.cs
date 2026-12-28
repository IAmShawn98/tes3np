using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

// Backup-only helper mode of the already shipped .NET 8 host. No game-chat
// initialization. The parent supplies a private disposable staging directory,
// never a passcode. Plaintext passwords exist only in memory or an explicitly
// unprotected exported archive; restore staging uses local DPAPI.
internal static class LauncherBackupHost
{
    static readonly Regex StageName = new(@"\Abackup-stage-[0-9a-f]{32}\z", RegexOptions.CultureInvariant);
    static readonly Regex Character = new(@"\A\[Character(?:[1-9]|10)\]\z", RegexOptions.CultureInvariant);
    static readonly UnicodeEncoding IniEncoding = new(false, true, true);
    const int MaxSettingsBytes = 4 * 1024 * 1024;

    internal static int Run(string[] args)
    {
        if (args.Length != 5 || !long.TryParse(args[4], out long handle) ||
            handle == 0 || (args[1] != "export" && args[1] != "import" && args[1] != "apply")) return 1;
        var owner = new Owner(new IntPtr(handle));
        var files = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        byte[]? archive = null;
        try
        {
            string root = GameChatWindow.ChatDataRoot;
            string stage = CheckedStage(root, args[2]);
            if (args[1] == "apply")
            {
                string live = Path.Combine(root, "settings.ini");
                string identity = File.Exists(live) ? HashFile(live).ToLowerInvariant() : "absent";
                if (!string.Equals(identity, args[3], StringComparison.Ordinal))
                    throw new IOException("Live settings changed after restore preparation.");
                ReadPayload(Path.Combine(stage, "normalized"), files, LauncherBackupRestoreTransaction.ValidTarget);
                LauncherBackupRestoreTransaction.Apply(root, stage, files);
                return 0;
            }
            string path = Path.GetFullPath(args[3]);
            string payload = Path.Combine(stage, "payload");
            if (Under(path, root) || Under(path, Path.GetDirectoryName(AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar))!) ||
                !PlainAncestry(Path.GetDirectoryName(path)!))
                throw new IOException("Choose a location outside the launcher installation and its AppData.");
            if (args[1] == "export")
            {
                if (!PlainAncestry(payload)) throw new IOException("Invalid backup payload.");
                var decision = MessageBox.Show(owner,
                    "Protect this backup with a passcode?\n\nYes: protect the backup.\nNo: export an unprotected ZIP containing sensitive personal data.\nCancel: return without exporting.",
                    "Export Launcher Data", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
                if (decision == DialogResult.Cancel) return 2;
                string? passcode = decision == DialogResult.Yes ? PromptPasscode(owner, true) : null;
                if (decision == DialogResult.Yes && passcode is null) return 2;
                // Select the extension after the protection decision. A protected
                // envelope is not a ZIP and must not be mislabeled.
                path = Path.ChangeExtension(path, passcode is null ? ".zip" : ".tes3npbackup");
                string? existingIdentity = null;
                if (File.Exists(path))
                {
                    if (!PlainFile(path) || MessageBox.Show(owner,
                        "Replace the existing backup at the selected location?", "Export Launcher Data",
                        MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return 2;
                    existingIdentity = HashFile(path);
                }
                else if (Directory.Exists(path)) throw new IOException("Invalid backup destination.");
                ReadPayload(payload, files);
                ReplaceSettings(files, true);
                archive = LauncherBackupArchive.Pack(files, passcode);
                // Verify exact round trip before publishing (including the
                // authentication tag for a protected archive).
                var verified = LauncherBackupArchive.Unpack(archive, passcode);
                try
                {
                    if (verified.Count != files.Count || files.Any(p =>
                        !verified.TryGetValue(p.Key, out var bytes) || !bytes.AsSpan().SequenceEqual(p.Value)))
                        throw new InvalidDataException("Archive verification failed.");
                }
                finally { Clear(verified); }
                PublishArchive(path, archive, existingIdentity);
                return 0;
            }

            if (!PlainFile(path)) throw new IOException("Invalid backup file.");
            archive = ReadBoundedFile(path, LauncherBackupArchive.MaxArchiveBytes + 64);
            string? password = LauncherBackupArchive.IsProtected(archive) ? PromptPasscode(owner, false) : null;
            if (LauncherBackupArchive.IsProtected(archive) && password is null) return 2;
            files = LauncherBackupArchive.Unpack(archive, password);
            ReplaceSettings(files, false);
            // Nothing in a ZIP may name a live path. The payload is written only
            // to a newly created staging directory, after authentication and
            // complete manifest validation. The AHK caller handles live restore.
            if (Directory.Exists(payload) || File.Exists(payload))
                throw new IOException("Import staging already exists.");
            Directory.CreateDirectory(payload);
            foreach (var item in files)
            {
                if (!LauncherBackupArchive.ValidPayloadName(item.Key))
                    throw new InvalidDataException("Invalid import entry.");
                string destination = Path.Combine(payload, item.Key.Replace('/', Path.DirectorySeparatorChar));
                if (!Under(destination, payload)) throw new InvalidDataException("Invalid import path.");
                Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
                if (!PlainAncestry(Path.GetDirectoryName(destination)!))
                    throw new IOException("Invalid import staging path.");
                using var stream = new FileStream(destination, FileMode.CreateNew, FileAccess.Write, FileShare.None);
                stream.Write(item.Value);
                stream.Flush(true);
            }
            return 0;
        }
        catch (CryptographicException)
        {
            MessageBox.Show(owner, "The passcode is incorrect, the backup is damaged, or a saved password cannot be read. No launcher data was changed.",
                "Launcher Data", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 1;
        }
        catch
        {
            // Do not log paths, credentials, user settings, archive data or
            // exception internals to the diagnostics copied for bug reporting.
            MessageBox.Show(owner, args[1] == "apply"
                ? "The restore could not be completed. If recovery is required, TES3NP will close and preserve its recovery files."
                : "The backup could not be processed safely. No live launcher data was changed.",
                "Launcher Data", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 1;
        }
        finally
        {
            Clear(files);
            if (archive is not null) CryptographicOperations.ZeroMemory(archive);
        }
    }

    static string CheckedStage(string root, string supplied)
    {
        string stage = Path.GetFullPath(supplied);
        if (!string.Equals(Path.GetDirectoryName(stage), root, StringComparison.OrdinalIgnoreCase) ||
            !StageName.IsMatch(Path.GetFileName(stage)) || !PlainAncestry(stage))
            throw new IOException("Invalid backup staging directory.");
        return stage;
    }

    // Startup-only recovery: the launcher must already own the settings
    // lease and establish that other cooperating writers have stopped.
    internal static int Recover(string[] args)
    {
        if (args.Length != 2) return 1;
        try
        {
            string root = GameChatWindow.ChatDataRoot, stage = CheckedStage(root, args[1]);
            if (!LauncherBackupRestoreTransaction.Recover(root, stage)) return 1;
            // Recover verifies rollback or a committed marker before returning.
            // Retire the journal before the caller removes its supporting files.
            string journal = Path.Combine(stage, "restore-journal.json");
            if (File.Exists(journal)) File.Delete(journal);
            return 0;
        }
        catch { return 1; }
    }

    static string? PromptPasscode(IWin32Window owner, bool create)
    {
        using var dialog = new Form
        {
            Text = create ? "Protect Launcher Backup" : "Unlock Launcher Backup",
            FormBorderStyle = FormBorderStyle.FixedDialog, StartPosition = FormStartPosition.CenterParent,
            MaximizeBox = false, MinimizeBox = false, ShowInTaskbar = false,
            ClientSize = new Size(420, create ? 200 : 133),
            AutoScaleMode = AutoScaleMode.Font
        };
        using var label = new Label { Text = create ? "Enter a strong passphrase and keep it somewhere safe. It cannot be recovered." :
            "Enter the passcode used when exporting this backup.", Left = 14, Top = 12, Width = 392, Height = 42 };
        using var pass = new TextBox { Left = 14, Top = 58, Width = 390, UseSystemPasswordChar = true, MaxLength = 256 };
        using var confirmation = new TextBox { Left = 14, Top = 111, Width = 390, UseSystemPasswordChar = true, MaxLength = 256 };
        using var confirmLabel = new Label { Left = 14, Top = 88, Width = 390, Text = "Confirm passcode" };
        using var ok = new Button { Left = 235, Top = create ? 163 : 96, Width = 80, Text = "OK" };
        using var cancel = new Button { Left = 324, Top = ok.Top, Width = 80, Text = "Cancel", DialogResult = DialogResult.Cancel };
        dialog.Controls.AddRange(new Control[] { label, pass, ok, cancel });
        if (create) dialog.Controls.AddRange(new Control[] { confirmLabel, confirmation });
        dialog.AcceptButton = ok;
        dialog.CancelButton = cancel;
        ok.Click += (_, _) =>
        {
            if (pass.Text.Length == 0 || (create && pass.Text != confirmation.Text))
            {
                MessageBox.Show(dialog, "Enter a passcode" + (create ? " and confirm it exactly." : "."),
                    dialog.Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            dialog.DialogResult = DialogResult.OK;
        };
        string? result = dialog.ShowDialog(owner) == DialogResult.OK ? pass.Text : null;
        pass.Clear();
        confirmation.Clear();
        return result;
    }

    static bool Under(string path, string root)
    {
        path = Path.GetFullPath(path);
        root = Path.GetFullPath(root).TrimEnd(Path.DirectorySeparatorChar);
        return path.Equals(root, StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase);
    }

    static bool PlainAncestry(string path)
    {
        for (DirectoryInfo? dir = new DirectoryInfo(path); dir is not null; dir = dir.Parent)
            if (!dir.Exists || (dir.Attributes & FileAttributes.ReparsePoint) != 0) return false;
        return true;
    }

    static bool PlainFile(string path)
    {
        var file = new FileInfo(path);
        return file.Exists && (file.Attributes & (FileAttributes.Directory | FileAttributes.ReparsePoint)) == 0 &&
            PlainAncestry(file.DirectoryName!);
    }

    static byte[] ReadBoundedFile(string path, int maximum)
    {
        if (!PlainFile(path)) throw new IOException("Invalid file.");
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        if (file.Length < 0 || file.Length > maximum) throw new InvalidDataException("File size limit.");
        byte[] data = new byte[checked((int)file.Length)];
        file.ReadExactly(data);
        if (file.ReadByte() != -1) throw new InvalidDataException("File changed.");
        return data;
    }

    static void ReadPayload(string root, Dictionary<string, byte[]> files, Func<string, bool>? validName = null)
    {
        validName ??= LauncherBackupArchive.ValidPayloadName;
        long total = 0;
        void ReadDir(string dir, int depth)
        {
            if (depth > 4 || !PlainAncestry(dir)) throw new IOException("Invalid staging directory.");
            int visited = 0;
            foreach (var entry in Directory.EnumerateFileSystemEntries(dir))
            {
                if (++visited > LauncherBackupArchive.MaxEntries) throw new InvalidDataException("Too many staging entries.");
                var attrs = File.GetAttributes(entry);
                if ((attrs & FileAttributes.ReparsePoint) != 0) throw new IOException("Invalid staging entry.");
                if ((attrs & FileAttributes.Directory) != 0) { ReadDir(entry, depth + 1); continue; }
                string name = Path.GetRelativePath(root, entry).Replace('\\', '/');
                if (!validName(name) || files.Count >= LauncherBackupArchive.MaxEntries)
                    throw new InvalidDataException("Unexpected staging entry.");
                byte[] data = ReadBoundedFile(entry, LauncherBackupArchive.MaxEntryBytes);
                if ((total += data.Length) > LauncherBackupArchive.MaxTotalBytes)
                {
                    CryptographicOperations.ZeroMemory(data);
                    throw new InvalidDataException("Too much data.");
                }
                files.Add(name, data);
            }
        }
        ReadDir(root, 0);
    }

    static string HashFile(string path)
    {
        if (!PlainFile(path)) throw new IOException("Invalid backup file.");
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        if (stream.Length > LauncherBackupArchive.MaxArchiveBytes + 64)
            throw new IOException("Existing destination is not a bounded launcher backup.");
        return Convert.ToHexString(SHA256.HashData(stream));
    }

    static void PublishArchive(string path, byte[] archive, string? expected)
    {
        string temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        bool owned = false;
        try
        {
            using (var file = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                owned = true;
                file.Write(archive);
                file.Flush(true);
            }
            if (!PlainFile(temporary) || Directory.Exists(path) ||
                (expected is null ? File.Exists(path) : !File.Exists(path) || HashFile(path) != expected))
                throw new IOException("Backup destination changed.");
            // The original destination remains until the fully written sibling
            // is moved. No truncation of an old backup on failed export. An
            // uncooperative process may still race a confirmed replacement.
            File.Move(temporary, path, overwrite: expected is not null);
            owned = false;
        }
        finally { if (owned) try { File.Delete(temporary); } catch { } }
    }

    static void ReplaceSettings(Dictionary<string, byte[]> files, bool exporting)
    {
        if (!files.TryGetValue("settings.ini", out var data))
            throw new InvalidDataException("Missing settings.");
        var transformed = TransformCredentials(data, exporting);
        CryptographicOperations.ZeroMemory(data);
        files["settings.ini"] = transformed;
    }

    // Accept only the deliberately emitted UTF-16LE staging format. Password
    // fields are hexadecimal local DPAPI ciphertext on disk, hexadecimal UTF-8
    // plaintext ONLY inside the portable container. Import re-encrypts in memory.
    internal static byte[] TransformCredentials(byte[] data, bool exporting)
    {
        if (data.Length < 2 || data.Length > MaxSettingsBytes || data[0] != 0xff || data[1] != 0xfe)
            throw new InvalidDataException("Unexpected settings format.");
        string content = IniEncoding.GetString(data, 2, data.Length - 2);
        if (content.Contains('\0')) throw new InvalidDataException("Invalid settings.");
        var lines = content.Replace("\r\n", "\n").Split('\n');
        var sections = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var credentials = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        string section = "";
        for (int i = 0; i < lines.Length; i++)
        {
            string line = lines[i];
            if (line.StartsWith('['))
            {
                if (!line.EndsWith(']') || !sections.Add(line))
                    throw new InvalidDataException("Duplicate or malformed settings section.");
                section = line;
            }
            else if (line.StartsWith("Password=", StringComparison.OrdinalIgnoreCase))
            {
                if (!Character.IsMatch(section) || !credentials.Add(section))
                    throw new InvalidDataException("Unexpected credential field.");
                string value = line[9..];
                if (value.Length > 65536 || (value.Length & 1) != 0)
                    throw new InvalidDataException("Invalid credential.");
                byte[] input = Convert.FromHexString(value);
                byte[]? output = null;
                try
                {
                    if (exporting)
                    {
                        // DPAPI data from the source contains a terminal NUL.
                        // Empty DPAPI is permitted only for a genuinely empty
                        // saved password (legacy profiles).
                        if (input.Length == 0) output = Array.Empty<byte>();
                        else
                        {
                            output = Dpapi(input, false);
                            if (output.Length < 1 || output[^1] != 0 || output.Length > 16385 ||
                                Array.IndexOf(output, (byte)0) != output.Length - 1)
                                throw new InvalidDataException("Invalid saved credential.");
                        }
                        lines[i] = "Password=" + Convert.ToHexString(
                            output.AsSpan(0, Math.Max(0, output.Length - 1)));
                    }
                    else
                    {
                        if (input.Length > 16384 || input.Contains((byte)0))
                            throw new InvalidDataException("Invalid portable credential.");
                        // Throw on malformed UTF-8 rather than silently decode with replacements.
                        _ = new UTF8Encoding(false, true).GetCharCount(input);
                        var terminated = new byte[input.Length + 1];
                        input.CopyTo(terminated, 0);
                        try { output = Dpapi(terminated, true); }
                        finally { CryptographicOperations.ZeroMemory(terminated); }
                        lines[i] = "Password=" + Convert.ToHexString(output);
                    }
                }
                finally
                {
                    CryptographicOperations.ZeroMemory(input);
                    if (output is not null) CryptographicOperations.ZeroMemory(output);
                }
            }
        }
        if (sections.Count(Character.IsMatch) != credentials.Count)
            throw new InvalidDataException("Incomplete credential records.");
        byte[] body = IniEncoding.GetBytes(string.Join("\r\n", lines));
        byte[] result = new byte[body.Length + 2];
        result[0] = 0xff; result[1] = 0xfe;
        body.CopyTo(result, 2);
        CryptographicOperations.ZeroMemory(body);
        return result;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct Blob { public int Size; public IntPtr Data; }
    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CryptProtectData(ref Blob input, string? description, IntPtr entropy,
        IntPtr reserved, IntPtr prompt, uint flags, out Blob output);
    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CryptUnprotectData(ref Blob input, IntPtr description, IntPtr entropy,
        IntPtr reserved, IntPtr prompt, uint flags, out Blob output);
    [DllImport("kernel32.dll")]
    static extern IntPtr LocalFree(IntPtr memory);

    static byte[] Dpapi(byte[] data, bool protect)
    {
        var input = new Blob { Size = data.Length, Data = Marshal.AllocHGlobal(data.Length) };
        Blob output = default;
        try
        {
            Marshal.Copy(data, 0, input.Data, data.Length);
            bool ok = protect
                ? CryptProtectData(ref input, null, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, 1, out output)
                : CryptUnprotectData(ref input, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, 1, out output);
            if (!ok || output.Size <= 0 || output.Size > 65536) throw new CryptographicException("DPAPI failed.");
            byte[] result = new byte[output.Size];
            Marshal.Copy(output.Data, result, 0, output.Size);
            return result;
        }
        finally
        {
            if (output.Data != IntPtr.Zero)
            {
                if (output.Size is > 0 and <= 65536) Marshal.Copy(new byte[output.Size], 0, output.Data, output.Size);
                LocalFree(output.Data);
            }
            Marshal.Copy(new byte[data.Length], 0, input.Data, data.Length);
            Marshal.FreeHGlobal(input.Data);
        }
    }

    static void Clear(Dictionary<string, byte[]> files)
    {
        foreach (var item in files.Values) CryptographicOperations.ZeroMemory(item);
    }

    sealed class Owner(IntPtr handle) : IWin32Window { public IntPtr Handle { get; } = handle; }

    internal static bool CheckCredentials()
    {
        try
        {
            var source = IniEncoding.GetPreamble().Concat(IniEncoding.GetBytes(
                "[Profiles]\r\nCount=1\r\n[Character1]\r\nName=Test\r\nPassword=207061737320E2988320\r\n")).ToArray();
            var local = TransformCredentials(source, false);
            try
            {
                var portable = TransformCredentials(local, true);
                try { return portable.SequenceEqual(source) && !local.SequenceEqual(source); }
                finally { CryptographicOperations.ZeroMemory(portable); }
            }
            finally { CryptographicOperations.ZeroMemory(local); CryptographicOperations.ZeroMemory(source); }
        }
        catch { return false; }
    }
}

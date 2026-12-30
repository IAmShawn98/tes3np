using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

// Multi-file restore journal. Call only after the launcher has validated the
// archive's semantic content, stopped all cooperating writers, and acquired
// its settings lease. On restart, recovery must run before any settings or
// preference reader/writer starts. No extension programs are written here.
internal static class LauncherBackupRestoreTransaction
{
    static readonly Regex Portrait = new(@"\Aportraits/[0-9a-f]{32}\.png\z", RegexOptions.CultureInvariant);
    static readonly Regex Pending = new(@"\Aportable-extension-data/[0-9a-f]{64}/(?:metadata\.ini|data/[a-zA-Z0-9][a-zA-Z0-9_.-]{0,79}\.(?i:ini|json|txt|dat|cfg|csv))\z",
        RegexOptions.CultureInvariant);
    static readonly Regex Hash = new(@"\A[0-9A-F]{64}\z", RegexOptions.CultureInvariant);
    static readonly HashSet<string> Preferences = new(StringComparer.Ordinal)
    {
        "map-window-bounds.ini", "chat-window-bounds.txt", "chat-display-mode.txt",
        "game-updates-position.txt", "game-updates-dismissed.txt"
    };
    const string JournalName = "restore-journal.json", CommitName = "restore-committed";

    internal static bool ValidTarget(string name)
    {
        if (name == "settings.ini" || name == "portable-extension-inventory.ini" || name == "portable-local-intent.ini" ||
            name == "trainer/trainers-v1.txt" ||
            Preferences.Contains(name) || Portrait.IsMatch(name)) return true;
        return Pending.IsMatch(name) && LauncherBackupArchive.ValidPayloadName(
            "extensions/" + name["portable-extension-data/".Length..]);
    }

    static bool AppendOnly(string name) => Portrait.IsMatch(name) || Pending.IsMatch(name);

    // The normalized payload is not the untrusted archive extraction: it is a
    // second, approved, semantically validated tree prepared by the launcher.
    // It contains DPAPI settings and regenerated portrait names.
    internal static void Apply(string root, string stage, IReadOnlyDictionary<string, byte[]> normalized,
        Action<int>? afterWrite = null)
    {
        CheckStage(root, stage);
        string journalPath = Path.Combine(stage, JournalName);
        if (File.Exists(journalPath) || File.Exists(Path.Combine(stage, CommitName)))
            throw new IOException("Restore stage already contains a journal.");
        if (!normalized.ContainsKey("settings.ini") || normalized.Count > LauncherBackupArchive.MaxEntries)
            throw new InvalidDataException("Incomplete normalized restore.");
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var entries = new List<Entry>();
        long total = 0;
        string originals = Path.Combine(stage, "restore-originals");
        string proposed = Path.Combine(stage, "restore-proposed");
        if (Directory.Exists(originals) || Directory.Exists(proposed))
            throw new IOException("Restore stage already contains transaction files.");
        Directory.CreateDirectory(originals);
        Directory.CreateDirectory(proposed);
        int index = 0;
        // Publish settings last. Until then newly generated portraits and
        // pending extension data cannot be referenced by restored profiles.
        foreach (var item in normalized.OrderBy(p => p.Key == "settings.ini" ? 1 : 0)
            .ThenBy(p => p.Key, StringComparer.Ordinal))
        {
            if (!ValidTarget(item.Key) || !names.Add(item.Key) ||
                item.Value.Length > LauncherBackupArchive.MaxEntryBytes ||
                (total += item.Value.Length) > LauncherBackupArchive.MaxTotalBytes)
                throw new InvalidDataException("Unsafe restore target.");
            string live = Resolve(root, item.Key);
            string? oldHash = Identity(live);
            string newHash = Digest(item.Value);
            if (AppendOnly(item.Key) && oldHash is not null && oldHash != newHash)
                throw new IOException("Existing portrait or pending extension data conflicts.");
            string id = (++index).ToString("D4", System.Globalization.CultureInfo.InvariantCulture);
            if (oldHash is not null)
                CopyVerified(live, Path.Combine(originals, id), oldHash);
            WriteNew(Path.Combine(proposed, id), item.Value);
            if (Identity(Path.Combine(proposed, id)) != newHash || Identity(live) != oldHash)
                throw new IOException("Restore target changed during preparation.");
            entries.Add(new Entry(item.Key, id, oldHash, newHash));
        }
        var transaction = new Journal(1, entries.ToArray());
        WriteNew(journalPath + ".tmp", JsonSerializer.SerializeToUtf8Bytes(transaction));
        File.Move(journalPath + ".tmp", journalPath);
        // The durable journal now precedes every live write. If a process dies
        // before the commit marker, recovery rolls back the whole transaction.
        try
        {
            VerifyJournal(root, stage, transaction);
            int written = 0;
            foreach (var entry in transaction.Entries)
            {
                string live = Resolve(root, entry.Path);
                if (Identity(live) != entry.Original)
                    throw new IOException("Restore target changed.");
                if (entry.Original != entry.Proposed)
                    Publish(root, live, Path.Combine(proposed, entry.Id), entry.Proposed, entry.Original);
                afterWrite?.Invoke(++written);
            }
            foreach (var entry in transaction.Entries)
                if (Identity(Resolve(root, entry.Path)) != entry.Proposed)
                    throw new IOException("Restore verification failed.");
            // Marker published only after every proposed file is verified.
            string marker = Path.Combine(stage, CommitName);
            WriteNew(marker + ".tmp", "committed-v1"u8.ToArray());
            File.Move(marker + ".tmp", marker);
        }
        catch
        {
            // Roll back on an ordinary failure. If rollback cannot prove
            // ownership of every target, leave the journal for recovery.
            Recover(root, stage);
            throw;
        }
    }

    // true = no incomplete transaction remains. The caller may then delete
    // its own disposable stage. false/exception must block normal startup.
    internal static bool Recover(string root, string stage)
    {
        CheckStage(root, stage);
        string journalPath = Path.Combine(stage, JournalName);
        if (!File.Exists(journalPath)) return true;
        string marker = Path.Combine(stage, CommitName);
        if (File.Exists(marker))
        {
            if (!ReadBounded(marker, 64).AsSpan().SequenceEqual("committed-v1"u8))
                throw new IOException("Invalid restore commit marker.");
            // A committed restore is final. Newer normal user edits are not
            // rolled back, even if completed stage cleanup was interrupted.
            return true;
        }
        byte[] raw = ReadBounded(journalPath, 256 * 1024);
        var journal = JsonSerializer.Deserialize<Journal>(raw) ??
            throw new InvalidDataException("Unreadable restore journal.");
        VerifyJournal(root, stage, journal);
        // Preflight all live identities BEFORE rollback changes anything.
        foreach (var entry in journal.Entries)
        {
            string? current = Identity(Resolve(root, entry.Path));
            if (current != entry.Original && current != entry.Proposed)
                throw new IOException("Restore recovery found unrelated data changes.");
        }
        foreach (var entry in journal.Entries.Reverse())
        {
            string live = Resolve(root, entry.Path);
            string? current = Identity(live);
            if (current == entry.Original) continue;
            if (current != entry.Proposed)
                throw new IOException("Restore target changed during recovery.");
            if (entry.Original is null)
            {
                // The journal directly identifies the freshly created file.
                // Never recursively delete a user's directory.
                File.Delete(live);
                if (Identity(live) is not null) throw new IOException("Restore removal failed.");
            }
            else Publish(root, live, Path.Combine(stage, "restore-originals", entry.Id),
                entry.Original, entry.Proposed);
        }
        foreach (var entry in journal.Entries)
            if (Identity(Resolve(root, entry.Path)) != entry.Original)
                throw new IOException("Restore rollback verification failed.");
        // No more rollback is needed; remove the journal before its supporting
        // staged copies can be cleaned up by the caller.
        File.Delete(journalPath);
        return true;
    }

    static void VerifyJournal(string root, string stage, Journal journal)
    {
        if (journal.Version != 1 || journal.Entries is null ||
            journal.Entries.Length is < 1 or > LauncherBackupArchive.MaxEntries)
            throw new InvalidDataException("Invalid restore journal.");
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var ids = new HashSet<string>(StringComparer.Ordinal);
        foreach (var entry in journal.Entries)
        {
            if (entry is null || entry.Path is null || !ValidTarget(entry.Path) ||
                !names.Add(entry.Path) || entry.Id is null || !Regex.IsMatch(entry.Id, @"\A[0-9]{4}\z") ||
                !ids.Add(entry.Id) || entry.Proposed is null || !Hash.IsMatch(entry.Proposed) ||
                (entry.Original is not null && !Hash.IsMatch(entry.Original)))
                throw new InvalidDataException("Invalid restore record.");
            _ = Resolve(root, entry.Path);
            if (Identity(Path.Combine(stage, "restore-proposed", entry.Id)) != entry.Proposed ||
                Identity(Path.Combine(stage, "restore-originals", entry.Id)) != entry.Original)
                throw new IOException("Restore stage identity mismatch.");
        }
        if (!names.Contains("settings.ini"))
            throw new InvalidDataException("Restore journal lacks settings.");
    }

    static void CheckStage(string root, string stage)
    {
        if (!string.Equals(Path.GetDirectoryName(Path.GetFullPath(stage)), Path.GetFullPath(root),
            StringComparison.OrdinalIgnoreCase) ||
            !Regex.IsMatch(Path.GetFileName(stage), @"\Abackup-stage-[0-9a-f]{32}\z"))
            throw new IOException("Invalid restore stage.");
        CheckDirectory(root);
        CheckDirectory(stage);
    }

    static string Resolve(string root, string name)
    {
        if (!ValidTarget(name)) throw new InvalidDataException("Invalid restore target.");
        string live = Path.Combine(root, name.Replace('/', Path.DirectorySeparatorChar));
        // The name grammar has no dots as path components, no rooted names,
        // device paths, ADS or backslashes, and every parent is checked.
        CheckParentChain(root, Path.GetDirectoryName(live)!);
        return live;
    }

    static void CheckDirectory(string path)
    {
        var d = new DirectoryInfo(path);
        for (DirectoryInfo? current = d; current is not null; current = current.Parent)
            if (!current.Exists || (current.Attributes & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Unsafe restore directory.");
    }

    static void CheckParentChain(string root, string folder)
    {
        for (string? parent = folder; parent is not null; parent = Path.GetDirectoryName(parent))
        {
            if (Directory.Exists(parent)) CheckDirectory(parent);
            else if (File.Exists(parent)) throw new IOException("Restore parent is not a directory.");
            if (string.Equals(parent, root, StringComparison.OrdinalIgnoreCase)) return;
        }
        throw new IOException("Restore target escapes root.");
    }

    static string? Identity(string path)
    {
        if (Directory.Exists(path)) throw new IOException("Restore target is a directory.");
        if (!File.Exists(path)) return null;
        byte[] data = ReadBounded(path, LauncherBackupArchive.MaxEntryBytes);
        try { return Digest(data); }
        finally { CryptographicOperations.ZeroMemory(data); }
    }

    static string Digest(byte[] data) => Convert.ToHexString(SHA256.HashData(data));

    static byte[] ReadBounded(string path, int max)
    {
        CheckDirectory(Path.GetDirectoryName(path)!);
        if ((File.GetAttributes(path) & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != 0)
            throw new IOException("Unsafe restore file.");
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        if (stream.Length > max) throw new IOException("Restore file exceeds limits.");
        byte[] data = new byte[checked((int)stream.Length)];
        stream.ReadExactly(data);
        if (stream.ReadByte() != -1) throw new IOException("Restore file changed.");
        return data;
    }

    static void CopyVerified(string source, string destination, string expected)
    {
        byte[] data = ReadBounded(source, LauncherBackupArchive.MaxEntryBytes);
        try
        {
            if (Digest(data) != expected) throw new IOException("Restore source changed.");
            WriteNew(destination, data);
        }
        finally { CryptographicOperations.ZeroMemory(data); }
    }

    static void WriteNew(string path, byte[] data)
    {
        CheckDirectory(Path.GetDirectoryName(path)!);
        using var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        stream.Write(data);
        stream.Flush(true);
    }

    static void Publish(string root, string target, string source, string proposed, string? original)
    {
        string parent = Path.GetDirectoryName(target)!;
        CheckParentChain(root, parent);
        Directory.CreateDirectory(parent);
        CheckDirectory(parent);
        // Keep the temporary under the disposable transaction stage (also on
        // the root volume), so an interruption cannot leave a loose live file.
        string temporary = Path.Combine(Path.GetDirectoryName(source)!,
            "publish-" + Guid.NewGuid().ToString("N") + ".tmp");
        bool owned = false;
        try
        {
            CopyVerified(source, temporary, proposed);
            owned = true;
            if (Identity(target) != original)
                throw new IOException("Restore target changed before publication.");
            File.Move(temporary, target, overwrite: original is not null);
            owned = false;
            if (Identity(target) != proposed)
                throw new IOException("Restore target verification failed.");
        }
        finally { if (owned) try { File.Delete(temporary); } catch { } }
    }

    sealed record Journal(int Version, Entry[] Entries);
    sealed record Entry(string Path, string Id, string? Original, string Proposed);

    internal static bool Check()
    {
        string root = Path.Combine(Path.GetTempPath(), "tes3np-backup-test-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(root);
            string settings = Path.Combine(root, "settings.ini");
            string preference = Path.Combine(root, "chat-display-mode.txt");
            File.WriteAllText(settings, "original settings");
            File.WriteAllText(preference, "original preference");
            string trainer = "trainer/trainers-v1.txt";
            string trainerPath = Resolve(root, trainer);
            Directory.CreateDirectory(Path.GetDirectoryName(trainerPath)!);
            File.WriteAllText(trainerPath, "original trainer");
            string stage = Path.Combine(root, "backup-stage-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(stage);
            string portrait = "portraits/0123456789abcdef0123456789abcdef.png";
            var files = new Dictionary<string, byte[]>
            {
                ["settings.ini"] = "new settings"u8.ToArray(),
                ["chat-display-mode.txt"] = "new preference"u8.ToArray(),
                [portrait] = new byte[] { 1, 2, 3 },
                [trainer] = "ct-v1\t4638\t4639"u8.ToArray()
            };
            bool failed = false;
            try { Apply(root, stage, files, n => { if (n == 3) throw new IOException("fixture interruption"); }); }
            catch { failed = true; }
            if (!failed || File.ReadAllText(settings) != "original settings" ||
                File.ReadAllText(preference) != "original preference" || File.Exists(Resolve(root, portrait)) ||
                File.ReadAllText(trainerPath) != "original trainer" ||
                !Recover(root, stage))
                return false;
            string next = Path.Combine(root, "backup-stage-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(next);
            Apply(root, next, files);
            if (!Recover(root, next) || File.ReadAllText(settings) != "new settings" ||
                File.ReadAllText(preference) != "new preference" || !File.Exists(Resolve(root, portrait)) ||
                !File.ReadAllBytes(trainerPath).SequenceEqual(files[trainer]))
                return false;
            // A committed stale journal must not roll back later user changes.
            File.WriteAllText(settings, "subsequent edit");
            if (!Recover(root, next) || File.ReadAllText(settings) != "subsequent edit") return false;
            string conflict = Path.Combine(root, "backup-stage-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(conflict);
            files[portrait] = new byte[] { 9 };
            failed = false;
            try { Apply(root, conflict, files); } catch { failed = true; }
            return failed && File.ReadAllText(settings) == "subsequent edit" &&
                File.ReadAllBytes(Resolve(root, portrait)).SequenceEqual(new byte[] { 1, 2, 3 }) &&
                !ValidTarget("../settings.ini") && !ValidTarget("macros/extension.exe") &&
                !ValidTarget("trainer/other.txt") && !ValidTarget("trainer/script.exe");
        }
        catch { return false; }
        finally { try { Directory.Delete(root, true); } catch { } }
    }
}

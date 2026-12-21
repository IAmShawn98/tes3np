// Keep the launcher transfer command and progress payloads within a
// signed 32-bit WPARAM, reserving the lower bits for command/status.
internal static class ExpansionTransferProtocol
{
    internal const int MaxAttempt = 0x7FFFFF;

    internal static bool TryDecodeStart(long command, out int attempt)
    {
        attempt = 0;
        if (command <= 13 || command > ((long)MaxAttempt << 8 | 13) || (command & 255) != 13)
            return false;
        attempt = (int)(command >> 8);
        return attempt > 0;
    }

    internal static int EncodeProgress(int attempt, int code)
    {
        if (attempt <= 0 || attempt > MaxAttempt || (code < 0 || (code > 99 && code != 127)))
            throw new ArgumentOutOfRangeException();
        return (attempt << 7) | code;
    }

    // A failed SendMessageTimeout does not establish that the receiver
    // rejected ownership. Only a definite rejection permits deletion.
    internal static bool MayDeleteCompleted(bool accepted, bool uncertain)
        => !accepted && !uncertain;

    internal static bool Check()
    {
        foreach (int id in new[] { 1, 2, MaxAttempt })
        {
            if (!TryDecodeStart(((long)id << 8) | 13, out int actual) || actual != id)
                return false;
            foreach (int code in new[] { 0, 1, 99, 127 })
            {
                int packed = EncodeProgress(id, code);
                if ((packed >> 7) != id || (packed & 127) != code) return false;
            }
        }
        return !TryDecodeStart(13, out _) && !TryDecodeStart(-1, out _)
            && !TryDecodeStart(((long)MaxAttempt + 1) << 8 | 13, out _)
            && !TryDecodeStart(256 | 14, out _)
            && MayDeleteCompleted(false, false)
            && !MayDeleteCompleted(false, true) && !MayDeleteCompleted(true, false)
            && !MayDeleteCompleted(true, true);
    }
}

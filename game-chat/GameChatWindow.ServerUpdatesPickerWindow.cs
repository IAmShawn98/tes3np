using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using static GameChatNative;

internal sealed partial class GameChatWindow
{
    const string DiscordReactionPickerMode = "--discord-reaction-picker";
    Process? serverUpdatePickerProcess;
    Task serverUpdatePickerExit = Task.CompletedTask;
    bool startingServerUpdatePicker;
    int serverUpdatePickerGeneration;

    async Task<string?> ShowServerUpdatePicker(LatestUpdatesPanel panel, string postId)
    {
        await Task.Yield();
        bool CanOpen() => !closingChat && panel == serverUpdatesPanel && ServerUpdatesBodyExpanded &&
            CanShowServerUpdates && discordEnvironment != null &&
            ulong.TryParse(postId, NumberStyles.None, CultureInfo.InvariantCulture, out ulong messageId) &&
            messageId != 0 && displayedServerUpdates.Any(post => post.Id == postId);
        if (!CanOpen()) return "This update is no longer available.";
        if (startingServerUpdatePicker) return null;

        startingServerUpdatePicker = true;
        try
        {
            StopServerUpdatePicker();
            int generation = serverUpdatePickerGeneration;
            // Closing stdin asks the previous picker to shut down. Wait for
            // its actual exit before another process uses the same profile.
            // The UI thread remains free and panel/sign-out cancellation wins.
            await serverUpdatePickerExit.WaitAsync(TimeSpan.FromSeconds(5));
            if (generation != serverUpdatePickerGeneration || !CanOpen()) return null;

            // The picker reuses the installed Chat Host executable in a separate process.
            // There is no native parent, synchronous focus call, or shared UI thread.
            var start = new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "tes3np.ChatHost.exe"))
            {
                UseShellExecute = false,
                RedirectStandardInput = true
            };
            var anchor = panel.RectangleToScreen(panel.ClientRectangle);
            start.ArgumentList.Add(DiscordReactionPickerMode);
            start.ArgumentList.Add(postId);
            start.ArgumentList.Add(discordUsesCacheOptions ? "cache" : "default");
            foreach (int value in new[] { anchor.Left, anchor.Top, anchor.Right, anchor.Bottom })
                start.ArgumentList.Add(value.ToString(CultureInfo.InvariantCulture));

            var picker = Process.Start(start) ?? throw new InvalidOperationException("Could not start the reaction picker.");
            serverUpdatePickerProcess = picker;
            serverUpdatePickerExit = ObserveServerUpdatePickerExit(picker);
            Log("SERVER UPDATES | Discord picker started");
            return null;
        }
        catch (TimeoutException)
        {
            Log("SERVER UPDATES | Previous picker did not exit");
            return "Discord’s previous emoji picker is still closing. Try again.";
        }
        catch (Exception ex)
        {
            Log("SERVER UPDATES | Picker startup: " + ex.GetType().Name);
            return "The Discord emoji picker could not open.";
        }
        finally { startingServerUpdatePicker = false; }
    }

    async Task ObserveServerUpdatePickerExit(Process picker)
    {
        int result = 0;
        try { await picker.WaitForExitAsync(); result = picker.ExitCode; }
        catch (InvalidOperationException) { }
        finally
        {
            if (serverUpdatePickerProcess == picker)
            {
                serverUpdatePickerProcess = null;
                nextServerUpdatesCheck = DateTime.MinValue;
                if (!closingChat) Log("SERVER UPDATES | Picker closed" + (result == 0 ? "" : " with status " + result));
            }
            picker.Dispose();
        }
    }

    void StopServerUpdatePicker()
    {
        serverUpdatePickerGeneration++;
        var picker = serverUpdatePickerProcess;
        serverUpdatePickerProcess = null;
        if (picker == null) return;
        try { picker.StandardInput.Close(); }
        catch (InvalidOperationException) { }
        catch (IOException) { }
        nextServerUpdatesCheck = DateTime.MinValue;
    }

    internal static bool TryRunDiscordReactionPicker(string[] args)
    {
        if (args.Length == 0 || args[0] != DiscordReactionPickerMode) return false;
        if (args.Length != 7 || !ulong.TryParse(args[1], NumberStyles.None, CultureInfo.InvariantCulture, out ulong id) ||
            id == 0 || args[2] is not ("cache" or "default") || !Console.IsInputRedirected) return true;

        int[] bounds = new int[4];
        for (int i = 0; i < bounds.Length; i++)
            if (!int.TryParse(args[i + 3], NumberStyles.Integer, CultureInfo.InvariantCulture, out bounds[i])) return true;
        ApplicationConfiguration.Initialize();
        Application.SetDefaultFont(GameChatTypography.ThemeFont(9, FontStyle.Regular));
        using var picker = new DiscordReactionPickerForm(args[1], args[2] == "cache",
            Rectangle.FromLTRB(bounds[0], bounds[1], bounds[2], bounds[3]));
        Application.Run(picker);
        return true;
    }

    sealed record PickerViewport(double Left, double Top, double Right, double Bottom, double ViewWidth, double ViewHeight);
    sealed record PickerHoverPoint(double X, double Y, double ViewWidth, double ViewHeight)
    {
        internal bool IsValid => double.IsFinite(X) && double.IsFinite(Y) &&
            double.IsFinite(ViewWidth) && double.IsFinite(ViewHeight) &&
            ViewWidth > 0 && ViewHeight > 0 && X >= 0 && Y >= 0 && X < ViewWidth && Y < ViewHeight;
    }
    sealed record PickerViewState(PickerViewport? Picker, bool Dismissed);
    enum PickerOpenResult { Opened = 0, NeedsFocus = 1, PageUnavailable = 31, PreparationFailed, TriggerMissing, MenuMissing, InvalidCrop }

    static Rectangle ReactionPickerCrop(PickerViewport view, Size browserSize)
    {
        if (!double.IsFinite(view.ViewWidth) || !double.IsFinite(view.ViewHeight) ||
            view.ViewWidth <= 0 || view.ViewHeight <= 0 ||
            !double.IsFinite(view.Left) || !double.IsFinite(view.Top) ||
            !double.IsFinite(view.Right) || !double.IsFinite(view.Bottom) ||
            browserSize.Width <= 0 || browserSize.Height <= 0) return Rectangle.Empty;

        int left = (int)Math.Floor(Math.Clamp(view.Left / view.ViewWidth, 0, 1) * browserSize.Width);
        int top = (int)Math.Floor(Math.Clamp(view.Top / view.ViewHeight, 0, 1) * browserSize.Height);
        int right = (int)Math.Ceiling(Math.Clamp(view.Right / view.ViewWidth, 0, 1) * browserSize.Width);
        int bottom = (int)Math.Ceiling(Math.Clamp(view.Bottom / view.ViewHeight, 0, 1) * browserSize.Height);
        return right > left && bottom > top ? Rectangle.FromLTRB(left, top, right, bottom) : Rectangle.Empty;
    }

    sealed class DiscordReactionPickerForm : Form
    {
        static readonly Lazy<string> PickerPresentationScript = GameChatWeb.Page("discord-reaction-picker.js");
        static readonly Color PickerBackground = Color.FromArgb(35, 36, 40);
        readonly Panel viewport = new() { Dock = DockStyle.Fill, BackColor = PickerBackground };
        readonly WebView2 browser = new() { DefaultBackgroundColor = PickerBackground };
        readonly Label status = new()
        {
            Dock = DockStyle.Fill, BackColor = PickerBackground, ForeColor = Color.WhiteSmoke,
            TextAlign = ContentAlignment.MiddleCenter, Text = "Opening Discord emoji picker…"
        };
        readonly System.Windows.Forms.Timer pickerWatch = new() { Interval = 275 };
        readonly string postId;
        readonly bool useCacheOptions;
        readonly Rectangle anchor;
        Size browserSize;
        Rectangle lastCrop;
        DateTime focusedAt;
        bool checkingPicker, shownPicker, openingPicker, lostFocus;
        int missingChecks;
        readonly List<object> pickerProbes = new();
        PickerHoverPoint? lastHoverPoint;
        bool hoverDispatched;
        string secondHoverStatus = "not-attempted";
        int nativeHoverMoves;
        static readonly string[] ProbeFields = ["viewWidth", "viewHeight", "rowLeft", "rowTop", "rowRight", "rowBottom", "rowHovered", "documentFocused", "documentVisible", "rowButtons", "toolbarNodes", "reactionNamed", "globalMatches", "candidates", "outsideRow", "disabled", "notButton", "hidden", "offscreen", "occluded", "usable", "rowCenterHit", "otherMessageMatches", "unscopedMatches", "messageHovered", "messageIsRow", "trustedPointerOver", "trustedPointerEnter", "trustedPointerMove", "trustedMouseOver", "trustedMouseEnter", "trustedMouseMove", "rowEnterEvents", "messageEnterEvents"];

        internal DiscordReactionPickerForm(string postId, bool useCacheOptions, Rectangle anchor)
        {
            this.postId = postId;
            this.useCacheOptions = useCacheOptions;
            this.anchor = anchor;
            Text = "Add a reaction - Discord";
            FormBorderStyle = FormBorderStyle.FixedToolWindow;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            viewport.Controls.Add(browser);
            Controls.Add(viewport);
            Controls.Add(status);
            status.BringToFront();

            int dpi = Math.Max(96, DeviceDpi);
            PlacePicker(new Size(340 * dpi / 96, 115 * dpi / 96), true);
            Shown += LoadPicker;
            Deactivate += (_, _) => { if (shownPicker || openingPicker) lostFocus = true; };
            Activated += (_, _) => focusedAt = DateTime.UtcNow;
            pickerWatch.Tick += WatchPicker;
            FormClosed += (_, _) => pickerWatch.Dispose();
        }

        void PlacePicker(Size client, bool besidePanel)
        {
            var workArea = Screen.FromRectangle(besidePanel ? anchor : Bounds).WorkingArea;
            var outer = SizeFromClientSize(client);
            outer.Width = Math.Min(outer.Width, workArea.Width);
            outer.Height = Math.Min(outer.Height, workArea.Height);
            int x = besidePanel
                ? (anchor.Right + outer.Width <= workArea.Right ? anchor.Right : anchor.Left - outer.Width)
                : Left;
            int y = besidePanel ? anchor.Top : Top;
            var bounds = new Rectangle(Math.Clamp(x, workArea.Left, workArea.Right - outer.Width),
                Math.Clamp(y, workArea.Top, workArea.Bottom - outer.Height), outer.Width, outer.Height);
            if (Bounds != bounds) Bounds = bounds;
        }

        async void LoadPicker(object? sender, EventArgs args)
        {
            _ = WatchLauncherLifetime(Handle);
            try
            {
                // The native menu needs a normal Discord viewport for its internal layout.
                // That viewport stays the same size when the visible form shrinks to the menu.
                var workArea = Screen.FromRectangle(anchor).WorkingArea;
                int dpi = Math.Max(96, DeviceDpi);
                var chrome = SizeFromClientSize(Size.Empty);
                browserSize = new Size(Math.Min(920 * dpi / 96, Math.Max(1, workArea.Width - chrome.Width)),
                    Math.Min(720 * dpi / 96, Math.Max(1, workArea.Height - chrome.Height)));
                browser.Size = browserSize;

                var options = useCacheOptions ? new CoreWebView2EnvironmentOptions(DiscordCacheArguments) : null;
                var environment = await CoreWebView2Environment.CreateAsync(null, DiscordUserDataFolder, options)
                    .WaitAsync(TimeSpan.FromSeconds(10));
                if (IsDisposed) return;
                await browser.EnsureCoreWebView2Async(environment).WaitAsync(TimeSpan.FromSeconds(10));
                if (IsDisposed) return;

                var core = browser.CoreWebView2;
                ConfigureServerUpdatesBrowser(core);
                await core.AddScriptToExecuteOnDocumentCreatedAsync(PickerPresentationScript.Value);
                if (IsDisposed) return;
                string target = ServerUpdatesChannel + "/" + postId;
                core.Navigate(target);
                var deadline = DateTime.UtcNow.AddSeconds(12);
                while (DateTime.UtcNow < deadline)
                {
                    await Task.Delay(250);
                    if (IsDisposed) return;
                    if (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source)) continue;
                    if (await RunServerUpdateAction(core, new("picker-target", postId)) != "\"ready\"") continue;
                    if (IsDisposed) return;

                    PickerOpenResult result = await OpenAndPresent(core);
                    if (IsDisposed) return;
                    if (result == PickerOpenResult.Opened) pickerWatch.Start();
                    else if (result == PickerOpenResult.NeedsFocus)
                    {
                        lostFocus = true;
                        SetPickerStatus("Click this window to open Discord’s emoji menu.");
                        pickerWatch.Start();
                    }
                    else ShowPickerFailure(result);
                    return;
                }
                ShowPickerFailure(PickerOpenResult.PageUnavailable);
            }
            catch (Exception ex)
            {
                if (!IsDisposed) SetPickerStatus($"Discord could not open the reaction picker (0x{ex.HResult:X8}).");
            }
        }

        static async Task<PickerViewState?> ReadPickerView(CoreWebView2 core)
        {
            string result = await core.ExecuteScriptAsync("window.tes3npReactionPickerView?.()")
                .WaitAsync(TimeSpan.FromSeconds(3));
            return JsonSerializer.Deserialize<PickerViewState>(result);
        }

        async Task MovePointerOverUpdate(CoreWebView2 core)
        {
            if (IsDisposed || !IsPickerWindowActive() ||
                (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))) return;
            string result = await RunServerUpdateAction(core, new("picker-hover", postId));
            if (IsDisposed || !IsPickerWindowActive() ||
                (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source)) ||
                result.Length == 0 || result[0] != '{') return;
            var point = JsonSerializer.Deserialize<PickerHoverPoint>(result);
            if (point is not { IsValid: true }) return;
            lastHoverPoint = point;
            // Browser-local input only. Let Discord mount its normal hover
            // toolbar; the subsequent script clicks only the selected row's
            // enabled Add Reaction control. No desktop cursor movement.
            await core.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                JsonSerializer.Serialize(new { type = "mouseMoved", x = point.X, y = point.Y,
                    button = "none", buttons = 0, pointerType = "mouse" }))
                .WaitAsync(TimeSpan.FromSeconds(3));
            hoverDispatched = true;
            nativeHoverMoves++;

        }

        async Task MovePointerWithinUpdate(CoreWebView2 core)
        {
            // Poll the settled layout without re-scrolling or discarding the
            // original hover trace. A blocked hit-test is retried at the next
            // discovery poll, not treated as a completed motion.
            if (lastHoverPoint is not { IsValid: true } point || IsDisposed || !IsPickerWindowActive() ||
                (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))) return;
            string result = await RunServerUpdateAction(core, new("picker-hover-next", postId, HoverPoint: point));
            if (IsDisposed || !IsPickerWindowActive() ||
                (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))) return;
            // Only fixed diagnostic codes; never store raw browser output.
            if (result.Length == 0 || result[0] != '{')
            {
                secondHoverStatus = result switch
                {
                    "\"invalid-origin\"" => "invalid-origin",
                    "\"viewport-changed\"" => "viewport-changed",
                    "\"no-safe-point\"" => "no-safe-point",
                    "\"missing\"" => "row-missing",
                    _ => "no-point-result"
                };
                return;
            }
            var next = JsonSerializer.Deserialize<PickerHoverPoint>(result);
            if (next is not { IsValid: true } || next.ViewWidth != point.ViewWidth ||
                next.ViewHeight != point.ViewHeight ||
                Math.Abs(next.X - point.X) + Math.Abs(next.Y - point.Y) < 8)
            {
                secondHoverStatus = "point-rejected";
                return;
            }
            await core.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                JsonSerializer.Serialize(new { type = "mouseMoved", x = next.X, y = next.Y,
                    button = "none", buttons = 0, pointerType = "mouse" }))
                .WaitAsync(TimeSpan.FromSeconds(3));
            lastHoverPoint = next;
            nativeHoverMoves++;
            secondHoverStatus = "dispatched";
        }

        async Task CapturePickerProbe(CoreWebView2 core, int attempt)
        {
            if (pickerProbes.Count >= 5 || IsDisposed || !IsPickerWindowActive() ||
                (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))) return;
            try
            {
                string result = await RunServerUpdateAction(core, new("picker-probe", postId));
                if (IsDisposed || !IsPickerWindowActive() ||
                    (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))) return;
                int[]? values = result.Length <= 512 && result.StartsWith('[')
                    ? JsonSerializer.Deserialize<int[]>(result) : null;
                var probe = new Dictionary<string, int>();
                if (values?.Length == ProbeFields.Length && values.All(value => value is >= -100000 and <= 100000))
                    for (int i = 0; i < ProbeFields.Length; i++) probe[ProbeFields[i]] = values[i];
                pickerProbes.Add(new { attempt, nativeBrowserWidth = browser.ClientSize.Width,
                    nativeBrowserHeight = browser.ClientSize.Height, nativeClipWidth = viewport.ClientSize.Width,
                    nativeClipHeight = viewport.ClientSize.Height, browserFocused = browser.ContainsFocus,
                    hoverDispatched, lastHoverPoint, nativeHoverMoves, secondHoverStatus, probe });
            }
            catch (Exception) { } // Diagnostic failure cannot block the picker.
        }

        void SavePickerProbe(bool opened)
        {
            try
            {
                // Bounded, replaceable receipts for comparing the same message
                // before and after its first reaction. No Discord content.
                string path = opened
                    ? Path.Combine(Path.GetTempPath(), "tes3np-reaction-picker-success.json")
                    : Path.Combine(Path.GetTempPath(), "tes3np-reaction-picker-diagnostic.json");
                File.WriteAllText(path, JsonSerializer.Serialize(new { schema = 4,
                    capturedUtc = DateTime.UtcNow, outcome = opened ? "Opened" : "TriggerMissing",
                    probes = pickerProbes }, new JsonSerializerOptions { WriteIndented = true }));
            }
            catch (Exception) { }
        }

        async Task<PickerOpenResult> OpenAndPresent(CoreWebView2 core)
        {
            if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
            if (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))
                return PickerOpenResult.PageUnavailable;
            openingPicker = true;
            var originalBounds = Bounds;
            bool presented = false;
            try
            {
                var existing = await ReadPickerView(core);
                if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                if (existing?.Picker is { } ready && PresentPicker(ready))
                {
                    presented = true;
                    return PickerOpenResult.Opened;
                }

                string prepared = await core.ExecuteScriptAsync("window.tes3npPrepareReactionPicker?.() ?? false")
                    .WaitAsync(TimeSpan.FromSeconds(3));
                if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                if (prepared != "true") return PickerOpenResult.PreparationFailed;

                pickerProbes.Clear();
                lastHoverPoint = null;
                hoverDispatched = false;
                nativeHoverMoves = 0;
                secondHoverStatus = "not-attempted";

                // The full native browser must be exposed to input while Discord
                // resolves the message's reaction control. A large CSS viewport
                // inside a small clipped HWND does not deliver equivalent hover
                // input. Keep the opaque page cover until the emoji picker exists.
                // Reset an earlier picker crop when reopening after a focus change.
                if (!lastCrop.IsEmpty)
                {
                    if (SetWindowRgn(browser.Handle, IntPtr.Zero, true) == 0)
                        return PickerOpenResult.PreparationFailed;
                    browser.Location = Point.Empty;
                    lastCrop = Rectangle.Empty;
                }
                PlacePicker(browserSize, false);
                await Task.Delay(250);
                if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                if (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))
                    return PickerOpenResult.PageUnavailable;
                if (viewport.ClientSize.Width < browserSize.Width ||
                    viewport.ClientSize.Height < browserSize.Height)
                    return PickerOpenResult.PreparationFailed;
                status.Hide();
                browser.Focus();
                bool positioned = false;
                for (int attempt = 0; attempt < 9; attempt++)
                {
                    if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                    if (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))
                        return PickerOpenResult.PageUnavailable;
                    if (attempt == 0 || attempt == 1 || attempt == 5 || attempt == 8)
                        await CapturePickerProbe(core, attempt);
                    if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                    if (!IsServerUpdatesRoute(core.Source) && !IsServerUpdatesMessageRoute(core.Source))
                        return PickerOpenResult.PageUnavailable;
                    if (await RunServerUpdateAction(core, new("picker", postId)) == "\"clicked\"") break;
                    if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                    if (attempt == 8)
                    {
                        SavePickerProbe(false);
                        return PickerOpenResult.TriggerMissing;
                    }
                    // Keep the already-visible native Add Reaction path first.
                    // Otherwise scroll once, allow layout to settle, then resolve
                    // the hover. Subsequent discovery polls re-hit-test the same
                    // message without scrolling or resetting its trace.
                    if (!positioned)
                    {
                        positioned = await RunServerUpdateAction(core, new("picker-position", postId)) == "\"positioned\"";
                    }
                    else if (!hoverDispatched)
                    {
                        await MovePointerOverUpdate(core);
                    }
                    else if (nativeHoverMoves < 3)
                    {
                        await MovePointerWithinUpdate(core);
                    }
                    await Task.Delay(250);
                }
                bool measured = false;
                for (int attempt = 0; attempt < 24; attempt++)
                {
                    if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                    var state = await ReadPickerView(core);
                    if (IsDisposed || !IsPickerWindowActive()) return PickerOpenResult.NeedsFocus;
                    if (state?.Picker is { } view)
                    {
                        measured = true;
                        if (PresentPicker(view))
                        {
                            presented = true;
                            SavePickerProbe(true);
                            return PickerOpenResult.Opened;
                        }
                    }
                    await Task.Delay(150);
                }
                return measured ? PickerOpenResult.InvalidCrop : PickerOpenResult.MenuMissing;
            }
            finally
            {
                // A failed or deferred open must not leave the oversized
                // loading window in place. Successful opens use the picker crop.
                if (!presented && !IsDisposed) Bounds = originalBounds;
                openingPicker = false;
            }
        }

        bool PresentPicker(PickerViewport view)
        {
            Rectangle crop = ReactionPickerCrop(view, browserSize);
            if (crop.IsEmpty) return false;
            if (crop != lastCrop)
            {
                // Clip the browser host HWND as well as its parent panel. The full
                // channel is never revealed while the native menu is being cropped.
                var region = CreateRectRgn(crop.Left, crop.Top, crop.Right, crop.Bottom);
                if (region != IntPtr.Zero && SetWindowRgn(browser.Handle, region, true) == 0) DeleteObject(region);
                browser.Location = new Point(-crop.Left, -crop.Top);
                PlacePicker(crop.Size, !shownPicker);
                lastCrop = crop;
            }
            shownPicker = true;
            missingChecks = 0;
            status.Hide();
            return true;
        }

        async void WatchPicker(object? sender, EventArgs args)
        {
            if (IsDisposed || checkingPicker || !IsPickerWindowActive() || browser.CoreWebView2 is not { } core) return;
            checkingPicker = true;
            try
            {
                var state = await ReadPickerView(core);
                if (IsDisposed) return;
                if (state?.Picker is { } view && PresentPicker(view))
                {
                    // Give Discord time to finish its focus transition before
                    // treating a later disappearance as an intentional close.
                    if (IsPickerWindowActive() && DateTime.UtcNow - focusedAt > TimeSpan.FromMilliseconds(750))
                        lostFocus = false;
                    return;
                }
                if (state?.Dismissed == true) { Close(); return; }
                if (++missingChecks < 2) return;
                if (!IsPickerWindowActive())
                {
                    lostFocus = true;
                    SetPickerStatus("The emoji picker will reopen when you return.");
                    return;
                }
                if (!lostFocus) { Close(); return; }

                lostFocus = false;
                SetPickerStatus("Reopening Discord emoji picker…");
                PickerOpenResult result = await OpenAndPresent(core);
                if (IsDisposed || result == PickerOpenResult.Opened) return;
                if (result == PickerOpenResult.NeedsFocus)
                {
                    lostFocus = true;
                    SetPickerStatus("Click this window to reopen Discord’s emoji menu.");
                    return;
                }
                pickerWatch.Stop();
                ShowPickerFailure(result);
            }
            catch (Exception ex)
            {
                if (IsDisposed || !IsPickerWindowActive()) return;
                pickerWatch.Stop();
                SetPickerStatus($"Discord could not display the emoji picker (0x{ex.HResult:X8}).");
            }
            finally { checkingPicker = false; }
        }

        bool IsPickerWindowActive() => IsHandleCreated && GetForegroundWindow() == Handle;

        void ShowPickerFailure(PickerOpenResult result)
        {
            Environment.ExitCode = (int)result;
            SetPickerStatus(result switch
            {
                PickerOpenResult.PageUnavailable => "Discord could not locate this update.",
                PickerOpenResult.PreparationFailed => "The Discord emoji window could not be prepared.",
                PickerOpenResult.TriggerMissing => "Discord did not offer Add Reaction for this update.",
                PickerOpenResult.InvalidCrop => "Discord opened the emoji menu, but its bounds could not be displayed.",
                _ => "Discord’s Add Reaction button was found, but the emoji menu did not appear."
            });
        }

        void SetPickerStatus(string text)
        {
            status.Text = text;
            status.Show();
            status.BringToFront();
        }

        static Task WatchLauncherLifetime(IntPtr window) => Task.Run(async () =>
        {
            // The parent writes nothing to this pipe. EOF also covers parent process termination.
            using var input = Console.OpenStandardInput();
            try { input.ReadByte(); }
            catch (IOException) { }
            PostMessage(window, 0x0010, IntPtr.Zero, IntPtr.Zero); // WM_CLOSE
            await Task.Delay(TimeSpan.FromSeconds(3)).ConfigureAwait(false);
            // Only the picker process runs this mode. A hung renderer must not leave it orphaned.
            Environment.Exit(0);
        });
    }
}

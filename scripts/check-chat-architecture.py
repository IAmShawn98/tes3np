"""Guard TES3NP's Chat Host against recurring persistence/auth regressions.

These checks enforce cross-process architectural contracts, not C# syntax.
The Windows CI job also builds the Chat Host to catch compiler errors.
"""
from pathlib import Path
import re
import sys

from game_chat_source import read_game_chat_sources

ROOT = Path(__file__).resolve().parents[1]
chat_root = ROOT / "game-chat"
chat_web = chat_root / "web"
source = read_game_chat_sources(ROOT)
feed_extractor = (chat_web / "extract-feed.js").read_text(encoding="utf-8-sig")
discord_sign_in = (chat_web / "discord-sign-in.js").read_text(encoding="utf-8-sig")
expansion_browser = (chat_web / "expansion-downloads.js").read_text(encoding="utf-8-sig")
sign_in_card = (chat_root / "DiscordSignInCard.cs").read_text(encoding="utf-8-sig")
chat_renderer = (chat_root / "GameChatWindow.Renderer.cs").read_text(encoding="utf-8-sig")
chat_window = (chat_root / "GameChatWindow.cs").read_text(encoding="utf-8-sig")
server_updates = (chat_root / "GameChatWindow.ServerUpdates.cs").read_text(encoding="utf-8-sig")
updates_panel = (chat_root / "GameChatWindow.ServerUpdatesPanel.cs").read_text(encoding="utf-8-sig")
chat_history = (chat_root / "GameChatWindow.History.cs").read_text(encoding="utf-8-sig")
chat_expansion = (chat_root / "GameChatWindow.Expansion.cs").read_text(encoding="utf-8-sig")
happy_hour = (chat_root / "GameChatWindow.HappyHour.cs").read_text(encoding="utf-8-sig")
happy_hour_banner = (chat_root / "GameChatWindow.HappyHourBanner.cs").read_text(encoding="utf-8-sig")
message_page = (chat_web / "message-feed.html").read_text(encoding="utf-8-sig")
app_state = (ROOT / "src" / "state.ahk").read_text(encoding="utf-8-sig")
bootstrap = (ROOT / "src" / "app" / "bootstrap.ahk").read_text(encoding="utf-8-sig")
controls = (ROOT / "src" / "ui" / "controls.ahk").read_text(encoding="utf-8-sig")
jiub_ui = (ROOT / "src" / "ui" / "happy-hour.ahk").read_text(encoding="utf-8-sig")
settings_ui = (ROOT / "src" / "ui" / "v016-refinements.ahk").read_text(encoding="utf-8-sig")
patcher = (ROOT / "src" / "ui" / "patcher.ahk").read_text(encoding="utf-8-sig")
session = (ROOT / "src" / "game" / "session.ahk").read_text(encoding="utf-8-sig")
resource_generator = (ROOT / "scripts" / "generate-bundled-resources.py").read_text(encoding="utf-8-sig")
expansion_upload = (ROOT / "src" / "ui" / "expansion-upload.ahk").read_text(encoding="utf-8-sig")
loading_ui = (ROOT / "src" / "ui" / "loading.ahk").read_text(encoding="utf-8-sig")
native_renderer = (ROOT / "src" / "ui" / "renderer.ahk").read_text(encoding="utf-8-sig")
windows_build = (ROOT / "scripts" / "build-windows.ps1").read_text(encoding="utf-8-sig")
diagnostic_fixture = (ROOT / "scripts" / "test-expansion-diagnostics.ahk").read_text(encoding="utf-8-sig")
front_layout = (ROOT / "src" / "ui" / "front-page.ahk").read_text(encoding="utf-8-sig")
embedded_chat = (ROOT / "src" / "ui" / "embedded-chat.ahk").read_text(encoding="utf-8-sig")
entry_script = (ROOT / "tes3np.ahk").read_text(encoding="utf-8-sig")
launcher_smoke_tests = (ROOT / "scripts" / "launcher-smoke-tests.ahk").read_text(encoding="utf-8-sig")
display_settings = (ROOT / "src" / "ui" / "launcher-settings.ahk").read_text(encoding="utf-8-sig")
launcher_layout = (ROOT / "src" / "ui" / "launcher-layout.ahk").read_text(encoding="utf-8-sig")
update_check = (ROOT / "src" / "app" / "update-check.ahk").read_text(encoding="utf-8-sig")
chat_project = (chat_root / "tes3np.GameChat.csproj").read_text(encoding="utf-8-sig")
errors = []


def expect(label: str, condition: bool) -> None:
    if not condition:
        errors.append(label)


def section_between(text: str, start: str, end: str) -> str:
    """Return the guarded function section, or empty text if it was removed.

    Missing/renamed source must cause an explicit contract failure rather
    than crashing the entire build preflight.
    """
    start_at = text.find(start)
    if start_at == -1:
        return ""
    end_at = text.find(end, start_at + len(start))
    if end_at == -1:
        return ""
    return text[start_at:end_at]


def in_order(text: str, *fragments: str) -> bool:
    """Check first occurrences and fail cleanly if any fragment is absent."""
    previous = -1
    for fragment in fragments:
        position = text.find(fragment)
        if position <= previous:
            return False
        previous = position
    return True


expect(
    "Unused backfill reanchor tracking flag must remain removed (CS0414)",
    "initialBackfillReanchored" not in source,
)

expect(
    "Retired no-op native scrollbar helper must remain removed",
    "HideNativeChatScrollbar" not in source,
)
expect(
    "Unreachable clipboard-based RichEdit image paste must remain removed",
    "AppendChatImage" not in source,
)

expect(
    "Game Updates shares its gold scrollbar with the native fallback",
    'scrollTotal = Math.Max(1, message.GetProperty("height").GetInt32());' in updates_panel
    and 'ScrollBy("to", (int)Math.Round(metrics.Maximum * fraction));' in updates_panel
    and 'ReadFallbackScroll();' in updates_panel and 'ShowScrollBar' not in source,
)
expect(
    "Obsolete browser message-feed variable must remain removed",
    "lastState" not in source,
)
expect(
    "Live message feed scrolling remains wired to custom scrollbar",
    "void ScrollChatToThumb(int y, int dragOffset)" in source
    and "readonly BufferedScrollbar goldScrollbar = new()" in source
    and "new ResizeObserver(metrics).observe(feed);" in message_page
    and "feed.addEventListener('scroll',metrics);" in message_page,
)
expect(
    "Game Chat can reopen from older-message anchors and keeps scrolling activity from expiring the panel",
    'bool onChannel = IsGameChatRoute(url);' in source
    and 'if (IsGameChatRoute(before))' in source
    and 'path.StartsWith(Channel + "/", StringComparison.OrdinalIgnoreCase)' in source
    and 'ulong.TryParse(path.AsSpan(Channel.Length + 1), System.Globalization.NumberStyles.None,' in source
    and 'if (!discordChannelReady && !connectingChat && !nativeMode)' in source
    and "noteScroll(e.deltaY>0)" in message_page
    and "{type:'interaction',stopHistory}" in message_page
    and 'if (chatOpen) lastChatActivity = DateTime.Now;' in source
    and '!goldScrollbar.Capture &&' in source
    and 'goldScrollbar.MouseCaptureChanged +=' in source
    and 'if (!chatOpen || !initialBackfillComplete || (!userScrolledChat && !forceTop)) return;' in source
    and in_order(section_between(source, 'void SetChatOpen(bool show)', 'static double OwnerLayoutScale'),
                 'goldScrollbar.Capture = false;', 'historyCatchupActive = false;',
                 'else if (!chatOpen) lastChatActivity = DateTime.Now;', 'chatOpen = show;',
                 'if (!show) SetOwnedChatVisibility(owner, Handle, false);'),
)
expect(
    "History and Expansion callbacks ignore stale navigation or a replaced download request",
    in_order(chat_history, "ulong navigationId = discordNavigationId;",
             "await web.CoreWebView2.ExecuteScriptAsync(script).WaitAsync(TimeSpan.FromSeconds(5));",
             "navigationId != discordNavigationId) return;", 'if (result.Contains("no-message-list")')
    and in_order(chat_expansion, "ulong requestGeneration = expansionPromptGeneration;",
                 "await core.ExecuteScriptAsync(", "if (!IsCurrentExpansionPrompt(requestGeneration, navigationId)) return;",
                 "CompletePendingExpansionPrompt();")
    and "requestGeneration == expansionPromptGeneration" in chat_expansion
    and "navigationId == discordNavigationId && !discordNavigationInProgress" in chat_expansion,
)

expect(
    "AHK must establish the Roaming AppData root",
    'AppDataDirectory := A_AppData "\\tes3np"' in app_state,
)
expect(
    "Chat Host must establish exactly one Roaming AppData root",
    source.count("SpecialFolder.ApplicationData") == 1
    and 'SpecialFolder.ApplicationData), "tes3np"' in source,
)
expect(
    "Chat Host must not read or write obsolete Local AppData Happy Hour markers",
    "SpecialFolder.LocalApplicationData" not in source
    and "LegacyHappyHourSeenFile" not in source
    and "happyHourSeenFile" not in source,
)
for name, expected in {
    "gameChatLogDirectory": 'Path.Combine(ChatDataRoot, "Logs")',
    "chatModeFile": 'Path.Combine(ChatDataRoot, "chat-display-mode.txt")',
    "logPath": 'Path.Combine(ChatDataRoot, "chat-host.log")',
}.items():
    expect(f"{name} must use canonical Roaming AppData", expected in source)
expect(
    "WebView2 profile must be under the canonical data root",
    'Path.Combine(ChatDataRoot, "chat-webview2")' in source,
)
expect(
    "No dead marker migration or popup-only state remains",
    "hadSavedChatArchiveAtStartup" not in source
    and "GetLastSeenHappyHour" not in source
    and "SaveLastSeenHappyHour" not in source,
)
expect(
    "Only indexed real Discord messages may create an event",
    "ulong candidate = LatestArchivedHappyHourId();" in source
    and "Math.Max(archivedId, previouslyVerifiedId)" not in source,
)
expect(
    "Activation text must belong to the Discord bot, not quoted player chat",
    'bool isHappyHour = IsHappyHourAuthor(sourceAuthor) &&' in source
    and 'if (IsHappyHourAuthor(entry.Value.User) &&' in happy_hour
    and 'user.Contains("Yagrum", StringComparison.OrdinalIgnoreCase)' in happy_hour,
)
expect(
    "A newer verified image must not be superseded by older text",
    "foreach (ulong imageId in verifiedHappyHourImageIds)" in source
    and "foreach (var entry in archivedChat.Reverse()) {\n            if (entry.Key <= latest) break;" in source,
)
expect(
    "Only the authentic Discord-backed Happy Hour banner remains",
    "ShowHappyHourBannerForMessage(ulong activationId)" in source
    and "ShowHappyHourBannerForMessage(latest);" in source
    and "ShowHappyHourAlert(" not in source
    and "happyHourAlert" not in source
    and "GoldText(" not in source
    and "CloseHappyHourPopup(" not in source
    and "happyHourDemoSeenFile" not in source
    and "GoldHappyHourWindow(480" not in source
    and "Form? happyHourAlert" not in source,
)
happy_hour_refresh = section_between(
    happy_hour_banner, "void RefreshHappyHourBanner()", "void ShowHappyHourBannerForMessage("
)
happy_hour_clock = section_between(
    happy_hour_banner, "void RefreshHappyHourBannerClock()", "void RefreshHappyHourBanner()"
)
expect(
    "Happy Hour countdown updates during any open launcher menu without stealing focus",
    in_order(happy_hour_refresh, "RefreshHappyHourBannerClock();", "if (OtherLauncherDialogOpen())")
    and "RefreshHappyHourBannerClock();" in section_between(
        happy_hour_refresh, "banner.Show();", "Banner window created",
    )
    and "HappyHourBannerTime(happyHourEndsAt)" in happy_hour_clock
    and "DateTimeOffset.UtcNow" in happy_hour_clock
    and "LayoutHappyHourBannerContents();" in happy_hour_clock
    and "SetNativeWindowOwner(banner.Handle, owner);" in happy_hour_refresh
    and "if (!happyHourBanner.Visible)" in happy_hour_refresh
    and "else if (happyHourBanner.Visible)" in happy_hour_refresh
    and "new System.Windows.Forms.Timer { Interval = 1000 }" in source
    and "DiscordTimestamp(activationId).AddHours(1)" in source,
)
expect(
    "Banner presentation is independent of Discord authentication",
    "if (activationId == 0 || closingChat || IsDisposed) return;" in source
    and "void RefreshHappyHourBanner()\n    {\n        if ((!restartNotice.BannerActive && happyHourEndsAt <= DateTimeOffset.UtcNow) || !IsWindow(owner))" in source
    and "void DetectLatestHappyHour()\n    {\n        if (closingChat || IsDisposed) return;" in source,
)
expect(
    "Only authenticated Discord can fetch or page new messages",
    "if (!discordChannelReady || initialBackfillComplete" in source
    and "discordLoginVisible || !discordChannelReady) return;" in source
    and "void SuspendHappyHourUntilDiscordReturns(string reason)" in source,
)
expect(
    "Offline startup consults real archived messages, not login or marker state",
    "// Load it immediately, whether this browser is signed in or not.\n        DetectLatestHappyHour();" in source
    and "ulong latest = LatestArchivedHappyHourId();" in source
    and "LegacyHappyHourSeenFile" not in source,
)
expect(
    "Logging out must preserve a valid banner and its expiry timer",
    "Verified Happy Hour banner remains independent." in source
    and "Keep the existing genuine activation, its absolute expiry," in source
    and "if (happyHourEndsAt <= DateTimeOffset.UtcNow) {" in source,
)
expect(
    "Only real Discord snowflake IDs may determine expiry",
    "DiscordTimestamp(activationId).AddHours(1)" in source,
)
expect(
    "Legacy unguarded Happy Hour test mode must remain removed",
    "PreviewExpiredHappyHourForTesting" not in source
    and "activeHappyHourCutoff" not in source,
)
expect(
    "Happy Hour discovery and display reject expired announcements",
    "ShowExpiredHappyHourForAlphaTest" not in source
    and "DiscordTimestamp(latest).AddHours(1) > DateTimeOffset.UtcNow" in source
    and "DiscordTimestamp(candidate).AddHours(1) > DateTimeOffset.UtcNow" in source
    and "ends <= DateTimeOffset.UtcNow) return;" in source
    and "HappyHourBannerTime(happyHourEndsAt)" in source
    and "Math.Max(0, Math.Ceiling((end - DateTimeOffset.UtcNow).TotalSeconds))" in source,
)
expect(
    "Image-only Happy Hours keep source media, retry after quiet-feed failures and retain known authors",
    'void RetryDueHappyHourImages()' in source
    and 'RetryDueHappyHourImages();' in chat_window
    and 'nextHappyHourImageRetry = now.AddSeconds(2);' in source
    and 'failedImageAttempts[url] = attempts;' in source
    and 'LogHappyHourSourceImageCoverage(messages);' in source
    and 'window.__tes3npSourceAuthorById' in feed_extractor,
)
expect(
    "Manual history browsing must restore the verified hidden Discord live source",
    'bool manualHistorySourceMoved;' in chat_history
    and 'if (!forHappyHour) manualHistorySourceMoved = true;' in chat_history
    and 'void RestoreLiveSourceAfterManualHistory()' in chat_history
    and 'Restoring live Discord source after manual history browsing' in chat_history
    and 'historyCatchupActive = false;' in chat_renderer,
)

expect(
    "Recent cached Happy Hour does not suppress searches for newer activations",
    'checking for a newer Discord activation' in source
    and 'initialBackfillComplete = false;\n            initialBackfillStarted = DateTime.MinValue;\n            initialBackfillAttempts = 0;' in source
    and 'initialBackfillComplete = true;\n                    Log("HAPPY HOUR | Verified cached activation:' not in source
    and 'skipping historical Discord pagination' not in source
    and 'bool verifiedLatest = candidateId > 0 &&' in source
    and 'oldestLoaded <= DiscordTimestamp(candidateId);' in source
    and 'bool pastActiveWindow = oldestLoaded <=' in source
    and 'void BackfillUntilHappyHour()' in source
    and 'initialBackfillComplete = true;' in source,
)
expect(
    "Historical Happy Hour search retains its bounded production one-hour window",
    "bool pastActiveWindow = oldestLoaded <= DateTimeOffset.UtcNow.AddHours(-1);" in source
    and "initialBackfillAttempts >= 500" in source
    and "TimeSpan.FromMinutes(6)" in source,
)

expect(
    "Happy Hour scans only source-observed pages after a verified current Discord tail",
    "SeekLatestMessagesScript = GameChatWeb.Page(\"seek-latest-messages.js\")" in source
    and "ResetHappyHourSourceSearch();" in source
    and "IsRecentHappyHourTail(currentId, DateTimeOffset.UtcNow)" in source
    and "happyHourTailStableChecks >= 2" in source
    and "ObserveHappyHourSourcePage(messages, feedNavigationId);" in source
    and "ObserveHappyHourSourcePage(DiscordFeedReader.Read(json), feedNavigationId);" in source
    and "DateTimeOffset oldestLoaded = DiscordTimestamp(happyHourSearchOldestId);" in source
    and "bool complete = HappyHourSourceWindowCovered(happyHourTailConfirmed," in source
    and "if (!liveTailConfirmed || oldestSourceMessageId == 0) return false;" in source
    and "_ = LoadOlderMessages(true);" in source
    and "history.Count == 0) return;" not in section_between(
        source, "void BackfillUntilHappyHour()", "void RequestOlderMessages("
    )
    and "DiscordTimestamp(history.First().Key)" not in section_between(
        source, "void BackfillUntilHappyHour()", "void RequestOlderMessages("
    ),
)
expect(
    "Live source recovery is bounded, preserves manual history and requires observed tail evidence",
    "LiveTailRecoveryDue(" in chat_history
    and "now - since >= TimeSpan.FromSeconds(30)" in chat_history
    and "nextLiveTailRecovery = now.AddMinutes(2);" in chat_history
    and "nextLiveMaintenanceRefresh = now.AddMinutes(10);" in chat_history
    and "LiveMaintenanceRefreshDue(nextLiveMaintenanceRefresh, now)" in chat_history
    and "if (liveSourceRefreshChecking || MaintainLiveSourceRefresh()) return;" in chat_history
    and "return RefreshHiddenLiveSource(true, now);" in chat_history
    and "core.Reload();" in chat_history
    and "id != 0 && id >= latestMessageId" in chat_history
    and "loadingHistory || manualHistorySourceMoved" in chat_history
    and "lastLiveFeedReadNavigationId == navigationId" in chat_history
    and "present && LiveFeedReadIsRecent(navigationId, now)" in chat_history
    and "RecordLiveFeedRead(feedNavigationId);" in source
    and "happyHourTailCandidateAt < TimeSpan.FromSeconds(15)" in chat_history
    and "(!initialBackfillComplete && happyHourTailConfirmed)" in chat_history
    and "(chatOpen && (historyCatchupActive || ChatComposerHasFocus))" in chat_history
    and "_ = MonitorLiveSourceTail();" in chat_history
    and "restoredTailNavigationId != discordNavigationId" in chat_history
    and "DiscordFeedReader.Read(json).Any(row => row.Id >= restoredTailId)" in chat_history
    and "json == lastRestoredFeed" not in chat_history
    and "ExecuteScriptAsync(HideChannelHeaderScript.Value).WaitAsync(TimeSpan.FromSeconds(4))" in source,
)
expect(
    "Happy Hour DOM helper and native coverage regression fixture are built",
    (chat_web / "seek-latest-messages.js").is_file()
    and 'button.getClientRects().length > 0' in (chat_web / "seek-latest-messages.js").read_text(encoding="utf-8")
    and 'jump to (?:present|latest)' in (chat_web / "seek-latest-messages.js").read_text(encoding="utf-8")
    and "GameChatWindow.CheckHappyHourHistoryCoverage()" in source
    and "--check-happy-hour-history" in source,
)

expect(
    "Archive must be written with replace-on-complete semantics",
    "WriteChatArchiveAtomically(indexPath," in source
    and "WriteChatArchiveAtomically(textPath," in source
    and "File.Move(temporary, path, true);" in source,
)
expect(
    "Archive writes use a single background snapshot and retry independently of the feed",
    "Task<string?>? chatArchiveSave;" in source
    and "chatLogLoaded = indexArchiveRead && textArchiveRead;" in source
    and "if (!pending.IsCompleted) return;" in source
    and "chatArchiveDirty = true;\n                nextChatArchiveSave = DateTimeOffset.UtcNow.AddSeconds(5);" in source
    and "historyWatch.Tick += MaintainHistory;" in source
    and "if (chatArchiveDirty && !chatLogLoaded) EnsureChatLogLoaded();\n        FlushPendingChatArchive();" in source
    and in_order(source, "Task<string?> QueueChatArchiveSave(", "}).ToArray();",
                 "return Task.Run(async () =>", "SaveChatArchive(records, indexPath, textPath);")
    and "finally { refreshingNativeFeed = false; }" in source,
)
expect(
    "The final archive write follows an active write and drains after the UI loop",
    "chatArchiveSave = QueueChatArchiveSave(chatArchiveSave);" in source
    and "await previous.ConfigureAwait(false)" in source
    and "QueueFinalChatArchiveSave();" in source
    and in_order(source, "Application.Run(chat);", "chat.WaitForChatArchiveOnExit();")
    and "pending.Wait(TimeSpan.FromSeconds(3))" in source
    and in_order(embedded_chat, "SendLauncherChatCommand(14)", '"UInt", 5000, "UInt"', '"TerminateProcess", "Ptr", handle')
    and '!gracefulOnly && GameProcessWaitState(handle) = "running"' in embedded_chat,
)
expect(
    "Fresh authentication starts the native renderer with a bounded navigation wait",
    "await InitMessageBrowser(env);" in source
    and "rendererNavigation.Task.WaitAsync(TimeSpan.FromSeconds(8))" in source
    and "messageBrowserReady = e.IsSuccess;" in source
    and "e.NavigationId != messagePageNavigationId" in source,
)
discord_auth = section_between(source, "async Task CheckDiscordAuthentication()", "static readonly Lazy<string> DiscordSignInScript")
discord_recovery = section_between(source, "async Task RetryStalledDiscordChannel(", "async Task CheckDiscordAuthentication()")
expect(
    "First login waits for actual message rows and only retries a stalled channel once",
    "channelRetryAt = DateTime.UtcNow.AddSeconds(8);" in source
    and "web.CoreWebView2.DOMContentLoaded +=" in source
    and ".some(row => /^chat-messages-[0-9]+-[0-9]+$/.test(row.id))" in discord_auth
    and in_order(discord_recovery, "DateTime.UtcNow < retryAt", "await ChatComposerIsEmptyForRefresh()",
                 "channelRetryAt = null;", "core.Stop();", "core.Navigate(Channel);")
    and "bool keepChatVisible = discordSignInRequested &&" in source
    and 'path is "/quest-home" or "/quests" or "/shop" or "/store"' in source
    and in_order(
        discord_auth,
        "IsDiscordAppRoute(url)",
        "RestoreGameChatAfterSignIn();",
        "core.Navigate(Channel);",
        'if (!onChannel || state != "\\"chat\\"")',
        "discordChannelReady = true;",
    )
    and in_order(
        section_between(source, "void RestoreGameChatAfterSignIn()", "async Task UpdateViewMode()"),
        "discordLoginVisible = false;",
        "popup.Park(owner);",
        "ShowConnectingChat();",
    ),
)
expect(
    "The authenticated Discord browser keeps its original window after sign-in",
    "protected override bool ShowWithoutActivation => parked;" in sign_in_card
    and "desktop.Right + 32" in sign_in_card
    and "if (popup.UpdateParkedLayout()) return;" in source
    and "popup.PrepareSignIn();" in source
    and "if (web.Parent != chatViewport) return;" in source
    and "if (web.Parent == chatViewport) web.Visible = false;" in chat_renderer
    and "web.Parent = chatViewport;" not in source,
)

discord_sign_in_handler = section_between(
    source, "void HandleDiscordSignInMessage(", "async Task RetryStalledDiscordChannel("
)
expect(
    "Discord credential submission updates the launcher using profile-checking state",
    'AddScriptToExecuteOnDocumentCreatedAsync(DiscordSignInProgressScript.Value)' in source
    and in_order(discord_sign_in_handler, 'case "tes3np-sign-in-started":',
                 "SetDiscordAccountStatus(DiscordAccountStatus.Checking);", "PublishDiscordAccount();",
                 'case "tes3np-sign-in-rejected":', "SetDiscordAccountStatus(DiscordAccountStatus.SignedOut);")
    and 'status = 0 ? "Loading Profile..." : "Log In"' in embedded_chat
    and 'status != 2 && (nameSize || imageSize)' in embedded_chat,
)
expect(
    "Server Updates uses the launcher Discord session and clears on sign-out",
    "discordAccountStatus == DiscordAccountStatus.SignedIn" in server_updates
    and "EnsureCoreWebView2Async(environment)" in server_updates
    and "510245417657827363" in server_updates
    and "source != serverUpdatesWindow" in server_updates
    and "GetParent(target) != owner" in source
    and "CloseServerUpdatesPanel();" in server_updates
    and "host.PaintGoldScrollbar(e.Graphics, height, PanelScale, top, thumb);" in source
    and "host.PaintGameChatFrame(e.Graphics," in updates_panel
    and "recent.TakeLast(8)" in server_updates
    and 'GameChatWeb.Page("server-updates.html")' in updates_panel
    and in_order(section_between(source, "async Task SignOutDiscord()", "\n}"),
                 "PublishDiscordAccount();", "ResetServerUpdates();", "ClearBrowsingDataAsync("),
)
expect(
    "Game Updates keeps its header visible and opens the feed for a newer post or a signed-in request",
    "toggle.Click += (_, _) => host.ToggleServerUpdatesBody();" in updates_panel
    and "ServerUpdatesBodyExpanded => ServerUpdatesAuthenticated &&" in server_updates
    and "(serverUpdatesManuallyOpened || serverUpdatesDisplay.Open)" in server_updates
    and "serverUpdatesDisplay = ReadServerUpdatesDisplay();" in server_updates
    and in_order(section_between(server_updates, "void ToggleServerUpdatesBody()", "async Task RefreshServerUpdates()"),
                 "if (!ServerUpdatesAuthenticated)", "RequestDiscordSignIn(fromHeader: false);", "return;",
                 "serverUpdatesManuallyOpened = !hide;",
                 "SaveServerUpdatesDisplay(false, Math.Max(serverUpdatesDisplay.LastReadyId, latestServerUpdateId));",
                 "PositionServerUpdatesPanel();")
    and "WriteChatArchiveAtomically(ServerUpdatesDismissalPath, open ? \"open:\" + id : id);" in server_updates
    and in_order(section_between(server_updates, "async Task RefreshServerUpdates()", "static void ConfigureServerUpdatesBrowser("),
                 "latestServerUpdateId = newestId;", "if (newestId > serverUpdatesDisplay.LastReadyId)",
                 "SaveServerUpdatesDisplay(true, newestId);", "UpdateServerUpdatesDocument(text, revealNewest);",
                 "if (revealNewest) PositionServerUpdatesPanel();")
    and in_order(section_between(server_updates, "void ResetServerUpdates()", "\n}"),
                 "serverUpdatesManuallyOpened = false;", "PositionServerUpdatesPanel();", "serverUpdatesPanel?.ResetDocument();")
    and in_order(chat_window, "PositionServerUpdatesPanel();", "await CheckDiscordAuthentication();")
    and "PostMessage(owner, 0x833B, IntPtr.Zero, Handle)" in updates_panel
    and "OnMessage(0x833B, ReceiveLauncherServerUpdatesHostMessage)" in embedded_chat
    and in_order(section_between(updates_panel, "internal void SetLauncherBounds(", "protected override void OnResize("),
                 "viewport.Hide();", "scrollbar.Hide();", "FrameHeaderBottom(HeaderScale) + FrameFooterHeight",
                 "Bounds = bounds;", "viewport.Show();", "scrollbar.Show();"),
)
expect(
    "Launcher first paint completes before optional Chat Host startup",
    in_order(section_between(bootstrap, "StartLauncher()\n{", "RequireLauncherAssets()\n{"),
                 "BuildLauncherWindow()", "RegisterLauncherEventHandlers()", "ShowLauncherWindow()",
                 'LogLauncherEvent("Launcher startup completed.', "SetTimer(StartEmbeddedInGameChat, -1)")
    and 'PrepareInitialLauncherFaces()\n        PresentPreparedWindow(LauncherGui)' in launcher_layout
    and "ShowLauncherWithGameUpdates" not in bootstrap + embedded_chat
    and "LauncherUpdatesFirstPaintReady" not in embedded_chat
    and "SetPageCompositorCloak(LauncherGui, true)" not in embedded_chat
    and "PostMessage(owner, 0x833B, new IntPtr(1), Handle)" not in updates_panel
    and in_order(chat_window, "Shown += (_, _) => PositionServerUpdatesPanel();", "Shown += StartDiscordAsync;")
    and in_order(section_between(updates_panel, "var panel = serverUpdatesPanel = new LatestUpdatesPanel(this);", "catch (Exception ex)"),
                 "panel.SetDocument(", "PositionServerUpdatesPanel();")
    and in_order(section_between(updates_panel, "void PositionServerUpdatesPanel()", "void UpdateServerUpdatesDocument("),
                 "panel.SetLauncherBounds(bounds, ServerUpdatesShellExpanded);", "panel.Show();", "panel.Update();")
    and "(discordAccountStatus == DiscordAccountStatus.Checking && serverUpdatesDisplay.Open)" in server_updates,
)
expect(
    "Game Updates tracks its launcher anchor as an owned top-level window",
    'LauncherGui.OnEvent("Size", LauncherServerUpdatesResized)' in bootstrap
    and "SetTimer(RepaintLauncherServerUpdates, -50)" in embedded_chat
    and "GetWindowRect(serverUpdatesAnchor, out var rect)" in updates_panel
    and in_order(section_between(updates_panel, "protected override void CreateHandle()", "protected override void WndProc("),
                 "base.CreateHandle();", "SetNativeWindowOwner(Handle, host.owner);")
    and in_order(section_between(updates_panel, "void PositionServerUpdatesPanel()", "void UpdateServerUpdatesDocument("),
                 "_ = panel.Handle;", "panel.Show();", "KeepServerUpdatesInLauncherStack();")
    and "if (IsIconic(owner)) return;" in updates_panel
    and "GetForegroundWindow()" not in updates_panel
    and "SetParent(" not in updates_panel
    and "landing = measureLatest(posts.at(-1));" in (chat_web / "server-updates.html").read_text(encoding="utf-8")
    and "dateBand" not in updates_panel,
)
updates_stack = section_between(updates_panel, "void KeepServerUpdatesInLauncherStack()", "void UpdateServerUpdatesDocument(")
expect(
    "Game Updates lowers itself below windows between it and the launcher without activation",
    "SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND" in source
    and "UnhookWinEvent(launcherForegroundHook);" in chat_window
    and "SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE | SWP_NOOWNERZORDER" in updates_stack
    and in_order(updates_stack, "GetWindow(window, GW_OWNER)", "SetNativeWindowOwner(window, owner);",
                 "GetWindow(owner, GW_HWNDPREV)", "GetWindow(window, GW_HWNDNEXT)",
                 "if (below != insertAfter) continue;", "SetWindowPos(window, insertAfter,")
    and "SetForegroundWindow(" not in updates_panel,
)
expect(
    "Game Updates sends only post-scoped reaction actions to the signed-in Discord source",
    'if (!bodyExpanded || !feedVisible || type is not ("toggle" or "picker")) return;' in updates_panel
    and 'args.Source != ServerUpdatesPageUri' in updates_panel
    and 'post.Reactions?.Any(reaction => reaction.Key == request.Key)' in source
    and 'await host.ShowServerUpdatePicker(this, request.Id)' in updates_panel
    and '!IsServerUpdatesRoute(e.Uri) && !IsServerUpdatesMessageRoute(e.Uri)' in server_updates,
)
expect(
    "Game Updates opens Discord's own picker in a separate process with the same sign-in profile",
    'GameChatWindow.TryRunDiscordReactionPicker(args)' in source
    and 'Process.Start(start)' in source
    and 'RedirectStandardInput = true' in source
    and 'picker.StandardInput.Close();' in source
    and 'await picker.WaitForExitAsync();' in source
    and 'StopServerUpdatePicker();' in server_updates
    and 'parameters.ExStyle |= WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW;' in updates_panel
    and 'Application.Run(picker);' in source
    and 'CoreWebView2Environment.CreateAsync(null, DiscordUserDataFolder, options)' in source
    and 'discordUsesCacheOptions ? "cache" : "default"' in source,
)
expect(
    "Reaction picker replacement waits asynchronously for the previous process and honors cancellation",
    "Task serverUpdatePickerExit = Task.CompletedTask;" in source
    and "if (startingServerUpdatePicker) return null;" in source
    and in_order(section_between(source, "async Task<string?> ShowServerUpdatePicker(", "async Task ObserveServerUpdatePickerExit("),
                 "startingServerUpdatePicker = true;", "StopServerUpdatePicker();",
                 "int generation = serverUpdatePickerGeneration;",
                 "await serverUpdatePickerExit.WaitAsync(TimeSpan.FromSeconds(5));",
                 "if (generation != serverUpdatePickerGeneration || !CanOpen()) return null;",
                 "Process.Start(start)", "serverUpdatePickerExit = ObserveServerUpdatePickerExit(picker);",
                 "finally { startingServerUpdatePicker = false; }")
    and in_order(section_between(source, "void StopServerUpdatePicker()", "internal static bool TryRunDiscordReactionPicker("),
                 "serverUpdatePickerGeneration++;", "serverUpdatePickerProcess = null;", "picker.StandardInput.Close();")
    and "catch (TimeoutException)" in source,
)
expect(
    "Discord renders and manages the reaction picker for the selected update",
    'core.Navigate(target);' in source
    and 'RunServerUpdateAction(core, new("picker-target", postId))' in source
    and 'RunServerUpdateAction(core, new("picker", postId))' in source
    and not (chat_root / 'web/discord-emoji-shortcodes.json').exists()
    and not (chat_root / 'web/emojibase-license.txt').exists()
    and 'BundledEmojiCatalog' not in source,
)
updates_extract = (chat_web / "extract-server-updates.js").read_text(encoding="utf-8-sig")
expect(
    "Discord reaction discovery supports the selected post's inline and hover-toolbar Add Reaction controls",
    'function clickAddReaction(row)' in updates_extract
    and 'row.querySelectorAll(selector)' in updates_extract
    and 'row.contains(control)' in updates_extract
    and 'candidate.disabled || control.disabled' in updates_extract
    and "control.getAttribute('aria-disabled') === 'true'" in updates_extract
    and '[class^="reactionBtn_"]' in updates_extract
    and '[aria-label^="Add Reaction " i]' in updates_extract
    and '[data-list-item-id$="add-reaction"]' in updates_extract
    and 'messageId(item) === request.Id' in updates_extract
    and 'function pickerHoverPoint(row)' in updates_extract
    and 'row.scrollIntoView({ block: \'start\', behavior: \'instant\' })' in updates_extract
    and 'parent.scrollTop = Math.max(0, parent.scrollTop - 48)' in updates_extract
    and 'const nearTop = Math.min(24, (bottom - top) / 2)' in updates_extract
    and 'function positionPickerRow(row)' in updates_extract
    and "request.Kind === 'picker-position'" in updates_extract
    and 'else if (!hoverDispatched)' in source
    and 'await MovePointerOverUpdate(core);' in source
    and 'const hit = document.elementFromPoint(x, y);' in updates_extract
    and 'hit && row.contains(hit)' in updates_extract
    and 'control.contains(hit)' in updates_extract
    and "!control.matches('button, [role=\"button\"]')" in updates_extract
    and "request.Kind === 'picker-hover'" in updates_extract
    and 'RunServerUpdateAction(core, new("picker-hover", postId))' in source
    and 'CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent"' in source
    and 'type = "mouseMoved"' in source
    and 'point is not { IsValid: true }' in source
    and 'await MovePointerOverUpdate(core);' in source
    and "return clickAddReaction(row) ? 'clicked' : 'unavailable';" in updates_extract,
)
expect(
    "Discord reaction hover produces distinct native moves on the exact selected row",
    "function pickerHoverNext(row, point)" in updates_extract
    and "pickerHoverNext(row, request.HoverPoint)" in updates_extract
    and "point.ViewWidth !== window.innerWidth" in updates_extract
    and ".map(([dx, dy]) => [point.X + dx, point.Y + dy])" in updates_extract
    and "Math.abs(x - point.X) + Math.abs(y - point.Y) < 8" in updates_extract
    and "PickerHoverPoint? HoverPoint = null" in source
    and 'secondHoverStatus = "dispatched";' in source
    and "nativeHoverMoves, secondHoverStatus, probe" in source
    and "if (point) beginPickerHoverTrace(row, point);" in updates_extract
    and "request.Kind === 'picker-hover-next'" in updates_extract
    and in_order(section_between(source, "async Task MovePointerOverUpdate(", "async Task CapturePickerProbe("),
                 'RunServerUpdateAction(core, new("picker-hover", postId))',
                 'x = point.X, y = point.Y', "hoverDispatched = true;",
                 "async Task MovePointerWithinUpdate(",
                 'RunServerUpdateAction(core, new("picker-hover-next", postId, HoverPoint: point))',
                 "Math.Abs(next.X - point.X) + Math.Abs(next.Y - point.Y) < 8",
                 'x = next.X, y = next.Y', "lastHoverPoint = next;")
    and in_order(section_between(source, "for (int attempt = 0; attempt < 9; attempt++)", "bool measured = false;"),
                 'RunServerUpdateAction(core, new("picker", postId))',
                 "if (!positioned)", 'RunServerUpdateAction(core, new("picker-position", postId))',
                 "else if (!hoverDispatched)", "await MovePointerOverUpdate(core);",
                 "else if (nativeHoverMoves < 3)", "await MovePointerWithinUpdate(core);", "await Task.Delay(250);"),
)
expect(
    "First-reaction failure diagnostics are bounded, read-only and scoped to the selected post",
    "function pickerProbe(row)" in updates_extract
    and "request.Kind === 'picker-probe'" in updates_extract
    and "matches.length, outsideRow, disabled, notButton, hidden, offscreen, occluded, usable" in updates_extract
    and ".slice(0, 64)" in updates_extract
    and "pickerProbes.Count >= 5" in source
    and "event.isTrusted || !row.contains(event.target)" in updates_extract
    and "otherMessageMatches, unscopedMatches" in updates_extract
    and "window.setTimeout(stop, 3000)" in updates_extract
    and 'Path.Combine(Path.GetTempPath(), "tes3np-reaction-picker-success.json")' in source
    and "if (!presented && !IsDisposed) Bounds = originalBounds;" in source
    and 'RunServerUpdateAction(core, new("picker-probe", postId))' in source
    and "JsonSerializer.Deserialize<int[]>(result)" in source
    and "values?.Length == ProbeFields.Length" in source
    and 'Path.Combine(Path.GetTempPath(), "tes3np-reaction-picker-diagnostic.json")' in source
    and in_order(section_between(source, "async Task<PickerOpenResult> OpenAndPresent(", "bool PresentPicker("),
                 "await CapturePickerProbe(core, attempt);",
                 "SavePickerProbe(false);", "return PickerOpenResult.TriggerMissing;"),
)
expect(
    "Discord reaction discovery uses the full native viewport under the loading cover before cropping the picker",
    in_order(section_between(source, "async Task<PickerOpenResult> OpenAndPresent(", "bool PresentPicker("),
             'window.tes3npPrepareReactionPicker?.() ?? false',
             "SetWindowRgn(browser.Handle, IntPtr.Zero, true)", "browser.Location = Point.Empty;",
             "lastCrop = Rectangle.Empty;", "PlacePicker(browserSize, false);",
             "viewport.ClientSize.Width < browserSize.Width", "status.Hide();", "browser.Focus();",
             'RunServerUpdateAction(core, new("picker", postId))', "await MovePointerOverUpdate(core);",
             "if (PresentPicker(view))", "SavePickerProbe(true);",
             "if (!presented && !IsDisposed) Bounds = originalBounds;")
    and "ProbeUnclippedHover" not in source,
)
expect(
    "Game Updates header reverses its expand/collapse indicator without changing jump-latest",
    'PaintUpdatesChevron(toggle, e, !bodyExpanded)' in updates_panel
    and 'PaintUpdatesChevron(fallbackJumpLatest, e, false)' in updates_panel,
)
expect(
    "The Discord reaction window reveals only the measured native picker and restores it after focus changes",
    'GameChatWeb.Page("discord-reaction-picker.js")' in source
    and 'core.AddScriptToExecuteOnDocumentCreatedAsync(PickerPresentationScript.Value)' in source
    and in_order(section_between(source, 'bool PresentPicker(PickerViewport view)', 'async void WatchPicker('),
                 'ReactionPickerCrop(view, browserSize)', 'SetWindowRgn(browser.Handle, region, true)',
                 'browser.Location = new Point(-crop.Left, -crop.Top);', 'status.Hide();')
    and 'Deactivate += (_, _) => { if (shownPicker || openingPicker) lostFocus = true; };' in source
    and 'window.tes3npPrepareReactionPicker?.() ?? false' in source
    and 'PickerOpenResult.NeedsFocus' in source,
)
expect(
    "Game Updates keeps native posts visible until the embedded reaction view renders",
    'core.Navigate(ServerUpdatesPageUri);' in updates_panel
    and 'e.Cancel = e.Uri != ServerUpdatesPageUri' in updates_panel
    and 'environment.CreateWebResourceResponse(new MemoryStream(html, false)' in updates_panel
    and 'type == "rendered" && feedLoad?.TrySetResult(true) == true' in updates_panel
    and 'fallbackFeed.Rtf = FormatUpdatesFallback(host.displayedServerUpdates, status);' in source,
)
expect(
    "Game Updates preserves posts during reconnects and reads back reaction removals",
    'if (displayedServerUpdates.Length == 0)\n            UpdateServerUpdatesDocument' in server_updates
    and 'if (activeServerUpdatesRead is { } activeRead) await activeRead.Task;' in source
    and 'await ReadBackServerUpdateReaction(source, core, request);' in source
    and 'post with { Reactions = reactions }' in source,
)
expect(
    "Play Together copy has a deliberate sentence break and uses native measured card bounds",
    'AddPlayTogetherInfoCard()' in front_layout
    and 'AddInfoCard(598, 75, 280, 265, "Together",' in front_layout
    and 'and" Chr(0xA0) "events.`r`nThe road to godhood is never a" Chr(0xA0) "lonely" Chr(0xA0) "one!"' in front_layout
    and 'phrases := together ? ["and" nbsp "events.", "a" nbsp "lonely" nbsp "one!"] : []' in launcher_smoke_tests
    and 'for phrase in phrases' in launcher_smoke_tests
    and 'normalized != expected' in launcher_smoke_tests
    and 'Play Together protected phrase exceeds card width' in launcher_smoke_tests
    and 'rect := GetInfoCardBodyRect(face, width, height)' in native_renderer
    and 'fittedFont := FitWrappedLabelFont(dc, font, label, rect)' in native_renderer
    and 'CheckPlayTogetherInfoCardFit()' in launcher_smoke_tests
    and 'card := together ? AddPlayTogetherInfoCard() : AddQuestInfoCard()' in launcher_smoke_tests
    and 'CheckLauncherInfoCardFit(true)' in launcher_smoke_tests
    and 'CheckLauncherInfoCardFit(false)' in launcher_smoke_tests
    and 'fitted := FitWrappedLabelFont(dc, font, card.Text, rect)' in launcher_smoke_tests,
)
quest_body = re.search(r'AddInfoCard\(\d+, (\d+), \d+, \d+, "Quest", "[^"]*", (\d+)\)', front_layout)
updates_bounds = re.search(r'LauncherUpdatesSlot := LauncherGui.Add\("Text",\s*"x\d+ y(\d+)', embedded_chat)
expect(
    "Launcher info cards keep their original paint style and the Quest copy clears Game Updates",
    'control := LauncherGui.Add("Custom", "ClassStatic x" x' in front_layout
    and "BodyBottom: bodyBottom" in front_layout
    and "Round(face.BodyBottom * scale)" in native_renderer
    and quest_body is not None and updates_bounds is not None
    and all((int(quest_body[1]) * percent + 50) // 100 + (int(quest_body[2]) * percent + 50) // 100 + 1
            < (int(updates_bounds[1]) * percent + 50) // 100 for percent in range(30, 101)),
)

show_sign_in = section_between(source, "void ShowDiscordSignIn()", "void RestoreGameChatAfterSignIn()")
sign_in_layout = section_between(source, "static Size GetDiscordSignInSize(", "void DismissDiscordSignIn()")
chat_layout = section_between(source, "void PositionChatWindows()", "void DockToLauncher()")
dock_bounds = section_between(source, "static Rectangle DockBounds(", "void PositionChatWindows()")
expect(
    "Discord login uses an owned dedicated window and keeps Game Chat at its normal proportions",
    "DiscordSignInCard? discordSignInWindow;" in source
    and "void RevealDiscordSignInWindow()" in source
    and in_order(show_sign_in, "web.Parent = popup.BrowserPanel;", "PositionChatWindows();",
                 "SetNativeWindowOwner(popup.Handle, owner);", "popup.Show();")
    and "chatViewport.Controls.Add(web);" in source
    and "FitPopupScale(launcherScale, chatWidth, dockHeight, work)" in chat_layout
    and "discordLoginVisible ? Math.Max(chatHeight, 780)" not in source
    and "web.Parent = this;" not in source,
)

composer = (chat_root / "GameChatWindow.ChatComposer.cs").read_text(encoding="utf-8-sig")
composer_page = (chat_web / "discord-chat-composer.js").read_text(encoding="utf-8-sig")
composer_empty_check = (chat_web / "check-composer-empty.js").read_text(encoding="utf-8-sig")
expect(
    "Silent and fault-driven live-source recovery defer while the composer has any draft or an unknown state",
    'GameChatWeb.Page("check-composer-empty.js")' in composer
    and "bool ChatComposerBusy => ChatComposerHasFocus || composerSendInProgress;" in composer
    and "if (ChatComposerBusy) return false;" in composer
    and "ExecuteScriptAsync(ChatComposerEmptyScript.Value)" in composer
    and 'result == "true" && browser == chatComposerBrowser' in composer
    and "await ChatComposerIsEmptyForRefresh()" in discord_recovery
    and in_order(chat_history, "async Task RefreshHiddenLiveSourceAfterDraftCheck(",
                 "await ChatComposerIsEmptyForRefresh()", "nextLiveTailRecovery = now.AddMinutes(2);",
                 "nextLiveMaintenanceRefresh = now.AddMinutes(10);", "core.Reload();")
    and "composer != chatComposerBrowser || ChatComposerBusy" in chat_history
    and "navigationId != discordNavigationId" in chat_history
    and "nextLiveDraftCheck = now.AddSeconds(2);" in chat_history
    and "editor.cloneNode(true)" in composer_empty_check
    and "(copy.textContent ?? '').length !== 0" in composer_empty_check
    and "[data-slate-placeholder" in composer_empty_check
    and "[data-slate-zero-width]" in composer_empty_check
    and "[data-slate-void]" in composer_empty_check
    and "chrome.webview.postMessage" not in composer_empty_check,
)
expect(
    "Live Game Chat uses Discord's own signed-in, channel-scoped composer",
    'GameChatWeb.Page("discord-chat-composer.js")' in composer
    and 'discordAccountStatus != DiscordAccountStatus.SignedIn' in composer
    and 'browser.EnsureCoreWebView2Async(environment)' in composer
    and 'e.Cancel = !IsComposerRoute(e.Uri);' in composer
    and 'IsComposerRoute(e.Source)' in composer
    and 'core.Navigate(Channel);' in composer
    and 'SetWindowRgn(browser.Handle, region, true)' in composer
    and 'CloseChatComposer();' in show_sign_in
    and 'if (status != DiscordAccountStatus.SignedIn) CloseChatComposer();' in source
    and 'contenteditable="true"' in composer_page
    and 'channelTextArea_' in composer_page
    and not any(token in composer_page for token in ('fetch(', 'dispatchEvent(', '.click(', 'requestSubmit(')),
)
composer_height = re.search(
    r'const int ChatComposerHeight = (\d+), ChatComposerSpace = ChatComposerHeight \+ 5;',
    composer,
)
expect(
    "Chat composer shows at least three wrapped draft lines without shrinking message history",
    composer_height is not None and 84 <= int(composer_height[1]) <= 100
    and 'ClientSize.Height - ChatPixels(14) - height' in composer
    and 'ChatPixels(ChatComposerHeight)' in composer
    and 'int inset = ChatPixels(13);' in composer
    and 'ClientSize.Width - 2 * inset' in composer
    and 'padding: 0 0 0 7px !important;' in composer_page
    and 'if (flushRight && flushTop && flushBottom' in composer_page
    and 'outline-offset: -2px !important;' in composer_page
    and 'int composerSpace = nativeMode ? ChatPixels(ChatComposerSpace) : 0;' in source
    and 'ClientSize.Height - ChatPixels(78) - composerSpace' in source
    and 'int dockHeight = chatHeight + (nativeMode ? ChatComposerSpace : 0);' in source
    and 'max-height: calc(var(--tes3np-compose-height) - 6px) !important;' in composer_page
    and 'overflow: auto !important;' in composer_page
    and 'white-space: pre-wrap !important; overflow-wrap: anywhere !important;' in composer_page
    and 'word-break: break-word !important;' in composer_page
    and 'scrollbar-width: auto !important; scrollbar-color: auto !important;' in composer_page
    and '[${editorMarker}]::-webkit-scrollbar {' in composer_page
    and 'width: 15px !important; height: 0 !important;' in composer_page
    and '[${editorMarker}]::-webkit-scrollbar-track {' in composer_page
    and 'background: #17120b !important; border: 2px solid #967648 !important;' in composer_page
    and '[${editorMarker}]::-webkit-scrollbar-thumb {' in composer_page
    and 'linear-gradient(90deg,#58401e 0%,#c7a971 40%,#9b7840 85%,#4c351a 100%)' in composer_page
    and '[${editorMarker}]::-webkit-scrollbar-button:single-button {' in composer_page
    and '[${editorMarker}]::-webkit-scrollbar-button:single-button:vertical:decrement {' in composer_page
    and '[${editorMarker}]::-webkit-scrollbar-button:single-button:vertical:increment {' in composer_page
    and "boundEditor.focus({ preventScroll: true });" in composer_page
    and 'flex: 0 0 54px !important; width: 54px !important;' in composer_page
    and 'align-self: stretch !important; height: auto !important;' in composer_page
    and 'max-height: none !important; margin: 0 !important;' in composer_page
    and "content: ''; width: 24px; height: 21px;" in composer_page
    and 'height: 30px !important;' not in composer_page,
)
# Chat Host has a separate real WebView2 renderer, its parent, a native
# loading-text control and a textured custom scrollbar. All four must change
# state together on the first successful Discord feed.
loading = section_between(chat_renderer, "void ShowConnectingChat()", "\n    }")
feed_transition = section_between(
    chat_renderer,
    "bool enteringNativeMode = !nativeMode;",
    'Log("Native message view activated");',
)
expect(
    "Game Chat remains fully on its monitor when the launcher is near an edge",
    "leftSpace >= dockWidth" in dock_bounds
    and "rightSpace < dockWidth && leftSpace >= rightSpace" in dock_bounds
    and "Math.Clamp(x, work.Left, work.Right - size.Width)" in dock_bounds
    and "Math.Clamp(y, work.Top, work.Bottom - size.Height)" in dock_bounds
    and in_order(chat_layout, "Screen.FromHandle(owner).WorkingArea",
                 "FitPopupScale(launcherScale, chatWidth, dockHeight, work)",
                 "DockBounds(bounds, work, size, size.Width)",
                 "!MoveWindow(Handle, target.X, target.Y, target.Width, target.Height, true))",
                 "SetOwnedChatVisibility(owner, Handle, chatOpen && !discordLoginVisible);")
    and re.search(
        r"if \(chatOpen && !discordLoginVisible && Bounds != target &&\s*"
        r"!MoveWindow\(Handle, target\.X, target\.Y, target\.Width, target\.Height, true\)\)\s*"
        r"\{\s*SetOwnedChatVisibility\(owner, Handle, false\);\s*return;\s*\}",
        chat_layout,
    ) is not None
    and "MoveWindow(Handle, bounds.Left - chatWidth, y, chatWidth, windowHeight, true);" not in source,
)
expect(
    "Chat geometry fits the available space while visible browser text keeps its normal zoom",
    "OwnerLayoutScale(bounds.Right - bounds.Left, launcherBaseWidth, GetDpiForWindow(owner))" in chat_layout
    and "sideWidth / (double)chatWidth" in chat_layout
    and "SetBrowserScale(messageBrowser" not in source
    and 'Path.Combine(ChatDataRoot, "chat-window-bounds.txt")' in source
    and 'WriteChatArchiveAtomically(chatPlacementFile, value)' in source
    and 'if (manualChatBounds is Rectangle saved)' in chat_layout
    and 'ResetChatPlacement();' in source
    and 'AttachChatFrameInput();' in source
    and '--check-chat-placement' in windows_build
    and 'host.SaveServerUpdatesOffset(PointF.Empty);' in updates_panel
    and "BaseWidth = 520, BaseHeight = 750" in sign_in_card
    and "Math.Min(width, Math.Max(1, work.Width - 24))" in sign_in_layout
    and "Math.Min(height, Math.Max(1, work.Height - 24))" in sign_in_layout
    and in_order(show_sign_in, "web.Parent = popup.BrowserPanel;", "web.ZoomFactor = 1;", "PositionChatWindows();")
    and "[data-tes3np-login-shell]:has([data-tes3np-login])" in discord_sign_in
    and "position:fixed !important; inset:10px 0 6px !important;" in discord_sign_in
    and "@media (max-height:480px)" in discord_sign_in
    and "overflow-y:auto !important;" in discord_sign_in,
)
expect(
    "First login exposes native Connecting status, not a stale scrollbar",
    'nativeMessages.Text = "Connecting to live chat...";' in loading
    and 'frameSurface.Visible = true;' in loading
    and 'messageClip.Visible = true;' in loading
    and 'nativeMessages.Visible = true;' in loading
    and 'nativeMessages.BringToFront();' in loading
    and 'messageBrowser.Visible = true;' in loading
    and 'goldScrollbar.Visible = false;' in loading
    and 'ShowConnectingChat();' in source
    and 'else ShowConnectingChat();' in source
    and 'chatViewport.Visible = web.Parent == chatViewport && !nativeMode && !connectingChat;' in source,
)
expect(
    "First authenticated feed keeps its loading state until the current renderer confirms visible message rows",
    'messageClip.Visible = true;' in feed_transition
    and 'messageBrowser.Visible = true;' in feed_transition
    and in_order(
        feed_transition,
        'nativeMessages.BringToFront();',
        'messageClip.PerformLayout();',
        'await messageBrowser.CoreWebView2.ExecuteScriptAsync(script)',
        'pageNavigationId != messagePageNavigationId || feedNavigationId != discordNavigationId',
        'if (chatOpen && !requireViewport)',
        'if (rendered != "true")',
        'nativeMode = true;',
        'nativeMessages.Visible = false;',
        'frameSurface.Invalidate(true);',
        'frameSurface.Update();',
        'goldScrollbar.Update();',
    )
    and '.WaitAsync(TimeSpan.FromSeconds(4))' in feed_transition
    and "(!feed.clientWidth || !feed.clientHeight)" in message_page
    and "return feed.querySelectorAll('.msg').length===messages.length;" in message_page,
)
renderer_recovery = section_between(source, "void NavigateMessagePage()", "void ScrollHtml(")
expect(
    "Game Chat retains Discord author colors and keeps the Yagrum relay styling",
    '.user{color:inherit;' in message_page
    and '.user.yagrum{color:#dbb243}' in message_page
    and "user.toLowerCase() === 'yagrum'" in feed_extractor
    and "?.querySelector('[class*=\"botTag_\"]')" in feed_extractor
    and 'isYagrum = entry.Value.IsYagrum' in source
    and 'authorColor = entry.Value.AuthorColor' in source
    and 'existing.AuthorColor != message.AuthorColor' in source
    and "name.className=m.isYagrum?'user yagrum':'user'" in message_page
    and "if(!m.isYagrum && m.authorColor && CSS.supports('color',m.authorColor))" in message_page
    and in_order(feed_extractor, "const theme = document.getElementById('tes3np-chat-style')?.sheet;",
                 "if (restoreTheme) theme.disabled = true;", "const style = getComputedStyle(author);",
                 "if (restoreTheme) theme.disabled = false;", "contentNode?.innerText?.trim()"),
)
expect(
    "Stalled native rendering retries the local document without restarting Discord or redocking the chat",
    "nextMessagePageReload = DateTime.UtcNow.AddSeconds(8);" in renderer_recovery
    and "DateTime.UtcNow < nextMessagePageReload" in renderer_recovery
    and "NavigateToString(MessagePage.Value);" in renderer_recovery
    and 'GameChatWeb.Page("message-feed.html")' in chat_renderer
    and 'GetManifestResourceStream(resourceName)' in source
    and 'tes3np.GameChat.Web.%(Filename)%(Extension)' in chat_project
    and '<AssemblyName>tes3np.ChatHost</AssemblyName>' in chat_project
    and 'RecoverMessagePage("page unavailable");' in source
    and 'RecoverMessagePage("page did not confirm message rows");' in source
    and "if (!docked) DockToLauncher();" in section_between(
        source, "void RestoreGameChatAfterSignIn()", "async Task UpdateViewMode()"),
)
expect(
    "Real textured scrollbar is the only scrollbar, with no stale frame-painted duplicate",
    'goldScrollbar.Paint += PaintChatScrollbar;' in source
    and 'g.DrawString("▲"' not in source
    and 'g.DrawString("▼"' not in source
    and 'int sx = w - 35;' not in source,
)

expect(
    "Happy Hour banner must track launcher movement without a timer delay",
    "void PositionHappyHourBanner()" in source
    and "SetWindowPos(banner.Handle, IntPtr.Zero, x, y, width, height," in source
    and "PositionHappyHourBanner();\n            if (repositionQueued) return;" in source
    and "SetWinEventHook(0x800B, 0x800B" in source,
)
mismatch = (ROOT / "src" / "game" / "expansion-mismatch.ahk").read_text(encoding="utf-8-sig")
expansion_toggle = (ROOT / "scripts" / "toggle-expansion-pack.ps1").read_text(encoding="utf-8-sig")
# The mismatch explanation must appear even when Discord is signed out.
# Only the optional Discord ZIP browser is gated by live authentication.
# Retain sender-PID checking, pending-request cleanup, and retry support.
mismatch_dialog = section_between(
    mismatch,
    'ShowTES3MPExpansionMismatchDialog(mode := "Mismatch", authConfirmed := false)',
    '\nCloseTES3MPExpansionMismatchDialog(',
)
expect(
    "Expansion Pack mismatch dialog opens without waiting for Discord",
    'dialog.Show(mode = "Preflight" ? "NA" : "")' in mismatch_dialog
    and 'RequestDiscordExpansionPrompt(installing ? 1 : 2)' in mismatch_dialog
    and in_order(
        mismatch_dialog,
        'TES3MPExpansionCallNativeUi("GetOwnedMenuFitScale", LauncherGui,',
        'TES3MPExpansionCallNativeUi("ScaleOwnedMenuContent", dialog, scale)',
        'dialog.Show("Hide w" Round(660 * scale) " h" Round(627 * scale))',
        'TES3MPExpansionCallNativeUi("PositionOwnedMenuAtParent", dialog, LauncherGui)',
        'dialog.Show(mode = "Preflight" ? "NA" : "")',
        'RequestDiscordExpansionPrompt(installing ? 1 : 2)',
    )
    and 'ExpansionMismatchDialog.Show()' in mismatch_dialog
    and 'try WinActivate("ahk_id " dialog.Hwnd)' in mismatch_dialog
    and 'nativeStatus := dialog.Add("Text", "x25 y508 w610 h44 cD8C38C BackgroundTrans +Wrap",' in mismatch_dialog
    and 'AddStyledButton(dialog, 300, 580, 180, 38,' in mismatch_dialog
    and '"Browse for Pack"' in mismatch_dialog
    and 'Open Expansion Pack Downloads' in bootstrap,
)
expect(
    "Expansion dialog layout and cleanup resolve launcher UI helpers only at runtime",
    'TES3MPExpansionCallNativeUi("DestroyScaledMenu", dialog)' in mismatch
    and not any(f"{helper}(" in mismatch for helper in (
        "GetOwnedMenuFitScale", "ScaleOwnedMenuContent", "PositionOwnedMenuAtParent", "DestroyScaledMenu"
    )),
)
expect(
    "Discord-backed Expansion Pack ZIP remains authenticated and retryable",
    'RequestDiscordExpansionPrompt(mode := 2)' in mismatch
    and 'if authConfirmed\n    {\n        if !SendLauncherChatCommand(6, downloadSlot.Hwnd)' in mismatch_dialog
    and 'ShowTES3MPExpansionMismatchDialog(mode = 1 ? "Install" : "Mismatch", true)' in mismatch
    and 'WinGetPID("ahk_id " lParam) != EmbeddedChatPid' in mismatch
    and 'OnMessage(0x8336, DiscordExpansionPromptReady)' in embedded_chat
    and 'case 10: RequestAuthenticatedExpansionPrompt((int)m.LParam.ToInt64()); break;' in source
    and 'case 12: RetryAuthenticatedExpansionPrompt((int)m.LParam.ToInt64()); break;' in source
    and 'void RequestAuthenticatedExpansionPrompt(int mode)' in source
    and 'void RetryAuthenticatedExpansionPrompt(int mode)' in source
    and 'async Task ResolvePendingExpansionPromptAsync()' in source
    and 'if (live == "true"' in source
    and 'void CompletePendingExpansionPrompt()' in source
    and 'PostMessage(owner, 0x8336, new IntPtr(mode), Handle);' in source
    and 'CompletePendingExpansionPrompt();' in source
    and 'if (!discordChannelReady || discordLoginVisible || closingChat)' in source
    and 'ShowDiscordSignIn();' in source
    and 'SendLauncherChatCommand(11)' in mismatch
    and 'case 11: CancelPendingExpansionPrompt(false); break;' in source,
)
expect(
    "Enabling a locally installed pack never deploys legacy bundled assets",
    'RequestDiscordExpansionPrompt(1)' in patcher
    and 'ExpansionPackInstalled(morrowind, config)' in patcher
    and 'if enable && !ExpansionPackInstalled(morrowind, cfg)' in patcher
    and 'FileGetSize(esp) > 0' in patcher
    and '$candidateFolders += $configured' in expansion_toggle
    and ' -PayloadFolder ' not in patcher
    and '$PayloadFolder' not in expansion_toggle
    and "Join-Path $folder 'NP Expansion Pack.esp'" in expansion_toggle
    and 'Get-Item -LiteralPath $esp' in expansion_toggle
    and 'manifest.json' not in expansion_toggle
    and '.rglob(' not in resource_generator
    and '"assets", "patches"' not in resource_generator,
)

expect(
    "Original Expansion Pack enable/disable switch is restored",
    'LauncherExpansionToggle := AddStyledButton(LauncherGui, 0, 0, 190, 27, "Expansion Pack: Disabled", ToggleExpansionPack)' in bootstrap
    and 'RefreshExpansionPackToggle()' in bootstrap
    and '"Expansion Downloads", ToggleLauncherExpansionDownloads' not in bootstrap,
)
expansion_toggle_action = section_between(patcher, "ApplyExpansionPackToggle(checked := false, disableUnverified := false)", "\nShowExpansionInstallPrompt(")
unverified_disable = section_between(
    expansion_toggle_action, "if !enable && !ExpansionPackInstalled(morrowind, cfg)\n    {",
    "\n    if enable && !checked",
)
expect(
    "Normal Expansion Pack toggles skip confirmation and show one success message after verifying the change",
    expansion_toggle_action.count("YesNo") == unverified_disable.count("YesNo") == 1
    and "Disable this load-order entry?" in unverified_disable
    and in_order(
        expansion_toggle_action,
        "exitCode := RunWait(command,",
        "verifiedState := ReadVerifiedExpansionToggleState(cfg)",
        "if !IsObject(verifiedState) || verifiedState.Enabled != enable",
        "if exitCode",
        'MsgBox("Expansion Pack " (enable ? "enabled" : "disabled") " successfully."',
    )
    and 'if TES3MPExpansionBeginNativeProgress()\n        TES3MPExpansionUpdateNativeProgress("Checking for an Expansion Pack update...", 0)' in mismatch,
)
post_import = section_between(patcher, "CheckPatchWorker()", "\nGuardPatchExit(")
expect(
    "Verified committed import metadata failure must warn rather than offer an automatic retry",
    in_order(post_import, 'if state = "success"', 'metadataWarning := true',
             'if metadataWarning', 'else if state = "error" && autoImport'),
)
expect(
    "Mismatch dialog requests a child download view and disposes it on exit",
    'SendLauncherChatCommand(6, downloadSlot.Hwnd)' in mismatch
    and 'SendLauncherChatCommand(7, slotHwnd)' in mismatch
    and 'UploadExpansionFromFile()' in mismatch
    and 'Gui("+Owner" LauncherGui.Hwnd' in mismatch
    and 'SendLauncherChatCommand(command, targetHwnd := 0)' in embedded_chat,
)
expect(
    "An enabled pack can update on login rejection using the authenticated ZIP transfer",
    '&& TES3MPExpansionCallNativeUi("ExpansionPackIsEnabled")' in mismatch
    and 'mode := "Update"' in mismatch
    and 'ShowTES3MPExpansionMismatchDialog(mode)' in mismatch
    and 'installing := mode = "Install" || mode = "Browse"' in mismatch_dialog
    and 'if !ExpansionAutoDownloadAttempted && (ExpansionMismatchMode = "Update"' in mismatch
    and 'attachment == ExpansionLastAutomaticUpdateAttachment' in mismatch
    and 'ExpansionLastAutomaticUpdateAttachment := attachment' in mismatch
    and 'ExpansionMismatchMode != "Install" && ExpansionMismatchMode != "Update" && ExpansionMismatchMode != "Preflight"' in mismatch,
)
expansion_update_offer = section_between(
    mismatch,
    'TES3MPExpansionStartDiscoveredZip(slot, status)\n{',
    '\nTES3MPExpansionDecideUpdate(',
)
expansion_update_decision = section_between(
    mismatch,
    'TES3MPExpansionDecideUpdate(dialog, slot, attachment, action)\n{',
    '\nTES3MPExpansionAttachmentPath(',
)
expect(
    "An Expansion Pack update offers download, local upload, or dismissal",
    in_order(
        expansion_update_offer,
        'ExpansionAutoDownloadAttempted := true',
        'TES3MPExpansionCallNativeUi("ShowExpansionInstallPrompt"',
        'TES3MPExpansionDecideUpdate.Bind(dialog, slot, attachment)',
    )
    and in_order(
        expansion_update_decision,
        'if action != "Download"',
        'CloseTES3MPExpansionMismatchDialog(dialog, slot, action = "Upload")',
        'if attachment != TES3MPExpansionAttachmentPath(ExpansionMismatchZipUrl)',
        'TES3MPExpansionRevealRepair("The official ZIP changed. Try again to check the latest version.")',
        'ExpansionLastAutomaticUpdateAttachment := attachment',
        'TES3MPExpansionRequestAutoInstall(slot, ExpansionMismatchStatus)',
    )
    and in_order(
        patcher,
        'AddStyledButton(prompt, 30, 189 + extra, 165, 38, "Yes",',
        'AddStyledButton(prompt, 210, 189 + extra, 165, 38, "No",',
        'AddStyledButton(prompt, 390, 189 + extra, 260, 38, "Manual Install",',
    )
    and 'CloseExpansionInstallPrompt.Bind(prompt, "Upload")' in patcher
    and 'onDecision.Call(action)' in patcher
    and 'if !ExpansionAutoCloaked && !IsObject(ExpansionAutoProgressFrame)' in mismatch_dialog
    and 'TES3MPExpansionRevealRepair("Discord sign-in was closed.' in mismatch
    and 'TES3MPExpansionRevealRepair("Official ZIP discovery timed out.' in mismatch,
)

expect(
    "Known outdated Expansion Packs are offered before login or re-enable",
    in_order(session, "TES3MPCheckExpansionBeforeAction(config", "Client := session")
    and 'TES3MPCheckExpansionBeforeAction(cfg, (*) => ApplyExpansionPackToggle(true))' in patcher
    and in_order(expansion_update_offer, 'if packMatches', 'TES3MPExpansionContinuePreflight(dialog, recoveredExisting)')
    and 'TES3MPExpansionPackMatches(installedChecksum, checksum)' in expansion_update_offer
    and 'TES3MPExpansionPreflightUnavailable.Bind(dialog,' in mismatch
    and 'SetTimer(TES3MPExpansionAuthenticatePreflight.Bind(ExpansionMismatchDialog), -10)' in mismatch
    and in_order(
        section_between(mismatch, 'TES3MPExpansionAuthenticatePreflight(dialog)\n{',
                        'TES3MPExpansionPreflightUnavailable(dialog, reason)\n{'),
        'SetTimer(ExpansionPackPreflight.Deadline, 0)',
        'TES3MPExpansionEndNativeProgress()',
        'RequestDiscordExpansionPrompt(2)',
    )
    and 'TES3MPExpansionStartPreflightDiscovery(ExpansionMismatchDialog, 6)' in mismatch
    and 'Sign into Discord through Game Chat to check the official download.' not in mismatch
    and 'SetTimer(TES3MPExpansionContinuePreflight.Bind' not in mismatch
    and 'history:recent.map(item=>item.url)' in expansion_browser
    and 'ExpansionZipChecksum.ReadDownloaded(partial)' in source
    and 'if !packCurrent && TES3MPAllowsExpansionAutoUpdate(' in mismatch
    and 'case 15: CheckExpansionDownloadSilently(m.LParam); break;' in source
    and 'ExpansionZipChecksum.ReadAsync(uri, token)' in source
    and '"Installed: " installedVersion' in patcher
    and '"Available: " updateVersion' in patcher,
)

expect(
    "Existing Expansion Pack recovery requires a fresh official checksum and preserves disable fallback",
    'ExpansionPackNeedsOfficialVerification", config' in mismatch
    and 'NeedsRecovery: needsRecovery' in mismatch
    and 'if ExpansionMismatchZipChecksum = ""' in mismatch
    and '"RestoreExistingExpansionPackVerification", ExpansionPackPreflight.Config' in mismatch
    and 'TES3MPExpansionContinuePreflight(dialog, recoveredExisting)' in mismatch
    and 'ShowExistingExpansionPackFoundPrompt' in mismatch
    and 'RestoreExistingExpansionPackVerification(config, officialChecksum, officialVersion' in patcher
    and 'InstalledExpansionPackChecksum(config) != checksum' in patcher
    and 'SHA256File(esp)' in patcher
    and 'RememberExpansionPackVersion(checksum, officialVersion, attachment)' in patcher
    and 'ShowUnverifiedExistingExpansionPackPrompt(cfg)' in patcher
    and '"Verify Existing"' in patcher and '"Disable Entry"' in patcher
    and 'SetTimer(() => ApplyExpansionPackToggle(false, true), -1)' in patcher
    and 'CreateGoldNativePrompt(LauncherGui, "Existing Expansion Pack Verified", 680, 328)' in patcher
    and 'RestoreExistingExpansionPackVerification(config, crc, "v0.2c")' in launcher_smoke_tests,
)

found_pack_dialog = section_between(
    patcher,
    "ShowExistingExpansionPackFoundPrompt(onContinue, alreadyEnabled := false, reviewOnly := false)\n{",
    "\nCloseExistingExpansionPackFoundPrompt(prompt, proceed := false, *)\n{",
)
expect(
    "Verified existing Expansion Pack dialog has neutral copy, safe controls and bottom padding",
    'CreateGoldNativePrompt(LauncherGui, "Existing Expansion Pack Verified", 680, 328)' in found_pack_dialog
    and '"The installed Expansion Pack matches the latest official version. No download or reinstallation is necessary."' in found_pack_dialog
    and '"Your Expansion Pack is already enabled."' in found_pack_dialog
    and '"Would you like to enable it now?"' in found_pack_dialog
    and 'if alreadyEnabled\n    {' in found_pack_dialog
    and 'AddStyledButton(prompt, 240, 256 + extra, 200, 40, "OK",' in found_pack_dialog
    and 'AddStyledButton(prompt, 88, 256 + extra, 303, 40, "Enable Expansion Pack",' in found_pack_dialog
    and 'AddStyledButton(prompt, 409, 256 + extra, 183, 40, "Not Now",' in found_pack_dialog
    and found_pack_dialog.count('"Not Now"') == 1
    and 'GrowGoldNativePrompt(prompt, extra)' in found_pack_dialog
    and 256 + 40 + 24 <= 328,
)

expect(
    "User-approved first enable offers an automatic official ZIP and local repair fallback",
    'ShowExpansionInstallPrompt()' in patcher
    and 'CreateGoldNativePrompt(LauncherGui, "Install Expansion Pack", 680, 256)' in patcher
    and '"Download and Install"' in patcher
    and '"Browse for Pack"' in patcher
    and in_order(expansion_toggle_action, "ShowExpansionInstallPrompt()", "PrepareExpansionOpenMWConfiguration(cfg, morrowind)")
    and in_order(
        expansion_upload,
        "PrepareExpansionOpenMWConfiguration(config, morrowind)",
        "StartExpansionImportWorker(package, morrowind, config, package, officialPack)",
    )
    and 'CloseExpansionInstallPrompt.Bind(prompt, "Download")' in patcher
    and 'CloseExpansionInstallPrompt.Bind(prompt, "Cancel")' in patcher
    and 'RequestDiscordExpansionPrompt(1)' in patcher
    and 'UploadExpansionFromFile()' in patcher
    and 'TES3MPExpansionRequestAutoInstall(slotHwnd, statusControl)' in mismatch
    and 'ExpansionAutoDownloadAttempted := true' in mismatch
    and 'SetTimer((*) => TES3MPExpansionStartDiscoveredZip(slot, status), -100)' in mismatch
    and 'ExpansionAutoDownloadAttempted := true\n    TES3MPExpansionRequestAutoInstall(slot, status)' in mismatch
    and 'IsObject(ExpansionAutoProgressFrame) && !ExpansionAutoDownloadAttempted' in mismatch
    and 'SendLauncherChatCommand((ExpansionTransferAttempt << 8) | 13, slotHwnd)' in mismatch
    and 'StartExpansionAutoDownload(m.LParam, attempt);' in source
    and 'slot != expansionDownloadsParent' in source
    and '!discordChannelReady || discordLoginVisible' in source
    and 'IsOfficialExpansionDownloadUrl(expansionPublishedZipUrl)' in source,
)
first_install_prompt = section_between(patcher, "extra += AddGoldPromptCopy(prompt, 30, 89 + extra", '    prompt.OnEvent("Close", CloseExpansionInstallPrompt')
expect(
    "First-enable download uses a gold card with automatic and local install options",
    'CreateGoldNativePrompt(LauncherGui, "Install Expansion Pack", 680, 256)' in patcher
    and 'ShowGoldNativePrompt(prompt)' in patcher
    and in_order(
        first_install_prompt,
        '"Download and Install"',
        'CloseExpansionInstallPrompt.Bind(prompt, "Download")',
        '"Browse for Pack"',
        'CloseExpansionInstallPrompt.Bind(prompt, "Upload")',
        '"Cancel"',
        'CloseExpansionInstallPrompt.Bind(prompt, "Cancel")',
    )
    and 'YesNoCancel Icon?' not in patcher
    and 'choice := MsgBox("NP Expansion Pack is not installed."' not in patcher,
)
expect(
    "All automatic download failures offer a native gold recovery card",
    'CreateGoldNativePrompt(LauncherGui, title, 700, 318)' in patcher
    and 'ShowExpansionAutoFailureDialog(reason := "", stage := "Download", retry := 0)' in patcher
    and 'AddStyledButton(prompt, 30, 254 + extra, 185, 38, "Try Again",' in patcher
    and 'AddStyledButton(prompt, 230, 254 + extra, 270, 38, "Browse for Pack",' in patcher
    and 'AddStyledButton(prompt, 515, 254 + extra, 155, 38, "Cancel",' in patcher
    and 'CloseGoldNativePrompt(prompt)' in patcher
    and 'if action = "Retry"' in patcher
    and 'else if action = "Local"' in patcher
    and 'UploadExpansionFromFile()' in patcher
    and 'RequestDiscordExpansionPrompt(1)' in patcher
    and 'SetTimer((*) => TES3MPExpansionCallNativeUi("ShowExpansionAutoFailureDialog", reason), -70)' in mismatch
    and 'SetTimer((*) => ExpansionMismatchDialog = dialog && TES3MPExpansionRevealRepair(' in mismatch
    and 'if !SendLauncherChatCommand(10, mode)' in mismatch
    and 'else if mode = 1' in mismatch,
)
expect(
    "Auto ZIP never exposes signed CDN URLs on command lines or downloads before approval",
    'url=expansionPublishedZipUrl!;' in source
    and 'AllowAutoRedirect=false,UseCookies=false' in source
    and 'ResponseHeadersRead,cancellation.Token' in source
    and 'string stem="tes3np-"+Guid.NewGuid().ToString("N");' in source
    and 'SendCopyDataTimeout(owner,0x004A,sender,' in source
    and 'dwData=new IntPtr(0x8337)' in source
    and 'OnMessage(0x8338, TES3MPExpansionDownloadProgress)' in embedded_chat
    and 'TES3MPExpansionAutoDownloadReady(lParam)' in mismatch
    and 'WinGetPID("ahk_id " wParam) = EmbeddedChatPid' in mismatch
    and 'SetTimer((*) => TES3MPExpansionBeginAutoImport(dialog, slot, package, attempt, officialPack), -80)' in mismatch
    and 'UploadExpansionFromFile(package, true, officialPack)' in mismatch,
)
expect(
    "Failed or cancelled auto ZIP never installs and preserves manual rollback repair",
    'expansionAutoDownloadCancellation?.Cancel();' in source
    and 'File.Delete(partial)' in source
    and 'if (ExpansionTransferProtocol.MayDeleteCompleted(accepted, handoffUncertain) && completed!=null) try { File.Delete(completed); }' in source
    and 'TES3MPExpansionDownloadProgress(wParam, lParam, msg, hwnd)' in mismatch
    and 'TES3MPExpansionRevealRepair("Automatic download unavailable. Choose Browse for Pack.")' in mismatch
    and 'Browse for Pack' in mismatch
    and 'if !autoApproved && MsgBox(' in expansion_upload
    and 'StartExpansionImportWorker(package, morrowind, config, package, officialPack)' in expansion_upload
    and 'AutoDownloadedZip: autoDownloadedZip' in expansion_upload
    and 'if state = "error" && autoImport' in patcher
    and 'ShowExpansionAutoFailureDialog(message, "Install")' in patcher
    and 'TES3MPExpansionCallNativeUi("ShowExpansionAutoFailureDialog", reason)' in mismatch
    and 'CloseTES3MPExpansionMismatchDialog(dialog, slot)' in mismatch
    and 'CloseExpansionAutoFailureDialog.Bind(prompt, "Retry")' in patcher
    and 'CloseExpansionAutoFailureDialog.Bind(prompt, "Local")' in patcher,
)
auto_zip_callback = section_between(
    mismatch,
    "TES3MPExpansionAutoDownloadReady(lParam)",
    "\nTES3MPExpansionBeginAutoImport(",
)
expect(
    "Auto-download completion validates the private ZIP path without an uninitialized global",
    'StrLower(A_AppData "\\tes3np\\expansion-downloads")' in auto_zip_callback
    and 'AppDataDirectory' not in auto_zip_callback
    and 'StrLower(folder)' in auto_zip_callback
    and 'WinGetPID("ahk_id " wParam) = EmbeddedChatPid' in mismatch,
)
auto_import_callback = section_between(
    mismatch,
    "TES3MPExpansionBeginAutoImport(dialog, slot, package, attempt, officialPack)\n{",
    "\nTES3MPExpansionRequestDownload(",
)
expect(
    "Deferred auto-import uses canonical initialized PatchJob rather than an unresolved helper",
    'global ExpansionMismatchDialog, ExpansionMismatchSlot, PatchJob' in auto_import_callback
    and 'IsSet(PatchJob) && IsObject(PatchJob)' in auto_import_callback
    and 'if !(IsSet(PatchJob) && IsObject(PatchJob) && PatchJob.HasOwnProp("AutoDownloadedZip")' in auto_import_callback
    and 'PatchJob.AutoDownloadedZip = package' in auto_import_callback
    and '|| PatchInProgress()' not in auto_import_callback
    and 'if !PatchInProgress()' not in auto_import_callback
    and 'UploadExpansionFromFile(package, true, officialPack)' in auto_import_callback
    and 'InstallSelectedExpansionPackage(' not in auto_import_callback,
)
expect(
    "Automatic ZIP passes through the existing upload entrypoint without an illicit global function declaration",
    'UploadExpansionFromFile(args*)' in expansion_upload
    and 'if args.Length = 3 && Type(args[1]) = "String" && args[2] = true' in expansion_upload
    and 'StrLower(A_AppData "\\tes3np\\expansion-downloads")' in expansion_upload
    and 'InstallSelectedExpansionPackage(package, true, args[3])' in expansion_upload
    and 'UploadExpansionFromFile(package, true, officialPack)' in auto_import_callback
    and 'InstallSelectedExpansionPackage(' not in auto_import_callback
    and 'global InstallSelectedExpansionPackage' not in mismatch,
)
auto_install_view = section_between(
    mismatch,
    'ShowTES3MPExpansionMismatchDialog(mode := "Mismatch", authConfirmed := false)',
    '\nCloseTES3MPExpansionMismatchDialog(',
)
auto_progress_helpers = section_between(
    mismatch,
    'TES3MPExpansionCloakDialog(dialog, cloak)',
    '\n; The native explanation opens immediately.',
)
expect(
    "Automatic discovery is compositor-cloaked before show and manual browse/mismatch stays visible",
    'cloaked := (mode = "Install" || mode = "Update" || mode = "Preflight") && TES3MPExpansionCloakDialog(dialog, true)' in auto_install_view
    and in_order(
        auto_install_view,
        'TES3MPExpansionCloakDialog(dialog, true)',
        'dialog.Show(mode = "Preflight" ? "NA" : "")',
    )
    and 'if cloaked' in auto_install_view
    and 'if mode = "Update" || TES3MPExpansionBeginNativeProgress()' in auto_install_view
    and 'SetTimer((*) => TES3MPExpansionRetryNativeProgress(dialog), -300)' in auto_install_view
    and 'TES3MPExpansionRevealRepair("Native download window could not initialize.' in auto_progress_helpers
    and 'installing := mode = "Install" || mode = "Browse"' in auto_install_view
    and 'TES3MPExpansionCloakDialog(ExpansionMismatchDialog, false)' in auto_progress_helpers
    and 'DllCall("dwmapi\\DwmSetWindowAttribute"' in auto_progress_helpers
    and 'if IsObject(ExpansionAutoCloaked)' not in auto_progress_helpers,
)
expect(
    "Initial native progress failure gets one deferred retry without prematurely revealing repair",
    'TES3MPExpansionRetryNativeProgress(dialog)' in auto_progress_helpers
    and 'if !TES3MPExpansionBeginNativeProgress()' in auto_progress_helpers
    and 'SetTimer((*) => TES3MPExpansionDiscoveryDeadline(dialog), -60000)' in auto_progress_helpers
    and 'SetTimer((*) => TES3MPExpansionStartDiscoveredZip(slot, status), -80)' in auto_progress_helpers
    and 'if ExpansionAutoCloaked' in auto_install_view + mismatch
    and 'if ExpansionMismatchMode = "Install" && IsObject(ExpansionAutoProgressFrame)' in mismatch
    and 'TES3MPExpansionRevealRepair("Automatic download failed.' in mismatch,
)
expect(
    "Native first-enable progress reuses the trusted import loader and offers safe cancel",
    'TES3MPExpansionCallNativeUi("CaptureInterfaceFrame", LauncherGui, true)' in auto_progress_helpers
    and 'ExpansionAutoCancelButton := TES3MPExpansionCallNativeUi("AddStyledButton", frame.Card,' in auto_progress_helpers
    and 'frame.Card.BackColor := "161007"' not in auto_progress_helpers
    and 'frame.Panel.Move(0, 0, cw, ch + extra)' in auto_progress_helpers
    and 'TES3MPExpansionCallNativeUi("ProtectExpansionLoadingCancel", frame, ExpansionAutoCancelButton)' in auto_progress_helpers
    and in_order(
        auto_progress_helpers,
        'frame.Card.Show("NA h" (ch + extra))',
        'frame.Panel.Move(0, 0, cw, ch + extra)',
        'ExpansionAutoCancelButton := TES3MPExpansionCallNativeUi(',
        'TES3MPExpansionCallNativeUi("ProtectExpansionLoadingCancel", frame, ExpansionAutoCancelButton)',
    )
    and 'LauncherGui.Opt("+Disabled")' in auto_progress_helpers
    and 'TES3MPExpansionCallNativeUi("UpdateExpansionLoadingProgress", frame, label, percent)' in auto_progress_helpers
    and 'global ExpansionAutoProgressFrame, ButtonFaces' not in auto_progress_helpers
    and 'ButtonFaces[' not in auto_progress_helpers
    and 'TES3MPExpansionCallNativeUi("DestroyBookControl", ExpansionAutoCancelButton)' in auto_progress_helpers
    and 'TES3MPExpansionCallNativeUi("ReleaseCapturedInterfaceFrame", frame)' in auto_progress_helpers
    and 'SetTimer((*) => TES3MPExpansionDiscoveryDeadline(dialog), -60000)' in auto_install_view
    and 'TES3MPExpansionRevealRepair("Automatic download failed.' in mismatch
    and 'TES3MPExpansionUpdateNativeProgress(label, code)' in mismatch
    and 'TES3MPExpansionEndNativeProgress()\n        ExpansionAutoInstallLocked := false\n        ExpansionMismatchFileButton := 0' in mismatch
    and 'UploadExpansionFromFile(package, true, officialPack)' in mismatch,
)
auto_download_ready = section_between(
    mismatch,
    'TES3MPExpansionAutoDownloadReady(lParam)\n{',
    '\nTES3MPExpansionBeginAutoImport(',
)
auto_download_cancel = section_between(
    mismatch,
    'TES3MPExpansionCancelNativeDownload(frame)\n{',
    '\nTES3MPExpansionDiscoveryDeadline(',
)
auto_download_close = section_between(
    mismatch,
    'CloseTES3MPExpansionMismatchDialog(dialog, slotHwnd, import := false, acceptedAttempt := 0)\n{',
    '\nTES3MPExpansionZipAvailable(',
)
expect(
    "Cancel Download shares one full-height native panel with protected blit and cannot run after handoff",
    'frame.Card.BackColor := "161007"' not in auto_progress_helpers
    and 'frame.Panel.Move(0, 0, cw, ch + extra)' in auto_progress_helpers
    and 'frame.Panel.Opt("+0x04000000")' not in auto_progress_helpers
    and 'TES3MPExpansionCallNativeUi("ProtectExpansionLoadingCancel", frame, ExpansionAutoCancelButton)' in auto_progress_helpers
    and 'ch + Max(2, (extra - 31) // 2), buttonWidth, 31, "Cancel Download",' in auto_progress_helpers
    and 'TES3MPExpansionRemoveDownloadCancel()' in auto_progress_helpers
    and 'try ExpansionAutoCancelButton.Visible := false' in auto_progress_helpers
    and 'TES3MPExpansionCallNativeUi("DestroyBookControl", ExpansionAutoCancelButton)' in auto_progress_helpers
    and 'if ExpansionAutoInstallLocked || !IsObject(ExpansionAutoProgressFrame) || frame != ExpansionAutoProgressFrame' in auto_download_cancel
    and 'ExpansionAutoInstallLocked := true' in auto_download_ready
    and 'ExpansionAutoDownloadActive := false' in auto_download_ready
    and 'TES3MPExpansionRemoveDownloadCancel()' in auto_download_ready
    and in_order(
        auto_download_ready,
        'ExpansionAutoInstallLocked := true',
        'SetTimer((*) => TES3MPExpansionBeginAutoImport(',
        'TES3MPExpansionRemoveDownloadCancel()',
    )
    and 'TES3MPExpansionEndNativeProgress()\n        ExpansionAutoInstallLocked := false' in auto_download_close
    and 'UploadExpansionFromFile(package, true, officialPack)' in mismatch,
)
expect(
    "Expansion transfer binds progress and completion to one attempt and retains uncertain ownership",
    'ExpansionTransferProtocol.EncodeProgress(attempt, code)' in source
    and 'ExpansionTransferProtocol.TryDecodeStart(command, out int attempt)' in source
    and 'handoffUncertain=delivered==IntPtr.Zero;' in source
    and '=> !accepted && !uncertain;' in source
    and 'await previous;' in source
    and 'expansionRequestedAttempt!=attempt || closingChat' in source
    and 'TES3MPExpansionDecodeProgress(wParam, ExpansionTransferAttempt)' in mismatch
    and 'TES3MPExpansionParseCompletion(payload, slot, attempt, approval.Checksum, approval.Attachment)' in auto_download_ready
    and 'ExpansionTransferAttempt != attempt' in auto_import_callback
    and 'ExpansionAutoInstallLocked && (!acceptedAttempt || acceptedAttempt != ExpansionTransferAttempt)' in auto_download_close
    and 'ExpansionAutoDownloadActive || ExpansionAutoInstallLocked || ExpansionAutoImportStarting' in settings_ui
    and 'ExpansionAutoDownloadActive || ExpansionAutoInstallLocked || ExpansionAutoImportStarting' in patcher
    and 'await expansionMetadataSerial.WaitAsync(cancellation.Token)' in source
    and 'ReadOnce(prior)' in source
    and 'CancelExpansionMetadata();' in chat_expansion
    and 'Expansion transfer protocol smoke test' in windows_build
    and 'stale transfer progress' in diagnostic_fixture
    and 'stale transfer completion' in diagnostic_fixture,
)
expect(
    "All new native progress UI dependencies use explicit AHK function-object resolution",
    'TES3MPExpansionCallNativeUi(name, args*)' in auto_progress_helpers
    and 'callback := %name%' in auto_progress_helpers
    and 'return callback.Call(args*)' in auto_progress_helpers
    and 'CaptureInterfaceFrame(LauncherGui, true)' not in auto_progress_helpers.replace(
        'TES3MPExpansionCallNativeUi("CaptureInterfaceFrame", LauncherGui, true)', '')
    and 'ExpansionAutoCancelButton := AddStyledButton(' not in auto_progress_helpers
    and 'PaintButtonNow(frame.Panel.Hwnd)' not in auto_progress_helpers
    and 'try DestroyBookControl(' not in auto_progress_helpers
    and 'try ReleaseCapturedInterfaceFrame(' not in auto_progress_helpers,
)
progress_painter = section_between(
    loading_ui,
    'UpdateExpansionLoadingProgress(frame, label, percent)\\n{'.replace('\\n', '\n'),
    '\\nSetInterfaceLoadingText('.replace('\\n', '\n'),
)
install_progress = section_between(patcher, "UpdatePatchProgress(label, percent)\n{", "\nCheckPatchWorker()")
expect(
    "Expansion download and install update buffered progress only when the label or percentage changes",
    'TES3MPExpansionCallNativeUi("UpdateExpansionLoadingProgress", frame, label, percent)' in mismatch
    and 'return UpdateExpansionLoadingProgress(PatchFrame, label " (" percent "%)", percent)' in install_progress
    and 'global ButtonFaces' not in auto_progress_helpers
    and 'global ButtonFaces' in progress_painter
    and 'ButtonFaces[panelHwnd].ProgressText := frame.Panel.Text' in loading_ui
    and in_order(
        progress_painter,
        'face.ProgressText == label && face.Progress = progress\n        return false',
        'face.ProgressText := label',
        'face.Progress := progress',
        'face.ProgressHeaderOnly := face.HasOwnProp("ProtectedButtonHwnd")',
        'PaintButtonNow(hwnd)',
        'finally face.ProgressHeaderOnly := false',
    )
    and "Panel.Text :=" not in install_progress + progress_painter
    and 'PaintButtonNow(protectedButton)' not in progress_painter
    and '|| UpdatePatchProgress("Installing", 37)' in launcher_smoke_tests
    and '|| probePanel.Text != "Initial caption"' in launcher_smoke_tests,
)
protected_loading_paint = section_between(
    native_renderer,
    "PaintLoadingPanel(handle, target, width, height)\\n{".replace("\\n", "\n"),
    "\\nFillLoadingRect(".replace("\\n", "\n"),
)
protected_loading_registration = section_between(
    loading_ui,
    "ProtectExpansionLoadingCancel(frame, cancelButton)\\n{".replace("\\n", "\n"),
    "\\nUpdateExpansionLoadingProgress(".replace("\\n", "\n"),
)
expect(
    "Native download Cancel is excluded from each full-height panel blit without changing other loading cards",
    'ProtectedButtonHwnd := cancelButton.Hwnd' in protected_loading_registration
    and 'PaintButtonNow(panelHwnd)' in protected_loading_registration
    and 'PaintButtonNow(cancelButton.Hwnd)' in protected_loading_registration
    and 'ButtonFaces[handle].HasOwnProp("ProtectedButtonHwnd")' in protected_loading_paint
    and 'DllCall("GetWindowRect", "Ptr", protectedButton,' in protected_loading_paint
    and 'DllCall("MapWindowPoints", "Ptr", 0, "Ptr", handle,' in protected_loading_paint
    and 'DllCall("SaveDC", "Ptr", target,' in protected_loading_paint
    and 'DllCall("ExcludeClipRect", "Ptr", target,' in protected_loading_paint
    and 'DllCall("RestoreDC", "Ptr", target,' in protected_loading_paint
    and in_order(
        protected_loading_paint,
        'DllCall("ExcludeClipRect", "Ptr", target,',
        'try DllCall("BitBlt", "Ptr", target,',
        'DllCall("RestoreDC", "Ptr", target,',
    ),
)
expect(
    "Protected download progress blits only header pixels while ordinary loading cards still repaint fully",
    'paintFace.HasOwnProp("ProgressText") ? paintFace.ProgressText : paintFace.Control.Text' in protected_loading_paint
    and 'paintFace.HasOwnProp("ProgressHeaderOnly") && paintFace.ProgressHeaderOnly' in protected_loading_paint
    and 'Min(height, Round(68 * scale)) : height' in protected_loading_paint
    and 'width, "Int", blitHeight' in protected_loading_paint
    and 'DllCall("ExcludeClipRect", "Ptr", target,' in protected_loading_paint
    and 'DllCall("RestoreDC", "Ptr", target,' in protected_loading_paint,
)
expect(
    "Native Expansion BitBlt has both mandatory source coordinates before raster-operation type",
    'try DllCall("BitBlt", "Ptr", target, "Int", 0, "Int", 0, "Int", width, "Int", blitHeight, "Ptr", dc, "Int", 0, "Int", 0, "UInt", 0xCC0020)' in protected_loading_paint
    and 'try DllCall("BitBlt", "Ptr", target, "Int", 0, "Int", 0, "Int", width, "Int", blitHeight, "Ptr", dc, "Int", 0, "Int", "UInt", 0xCC0020)' not in protected_loading_paint,
)
expect(
    "Same ChatHost process and existing Discord profile serve the popup",
    'const string ExpansionChannel = "https://discord.com/channels/509601787901116437/1555049936800718928";' in source
    and 'discordEnvironment = env;' in source
    and 'await browser.EnsureCoreWebView2Async(env);' in source
    and 'case 6: ShowEmbeddedExpansionDownloads(m.LParam); break;' in source
    and 'case 7: CloseEmbeddedExpansionDownloads(m.LParam); break;' in source
    and source.count("new GameChatWindow(") == 1
    and in_order(source, "new GameChatWindow(new IntPtr(owner), baseWidth)", "Application.Run(chat);")
    and source.count('Path.Combine(ChatDataRoot, "chat-webview2")') == 1,
)
expect(
    "WebView is a native child of mismatch placeholder, not floating Discord window",
    "SetParent(handle,placeholder);" in source
    and "GetParent(handle)!=placeholder" in source
    and "PositionEmbeddedExpansionDownloads();" in source
    and "CloseEmbeddedExpansionDownloads();" in source
    and "ToggleExpansionDownloads()" not in source,
)
expect(
    "Only genuine ZIP attachment URL is presented without Discord grid changes",
    'GameChatWeb.Page("expansion-downloads.js")' in source
    and "document.querySelector('[data-list-id=\"chat-messages\"]')" in expansion_browser
    and r"cdn\.discordapp\.com" in expansion_browser
    and r"media\.discordapp\.net" in expansion_browser
    and r"location.pathname.replace(/\/+$/,'')" in expansion_browser
    and "link.href=file.url;" in expansion_browser
    and "link.textContent=file.filename;" in expansion_browser
    and "new MutationObserver(changes=>{" in expansion_browser
    and "await browser.CoreWebView2.AddScriptToExecuteOnDocumentCreatedAsync(" in source
    and "grid-template-columns: minmax(0, 1fr) !important" not in expansion_browser,
)

expect(
    "Future expansion ZIP selection is ordered by Discord message snowflakes",
    "const channel='/channels/509601787901116437/1555049936800718928';" in expansion_browser
    and "function snowflake(message)" in expansion_browser
    and r"chat-messages-\d+-(\d{15,22})" in expansion_browser
    and "BigInt(row[1])" in expansion_browser
    and "BigInt(single[1])" in expansion_browser
    and "item.id>best.id" in expansion_browser
    and "item.id===best.id && item.order>=best.order" in expansion_browser
    and "const files=readCandidates(feed);" in expansion_browser
    and "remember(files);" in expansion_browser
    and "link.href=file.url;" in expansion_browser
    and "phase='present'" in expansion_browser
    and "goToPresent(scroller)" in expansion_browser
    and "const maxBackfills=12, maxLoadingRetries=30, maxPresentRetries=18;" in expansion_browser
    and "presentRetries<=maxPresentRetries" in expansion_browser
    and "attributes:true,attributeFilter:['href']" in expansion_browser
    and "new MutationObserver(changes=>{" in expansion_browser
    and "lastFileKey===key" in expansion_browser
    and "grid-template-columns:" not in expansion_browser,
)

expect(
    "ZIP click is handed to default Windows browser without navigating embedded Discord",
    "link.addEventListener('click',event=>" in expansion_browser
    and "event.preventDefault();" in expansion_browser
    and "event.stopPropagation();" in expansion_browser
    and "chrome.webview.postMessage({type:'expansion-download',url});" in expansion_browser
    and "status.textContent='';" in expansion_browser
    and "type==\"expansion-download\"" in source
    and "IsOfficialExpansionDownloadUrl(link)" in source
    and "Uri.TryCreate(value, UriKind.Absolute, out var uri)" in source
    and "Uri.UriSchemeHttps" in source
    and 'uri.Host != "cdn.discordapp.com"' in source
    and 'uri.Host != "media.discordapp.net"' in source
    and 'uri.AbsolutePath.StartsWith("/attachments/"' in source
    and 'filename.EndsWith(".zip", StringComparison.OrdinalIgnoreCase)' in source
    and "UseShellExecute=true" in source
    and "Task.Run(()=>{" in source
    and "e.Cancel=true;" in source
    and "link.target='_self'" not in source,
)

expect(
    "Repeated ZIP downloads isolate launcher from WebView2 and ShellExecute",
    'TES3MPExpansionRequestDownload(downloadSlot.Hwnd, nativeStatus, "main-button")' in mismatch
    and 'TES3MPExpansionRequestDownload(downloadSlot.Hwnd, nativeStatus, "retry-button")' in mismatch
    and 'TES3MPExpansionRequestDownload(slotHwnd, statusControl, origin := "download")' in mismatch
    and 'global ExpansionMismatchFileButton := 0' in mismatch
    and 'global ExpansionMismatchDownloadSlot := 0' in mismatch
    and 'ExpansionMismatchDownloadSlot := downloadSlot' in mismatch
    and 'ExpansionMismatchDownloadSlot.Visible := false' in mismatch
    and 'ExpansionMismatchFileButton.Visible := true' in mismatch
    and 'SetTimer((*) => TES3MPExpansionActivateDownloadButton(slot), -30)' in mismatch
    and 'void HideEmbeddedExpansionDownloads(IntPtr placeholder)' in source
    and 'SendLauncherChatCommand(9, slotHwnd)' in mismatch
    and 'DllCall("SetWindowPos", "Ptr", ExpansionMismatchFileButton.Hwnd,' in mismatch
    and 'case 9: HideEmbeddedExpansionDownloads(m.LParam); break;' in source
    and 'void HideEmbeddedExpansionDownloads(IntPtr placeholder)' in source
    and 'ShowWindow(window.Handle,0);' in source
    and 'var browser=new WebView2 { Dock=DockStyle.Fill };' in source
    and "Run('rundll32.exe url.dll,FileProtocolHandler" in mismatch
    and 'Run(url)' not in mismatch
    and 'statusControl.Text := ""' in mismatch
    and 'OnMessage(0x004A, TES3MPExpansionZipAvailable)' in embedded_chat
    and 'TES3MPExpansionZipAvailable(wParam, lParam, msg, hwnd)' in mismatch
    and 'ExpansionMismatchZipUrl := url' in mismatch
    and 'ExpansionMismatchZipUrl := ""' in mismatch
    and 'SendCopyDataTimeout(owner,0x004A,sender,' in source
    and 'ref data,0x0002,1500,out var result' in source
    and 'Marshal.StringToHGlobalUni(payload)' in source
    and 'Marshal.FreeHGlobal(utf16)' in source
    and '(WinGetPID("ahk_id " wParam) = EmbeddedChatPid)' in mismatch
    and 'PostMessage(owner,0x8335,popupSlot,IntPtr.Zero)' not in source
    and 'ExpansionMismatchRefreshPending' not in mismatch
    and 'ShowNativeExpansionDownloadCard(' not in source
    and 'setTimeout(()=>{scheduled=false;refresh();},150);' in expansion_browser,
)

expect(
    "Plugin mismatch report identifies Expansion Pack versus other-plugin evidence without private fields",
    '"Your Plugins Don\'t Match the Server"' in mismatch
    and '"Copy Diagnostic Info"' in mismatch
    and 'TES3MPCopyMismatchDiagnostics(nativeStatus)' in mismatch
    and 'report := TES3MPBuildMismatchDiagnostics()' in mismatch
    and 'TES3MPTryCopyMismatchReport(report, statusControl, limited)' in mismatch
    and 'A_Clipboard := report' in mismatch
    and '"Diagnostic Info Copied!"' in mismatch
    and 'if attempt < 3' in mismatch
    and 'TES3MPBuildMinimumMismatchDiagnostics()' in mismatch
    and 'TES3MPAnalyzeMismatchConfig(configText)' in mismatch
    and 'TES3MPAnalyzeMismatchLogText(raw)' in mismatch
    and 'TES3MPMismatchAssessment(info, markers, installed)' in mismatch
    and 'TES3MPRenderMismatchDiagnostics(info, markers, installed, version, stamp, fingerprint := 0)' in mismatch
    and 'result.MissingExpansion := true' in mismatch
    and 'result.MissingOther := true' in mismatch
    and 'result.MissingBaseMaster := true' in mismatch
    and 'info.OtherDuplicates += 1' in mismatch
    and 'info.ExpansionIndex != info.Total' in mismatch
    and 'if currentIndex = lastRejection\n            continue' in mismatch
    and 'markers.Status = "Read" && markers.Rejected' in mismatch
    and 'Other missing plugin specifically indicated:' in mismatch
    and 'Missing Expansion Pack specifically named:' in mismatch
    and 'Expansion Pack version verified: No (not checked)' in mismatch
    and 'OpenMW config check:' in mismatch
    and 'TES3MPReadSafeMismatchLogMarkers()' in mismatch
    and 'FileGetSize(config) > 1048576' in mismatch
    and 'file.Length - 65536' in mismatch
    and 'statusControl.Text := ""' in mismatch
    and "status.textContent='';" in expansion_browser
    and 'Starting Download...' not in mismatch
    and 'Starting Download...' not in source
    and 'SAFE PLUGIN MISMATCH' not in mismatch
    and 'Privacy: No raw log' not in mismatch
    and 'Basic diagnostic info copied' not in mismatch
    and 'BuildLauncherDiagnostics()' not in mismatch
    and 'A_Clipboard := raw' not in mismatch
    and 'A_Clipboard := FileRead(' not in mismatch,
)
expect(
    "Windows build executes synthetic parser and report privacy fixtures",
    "test-expansion-diagnostics.ahk" in windows_build
    and "Plugin-mismatch diagnostic fixture tests failed" in windows_build,
)

expect(
    "Diagnostic reports are complete and standalone fixtures cannot emit unresolved-symbol warnings",
    'report := "TES3NP - Plugin Mismatch Diagnostics' in mismatch
    and 'report .= "Repeated additional content entries: "' in mismatch
    and 'report .= "Load-order wording near rejection: "' in mismatch
    and '    return report\n}' in mismatch
    and bool(section_between(
        mismatch,
        'TES3MPRenderMismatchDiagnostics(info, markers, installed, version, stamp, fingerprint := 0)\n{',
        'TES3MPNewExpansionFingerprintResult(status := "Not checked")\n{',
    ))
    and '    return "TES3NP - Plugin Mismatch Diagnostics' not in section_between(
        mismatch,
        'TES3MPRenderMismatchDiagnostics(info, markers, installed, version, stamp, fingerprint := 0)\n{',
        'TES3MPNewExpansionFingerprintResult(status := "Not checked")\n{',
    )
    and 'PatchConfigurationPath()' in diagnostic_fixture
    and 'MismatchFixtureDisallow("configuration path")' in diagnostic_fixture
    and all(marker in diagnostic_fixture for marker in (
        "global Client :=",
        "global LauncherGui := 0",
        "global EmbeddedChatPid := 0",
        'global DataFile := ""',
    ))
    and 'InStr(report, "Load-order wording near rejection: No")' in diagnostic_fixture
    and 'TES3MPLastMismatchEvidence := TES3MPAnalyzeMismatchLogText(currentText)' in mismatch
    and 'TES3MPSelectMismatchLogEvidence(captured)' in mismatch
    and 'markers := TES3MPSelectMismatchLogEvidence(TES3MPLastMismatchEvidence)' in mismatch
    and 'Client evidence source: ' in mismatch
    and 'TES3MPLastMismatchEvidence := 0' in session
    and 'chosen.Source = "Captured during failed login"' in diagnostic_fixture
    and 'AutoHotkey fixture warnings detected; packaging stopped.' in windows_build,
)

mismatch_capture = section_between(mismatch, "\nCheckTES3MPPluginMismatch()", "\nHandleTES3MPPluginMismatch(session)")
expect(
    "Mismatch capture remains bounded to the current failed login and reports safe comparison categories",
    in_order(mismatch_capture, "session := Client", "watch := session.LogWatch",
             "if pending && key != session.MismatchLogKey", "continue")
    and in_order(section_between(mismatch_capture, "if pending\n", "currentText :="),
                 'previousCritical := Critical("On")', "if Client != session || !session.Enabled",
                 "return false", "TES3MPAccumulateMismatchDetailText(TES3MPLastMismatchEvidence, chunk)",
                 "finally Critical(previousCritical)")
    and in_order(section_between(mismatch_capture, "currentText :=", "latest.Carry :="),
                 'previousCritical := Critical("On")', "if Client != session || !session.Enabled",
                 "return false", "TES3MPLastMismatchEvidence := TES3MPAnalyzeMismatchLogText(currentText)",
                 "session.MismatchPending := true", "session.MismatchLogKey := key",
                 "session.MismatchCaptureUntil := A_TickCount + 1500", "finally Critical(previousCritical)")
    and 'start := Max(0, size - 262144, offset)' in mismatch_capture
    and 'if A_TickCount >= session.MismatchCaptureUntil' in mismatch_capture
    and 'HandleTES3MPPluginMismatch(session)' in mismatch_capture
    and 'TES3MPAccumulateMismatchLine(result, line)' in mismatch
    and 'Slot details (zero-based): ' in mismatch
    and 'if shown >= 12' in mismatch
    and 'result.SlotFlags[slot] := oldBits | newBits' in mismatch
    and 'TES3MPLastMismatchEvidence := 0' in session,
)
expect(
    "Expansion fingerprint uses Windows CNG and does not claim server version verification",
    'TES3MPFileSHA256(path)' in mismatch
    and 'bcrypt\\BCryptHashData' in mismatch
    and 'block := Buffer(1048576, 0)' in mismatch
    and 'Expansion ESP SHA-256: ' in mismatch
    and 'Expansion ESP size (bytes): ' in mismatch
    and 'Expansion Pack version verified: No (not checked)' in mismatch
    and 'known SHA-256 test vector' in diagnostic_fixture
    and 'private comparison detail leaked' in diagnostic_fixture,
)

expansion_picker = (ROOT / "scripts" / "select-expansion-package.ps1").read_text(encoding="utf-8-sig")
expansion_worker = (ROOT / "scripts" / "import-expansion-pack.ps1").read_text(encoding="utf-8-sig")
expansion_fixture = (ROOT / "scripts" / "test-import-expansion-folder.ps1").read_text(encoding="utf-8-sig")
expect(
    "Official Ahk2Exe asset download and local reuse require SHA-256",
    "if ($compilerAsset.url -notmatch '^https://api\\.github\\.com/repos/AutoHotkey/Ahk2Exe/releases/assets/[0-9]+$')" in windows_build
    and "'Official Ahk2Exe release SHA-256 digest is unavailable" in windows_build
    and "'Accept'] = 'application/octet-stream'" in windows_build
    and "SaveOfficialDownload $compilerAsset.browser_download_url $compilerZip $headers 'Ahk2Exe' $compilerAsset.url $expectedCompilerHash $apiHeaders" in windows_build
    and "if ((GetTes3npSha256 $candidate) -ieq $expectedCompilerHash)" in windows_build
    and "if ((GetTes3npSha256 $compilerZip) -ine $expectedCompilerHash)" in windows_build
    and "CheckOfficialZip $compilerZip 'Ahk2Exe'" in windows_build
    and "Using verified local official Ahk2Exe ZIP" in windows_build,
)
expect(
    "AutoHotkey mirror and persistent cache require GitHub release SHA-256",
    "'https://docs.autohotkey.com/download/2.0/' + $ahkAsset.name" in windows_build
    and "'^AutoHotkey_2\\.0\\.\\d+\\.zip$'" in windows_build
    and "'Official AutoHotkey release SHA-256 digest is unavailable" in windows_build
    and "SaveOfficialDownload $ahkAsset.browser_download_url $ahkZip $headers 'AutoHotkey' $ahkMirror $expectedAhkHash" in windows_build
    and "if ($ExpectedSha256 -and (GetTes3npSha256 $Destination) -ine $ExpectedSha256)" in windows_build
    and "Using cached official AutoHotkey ZIP (SHA-256 verified)" in windows_build
    and "CheckOfficialZip $ahkZip 'AutoHotkey'" in windows_build
    and "if ((GetTes3npSha256 $ahkZip) -ine $expectedAhkHash)" in windows_build,
)
expect(
    "Windows build retries official GitHub downloads and retains dist on upstream failure",
    "function GetOfficialRelease(" in windows_build
    and "function SaveOfficialDownload(" in windows_build
    and "for ($attempt = 1; $attempt -le 3; $attempt++)" in windows_build
    and "CheckOfficialZip $ahkZip 'AutoHotkey'" in windows_build
    and "CheckOfficialZip $compilerZip 'Ahk2Exe'" in windows_build
    and "CheckOfficialZip $tes3mpArchive 'TES3MP 0.8.1'" in windows_build
    and "SaveOfficialDownload $upstreamFontLicense" in windows_build
    and in_order(
        windows_build,
        "check-windows-package.py",
        "Installing the verified distribution into dist",
    )
    and "Remove-Item (Join-Path $projectRoot 'dist') -Recurse" not in windows_build,
)
expect(
    "One native Windows Explorer-style source browser picks ZIP, ESP or extracted folder",
    'package := SelectExpansionPackagePath()' in expansion_upload
    and 'InstallSelectedExpansionPackage(package)' in expansion_upload
    and 'StartExpansionImportWorker(package, morrowind, config)' in expansion_upload
    and 'select-expansion-package.ps1' in expansion_upload
    and 'RunWait(command, , "Hide")' in expansion_upload
    and 'DllCall("GetCurrentProcessId", "UInt")' in expansion_upload
    and 'A_Pid' not in expansion_upload
    and "Preflighting full AutoHotkey launcher source and warning diagnostics" in windows_build
    and "$launcherExit = Invoke-BuildProcess $base" in windows_build
    and "'Launcher source preflight' 45000 -ShowOutput -RejectWarnings" in windows_build
    and "Preflighting generated standalone AutoHotkey source and warning diagnostics" in windows_build
    and "$stageExit = Invoke-BuildProcess $base" in windows_build
    and "'Staged launcher source preflight' 45000 -ShowOutput -RejectWarnings" in windows_build
    and "$process.WaitForExit($TimeoutMs)" in windows_build
    and "$RejectWarnings -and ($output.Result + $errors.Result) -match" in windows_build
    and 'DirExist(package)' in expansion_upload
    and 'StrLower(extension) = "zip"' in expansion_upload
    and 'ExpansionPackIsEspSelection(package)' in expansion_upload
    and 'RecoverSelectedExpansionPack(package)' in expansion_upload
    and 'TES3MPCheckExpansionBeforeAction(config, continuation, false, enabled, package)' in expansion_upload
    and 'ExpansionPackPreflight.SelectedEsp' in mismatch
    and 'IsSupportedPath(path)' in expansion_picker
    and 'String.Equals(Path.GetFileName(path), "NP Expansion Pack.esp"' in expansion_picker
    and 'ExpansionPackContainsPath(paths, selectedEsp)' in patcher
    and 'Manual ESP recovery must save the chosen discovered path' in launcher_smoke_tests
    and 'ChooseExpansionPackageSource' not in expansion_upload
    and 'Select ZIP (Recommended)' not in expansion_upload
    and 'System.IO.Compression' not in expansion_picker
    and '[TES3NP.Expansion.NativePicker]::Select($OwnerHwnd)' in expansion_picker
    and 'AddPushButton(ChooseFolderButton, "Use This Folder")' in expansion_picker
    and 'fileDialog.Close(0);' in expansion_picker
    and 'fileDialog.GetCurrentSelection(out selection)' in expansion_picker
    and 'fileDialog.GetFolder(out folder)' in expansion_picker
    and 'Directory.Exists(folderPath)' in expansion_picker
    and 'File.Exists(path)' in expansion_picker
    and '[TES3NP.Expansion.NativePicker]::SmokeTest()' in expansion_picker
    and 'select-expansion-package.ps1' in windows_build
    and 'Native Expansion Pack picker COM smoke test failed' in windows_build
    and '"scripts/select-expansion-package.ps1"' in resource_generator
    and '"scripts/import-expansion-pack.ps1"' in resource_generator
    and "Missing extracted Expansion Pack helper:" in windows_build
    and "Bundled Expansion Pack helper differs from source:" in windows_build
    and "Verified both extracted Expansion Pack helpers and source SHA-256 hashes" in windows_build,
)
expect(
    "Folder imports use ZIP-equivalent allowlist, limits and unchanged rollback",
    'if ([IO.Directory]::Exists($Package)) {' in expansion_worker
    and "$folderIsDataFiles = $root.Name -ieq 'Data Files'" in expansion_worker
    and "elseif ($raw -match '(?i)(^|/)Data Files/(.+)$')" in expansion_worker
    and 'Get-ChildItem -LiteralPath $root.FullName -Recurse -Force -ErrorAction Stop' in expansion_worker
    and '[IO.FileAttributes]::ReparsePoint' in expansion_worker
    and 'AllowedAsset $relative' in expansion_worker
    and "'^Sound/tes3mp_np/[^:]+$'" in expansion_worker
    and "'^Music/tes3mp_np/[^:]+$'" in expansion_worker
    and "return $extension -in @('.wav','.ogg','.mp3')" in expansion_worker
    and "Music\\tes3mp_np\\jiubmas\\Frostfall Lights.mp3" in expansion_fixture
    and "Music/other_mod/foreign.mp3" in expansion_fixture
    and "Music/tes3mp_np/jiubmas/unapproved.exe" in expansion_fixture
    and "CheckWorker $badMusicZip ('reject-zip-' + $caseName)" in expansion_fixture
    and "Recovery did not remove new music and restore replaced music" in expansion_fixture
    and "CheckWorker $packageRoot 'reject-foreign-sound'" in expansion_fixture
    and "CheckWorker $packageRoot 'reject-non-audio-sound'" in expansion_fixture
    and '$seen.Add($relative)' in expansion_worker
    and '$entryCount -gt 10000' in expansion_worker
    and 'AssertSpace $staged ([long]$entry.Length)' in expansion_worker
    and 'AssertSpace $staged ([long]$item.Length)' in expansion_worker
    and 'AssertSpace $item.Target' in expansion_worker
    and 'AssertSpace $JobFolder' in expansion_worker
    and 'function InvokeFileOperation([string]$Kind, [string]$Source, [string]$Destination, [string]$Operation, [string]$PreviousHash' in expansion_worker
    and 'if ($attempt -gt 1 -and $PreviousHash) { AssertExpectedTarget $Destination $PreviousHash }' in expansion_worker
    and 'InvokeLockRetry' not in expansion_worker
    and "'hash' {" in expansion_worker
    and "'copy' {" in expansion_worker
    and "'replace' {" in expansion_worker
    and "'move' {" in expansion_worker
    and "'zipopen' {" in expansion_worker
    and "InvokeFileOperation 'hash' $Path" in expansion_worker
    and "InvokeFileOperation 'copy' $Source $Target $Operation" in expansion_worker
    and "InvokeFileOperation 'replace' $temp $Target" in expansion_worker
    and "InvokeFileOperation 'move' $temp $Target" in expansion_worker
    and "InvokeFileOperation 'zipopen' $Package" in expansion_worker
    and 'function WriteJobIni([string]$Name, [string]$Body)' in expansion_worker
    and "WriteJobIni 'progress.ini' $body" in expansion_worker
    and "WriteJobIni 'result.ini' $body" in expansion_worker
    and "InvokeFileOperation 'replace' $temp $target ('publishing import ' + $Name)" in expansion_worker
    and "InvokeFileOperation 'move' $temp $target ('publishing import ' + $Name)" in expansion_worker
    and "[IO.File]::WriteAllText((Join-Path $JobFolder 'progress.ini')" not in expansion_worker
    and "[IO.File]::WriteAllText((Join-Path $JobFolder 'result.ini')" not in expansion_worker
    and "CheckWorker $zip 'zip-progress-reader-lock' $true '' $true" in expansion_fixture
    and "did not exercise the locked progress.ini publisher" in expansion_fixture
    and "Start-Process -FilePath $windowsPowerShell -ArgumentList $childArgs -PassThru" in expansion_fixture
    and 'progress.ini' in expansion_fixture
    and '$code -notin @(32,33)' in expansion_worker
    and 'for ($attempt = 1; $attempt -le 6; $attempt++)' in expansion_worker
    and '[IO.File]::Replace($Source, $Destination, [NullString]::Value)' in expansion_worker
    and '[IO.File]::Replace($Source, $Destination, $null)' not in expansion_worker
    and '[IO.File]::Replace($Source, $Destination, [NullString]::Value)' in expansion_fixture
    and '[IO.File]::Replace($replaceNew, $replaceOld, [NullString]::Value)' in expansion_fixture
    and 'CLR null File.Replace cannot update an existing config' in expansion_fixture
    and 'File.Replace left a staging file after replacing configuration' in expansion_fixture
    and 'Start-Sleep -Milliseconds' in expansion_worker
    and 'function CopyWithRetry(' in expansion_worker
    and 'CopyWithRetry $item.Target $backup' in expansion_worker
    and 'CopyWithRetry $Source $temp' in expansion_worker
    and 'Temporary import copy destination already exists.' in expansion_worker
    and "[step: " in expansion_worker
    and "failed without a sanitized diagnostic stage" in expansion_fixture
    and 'Rollback was incomplete' in expansion_fixture
    and "CheckWorker $zip 'recover-after-lock' $true" in expansion_fixture
    and "CheckWorker $zip 'reject-persistent-win32-lock' $false" in expansion_fixture
    and 'ReplaceVerified $item.Source $item.Target $item.Hash $backupEntry.OriginalHash\n        $changed += $backupEntry' in expansion_worker
    and 'function InvokeFileOperation(' in expansion_fixture
    and "Unpacked Expansion Pack exceeds the 1 GB limit." not in expansion_worker
    and "Extracted Expansion Pack exceeds the 1 GB limit." not in expansion_worker
    and "134217728" not in expansion_worker
    and "if ($staged -and [IO.Directory]::Exists($staged))" in expansion_worker
    and "stage-cleanup-warning.txt" in expansion_worker
    and "left a full duplicate of the pack in staging" in expansion_fixture
    and 'Sha256 $target' in expansion_worker
    and 'if ($rollbackReady) {' in expansion_worker
    and 'CheckWorker $zip' in expansion_fixture
    and 'CheckWorker $packageRoot' in expansion_fixture
    and 'CheckWorker $payload' in expansion_fixture
    and 'CheckWorker $packageRoot ' in expansion_fixture
    and 'Add-Type -AssemblyName System.IO.Compression\n' in expansion_fixture
    and 'Add-Type -AssemblyName System.IO.Compression.FileSystem\n' in expansion_fixture
    and '[IO.Compression.ZipArchiveMode]::Create' in expansion_fixture
    and '[IO.Compression.ZipFileExtensions]::CreateEntryFromFile(' in expansion_fixture
    and ".Replace('\\', '/')" in expansion_fixture
    and "CheckWorker $badZip 'reject-backslash-entry' $false 'unsafe file path'" in expansion_fixture
    and "CheckWorker $packageRoot 'reject-unknown-asset' $false 'Unexpected file in Expansion Pack Data Files'" in expansion_fixture
    and "AssertFixture (!$entry.FullName.Contains('\\'))" in expansion_fixture
    and 'test-import-expansion-folder.ps1' in windows_build
    and '$productionWorker = Join-Path $PSScriptRoot' in expansion_fixture
    and '$worker = Join-Path $root' in expansion_fixture
    and 'AssertFixture ($workerText.Contains($productionGuard))' in expansion_fixture
    and '$env:TES3NP_IMPORT_FIXTURE_ROOT = $root' in expansion_fixture
    and 'Fixture refused a target outside its disposable game folder.' in expansion_fixture
    and 'detail=$workerMessage' in expansion_fixture
    and 'Remove-Item Env:\\TES3NP_IMPORT_FIXTURE_ROOT' in expansion_fixture
    and "if (Get-Process -Name 'tes3mp','openmw','openmw-launcher'" in expansion_worker,
)

expect(
    "Banner must stay owned by launcher and retain movement polling fallback",
    "SetNativeWindowOwner(banner.Handle, owner);" in source
    and "PositionHappyHourBanner();" in chat_layout
    and "PositionChatWindows();" in section_between(chat_window, "async void RefreshChatAsync(", "\n    }")
    and "bounds.Top - 48" in source,
)

expect(
    "Jiub Happy Hour face must use only the existing verified banner signal",
    "OnMessage(0x8334, LauncherHappyHourFaceStateChanged)" in jiub_ui
    and "PostMessage(owner, 0x8334, active ? new IntPtr(1) : IntPtr.Zero" in source
    and "SyncAnnouncementFace(!restartNotice.BannerActive && happyHourEndsAt > DateTimeOffset.UtcNow);" in source
    and "SyncAnnouncementFace(false);" in source
    and "NotifyLauncherHappyHourFace(active);" in source
    and "HappyHourBannerVisible := visible" in jiub_ui,
)
expect(
    "Jiub Happy Hour face must follow banner close, hide and restore",
    'banner.FormClosed += (_, _) => {' in source
    and 'if (!happyHourBanner.Visible) {' in source
    and 'happyHourBanner.Show();\n                    // The verified banner is visible again after a launcher restore.\n                    SyncAnnouncementFace(!restartNotice.BannerActive && happyHourEndsAt > DateTimeOffset.UtcNow);' in source
    and 'happyHourBanner.Hide();\n                // Keep Jiub\'s appearance in sync when the banner is hidden.\n                SyncAnnouncementFace(false);' in source,
)
expect(
    "Jiub picture must be a bundled native launcher control, without a floating window",
    'asset := A_ScriptDir "\\assets\\happy-hour\\jiub-happy-hour.png"' in jiub_ui
    and (ROOT / "assets" / "happy-hour" / "jiub-happy-hour.png").is_file()
    and 'LauncherGui.Add("Picture"' in jiub_ui
    and ':= Gui(' not in jiub_ui
    and 'CreateHappyHourJiub()\n    CaptureLauncherControlLayout()' in bootstrap
    and 'HappyHourJiubPicture.Visible := HappyHourBannerVisible' in jiub_ui,
)




expect(
    "Static Happy Hour RGB pixie dust must be bundled and use the same banner state",
    (ROOT / "assets" / "happy-hour" / "pixie-dust.png").is_file()
    and 'asset := A_ScriptDir "\\assets\\happy-hour\\pixie-dust.png"' in jiub_ui
    and 'CreateHappyHourDust()' in jiub_ui
    and 'for offset in [[0, 0], [1, 0], [0, 1], [1, 1]]' in jiub_ui
    and 'w960 h720 Hidden Disabled BackgroundTrans +E0x20' in jiub_ui
    and 'for dust in HappyHourDustPictures' in jiub_ui
    and 'dust.Visible := HappyHourBannerVisible' in jiub_ui
    and 'HappyHourJiubPicture.Visible := HappyHourBannerVisible' in jiub_ui
    and 'SetTimer(AnimateHappyHour' not in jiub_ui,
)
expect(
    "Pixie dust must sit over background but under interactive launcher controls",
    in_order(
        front_layout,
        'LauncherGui.Add("Picture", "x0 y-4 w960 h720"',
        'CreateHappyHourDust()',
        'DragStrip := LauncherGui.Add(',
        'BuildButtonViewport()',
    ),
)

expect(
    "Vintage creatures are baked into the single launcher background",
    front_layout.count('LauncherGui.Add("Picture", "x0 y-4 w960 h720"') == 1
    and "og-creatures-overlay.png" not in front_layout
    and "og-creatures-overlay.png" not in bootstrap
    and not (ROOT / "assets" / "backgrounds" / "og-creatures-overlay.png").exists()
    and (ROOT / "assets" / "backgrounds" / "launcher.png").is_file(),
)

expect(
    "Happy Hour banner has no dismiss button or dismissal state",
    'GoldButton("×"' not in source
    and 'dismissedHappyHourBannerId' not in source
    and 'happyHourBannerTitleInset.SetBounds(12, 7, width, 32)' in source,
)
expect(
    "Remove extra developer replay, special banner text and tray options",
    "--happy-hour-dev" not in source
    and "happyHourDevMode" not in source
    and "happyHourDevTicker" not in source
    and "HAPPY HOUR DEV PREVIEW" not in source
    and "Archived event - No live bonus" not in source
    and "HappyHourDevModeEnabled" not in jiub_ui
    and "A_TrayMenu.Add" not in jiub_ui
    and "--happy-hour-dev" not in
        embedded_chat,
)
expect(
    "Jiub coordinates and native control remain intact",
    '"x438 y84 w120 h135 Hidden BackgroundTrans"' in jiub_ui
    and '#Include src\\ui\\happy-hour.ahk'
        in entry_script
    and 'HappyHourJiubPicture.Visible := HappyHourBannerVisible' in jiub_ui,
)

expect(
    "Full AppData reset must stop Map and ChatHost before deletion",
    in_order(settings_ui, "LauncherDataResetting := true", "DisposeLauncherMapPanel()",
             "StopEmbeddedInGameChat(true)", "WaitLauncherProfileWritersStopped(AppDataDirectory)",
             "DirDelete(AppDataDirectory, true)"),
)
expect(
    "Full AppData reset must confirm original host handle and profile writers",
    'if GameProcessWaitState(handle) != "exited"' in embedded_chat
    and 'EmbeddedChatHandle := child.ProcessHandle' in embedded_chat
    and 'if !DisposeLauncherMapPanel() || !StopEmbeddedInGameChat(true)' in settings_ui
    and 'if !WaitLauncherProfileWritersStopped(AppDataDirectory)' in settings_ui
    and "Name='tes3np.ChatHost.exe' OR Name='msedgewebview2.exe'" in settings_ui
    and "LauncherBrowserProfileOutsideRoot(process.CommandLine, root)" in settings_ui
    and "TerminateProcess" not in section_between(settings_ui, "LauncherProfileWritersStopped(root)", "CanResetLauncherAppData(showMessage"),
)
expect(
    "Reset shutdown must not recreate Roaming logs or preferences",
    "LauncherDataResetting := true" in settings_ui
    and in_order(bootstrap, "if LauncherDataResetting", "return", 'LogLauncherEvent("Launcher shutting down.")')
    and in_order(settings_ui, "TryLauncherSettingsLease(DataFile)", "LauncherDataResetting := true",
                 "DirDelete(AppDataDirectory, true)", "ExitApp()")
    and 'if !LauncherResetTreePlain(AppDataDirectory)' in settings_ui,
)
expect(
    "Full AppData reset rechecks recovery before removing its backups",
    in_order(section_between(settings_ui, "if !WaitLauncherProfileWritersStopped(AppDataDirectory)", "if deleteStarted"),
             "WaitLauncherProfileWritersStopped(AppDataDirectory)", "if !CanResetLauncherAppData(false)",
             "DirDelete(AppDataDirectory, true)")
    and "else if ExpansionRecoveryPending" in settings_ui
    and "ExtensionWriterRecordsPending()" in settings_ui,
)
expect(
    "Reset must release native resource readers and preflight deletion before removing data",
    in_order(settings_ui, "presentationStarted := true", "DisposeLauncherResetPresentation(resetFeedback.Window.Hwnd)",
             "LauncherResetTreeDeletable(AppDataDirectory)", "deleteStarted := true", "DirDelete(AppDataDirectory, true)")
    and in_order(section_between(bootstrap, "DisposeLauncherResetPresentation(resetFeedbackHwnd := 0)", "\n}"),
                 "DisposeLauncherResetPresentation(resetFeedbackHwnd := 0)", "SetTimer(timer, 0)",
                 "DestroyLauncherResetWindows(resetFeedbackHwnd)", "DisposeButtonPainter()", "ReleaseLauncherMorrowindFont()")
    and 'if presentationStarted' in settings_ui
    and 'if !CheckResetTreeDeleteSharingFixture()' in launcher_smoke_tests
    and 'RunMenuSmokeCase("Reset native resource release"' in launcher_smoke_tests,
)
expect(
    "Compiled reset resource fixture must resolve embedded cache artwork",
    in_order(section_between(launcher_smoke_tests, "\nCheckResetPresentationRelease()\n{", "\n}"),
             "assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir",
             'source := assetRoot "\\assets\\controls\\scroll-panel.png"',
             "FileCopy(source, path)", "CreateResetLoadingHandoff()", "DisposeLauncherResetPresentation(feedbackHwnd)",
             "LauncherResetTreeDeletable(root)", "ShowResetReloadFeedback(feedback)", "DestroyResetLoadingHandoff(feedback)"),
)
expect(
    "Reset restart and feedback must follow real phases without changing deletion guards",
    in_order(settings_ui, 'BeginInterfaceUpdate(owner, "Preparing to reset launcher data..."',
             'SetInterfaceLoadingText("Closing launcher services...")',
             'SetInterfaceLoadingText("Resetting AppData...")', "CreateResetLoadingHandoff()",
             "DisposeLauncherResetPresentation(resetFeedback.Window.Hwnd)", "DirDelete(AppDataDirectory, true)",
             "completed := true", "if completed", "ShowResetReloadFeedback(resetFeedback)",
             "StartLauncherResetRestart(AppDataDirectory)", "ExitApp()")
    and in_order(bootstrap, "::GetProcessById(", "$null=$parent.Handle", ".StartTime.ToFileTimeUtc()",
                 "$null=$ready.Set()", "$commit.WaitOne(", "$parent.WaitForExit(20000)",
                 "$parent.ExitCode -ne 0", "[IO.File]::GetAttributes(", "$start.UseShellExecute=$false",
                 "[Diagnostics.Process]::Start($start)")
    and "if !CheckResetRestartHandoffFixture()" in launcher_smoke_tests
    and '"success", "uncommitted", "root-present", "parent-failure"' in launcher_smoke_tests,
)
expect(
    "Smoke-test font cleanup must not veto interpreter exit",
    'OnExit(ReleaseLauncherCheckFontOnExit)' in launcher_smoke_tests
    and in_order(section_between(launcher_smoke_tests, "\nReleaseLauncherCheckFontOnExit(*)\n{", "\n}"),
                 "ReleaseLauncherMorrowindFont()", "return 0")
    and 'OnExit((*) => ReleaseLauncherMorrowindFont())' not in launcher_smoke_tests,
)
expect(
    "Reset mode must be part of centralized launcher state",
    "global LauncherDataResetting := false" in app_state
    and "global LauncherResetSettingsLease := 0" in app_state,
)

shortcut_offer = section_between(
    bootstrap, "OfferDesktopShortcutOnFirstLaunch(*)", "\n}",
)
expect(
    "Desktop shortcut is a one-time first-launch choice, never a Settings button",
    'SetTimer(OfferDesktopShortcutOnFirstLaunch, -1800)' in bootstrap
    and bootstrap.count("SetTimer(OfferDesktopShortcutOnFirstLaunch, -1800)") == 1
    and "SetTimer(CheckFirstRunMorrowind" not in bootstrap
    and 'AddStyledButton(settings, V016S(32), V016S(483) + copyExtra, V016S(448), V016S(30),' in settings_ui
    and '"Close Settings", CloseLauncherSettingsV016.Bind(settings))' in settings_ui
    and '"Create Desktop Shortcut"' not in settings_ui
    and 'AddStyledButton(settings, V016S(266), V016S(435) + copyExtra, V016S(214), V016S(30), "TES3MP Setup", OpenClientSelectionSettings)' in settings_ui
    and 'AddStyledButton(settings, V016S(32), V016S(435) + copyExtra, V016S(214), V016S(30), "Launcher Data", OpenAppDataSettingsV016.Bind(settings))' in settings_ui
    and 'if !A_IsCompiled || !FileExist(A_ScriptDir "\\client\\tes3mp.exe")' in shortcut_offer
    and 'IniRead(DataFile, "Launcher", "DesktopShortcutChoice", "") != ""' in shortcut_offer
    and 'answer := MsgBox("Would you like a desktop shortcut for Nerevarine Prophecies?"' in shortcut_offer
    and 'WriteLauncherSetting(answer = "Yes" ? "Yes" : "No", "Launcher", "DesktopShortcutChoice")' in shortcut_offer
    and in_order(shortcut_offer, 'WriteLauncherSetting(answer = "Yes"', 'FileCreateShortcut(')
    and 'FileCreateShortcut(A_ScriptFullPath, A_Desktop "\\Nerevarine Prophecies.lnk"' in shortcut_offer
    and "forceAfterInstall" not in bootstrap,
)
characters_ui = (ROOT / "src" / "ui" / "characters.ahk").read_text(encoding="utf-8-sig")
expect(
    "AutoReconnect is saved from the character editor state",
    in_order(characters_ui, 'EditorFields["AutoReconnect"] := profile.AutoReconnect',
             'SetBookTick(EditorReconnectTick, EditorFields["AutoReconnect"])',
             'SaveProfileEditor.Bind(index, EditorFields)')
    and in_order(section_between(characters_ui, "\nToggleEditorReconnect(*)", "\n}"),
                 'EditorFields["AutoReconnect"] := !EditorFields["AutoReconnect"]',
                 'SetBookTick(EditorReconnectTick, EditorFields["AutoReconnect"])')
    and 'AutoReconnect: fields["AutoReconnect"]' in characters_ui,
)
settings_main = section_between(settings_ui, "\nBuildV016MainSettingsRows(settings)", "\nOpenLauncherSettingsV016(*)")
settings_open = section_between(
    settings_ui,
    "OpenLauncherSettingsV016(*)",
    "\nCloseLauncherSettingsV016(settings, *)",
)
settings_close = section_between(
    settings_ui,
    "CloseLauncherSettingsV016(settings, *)",
    "\nV016CheckLabel(state, label)",
)
characters_close = section_between(
    characters_ui,
    "CloseCharacterPage(*)",
    "\nEditProfile(index, *)",
)
expect(
    "Settings transparency is applied while hidden and launcher owns foreground before close",
    'settings.Show("Hide w" V016S(512) " h" (V016S(590) + settings.ParchmentExtra))' in settings_open
    and in_order(
        settings_open,
        'settings.Show("Hide w"',
        'SetPageColorKey(settings, 0x010101)',
        'PresentPreparedWindow(settings, "", settings.SettingsBackdrop)',
    )
    and 'WinSetTransColor(' not in settings_open
    and 'if !staged\n            FinishButtonDisplay()' in settings_open
    and 'backdrop := CreateGoldPromptBackdrop(owner)' in settings_ui
    and '+Owner" backdrop.Hwnd' in settings_ui
    and in_order(settings_open, 'ResizeGoldPromptBackdrop(settings.SettingsBackdrop, LauncherGui)',
                 'AcquireNativePresentation(settings.SettingsBackdrop)', 'SetPageCompositorCloak(settings, true)',
                 'PresentPreparedWindow(settings, "", settings.SettingsBackdrop)',
                 'DllCall("EnableWindow", "Ptr", LauncherGui.Hwnd, "Int", 0)',
                 'ReleaseNativePresentation(settings, staged)',
                 'ReleaseNativePresentation(settings.SettingsBackdrop, backdropStage)')
    and 'backdrop.Destroy()' in settings_ui
    and 'DllCall("EnableWindow", "Ptr", LauncherGui.Hwnd, "Int", 1)' in settings_close
    and in_order(
        settings_close,
        'DllCall("EnableWindow"',
        'try WinActivate("ahk_id " LauncherGui.Hwnd)',
        'try DestroyLauncherSettingsWindow(settings)',
    ),
)
launcher_return = section_between(
    launcher_layout,
    "ShowLauncherWindow(reuseCached := false, *)",
    "\nGetLauncherScaleForWorkArea(",
)
expect(
    "Owned Character Book uses already-painted visible parent without global repaint before Hide",
    'placement := GetLauncherPlacement()' in launcher_return
    and 'if placement.Scale = LauncherCachedScale' in launcher_return
    and 'DllCall("IsWindowVisible", "Ptr", LauncherGui.Hwnd)' in launcher_return
    and 'LauncherControlLayout.Count = LauncherCachedLayoutCount' in launcher_return
    and 'if reuseCached\n            return' in launcher_return
    and in_order(
        launcher_return,
        'if reuseCached',
        'RepaintMenuButtons()',
    )
    and 'ShowLauncherWindow(true)\n    preparedMs := A_TickCount - startedAt\n    HideCharacterBookPresentation(CharacterPage)' in characters_close
    and 'LogLauncherEvent("UI | Character Book close " hiddenMs "ms | Parent " preparedMs' in characters_close
    and 'HideProfileEditor()\n    CTLauncherHideBook(CharacterPage)' in characters_close,
)
expect(
    "Character Book raises the prepared launcher before hiding and restoring dormant book controls",
    'ShowLauncherWindow(true)' in characters_close
    and in_order(
        characters_close,
        'ShowLauncherWindow(true)',
        'HideCharacterBookPresentation(CharacterPage)',
        'HideProfileEditor()',
        'CTLauncherHideBook(CharacterPage)',
    )
    and 'PrepareWindowDisplay(CharacterPage)' in characters_ui
    and 'RevealWindowDisplay(CharacterPage, true, !staged)' in characters_ui,
)
window_presenter = (ROOT / "src" / "ui" / "windows.ahk").read_text(encoding="utf-8-sig")
gold_prompts = (ROOT / "src" / "ui" / "gold-prompts.ahk").read_text(encoding="utf-8-sig")
characters_open = section_between(
    characters_ui,
    "OpenCharacterPage(*)",
    "\nRefreshProfiles()",
)
expect(
    "Fresh and cached Character Book are staged until their controls paint",
    'SetPageCompositorCloak(CharacterPage, true)' in characters_open
    and characters_open.count('SetPageCompositorCloak(CharacterPage, true)') == 2
    and characters_open.count('RevealPaintedPage(CharacterPage)') == 1
    and characters_open.count('PresentPreparedWindow(CharacterPage, "", CharacterPage.BookBackdrop)') == 2
    and characters_open.count('SetPageCompositorCloak(CharacterPage, false)') == 2
    and 0 <= characters_open.find('PrepareWindowDisplay(CharacterPage)')
        < characters_open.rfind('CharacterPage.Show("Hide w" Round(960 * bookScale)')
        < characters_open.rfind('RevealWindowDisplay(CharacterPage, true, !staged)')
        < characters_open.rfind('RevealPaintedPage(CharacterPage)')
    and 'FinishButtonDisplay()\n                RevealPaintedPage(CharacterPage)' not in characters_open,
)
expect(
    "Character Book reuses a shared dimmer and retains both windows across cached navigation",
    'backdrop := CreateGoldPromptBackdrop(owner)' in characters_ui
    and 'CreateAccessibleLayoutGui("-Caption -Border +Owner" backdrop.Hwnd' in characters_ui
    and 'page.BookBackdrop := backdrop' in characters_ui
    and 'ResizeGoldPromptBackdrop(backdrop, owner)' in characters_ui
    and 'ResizeGoldPromptBackdrop(backdrop, owner)' in gold_prompts
    and characters_open.count('PrepareCharacterBookBackdrop(CharacterPage, LauncherGui)') == 2
    and characters_open.count('PresentPreparedWindow(CharacterPage, "", CharacterPage.BookBackdrop)') == 2
    and characters_open.count('ReleaseNativePresentation(CharacterPage.BookBackdrop, backdropStage)') == 2
    and in_order(section_between(characters_ui, '\nHideCharacterBookPresentation(page)', '\nDestroyCharacterBookWindow(page)'),
        'AcquireNativePresentation(backdrop)', 'page.Hide()', 'backdrop.Hide()', 'ReleaseNativePresentation(backdrop, stage)')
    and 'DestroyCharacterBookWindow(CharacterPage)' in (ROOT / "src" / "app" / "bootstrap.ahk").read_text(encoding="utf-8-sig")
    and 'CheckCharacterBookBackdropPresentation()' in launcher_smoke_tests
    and 'Closing Character Book left a visible backdrop or hid the launcher.' in launcher_smoke_tests,
)
expect(
    "Settings first visible frame waits for composited parchment and native button paint",
    'staged := SetPageCompositorCloak(settings, true)' in settings_open
    and in_order(
        settings_open,
        'staged := SetPageCompositorCloak(settings, true)',
        'settings.Show("Hide w"',
        'SetPageColorKey(settings, 0x010101)',
        'PresentPreparedWindow(settings, "", settings.SettingsBackdrop)',
        'ReleaseNativePresentation(settings, staged)',
        'ReleaseNativePresentation(settings.SettingsBackdrop, backdropStage)',
    )
    and 'if !staged\n            FinishButtonDisplay()' in settings_open
    and 'Launcher Settings failed to present a modal backdrop.' in launcher_smoke_tests
    and 'Launcher Settings close leaked its native backdrop.' in launcher_smoke_tests,
)
# Native flicker regressions: inspect the exact owner-redraw and note-row
# background behavior. The Windows compiled GUI smoke additionally exercises
# WM_PRINTCLIENT pixels and validates visible row sizes at 50/100 percent.
loading_flicker = (ROOT / "src" / "ui" / "loading.ahk").read_text(encoding="utf-8-sig")
notes_flicker = (ROOT / "src" / "ui" / "update-notes.ahk").read_text(encoding="utf-8-sig")
interface_end = section_between(loading_flicker, "\nEndInterfaceUpdate()", "\nCaptureInterfaceFrame(")
expect(
    "Covered interface changes preserve top-level visibility and paint before releasing cover",
    'InterfaceParentRedrawSuppressed := true' not in loading_flicker
    and '"UInt", 0x000B' not in loading_flicker
    and in_order(interface_end, 'SyncDynamicButtonGeometry()', 'ResetThemedPointerState()', 'PaintPreparedWindow(InterfaceUpdateGui)')
    and interface_end.rfind("ReleaseInterfaceFrame()") > interface_end.find("PaintPreparedWindow(InterfaceUpdateGui)")
    and 'Covered Settings unexpectedly lost WS_VISIBLE.' in launcher_smoke_tests
    and "targetWindow := LiveInterfaceWindowHwnd(InterfaceUpdateGui)" in loading_flicker
    and "try hwnd := window.Hwnd" in loading_flicker
    and 'face.Gui.HasOwnProp("SettingsAction") && face.Control = face.Gui.SettingsAction' in loading_flicker
    and "CheckDestroyedInterfaceUpdateTarget()" in launcher_smoke_tests,
)
expect(
    "Prepared native surfaces paint their children before releasing owned compositor stages",
    'PresentPreparedWindow(gui, options := "", backdrop := 0, finish := 0)' in window_presenter
    and in_order(section_between(window_presenter, '\nPresentPreparedWindow(gui, options :=', '\nLauncherRestoreGui(hwnd)'), 'ownerStage := AcquireNativePresentation(backdrop)',
                 'backdrop.Show("NA")', 'PaintPreparedWindow(backdrop)', 'gui.Show(options)',
                 'PaintPreparedWindow(gui)', 'finish.Call()', 'ReleaseNativePresentation(gui, windowStage)',
                 'ReleaseNativePresentation(backdrop, ownerStage)')
    and 'StageLauncherRestoreWindow(LauncherGui.Hwnd)' in window_presenter
    and 'SetTimer(FinishLauncherRestorePresentation, -1)' in window_presenter
    and in_order(section_between(window_presenter, '\nQueueLauncherRestorePresentation(hwnd)', '\nHandleLauncherRestoreQuery('),
                 'if LauncherRestoreModalDepth', 'StageLauncherRestoreWindow(LauncherGui.Hwnd)',
                 'SetTimer(FinishLauncherRestorePresentation, -1)')
    and 'Native modal restore left a visible window hidden or cloaked.' in launcher_smoke_tests
    and 'Conflict review leaked its native restore scope.' in launcher_smoke_tests
    and 'CheckPreparedNativePromptPresentation()' in launcher_smoke_tests
    and 'CheckLauncherRestorePresentation()' in launcher_smoke_tests,
)
expect(
    "Settings erase restores the keyed parchment and transparent children reuse the same prepared raster",
    'AttachSettingsParchmentPainter(settings)' in settings_ui
    and 'SettingsParchmentWindowProc(hwnd, message, wParam, lParam, subclassId, reference)' in native_renderer
    and 'if message = 0x0014 && wParam' in native_renderer
    and 'PaintSettingsParchmentBackground(settings, hwnd, wParam)' in native_renderer
    and 'BuildSettingsParchmentFrame(targetDC, rect, width, height, x, y, w, h, key, capTop, capBottom)' in native_renderer
    and 'capTop := 0, capBottom := 0' in native_renderer
    and 'else if DllCall("gdiplus\\GdipDrawImageRectI", "Ptr", graphics, "Ptr", ButtonPaint.Parchment,' in native_renderer
    and 'SettingsParchmentFrames[root].Key != key' in native_renderer
    and 'ReleaseSettingsParchmentFrame(hwnd)' in native_renderer
    and 'CheckLiveControlPresentation()' in launcher_smoke_tests
    and 'assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir' in section_between(
        launcher_smoke_tests, "\nCheckLiveControlPresentation()", "\nCheckNativePanelPresentationChanges()")
    and 'parchmentAsset := assetRoot "\\assets\\controls\\scroll-panel.png"' in launcher_smoke_tests
    and 'settings.Add("Picture", "x10 y10 w200 h200", parchmentAsset)' in launcher_smoke_tests
    and 'Transparent child did not reuse its matching parchment pixels.' in launcher_smoke_tests
    and 'Destroyed Settings window retained its parchment raster.' in launcher_smoke_tests,
)
expect(
    "Restore presentation protects an independently cloaked descendant before staging its ancestor",
    'RestoreHasProtectedDescendant(parent)' in window_presenter
    and 'owner := DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr")' in window_presenter
    and 'if state < 0 || (state & 3)' in window_presenter
    and in_order(section_between(window_presenter, '\nStageLauncherRestoreWindow(hwnd)', '\nQueueLauncherRestorePresentation(hwnd)'),
                 'RestoreHasProtectedDescendant(hwnd)', 'AcquireNativePresentation(gui)')
    and 'RestoreWindowCoveredByStage(hwnd, stages)' in window_presenter
    and 'Restore presentation staged an ancestor of an independent cloak.' in launcher_smoke_tests
    and 'Restore presentation did not release the sibling stage.' in launcher_smoke_tests
    and 'Restore presentation released an independent cloak.' in launcher_smoke_tests,
)
expect(
    "Note-row background and text are painted in one buffered native pass",
    'AttachUpdateNoteRowPainter(row, premium, compact)' in notes_flicker
    and 'UpdateNoteRowWindowProc(handle, message, wParam, lParam, subclassId, reference)' in notes_flicker
    and 'PaintBufferedUpdateNoteRow(handle, targetDC)' in notes_flicker
    and 'if message = 0x0014' in notes_flicker
    and 'if message = 0x000F' in notes_flicker
    and 'if message = 0x0318' in notes_flicker
    and '0x081017' in notes_flicker
    and 'gdi32\\BitBlt' in notes_flicker
    and 'UpdateNoteRowPaintState[row.Hwnd].Kind := entry.Kind' in notes_flicker
    and 'row.Move(left + entry.Indent, y, width - entry.Indent, rowHeight)' in notes_flicker
    and 'row.Text := entry.Text' in notes_flicker
    and 'row.Visible := true' in notes_flicker
    and 'cachedRowY' not in notes_flicker
    and 'CheckBufferedReleaseNoteRow(row)' in launcher_smoke_tests,
)

expect(
    "Only page presentation uses DWM cloak and forces child paints before uncloak",
    'SetPageCompositorCloak(gui, cloak)' in window_presenter
    and 'DllCall("dwmapi\\DwmSetWindowAttribute"' in window_presenter
    and '"UInt", 13' in window_presenter
    and 'RevealPaintedPage(gui)' in window_presenter
    and 'SetPageColorKey(gui, colorRef)' in window_presenter
    and 'gui.Opt("+E0x80000")' in window_presenter
    and 'DllCall("SetLayeredWindowAttributes", "Ptr", gui.Hwnd,' in window_presenter
    and '"UInt", colorRef, "UChar", 255, "UInt", 1, "Int")' in window_presenter
    and 'RevealWindowDisplay(gui, book := false, paintButtons := true)' in window_presenter
    and 'if paintButtons\n        FinishButtonDisplay()' in window_presenter
    and 'DllCall("RedrawWindow", "Ptr", gui.Hwnd' in window_presenter
    and '"UInt", 0x0181' in window_presenter
    and '"UInt", 0x0185' not in window_presenter
    and 'DllCall("UpdateWindow", "Ptr", gui.Hwnd)' not in window_presenter
    and in_order(
        window_presenter,
        'DllCall("RedrawWindow"',
        'SetPageCompositorCloak(gui, false)',
    ),
)
expect(
    "Windows CI tests DWM staged window as a disposable visible GUI",
    'case "--check-page-compositor":' in launcher_smoke_tests
    and 'DwmGetWindowAttribute' in launcher_smoke_tests
    and 'SetPageColorKey(testWindow, 0x010101)' in launcher_smoke_tests
    and 'GetLayeredWindowAttributes' in launcher_smoke_tests
    and 'NumGet(colorKey, 0, "UInt") != 0x010101' in launcher_smoke_tests
    and 'NumGet(colorFlags, 0, "UInt") != 1' in launcher_smoke_tests
    and "NumGet(before, 0, \"Int\") = 0" in launcher_smoke_tests
    and "NumGet(after, 0, \"Int\") != 0" in launcher_smoke_tests
    and '#Include scripts\\launcher-smoke-tests.ahk' in entry_script,
)
expect(
    "Windows CI includes real owned-window test for cached Character Book return",
    'case "--check-cached-character-return":' in launcher_smoke_tests
    and 'probeBook := Gui("+Owner" LauncherGui.Hwnd' in launcher_smoke_tests
    and 'ShowLauncherWindow(true)\n    probeBook.Hide()' in launcher_smoke_tests
    and 'if !ButtonFaces.Has(probeHandle)' in launcher_smoke_tests,
)
legacy_macro_ui = (ROOT / "src" / "ui" / "macros.ahk").read_text(encoding="utf-8-sig")
ordered_list_ui = (ROOT / "src" / "ui" / "ordered-list.ahk").read_text(encoding="utf-8-sig")
list_view_model = (ROOT / "src" / "data" / "list-view-model.ahk").read_text(encoding="utf-8-sig")
# Historical UI contracts now span the same actual launcher include modules.
session_overlay_ui = (ROOT / "src" / "ui" / "session-overlay.ahk").read_text(encoding="utf-8-sig")
list_controls_ui = (ROOT / "src" / "ui" / "list-controls.ahk").read_text(encoding="utf-8-sig")
macro_menu_ui = "\n".join((legacy_macro_ui, list_view_model, ordered_list_ui, session_overlay_ui, list_controls_ui))
expect(
    "Native panel layout replacement retains the presented backdrop until the next panel is ready",
    'previous := NativeMacroPanel.Gui' in macro_menu_ui
    and 'backdrop := previous.NativePromptBackdrop' in macro_menu_ui
    and 'CreateGoldNativePrompt(owner, "tes3np - " spec.WindowTitle, spec.WindowWidth, 620, backdrop)' in macro_menu_ui
    and 'try DestroyScaledMenu(previous)' in macro_menu_ui
    and 'CloseNativeMacroPanelFromGui(gui, *)' in macro_menu_ui,
)
expect(
    "Parent-relative menus derive position from current owner HWND with monitor clamping",
    'PositionOwnedMenuAtParent(menu, owner)' in window_presenter
    and 'DllCall("GetWindowRect", "Ptr", ownerHwnd, "Ptr", ownerRect)' in window_presenter
    and 'DllCall("GetWindowRect", "Ptr", menu.Hwnd, "Ptr", menuRect)' in window_presenter
    and 'MonitorFromPoint(ox + ow // 2, oy + oh // 2)' in window_presenter
    and 'MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)' in window_presenter
    and 'DllCall("SetWindowPos", "Ptr", menu.Hwnd,' in window_presenter
    and '"UInt", 0x0015' in window_presenter,
)
expect(
    "Child controls and fonts scale with effective launcher percentage",
    'GetOwnedMenuScale()' in window_presenter
    and 'LauncherScale / 100' in window_presenter
    and 'ScaleOwnedMenuContent(gui, scale)' in window_presenter
    and 'control.Move(Round(cx * ratio), Round(cy * ratio),' in window_presenter
    and 'DllCall("gdi32\\CreateFontIndirectW"' in window_presenter
    and 'DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x0030,' in window_presenter
    and 'gui.OwnedContentScale := scale' in window_presenter,
)
expect(
    "Launcher Settings follows moved owner and current scale without losing parchment",
    'return Max(0.1, Min(GetOwnedMenuScale(), fit))' in settings_ui
    and 'PositionOwnedMenuAtParent(settings, LauncherGui)' in settings_open
    and 'settings.Show("Hide w" V016S(512) " h" (V016S(590) + settings.ParchmentExtra))' in settings_open
    and 'SetPageColorKey(settings, 0x010101)' in settings_open
    and 'staged := SetPageCompositorCloak(settings, true)' in settings_open
    and 'PositionOwnedMenuAtParent(settings, LauncherGui)' in display_settings,
)
expect(
    "Launcher Settings reserves its original geometry and reflows overflowing help text",
    'label.GetPos(, , , &measuredHeight)' in settings_ui
    and 'return Max(0, measuredHeight - reserved)' in settings_ui
    and 'if extra = settings.ParchmentExtra' in settings_ui
    and 'return y + height - V016S(513)' in settings_ui
    and 'ResizeV016SettingsView(settings, settings.MainParchmentExtra)' in settings_ui
    and 'ResizeV016SettingsView(settings, settings.DataParchmentExtra)' in settings_ui
    and 'settings.Parchment.Value := A_ScriptDir' in settings_ui
    and 'AddV016SettingsCopy(settings, 32, V016S(196), 448, 40,' in settings_main
    and 'AddV016SettingsCopy(settings, 32, V016S(269) + copyExtra, 448, 30,' in settings_main
    and in_order(settings_open, "layout := BuildV016MainSettingsRows(settings)", "SetV016SettingsParchment(settings, settings.MainParchmentExtra)", "staged := SetPageCompositorCloak(settings, true)")
    and "FitV016SettingsSelector(scaleLabel, scaleList, choices)" in settings_main
    and "FitV016SettingsSelector(textLabel, textList, textChoices)" in settings_main
    and "[mainRows[15]]], true)" in settings_main
    and 'ShowV016SettingsViewport(settings, "Hide")' in settings_open
    and "CheckV016MainSettingsCompatibility()" in launcher_smoke_tests
    and 'AddV016SettingsCopy(settings, 32, V016S(150), 448, 0,' in settings_ui,
)
expect(
    "Launcher Data diagnostics uses warning-first layout and compact measured rows",
    'layout := BuildV016LauncherDataRows(settings)' in settings_ui
    and 'V016S(110)' in section_between(settings_ui, '\nBuildV016LauncherDataRows(', '\nOpenAppDataSettingsV016(')
    and 'Your backup contains sensitive personal and character information.' in settings_ui
    and 'Your backup contains sensitive personal and character information.' in launcher_smoke_tests
    and 'PortableLauncherDataAction.Bind("export", settings)' in settings_ui
    and 'PortableLauncherDataAction.Bind("import", settings)' in settings_ui
    and 'V016S(162) + copyHeight' in settings_ui
    and 'V016S(203) + copyHeight' in settings_ui
    and 'V016S(452) + copyHeight' in settings_ui
    and 'V016S(502) + copyHeight' in settings_ui
    and 'V016ParchmentExtraFromFooter(rows[13])' in settings_ui
    and 'Diagnostics labels or reading order changed.' in launcher_smoke_tests
    and 'layout := BuildV016LauncherDataRows(panel)' in launcher_smoke_tests
    and 'CheckV016DiagnosticsSpacing()' in launcher_smoke_tests,
)
expect(
    "Fresh and cached Character Book resize and position without rebuilding book state",
    characters_open.count('ApplyCharacterBookScale(bookScale)') == 2
    and characters_open.count('PositionOwnedMenuAtParent(CharacterPage, LauncherGui)') == 2
    and characters_open.count('CharacterPage.Show("Hide w" Round(960 * bookScale)') == 2
    and 'CharacterPage.BookBackground.Value := BookArtworkPath(CharacterPage)' in characters_ui
    and 'MoveStyledButton(control, x, y, width, height)' in characters_ui
    and 'x := BookS(x), y := BookS(y)' in characters_ui
    and 'CharacterDescription.Move(BookS(70), BookS(copyY), BookS(390), BookS(81))' in characters_ui
    and 'controls.Frame.Move(BookS(70), BookS(rowY), BookS(370), BookS(layout.Height))' in characters_ui
    and 'MoveStyledButton(controls.Name, 138,' in characters_ui
    and 'GetCharacterBookScale()' in characters_ui
    and 'BookS(value)' in characters_ui
    and 'GetCharacterBookScale()' in macro_menu_ui
    and 'MoveMacroTextIfChanged(page.MacroPageLabel, BookS(632)' in macro_menu_ui
    and 'if oldUploadY != BookS(desiredUploadY)' in macro_menu_ui
    and 'ShowLauncherWindow(true)' in characters_close,
)
expect(
    "Character Book restores from bounded native face cache with complete artwork and state invalidation",
    'CharacterBookFaceCacheEligible(face)' in native_renderer
    and 'face.Window = CharacterPage.Hwnd' in native_renderer
    and 'face.Gui.HasOwnProp("BookFaceArtworkRevision")' in native_renderer
    and 'bookKey := CharacterBookFaceCacheKey(handle, face)' in native_renderer
    and 'page.BookFaceArtworkRevision' in native_renderer
    and 'face.HasOwnProp("Checked") ? face.Checked' in native_renderer
    and 'face.HasOwnProp("MacroSelected") ? face.MacroSelected' in native_renderer
    and 'face.HasOwnProp("AccessibleNameText") ? face.AccessibleNameText' in native_renderer
    and 'face.HasOwnProp("AccessibleWrappedButton") ? face.AccessibleWrappedButton' in native_renderer
    and 'CharacterPage.BookFaceArtworkRevision := 0' in characters_ui
    and 'finally BumpBookFaceArtworkRevision(CharacterPage)' in characters_ui
    and 'BumpBookFaceArtworkRevision(page)' in native_renderer
    and 'CheckCharacterBookFaceReuse()' in launcher_smoke_tests
    and 'Reused Book face differed from original pixels.' in launcher_smoke_tests
    and 'Unregistered Book control retained face cache.' in launcher_smoke_tests,
)
expect(
    "Client, dependency and Morrowind use scaled native changelog cards; remaining dialogs follow owners",
    'CreateGoldNativePrompt(ownerHwnd, "tes3np — TES3MP Setup", 680, initialHeight)' in settings_ui
    and 'initialHeight := saved ? 460 : 412' in settings_ui
    and 'ShowGoldNativePrompt(menu)' in settings_ui
    and 'options := CreateGoldNativePrompt(menu, "Set Up Your Custom EXE", ' in settings_ui
    and 'ShowGoldNativePrompt(options)' in settings_ui
    and 'CreateGoldNativePrompt(LauncherGui, "TES3NP - Morrowind Installation Not Found", 680, 350)' in patcher
    and 'ShowGoldNativePrompt(prompt)' in patcher
    and 'ScaleOwnedMenuContent(dialog, dialogScale)' in characters_ui
    and 'PositionOwnedMenuAtParent(dialog, CharacterPage)' in characters_ui
    and 'ScaleOwnedMenuContent(chooser, chooserScale)' in macro_menu_ui
    and 'PositionOwnedMenuAtParent(chooser, MacroPage)' in macro_menu_ui,
)
expect(
    "Borderless changelog native cards own their dimmers and release them on every exit",
    '#Include src\\ui\\gold-prompts.ahk' in entry_script
    and 'CreateGoldPromptBackdrop(owner := 0)' in gold_prompts
    and 'CreateGoldNativePrompt(owner, title, width, height, backdrop := 0)' in gold_prompts
    and 'Gui("-Caption -Border -DPIScale +Owner" backdrop.Hwnd, title)' in gold_prompts
    and 'ScaleOwnedMenuContent(panel, scale)' in gold_prompts
    and 'ShowCenteredGoldPrompt(panel, panel.NativePromptBackdrop,' in gold_prompts
    and 'CloseGoldNativePrompt(panel)' in gold_prompts
    and 'CloseGoldNativePrompt(menu)' in settings_ui
    and 'CloseGoldNativePrompt(options)' in settings_ui
    and settings_ui.count('options.Destroy()') == 0
    and 'CloseGoldNativePrompt(prompt)' in section_between(
        patcher, 'SelectFirstRunMorrowind(prompt, *)', '\nDismissFirstRunMorrowind(')
    and 'CloseGoldNativePrompt(prompt)' in section_between(
        patcher, 'DismissFirstRunMorrowind(prompt, *)', '\n}'),
)
expect(
    "Character Book prompts dim the full launcher without changing native ownership or nested prompt bounds",
    'global LauncherGui, CharacterPage' in gold_prompts
    and 'ownerHwnd = LiveInterfaceWindowHwnd(CharacterPage)' in gold_prompts
    and 'DllCall("GetAncestor", "Ptr", ownerHwnd, "UInt", 3, "Ptr") = LauncherGui.Hwnd' in gold_prompts
    and 'DllCall("IsWindowVisible", "Ptr", LauncherGui.Hwnd)' in gold_prompts
    and '!DllCall("IsIconic", "Ptr", LauncherGui.Hwnd)' in gold_prompts
    and 'Min(NumGet(bounds, offset, "Int"), NumGet(launcherBounds, offset, "Int"))' in gold_prompts
    and 'Max(NumGet(bounds, offset, "Int"), NumGet(launcherBounds, offset, "Int"))' in gold_prompts
    and 'Gui("-Caption -Border -DPIScale +ToolWindow +Owner" ownerHwnd' in gold_prompts
    and 'dim.NativePromptAnchorHwnd := anchorHwnd' in gold_prompts
    and 'backdrop.NativePromptAnchorHwnd : backdrop.Hwnd' in gold_prompts
    and 'CheckGoldPromptBackdropCoverage()' in section_between(
        launcher_smoke_tests, '\nCheckPreparedNativePromptPresentation()\n{', '\nAssertGoldPromptWindowRect(')
    and 'for percent in [50, 70, 100, 100]' in launcher_smoke_tests
    and 'AssertGoldPromptWindowRect(dim.Hwnd, x, extended ? y - 20 : y, rw, extended ? 390 : rh)' in launcher_smoke_tests
    and 'AssertGoldPromptWindowRect(nested.NativePromptBackdrop.Hwnd, px, py, 220, 120)' in launcher_smoke_tests,
)
expect(
    "Discord sign-in uses a borderless gold card with in-window close and original toggle",
    'FormBorderStyle = FormBorderStyle.None;' in sign_in_card
    and 'BackColor = Color.FromArgb(197, 164, 92);' in sign_in_card
    and 'Padding = new Padding(2);' in sign_in_card
    and 'close.Click += (_, _) => dismiss();' in sign_in_card
    and 'close.BringToFront();' in sign_in_card
    and 'new DiscordSignInCard(DismissDiscordSignIn)' in show_sign_in
    and 'ToggleGameChatDiscordSignIn();' in source
    and 'FormBorderStyle.FixedDialog' not in sign_in_card,
)
expect(
    "Game Client text clears buttons and available actions dictate card height",
    'details := menu.Add("Text", "x30 y" detailsY " w620 BackgroundTrans +Wrap",' in settings_ui
    and 'textOffset := FitGameClientPromptCopyV016(menu, details, detailsY, 190)' in settings_ui
    and 'customize := AddStyledButton(menu, 30, 190 + textOffset, 620, 40,' in settings_ui
    and 'textOffset := FitGameClientPromptCopyV016(options, details, detailsY, 198)' in settings_ui
    and 'skip := AddStyledButton(options, 30, 246 + textOffset, 580, 38, "Use My Custom Exe",' in settings_ui
    and 'offset := Max(0, detailsY + paddedHeight + 12 - buttonY)' in settings_ui
    and 'initialHeight := saved ? 460 : 412' in settings_ui
    and 'reactivate.Visible := saved' in settings_ui
    and 'restoreY := (saved ? 286 : 238) + textOffset' in settings_ui
    and 'statusY := (saved ? 339 : 291) + textOffset' in settings_ui
    and 'closeY := (saved ? 399 : 351) + textOffset' in settings_ui
    and 'RefreshGameClientSettingsLayoutV016(menu)' in settings_ui
    and 'menu.NativePromptBackground.Move(' in settings_ui
    and 'panel.NativePromptBackground := panel.Add("Text",' in gold_prompts,
)
expect(
    "Extensions empty state and Upload button do not leave blank action row",
    'MacroEmptyNotice := CharacterPage.Add("Text", "x525 y150 w355 h28' in macro_menu_ui
    and 'MacroImportButton := AddStyledButton(CharacterPage, 525, 188, 150, 29,' in macro_menu_ui
    and 'emptyUploadY := count = 0 ? ReflowEmptyMacroBook() : 188' in macro_menu_ui
    and 'desiredUploadY := count = 0 ? emptyUploadY' in macro_menu_ui
    and 'return 188' in macro_menu_ui
    and 'MoveStyledButton(MacroImportButton, 525, desiredUploadY, upload.UploadWidth, upload.UploadHeight)' in macro_menu_ui
    and 'plan := GetMacroPagePlan(count, slots, MacroScrollOffset)' in macro_menu_ui,
)
expect(
    "Extensions delegates shortcut configuration to each imported macro",
    'MacroBindingsButton' not in macro_menu_ui
    and 'EditSelectedMacroBindings' not in macro_menu_ui
    and 'ReadMacroBindings' not in macro_menu_ui
    and 'TES3NP_BINDINGS' not in macro_menu_ui
    and 'MoveStyledButton(MacroImportButton, 525, desiredUploadY, upload.UploadWidth, upload.UploadHeight)' in macro_menu_ui
    and '#Include src\\ui\\macro-bindings.ahk' not in entry_script,
)
expect(
    "Macro rows keep status inline and separate full-width action groups",
    'y := 140 + (position - 1) * 70' in macro_menu_ui
    and 'AddStyledButton(CharacterPage, 768, y + 29, 112, 24,' in macro_menu_ui
    and 'emptyUploadY := count = 0 ? ReflowEmptyMacroBook() : 188' in macro_menu_ui
    and 'desiredUploadY := count = 0 ? emptyUploadY' in macro_menu_ui
    and 'return 188' in macro_menu_ui
    and 'pitch := Max(70, headerH + 7 + actionH + 12)' in macro_menu_ui
    and 'x := 557 + row.NameWidth' in macro_menu_ui
    and 'available := Max(1, 880 - x - 16 - width - row.RemoveWidth)' in macro_menu_ui
    and 'MoveMacroStyledIfChanged(row.Rename, x + statusW + 8, row.Y, width, row.NameHeight)' in macro_menu_ui
    and 'MoveMacroStyledIfChanged(row.Remove, x + statusW + 16 + width, row.Y, row.RemoveWidth, row.NameHeight)' in macro_menu_ui
    and 'Chr(0x1F5D1) Chr(0xFE0E), RemoveMacroBookRow.Bind(position)' in macro_menu_ui
    and '"Open Folder", OpenMacroFolderRow.Bind(position)' in macro_menu_ui
    and 'MacroOpenFolderPath(MacroItems[row], MacroRoot)' in macro_menu_ui
    and 'CheckMacroOpenFolderPath()' in launcher_smoke_tests
    and 'Open Folder caption clips.' in launcher_smoke_tests
    and 'Macro state must precede the rename button.' in launcher_smoke_tests
    and 'SetAccessibleTextFont(itemRow.Status, state.Error ? "cB22222" : "c241408")' in macro_menu_ui
    and 'Inline macro state overlaps name, rename or actions.' in launcher_smoke_tests
    and 'face.AccessibleWrappedName := false' in macro_menu_ui
    and 'statusLaneW := Max(statusLaneW,' in macro_menu_ui
    and 'row.PreferredNameWidth' in macro_menu_ui
    and 'Extension name must retain full text and single-line fitting.' in launcher_smoke_tests
    and 'Long paged extension names must remain single-line without losing stored text.' in launcher_smoke_tests
    and 'Macro state color change altered the measured font.' in launcher_smoke_tests
    and 'CharacterPage.MacroViewportHeight := slots * pitch - 12' in macro_menu_ui
    and ': 144 + visibleCount * rowPitch + populatedOffset' in macro_menu_ui
    and 'navigation := count > slots ? upload.NavigationHeight + 8 : 0' in macro_menu_ui
    and 'shownCount := Min(count, slots)' in macro_menu_ui
    and 'desiredUploadY += upload.NavigationHeight + 8' in macro_menu_ui,
)
expect(
    "Populated macro rows use shared pagination with measured navigation and compact Upload",
    'explanation := CharacterPage.Add("Text", "x525 y80 w355 h48 BackgroundTrans"' in macro_menu_ui
    and 'y := 140 + (position - 1) * 70' in macro_menu_ui
    and 'emptyUploadY := count = 0 ? ReflowEmptyMacroBook() : 188' in macro_menu_ui
    and 'desiredUploadY := count = 0 ? emptyUploadY' in macro_menu_ui
    and 'return 188' in macro_menu_ui
    and 'pages := PlanFixedBookPages(count, slots)' in macro_menu_ui
    and 'return PlanFixedBookPages(Profiles.Length, fixedSize)' in characters_ui
    and 'caption := "Page " plan.Number " of " plan.Total' in macro_menu_ui
    and 'MacroScrollOffset := (nextPage - 1) * slots' in macro_menu_ui
    and 'page.MacroPreviousPage.Enabled := plan.Number > 1' in macro_menu_ui
    and 'page.MacroNextPage.Enabled := plan.Number < plan.Total' in macro_menu_ui
    and "Extensions are small programs that enhance the launcher's functionality and improve your productivity in-game. Visit the Extension Browser to browse and install officially supported extensions directly from the launcher." in macro_menu_ui
    and '"No extensions were found."' in macro_menu_ui
    and 'FitMacroViewport(offset, pitch, upload, indices.Length)' in macro_menu_ui
    and 'pagePlan := GetMacroPagePlan(indices.Length, slots, MacroScrollOffset)' in macro_menu_ui
    and 'plan := GetMacroPagePlan(GetInstalledMacroIndices().Length, slots, MacroScrollOffset)' in macro_menu_ui
    and 'position <= plan.Count && ordinal <= count' in macro_menu_ui
    and 'index := visible ? indices[ordinal] : 0' in macro_menu_ui
    and 'itemRow.Item := visible ? MacroItems[index] : 0' in macro_menu_ui
    and 'metrics := collection.Items[indices[MacroScrollOffset + position]]' in macro_menu_ui
    and 'index := FindInstalledMacroIndex(row.Item)' in macro_menu_ui
    and 'Filtered row did not resolve the actual installed item.' in launcher_smoke_tests
    and 'Search change left a stale installed row target.' in launcher_smoke_tests
    and 'Loop pagePlan.Count' in macro_menu_ui
    and 'MacroScrollTrack' not in macro_menu_ui
    and 'MacroScrollThumb' not in macro_menu_ui
    and 'CheckMacroPageRanges()' in launcher_smoke_tests,
)
expect(
    "Windows CI verifies all manual menu scales, moved owner and monitor-edge clamping",
    'case "--check-owned-menu-scaling":' in launcher_smoke_tests
    and 'for percent in [50, 60, 70, 80, 90, 100]' in launcher_smoke_tests
    and 'scale := GetOwnedMenuScale()' in launcher_smoke_tests
    and 'ScaleOwnedMenuContent(child, scale)' in launcher_smoke_tests
    and 'PositionOwnedMenuAtParent(child, LauncherGui)' in launcher_smoke_tests
    and 'if Abs(NumGet(movedRect, 0, "Int")' in launcher_smoke_tests
    and 'NumGet(edgeRect, 8, "Int") > mr' in launcher_smoke_tests,
)
expect(
    "One-time shortcut prompt never stacks optional GOTY or background Discord sign-in",
    "SetTimer(CheckFirstRunMorrowind" not in bootstrap
    and "bool discordSignInRequested;" in source
    and "if (discordSignInRequested) popup.Show();" in source
    and "discordSignInRequested = true;" in source
    and "if (!discordChannelReady) discordSignInRequested = true;" in source
    and "if (discordLoginVisible) RevealDiscordSignInWindow();" in source,
)

# Verify the approved text and image/onboarding behavior before compiling.
# These checks supplement (not replace) the live Windows acceptance tests.
expect(
    "Missing Morrowind onboarding gates the expansion toggle and resumes after selection",
    'CheckFirstRunMorrowind(true)' in patcher
    and 'if enable && morrowind = ""' in patcher
    and 'SetTimer(ToggleExpansionPack, -50)' in patcher
    and 'Morrowind Installation Not Found' in patcher
    and 'legally purchased copy of Morrowind' in patcher,
)
expect(
    "The Discord header uses the centered sign-in card and Game Chat uses its dock",
    'PositionDiscordSignIn(bounds, work);' in chat_layout
    and in_order(sign_in_layout, 'pendingExpansionPrompt == 0 && !discordSignInFromHeader',
                 'DockBounds(ownerBounds, work, size, size.Width)',
                 'work.Left + (work.Width - size.Width) / 2')
    and "case 16: RequestDiscordSignIn(fromHeader: true);" in source
    and in_order(section_between(source, "void RequestDiscordSignIn(bool fromHeader)", "async Task SignOutDiscord()"),
                 "discordSignInFromHeader = fromHeader;", "RevealDiscordSignInWindow();")
    and 'Discord Integration!' in discord_sign_in
    and 'Sign In Required' in source
    and 'CopyToPublishDirectory="PreserveNewest"' in chat_project
    and "assets\\DiscordInt.png" in chat_project,
)

# New interactive behaviors must remain separated from the launcher's
# older authentication and installer contracts. Static evidence does not
# replace a real Windows sign-in or missing-game acceptance test.
expect(
    "Game Chat toggle can hide and reopen its own Discord login",
    'void ToggleGameChatDiscordSignIn()' in source
    and 'if (pendingExpansionPrompt == 0 &&' in source
    and source.count('ToggleGameChatDiscordSignIn();') == 1
    and 'void DismissDiscordSignIn()' in source
    and 'if (discordLoginVisible) RevealDiscordSignInWindow();' in source,
)
expect(
    "Only the current Expansion browser can complete initialization or publish ZIP messages",
    "ReferenceEquals(initializingExpansionBrowser, browser)" in source
    and "ReferenceEquals(browser, expansionDownloadsBrowser)" in source
    and "source.GetLeftPart(UriPartial.Path).TrimEnd('/')" in source,
)
expect(
    "Discord login cancellation follows actual passkey row without overlapping password",
    "anchor.insertAdjacentElement('afterend', later);" in discord_sign_in
    and "form.appendChild(later);" not in discord_sign_in
    and "/sign in with a passkey/i.test(el.textContent || '')" in discord_sign_in
    and "parent.querySelector('input,button[type=submit]')" in discord_sign_in
    and "later.type = 'button';" in discord_sign_in
    and "chrome.webview.postMessage('tes3np-sign-in-later');" in discord_sign_in
    and in_order(discord_sign_in_handler, "switch (args.TryGetWebMessageAsString())",
                 'case "tes3np-sign-in-later":', "DismissDiscordSignIn();")
    and 'requestAnimationFrame(resetIfUntouched);' in discord_sign_in
    and "position:static !important;" in discord_sign_in
    and "min-height:44px !important" in discord_sign_in
    and 'RowCount = 3,' in source
    and 'shell.Controls.Add(later, 0, 3);' not in source,
)
expect(
    "Discord Integration heading has no line or underline",
    "border:0 !important; box-shadow:none !important;" in discord_sign_in
    and "text-decoration:none !important;" in discord_sign_in
    and "border-bottom:1px solid #70532c !important;" not in source,
)
expect(
    "Approved automatic ZIP stays bound to attachment and downloaded bytes through staged ESP and commit validation",
    'zipHasher.AppendData(buffer,0,count)' in source
    and 'zipHasher.GetHashAndReset()' in source
    and 'details[6] !== expectedAttachment' in mismatch
    and 'ZipSHA256: completion.ZipSHA256' in auto_download_ready
    and 'PendingExpansionOfficialPack := pending.OfficialPack' in patcher
    and 'pendingOfficialPack.ResumePending := true' in patcher
    and 'officialPack.ResumePending := false' in expansion_upload
    and 'ExpansionAutoImportStarting += 1' in patcher
    and 'ExpansionAutoImportStarting -= 1' in expansion_upload
    and 'if !deferred && !resumePending' in mismatch
    and 'PatchJob.OfficialPack := officialPack' in expansion_upload
    and " -ExpectedZipSHA256 " in expansion_upload
    and " -ExpectedEspCRC32 " in expansion_upload
    and in_order(expansion_worker, '$hasher.ComputeHash($archiveStream)', '$archiveStream.Position = 0', '[IO.Compression.ZipArchive]::new($archiveStream')
    and in_order(expansion_worker, '[ExpansionImportCrc32]::Compute($espStream)', '$approvedEspHash = [BitConverter]', '$hash -ne $approvedEspHash')
    and in_order(section_between(expansion_worker, "$script:ImportActivity = 'verifying installed files'", "    # Once the verified install is committed"), "$script:ImportActivity = 'verifying installed files'", 'AssertExpectedTarget $ConfigFile $expectedConfigHash', '$record.Completed = $true')
    and 'try {\n                AssertGameClosed\n                if ($item.Existed)' in expansion_worker
    and 'reject-substituted-zip' in expansion_fixture
    and 'reject-staged-esp-crc' in expansion_fixture
    and 'reject-unchanged-config-edit' in expansion_fixture
    and 'blocked-rollback-history' in expansion_fixture
    and 'wrong attachment denied' in diagnostic_fixture
    and 'invalid ZIP hash denied' in diagnostic_fixture,
)
expect(
    "Approved ZIP survives only while missing-Morrowind setup owns it",
    'DeferExpansionInstallForMissingMorrowind(package, autoApproved, officialPack)' in expansion_upload
    and 'PendingExpansionPackage := pending.Package' in patcher
    and 'SetTimer(ResumeDeferredExpansionInstall.Bind(pendingPackage, pendingApproved, pendingOfficialPack), -50)' in patcher
    and 'MorrowindPromptGui.PendingExpansionPackage = package' in mismatch
    and 'if !deferred && !resumePending' in mismatch
    and 'if prompt.HasOwnProp("PendingExpansionApproved")' in patcher,
)
expect(
    "Client identity and clickable controls use TES3MP and Windows pointer",
    '"Using the included TES3MP setup"' in settings_ui
    and '"Use Included TES3MP"' in settings_ui
    and 'Original TES3NP runtime' not in settings_ui
    and 'SetLauncherHandCursor()' in native_renderer
    and 'OnMessage(0x0020, HandleNativeClickableCursor)' in native_renderer
    and in_order(section_between(native_renderer, 'HandleNativeClickableCursor(wParam,', 'InitButtonPainter()'),
                 'DllCall("IsWindowEnabled", "Ptr", wParam)', 'DllCall("IsWindowVisible", "Ptr", wParam)',
                 'className = "Button" || className = "SysLink"',
                 'SetLauncherHandCursor()'),
)

# The seven second-PC regression reports must have explicit source-side
# guards. These do not replace a Windows build or live interactive testing.
expect(
    "Missing GOTY prompts recur after Not Now and are guarded against duplicates",
    "global MorrowindPromptGui := 0" in patcher
    and "CheckFirstRunMorrowind(resumeExpansion := false, pending := 0, *)" in patcher
    and "EnsureMorrowindForGameLaunch()" in patcher
    and "MorrowindPromptGui := prompt" in patcher
    and 'IniWrite("1", DataFile, "Install", "MorrowindPromptDismissed")' not in section_between(
        patcher, "DismissFirstRunMorrowind(prompt, *)", "\n}"),
)
expect(
    "Saved characters and new adventures require GOTY data before spawning TES3MP",
    session.count("if !EnsureMorrowindForGameLaunch()") == 3
    and in_order(
        session,
        "if !EnsureMorrowindForGameLaunch()",
        "StartProfileSession(profile, executable, false, false, -1, 0, 0, cacheExpectation, approval)",
    )
    and "FindMorrowindFolder(PatchConfigurationPath())" in patcher
    and "EnsureOpenMWConfiguration(DefaultOpenMWConfigurationPath(), found)" in patcher
    and "CheckFirstRunOpenMWConfiguration()" in launcher_smoke_tests,
)
expect(
    "Expansion Pack Enabled requires real nonempty ESP and current load-order entry",
    in_order(section_between(patcher, "ExpansionPackIsEnabled(", "RefreshExpansionPackToggle()"),
             "ExpansionPackInLoadOrder(config)",
             "ExpansionPackInstalled(FindMorrowindFolder(config), config)")
    and 'ExpansionPackIsEnabled(config) ? "Enabled" : "Unverified"' in patcher
    and "enable := !ExpansionPackInLoadOrder(cfg)" in patcher
    and "FileGetSize(esp) > 0" in patcher
    and "SHA256File(esp) = verifiedHash" in patcher
    and "CheckExpansionPackToggleState()" in launcher_smoke_tests,
)
expect(
    "Unfinished Discord recovery never suppresses a new game login",
    "ResetPendingExpansionPromptForNewLaunch()" in session
    and "SendLauncherChatCommand(11)" in mismatch
    and "case 11: CancelPendingExpansionPrompt(false); break;" in source,
)
expect(
    "Game client count tracks processes from launch and cancelled login discards its credentials",
    in_order(section_between(session, "DispatchTrackedGameProcess(session,", "\nGameSessionProcessIsLive("),
             "CountTES3NPGameClients() >= 4", 'DllCall("Kernel32\\CreateProcessW"',
             "TES3NPActiveGameHandles.Push(handle)", "session.ProcessHandle := handle",
             'DllCall("CloseHandle", "Ptr", thread)')
    and in_order(section_between(session, "\nClientTick()", "\nStartNewAdventure("),
                 'DispatchTrackedGameProcess(session, "--connect=" AppConfig.Server', 'session.Phase := "window"')
    and 'ProcessExist(Client.PID)' not in section_between(session, "\nClientTick()", "\nStartNewAdventure(")
    and 'GameProcessWaitState(handle) != "exited"' in session
    and 'if Client != session || !Client.Enabled || Client.HWND != hwnd' in session
    and '|| !GameSessionProcessIsLive(session)' in session
    and 'CheckTrackedGameDispatch()' in launcher_smoke_tests
    and 'ProcessClose(' not in section_between(mismatch, "HandleTES3MPPluginMismatch(session)\n{", "\nTES3MPAllowsExpansionAutoUpdate(")
    and 'Client.Profile := 0' in section_between(session, "StopClient(*)", "\nFindGameWindow(")
    and 'ReleaseTES3NPGameClients()' in bootstrap,
)
expect(
    "Generic opt-in macro session handoff preserves per-character recovery and fresh Online gate",
    'IniRead(macro.Folder "\\macro.ini", "Macro", "SessionProtocol", "") = "1"' in macro_menu_ui
    and '--tes3np-session-v1' in macro_menu_ui
    and 'AttachWaitingMacroSession(record, macroClaim)' in session
    and 'Crash Assist is disabled for this character.' in session
    and 'link.Serial != claim.Serial' in macro_menu_ui
    and 'ProcessCreationStamp(handle)' in session
    and 'Profile: profile.AutoReconnect ? profile : 0' in session
    and 'TES3NPRecoveryQueue[record] := record' in session
    and 'if Client.Enabled || !GameRecoveryServerOnline() || CountTES3NPGameClients() >= 4' in session
    and in_order(section_between(session, "if !ValidateManagedClientDispatch(session.Executable, session.CacheExpectation)",
                             'if result = "stale"'),
                 "ValidateManagedClientDispatch(session.Executable, session.CacheExpectation)",
                 'previous := Critical("On")', "CheckGameLaunchDispatchApproval(session)",
                 "DispatchTrackedGameProcess(session,")
    and 'return GameRecoveryServerOnline() ? "allow" : "park"' in session
    and 'GameLaunchApprovalCurrent(session.Approval)' in session
    and 'ApprovedGameLaunchProfile(session.Approval.Profile, Profiles)' in session
    and 'CheckGameLaunchApproval()' in launcher_smoke_tests
    and 'GameRecoveryStatusAllowsLaunch(1, 100, 45101)' in launcher_smoke_tests
    and 'ParseMacroSessionRequest("2|stop")' in launcher_smoke_tests
    and 'StopTrackedMacroProcess(macro.ProcessHandle)' in macro_menu_ui,
)

expect(
    "Optional native macro panels retain ordinary Run and isolated session protocol",
    'ReadNativeMacroPanelSpec(macro.Folder)' in macro_menu_ui
    and 'PanelProtocol", "") != "1"' in macro_menu_ui
    and 'panelArg := IsObject(panelSpec) ? " --tes3np-panel-v1" : ""' in macro_menu_ui
    and 'CreateGoldNativePrompt(owner, "tes3np - " spec.WindowTitle, spec.WindowWidth' in macro_menu_ui
    and 'AddThemedEdit(panel,' in macro_menu_ui
    and 'runCaption := IsObject(panelLink) ? "Open" : "Run"' in macro_menu_ui
    and 'CloseNativeMacroPanelForLink(link)' in macro_menu_ui
    and 'view.Ack < panel.Waiting' in macro_menu_ui
    and 'FileMove(path, link.Folder "\\panel-command.ini", true)' in macro_menu_ui
    and 'NativeMacroPanelText("bad" Chr(10) "value", 120)' in launcher_smoke_tests
    and 'CheckNativeMacroPanelProtocol()' in launcher_smoke_tests
    and 'MoveStyledButton(button, position.X, y + position.Y, position.Width, position.Height)' in macro_menu_ui
    and 'field.Kind = "ordered-choice"' in macro_menu_ui
    and 'ParseNativeMacroChoices(field, value)' in macro_menu_ui
    and 'ToggleNativeMacroChoiceValue(field, value, choice)' in macro_menu_ui
    and 'SetNativeMacroPanelFieldsEnabled(panel, false)' in macro_menu_ui
    and 'ToggleNativeMacroChoiceValue(field, value, "9") != value' in launcher_smoke_tests
    and 'NativeMacroChoiceGridPlan(field.Choices.Length, minWidth, buttonHeight, editWidth)' in macro_menu_ui
    and 'NativeMacroChoiceGridPlan(9, minWidth, 34)' in launcher_smoke_tests
    and 'intro := ReadNativeMacroPanelIntro(path)' in macro_menu_ui
    and 'y := AddNativeMacroPanelIntro(panel, spec.Intro, y, contentWidth)' in macro_menu_ui
    and 'AddGoldPromptCopy(panel, 28, y, contentWidth, 20, copy)' in macro_menu_ui
    and 'spec.Intro.Paragraphs.Length != 2' in launcher_smoke_tests
    and 'statusHeight := NativeMacroStatusHeight(status, initialStatus)' in macro_menu_ui
    and 'y += statusHeight + 12' in macro_menu_ui
    and 'UpdateNativeMacroPanelStatus(panel, view.Status)' in macro_menu_ui
    and 'NativeMacroPanelNeedsPresentation(panel, view)' in macro_menu_ui
    and 'NativeMacroPanelViewChanged(panel, view)' in macro_menu_ui
    and 'DllCall("GetForegroundWindow", "Ptr") != hwnd' in macro_menu_ui
    and in_order(section_between(macro_menu_ui, '\nPresentNativeMacroPanelView(panel, view)', '\nApplyNativeMacroPanelView(panel, view)'),
                 'CaptureInterfaceFrame(panel.Gui)', 'ApplyNativeMacroPanelView(panel, view)',
                 'PaintPreparedWindow(panel.Gui)', 'ReleaseCapturedInterfaceFrame(frame)')
    and 'PrepareNativeGoldCaption(editor.Feedback)' in macro_menu_ui
    and 'PrepareNativeGoldCaption(child.Feedback)' in macro_menu_ui
    and 'PrepareNativeGoldCaption(detail.Feedback)' in macro_menu_ui
    and 'SetNativeGoldCaption(panel.ListEditor.Feedback, NativeListV2ContentCopy(panel.ListEditor, "Applying", "Applying..."))' in macro_menu_ui
    and 'SetNativeGoldCaption(status, caption)' in macro_menu_ui
    and 'NativeGoldCaptionWindowProc(hwnd, message, wParam, lParam, subclassId, reference)' in native_renderer
    and 'CheckNativePanelPresentationChanges()' in launcher_smoke_tests
    and 'Buffered feedback did not use the dark prompt interior.' in launcher_smoke_tests
    and 'CheckNativeMacroStatusSpacing()' in launcher_smoke_tests
    and 'AddGoldPromptCopy(panel, 28, 22, contentWidth, 34, windowHeading)' in macro_menu_ui
    and 'ReadNativeMacroBody(folder, fields)' in macro_menu_ui
    and 'AddNativeMacroBody(panel, spec.BodySpec, heading, initialStatus, contentWidth, edits, pickers)' in macro_menu_ui
    and 'block.Centered' in macro_menu_ui
    and 'CheckNativeMacroBody()' in launcher_smoke_tests
    and 'CheckNativeFieldFreeContainer()' in launcher_smoke_tests
    and 'if sessionOptIn || panelOptIn' in macro_menu_ui
    and 'IdleOnly: panelOnly' in macro_menu_ui
    and '--tes3np-panel-only-v1' in macro_menu_ui
    and 'if !RegExMatch(count, "^[0-8]$")' in macro_menu_ui
    and 'panel.NativeMacroMinHeight := spec.MinHeight' in macro_menu_ui
    and 'if field.DetailSample != ""' in macro_menu_ui
    and 'y += height + 11' in macro_menu_ui
    and 'centerType != 1 || (leftType != 0 && leftType != 12)' in launcher_smoke_tests
    and 'AddGoldPromptCopyControl(fixtureGui, 8, 8, 184, 20, "Centered copy", true)' in launcher_smoke_tests
    and 'dynamic := AddGoldPromptText(fixtureGui' in launcher_smoke_tests
    and 'control := AddGoldPromptText(panel,' in macro_menu_ui
    and 'help := AddGoldPromptText(panel,' in macro_menu_ui
    and 'Get-Content -LiteralPath $macroCheckReceipt -Raw -Encoding UTF8' in windows_build
    and 'CheckNativeMacroCopyAlignment()' in launcher_smoke_tests
    and 'CheckMacroRegressionFixtures()' in launcher_smoke_tests
    and 'case "--check-macro-regressions":' in launcher_smoke_tests
    and 'case "--check-trainer-regressions":' in launcher_smoke_tests
    and '--check-trainer-regressions' in windows_build
    and "'Resource-free Trainer validation' 45000 -ShowOutput -RejectWarnings" in windows_build
    and "Native Trainer regressions" in windows_build
    and 'CheckNativeTrainerRegressionFixtures()' in launcher_smoke_tests
    and 'feedbackHeight := NativeMacroStatusHeight(feedback, "")' in macro_menu_ui
    and 'UpdateNativeMacroPanelFeedback(panel, caption)' in macro_menu_ui
    and 'view.Message = "Saved" ? "Settings saved"' in macro_menu_ui
    and 'action = "save" ? "Saving..."' in macro_menu_ui
    and 'if action != "event"' in macro_menu_ui
    and 'if button.Visible != !!spec.Visible' in macro_menu_ui
    and 'spec.Intro.Paragraphs.Length != 5' in launcher_smoke_tests
    and 'spec.FieldsHeading != "Settings"' in launcher_smoke_tests
    and 'AddNativeMacroPanelEdit(panel, y, height, field.Kind = "ordered-choice", contentWidth)' in macro_menu_ui
    and 'suffix := IniRead(path, section, "Suffix", "")' in macro_menu_ui
    and 'NativeMacroPanelText(suffix, 24)' in macro_menu_ui
    and 'height := AddNativeMacroFieldSuffix(panel, edit, field.Suffix)' in macro_menu_ui
    and 'timed.Value != "1440" || suffix.Text != "min / 0 = Off"' in launcher_smoke_tests
    and 'SetAccessibleTextFont(edit, "s14 Norm c382314", LauncherThemeFont())' in macro_menu_ui
    and 'MeasureAccessibleSingleLineText(edit, "Ag").Height + 10' in macro_menu_ui
    and 'if !CheckNativeMacroInputReadability()' in launcher_smoke_tests
    and 'SetAccessibleTextFont(fixtureGui, "s10 Norm", LauncherThemeFont())' in launcher_smoke_tests
    and 'NativeMacroSquareGridPlan(field.Choices.Length, Max(minWidth, buttonHeight), editWidth)' in macro_menu_ui
    and 'ButtonFaces[button.Hwnd].SquareSlot := true' in macro_menu_ui
    and 'spec.Fields[2].Choices[10] != "0"' in launcher_smoke_tests
    and 'ToggleNativeMacroChoiceValue(field, "", "0")' in launcher_smoke_tests
    and 'AddNativeMacroEventGrid(panel, field, &y, contentWidth)' in macro_menu_ui
    and 'ReadNativeMacroGridSpec(path, section, field)' in macro_menu_ui
    and 'ParseNativeMacroGridView(snapshot, field)' in macro_menu_ui
    and 'ParseNativeMacroPanelSnapshot(ReadNativeMacroPanelSnapshot(link.Folder' in macro_menu_ui
    and 'stream.RawRead(bytes, 8193)' in macro_menu_ui
    and 'CheckNativeMacroPanelSnapshotPublication(link, path)' in launcher_smoke_tests
    and 'SendNativeMacroPanelCommand.Bind("event", field.Id, id)' in macro_menu_ui
    and 'IniWrite(fieldId, path, "Command", "Field")' in macro_menu_ui
    and 'IniWrite(eventId, path, "Command", "Event")' in macro_menu_ui
    and 'panel.Pickers[id].State := gridState' in macro_menu_ui
    and 'CheckNativeMacroEventGrid()' in launcher_smoke_tests
    and 'ReadNativeMacroPanelActions(path, extra, !fields.Length)' in macro_menu_ui
    and 'NativeMacroPanelActionPlan(controls.Length, contentWidth, minWidth, buttonHeight, spec.LegacyActions, spec.ButtonLayout, spec.ButtonWidth)' in macro_menu_ui
    and 'DispatchNativeMacroPanelAction.Bind(actionSpec.Id)' in macro_menu_ui
    and 'SendNativeMacroPanelCommand("button", "", id)' in macro_menu_ui
    and 'panel.ActionButtons[eventId].Spec.Action != "command"' in macro_menu_ui
    and 'if action = "save" || action = "button"' in macro_menu_ui
    and 'CheckNativeMacroCustomActions()' in launcher_smoke_tests
    and 'CheckNativeMacroListProtocol()' in launcher_smoke_tests
    and 'RunMenuSmokeCase("Ordered list geometry and actions", () => CheckNativeMacroListWindow(),' in launcher_smoke_tests
    and 'ReadNativeMacroListEditorSpec(path, actionSpec.Items)' in macro_menu_ui
    and 'ParseNativeMacroListSnapshot(FileRead(path), spec, link.PanelSerial)' in macro_menu_ui
    and 'comctl32\\MakeDragList' in macro_menu_ui
    and 'NativeMacroListMove(items, from, index)' in macro_menu_ui
    and 'SendNativeMacroPanelCommand("list-save", "", "", editor.Lists)' in macro_menu_ui
    and 'CloseNativeMacroListEditor(NativeMacroPanel)' in macro_menu_ui
    and '"Update Extensions", UpdateInstalledMacros)' in macro_menu_ui
    and 'digest := SHA256File(A_LoopFileFullPath)' in macro_menu_ui
    and 'item.SourceChanged := baseline != snapshot.Text' in macro_menu_ui
    and 'RefreshMacroSourceChanges()' in macro_menu_ui
    and 'CheckMacroSourceRefresh()' in launcher_smoke_tests
    and 'spec.WindowWidth != 800' in launcher_smoke_tests
    and 'MacroQuickKeyRoute' not in macro_menu_ui
    and 'EditMacroQuickKeyPlan' not in macro_menu_ui
    and 'auto-potting' not in macro_menu_ui,
)

expect(
    "Native row grids support a bounded action strip for a single visible selected row",
    'rowActions := IniRead(path, section, "RowActions", "0")' in macro_menu_ui
    and '!RegExMatch(rowActions, "^[0-3]$")' in macro_menu_ui
    and 'ids.Push("action" A_Index)' in macro_menu_ui
    and 'if row.Selected && row.Visible' in macro_menu_ui
    and 'ActionRow: actionRow' in macro_menu_ui
    and 'grid.Height += actionHeight + 6' in macro_menu_ui
    and 'PositionNativeMacroRowActions(picker, state.ActionRow)' in macro_menu_ui
    and 'if selectedRow && A_Index > selectedRow' in macro_menu_ui
    and 'CheckNativeMacroRowActionProtocol()' in launcher_smoke_tests
    and 'CheckNativeMacroRowActionLayout()' in launcher_smoke_tests,
)

expect(
    "Row grids optionally present a validated page caption and navigation below the rows",
    'pagination := IniRead(path, section, "Pagination", "side")' in macro_menu_ui
    and 'field.PaginationBelow := pagination = "below"' in macro_menu_ui
    and 'pageCaption := NativeMacroPanelSnapshotValue(snapshot, root, "PageCaption", Chr(1))' in macro_menu_ui
    and 'if !NativeMacroPanelText(pageCaption, 32) || pageCaption = ""' in macro_menu_ui
    and 'PageCaption: pageCaption' in macro_menu_ui
    and 'PageLabel: pageLabel' in macro_menu_ui
    and 'old.PageCaption != state.PageCaption' in macro_menu_ui
    and 'SetNativeGoldCaption(picker.PageLabel, state.PageCaption)' in macro_menu_ui
    and 'view.PageCaption != "Page 2 / 3"' in launcher_smoke_tests
    and 'Min(ly, ry, py) <= lastY + lastH' in launcher_smoke_tests
    and 'PositionNativeMacroLowerPagination(picker, selectedRow, scale)' in macro_menu_ui
    and 'FooterCenterSingle := footerLayout = "center-single"' in macro_menu_ui
    and 'field.DetailGap := detailGap + 0' in macro_menu_ui
    and 'SetNativeGoldCaption(picker.DetailLabel, state.Detail)' in macro_menu_ui
    and 'Abs(2 * footerX + footerW - (2 * fx + fw)) > 3' in launcher_smoke_tests
    and 'reserve := selectedRow ? 0 : Max(0, layout.Height + layout.Gap - 28)' in macro_menu_ui
    and 'target := bottom + Max(1, Round((12 + reserve) * scale))' in macro_menu_ui
    and 'Abs(Min(ly, ry, py) - bottom - expectedGap) > 2 || footerY != fixedFooterY' in launcher_smoke_tests,
)

expect(
    "Optional native panel layouts are declared, bounded and acknowledgement-gated",
    'base.Layouts := variants' in macro_menu_ui
    and 'spec := spec.Layouts[layout]' in macro_menu_ui
    and 'if !spec.Layouts.Has(layout)' in macro_menu_ui
    and in_order(section_between(macro_menu_ui, '\nApplyNativeMacroPanelView(panel, view)', '\nSendNativeMacroPanelCommand('), 'if view.Ack < panel.Waiting', 'view.Layout != panel.Layout', 'OpenNativeMacroPanel(panel.Item, link)')
    and 'for field in spec.Fields' in macro_menu_ui
    and 'field.RowStyle := style = "rows"' in macro_menu_ui
    and 'listArg := NativeMacroListLaunchArguments(panelSpec)' in macro_menu_ui
    and 'NativeMacroListLaunchArguments(base)' in macro_menu_ui
    and 'NativeMacroListCapabilitiesEqual(editor, layout.ListEditor)' in macro_menu_ui
    and 'NativeMacroListLaunchArguments(spec) != expected' in launcher_smoke_tests
    and 'CheckNativeMacroPanelLayouts()' in launcher_smoke_tests,
)

expect(
    "Existing-session macro choices are extension-declared and lifetime-bound",
    'ReadNativeMacroExistingSpec(macro.Folder)' in macro_menu_ui
    and 'ExistingSessionProtocol' in macro_menu_ui
    and 'MacroExistingClaimAvailable(choice.Claim)' in macro_menu_ui
    and 'record.Birth = claim.Birth' in macro_menu_ui
    and 'ProcessCreationStamp(claim.Handle) = claim.Birth' in macro_menu_ui
    and 'FindGameWindow(claim.PID) = claim.HWND' in macro_menu_ui
    and 'record.Link := link' in macro_menu_ui
    and 'link.IdleOnly := true' in macro_menu_ui
    and 'request.Action = "arm" && !idleOnly' in macro_menu_ui
    and '--tes3np-existing-v1' in macro_menu_ui
    and 'CheckNativeMacroExistingChoices()' in launcher_smoke_tests
    and 'CharacterLabel: SubStr(profile.Name, 1, 100)' in session
    and 'if profile.AutoReconnect || IsObject(macroClaim)' not in session,
)

expect(
    "Direct-session observers rearm across terminal lifetimes and only claim unambiguous managed targets",
    'ContinuousAttach: !panelOnly && IsObject(existingSpec)' in macro_menu_ui
    and 'RearmDirectMacroSession(link)' in macro_menu_ui
    and 'TryAttachDirectMacroSession(link)' in macro_menu_ui
    and 'link.State != "Ended" && link.State != "Failed"' in macro_menu_ui
    and 'record.Link != link || record.State != link.State' in macro_menu_ui
    and 'link.FollowCharacter == characterKey' in macro_menu_ui
    and 'if IsObject(candidate)' in macro_menu_ui
    and 'MacroExistingClaimAvailable(candidate)' in macro_menu_ui
    and 'MacroWaitingForCharacter(other, record.CharacterKey)' in macro_menu_ui
    and 'GetWaitingMacroSession(profile.Name)' in session
    and 'CharacterKey: profile.Name' in session
    and 'CheckDirectMacroSessionLifecycle()' in launcher_smoke_tests,
)

expect(
    "Launcher restarts recover only protected, completed, exact-lifetime game session identities",
    'RestoreTrackedGameJournal()' in bootstrap
    and in_order(bootstrap, 'StopTrackedGameJournal()', 'StopGameRecovery()', 'ReleaseTES3NPGameClients()')
    and 'ProtectPassword(text)' in session
    and 'ParseGameJournal(ProtectPassword(encrypted, false))' in session
    and 'ReadGameSessionJournal(AppDataDirectory "\\game-sessions.v1")' in session
    and 'TryGameJournalLease(AppDataDirectory)' in session
    and 'GameSessionJournalEnabled || !GameSessionJournalLease || LauncherDataResetting' in session
    and in_order(section_between(session, "\nRestoreTrackedGameJournal()", "\nStopTrackedGameJournal()"),
                 "TryGameJournalLease(AppDataDirectory)", "ReadGameSessionJournal(",
                 "GameJournalOwnerExited(journal.OwnerPID, journal.OwnerBirth)",
                 "GameSessionJournalEnabled := true", "SaveTrackedGameJournal()")
    and 'CollectGameJournalEntries(TES3NPCrashRecovery, GameSessionJournalPending)' in session
    and 'entries.Length >= 4' in section_between(session, "\nCollectGameJournalEntries(", "\nGameJournalProcessMatches(")
    and 'CountTES3NPGameClients() >= 4' in section_between(session, "\nRestoreJournalGame(", "\nRefreshRestoredGameSessions(")
    and 'GameJournalOwnerExited(journal.OwnerPID, journal.OwnerBirth)' in session
    and 'GameJournalProcessMatches(entry, DllCall("GetProcessId", "Ptr", handle, "UInt"), stamp, image)' in session
    and 'pid = entry.PID && stamp = entry.Birth && image != ""' in session
    and 'StrLower(image) = StrLower(entry.Executable)' in session
    and 'SetTimer(RestoreTrackedGameJournal, -GameSessionJournalRetryMs)' in session
    and 'GameJournalProcessMatches(one, one.PID, one.Birth + 1, one.Executable)' in launcher_smoke_tests
    and 'GameJournalProfile(entry.CharacterKey, Profiles)' in session
    and 'record.AllowRecovery := entry.AllowRecovery && profile.AutoReconnect' in session
    and 'record.RestoredPending := !record.HWND' in session
    and 'if record.RestoredPending || record.RecoveryCause' in session
    and 'SetTimer(RefreshRestoredGameSessions, pending.Length || waitingWindow || GameSessionJournalDirty ? 1000 : 0)' in session
    and 'if !GameSessionJournalEnabled || LauncherDataResetting' in session
    and 'CheckTrackedGameJournal()' in launcher_smoke_tests
    and 'CheckGameJournalPreservation()' in launcher_smoke_tests,
)

expect(
    "Optional native macro overlays use bounded extension-defined controls and host-owned profile display",
    'ReadNativeMacroOverlaySpec(path)' in macro_menu_ui
    and 'ReadNativeMacroOverlayView(link, spec, record)' in macro_menu_ui
    and 'metadata["Birth"] + 0 != birth' in macro_menu_ui
    and 'ParseNativeMacroOverlaySnapshot(raw, spec, link.Serial, record.Birth)' in macro_menu_ui
    and 'AddNativeMacroOverlayKeyPair(window, block, view, record' in macro_menu_ui
    and 'ProcessCreationStamp(record.Handle) = record.Birth' in macro_menu_ui
    and 'GetCharacterLoginIconPath(record.CharacterSpecies, record.CharacterPortrait)' in macro_menu_ui
    and 'PositionGameLoginProgress(overlay.Window.Hwnd' in macro_menu_ui
    and 'DestroyNativeMacroOverlay(link)' in macro_menu_ui
    and 'CheckNativeMacroOverlayProtocol()' in launcher_smoke_tests
    and 'CharacterPortrait: NormalizeCustomPortraitFile' in session
    and 'Profile: profile.AutoReconnect ? profile : 0' in session
    and '"AutoFish"' not in macro_menu_ui,
)

expect(
    "Opt-in maintenance restart is graceful, exact-lifetime-bound and recovery-gated",
    'MaintenanceRestartProtocol' in macro_menu_ui
    and '--tes3np-maintenance-v1' in macro_menu_ui
    and 'RequestTrackedGameMaintenanceRestart(link, request.Birth)' in macro_menu_ui
    and 'record.Birth != birth' in session
    and 'ProcessCreationStamp(record.Handle) != birth' in session
    and 'PostMessageW", "Ptr", record.HWND, "UInt", 0x0010' in session
    and 'record.MaintenanceCloseUntil := A_TickCount + 15000' in session
    and 'record.RecoveryCause = "Maintenance"' in session
    and 'CheckNativeMacroMaintenanceProtocol()' in launcher_smoke_tests,
)
expect(
    "Active direct observers opt in to normal-exit recovery with revocable live intent",
    'ActiveRunRecoveryProtocol' in macro_menu_ui
    and '--tes3np-active-run-v1' in macro_menu_ui
    and 'MacroActiveRunLeaseValid(raw, DllCall("GetTickCount64", "UInt64"))' in macro_menu_ui
    and 'now - stamp <= 5000' in macro_menu_ui
    and 'GameObserverExitEligible(record, exitCode)' in session
    and '(exitCode = 0 || IsTES3MPConsoleCloseExit(exitCode)) && record.State = "Ready" && record.RecoveryCause = ""' in session
    and 'return exitCode = 0xC000013A' in session
    and 'IsTES3MPCrashExit(exitCode) || IsTES3MPConsoleCloseExit(exitCode)' in session
    and '!GameObserverLoginExitEligible(record, 0xC000013A, phase)' in launcher_smoke_tests
    and 'IsTES3MPCrashExit(0xC000013A)' in launcher_smoke_tests
    and 'record.RecoveryObserver := record.Link' in session
    and 'record.Link == record.RecoveryObserver && record.Link.Record == record' in session
    and 'if !GameObserverRecoveryAllowed(record) || !IsObject(RecoveryProfileForRecord(record))' in session
    and '!GameObserverRecoveryAllowed(record)' in section_between(session, '\nGameLaunchDispatchApproval(', '\nLaunchProfileIndex(')
    and 'CheckGameLaunchDispatchApproval(session)' in section_between(session, 'if !ValidateManagedClientDispatch(session.Executable, session.CacheExpectation)', 'if result = "stale"')
    and 'CheckActiveRunRecoveryProtocol()' in launcher_smoke_tests,
)
expect(
    "Macro overlays preserve the last matching view, paint replacements before retirement and track game movements",
    'link.OverlayViewKey = cacheKey' in macro_menu_ui
    and 'InitialView' in macro_menu_ui
    and 'window.BackColor := "18120B"' in macro_menu_ui
    and 'OnNativeMacroOverlayLocationChange(' in macro_menu_ui
    and 'TrackNativeMacroOverlay(link.Overlay, record.HWND)' in macro_menu_ui
    and 'PositionNativeMacroOverlay(candidate, record.HWND)' in macro_menu_ui
    and 'StopNativeMacroOverlayTracking(old)' in macro_menu_ui,
)

overlay_presentation = "\n".join((session_overlay_ui, section_between(
    legacy_macro_ui, "\nOnNativeMacroOverlayLocationChange(", "\nReadNativeListV2View(")))
expect(
    "Macro overlay visibility follows the associated game instead of keyboard focus",
    'NativeMacroOverlayWindowVisible(record.HWND)' in overlay_presentation
    and 'NativeMacroOverlayWindowVisible(hwnd)' in overlay_presentation
    and 'DllCall("IsIconic", "Ptr", hwnd)' in overlay_presentation
    and 'DllCall("IsWindowVisible", "Ptr", hwnd)' in overlay_presentation
    and 'DwmGetWindowAttribute' in overlay_presentation
    and 'WinActive(' not in overlay_presentation
    and 'NativeMacroOverlayForeground' not in macro_menu_ui
    and 'PositionGameLoginProgress(overlay.Window.Hwnd' in overlay_presentation
    and 'CheckNativeMacroOverlayStacking()' in launcher_smoke_tests,
)

login_progress = (ROOT / "src" / "ui" / "login-progress.ahk").read_text(encoding="utf-8-sig")
login_cleanup = section_between(login_progress, "UpdateGameLoginProgress(*)", "\n}")
session_stop = section_between(session, "StopClient(*)", "\nFindGameWindow(")
expect(
    "Aborted TES3MP login destroys its native overlay even if the visibility flag is stale",
    "DisposeGameLoginProgress()" in session_stop
    and "if !keepProgress" in session_stop
    and "LoginProgressMode = \"complete\" && A_TickCount < LoginProgressCloseAt" in session_stop
    and "if IsObject(LoginProgressGui)" in section_between(
        login_progress, "\nHideGameLoginProgress()\n{", "\n}")
    and 'DllCall("IsWindowVisible", "Ptr", hwnd)' in login_progress
    and 'DllCall("ShowWindow", "Ptr", hwnd, "Int", 0)' in login_progress
    and "if abandoned" in login_cleanup
    and "Client.PID && !ProcessExist(Client.PID)" in login_cleanup
    and "LoginProgressPid && !ProcessExist(LoginProgressPid)" in login_cleanup
    and "SetTimer(UpdateGameLoginProgress, 0)" in login_cleanup
    and "DisposeGameLoginProgress()" in login_cleanup,
)
expect(
    "Login overlay has a bounded presentation lifetime and independent completion dismiss",
    'LoginProgressGeneration += 1' in login_progress
    and 'LoginProgressHardDeadline := A_TickCount + Max(60000, expectedMs)' in login_progress
    and 'SetTimer(DismissCompletedLoginProgress.Bind(LoginProgressGeneration), -4100)' in login_progress
    and 'if generation != LoginProgressGeneration || LoginProgressMode != "complete"' in login_progress
    and 'DismissGameLoginProgress()' in section_between(
        login_progress, "DismissCompletedLoginProgress(generation)", "\n}")
    and 'A_TickCount >= LoginProgressHardDeadline' in login_cleanup
    and 'LogLauncherEvent("UI | Login progress exceeded its display deadline; game session unchanged.")' in login_cleanup
    and 'DllCall("RedrawWindow", "Ptr", LoginProgressGui.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)' in login_progress
    and 'ProcessClose(' not in login_cleanup,
)
login_card_fit = section_between(login_progress, "FitGameLoginProgress(area,", "GetGameLoginProgressWindow(hwnd)")
login_card_layout = section_between(login_progress, "GetGameLoginProgressLayout(hwnd, gameWindow)", "TranslateGameLoginProgress(layout, gameWindow)")
login_card_move = section_between(login_progress, "OnGameLoginProgressLocationChange(hook,", "GameLoginProgressFontSize(")
login_card_present = section_between(login_progress, "PresentGameLoginProgress(gameHwnd, layout)", "UpdateGameLoginProgress(*)")
login_card_position = section_between(login_progress, "PositionGameLoginProgress(cardHwnd,", "PresentGameLoginProgress(gameHwnd, layout)")
expect(
    "Game login progress retains its normal DPI layout when it fits and follows the visible TES3MP client",
    "Min(normalScale, area.Width / 960, area.Height / 132)" in login_card_fit
    and "Y: area.Y + area.Height - height - margin" in login_card_fit
    and 'WinGetClientPos(&x, &y, &width, &height, "ahk_id " hwnd)' in login_card_layout
    and 'DllCall("GetMonitorInfoW"' in login_card_layout
    and "A_ScreenDPI / 96, LoginProgressName)" in login_card_layout
    and "layout := GetGameLoginProgressLayout(hwnd, gameWindow)" in login_cleanup
    and "PresentGameLoginProgress(hwnd, layout)" in login_cleanup
    and "previous.ProgressScale != layout.Scale" in login_card_present
    and "DismissGameLoginProgress(" not in login_card_present
    and 'window.Show("Hide x" layout.X' in login_progress
    and in_order(login_card_present, "CreateGameLoginProgress(layout)", "RenderGameLoginProgress()",
                 'PositionGameLoginProgress(LoginProgressGui.Hwnd, gameHwnd, layout', "try previous.Destroy()")
    and 'RenderLauncherMapFrame(framePath, layout.Width, layout.Height, layout.Scale, 13, 0xFF18120B)' in login_progress
    and 'picture := window.Add("Picture", "x0 y0 w1 h1", seedPath)' in login_progress
    and 'window.ProgressFrame.Value := "*w0 *h0 HBITMAP:*" frame' in login_progress
    and 'window.ProgressFrame.Move(0, 0, layout.Width, layout.Height)' in login_progress
    and 'window.ProgressFrame := CreateGameLoginProgressPicture(window, framePath' in login_progress
    and 'picture := CreateGameLoginProgressPicture(window, framePath, cell.X' in login_progress
    and 'LoginProgressCompletion := CreateGameLoginProgressPicture(window, framePath' in login_progress
    and 'Login strip frame bitmap does not cover the planned window.' in launcher_smoke_tests
    and 'GameLoginProgressFill(index, stage, complete, elapsed, duration)' in login_progress
    and 'visualStage := GameLoginProgressVisualStage(stage)' in login_progress
    and 'return stage <= 2 ? 2 : 3' in login_progress
    and 'LoginProgressStage := 4' in login_progress
    and 'if index != stage || complete' in login_progress
    and 'SubStr(caption, 1, StrLen(caption) - 3)' in login_progress
    and 'Mod(Floor(Max(0, elapsed) / 350), 4)' in login_progress
    and 'LoginProgressCloseAt := LoginProgressStageStarted + 4000' in login_progress
    and 'return mode = "complete" && elapsed >= 2000' in login_progress
    and 'fill = 100 ? 0x003B6437 : 0x0034618A' in login_progress
    and 'GameLoginProgressCaption(index, row.Caption, stage, complete, elapsed)' in login_progress
    and 'finishFill := GameLoginProgressFill(4, stage, complete, elapsed, duration)' in login_progress
    and 'LoginProgressGui.ProgressFinishFill := finishFill' in login_progress
    and 'if stage = 4' in login_progress
    and 'GameLoginProgressVisualStage(1) != 2' in launcher_smoke_tests
    and 'GameLoginProgressFill(4, 4, false, 1000, 2000) != 50' in launcher_smoke_tests
    and 'LoginProgressGui.ProgressFinishFill != 100' in launcher_smoke_tests
    and 'portrait := p(68)' in login_progress
    and 'profileW := portrait + 3 * pad + nameW' in login_progress
    and 'GameLoginProgressFontSize(18, layout.Scale)' in login_progress
    and 'return ["Waiting For Game Client...", "Waiting For Username...", "Waiting For Password..."]' in login_progress
    and 'LoginProgressRows.Length != 3' in launcher_smoke_tests
    and 'if complete || index < stage' in login_progress
    and 'return Min(95, Max(0, Floor(100 * elapsedMs / Max(1, durationMs))))' in login_progress
    and 'fillWidth := Round(width * fill / 100)' in login_progress
    and 'NumPut("Int", fillWidth, rect, 8)' in login_progress
    and 'top := Max(0, Floor((height - textH) / 2))' in login_progress
    and '"UInt", 0x811)' in login_progress
    and 'LoginProgressGui.ProgressComplete := complete' in login_progress
    and 'Y: area.Y + area.Height - plan.Height - (base.X - area.X)' in login_progress
    and "CheckGameLoginProgressFit()" in launcher_smoke_tests,
)
expect(
    "The login card follows the visible TES3MP window in Z-order without depending on focus",
    in_order(login_card_position, 'DllCall("GetWindow", "Ptr", gameHwnd, "UInt", 3, "Ptr")',
             "flags := 0x0010 ; SWP_NOACTIVATE", "if above = cardHwnd && cardTopmost = gameTopmost",
             'DllCall("SetWindowPos", "Ptr", cardHwnd, "Ptr", above')
    and in_order(login_cleanup, 'DllCall("IsWindowVisible", "Ptr", hwnd)', 'DwmGetWindowAttribute',
                 "WinGetMinMax(target) = -1 || cloaked", "layout := GetGameLoginProgressLayout(hwnd, gameWindow)",
                 "PresentGameLoginProgress(hwnd, layout)")
    and "GetForegroundWindow" not in login_progress
    and "WinActive(" not in login_progress
    and "WinActivate(" not in login_progress,
)
expect(
    "The painted login card translates in response to its game's window movement and releases the event hook on dismissal",
    'DllCall("SetWinEventHook", "UInt", locationChange, "UInt", locationChange,' in login_progress
    and '"UInt", pid, "UInt", threadId, "UInt", 0, "Ptr") ; WINEVENT_OUTOFCONTEXT' in login_progress
    and "tracking.Hwnd != hwnd || objectId || childId" in login_card_move
    and "TranslateGameLoginProgress(previous, GetGameLoginProgressWindow(hwnd))" in login_card_move
    and "PositionGameLoginProgress(LoginProgressGui.Hwnd, hwnd, layout, false, true)" in login_card_move
    and "CreateGameLoginProgress(" not in login_card_move
    and "GameLoginProgressIsDragging(LoginProgressTracking, hwnd)" in login_cleanup
    and 'DllCall("UnhookWinEvent", "Ptr", tracking.Hook, "Int")' in login_progress
    and "StopGameLoginProgressTracking()" in section_between(login_progress, "\nDismissGameLoginProgress()", "\n}")
    and "CheckGameLoginCardMoveTracking(game, card, layout)" in launcher_smoke_tests,
)
font_update = section_between(
    display_settings, "\nApplyAccessibilityTextSize(suspendRedraw := true)\n{", "\nApplyEnhancedReadability()\n{"
)
launcher_button_font = section_between(
    display_settings, "\nApplyLauncherButtonFont(face, scale)\n{", "\nApplyAccessibilityTextSize("
)
expect(
    "The first menu button leaves the original Game Launcher heading outside its paint surface",
    'y414 w300 h34 Center BackgroundTrans", "Game Launcher"' in front_layout
    and 'AddLauncherButton(447 + (A_Index - 1) * 40, "", OpenCharacters, A_Index = 1 ? 10 : 0)' in front_layout
    and '(y - 11 + topPadding)' in controls
    and 'paintTop := height - visibleHeight' in native_renderer
    and '"Int", visibleHeight, "Ptr", dc, "Int", 0, "Int", paintTop' in native_renderer,
)
expect(
    "Display text changes never restore unscaled themed-button geometry",
    "size := AccessibilityFontSize(10)" in launcher_button_font
    and "scale := LauncherScale / 100" in font_update
    and 'Max(5, Round(size * scale))' in launcher_button_font
    and "ApplyLauncherButtonFont(face, scale)" in font_update
    and "ApplyLauncherButtonFont(face, scale)" in launcher_layout
    and "ReflowLauncherAccessibleEdgeControls(scale)" in font_update
    and "ReflowLauncherAccessibleEdgeControls(scale)" in launcher_layout
    and "MeasureLauncherChatCaption(LauncherChatToggle, scale)" in launcher_layout
    and "AccessibleEdgeRects" in launcher_layout
    and "face.Control.Move(" not in font_update,
)
# Interface Text is a single native font preference, not a button-only
# feature. These files own every text-bearing native menu/edit/status surface.
# Fail on future raw SetFont calls so newly added dialogs cannot accidentally
# ignore the accessibility choice.
native_font_paths = [
    "src/ui/bug-report.ahk",
    "src/ui/characters.ahk",
    "src/ui/front-page.ahk",
    "src/ui/login-progress.ahk",
    "src/ui/macros.ahk",
    "src/ui/ordered-list.ahk",
    "src/ui/list-controls.ahk",
    "src/ui/session-overlay.ahk",
    "src/ui/patcher.ahk",
    "src/ui/update-dialogs.ahk",
    "src/ui/update-notes.ahk",
    "src/ui/controls.ahk",
    "src/ui/loading.ahk",
    "src/ui/v016-refinements.ahk",
    "src/game/expansion-mismatch.ahk",
]
for native_path in native_font_paths:
    native_content = (ROOT / native_path).read_text(encoding="utf-8-sig")
    native_code = "\n".join(line for line in native_content.splitlines()
                            if not line.lstrip().startswith(";"))
    expect(
        f"Interface Text controls native font sizes in {native_path}",
        "SetAccessibleTextFont(" in native_code
        and not re.search(r"\b\w+(?:\.\w+)*\.SetFont\(", native_code),
    )
expect(
    "Interface Text covers main launcher copy, Settings, footer and cached character fonts",
    "AccessibilityFontMultiplier(preference := unset)" in display_settings
    and "SetAccessibleTextFont(target, options, fontName := unset)" in display_settings
    and "AccessibilityFontSize(matched[2] + 0)" in display_settings
    and 'face.HasOwnProp("IsInfo")' in font_update
    and 'AccessibilityFontSize(19) * scale' in font_update
    and "ScaleLauncherVersionLabel(scale)" in font_update
    and 'AccessibilityFontSize(12) * scale' in update_check
    and 'AccessibilityFontSize(20) * scale' in update_check
    and 'AccessibilityFontSize(10) * scale' in launcher_layout
    and 'AccessibilityFontSize(19) * scale' in launcher_layout
    and "RefreshCachedBookTextPreference(CharacterPage)" in (ROOT / "src/ui/characters.ahk").read_text(encoding="utf-8-sig")
    and "RefreshCachedBookTextPreference(book)" in (ROOT / "src/ui/windows.ahk").read_text(encoding="utf-8-sig")
    and "CheckInterfaceTextAccessibility()" in launcher_smoke_tests,
)
status_font = section_between(
    display_settings, "\nApplyLauncherStatusFont(scale)\n{", "\nApplyLauncherButtonFont("
)
expect(
    "Server status uses shared Morrowind typography through startup, scaling and Interface Text changes",
    'SetAccessibleTextFont(LauncherGui, "s" LauncherServerStatusFontSize " Bold cD5D5D5", LauncherMorrowindFont)' in front_layout
    and 'global LauncherServerStatusFontSize := 16' in embedded_chat
    and 'AccessibilityFontSize(LauncherServerStatusFontSize) * scale' in status_font
    and '" Bold c" LauncherServerStatusColor(LauncherServerStatus), LauncherMorrowindFont)' in status_font
    and 'ApplyLauncherStatusFont(scale)' in launcher_layout
    and 'ApplyLauncherStatusFont(scale)' in font_update,
)
discord_sign_out = section_between(source, "async Task SignOutDiscord()", "\n}")
expect(
    "Discord sign-out retains its menu callback and traces command delivery and guarded logout phases",
    'static dropdown := 0' in embedded_chat
    and 'dropdown.Add("Sign out", (*) => SendLauncherDiscordAccountCommand(17))' in embedded_chat
    and 'DISCORD | Sign-out selected.' in embedded_chat
    and 'DISCORD | Sign-out command ' in embedded_chat
    and in_order(discord_sign_out, 'Sign-out command received.', 'Sign-out ignored;',
        'try', 'SetDiscordAccountStatus(DiscordAccountStatus.SigningOut);',
        'PublishDiscordAccount();', 'ResetServerUpdates();', 'core.Navigate(blank);',
        'ClearBrowsingDataAsync(', 'SetDiscordAccountStatus(DiscordAccountStatus.SignedOut);',
        'Sign-out completed.', 'catch (Exception ex)', 'Discord sign-out: '),
)
status_probe = (chat_root / "GameChatWindow.ServerStatus.cs").read_text(encoding="utf-8-sig")
status_receive = section_between(embedded_chat, "\nReceiveLauncherServerStatus(", "\nCheckLauncherServerStatus(")
status_expiry = section_between(embedded_chat, "\nCheckLauncherServerStatus(", "\nLauncherServerStatusColor(")
expect(
    "Server status starts verifying, retains validated IPC and expires to Unknown",
    'global LauncherServerStatus := 3' in embedded_chat
    and '"Verifying Server Status..."' in front_layout
    and 'LauncherServerStatusStarted := A_TickCount' in embedded_chat
    and 'status < 0 || status > 2 || !IsLauncherDiscordMessage(sender, hwnd)' in status_receive
    and 'LauncherServerStatus = 3' in status_expiry
    and 'A_TickCount - LauncherServerStatusStarted >= 60000' in status_expiry
    and 'A_TickCount - LauncherServerStatusSeen > 45000' in status_expiry
    and 'SetLauncherServerStatus(0)' in status_expiry
    and 'status = 1 ? "Server Online!" : status = 2 ? "Server Offline" : "Server Status Unknown"' in embedded_chat
    and 'PostMessage(owner, ServerStatusMessage, new IntPtr((int)status), Handle);' in status_probe
    and 'confirm == urlJson ? status : ServerStatusState.Unknown' in status_probe,
)
expect(
    "Server status polls continuously, prioritizes valid Discord images, then tries public wiki before Unknown",
    'watch.Tick += (_, _) => _ = RefreshServerStatus();' in chat_window
    and 'ServerStatusPollInterval = TimeSpan.FromSeconds(10)' in status_probe
    and 'readingServerStatus || DateTime.UtcNow < nextServerStatusCheck' in status_probe
    and 'nextServerStatusCheck = DateTime.UtcNow + ServerStatusPollInterval;' in status_probe
    and 'ResolveServerStatus(useDiscord, ReadDiscordServerStatus, ReadWikiServerStatus)' in status_probe
    and 'bool useDiscord = ServerStatusAuthenticated && discordEnvironment != null;' in status_probe
    and 'if (revision == serverStatusRevision)' in status_probe
    and 'serverStatusRevision++;' in status_probe
    and 'signedOutDiscordCalls != 0' in status_probe
    and 'if (useDiscord)' in status_probe
    and 'serverStatusSourceDeadline = DateTime.UtcNow.AddSeconds(45)' in status_probe
    and 'PublishServerStatus(result.Status, result.Source);' in status_probe
    and status_probe.count('PublishServerStatus(') == 2
    and in_order(status_probe, 'try { status = await discord(); }',
        'if (status != ServerStatusState.Unknown) return (status, "Discord");', 'try { status = await wiki(); }')
    and '(MatchOnlineStatusImage(bitmap) || MatchChristmasOnlineStatusImage(bitmap))' in status_probe
    and '? ServerStatusState.Online : ServerStatusState.Offline;' in status_probe
    and 'StatusMaskSimilarity(bitmap, word, ChristmasOnlineMask, 32, IsStatusGreen) >= 0.80' in status_probe
    and 'ChristmasBlueMask, 25, IsStatusBlue) >= 0.85' in status_probe
    and 'MatchOnlineStatusImage(christmas) || ClassifyServerStatusImage(christmas) != ServerStatusState.Online' in status_probe
    and 'graphics.FillRectangle(Brushes.Lime, word);' in status_probe
    and 'PaintStatusMask(graphics, word, ChristmasOnlineMask, Brushes.Red);' in status_probe
    and 'validateImageData: true' in status_probe
    and 'statusImageHttp.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, timeout.Token)' in status_probe
    and 'Task.FromException<ServerStatusState>' in status_probe
    and 'IsStatusImageUri(url, out var uri)' in status_probe
    and 'https://wiki.nerevarineprophecies.com/Main_Page' in status_probe
    and 'AllowAutoRedirect = false, UseCookies = false' in status_probe
    and 'NoCache = true, NoStore = true' in status_probe
    and 'ParseWikiServerStatus(' in status_probe
    and 'result != ServerStatusState.Unknown && result != current' in status_probe
    and 'CheckServerStatusCoverage()' in source
    and '--check-server-status' in source
    and "'--check-server-status'" in windows_build,
)
restart_notice = (chat_root / "GameChatWindow.RestartNotice.cs").read_text(encoding="utf-8-sig")
expect(
    "Scheduled restart notices require bot provenance, source timestamps and shared announcement presentation",
    'verifiedRestartAuthor:!!verifiedRestartAuthor' in feed_extractor
    and 'const verifiedRestartAuthor = user ? isYagrum :' in feed_extractor
    and 'VerifiedRestartAuthor = element.TryGetProperty("verifiedRestartAuthor"' in source
    and 'if (!row.VerifiedRestartAuthor) return;' in restart_notice
    and 'RegisterRestartEvent(row);' in source
    and 'DetectLatestRestartNotice();' in happy_hour
    and 'VerifiedRestartEvent = verifiedRestartEventIds.Contains(e.Key)' in source
    and 'var sent = DiscordTimestamp(id);' in restart_notice
    and 'id <= LastEventId' in restart_notice
    and 'restartNotice.BannerActive ? "SERVER RESTART" : "HAPPY HOUR ACTIVE"' in happy_hour_banner
    and 'HappyHourBannerTime(restartNotice.Deadline)' in happy_hour_banner
    and 'RestartSourceWindowCovered(happyHourSearchOldestId)' in chat_history
    and 'watch.Tick += (_, _) => MaintainRestartNotice();' in chat_window
    and '(status, source) = restartNotice.ResolveStatus(status, source, DateTimeOffset.UtcNow);' in status_probe
    and 'IsOffline(now) ? (ServerStatusState.Offline, "Game Chat restart") : (status, source)' in restart_notice
    and 'tracker.ResolveStatus(probe, "Discord", now)' in restart_notice
    and 'PublishServerStatus(ServerStatusState.Online, "Game Chat reboot");' in restart_notice
    and 'nextRestartStatusHeartbeat = now.AddSeconds(10);' in restart_notice
    and 'CheckRestartNoticeCoverage()' in source
    and "'--check-restart-notices'" in windows_build,
)
expect(
    "Verified reboot confirmation holds only the shared presentation for 30 seconds",
    'RecoveryBannerDuration = TimeSpan.FromSeconds(30)' in restart_notice
    and 'public bool BannerActive => Active || RecoveryPending;' in restart_notice
    and 'recovered && sent >= now - RecoveryBannerDuration' in restart_notice
    and 'RecoveryUntil = now + RecoveryBannerDuration;' in restart_notice
    and 'if (restartNotice.ExpireRecovery(now))' in restart_notice
    and 'if (!restartNotice.BannerActive) return;' in restart_notice
    and 'restartNotice.RecoveryPending ? "Server was just rebooted"' in happy_hour_banner
    and 'happyHourBannerClockText = restartNotice.RecoveryPending ? ""' in happy_hour_banner
    and 'tracker.ExpireRecovery(confirmedAt.AddSeconds(30))' in restart_notice
    and 'tracker.ResolveStatus(probe, "Discord", confirmedAt.AddSeconds(29))' in restart_notice
    and 'if (restartNotice.BannerActive) SyncAnnouncementFace(false);' in happy_hour_banner,
)
theme_heading_sources = [
    "src/ui/update-dialogs.ahk", "src/ui/update-notes.ahk", "src/ui/patcher.ahk",
    "src/ui/login-progress.ahk", "src/ui/loading.ahk", "src/game/expansion-mismatch.ahk",
]
expect(
    "Native themed headings use the resolved shared font, not hardcoded Georgia",
    all('LauncherThemeFont()' in (ROOT / p).read_text(encoding="utf-8-sig")
        and '"Georgia"' not in (ROOT / p).read_text(encoding="utf-8-sig")
        for p in theme_heading_sources)
    and 'return LauncherMorrowindFont' in settings_ui
    and 'LauncherThemeFont()' in diagnostic_fixture
    and 'MismatchFixtureDisallow("theme font resolution")' in diagnostic_fixture
    and 'return LauncherThemeFont()' in
        (ROOT / "src" / "ui" / "update-notes.ahk").read_text(encoding="utf-8-sig")
    and 'SetAccessibleTextFont(menu, "s17 Bold cC5A45C", LauncherThemeFont())' in settings_ui
    and 'SetAccessibleTextFont(options, "s15 Bold cC5A45C", LauncherThemeFont())' in settings_ui,
)
expect(
    "All native launcher-owned text uses Mystic Cards rather than outdated normal-text font families",
    all(not re.search(r'"(?:Segoe UI|Palatino Linotype)"', p.read_text(encoding="utf-8-sig"))
        for p in (ROOT / "src").rglob("*.ahk"))
    and 'SetAccessibleTextFont(LauncherGui, "s10 Bold", LauncherThemeFont())' in
        (ROOT / "src/ui/controls.ahk").read_text(encoding="utf-8-sig")
    and 'LauncherThemeFont()' in launcher_smoke_tests,
)
theme_probe = section_between(launcher_smoke_tests, "\nLauncherCheckUsesThemeFont(args)\n{", "\nRunLauncherChecks(args)")
theme_dispatch = section_between(launcher_smoke_tests, "\nRunLauncherChecks(args)\n{", "\nCheckCategorizedUpdateNotes()")
expect(
    "Font smoke probes initialize resources before loading fonts and keep compiled non-UI checks resource-free",
    '(!A_IsCompiled && args[1] = "--check")' in theme_probe
    and all(flag in theme_probe for flag in [
        "-expansion-window", "-page-compositor", "-cached-character-return",
        "-owned-menu-scaling", "-trainer-gui", "-extension-review-input", "-game-login-card"])
    and "-expansion-ui" not in theme_probe.split("return (!A_IsCompiled", 1)[-1]
    and in_order(theme_dispatch, "if LauncherCheckUsesThemeFont(args)", "InitializeLauncherMorrowindFont()")
    and "if LauncherCheckUsesThemeFont(A_Args)\n    PrepareBundledResources(true)\nRunLauncherChecks(A_Args)" in windows_build,
)
list_data_probe = section_between(launcher_smoke_tests, "\nCheckNativeMacroListProtocol()\n{", "\nCheckNativeMacroListWindow()")
list_window_probe = section_between(launcher_smoke_tests, "\nCheckNativeMacroListWindow()\n{", "\nCheckNativeMacroCustomActions()")
macro_data_dispatch = section_between(launcher_smoke_tests, "\nCheckMacroRegressionFixtures()\n{", "\nCheckCrashRecoveryProfiles()")
native_menu_dispatch = section_between(launcher_smoke_tests, "\nCheckOwnedMenuScaling()\n{", "\nNativeInterfaceFontHeight(")
expect(
    "Native smoke runner groups hidden fixtures before real desktop presentation without dropping checks",
    in_order(native_menu_dispatch, 'LauncherGui.Show("Hide x" ox',
             'PHASE | Hidden native controls and memory rendering',
             'CheckLauncherFaceReuse()', 'CheckCharacterBookFaceReuse()', 'CheckPlayTogetherInfoCardFit()',
             'CheckInterfaceTextAccessibility()', 'CheckLiveControlPresentation()',
             'CheckNativePanelPresentationChanges()', 'CheckUpdateNoteCallbackLifetime()',
             'CheckNativeMacroListWindow()', 'Hidden menu fixture phase exposed the placement windows.',
             'PHASE | Native window geometry', 'LauncherGui.Show("NA")', 'child.Show("NA")',
             'PHASE | Real desktop and modal regression', 'CheckLauncherMapShell()',
             'CheckDisplaySettingsAndReleaseNotes()', 'LauncherGui.Hide()', 'CheckNativeListV2Window()')
    and 'if !action.Call()' in launcher_smoke_tests
    and 'throw Error(failure)' in launcher_smoke_tests
    and 'throw err' in launcher_smoke_tests
    and in_order(section_between(launcher_smoke_tests, "\nCheckDisplaySettingsAndReleaseNotes()\n{", "\nCheckUpdatePreviewMetadataLayout("),
                 'CheckDestroyedInterfaceUpdateTarget()', 'CheckPreparedNativePromptPresentation()',
                 'CheckLauncherRestorePresentation()', 'CheckExtremeDisplayFrameCoverage()'),
)
expect(
    "Compiled launcher and chat desktop regression tests run together before verified packaging",
    in_order(windows_build, "Step 'Publishing Game Chat'", "'--check-restart-notices'",
             "'--check-server-status'", "'--check-map-policy'", "Step 'Desktop regression phase:",
             "'Compiled menu smoke test'", "'--check-chat-owner-visibility'", "'--check-chat-placement'",
             "Step 'Desktop regression phase completed.'", "Step 'Packaging standalone executable'",
             "Step 'Validating final downloadable Windows ZIP'")
    and 'throw "Compiled menu smoke test failed with code $menuCode."' in windows_build
    and "Save-RegressionReport" in windows_build
    and "regression-summary.txt" in windows_build
    and "PROCESS | $Label | $result | $elapsed ms" in windows_build,
)
local_development_build = (ROOT / "scripts" / "build-local-development.ps1").read_text(encoding="utf-8-sig")
local_build_batch = (ROOT / "Build tes3np.bat").read_text(encoding="utf-8-sig")
expect(
    "Automated development builds do not pause on success or failure and still enforce install verification",
    'call "Build tes3np.bat" /noninteractive' in local_development_build
    and local_build_batch.count('if /i not "%~1"=="/noninteractive" pause') == 2
    and in_order(local_development_build, 'call "Build tes3np.bat" /noninteractive',
                 "if ($LASTEXITCODE -ne 0)", "python scripts/check-windows-package.py",
                 "PASS: Fresh development launcher and Trainer worker installation verified.", "if (!$NoLaunch)"),
)
expect(
    "Ordered list data checks stay resource-free; themed editor smoke runs after resource initialization",
    'CheckNativeMacroListProtocol()' in macro_data_dispatch
    and 'CheckNativeMacroListWindow()' not in macro_data_dispatch
    and 'ParseNativeMacroListSnapshot(' in list_data_probe
    and 'NativeMacroListMove(' in list_data_probe
    and not any(token in list_data_probe for token in ['Gui(', 'InitButtonPainter(', 'AddNativeMacroListEditorContent('])
    and 'CheckNativeMacroListWindow()' in native_menu_dispatch
    and in_order(list_window_probe, 'InitButtonPainter()', 'AddNativeMacroListEditorContent(', 'AttachNativeMacroListDrag(')
    and 'NativeMacroListAction(editor, "down")' in list_window_probe
    and 'NativeMacroListAction(editor, "expand")' in list_window_probe
    and 'NativeMacroListAction(editor, "add")' in list_window_probe,
)
v2_data_probe = section_between(launcher_smoke_tests, "\nCheckNativeListV2Data()\n{", "\nCheckNativeListV2Window()")
expect(
    "List instance protocol uses separate bounded transport and resource-aware native tests",
    'CheckNativeListV2Data()' in macro_data_dispatch
    and 'CheckNativeListV2Window()' not in macro_data_dispatch
    and 'ListV2ParseView(' in v2_data_probe
    and 'ListV2ParseCommand(' in v2_data_probe
    and not any(token in v2_data_probe for token in ['Gui(', 'InitButtonPainter(', 'NativeListV2Content('])
    and 'CheckNativeListV2Window()' in native_menu_dispatch
    and '--tes3np-list-editor-v2' in macro_menu_ui
    and 'ListV2CommandText(serial, listValues)' in macro_menu_ui
    and 'FileGetSize(path) > 8192' in macro_menu_ui
    and 'PaintNativeListV2(wParam, lParam)' in macro_menu_ui
    and 'PaintNativeListV2(wParam, lParam)' not in native_renderer
    and 'CallbackCreate(NativeListV2ParentDrawProc, "Fast", 6)' in macro_menu_ui
    and 'NativeListV2PaintProbe(editor, editor.Rows' in launcher_smoke_tests
    and 'CheckNativeListV2Paint(editor)' in launcher_smoke_tests,
)
v2_open = section_between(legacy_macro_ui, "\nOpenNativeListV2Editor(panel)\n{", "\nLegacyExtensionsRetired()")
expect(
    "List instance popup completes geometry and row population before reveal",
    in_order(v2_open, 'ScaleOwnedMenuContent(popup, scale)', 'NativeListV2SetItemHeights(editor)',
             'NativeListV2RefreshAll(editor)', 'ShowGoldNativePrompt(popup, scale)'),
)
expect(
    "Modern list descriptive copy is optional extension metadata, not Character Trainer text",
    'IniRead(path, "ListEditor", "Description", "")' in macro_menu_ui
    and 'IniRead(path, "ListEditor", "ShortcutDescription", "")' in macro_menu_ui
    and 'IniRead(path, "ListEditor", "List" A_Index "Description", "")' in macro_menu_ui
    and 'spec.ListDescriptions[index]' in macro_menu_ui
    and 'AddNativeBalancedCopy(popup, 28, y, width, spec.Description, editor.FramedControls)' in macro_menu_ui
    and 'AddNativeBalancedCopy(popup, 28, y, width, spec.ShortcutDescription, editor.FramedControls)' in macro_menu_ui
    and 'IniRead(path, "ListEditor", "ShortcutDescription2", "")' in macro_menu_ui
    and 'AddNativeBalancedCopy(popup, 28, y, width, spec.ShortcutDescription2, editor.FramedControls)' in macro_menu_ui
    and 'Actions are customizable automation blocks' not in macro_menu_ui
    and 'Press F8 to toggle the repeating actions' not in macro_menu_ui
    and 'Example overview supplied by the extension.' in launcher_smoke_tests
    and 'Example list help' in launcher_smoke_tests,
)
expect(
    "Opt-in modern list content definitions are macro-owned and validated",
    'ReadNativeListContentSpec(path)' in macro_menu_ui
    and 'spec.Content.Actions' in macro_menu_ui
    and 'spec.Content.Footer' in macro_menu_ui
    and 'spec.Content.FocusCaption' in macro_menu_ui
    and 'spec.Content.WideWidth' in macro_menu_ui
    and 'content.ColumnThreshold' in macro_menu_ui
    and 'ContentVersion' in launcher_smoke_tests
    and 'editor.Buttons["add"].Text != "Insert"' in launcher_smoke_tests
    and '["add,add", "execute", "add,unknown"]' in launcher_smoke_tests,
)
property_content = section_between(legacy_macro_ui, "\nReadNativeListPropertyContent(path)\n{", "\nReadNativeListComposition(")
property_dialog = section_between(macro_menu_ui, "\nOpenNativeListV2Property(editor, mode, index, row, requiredValueOnly := false)\n{", "\nCloseNativeListV2Property(")
expect(
    "Optional versioned event property content is package-defined and uses only validated native actions",
    'RegExMatch(IniRead(bodyPath)' in macro_menu_ui
    and 'listEditor.PropertyContent := propertyContent' in macro_menu_ui
    and 'FileGetSize(path) > 16384' in macro_menu_ui
    and 'IniRead(path, section, "Version", "") != "1"' in property_content
    and 'NativeMacroPanelText(value, limit)' in property_content
    and 'keys.Length != group[2].Length' in property_content
    and 'if !allowed || seen.Has(key)' in property_content
    and 'editor.Spec.PropertyContent : NativeListV2DefaultPropertyContent()' in property_dialog
    and 'copy["Title"]' in property_dialog
    and 'NativeListV2PropertyButtons(content, content.RouteOrder' in property_dialog
    and 'NativeListV2PropertyButtons(content, content.FooterOrder)' in property_dialog
    and 'child.Content.Copy["NameLabel"]' in macro_menu_ui
    and 'child.Buttons["ok"].Text != "Keep item"' in launcher_smoke_tests
    and 'child.Buttons["ok"].Text != "Apply event"' in launcher_smoke_tests
    and 'route-up,route-down,execute' in launcher_smoke_tests,
)
modal_composition = section_between(legacy_macro_ui, "\nReadNativeListComposition(path)\n{", "\nReadNativeMacroBodyLayout(")
expect(
    "List and nested property composition is package-owned with bounded blocks and native action IDs",
    'listEditor.Composition := composition' in macro_menu_ui
    and 'IniRead(path, section, "Version", "") != "1"' in modal_composition
    and 'declared.Length != allowed.Length' in modal_composition
    and 'if !found || seen.Has(token)' in modal_composition
    and 'seen["lists"] > seen["choice"]' in modal_composition
    and 'for block in composition.ListOrder' in macro_menu_ui
    and 'for block in composition.PropertyOrder' in property_dialog
    and 'for block in composition.DetailOrder' in macro_menu_ui
    and 'NativeListV2DetailButtons(composition, composition.DetailFooter, timing)' in macro_menu_ui
    and 'editor.RowActions := composition.RowActions' in macro_menu_ui
    and 'Action: editor.RowActions[x >= right - lane ? 2 : 1]' in macro_menu_ui
    and 'detail.Buttons["ok"].Text != "Keep value"' in launcher_smoke_tests
    and 'detail.Feedback.Text != "Check the value."' in launcher_smoke_tests
    and 'edit,execute' in launcher_smoke_tests
    and 'editY + editH > addY' in launcher_smoke_tests,
)
v1_close = section_between(macro_menu_ui, "\nCloseNativeMacroListEditor(panel, *)\n{", "\nReadNativeMacroPanelSpec(folder)")
v2_close = section_between(macro_menu_ui, "\nCloseNativeListV2Editor(editor)\n{", "\nOpenNativeListV2Property(")
expect(
    "Modern native list views select independent targets without altering action data or wire format",
    'NativeListV2LayoutPlan(spec.Names.Length, width)' in macro_menu_ui
    and 'modern := spec.Names.Length <= 2' in macro_menu_ui
    and 'NativeListV2SelectList(editor, entry.ListIndex)' in macro_menu_ui
    and 'editor.ListLabels[entry.ListIndex]' in macro_menu_ui
    and 'NativeListV2RefreshAll(editor)' in macro_menu_ui
    and 'IniWrite(boundValue, path, "Values", spec.ListEditor.BoundField.Id)' in macro_menu_ui
    and 'panel.Edits[id].Value := view.Values[id]' in macro_menu_ui
    and 'CheckNativeListV2LayoutVariants()' in launcher_smoke_tests
    and 'Two native lists must have distinct side-by-side geometry.' in launcher_smoke_tests,
)
expect(
    "Modern Action List refinements preserve shared data and native scrollbar input",
    'NativeListV2MoveAcross(editor, source, from, id, hit.List, hit.Insert)' in macro_menu_ui
    and 'ListV2CommandText(999999999, listsDraft)' in macro_menu_ui
    and 'NativeListV2DrawCarets(dc, markX' in macro_menu_ui
    and 'NativeListV2FocusLabels(editor)' in macro_menu_ui
    and 'Drag actions to reorder them or move them between lists.' in macro_menu_ui
    and 'AddNativeBalancedCopy(popup, 28, y, lowerWidth, field.Description, !modern)' in macro_menu_ui
    and 'PaintNativeGoldScrollBar(' not in macro_menu_ui
    and 'GetWindowDC' not in section_between(macro_menu_ui, '\nNativeListV2SubclassProc(', '\nNativeListV2HandleMessage(')
    and 'NativeListScrollCreate(editor, rows' in macro_menu_ui
    and '-0x200000 -0x100000 Background241C12' in macro_menu_ui
    and 'StartUpdateNotesDrag(bar.Drag.PanelHwnd, bar.Thumb.Hwnd, bar.Track.Hwnd' in macro_menu_ui
    and 'JumpMissedUpdateList(bar.Page, bar.Track, bar.Refresh)' in macro_menu_ui
    and 'UpdateNotesMouseWheel(bar.Lane.Hwnd, bar.Page, bar.Refresh' in macro_menu_ui
    and (chat_root / 'scrollbar-texture.b64').read_text(encoding='utf-8-sig').strip() in macro_menu_ui
    and 'CheckNativeListV2GoldScrollbar(editor)' in launcher_smoke_tests
    and 'NativeListScrollLayout(bar)' in macro_menu_ui
    and 'bar.ApplyViewport.Call(page.Offset)' in macro_menu_ui
    and 'Installed scrolling changed incoming selection or position.' in launcher_smoke_tests
    and 'Diagnostic details must start collapsed.' in launcher_smoke_tests
    and 'Diagnostic details did not expand.' in launcher_smoke_tests
    and 'Diagnostic collapse did not restore the original layout.' in launcher_smoke_tests
    and 'Single conflict reserved unused row space.' in launcher_smoke_tests
    and 'Conflict row path or explanation is clipped.' in launcher_smoke_tests
    and 'Abbreviated conflict path lost its filename.' in launcher_smoke_tests
    and 'Compact Copy Path alignment or caption padding is incorrect.' in launcher_smoke_tests
    and 'Incoming list separator count is incorrect.' in launcher_smoke_tests
    and 'Native conflict checkbox or text column is misaligned.' in launcher_smoke_tests
    and 'Native conflict checkbox lost its accessible filename.' in launcher_smoke_tests
    and 'Native conflict checkbox could not use the aligned label.' in launcher_smoke_tests
    and 'Conflict filename does not fit its measured title lane.' in launcher_smoke_tests
    and 'Compact Copy Path consumes too much of the normal-text row.' in launcher_smoke_tests
    and 'Incoming list lost its inset gold rim.' in launcher_smoke_tests
    and 'Installed group rendering lost the exact matching file.' in launcher_smoke_tests
    and 'Amendment cards did not use bounded gold scrollbar recycling.' in launcher_smoke_tests
    and 'Amendment card lost its exact destination or native radio state.' in launcher_smoke_tests
    and 'Back from amendment review lost the original selection.' in launcher_smoke_tests
    and 'Custom destination without a folder did not disable confirmation.' in launcher_smoke_tests
    and 'Amendment card controls overlap or exceed their frame.' in launcher_smoke_tests
    and 'Custom folder preview did not match the safe destination.' in launcher_smoke_tests
    and 'Reset all did not restore automatic destinations.' in launcher_smoke_tests
    and 'Incoming file icon is missing.' in launcher_smoke_tests
    and 'Incoming file icon overlaps the filename or checkbox.' in launcher_smoke_tests
    and 'Installed file icon visibility does not match the recycled row.' in launcher_smoke_tests
    and 'Installed file icon overlaps the file label.' in launcher_smoke_tests
    and 'Affected extensions popup lost a peer or its owner lock.' in launcher_smoke_tests
    and '+0x100 Hidden Background000000' in macro_menu_ui
    and '+0x100 +0x04000000 Hidden Background000000' not in macro_menu_ui
    and 'NativeGoldScrollFill(dc, left, top, right, bottom, 0x6FA6BC)' in macro_menu_ui
    and 'NativeListScrollVisibleProbe(bar)' in launcher_smoke_tests
    and 'NativeListV2ParentMetrics(parent)' in macro_menu_ui
    and 'NativeListV2BoundField(editor, parent, spec.BoundField, y + 6, width, sharedMetrics)' in macro_menu_ui
    and 'lowerWidth, sharedMetrics, "center")' in macro_menu_ui
    and 'AddNativeMacroPanelEdit(popup, inputY, metrics.InputHeight, false, inputWidth * 2)' in macro_menu_ui
    and 'CheckNativeListV2SharedSizing()' in launcher_smoke_tests
    and 'AddNativeBalancedCopy(popup, inputX, y, inputWidth, field.Description, false)' in macro_menu_ui
    and 'NativeListV2ControlsRowPlan(width, choiceW, minFirst, minSecond)' in macro_menu_ui
    and 'NativeListV2ControlsRowPlan(604, 350, 230, 300)' in launcher_smoke_tests
    and 'Content.ControlsHeading != "Item Controls"' in launcher_smoke_tests
    and 'NativeListV2CloseControlsFrame(editor, y)' in macro_menu_ui
    and 'copy := editor.ListFocus.Length > 1 && editor.Index = index ? caption : ""' in macro_menu_ui
    and 'AddNativeBalancedCopy(popup, origin, y, width, field.Description, true)' in macro_menu_ui
    and 'editor.ListFocus[1].Text != "" || editor.ListFocus[2].Text != "Selected group"' in launcher_smoke_tests
    and 'Abs(2 * choiceX + choiceW - (56 + width)) > 1' in launcher_smoke_tests
    and 'CheckNativeListV2TransferData()' in launcher_smoke_tests
    and 'CheckNativeListV2DragTransfer(editor)' in launcher_smoke_tests,
)
extension_environment = (ROOT / "src" / "ui" / "extension-environment.ahk").read_text(encoding="utf-8-sig")
affected_extensions_close = section_between(extension_environment, "\nExtensionReviewAffectedMenu(state, *)\n{", "\nExtensionReviewDismissPopup(")
expect(
    "Nested affected extension review restores its eligible owner before teardown and verifies desktop scrollbars",
    in_order(affected_extensions_close, 'if locked && DllCall("IsWindow", "Ptr", owner)',
             'DllCall("EnableWindow", "Ptr", owner, "Int", 1)', 'CloseGoldNativePrompt(popup)',
             'ExtensionReviewReleaseBars({ScrollEditor: editor})', 'PaintPreparedWindow(state.Panel)',
             'state.PopupOpen := false')
    and not any(token in affected_extensions_close for token in ['WinActivate(', 'WinRestore(', 'Show("Restore")'])
    and 'CheckExtensionReviewScrollbars(review, "before affected popup")' in launcher_smoke_tests
    and 'CheckExtensionReviewScrollbars(review, "after affected popup")' in launcher_smoke_tests
    and 'NativeListScrollVisibleProbe(review.Views[1].Bar, "incoming " stage)' in launcher_smoke_tests
    and 'NativeListScrollVisibleProbe(review.InstalledBar, "installed " stage)' in launcher_smoke_tests
    and 'NativeListScrollVisibleProbe(state.Bar, "amendment")' in launcher_smoke_tests
    and 'NativeListScrollProbeFailure(context, reason)' in launcher_smoke_tests
)
extension_comparison_modal = section_between(extension_environment, "\nShowExtensionFileConflictReview(", "\nExtensionReviewRecordKey(")
extension_amendment_modal = section_between(extension_environment, "\nShowExtensionAmendmentReview(", "\nExtensionAmendmentPlan(")
extension_presentation_probe = section_between(launcher_smoke_tests, "\nExtensionReviewFixturePresented(", "\nCheckExtensionReviewScrollbars(")
expect(
    "Native extension fixture observes completed presentation before dispatch or desktop sampling",
    in_order(affected_extensions_close, 'popup.ExtensionReviewPresented := false', 'ShowGoldNativePrompt(popup, scale)',
             'popup.ExtensionReviewPresented := true', 'while !result.Closed')
    and all(in_order(modal, 'panel.ExtensionReviewPresented := false', 'ShowGoldNativePrompt(panel, scale)',
                     'panel.ExtensionReviewPresented := true', 'while !state.Closed')
            for modal in [extension_comparison_modal, extension_amendment_modal])
    and 'ExtensionReviewFixturePresented(state, face.Gui, "affected")' in launcher_smoke_tests
    and 'ExtensionReviewFixturePresented(state, panel, "comparison")' in launcher_smoke_tests
    and 'ExtensionReviewFixturePresented(testState, panel, "amendment")' in launcher_smoke_tests
    and in_order(extension_presentation_probe, '!panel.ExtensionReviewPresented', 'return false',
                 'ReadNativeCloakState(panel.Hwnd)', 'if cloak != 0', 'return true')
    and 'Sleep(' not in extension_presentation_probe
    and 'state.Started > 15000' in launcher_smoke_tests
)
expect(
    "Warning-only uploads have distinct presentation and no conflict amendment action",
    'WarningOnly: verb = "Install" && !review.Files.Length, Resolve: 0' in extension_comparison_modal
    and 'state.WarningOnly ? "tes3np - Extension Warnings"' in extension_comparison_modal
    and '"Incoming Extension Upload", name)' in extension_comparison_modal
    and '"Installed Extension Warnings", installedNames, true)' in extension_comparison_modal
    and '"s12 Bold cFFFF00"' in extension_environment
    and "These extensions could not be fully scanned for conflicts because they reference files or directories outside their own installation directories. This isn't typically an issue, but be warned that there may be unforeseen problems we haven't been able to detect. Review the warnings below for each extension before uploading." in extension_comparison_modal
    and in_order(extension_comparison_modal, 'warning := review.External.Length', 'y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 36, warning, true)', '"Incoming Extension Upload", name)', '"Installed Extension Warnings", installedNames, true)')
    and 'No matching file conflict was confirmed.' in extension_comparison_modal
    and 'if !state.WarningOnly' in extension_comparison_modal
    and 'state.WarningOnly ? "Cancel Upload"' in extension_comparison_modal
    and '(count ? "Ignore Conflicts and Upload" : "Finish and Upload")' in extension_environment
    and 'ExtensionReviewBuildWarningView(state, y, contentWidth)' in extension_comparison_modal
    and "Here are all the warnings for each extension listed above. If these warnings are expected, feel free to continue uploading. Otherwise, the info below will help you troubleshoot the problems." in extension_comparison_modal
    and all(token in extension_environment for token in (
        '"Previous Warning"', '"Next Warning"', 'view.Position.Text := view.First " of " view.Length',
        'ExtensionReviewWarningRows(review, name)', 'ExtensionReviewWarningAdd(rows, groups',
        'row.Owner " - " row.Name', 'A_Clipboard := row.Path',
        'card.DetailBar.ApplyViewport := ExtensionReviewApplyDetail.Bind(card)',
        'ExtensionScanNote(scan, reason', 'ExtensionReviewAppendScanNotes(result,',
        'card.Details.Enabled := hasDetails', 'incoming := incomingName',
        'ExtensionReviewAnalysisNoteText(note)', 'ExtensionReviewWarningInstalledNames(rows)',
        'ExtensionReviewGroupAnalysisNotes(review.AnalysisNotes)', 'ExtensionReviewAnalysisAccessHint(operation)',
        'group.SeenLines.Has(lineNo)', '"File Usage: " usage',
        'return "Delete"', 'name := row.Owner',
        'ExtensionReviewExternalDetails(row.Entries)', 'Other locations (type unverified)',
        'OwnerIdentity: identity', 'seen.Has(row.OwnerIdentity)', '", ") name',
    ))
    and in_order(
        section_between(extension_environment, "\nExtensionReviewAnalysisAccessHint(", "\nExtensionReviewAnalysisNoteText("),
        'if !RegExMatch(operation,', 'return ""', 'name := StrLower(match[1])',
        'if name = "fileopen" && match[2] + 0 = 1',
        'return match[3] = "read" ? "Read Only" : match[3] = "write" ? "Write / Modify" : "Unknown"',
        'for item in ExtensionEvidenceOperation(name, [])',
        'return item[2] = "read" ? "Read Only" : item[2] = "write" ? "Write / Modify" : "Unknown"')
    and all(token in launcher_smoke_tests for token in (
        'ExtensionReviewAnalysisAccessHint("FileOpen (path argument 1)") != "Unknown"',
        'ExtensionReviewAnalysisAccessHint("FileOpen (path argument 2)") != ""',
        'ExtensionReviewAnalysisAccessHint(dynamic.Notes[1].Operation) = "Read Only"',
        'ExtensionReviewAnalysisAccessHint("FileOpen (path argument 1, variable path, mode write)") = "Write / Modify"',
        '"warning-accept", "warning-cancel", "warning-extra"',
        'CheckExtensionWarningVisibleCopy(panel)',
        'A short warning summary requires scrolling.',
        'Warning diagnostic scrolling moved a fixed control.',
        'Warning details did not retain the exact referenced path.',
        'Warning review unexpectedly changed the clipboard.',
        'Warning-only upload displays an installed comparison.',
        'CheckExtensionGroupedWarningFixture()', 'Grouped warning repeated a referenced path.',
        'Grouped warning omitted a retained path.',
        'CheckExtensionTroubleshootingFixture()',
        'Warning details did not retain the unresolved operation and source location.',
        'Warning details remained available without additional information.',
        'Warning troubleshooting guidance overlaps the information box.',
        'Warning introduction is not between the title and incoming extension.',
        'Warning review displays an empty installed-extension section.',
        'Warning review omitted or repeated an installed warning owner.',
        'External warning details did not separate folders and files.',
        'CheckExtensionConsolidatedDiagnosticsFixture()',
        'AutoFish.ahk, lines 168, 171, 172, 175', 'File Usage: Read Only',
        'File Usage: Write / Modify', 'Example (installed)',
    ))
)
expect(
    "List modal closes re-enable their settings owner before popup destruction without forcing focus",
    in_order(v1_close, 'DllCall("EnableWindow", "Ptr", panel.Gui.Hwnd, "Int", 1)', 'CloseGoldNativePrompt(editor.Gui)')
    and in_order(v2_close, 'DllCall("EnableWindow", "Ptr", editor.Parent.Gui.Hwnd, "Int", 1)', 'CloseGoldNativePrompt(editor.Gui)', 'NativeListV2ReleaseCallback(editor)')
    and not any(token in v1_close + v2_close for token in ['WinActivate(', 'WinRestore(', 'Show("Restore")'])
    and 'CheckNativeListV2ModalClose(fixtureGui, fixture.Spec, view)' in launcher_smoke_tests,
)
expect(
    "Native list numeric properties are extension-defined, bounded and opt-in",
    '--tes3np-list-numeric-v1' in macro_menu_ui
    and 'ListV2NumericValues(ListV2NumericRow(row), types[row.Kind].NumericFields)' in macro_menu_ui
    and 'ListV2CloneRows([source])[1]' in macro_menu_ui
    and 'NativeListV2PropertyRefresh(child' in macro_menu_ui
    and 'NativeListV2TimingOverride(detail, value, field.Low, field.High)' in macro_menu_ui
    and 'decoded[1][2].Numeric != "delay=0"' in launcher_smoke_tests
    and 'editor.Lists[1][2].Numeric != "hold=100"' in launcher_smoke_tests,
)
expect(
    "Ordered list step overrides are opt-in and both list text double-click paths use local property editors",
    '--tes3np-list-route-timing-v1' in macro_menu_ui
    and 'ListV2StepParts(entry)' in macro_menu_ui
    and 'NativeListV2EditRouteAt.Bind(child, index, child.Steps[index])' in macro_menu_ui
    and 'NativeListV2ActivateIcon.Bind(editor, {Index: index' in macro_menu_ui
    and 'child.Properties.OnEvent("DoubleClick"' in macro_menu_ui
    and 'child.Steps[index] := override == "" ? token : token "~" override' in macro_menu_ui
    and 'ListV2OrderTokens(editor.Lists[1][2], view)[2] != "one~0"' in launcher_smoke_tests,
)
expect(
    "Ordered route subsets and choice defaults require explicit extension opt-in",
    '--tes3np-list-route-subset-v1' in macro_menu_ui
    and 'IniRead(path, "ListEditor", "RouteSubset", "0")' in macro_menu_ui
    and 'IniRead(path, "ListEditor", "ChoiceDefaults", "0")' in macro_menu_ui
    and '(!subset && tokens.Length != route.Steps.Length)' in macro_menu_ui
    and 'child.Steps.RemoveAt(index)' in macro_menu_ui
    and 'child.UseDefault := child.Steps.Length = child.Route.Steps.Length' in macro_menu_ui
    and 'OpenNativeListV2Property(editor, action, index, row, defaults)' in macro_menu_ui
    and 'if !child.RequiredValueOnly' in macro_menu_ui
    and 'ListV2OrderMatches(["one"], route)' in launcher_smoke_tests
    and 'editor.Lists[1][2].Value != "context#one"' in launcher_smoke_tests
    and 'editor.Lists[2][1].Name != ""' in launcher_smoke_tests,
)
expect(
    "Timing property editors show effective values and preserve inherited defaults without blank input",
    'initial := ListV2PropertyDisplay(entry, timing && entry.Value == "" ? entry.Default : entry.Value)' in macro_menu_ui
    and 'detail.Edit.Value := detail.Entry.Kind = "name" ? "" : ListV2PropertyDisplay(detail.Entry, detail.Entry.Default)' in macro_menu_ui
    and 'ListV2SecondsMilliseconds(value, low, high)' in macro_menu_ui
    and 'detail.RestoreDefault || detail.Entry.Value == ""' in macro_menu_ui
    and 'leave blank to inherit' not in macro_menu_ui
    and 'detail.Edit.Value != "0.075"' in launcher_smoke_tests
    and 'child.Detail.Edit.Value != "3"' in launcher_smoke_tests
    and 'ListV2SecondsText(timing.Effective) " s"' in macro_menu_ui,
)
expect(
    "Compiled menu smoke failures retain their sanitized assertion in a disposable build receipt",
    'A_Args[1] = "--check-owned-menu-scaling"' in launcher_smoke_tests
    and 'FileAppend(detail, A_Args[2], "UTF-8-RAW")' in launcher_smoke_tests
    and 'SanitizeDiagnosticText(err.Message)' in launcher_smoke_tests
    and "menu-smoke-failure.txt" in windows_build
    and 'Get-Content -LiteralPath $menuReceipt -Raw -Encoding UTF8' in windows_build,
)
expect(
    "Compiled menu smoke requires positive completion before further desktop checks or packaging",
    in_order(native_menu_dispatch, 'CheckNativeListV2Window()', 'ExitApp(217)',
             'WriteMenuSmokeProgress("COMPLETE | Compiled menu smoke test")', 'ExitApp(0)')
    and in_order(windows_build, 'Compiled menu smoke receipt must start absent.',
                 "'Compiled menu smoke test' 30000", 'if ($menuCode -ne 0)',
                 'Compiled menu smoke test did not produce a completion receipt.',
                 "$menuLines[-1] -cne 'COMPLETE | Compiled menu smoke test'",
                 'Compiled menu smoke completion receipt verified.', "'--check-chat-owner-visibility'",
                 "Step 'Packaging standalone executable'")
)
extension_review_smoke = section_between(launcher_smoke_tests, "\nCheckExtensionReviewSmoke()\n{", "\nCheckExtensionReviewInputDispatch()")
trainer_gui_smoke = (ROOT / "scripts/trainer-gui-fixtures.ahk").read_text(encoding="utf-8-sig")
trainer_dialog_ui = (ROOT / "src/trainer/dialogs.ahk").read_text(encoding="utf-8-sig")
trainer_list_ui = (ROOT / "src/trainer/action-list.ahk").read_text(encoding="utf-8-sig")
trainer_book_ui = (ROOT / "src/trainer/book.ahk").read_text(encoding="utf-8-sig")
expect(
    "Native Trainer parchment must use dynamically fitted paper, transparent raster and approved book rules",
    'CTParchmentWidth(owner, minimum, preferred)' in trainer_dialog_ui
    and 'AccessibilityFontMultiplier()' in trainer_dialog_ui
    and 'MonitorGetWorkArea(monitor' in trainer_dialog_ui
    and 'popup.NativePromptBackground.Visible := false' in trainer_dialog_ui
    and 'popup.Parchment := popup.TrainerParchment' in trainer_dialog_ui
    and in_order(trainer_dialog_ui, 'ScaleOwnedMenuContent(popup, scale)', 'popup.Show("Hide w"',
                 'AttachSettingsParchmentPainter(popup)', 'SetPageColorKey(popup, 0x010101)',
                 'PaintSettingsParchmentBackground(popup, popup.Hwnd, dc)')
    and 'PaintTrainerParchmentSlices(' in native_renderer
    and in_order(trainer_dialog_ui, 'CTParchmentCopyPicture(popup, target, frame, width, height)',
                 'CreateDIBSection', 'GdiFlush', 'GdipCreateBitmapFromScan0',
                 'GdipSaveImageToFile', 'popup.TrainerParchment.Value := "*w0 *h0 " temporary')
    and 'Visible Trainer parchment bitmap geometry mismatch' in trainer_gui_smoke
    and 'CopyNativeBookPictureSlice(bounds, dc, 1, 1)' in trainer_gui_smoke
    and 'actual != 0xFFFFFFFF && expected != 0xFFFFFFFF && actual = expected' in trainer_gui_smoke
    and 'CTParchmentPrepare(gui, scale)' in trainer_dialog_ui
    and 'CreateGoldNativePrompt(context.Gui,' in trainer_list_ui
    and 'ScaleOwnedMenuContent(popup, scale)' in trainer_list_ui
    and 'CTParchmentPrompt(' not in trainer_list_ui
    and 'CTDecorativeRuleMove(panel.ListRules' in trainer_book_ui
    and trainer_dialog_ui.count('Background67441E') == 2
    and 'thick := 3' in trainer_dialog_ui
    and 'Trainer decorative rule has a gap between segments.' in trainer_gui_smoke
    and 'Trainer parchment outside contour is not keyed' in trainer_gui_smoke
    and 'Trainer content overlaps the paper roll' in trainer_gui_smoke
    and 'Trainer decorative rule overlapped the measured heading' in trainer_gui_smoke
    and 'responsiveListHandles := CTGuiFixturePrompt' in trainer_gui_smoke
    and 'PrepareTrainerParchmentCaption(focus, popup)' in macro_menu_ui
    and 'PrepareTrainerParchmentCaption(editor.Feedback, popup)' in macro_menu_ui
    and 'PrepareNativeGoldCaption(label, owner.Hwnd)' in native_renderer
    and 'PaintNativeGoldCaption(hwnd, dc, reference)' in native_renderer
    and 'PaintSettingsParchmentBackground(owner, hwnd, memoryDC)' in native_renderer
    and 'CTGuiFixtureActionListCaptions(responsiveList)' in trainer_gui_smoke
    and 'CTGuiFixturePrompt(responsiveList.Gui, responsive.Gui, false)' in trainer_gui_smoke
    and 'CTGuiFixtureOpenName(context)' in trainer_gui_smoke
    and 'CTGuiFixtureEditorGeometry(context)' in trainer_gui_smoke
    and 'CTGuiFixtureSettingsGeometry(context)' in trainer_gui_smoke
    and 'CTDialogNameKeyProc(' in trainer_dialog_ui
    and 'CTDialogDetachName(context)' in trainer_dialog_ui
    and 'Trainer caption background differs from its expected native surface' in trainer_gui_smoke
    and 'Cleared Trainer caption left pixels' in trainer_gui_smoke
    and 'Trainer caption text did not paint' in trainer_gui_smoke,
)
trainer_ci = (ROOT / "scripts/check-ahk-compile.ps1").read_text(encoding="utf-8-sig")
expect(
    "Native Trainer desktop regression replaces the required extension review without dropping shared checks",
    'case "--check-trainer-gui":' in launcher_smoke_tests
    and 'case "--check-extension-review-input":' in launcher_smoke_tests
    and in_order(extension_review_smoke, 'LauncherGui := Gui(', 'InitButtonPainter()',
                 'CheckExtensionReviewInputDispatch()', 'ExitApp(217)',
                 'WriteMenuSmokeProgress("COMPLETE | Compiled extension review smoke test")', 'ExitApp(0)')
    and in_order(windows_build, 'Compiled Trainer GUI smoke receipt must start absent.',
                 "'Compiled Trainer GUI smoke test' 45000", 'if ($trainerGuiCode -ne 0)',
                 'Compiled Trainer GUI smoke test did not produce a completion receipt.',
                 "$trainerGuiLines[-1] -cne 'COMPLETE | Native Trainer GUI smoke test | 6'",
                 'foreach ($case in $trainerGuiCases)', 'Compiled Trainer GUI smoke completion receipt verified.',
                 'Compiled menu smoke receipt must start absent.',
                 "'Compiled menu smoke test' 30000", 'Compiled menu smoke completion receipt verified.',
                 "'--check-chat-owner-visibility'")
    and '--check-extension-review-input' not in windows_build
    and 'CheckExtensionReviewInputDispatch()' not in section_between(launcher_smoke_tests,
        "\nCheckDisplaySettingsAndReleaseNotes()\n{", "\nCheckUpdatePreviewMetadataLayout(")
    and 'foreach ($receipt in @($trainerGuiReceipt, $menuReceipt))' in windows_build
    and in_order(trainer_ci, '--check-trainer-gui', '$trainerGuiProcess.WaitForExit(45000)', 'COMPLETE | Native Trainer GUI smoke test | 6',
                 'foreach ($case in @(', '--check-owned-menu-scaling')
    and in_order(trainer_gui_smoke, 'RunMenuSmokeCase("Themed input isolation"',
                 'RunMenuSmokeCase("Trainer native book navigation"', 'RunMenuSmokeCase("Trainer book inline controls"', 'RunMenuSmokeCase("Trainer editor and nested dialogs"',
                 'RunMenuSmokeCase("Trainer settings and logs"', 'RunMenuSmokeCase("Trainer overlay presentation"',
                 'WriteMenuSmokeProgress("COMPLETE | Native Trainer GUI smoke test | 6")', 'ExitApp(0)')
    and 'WriteMenuSmokeProgress("TEST | Extension review " action " | START")' in launcher_smoke_tests
    and 'WriteMenuSmokeProgress("TEST | Extension review " action " | PASS | "' in launcher_smoke_tests
    and 'state.Started > 15000' in launcher_smoke_tests
)
extension_start_fixture = section_between(launcher_smoke_tests, "\nStartExtensionReviewFixtureAction(state)\n{", "\nPostExtensionReviewFixtureAction(")
expect(
    "Native extension review initiation acknowledges the captured press before posting release",
    'StartExtensionReviewFixtureAction(state)' in launcher_smoke_tests
    and in_order(extension_start_fixture, 'if PressedButton || DllCall("GetCapture", "Ptr")',
                 '"UInt", 0x0201', 'while PressedButton != handle || DllCall("GetCapture", "Ptr") != handle',
                 'A_TickCount - began >= 1000', '"UInt", 0x0202')
    and 'PostExtensionReviewFixtureAction(handle, state.Message)' in extension_start_fixture
    and 'state.Entered := true' in launcher_smoke_tests
    and 'state.ReviewSeen := true' in launcher_smoke_tests
    and 'testState.AmendmentSeen := true' in launcher_smoke_tests
    and 'state.Started > 15000' in launcher_smoke_tests
)
extension_final_queue = section_between(launcher_smoke_tests, "\nQueueExtensionReviewFixtureFinalAction(", "\nPollExtensionReviewFixtureFinalAction(")
extension_final_poll = section_between(launcher_smoke_tests, "\nPollExtensionReviewFixtureFinalAction(", "\nCheckThemedReleaseIsolation(")
expect(
    "Native review final input acknowledges capture across timer ticks and preserves the real returned modal",
    in_order(extension_final_queue, 'if state.Message = 0x0100', 'PostExtensionReviewFixtureAction(handle, state.Message)',
             'state.Sent := true, state.FinalInput := "key posted"', 'return',
             'if PressedButton || DllCall("GetCapture", "Ptr")',
             'state.FinalHandle := handle, state.FinalPressStarted := A_TickCount', '"UInt", 0x0201')
    and in_order(extension_final_poll, 'handle := state.FinalHandle',
                 'if PressedButton != handle || DllCall("GetCapture", "Ptr") != handle',
                 'A_TickCount - state.FinalPressStarted >= 1000', 'return true', '"UInt", 0x0202',
                 'state.FinalHandle := 0, state.Sent := true, state.FinalInput := "release posted"')
    and '"UInt", 0x0202' not in extension_final_queue
    and '"UInt", 0x0201' not in extension_final_poll
    and 'if PollExtensionReviewFixtureFinalAction(state)' in launcher_smoke_tests
    and 'QueueExtensionReviewFixtureFinalAction(state, handle)' in launcher_smoke_tests
    and 'Back from amendment did not recreate the conflict review.' in launcher_smoke_tests
    and 'final input " state.FinalInput' in launcher_smoke_tests
    and 'state.Started > 15000' in launcher_smoke_tests
)
chat_typography = (chat_root / "GameChatTypography.cs").read_text(encoding="utf-8-sig")
chat_web_loader = (chat_root / "GameChatWeb.cs").read_text(encoding="utf-8-sig")
updates_html = (chat_web / "server-updates.html").read_text(encoding="utf-8-sig")
updater_worker = (ROOT / "scripts" / "tes3np-updater.ps1").read_text(encoding="utf-8-sig")
expect(
    "Chat Host and all launcher-owned web text use the same bundled theme font",
    'MysticCards.ttf' in chat_project and 'MysticCardsFontLicense.txt' in chat_project
    and 'AddFontMemResourceEx' in chat_typography and 'AddMemoryFont' in chat_typography
    and 'GameChatTypography.ThemeFont' in (chat_root / "GameChatWindow.Surface.cs").read_text(encoding="utf-8-sig")
    and 'GameChatTypography.ThemeFont' in sign_in_card
    and 'GameChatTypography.ThemeFont' in happy_hour_banner
    and 'fileName is "message-feed.html" or "server-updates.html"' in chat_web_loader
    and 'GameChatTypography.WebFontCss' in chat_web_loader
    and '/* TES3NP_THEME_FONT */' in message_page and '/* TES3NP_THEME_FONT */' in updates_html
    and "font-src data:" in updates_html and '"TES3NP Theme"' in updates_html
    and '"TES3NP Theme"' in message_page
    and '"TES3NP Theme"' in (chat_web / "discord-chat-composer.js").read_text(encoding="utf-8-sig")
    and 'new FontFace' in chat_typography and 'document.fonts.add(face)' in chat_typography
    and 'GameChatTypography.BrowserFontInstall' in chat_web_loader
    and '/* TES3NP_THEME_FONT_LOAD */' in (chat_web / "discord-chat-composer.js").read_text(encoding="utf-8-sig")
    and 'Segoe UI Emoji' in updates_html,
)
expect(
    "Standalone updater text uses the shared font loaded in memory without locking the installed font",
    'New-ProgressThemeFont' in updater_worker
    and 'ReadAllBytes($fontPath)' in updater_worker
    and 'AddMemoryFont($ProgressThemeMemory' in updater_worker
    and 'FreeHGlobal($ProgressThemeMemory)' in updater_worker
    and '$title.UseCompatibleTextRendering = $true' in updater_worker
    and '$label.UseCompatibleTextRendering = $true' in updater_worker
    and '$message.Font = $ProgressThemeBodyFont' in updater_worker
    and '$ProgressStatus.Font = $ProgressThemeStatusFont' in updater_worker,
)
status_carousel = (ROOT / "src" / "ui" / "launcher-carousel.ahk").read_text(encoding="utf-8-sig")
artwork_selector = section_between(status_carousel, "SelectLauncherArtworkTrack()\n{", "\n}")
bundled_artwork = (ROOT / "scripts" / "generate-bundled-resources.py").read_text(encoding="utf-8-sig")
expect(
    "Default launcher artwork is independent of characters and Happy Hour; alternate slides are retired",
    'paths := Map(1, "")' in status_carousel
    and 'Tracks: Map("default", [1])' in status_carousel
    and artwork_selector.strip() == 'SelectLauncherArtworkTrack()\n{\n    return "default"'
    and 'assets/carousel/clean.png' in bundled_artwork
    and all(path not in bundled_artwork and not (ROOT / path).exists()
        for path in ("assets/carousel/default/07.png", "assets/carousel/default/17.png"))
    and 'desired := !!(state.Active && !state.Failed && HappyHourBannerVisible && HappyHourDustPictures.Length)' in status_carousel
    and 'dust.Visible := HappyHourBannerVisible && !desired' in status_carousel
    and 'Bundled UI artwork differs from source:' in windows_build,
)
expect(
    "Server status shade and caption share artwork-centered paint bounds",
    'LauncherStatusPaintBounds(handle, width)' in native_renderer
    and 'LauncherStatusPaintBounds(handle, width)' in status_carousel
    and 'PaintLauncherStatusShade(graphics, handle, w, h)' in native_renderer
    and 'PaintLauncherStatusShade(graphics, handle, w, h)' in status_carousel
    and 'bounds.L + bounds.R - bandWidth' in native_renderer
    and 'NumPut("Int", bounds.L, "Int", 0, "Int", bounds.R, "Int", captionHeight, rect)' in status_carousel
    and 'bounds.R + offset[1], "Int", captionHeight + offset[2], rect)' in status_carousel
    and 'captionHeight := GetLauncherStatusCaptionHeight(dc, label, height, radius)' in status_carousel
    and 'Round(height * 3 / 4)' in status_carousel
    and 'NumGet(extent, 4, "Int") + 2 * radius' in status_carousel
    and 'x205 y0 w589 h48 Center BackgroundTrans +0x100 +0x200' in front_layout
    and 'CheckLauncherStatusCaptionAlignment(DragStrip, scale)' in launcher_smoke_tests
    and 'if dy != 0 || dh != Round(48 * scale)' in launcher_smoke_tests,
)
launcher_scale_apply = section_between(
    launcher_layout, "ApplyLauncherScaleToWindow(suspendRedraw := true, placement := unset)\n{", "\n}",
)
expect(
    "Declined display previews restore saved state and visible settings controls",
    "ApplyLauncherScaleToWindow(false)" in display_settings
    and "ApplyAccessibilityTextSize(false)" in display_settings
    and "ApplyEnhancedReadability()" in display_settings
    and 'scaleList.Choose(oldMode = "Auto" ? 1 : ScaleChoiceIndex(oldRequestedScale) + 1)' in display_settings
    and 'textList.Choose(oldText = "Large" ? 2' in display_settings
    and "V016ReadabilityState := readability.Value" in display_settings
    and "V016FollowWindowsState := followWindows.Value" in display_settings
    and "UpdateV016ReadabilityLabel(settings.ReadabilityControl, V016ReadabilityState)" in display_settings
    and "CloseLauncherSettingsV016(settings)" in display_settings
    and "SetV016AutoMaximizeDraft(settings, settings.SavedPreferences.AutoMaximize)" in display_settings
    and "UpdateV016SettingsAction(settings)" in display_settings
    and in_order(
        launcher_scale_apply,
        "ApplyLauncherControlScale(suspendRedraw)",
        "LauncherCachedScale := LauncherScale",
        "LauncherCachedLayoutCount := LauncherControlLayout.Count",
    ),
)
desktop_capture = section_between(
    loading_ui, "\nCaptureInterfaceFrame(sourceWindow, showLoading := false, destination := unset)",
    "\nReleaseInterfaceFrame()"
)
display_refresh = section_between(display_settings, "\nRefreshLauncherDisplay(message, settings)", "\nSaveLauncherDisplaySettings(")
expect(
    "Display previews retain a complete old frame and live progress while scaling",
    in_order(display_refresh,
             "CaptureInterfaceFrame(LauncherGui, true, GetLauncherPlacement())",
             "hasDisplayFrame := IsObject(loading) && IsObject(loading.Gui)",
             "if !hasDisplayFrame",
             "CreateLoadingCard(LauncherGui,",
             'LogLauncherEvent(hasDisplayFrame ? "UI | Display refresh stable frame captured."',
             "SetLoadingCardProgress(loading.Panel, message,",
             'DllCall("EnableWindow", "Ptr", launcherHwnd, "Int", 1)',
             'WinActivate("ahk_id " launcherHwnd)',
             "settings.Hide()", "settings.SettingsBackdrop.Hide()", "ApplyLauncherScaleToWindow(false)",
             '"Updating interface text..."', "ApplyAccessibilityTextSize(false)",
             '"Updating readability..."', "ApplyEnhancedReadability()",
             '"UInt", 0x0181)', "RepaintMenuButtons()",
             "try loading.Gui.Hide()", "ReleaseCapturedInterfaceFrame(loading)")
    and 'RefreshLauncherDisplay("Restoring display settings...", settings)' in display_settings
    and '"Resetting display settings..."' in display_settings
    and 'if !hasDisplayFrame\n        {\n            DllCall("SetWindowPos", "Ptr", loading.Dim.Hwnd' in display_refresh
    and "PositionOwnedMenuAtParent(loading.Card, LauncherGui)" in display_refresh
    and "if hasDisplayFrame\n        {\n            ; The original cleanup destroyed the dim/progress FIRST" in display_refresh
    and "try loading.Gui.Hide()" in display_refresh
    and "finally ReleaseCapturedInterfaceFrame(loading)" in display_refresh
    and "else\n            DestroyLoadingCard(loading)" in display_refresh
    and "stable frame captured." in display_refresh
    and "frame capture unavailable; live loading fallback." in display_refresh
    and "SetPageCompositorCloak(" not in display_refresh
    and "WinGetPos(" not in launcher_scale_apply
    and "WinMove(" not in launcher_scale_apply,
)
expect(
    "Extreme scale changes capture REAL union desktop pixels before any overlay is shown",
    'sourceX := x, sourceY := y, sourceWidth := width, sourceHeight := height' in desktop_capture
    and 'if IsSet(destination)' in desktop_capture
    and 'left := Min(x, destination.X)' in desktop_capture
    and 'top := Min(y, destination.Y)' in desktop_capture
    and 'right := Max(x + width, destination.X + destination.Width)' in desktop_capture
    and 'bottom := Max(y + height, destination.Y + destination.Height)' in desktop_capture
    and 'x := left, y := top, width := right - left, height := bottom - top' in desktop_capture
    and in_order(desktop_capture, 'x := left, y := top, width := right - left, height := bottom - top',
                 'CreateCompatibleBitmap', 'copied := DllCall("BitBlt"',
                 'cover := Gui(', 'face := cover.Add("Custom"',
                 'CreateLoadingCard(cover, sourceX, sourceY, sourceWidth, sourceHeight)')
    and 'X: x, Y: y, Width: width, Height: height, Expanded: expanded' in desktop_capture
    and 'NativeLoadingCardScale(size[1], size[2], true)' in launcher_smoke_tests
    and 'cover.NativeMacroLoadingCard := sourceWindow.HasOwnProp("NativeMacroContentHeight") && !expanded' in desktop_capture
    and 'frame.Gui.BackColor := "000000"' not in display_settings
    and 'ExpandCapturedDisplayFrame' not in display_settings
    and 'CheckExtremeDisplayFrameCoverage()' in launcher_smoke_tests
    and 'The expanded screenshot contains a blank/black outer region.' in launcher_smoke_tests
    and 'The original launcher pixels were not preserved.' in launcher_smoke_tests,
)
control_scale = section_between(launcher_layout, "ApplyLauncherControlScale(suspendRedraw", "ShowLauncherWindow(")
expect(
    "Preview and revert keep the main window visible and return focus to Settings only after repaint",
    in_order(display_refresh, 'DllCall("IsIconic", "Ptr", launcherHwnd, "Int")',
             'DllCall("ShowWindow", "Ptr", launcherHwnd, "Int", 9)', 'DllCall("GetWindowRect", "Ptr", launcherHwnd,')
    and '&& AcquireNativePresentation(LauncherGui)' in control_scale
    and 'finally ReleaseNativePresentation(LauncherGui, staged)' in control_scale
    and '&& AcquireNativePresentation(LauncherGui)' in font_update
    and 'finally ReleaseNativePresentation(LauncherGui, staged)' in font_update
    and in_order(display_settings, 'RefreshLauncherDisplay("Restoring display settings...", settings)',
                 'PositionOwnedMenuAtParent(settings, LauncherGui)',
                 'ResizeGoldPromptBackdrop(settings.SettingsBackdrop, LauncherGui)',
                 'PresentPreparedWindow(settings, "", settings.SettingsBackdrop)',
                 'DllCall("EnableWindow", "Ptr", LauncherGui.Hwnd, "Int", 0)')
    and 'DllCall("IsIconic", "Ptr", LauncherGui.Hwnd, "Int")' in launcher_smoke_tests
    and '"Restoring display settings..."' in launcher_smoke_tests,
)
update_dialogs = (ROOT / "src" / "ui" / "update-dialogs.ahk").read_text(encoding="utf-8-sig")
update_notes = (ROOT / "src" / "ui" / "update-notes.ahk").read_text(encoding="utf-8-sig")
expect(
    "Update cards scale their native controls, scrollable notes and thumb travel together",
    update_dialogs.count("CreateGoldNativePrompt(0,") == 3
    and update_dialogs.count("ShowGoldNativePrompt(") == 3
    and "ScaleOwnedMenuContent(panel, scale)" in update_dialogs
    and "AddUpdateNotesViewport(panel, releaseNotes, scale, 0, topExtra)" in update_dialogs
    and "scale := GetUpdatePromptFitScale(panel)" in update_dialogs
    and "(width - 32) / panel.NativePromptWidth" in update_dialogs
    and "(height - 32) / panel.NativePromptHeight" in update_dialogs
    and "BuildStyledReleaseNoteRows(notes, sample, width - Max(2, px(10)), premium, compactLayout, scale)" in update_notes
    and 'return kind = "heading" ? "s12 Bold cE7BE70" : "s11 Norm cF4E9D6"' in update_notes
    and "ReleaseNoteLineHeight(sample)" in update_notes
    and "GetTextMetricsW" in update_notes
    and "if y + rowHeight > bottomY" in update_notes
    and 'spacing := ReleaseNoteSpacing(scale, compactLayout)' in update_notes
    and 'Section: compact ? Max(2, px(8)) : Max(2, px(16))' in update_notes
    and 'HeadingBody: compact ? Max(1, px(5)) : Max(1, px(10))' in update_notes
    and 'ReleaseNoteLastOffset(lines, rowHeight, bottomY - firstY, spacing)' in update_notes
    and 'ReleaseNoteLastOffset(page.Lines, rowHeight, bottomY - firstY, spacing)' in update_notes
    and 'ReleaseNoteRowGap(entry, spacing)' in update_notes
    and 'ReleaseNoteTextWidth(measureRow, "• ")' in update_notes
    and 'Kind: "space"' not in update_notes
    and "96 / A_ScreenDPI" not in update_notes
    and "thumb.Move(thumbX, thumbY, thumbWidth, thumbHeight)" in update_notes,
)
expect(
    "Release note scrolling checks wrapped visible text, real row bounds and current measured font",
    'ReadVisibleReleaseNotePage(panel, topBound, bottomBound)' in launcher_smoke_tests
    and 'ReleaseNoteFits(row, row.Text, width)' in launcher_smoke_tests
    and 'top + height > bottomBound' in launcher_smoke_tests
    and 'ReleaseNotePageContains(pageText, "Previous improvement.")' in launcher_smoke_tests
    and 'ReleaseNotePageContains(pageText, "Older correction.")' in launcher_smoke_tests
    and 'rowStyles[1] := "body"' in update_notes
    and 'UpdateNoteRowPaintState[sample.Hwnd].Kind := "body"' in update_notes,
)
footer_version_constructor = section_between(update_check, "\nCreateLauncherVersionLabel()\n{", "\nCreateLauncherUpdateBadge()")
footer_version_rect = section_between(update_check, "\nGetLauncherVersionLabelRect(", "\nFitLauncherVersionLabelToText(")
expect(
    "Version-only footer reflows measured text and retains corner anchors",
    '"v" AppConfig.Version' in footer_version_constructor
    and '"tes3np · v"' not in footer_version_constructor
    and 'GetLauncherVersionLabelRect(LauncherVersionLabel, 1, naturalWidth)' in footer_version_constructor
    and 'try width := LauncherVersionLabelRequiredWidth(label)' in footer_version_rect
    and 'W: width' in footer_version_rect
    and 'LauncherVersionLabel.Move(Round(12 * scale), rect.Y, rect.W, rect.H)' in update_check
    and 'Version-only footer must fit its text and retain the corner anchors.' in launcher_smoke_tests
    and 'Version-only footer badge overlaps or leaves the footer.' in launcher_smoke_tests,
)
footer_badge_constructor = section_between(update_check, "\nCreateLauncherUpdateBadge()\n{", "\nIsLauncherFooterUpdateCursorTarget")
expect(
    "Production footer startup creates Picture with a plain asset path before resizing",
    'A_ScriptDir "\\assets\\controls\\update-unread-circle.png")' in footer_badge_constructor
    and in_order(footer_badge_constructor, 'LauncherUpdateBadge := LauncherGui.Add("Picture",',
        'A_ScriptDir "\\assets\\controls\\update-unread-circle.png")',
        'LauncherUpdateBadge.Value := "*w" bitmapPixels', 'LauncherUpdateBadge.Move(x, y, diameter, diameter)')
    and 'CheckLauncherFooterStartup()' in launcher_smoke_tests
    and in_order(section_between(launcher_smoke_tests, "\nCheckLauncherFooterStartup()\n{", "\nCheckUnreadBadgeTextAdjacency()"),
        'CreateLauncherVersionLabel()', 'CreateLauncherUpdateBadge()', 'SetLauncherUnreadBadgeNumber(count)'),
)
expect(
    "Update footer shows circular unread badge counts at all scales and clears when viewed",
    'CreateLauncherUpdateBadge()' in bootstrap
    and 'global LauncherUpdateBadge := 0' in update_check
    and 'LauncherVersionLabel.Visible := true' in update_check
    and 'LauncherUpdateBadge := LauncherGui.Add("Picture",' in update_check
    and 'update-unread-circle.png' in update_check
    and 'LauncherUpdateNumber.OnEvent("Click", CheckForUpdates)' in update_check
    and 'LauncherUpdateBadge.Value := "*w" bitmapPixels " *h" bitmapPixels' in update_check
    and 'number.SetFont("s" size " Bold cFFFFFF", LauncherThemeFont())' in update_check
    and 'ShapeCircularUpdateBadge(LauncherUpdateBadge)' in update_check
    and 'CreateEllipticRgn' in update_check
    and 'size := Max(6, Round(AccessibilityFontSize(20) * scale / GetLauncherBadgeDpiScale()))' in update_check
    and 'ApplyLauncherBadgeFont(scale, sample := 0)' in update_check
    and 'ApplyLauncherBadgeFont(scale, number)' in launcher_smoke_tests
    and 'if percent = 100 && measuredHeight < 18' in launcher_smoke_tests
    and 'if !HasSeenUpdateAutoPreview(manifest.version)' in update_check
    and 'LauncherUpdateBadge.Visible := false' in update_check
    and 'if !wasVisible' in update_check
    and 'label.GetPos(&labelX, , &labelWidth)' in update_check
    and 'x := GetLauncherUnreadBadgeX(LauncherVersionLabel, 1)' in update_check
    and 'textPixels := MeasureMissedUpdateTextWidth(label, label.Text)' in update_check
    and 'x := GetLauncherUnreadBadgeX(LauncherVersionLabel, scale)' in update_check
    and 'CheckUnreadBadgeTextAdjacency()' in launcher_smoke_tests
    and 'RedrawLauncherUpdateBadge()' in update_check
    and 'LauncherUpdateBadge.OnEvent("Click", CheckForUpdates)' in update_check
    and 'entries := [["1", "ReadPublishedVersions", version]]' in update_check
    and 'WriteLauncherSettings(entries, path)' in update_check
    and 'SetLauncherUnreadBadgeNumber(unreadCount)' in update_check
    and 'LauncherUnreadBadgeDiameter(count, scale)' in update_check
    and 'GetDpiForWindow' in update_check
    and 'ReleaseNoteFits(number, number.Text,' in update_check
    and 'ReleaseNoteLineHeight(number) <= availableHeight' in update_check
    and 'innerWidth := Max(1, Round(diameter * 0.90))' in update_check
    and 'innerHeight := innerWidth' in update_check
    and 'ShapeCircularUpdateBadge(LauncherUpdateNumber)' in update_check
    and 'h" inner " Center +0x200 BackgroundTrans' in update_check
    and 'BackgroundD63232' not in update_check
    and 'h" diameter " +0x40 BackgroundTrans' in update_check
    and 'if width > expectedPixels + 2' in launcher_smoke_tests
    and 'ShapeCircularUpdateBadge(number)' in launcher_smoke_tests
    and 'Center +0x200 BackgroundTrans", "24"' in launcher_smoke_tests
    and 'Unread numeral overlay region is not circular.' in launcher_smoke_tests
    and 'badge := panel.Add("Picture"' in launcher_smoke_tests
    and 'assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir' in launcher_smoke_tests
    and 'badgeAsset := assetRoot "\\assets\\controls\\update-unread-circle.png"' in launcher_smoke_tests
    and 'if !FileExist(badgeAsset)' in launcher_smoke_tests
    and 'physical := Max(24, Round(AccessibilityFontSize(26 + 7 * (digits - 1)) * scale))' in update_check
    and 'LauncherUpdateBadge.Move(x, centeredY, diameter, diameter)' in update_check
    and 'centeredY := GetLauncherUnreadBadgeY(LauncherVersionLabel, diameter, scale)' in update_check
    and 'Round(714 * scale) - diameter' in update_check
    and 'Round(709 * scale) - h' in update_check
    and 'for count in [1, 24, 100]' in launcher_smoke_tests
    and 'Enlarged footer badge exceeds the available launcher footer.' in launcher_smoke_tests
    and 'rowTop := px(362 + topExtra + bottomExtra)' in update_dialogs
    and 'if listY < Round(462 * scale) - 1' in launcher_smoke_tests
    and 'region := DllCall("gdi32\\CreateEllipticRgn"' in update_check
    and 'CreateRoundRectRgn' not in update_check
    and 'StartLauncherUnreadReleaseCount(AppConfig.Version, manifest.version)' in update_check
    and 'CountUnseenPublishedUpdateRecords(records, job.Installed)' in update_check
    and 'CheckUnreadPublishedReleaseCounts()' in launcher_smoke_tests
    and 'MarkPublishedVersionRead("0.1.21-alpha.4", true, fixture)' in launcher_smoke_tests
    and 'IsPublishedVersionRead("0.1.21-alpha.3", fixture)' in launcher_smoke_tests
    and 'LauncherUpdateButton' not in update_check
    and 'LauncherUpdateDismissedVersion' not in update_check
    and 'Chr(0x25CF)' not in update_check
    and 'E0C27F' not in update_check,
)
expect(
    "Published previews categorize missed changes while installed history groups hotfix versions without a redundant Hotfixes category",
    'ReadPublishedCategorizedUpdateNotes(installedVersion, latestVersion, true)' in update_dialogs
    and 'ReadInstalledCumulativeNotes(notesVersion)' in update_dialogs
    and 'ReadPublishedUpdateHistory(installedVersion, latestVersion)' in update_notes
    and 'AddPublishedNoteRecords(history.Release, records)' in update_notes
    and 'AddPublishedNoteRecords(history.Hotfix, records)' in update_notes
    and 'return BuildCategorizedUpdateNotes(records)' in update_notes
    and 'return BuildInstalledVersionNotes(records)' in update_notes
    and 'details := BuildCategorizedUpdateNotes([record], false)' in update_notes
    and 'title := "Latest Patch"' in update_notes
    and 'title := "Base Release"' in update_notes
    and 'NoteCategoryName(heading)' in update_notes
    and 'case "Bug Fixes", "Fixed", "Hotfixes":' in update_notes
    and 'return "Bug Fixes"' in update_notes
    and 'order := ["New Features", "Improvements", "Removed Features", "Other Changes", "Bug Fixes"]' in update_notes
    and 'order.InsertAt(order.Length - 2, current)' in update_notes
    and 'return heading' in update_notes
    and '"Changes in This Update"' in update_dialogs
    and 'if ReleaseNoteFits(titleControl, title, 548)' in update_dialogs
    and 'AddUpdateNotesViewport(panel, releaseNotes, scale, 0, topExtra)' in update_dialogs
    and 'BuildPublishedPreviewSections(records)' in update_notes
    and '"Updates You Missed"' in update_dialogs
    and 'missedVersions := notes.HasOwnProp("MissedVersions") ? notes.MissedVersions : []' in update_dialogs
    and 'AddMissedUpdateLinks(preview, missedVersions, scale,' in update_dialogs
    and 'heading.GetPos(, &headingY, , &headingHeight)' in update_dialogs
    and 'rowTop := Max(rowTop, headingY + headingHeight + Max(3, px(10)))' in update_dialogs
    and 'observer.Viewport := viewport' in update_dialogs
    and 'link.OnEvent("Click", OpenMissedUpdateVersion.Bind(page, slot))' in update_dialogs
    and 'for control in [rows[slot], badges[slot]]' in update_dialogs
    and 'RegisterMissedUpdateCursorTarget(control, page, slot)' in update_dialogs
    and 'cursorHandles.Push(control.Hwnd)' in update_dialogs
    and 'UnregisterMissedUpdateCursorTarget(handle)' in update_dialogs
    and 'for handle in cursorHandles' in update_dialogs
    and 'IsMissedUpdateCursorTarget(handle)' in update_dialogs
    and 'IsLauncherFooterUpdateCursorTarget(handle)' in update_check
    and 'className = "Static" && (IsMissedUpdateCursorTarget(wParam)' in native_renderer
    and '|| IsLauncherFooterUpdateCursorTarget(wParam)' in native_renderer
    and 'badge.OnEvent("Click", OpenMissedUpdateVersion.Bind(page, slot))' in update_dialogs
    and 'badges.Push(badge)' in update_dialogs
    and 'preview.Add("Text", "x40 y" (354 + rowExtra + notesSpace)' in update_dialogs
    and '. " w520 h28 BackgroundTrans", "Updates You Missed")' in update_dialogs
    and 'Updates You Missed (Sample)' not in update_dialogs
    and 'Underline cFFF0DC' in update_dialogs
    and 'Total: versions.Length, MaxOffset: 1' in update_dialogs
    and 'clearButton := AddStyledButton(panel, px(34), markReadY, px(118), px(26),' in update_dialogs
    and 'markReadY := px(528 + topExtra + bottomExtra)' in update_dialogs
    and '"Mark Read", ClearMissedUpdateBadges.Bind(page)' in update_dialogs
    and 'UpdateMissedUpdateMarkReadLabel(page)' in update_dialogs
    and 'unread > 1 ? "Mark All Read" : "Mark Read"' in update_dialogs
    and 'PaintButtonNow(page.ClearButton.Hwnd)' in update_dialogs
    and 'One remaining unread release must display Mark Read' in launcher_smoke_tests
    and 'observer.Clear.Visible || scrolledClearY != originalClearY' in launcher_smoke_tests
    and 'ClearMissedUpdateBadges(page, *)' in update_dialogs
    and 'MarkMissedUpdateItemRead(page, item)' in update_dialogs
    and 'MarkPublishedVersionRead(latestVersion, true)' in update_dialogs
    and 'page.State.RefreshCount.Call()' in update_dialogs
    and 'IsPublishedVersionRead(version)' in update_check
    and 'IniRead(path, "ReadPublishedVersions", version, "")' in update_check
    and 'LauncherUpdateNumber.Visible := false' in update_check
    and 'for slot in [1, 2, 3, 4]' in update_dialogs
    and 'up := AddStyledButton(panel, arrowX, arrowTop, px(20), px(22),' in update_dialogs
    and 'down := AddStyledButton(panel, arrowX, arrowBottom, px(20), px(22),' in update_dialogs
    and 'badge := panel.Add("Picture", "Hidden x0 y0 w" px(20) " h" px(20)' in update_dialogs
    and 'MeasureMissedUpdateTextWidth(row, caption)' in update_dialogs
    and 'for count in [1, 3, 7, 24]' in launcher_smoke_tests
    and 'scrolling := page.MaxOffset > 1' in update_dialogs
    and 'MissedVersions: missedVersions' in update_notes
    and 'Url: GetPublishedVersionNotesUrl(record.Version)' in update_notes
    and 'GetPublishedVersionNotesUrl(item.Version)' in update_dialogs
    and 'metadataBorder.Move(, , , 40 + rowExtra)' in update_dialogs
    and 'A_ScriptDir "\\assets\\controls\\update-badge.png"' in update_dialogs
    and 'fullWidth := installedWidth + latestWidth + channelWidth + 2 * gap' in update_dialogs
    and 'for fontSize in [9, 8, 7, 6]' in update_dialogs
    and 'gap := 24' in update_dialogs
    and 'AddCompactUpdatePreviewMetadata(panel, installedVersion, latestVersion, channel)' in update_dialogs
    and 'PositionCompactMetadataPair(pair, x, y)' in update_dialogs
    and 'SetAccessibleTextFont(panel, "s" compactFontSize " Bold cE7BE70", LauncherThemeFont())' in update_dialogs
    and 'SetAccessibleTextFont(panel, "s" compactFontSize " Norm cFFF0DC", LauncherThemeFont())' in update_dialogs
    and '{Label: "Installed:", Value: "v" installedVersion}' in update_dialogs
    and '{Label: "Latest:", Value: "v" latestVersion}' in update_dialogs
    and '{Label: "Channel:", Value: channelName}' in update_dialogs
    and 'AddUpdateNoteTabs(' not in update_dialogs
    and 'Loop capacity - 1' in update_notes,
)
expect(
    "Production updater contains no temporary injection mode and retains transactional safety",
    'ShowUpdatePreview(installedVersion, latestVersion, channel, kind)' in update_dialogs
    and 'ReadPublishedCategorizedUpdateNotes(installedVersion, latestVersion, true)' in update_dialogs
    and 'AddUpdatePreviewMetadata(preview, installedVersion, latestVersion, channel, true)' in update_dialogs
    and 'installed.GetPos(, , &installedWidth)' in update_dialogs
    and 'latest.GetPos(, , &latestWidth)' in update_dialogs
    and 'channelText.GetPos(, , &channelWidth)' in update_dialogs
    and 'if channelX + channelWidth <= rightEdge' in update_dialogs
    and 'GrowGoldNativePrompt(preview, rowExtra)' in update_dialogs
    and 'preview.Add("Text", "x21 y" (96 + rowExtra) " w558 h30 BackgroundTrans", "Changes in This Update")' in update_dialogs
    and 'AddUpdateNotesViewport(preview, notes.Latest, scale,' in update_dialogs
    and '0, rowExtra, notesSpace, true, true, hasMissed)' in update_dialogs
    and 'hasMissed := missedVersions.Length > 0' in update_dialogs
    and 'CanShowDevelopmentReleaseReview' not in bootstrap
    and 'ShowDevelopmentUnreadBadgeSample' not in update_check
    and 'page.State.Demo' not in update_dialogs
    and 'CheckMissedUpdateLinkViewport()' in launcher_smoke_tests
    and 'CheckUpdateNoteCallbackLifetime()' in launcher_smoke_tests
    and 'StartUpdateNotesDrag(dialogHwnd, thumbHwnd, trackHwnd, drag, page, refresh,' in launcher_smoke_tests
    and 'actionY := 511 + rowExtra + notesSpace + missedSpace' in update_dialogs
    and 'missedSpace := hasMissed ? 64 : 0' in update_dialogs
    and 'bottomLimit := px(522 + topExtra + bottomExtra)' in update_dialogs
    and 'observer.RowHeight := rowHeight' in update_dialogs
    and 'AddStyledButton(preview, 109, actionY, 181, 34, "Update Now"' in update_dialogs
    and 'AddStyledButton(preview, 313, actionY, 181, 34, "Not Now"' in update_dialogs
    and 'response.Download := true, CloseGoldNativePrompt(preview)' in update_dialogs
    and 'response.Accepted := true, CloseGoldNativePrompt(window)' in update_dialogs
    and 'state.Retry := true, CloseGoldNativePrompt(panel)' in update_dialogs
    and all(f'DestroyScaledMenu({name})' not in update_dialogs for name in ("preview", "window", "panel"))
    and 'CheckUpdatePreviewMetadataLayout()' in launcher_smoke_tests
    and 'Update preview metadata overlaps at this version length.' in launcher_smoke_tests
    and 'SetTimer(CheckForUpdateAvailability, -250)' in bootstrap
    and 'CanShowDevelopmentReleaseReview' not in bootstrap
    and 'ShowDevelopmentReleaseReview' not in bootstrap
    and 'CheckDevelopmentReviewExecutablePaths()' not in launcher_smoke_tests
    and 'SetTimer(CleanupStaleLauncherData, -1000)' in bootstrap
    and 'if !HasSeenUpdateAutoPreview(manifest.version)' in update_check
    and '--test-update-badge' not in launcher_smoke_tests
    and 'LauncherBadgeTest' not in update_check
    and 'LauncherBadgeTest' not in bootstrap
    and 'HandleLauncherHistoryTestMessage' not in update_check
    and '0x8041' not in bootstrap
    and '0x8042' not in bootstrap
    and 'testHistory' not in update_dialogs
    and 'synthetic' not in update_dialogs,
)
display_save = section_between(display_settings, "\nSaveLauncherDisplaySettings(", "\nAccessibilityFontSize(")
expect(
    "Settings stage all six values before replacing the live INI",
    'WriteLauncherSettings([[scale, "Launcher", "Scale"],' in display_save
    and all(value in display_save for value in (
        '[textSize, "Accessibility", "TextSize"]',
        '[readability ? "1" : "0", "Accessibility", "EnhancedReadability"]',
        '[reduceMotion ? "1" : "0", "Accessibility", "ReduceMotion"]',
        '[followWindows ? "1" : "0", "Accessibility", "FollowWindows"]',
        '[autoMaximize ? "1" : "0", "Launch", "AutoMaximizeGame"]',
    ))
    and "PlanV016SettingsChange(settings.SavedPreferences, draft)" in display_settings
    and "if !plan.Visual" in display_settings
    and in_order(display_settings, "if !plan.Visual", "Settings saved.", "RefreshLauncherDisplay(message, settings)")
    and '"Reset Default Settings", ResetLauncherSettingsV016.Bind' in settings_ui
    and "CheckV016SettingsActionState(panel)" in launcher_smoke_tests
    and 'IniWrite(value, DataFile' not in display_settings,
)
settings_persistence = (ROOT / "src/data/settings.ahk").read_text(encoding="utf-8-sig")
backup_persistence = (ROOT / "src/data/backup.ahk").read_text(encoding="utf-8-sig")
settings_transaction_source = (ROOT / "src/data/settings-transaction.ahk").read_text(encoding="utf-8-sig")
settings_transaction = section_between(settings_transaction_source, "\nMutateLauncherSettings(", "\nWriteLauncherSetting(")
expect(
    "Credential and settings transactions preserve approved identity and reject stale writers",
    'unreadable := encrypted' in settings_persistence
    and 'return profile.UnreadablePassword' in settings_persistence
    and 'ProfilePasswordForSave(profile)' in settings_persistence
    and 'PortableBackupCredentialsAvailable(exportProfiles)' in backup_persistence
    and 'AssertProfileSettingsRevision(temporary, maximum)' in settings_persistence
    and in_order(settings_transaction, 'Critical("On")', 'TryLauncherSettingsLease(path)',
                 'FileCopy(path, temporary, false)', 'action.Call(temporary)',
                 'LauncherSettingsIdentity(path) != before', 'MoveFileExW')
    and 'Critical(previous)' in settings_transaction
    and not any(re.search(r'IniWrite\([^\n]*, DataFile,|IniDelete\(DataFile,', p.read_text(encoding="utf-8-sig"))
                for p in (ROOT / "src").rglob("*.ahk"))
    and 'CheckLauncherSettingsIntegrity()' in launcher_smoke_tests
    and 'SettingsFixtureExternalMutation' in launcher_smoke_tests
    and '#Include ..\\src\\data\\settings-transaction.ahk' in (ROOT / 'scripts/test-diagnostic-privacy.ahk').read_text(encoding='utf-8-sig')
    and '#Include ..\\src\\data\\file-identity.ahk' in (ROOT / 'scripts/test-custom-client-cache.ahk').read_text(encoding='utf-8-sig'),
)
expect(
    "Settings match launcher scale, fit owner monitor and keep accessibility controls",
    "V016SettingsScale := GetV016SettingsFitScale()" in settings_ui
    and "fit := Min(1.0, (right - left - 24) / (512 * dpi)," in settings_ui
    and "return Max(0.1, Min(GetOwnedMenuScale(), fit))" in settings_ui
    and "return Max(7, Round(value * V016SettingsScale))" in settings_ui
    and "settings.ReadabilityControl := readability" in settings_ui
    and "reduceMotionBox := {Value: settings.SavedReduceMotion}" in settings_ui,
)
expect(
    "Manual launcher scale scrolling accounts for current UI scale",
    front_layout.count("((A_ScreenDPI / 96) * LauncherScale / 100)") >= 2
    and "scale := (A_ScreenDPI / 96) * LauncherScale / 100" in front_layout,
)
expect(
    "Game Chat and Server Map share the native button gradient and continuous upright frame",
    '#Include src\\ui\\embedded-chat.ahk' in entry_script
    and "CreateLauncherChatToggle()" in bootstrap
    and 'AddStyledButton(LauncherGui, 0, 294, 45, 112, "Game Chat", ToggleLauncherChat)' in embedded_chat
    and 'ButtonFaces[LauncherChatToggle.Hwnd].IsChatTab := true' in embedded_chat
    and 'UpdateLauncherChatHover' not in controls
    and 'PaintButtonArtwork(graphics, face, height, width, shift)' not in native_renderer
    and in_order(section_between(native_renderer, 'PaintButton(wParam,', '\nPaintButtonArtwork('),
                 'PaintButtonArtwork(graphics, face, width, height, shift)',
                 'PaintLauncherChatTab(dc, width, height, labelText, textColor, shift)')
    and section_between(embedded_chat, '\nPaintLauncherChatTab(', '\nToggleLauncherChat(').count(
        'DllCall("user32\\FrameRect"') == 2
    and 'NumPut("Int", 1, "Int", 1, "Int", w - 1, "Int", h - 1, rect)' in embedded_chat
    and 'return PaintNativeRoundedButton(graphics, face, body)' in native_renderer
    and 'tab := face.HasOwnProp("IsChatTab")' in native_renderer
    and 'GdipFillRectangle' in section_between(native_renderer, '\nPaintNativeRoundedButton(', '\nPaintButtonArtwork(')
    and 'ButtonPaint.Artwork' not in native_renderer
    and 'controls\\button.png' not in native_renderer
    and 'Game Chat rim must have no exposed gap.' in launcher_smoke_tests
    and 'Side-tab vertical frame has a gap.' in launcher_smoke_tests
    and 'Side-tab face differs from shared bronze gradient.' in launcher_smoke_tests
    and 'SetLauncherHandCursor()' in section_between(native_renderer, 'ButtonWindowProc(handle,', '\nSetLauncherHandCursor()')
    and "requestedHeight := Max(9, Round(AccessibilityFontSize(21) * paintScale))" in embedded_chat
    and "availableAdvance := Max(1, baselineY - Max(2, Round(h * 0.06)))" in embedded_chat
    and 'GetTextExtentPoint32W' in section_between(embedded_chat, '\nPaintLauncherChatTab(', '\nToggleLauncherChat(')
    and 'if advance > availableAdvance' in embedded_chat
    and '"Int", baselineY, "Str", label' in embedded_chat
    and "arrowHalf := Max(4, Round(9 * paintScale))" in embedded_chat
    and "arrowHeight := Max(4, Round(10 * paintScale))" in embedded_chat,
)
server_map = (ROOT / "src/ui/server-map.ahk").read_text(encoding="utf-8-sig")
expect(
    "Public map shell is a mirrored, independent, owned launcher pullout",
    'CreateLauncherMapToggle()' in bootstrap
    and 'DisposeLauncherMapPanel()' in bootstrap
    and 'AddStyledButton(LauncherGui, 915, 294, 45, 112, "Server Map", ToggleLauncherMap)' in server_map
    and 'ButtonFaces[LauncherMapToggle.Hwnd].IsChatTab := true' in server_map
    and 'ButtonFaces[LauncherMapToggle.Hwnd].IsMapTab := true' in server_map
    and 'PaintLauncherChatTab(dc, width, height, labelText, textColor, shift, true)' in native_renderer
    and 'face.HasOwnProp("IsMapTab") ? LauncherMapOpen' in native_renderer
    and 'LauncherSideTabDirection(mirrored ? LauncherMapOpen : LauncherChatOpen, mirrored)' in embedded_chat
    and 'return (isOpen ? -1 : 1) * (isMap ? -1 : 1)' in server_map
    and 'LauncherSideTabDirection(false, true) != -1' in launcher_smoke_tests
    and 'LauncherSideTabDirection(true, true) != 1' in launcher_smoke_tests
    and 'lanes := GetLauncherMapTabLanes(w, metrics.Height, paintScale)' in embedded_chat
    and 'captionPad := Max(pad + 1, Round(6 * paintScale))' in embedded_chat
    and 'availableWidth := lanes.AvailableCaptionWidth' in embedded_chat
    and 'while (metrics.Height > availableWidth || metrics.Advance > availableMapAdvance) && fittedHeight > 1' in embedded_chat
    and 'mapMetrics := MeasureLauncherChatCaption(LauncherMapToggle, scale)' in launcher_layout
    and 'LauncherMapToggle.Text != "Server Map"' in launcher_smoke_tests
    and 'for sideTab in [LauncherChatToggle, LauncherMapToggle]' in launcher_smoke_tests
    and 'baselineY := GetLauncherMapCaptionBaseline(h, metrics.Advance, shift)' in embedded_chat
    and 'return Round((h + mapAdvance) / 2) + shift' in embedded_chat
    and 'Map caption must remain vertically centered.' in launcher_smoke_tests
    and 'Map caption must retain its inward left-edge inset.' in launcher_smoke_tests
    and 'captionX := captionPad' in embedded_chat
    and 'arrowLeft := Min(arrowRight - 2, captionX + captionHeight + pad)' in embedded_chat
    and 'Map arrow must follow the caption without overlap.' in launcher_smoke_tests
    and 'GdipCreateTexture' in server_map and 'GdipImageRotateFlip' in server_map
    and 'MapFrameNoise(&seed' in server_map
    and 'GdipDrawRectangleI' in server_map
    and 'RenderLauncherMapFrame(panel.MapTexture, w, h, scale, headerBottom)' in server_map
    and 'Map frame is not a native-size composed bitmap.' in launcher_smoke_tests
    and 'Unchanged map layout recreated its frame bitmap.' in launcher_smoke_tests
    and 'sideWidth := Max(leftSpace, rightSpace)' in server_map
    and 'if sideWidth >= Min(220, Round(480 * 0.5))' in server_map
    and 'fit := Min(fit, sideWidth / 480)' in server_map
    and 'dockRight := rightSpace >= w || (leftSpace < w && rightSpace >= leftSpace)' in server_map
    and 'x := dockRight ? owner.R + gap : owner.L - gap - w' in server_map
    and 'x := Max(work.L, Min(work.R - w, x))' in server_map
    and 'return {Available: false}' in server_map
    and 'allowOwnerMove' not in server_map
    and 'SetWindowPos", "Ptr", LauncherGui.Hwnd' not in server_map
    and 'Map must prefer the right and switch sides without shrinking when space permits.' in launcher_smoke_tests
    and 'Map must stay open and clamp to the work area when neither side fits.' in launcher_smoke_tests
    and 'Map edge movement must retain a usable on-screen placement.' in launcher_smoke_tests
    and 'Visible Map must remain inside its monitor work area.' in launcher_smoke_tests
    and 'LauncherMapToggle.Move(mx, ty, tw, th)' in launcher_layout
    and "Drak's Server Map" in server_map
    and 'MapViewport := panel.Add("Text"' in server_map
    and 'SendLauncherChatCommand' not in server_map and 'EmbeddedChatPid' not in server_map
    and 'StartLauncherMapBrowser(LauncherMapPanel)' in server_map
    and 'SetLauncherMapOpen(!LauncherMapOpen, false)' in launcher_smoke_tests
    and 'LauncherMapPanel.MapBrowserStarted || LauncherMapPanel.MapBrowserPid' in launcher_smoke_tests
    and 'SetTimer(SyncLauncherMapPanel, 0)' in server_map
    and 'SetTimer(SyncLauncherMapPanel, 16)' in server_map
    and 'OnMessage(0x0003, LauncherMapOwnerMoved)' in server_map
    and server_map.count('OnMessage(0x0003, LauncherMapOwnerMoved, 0)') == 2
    and 'if LauncherMapOpen && IsObject(LauncherGui) && hwnd = LauncherGui.Hwnd' in server_map
    and 'finally syncing := false' in server_map
    and 'Map movement notification did not translate the panel.' in launcher_smoke_tests
    and 'Map manual placement geometry failed.' in launcher_smoke_tests
    and 'Map saved bounds must validate.' in launcher_smoke_tests
    and 'OnMessage(0x0201, LauncherMapFrameDown, -1)' in server_map
    and 'OnMessage(0x0203, LauncherMapFrameDown, -1)' in server_map
    and 'OnMessage(0x0020, LauncherMapFrameCursor, -1)' in server_map
    and server_map.count('OnMessage(0x0020, LauncherMapFrameCursor, 0)') == 2
    and 'panel.MapManualBounds := false' in server_map
    and 'IniWrite(value, LauncherMapPlacementFile(), "Window", "Bounds")' in server_map
    and 'if IsObject(LauncherMapPanel.MapManualBounds)' in server_map
    and 'assets/controls/map-frame.png' in resource_generator
    and 'CheckLauncherMapShell()' in launcher_smoke_tests,
)
map_host = (chat_root / "ServerMapHost.cs").read_text(encoding="utf-8-sig")
map_program = (chat_root / "Program.cs").read_text(encoding="utf-8-sig")
expect(
    "Map loading text uses a larger shared theme font on both native and browser-host surfaces",
    'using var loadingFont = GameChatTypography.ThemeFont(16, FontStyle.Regular);' in map_host
    and 'Font = loadingFont, Text = "Loading map..."' in map_host
    and 'status.Font = loadingFont;\n                status.Text = "Loading map...";' in map_host
    and 'status.Font = window.Font;\n                status.Text = "Map unavailable. Click to retry.";' in map_host
    and 'size := text = "Loading map..." ? 16 : 12' in server_map
    and 'AccessibilityFontSize(size) * panel.MapStatusScale * 96 / A_ScreenDPI' in server_map
    and 'SetLauncherMapViewportStatus(panel, "Loading map...")' in server_map
    and 'SetLauncherMapViewportStatus(panel, panel.MapViewport.Text)' in server_map
    and 'Map loading text must fit its viewport.' in launcher_smoke_tests,
)
expect(
    "Public map uses a separate unauthenticated browser and a bounded native viewport",
    'https://map.nerevarineprophecies.com/' in map_host
    and in_order(map_program, 'args[0] == "--server-map"', 'ServerMapHost.Run(args)', 'new GameChatWindow(')
    and 'Path.Combine(GameChatWindow.ChatDataRoot, "map-webview2")' in map_host
    and 'GetWindow(handle, 4) != frame' in map_host
    and 'GetWindowThreadProcessId(viewport, out uint actualPid)' in map_host
    and 'SetNativeWindowOwner(handle, frame)' in map_host
    and 'SetParent(' not in map_host
    and 'GetWindowRect(viewport, out var rect)' in map_host
    and 'Timer { Interval = 16 }' in map_host
    and 'SetWindowPos(handle, IntPtr.Zero, rect.Left, rect.Top, width, height,' in map_host
    and 'protected override bool ShowWithoutActivation => true;' in map_host
    and 'WS_EX_NOACTIVATE | WS_EX_TRANSPARENT' in map_host
    and 'if (!window.Visible || !IsWindowVisible(handle))' in map_host
    and 'window.Show(frameOwner);' in map_host
    and 'if (window.Visible) window.Hide();' in map_host
    and in_order(map_host, 'status.Hide();', 'candidate.Show();', 'candidate.BringToFront();')
    and 'core.NavigationStarting += (_, e) => e.Cancel = !IsMapUri(e.Uri);' in map_host
    and 'core.NewWindowRequested += (_, e) => e.Handled = true;' in map_host
    and 'core.DownloadStarting += (_, e) => e.Cancel = true;' in map_host
    and 'CoreWebView2PermissionState.Deny' in map_host
    and 'core.Settings.IsWebMessageEnabled = false;' in map_host
    and 'core.Settings.AreHostObjectsAllowed = false;' in map_host
    and 'core.Settings.IsPasswordAutosaveEnabled = false;' in map_host
    and 'core.Settings.IsGeneralAutofillEnabled = false;' in map_host
    and 'DiscordUserDataFolder' not in map_host and 'discordEnvironment' not in map_host
    and 'ExecuteScriptAsync' not in map_host and 'AddHostObjectToScript' not in map_host
    and '--check-map-policy' in windows_build
)
map_filters = (chat_web / "map-filters.js").read_text(encoding="utf-8-sig")
expect(
    "Map Filters is a local presentation-only toggle preserving live filter selections",
    'GameChatWeb.Page("map-filters.js").Value' in map_host
    and in_order(map_host, 'core.AddScriptToExecuteOnDocumentCreatedAsync(FilterPresentation.Value)', 'core.Navigate(MapUrl);')
    and 'window.top !== window || location.origin !== "https://map.nerevarineprophecies.com"' in map_filters
    and 'button.textContent = "Filter"' in map_filters
    and 'right:"6px", bottom:"6px"' in map_filters
    and 'function isLeafletPrefixOnly(control)' in map_filters
    and '.leaflet-bottom.leaflet-right .leaflet-control-attribution' in map_filters
    and 'control.textContent.trim() !== "Leaflet" || control.children.length !== 1' in map_filters
    and 'if (isLeafletPrefixOnly(control))' in map_filters
    and 'control.style.setProperty("display", "none", "important")' in map_filters
    and 'syncMapAttribution()' in map_filters
    and '"margin-right": clearance + "px"' in map_filters
    and '"border-radius":"0"' in map_filters
    and 'background:"transparent"' in map_filters
    and '"border-image-source": texture.startsWith("data:image/png;base64,")' in map_filters
    and '"border-image-slice":"5", "border-image-repeat":"round"' in map_filters
    and 'linear-gradient(' not in map_filters
    and 'opacity:' not in map_filters
    and '"font-weight":"400"' in map_filters
    and 'inset 0 0 0 1px #c4a367' in map_filters
    and '"min-width":"clamp(64px, 18vw, 108px)"' in map_filters
    and 'let collapsed = true' in map_filters
    and 'doc.getElementById("filter-container")' in map_filters
    and 'node === doc.body || node === doc.documentElement' in map_filters
    and 'node.querySelector(' in map_filters
    and 'setFilterVisibility(panel, collapsed, savedDisplay)' in map_filters
    and 'panel.style.removeProperty("display")' in map_filters
    and 'button.setAttribute("aria-expanded", String(!collapsed))' in map_filters
    and 'fitPanel()' in map_filters
    and 'MutationObserver(schedule)' in map_filters
    and 'window.addEventListener("resize"' in map_filters
    and 'fetch(' not in map_filters and 'postMessage(' not in map_filters
    and 'localStorage' not in map_filters and 'sessionStorage' not in map_filters
    and '.checked =' not in map_filters and 'location.reload' not in map_filters
    and '/* TES3NP_THEME_FONT_LOAD */' in map_filters
    and '/* TES3NP_MAP_BORDER_TEXTURE */' in map_filters
)
host_freshness = section_between(embedded_chat, "EnsureEmbeddedChatHostCurrent(host)", "\nWebView2RuntimeAvailable()")
expect(
    "Opening the source launcher never compiles ChatHost on the UI thread",
    "EnsureEmbeddedChatHostCurrent(host)" in embedded_chat
    and "RunWait(" not in host_freshness
    and "dotnet publish" not in host_freshness.replace("RunWait(dotnet publish)", "")
    and 'for pattern in ["\\*.cs", "\\tes3np.GameChat.csproj", "\\web\\*.*"]' in host_freshness
    and 'hostTime < A_LoopFileTimeModified' in host_freshness
    and 'sourceDir := A_ScriptDir "\\game-chat"' in host_freshness
    and "$hostProject = Join-Path $projectRoot 'game-chat\\tes3np.GameChat.csproj'" in windows_build
    and "$hostOutput = Join-Path $package 'chat-host'" in windows_build
    and "startup will not block on compilation" in host_freshness,
)
expect(
    "Loading transitions avoid compositor waits and restore prior critical state",
    "DwmFlush" not in loading_ui.replace("DwmFlush synchronously", "")
    and "previousCritical := A_IsCritical" in loading_ui
    and "finally Critical(previousCritical)" in loading_ui
    and 'try loading.Gui.Hide()' in display_refresh
    and 'finally ReleaseCapturedInterfaceFrame(loading)' in display_refresh
    and 'else\n            DestroyLoadingCard(loading)' in display_refresh,
)
expect(
    "Launcher initial sizing is hidden and subsequent displays reuse cached layout",
    '#Include src\\ui\\launcher-layout.ahk' in entry_script
    and 'LauncherGui.Show("Hide w960 h716")' in launcher_return
    and "if placement.Scale = LauncherCachedScale && DllCall" in launcher_return
    and "LauncherCachedScale := LauncherScale" in launcher_scale_apply,
)
expect(
    "Launcher Settings and Expansion Pack use the native face over the actual launcher background",
    'settingsButton := AddStyledButton(LauncherGui, 820, 684, 140, 32, "Launcher Settings", OpenLauncherSettingsV016)' in bootstrap
    and 'ButtonFaces[settingsButton.Hwnd].LauncherEdgeButton := true' in bootstrap
    and 'ButtonFaces[LauncherExpansionToggle.Hwnd].LauncherEdgeButton := true' in bootstrap
    and 'else if face.HasOwnProp("LauncherEdgeButton")' in native_renderer
    and 'DllCall("MapWindowPoints", "Ptr", handle, "Ptr", face.Window' in native_renderer
    and 'Launcher edge button corner does not match the stone background.' in launcher_smoke_tests,
)
expect(
    "Expansion loading and repair buttons use the shared face over their actual dark surfaces",
    'card.ThemedButtonBackground := 0xFF161007' in loading_ui
    and 'FillLoadingRect(dc, 2, 2, width - 2, height - 2, 0x071016)' in protected_loading_paint
    and 'dialog.BackColor := "1B140B"' in mismatch
    and 'dialog.ThemedButtonBackground := 0xFF1B140B' in mismatch
    and 'ButtonFaces[button.Hwnd].SolidBackground := gui.ThemedButtonBackground' in controls
    and '!face.HasOwnProp("SolidBackground")' in native_renderer
    and 'else if face.HasOwnProp("SolidBackground")' in native_renderer
    and 'CheckSolidButtonBackdrop(ExpansionAutoCancelButton, 0x071016)' in launcher_smoke_tests
    and 'CheckSolidButtonBackdrop(probeButton, 0x0B141B)' in launcher_smoke_tests
    and 'CheckSolidSurfaceButtonFixtures()' in section_between(launcher_smoke_tests, '\nCheckLiveControlPresentation(', '\nCheck')
    and 'button.Enabled := false' in section_between(launcher_smoke_tests, '\nCheckSolidSurfaceButtonFixtures(', '\nCheckSolidButtonBackdrop('),
)
expect(
    "Native dialog buttons use the shared face without replacing native default-click processing",
    'dialog.Add("Button", "x148 y110 w90 h29 Default", "Confirm")' in characters_ui
    and 'StyleNativeDialogButton(dialog, confirm, 0xFFE2CEA2)' in characters_ui
    and 'StyleNativeDialogButton(dialog, cancel, 0xFFE2CEA2)' in characters_ui
    and 'confirm.OnEvent("Click", ConfirmOriginalCharacterSpecies.Bind(dialog, selected, outcome))' in characters_ui
    and 'cancel.OnEvent("Click", CloseOriginalCharacterSpeciesDialog.Bind(dialog))' in characters_ui
    and 'NativeDialogButton: true, SolidBackground: background' in controls
    and 'NativeDialogButton' in section_between(controls, '\nPressButton(', '\nReleaseButton(')
    and 'NativeDialogButton' in section_between(controls, '\nReleaseButton(', '\nActivateThemedButton(')
    and 'NativeDialogButton' in section_between(controls, '\nHandleThemedButtonKey(', '\nHandleThemedButtonFocus(')
    and '0x00F2' in section_between(native_renderer, '\nRenderButtonFace(', '\nGetSharedButtonArtworkBounds(')
    and 'CheckNativeDialogButtonFace(dc)' in launcher_smoke_tests
    and 'Themed native button lost its default pushbutton style.' in launcher_smoke_tests
    and 'ReleaseButton(0, 0, 0x0202, handle) != ""' in section_between(launcher_smoke_tests, '\nCheckNativeDialogButtonFace(', '\nCheckLiveControlPresentation('),
)
expect(
    "Themed click recovery requires a matched captured press and rejects orphaned releases",
    "MouseGetPos(, , &pointerWindow, &pointerControl, 2)" in section_between(controls, '\nPressButton(', '\nReleaseButton(')
    and "pointerWindow != ButtonFaces[pointerControl].Window" in controls
    and 'if !PressedButton\n        return' in section_between(controls, '\nReleaseButton(', '\nActivateThemedButton(')
    and 'captured && hwnd = handle' in controls
    and 'Unmatched mouse release activated a themed button.' in launcher_smoke_tests
    and 'Disabled modal owner accepted themed input.' in launcher_smoke_tests
    and 'Matched themed mouse click did not activate exactly once.' in launcher_smoke_tests
    and 'Capture loss allowed an orphaned release to activate.' in launcher_smoke_tests,
)

catalog_monitor_source = (ROOT / "src" / "ui" / "extension-catalog.ahk").read_text(encoding="utf-8-sig")
expect(
    "Extension Browser caption and full introduction preserve the shared measured Book alignment",
    '"Extension Browser", SwitchOfficialCatalogTab.Bind(true)' in catalog_monitor_source
    and 'BookActionMetrics(page.ExtensionTabs[2], "Extension Browser", 175, 29)' in catalog_monitor_source
    and '"Browse Extensions"' not in catalog_monitor_source
    and 'CharacterBookAlignedActionY(page)' in catalog_monitor_source
    and 'CharacterBookAlignedActionY(CharacterPage)' in characters_ui
    and 'Extension Browser caption clips or differs from the approved text.' in launcher_smoke_tests
    and 'Character frames and Extension tabs do not share the top anchor below the full extension description.' in launcher_smoke_tests,
)
expect(
    "Retired extension catalog cannot monitor or dispatch in the native launcher",
    'SetTimer(StartOfficialCatalogMonitoring, -1250)' not in bootstrap
    and 'StartOfficialCatalogMonitoring(*)\n{\n    if LegacyExtensionsRetired()\n        return' in catalog_monitor_source
    and 'StartOfficialCatalogWorker(mode, entry := 0, item := 0)\n{\n    if LegacyExtensionsRetired()\n        throw Error("Extensions are retired.")' in catalog_monitor_source
    and 'RecoverOfficialExtensionUpdates()' in bootstrap,
)

automatic_update = section_between(
    update_check, "CheckForUpdateAvailability(*)", "\nHasSeenUpdateAutoPreview(version)"
)
expect(
    "Automatic update check must never synchronously block the launcher UI",
    'request.Open("GET", GetUpdateManifestUrl(AppConfig.Version), true)' in automatic_update
    and "request.WaitForResponse(0)" in automatic_update
    and "SetTimer(PollStartupUpdateAvailability, 100)" in automatic_update
    and "UpdateStartupRequest := request" in automatic_update
    and "request.Abort()" in automatic_update
    and "DownloadUpdateText(" not in automatic_update
    and "SetTimer(CheckForLiveUpdateAvailability, 60000)" in bootstrap
    and "RequestLauncherUpdateAvailability(false)" in automatic_update
    and "if startup\n                if !HasSeenUpdateAutoPreview(manifest.version)" in automatic_update
    and "CancelLauncherAvailabilityRequest()" in automatic_update
    and "CountLauncherOfferUnread(LauncherPublishedVersions, AppConfig.Version, manifest.version)" in automatic_update
    and "ParseAndValidateUpdateManifest(request.ResponseText, AppConfig.Version)" in automatic_update
    and 'request.SetTimeouts(5000, 5000, 10000, 10000)' in automatic_update
    and 'SetTimer(CheckForUpdateAvailability, -250)' in bootstrap
    and 'CanShowDevelopmentReleaseReview' not in bootstrap
    and 'ShowDevelopmentReleaseReview' not in bootstrap
    and 'CheckDevelopmentReviewExecutablePaths()' not in launcher_smoke_tests
    and 'SetTimer(CleanupStaleLauncherData, -1000)' in bootstrap,
)
expect(
    "WinForms first show stays compositor-cloaked until initial dock and saved visibility are ready",
    'const int DWMWA_CLOAK = 13;' in source
    and 'protected override bool ShowWithoutActivation => startupPresentationPending;' in chat_window
    and 'protected override void OnHandleCreated(EventArgs e)' in source
    and 'if (startupPresentationPending)\n            SetStartupWindowCloak(true);' in source
    and 'DwmSetWindowAttribute(Handle, DWMWA_CLOAK, ref value, sizeof(int))' in source
    and 'SetChatOpen(chatDisplayMode == "Always Shown");\n        // The owner, layout and saved visibility are now authoritative.' in source
    and 'startupPresentationPending = false;\n            SetStartupWindowCloak(false);' in source
    and in_order(
        source, 'SetChatOpen(chatDisplayMode == "Always Shown");', 'SetStartupWindowCloak(false);',
    ),
)
expect(
    "Chat Host docking preserves positioning while recording blocking phases",
    'Log("STARTUP | Dock begin");' in source
    and 'Log("STARTUP | Setting native owner");' in source
    and 'Log("STARTUP | Owner compositor refresh begin");' in source
    and 'PositionChatWindows();' in source
    and 'WatchLauncherMovement();' in source,
)

expect(
    "Game Chat never presents an owned popup while the launcher is minimized, hidden or detached",
    'GetWindow(chat, 4) != owner' in source
    and '!IsWindowVisible(owner) || IsIconic(owner)' in source
    and 'DwmGetWindowAttribute(owner, DWMWA_CLOAKED' in source
    and in_order(section_between(source, 'internal static bool SetOwnedChatVisibility(', 'internal static int CheckChatOwnerVisibility()'),
                 '!requested || !CanPresentOwnedChat(owner, chat)', 'ShowWindow(chat, 4)',
                 'if (!CanPresentOwnedChat(owner, chat))', 'return IsWindowVisible(chat);')
    and in_order(chat_layout, 'IsIconic(owner)', 'MoveWindow(Handle, target.X',
                 'SetOwnedChatVisibility(owner, Handle, chatOpen && !discordLoginVisible);')
    and 'GameChatNative.CanPresentOwnedChat(owner, Handle))' in section_between(source, 'void NotifyForNewMessage(', 'bool MergeDiscordMessages(')
    and 'watch.Tick += (_, _) => SyncChatOwnerPresentation();' in chat_window
    and 'ShowWindow(Handle, 4)' not in section_between(source, 'void SetChatOpen(bool show)', 'void SyncChatOwnerPresentation()')
    and '--check-chat-owner-visibility' in source
    and "'--check-chat-owner-visibility'" in windows_build,
)

if errors:
    print("Chat Host architectural contract violations:")
    for error in errors:
        print(" - " + error)
    sys.exit(1)

print("Chat Host contracts verified: Roaming AppData, verified offline Happy "
      "Hour cache, authenticated live fetching, first-login chat, native "
      "movement and atomic history writes.")

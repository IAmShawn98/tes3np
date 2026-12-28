; Full-page, date-driven event artwork. Independent of the right-side
; carousel and real Happy Hour detection. No clock override or replay UI.
SelectLauncherFullPageEvent(month := unset)
{
    if !IsSet(month)
        month := A_MM
    return (month + 0 = 12) ? "christmas" : ""
}

LauncherFullPageEventArtwork(key)
{
    if key != "christmas"
        throw Error("Unknown full-page event artwork.")
    base := A_ScriptDir "\assets\christmas"
    return {Backdrop: base "\background.png", Face: base "\jiub.png",
        HappyFace: base "\jiub-happy-hour.png"}
}

StepLauncherFullPageEvent(progress, target, elapsed)
{
    step := Max(0, elapsed) / 1200
    return target ? Min(1.0, progress + step) : Max(0.0, progress - step)
}

LauncherFullPageEventOpacity(progress)
{
    t := Max(0.0, Min(1.0, progress))
    return t * t * (3 - 2 * t)
}

LauncherFullPageEventTransitioning(state)
{
    return state.EventProgress != (state.EventTarget ? 1 : 0)
}

AdvanceLauncherFullPageEvent(state, elapsed)
{
    desired := state.EventFailed ? "" : SelectLauncherFullPageEvent()
    state.EventTarget := desired != ""
    if state.EventTarget && state.EventKey = ""
        state.EventKey := desired
    previous := state.EventProgress
    state.EventProgress := StepLauncherFullPageEvent(previous, state.EventTarget, elapsed)
    if !state.EventProgress && !state.EventTarget
    {
        state.EventKey := ""
        ReleaseLauncherFullPageEventFrame(state)
    }
    return previous != state.EventProgress
}

; Draw the immutable seasonal frame with one opacity, so the backdrop,
; snowflakes and matching face fade together. No captured screen pixels.
DrawLauncherFullPageImageAlpha(graphics, image, x, y, w, h, alpha)
{
    if alpha <= 0
        return
    if alpha >= 1
    {
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipDrawImageRectI", "Ptr", graphics, "Ptr", image,
            "Int", x, "Int", y, "Int", w, "Int", h))
        return
    }
    attributes := 0
    try
    {
        matrix := Buffer(100, 0)
        for offset in [0, 24, 48, 96]
            NumPut("Float", 1.0, matrix, offset)
        NumPut("Float", alpha, matrix, 72)
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipCreateImageAttributes", "Ptr*", &attributes))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipSetImageAttributesColorMatrix", "Ptr", attributes,
            "Int", 1, "Int", 1, "Ptr", matrix, "Ptr", 0, "Int", 0))
        sw := 0, sh := 0
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipGetImageWidth", "Ptr", image, "UInt*", &sw))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipGetImageHeight", "Ptr", image, "UInt*", &sh))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipDrawImageRectRectI", "Ptr", graphics, "Ptr", image,
            "Int", x, "Int", y, "Int", w, "Int", h,
            "Int", 0, "Int", 0, "Int", sw, "Int", sh,
            "Int", 2, "Ptr", attributes, "Ptr", 0, "Ptr", 0))
    }
    finally
        if attributes
            DllCall("gdiplus\GdipDisposeImageAttributes", "Ptr", attributes)
}

; One frame only, keyed by physical dimensions and verified HH banner state.
; No new HWNDs, no timer per decoration, no mutation of the original assets.
EnsureLauncherFullPageEventFrame(state, happy)
{
    if state.EventFrame && state.EventWidth = state.Width
        && state.EventHeight = state.Height && state.EventFrameHappy = happy
        return
    assets := LauncherFullPageEventArtwork(state.EventKey)
    frame := 0, graphics := 0, backdrop := 0, face := 0
    try
    {
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipLoadImageFromFile", "WStr", assets.Backdrop, "Ptr*", &backdrop))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipLoadImageFromFile", "WStr",
            happy ? assets.HappyFace : assets.Face, "Ptr*", &face))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", state.Width, "Int", state.Height,
            "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &frame))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", frame, "Ptr*", &graphics))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 7))
        CheckLauncherCarouselGdi(DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0xFF272722))
        DrawLauncherFullPageImageAlpha(graphics, backdrop, 0, 0, state.Width, state.Height, 1)
        ; Background is at y -4; approved existing Jiub rectangle is
        ; x438 y84 w120 h135 in launcher coordinates (y88 in the image).
        x := Round(438 * state.Width / 960), y := Round(88 * state.Height / 720)
        w := Round(558 * state.Width / 960) - x, h := Round(223 * state.Height / 720) - y
        DrawLauncherFullPageImageAlpha(graphics, face, x, y, w, h, 1)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        graphics := 0
        ReleaseLauncherFullPageEventFrame(state)
        state.EventFrame := frame, frame := 0
        state.EventWidth := state.Width, state.EventHeight := state.Height
        state.EventFrameHappy := happy
    }
    finally
    {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        for image in [face, backdrop, frame]
            if image
                DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
    }
}

PaintLauncherFullPageEvent(state, graphics)
{
    global HappyHourBannerVisible
    if !state.EventProgress || state.EventFailed
        return
    try
    {
        EnsureLauncherFullPageEventFrame(state, !!HappyHourBannerVisible)
        DrawLauncherFullPageImageAlpha(graphics, state.EventFrame, 0, 0,
            state.Width, state.Height, LauncherFullPageEventOpacity(state.EventProgress))
    }
    catch Error as err
    {
        ; Optional season fails closed, leaving the existing carousel frame.
        ; Do not change the banner, particles, date or owner data.
        state.EventFailed := true
        state.EventProgress := 0.0
        state.EventTarget := false
        state.EventKey := ""
        ReleaseLauncherFullPageEventFrame(state)
        try LogLauncherEvent("UI | Full-page event artwork unavailable: " err.Message)
    }
}

ReleaseLauncherFullPageEventFrame(state)
{
    if state.EventFrame
        DllCall("gdiplus\GdipDisposeImage", "Ptr", state.EventFrame)
    state.EventFrame := 0, state.EventWidth := 0, state.EventHeight := 0
    state.EventFrameHappy := false
}

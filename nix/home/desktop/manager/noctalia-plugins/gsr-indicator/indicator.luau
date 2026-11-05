--!nonstrict

local function applyStatus(status)
    if type(status) ~= "table" or not status.known then
        barWidget.setGlyph("video-off")
        barWidget.setGlyphColor("on_surface_variant")
        barWidget.setColor("on_surface_variant")
        barWidget.setText("")
        barWidget.setTooltip("GPU Screen Recorder: unknown")
    elseif status.recording and status.replay then
        barWidget.setGlyph("video")
        barWidget.setGlyphColor("error")
        barWidget.setColor("error")
        barWidget.setText("Replay")
        barWidget.setTooltip("GPU Screen Recorder: recording and replay active")
    elseif status.recording then
        barWidget.setGlyph("video")
        barWidget.setGlyphColor("error")
        barWidget.setColor("error")
        barWidget.setText("")
        barWidget.setTooltip("GPU Screen Recorder: recording active")
    elseif status.replay then
        barWidget.setGlyph("repeat")
        barWidget.setGlyphColor("secondary")
        barWidget.setColor("secondary")
        barWidget.setText("")
        barWidget.setTooltip("GPU Screen Recorder: replay active")
    else
        barWidget.setGlyph("video")
        barWidget.setGlyphColor("on_surface")
        barWidget.setColor("on_surface")
        barWidget.setText("")
        barWidget.setTooltip("GPU Screen Recorder: inactive")
    end
    barWidget.setVisible(true)
end

applyStatus(noctalia.state.get("status"))
noctalia.state.watch("status", applyStatus)

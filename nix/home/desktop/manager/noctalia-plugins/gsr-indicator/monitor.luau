--!nonstrict

local inFlight = false

noctalia.setUpdateInterval(2000)
noctalia.state.set("status", { known = true, recording = false, replay = false })

function update()
    if inFlight then return end
    inFlight = true

    noctalia.runAsync("pgrep --full --list-full '[g]pu-screen-recorder .*-w'", function(result)
        inFlight = false
        if result.exitCode ~= 0 or not result.stdout or result.stdout == "" then
            noctalia.state.set("status", { known = true, recording = false, replay = false })
            return
        end

        local recording = false
        local replay = false

        for line in result.stdout:gmatch("[^\r\n]+") do
            if line:match("gpu%-screen%-recorder") and line:match(" %-w ") then
                if line:match(" %-r ") then
                    replay = true
                else
                    recording = true
                end
            end
        end

        noctalia.state.set("status", { known = true, recording = recording, replay = replay })
    end)
end

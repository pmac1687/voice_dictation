-- Voice Agent — Hammerspoon hotkey integration
-- Hold Ctrl+Shift+Space to record, release to transcribe → clipboard.
-- Cmd+V to paste wherever you want.

require("hs.ipc")

local voiceAgentPath = os.getenv("HOME") .. "/voice-agent"
local logDir = voiceAgentPath .. "/logs"
local recording = false
local recordTask = nil
local sourceApp = nil
local recordStartTime = nil
local MAX_RECORD_SECONDS = 300

-- Ensure log directory exists
os.execute("mkdir -p " .. logDir)

-- Utility: shell-escape a string for safe embedding in bash -c
local function shellescape(str)
    return "'" .. str:gsub("'", "'\\''") .. "'"
end

-- Log a dictation to the daily log file for later analysis
local function logDictation(appName, rawText, enhancedText, meta)
    local ok, err = pcall(function()
        local timestamp = os.date("%Y-%m-%d %H:%M:%S")
        local dateStr = os.date("%Y-%m-%d")
        local logFile = logDir .. "/" .. dateStr .. ".jsonl"

        local entry = hs.json.encode({
            ts = timestamp,
            app = appName,
            raw = rawText,
            enhanced = enhancedText,
            meta = meta or {}
        }) .. "\n"

        local f = io.open(logFile, "a")
        if f then
            f:write(entry)
            f:close()
        else
            print("Voice Agent: failed to open log file: " .. logFile)
        end
    end)
    if not ok then
        print("Voice Agent: logDictation error: " .. tostring(err))
    end
end

-- Save the WAV for bug reporting: cp /tmp/voice_input.wav → logs/debug-<timestamp>.wav
local function saveDebugWav()
    local ts = os.date("%Y%m%d-%H%M%S")
    local dest = logDir .. "/debug-" .. ts .. ".wav"
    os.execute("cp /tmp/voice_input.wav " .. shellescape(dest) .. " 2>/dev/null")
    return dest
end

-- Start recording
local function startRecording()
    if recording then return end
    recording = true

    -- Capture the focused app NOW, before anything changes
    local app = hs.application.frontmostApplication()
    sourceApp = app

    hs.alert.show("🎙 Recording...", 999)

    recordStartTime = hs.timer.absoluteTime()

    recordTask = hs.task.new(voiceAgentPath .. "/record.sh",
        function(exitCode, stdOut, stdErr)
            -- sox exited on its own (max duration cap or crash) — auto-stop
            if recording then
                print("Voice Agent: sox exited on its own (exit " .. tostring(exitCode) .. "), auto-stopping")
                stopRecording()
            end
        end,
        {"/tmp/voice_input.wav", tostring(MAX_RECORD_SECONDS)}
    )
    recordTask:start()
end

-- Stop recording and process (fully async — never blocks the runloop)
local function stopRecording()
    if not recording then return end
    recording = false

    hs.alert.closeAll()

    -- Kill the sox recording process
    if recordTask and recordTask:isRunning() then
        recordTask:terminate()
    end

    -- Calculate recording duration
    local durationSec = 0
    if recordStartTime then
        durationSec = math.floor((hs.timer.absoluteTime() - recordStartTime) / 1e9 * 10 + 0.5) / 10
    end
    local hitMaxDuration = durationSec >= (MAX_RECORD_SECONDS - 1)

    local appName = sourceApp and sourceApp:name() or "Terminal"
    local capturedSourceApp = sourceApp

    -- Build meta with duration info
    local meta = { duration_sec = durationSec }
    if hitMaxDuration then
        meta.warning = "max_duration_reached"
    end

    -- Small delay to let the wav file finalize, then async pipeline
    hs.timer.doAfter(0.3, function()
        hs.alert.show("⏳ Transcribing...", 30)

        -- Step 1: Transcribe (async via hs.task)
        local transcribeTask = hs.task.new(voiceAgentPath .. "/transcribe.sh",
            function(exitCode, rawText, stderr)
                local ok, err = pcall(function()
                    if not rawText or rawText:match("^%s*$") then
                        hs.alert.closeAll()
                        hs.alert.show("No speech detected", 2)
                        meta.error = "no_speech"
                        logDictation(appName, "", "", meta)
                        return
                    end

                    rawText = rawText:gsub("^%s+", ""):gsub("%s+$", "")

                    -- Step 2: Enhance (async via hs.task)
                    local enhanceTask = hs.task.new("/usr/bin/python3",
                        function(enhExitCode, result, enhStderr)
                            local ok2, err2 = pcall(function()
                                if result then
                                    result = result:gsub("^%s+", ""):gsub("%s+$", "")
                                end

                                hs.alert.closeAll()

                                if result and #result > 0 then
                                    hs.pasteboard.setContents(result)
                                    hs.alert.show("✓ Copied — Cmd+V to paste", 2)
                                    logDictation(appName, rawText, result, meta)

                                    if capturedSourceApp then
                                        capturedSourceApp:activate()
                                    end
                                else
                                    hs.pasteboard.setContents(rawText)
                                    hs.alert.show("✓ Raw copied — Cmd+V to paste", 2)
                                    meta.fallback = true
                                    logDictation(appName, rawText, rawText, meta)
                                end
                            end)
                            if not ok2 then
                                hs.alert.closeAll()
                                hs.alert.show("⚠ Enhance error", 3)
                                print("Voice Agent: enhance error: " .. tostring(err2))
                                hs.pasteboard.setContents(rawText)
                                meta.error = tostring(err2)
                                logDictation(appName, rawText, "", meta)
                            end
                        end,
                        {voiceAgentPath .. "/enhance.py", rawText, appName}
                    )
                    enhanceTask:start()
                end)
                if not ok then
                    hs.alert.closeAll()
                    hs.alert.show("⚠ Transcribe error", 3)
                    print("Voice Agent: transcribe error: " .. tostring(err))
                    local debugPath = saveDebugWav()
                    meta.error = tostring(err)
                    logDictation(appName, "", "", meta)
                end
            end,
            {"/tmp/voice_input.wav", appName}
        )
        transcribeTask:start()
    end)
end

-- Debug command: Ctrl+Shift+D — save current WAV + log for bug report
hs.hotkey.bind({"ctrl", "shift"}, "d", function()
    local debugPath = saveDebugWav()
    hs.alert.show("Debug WAV saved: " .. debugPath, 3)
    print("Voice Agent: debug WAV saved to " .. debugPath)
end)

-- Bind Ctrl+Shift+Space: hold to record, release to process
hs.hotkey.bind({"ctrl", "shift"}, "space", function()
    startRecording()
end, function()
    stopRecording()
end)

-- Also provide a tap-to-toggle alternative: Ctrl+Shift+R
local toggleRecording = false
hs.hotkey.bind({"ctrl", "shift"}, "r", function()
    if not toggleRecording then
        toggleRecording = true
        startRecording()
    else
        toggleRecording = false
        stopRecording()
    end
end)

print("Voice Agent loaded. Ctrl+Shift+Space (hold) | Ctrl+Shift+R (toggle) | Ctrl+Shift+D (debug save)")

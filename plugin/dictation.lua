local HOME = maki.uv.os_homedir()
local FFMPEG = maki.uv.os_getenv("MAKI_FFMPEG") or "/opt/homebrew/bin/ffmpeg"
local INPUT = maki.uv.os_getenv("MAKI_MIC") or ":1"
local ROOT = (maki.env.state_dir() or (HOME .. "/.local/state/maki")) .. "/maki-speech"
local PY = ROOT .. "/.venv/bin/python"
local SCRIPT = ROOT .. "/transcribe_cli.py"
local MODEL = maki.uv.os_getenv("MAKI_STT_MODEL")
  or (HOME .. "/.omp/agent/cache/tiny-models/csukuangfj2/sherpa-onnx-nemotron-speech-streaming-en-0.6b-160ms-int8-2026-04-25")
local PCM = "/tmp/maki-dict.pcm"
local PIDFILE = "/tmp/maki-dict.pid"
local MAX_SECONDS = 600
local job = nil
local STYLE = maki.ui.theme_style("warning") and "warning" or nil

local TRANSCRIBE = [[
import sys
import wave

import numpy as np
import sherpa_onnx

MODEL = sys.argv[2]


def transcribe(path):
    if path.endswith(".pcm"):
        samples = np.frombuffer(open(path, "rb").read(), dtype=np.int16)
    else:
        with wave.open(path, "rb") as w:
            if w.getframerate() != 16000:
                raise SystemExit(f"expected 16 kHz wav, got {w.getframerate()}")
            samples = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16)
    samples = samples.astype(np.float32) / 32768.0
    rec = sherpa_onnx.OnlineRecognizer.from_transducer(
        tokens=f"{MODEL}/tokens.txt",
        encoder=f"{MODEL}/encoder.int8.onnx",
        decoder=f"{MODEL}/decoder.int8.onnx",
        joiner=f"{MODEL}/joiner.int8.onnx",
        num_threads=4,
        sample_rate=16000,
        feature_dim=80,
        decoding_method="greedy_search",
    )
    stream = rec.create_stream()
    stream.accept_waveform(16000, samples)
    stream.accept_waveform(16000, np.zeros(8000, dtype=np.float32))
    stream.input_finished()
    while rec.is_ready(stream):
        rec.decode_stream(stream)
    return rec.get_result(stream).strip()


print(transcribe(sys.argv[1]))
]]

local function show_status(text)
  if text then
    maki.ui.status_segment({ id = "dictation", text = text, style = STYLE })
  else
    maki.ui.status_segment({ id = "dictation", remove = true })
  end
end

local function ready()
  return maki.fs.metadata(SCRIPT) ~= nil and maki.fs.metadata(PY) ~= nil
end

local function setup()
  maki.fs.mkdir(ROOT, { parents = true })
  maki.fs.write(SCRIPT, TRANSCRIBE)
  maki.fn.jobstart({
    "bash", "-c",
    "uv venv --python 3.11 " .. ROOT .. "/.venv && uv pip install --python " .. PY .. " sherpa-onnx numpy",
  }, { scope = "plugin", stdout = false, stderr = false })
  maki.ui.flash("speech: installing the transcriber")
end

local function start()
  if not ready() then
    maki.ui.flash("speech: run /speech-setup first")
    return
  end
  maki.api.exec_autocmds("SpeechStop")
  job = maki.fn.jobstart({
    "bash", "-c", string.format(
      "%s -y -loglevel error -t %d -f avfoundation -i %s -ar 16000 -ac 1 -f s16le %s 2>/dev/null & echo $! > %s; wait $!",
      FFMPEG, MAX_SECONDS, INPUT, PCM, PIDFILE
    ),
  }, { scope = "plugin", stdout = false, stderr = false })
  if job then
    show_status("● dictation recording")
  else
    maki.ui.flash("dictation: recorder failed")
  end
end

local function insert(text)
  local st = maki.ui.input()
  if not st then
    return
  end
  maki.ui.input_edit({
    start = st.cursor,
    stop = st.cursor,
    text = text,
    cursor = st.cursor + #text,
    version = st.version,
    session_id = st.session_id,
  })
end

local function stop()
  if not job then
    return
  end
  job = nil
  show_status("● dictation transcribing")
  maki.fn.jobstart({ "bash", "-c", "kill -TERM $(cat " .. PIDFILE .. ") 2>/dev/null" }, { scope = "plugin", stdout = false, stderr = false })
  maki.defer_fn(function()
    maki.fn.jobstart({ PY, SCRIPT, PCM, MODEL }, {
      scope = "plugin",
      on_exit = function()
        show_status(nil)
      end,
      on_stdout = function(_, line)
        local text = line:gsub("^%s+", ""):gsub("%s+$", "")
        if text ~= "" then
          insert(text)
        end
      end,
      on_stderr = function(_, line)
        maki.log.warn("dictation: " .. line)
      end,
    })
  end, 400)
end

local function toggle()
  if job then
    stop()
  else
    start()
  end
end

maki.keymap.set("i", "<C-d>", toggle)
maki.keymap.set("n", "<C-d>", toggle)

maki.api.create_autocmd("SessionEnd", {
  callback = function()
    if job then
      job = nil
      show_status(nil)
      maki.fn.jobstart({ "bash", "-c", "kill -TERM $(cat " .. PIDFILE .. ") 2>/dev/null" }, { scope = "plugin", stdout = false, stderr = false })
    end
  end,
})

maki.api.register_command({
  name = "dictate",
  description = "Start or stop dictation",
  handler = toggle,
})

maki.api.register_command({
  name = "speech-setup",
  description = "Install the dictation transcriber",
  handler = setup,
})

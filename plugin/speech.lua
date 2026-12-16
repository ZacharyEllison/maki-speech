local SAY2 = maki.uv.os_getenv("MAKI_SAY2") or (maki.uv.os_homedir() .. "/.local/bin/say2")
local VOICE = maki.uv.os_getenv("MAKI_SPEECH_VOICE") or "Aidan"
local RATE = maki.uv.os_getenv("MAKI_SPEECH_RATE") or "1.3"
local MAX_CHARS = 1200
local enabled = true
local seq = 0
local gen = 0
local player = nil
local synth = nil

local function strip(text)
  text = text:gsub("```.-```", " ")
  text = text:gsub("`([^`]*)`", "%1")
  text = text:gsub("%[([^%]]*)%]%([^%)]*%)", "%1")
  text = text:gsub("[*_#>|]+", " ")
  text = text:gsub("%s+", " ")
  text = text:gsub("^%s*(.-)%s*$", "%1")
  if #text > MAX_CHARS then
    text = text:sub(1, MAX_CHARS)
  end
  return text
end

local function stop_speech()
  gen = gen + 1
  local stopped = false
  if synth then
    maki.fn.jobstop(synth)
    synth = nil
    stopped = true
  end
  if player then
    maki.fn.jobstop(player)
    player = nil
    stopped = true
  end
  return stopped
end

local function speak(text)
  seq = seq + 1
  local out = string.format("/tmp/maki-speech-%d.wav", seq % 4)
  stop_speech()
  gen = gen + 1
  local mine = gen
  local id, err = maki.fn.jobstart({
    SAY2, "synthesize", "--voice", VOICE, "--rate", RATE, "--output", out, text,
  }, {
    scope = "plugin",
    stdout = false,
    stderr = false,
    on_exit = function()
      if mine ~= gen then
        return
      end
      player = maki.fn.jobstart({ "afplay", out }, { scope = "plugin", stdout = false, stderr = false })
    end,
  })
  if not id then
    maki.log.warn("speech: say2 failed: " .. tostring(err))
  end
  synth = id
end

maki.api.create_autocmd("TurnComplete", {
  callback = function(ev)
    if not enabled then
      return
    end
    if ev.data.id then
      return
    end
    local msg = ev.data.message
    if not msg or msg.role ~= "assistant" or type(msg.content) ~= "table" then
      return
    end
    local parts = {}
    for _, block in ipairs(msg.content) do
      if block.type == "tool_use" then
        return
      end
      if block.type == "text" and block.text then
        parts[#parts + 1] = block.text
      end
    end
    local text = strip(table.concat(parts, " "))
    if text ~= "" then
      speak(text)
    end
  end,
})

maki.api.create_autocmd("TurnStart", {
  callback = function()
    stop_speech()
  end,
})

maki.api.create_autocmd("TurnEnd", {
  callback = function(ev)
    if ev.data.reason == "cancelled" then
      stop_speech()
    end
  end,
})

maki.api.create_autocmd("SpeechStop", {
  callback = function()
    stop_speech()
  end,
})

local function escape(ev)
  if not stop_speech() then
    ev.fallback()
  end
end

maki.keymap.set("i", "<Esc>", escape)
maki.keymap.set("n", "<Esc>", escape)

maki.api.register_command({
  name = "speech",
  description = "Toggle spoken replies",
  handler = function()
    enabled = not enabled
    if not enabled then
      stop_speech()
    end
    maki.ui.flash("speech " .. (enabled and "on" or "off"))
  end,
})

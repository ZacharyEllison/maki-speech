# maki-speech

Spoken replies and voice dictation for the maki coding agent.

- Speech: reads each assistant reply aloud through `say2` (macOS Siri voices) and `afplay`.
- Dictation: records the microphone, transcribes it locally with sherpa-onnx, and inserts the text at the cursor.
- `<Esc>` stops a reply that is still playing. Starting dictation also stops it, so the microphone never records the speakers.

## Install

```lua
maki.pack.add({ { src = "https://github.com/ZacharyEllison/maki-speech", version = "main" } }, { confirm = false })
```

Then run `/speech-setup` once. It creates a Python venv under `~/.local/state/maki/maki-speech/` with `sherpa-onnx` and `numpy` and writes the transcriber script there.

## Keys and commands

| Key | Action |
| --- | --- |
| `<Esc>` | Stop the reply that is playing (otherwise normal Esc) |
| `<C-d>` | Start or stop dictation (shadows delete-char in insert mode) |
| `/speech` | Toggle spoken replies |
| `/dictate` | Same as `<C-d>` |
| `/speech-setup` | Install the dictation transcriber |

## Requirements

- macOS. `say2` on PATH or at `~/.local/bin/say2` (https://github.com/CaptainCodeAU/say2) for speech.
- `ffmpeg` for recording (`/opt/homebrew/bin/ffmpeg`, override with `MAKI_FFMPEG`).
- `uv` for `/speech-setup`.
- A sherpa-onnx Nemotron streaming model. Defaults to omp's cached copy at
  `~/.omp/agent/cache/tiny-models/csukuangfj2/sherpa-onnx-nemotron-speech-streaming-en-0.6b-160ms-int8-2026-04-25`;
  point `MAKI_STT_MODEL` at another directory to use it instead.

## Environment

| Variable | Default | Meaning |
| --- | --- | --- |
| `MAKI_SAY2` | `~/.local/bin/say2` | Speech binary |
| `MAKI_SPEECH_VOICE` | `Aidan` | Voice name |
| `MAKI_SPEECH_RATE` | `1.3` | Speaking rate |
| `MAKI_FFMPEG` | `/opt/homebrew/bin/ffmpeg` | Recorder |
| `MAKI_MIC` | `:1` | avfoundation input |
| `MAKI_STT_MODEL` | omp's cached Nemotron model | sherpa-onnx model directory |

## Notes

- Recording stops on its own after 10 minutes, and is killed when the session ends or the plugin reloads.
- `maki.fn.jobstop` is SIGKILL, so the recorder is stopped with SIGTERM through a pid file; otherwise ffmpeg never flushes the audio.

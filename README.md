# XTTS-v2 OpenAI Bridge

An OpenAI-compatible TTS API server backed by [XTTS-v2](https://huggingface.co/coqui/XTTS-v2), built for **AMD RDNA 4 GPUs** on Linux via ROCm. Based on [hchasens/amd-open-speech](https://github.com/hchasens/amd-open-speech), a ROCm fork of [matatonic/openedai-speech](https://github.com/matatonic/openedai-speech).

Drop-in replacement for the OpenAI `/v1/audio/speech` endpoint with **zero-shot French (and multilingual) voice cloning** from a short reference audio clip.

Runs on **port 8001**, alongside the F5-TTS bridge on 8000.

---

## Features

- **OpenAI-compatible** — `POST /v1/audio/speech`, same schema as the OpenAI API
- **Zero-shot voice cloning** — clone any voice from a 6–15 second WAV clip
- **17 languages** — French, English, German, Spanish, Italian, Portuguese, Polish, Turkish, Russian, Dutch, Czech, Arabic, Chinese, Japanese, Hungarian, Korean, Hindi
- **Cross-lingual cloning** — use an English reference to generate French speech
- **Dual model support** — `tts-1` uses fast CPU Piper voices; `tts-1-hd` uses XTTS-v2 GPU voice cloning
- **AMD RDNA 4 native** — built on `rocm/pytorch` with all CUDA-only dependencies patched out

---

## Requirements

| | Minimum |
|---|---|
| GPU | AMD RDNA 4: RX 9060 XT, RX 9070, RX 9070 XT, Radeon AI PRO R9700 |
| VRAM | 4 GB (XTTS-v2 model size) |
| ROCm | 6.4+ |
| OS | Ubuntu 22.04 or 24.04 |
| Docker | 24+ with docker compose v2 |
| Disk | ~12 GB (base image + XTTS-v2 model baked in) |

---

## Project Structure

```
xtts-bridge/
├── Dockerfile                      # AMD ROCm build with all compatibility patches
├── docker-compose.yml              # GPU passthrough, port 8001
├── speech.env                      # Runtime configuration
├── download_model.py               # Used at build time to pre-download XTTS-v2
├── patch_torchaudio.py             # Stubs torchcodec (NVIDIA-only) for ROCm
├── config/
│   ├── voice_to_speaker.yaml       # Your voice definitions (edit this)
│   ├── voice_to_speaker.default.yaml  # Fallback defaults (do not delete)
│   ├── pre_process_map.yaml        # Text pre-processing regex rules
│   └── pre_process_map.default.yaml   # Fallback defaults (do not delete)
└── voices/
    └── french_woman.wav            # Your reference audio files go here
```

---

## Quick Start

### 1. Prepare a reference voice

XTTS-v2 clones any voice from a short audio clip. No transcript needed.

```bash
# Convert any audio file to the required format: mono, 22050 Hz, 6–15 seconds
ffmpeg -i input.mp3 \
  -ac 1 -ar 22050 -sample_fmt s16 -t 10 \
  voices/french_woman.wav

# Optional: noise reduction for recordings with background noise
ffmpeg -i input.mp3 \
  -af "highpass=f=200, lowpass=f=3000, afftdn=nf=25" \
  -ac 1 -ar 22050 -sample_fmt s16 -t 10 \
  voices/french_woman.wav
```

**Tips for a good reference clip:**
- 6–15 seconds is the sweet spot (longer isn't always better)
- Clean recording — no music, background noise, or partial words
- Even speaking pace, like an interview or audiobook narration
- The intonation style of the reference transfers to the output

### 2. Register the voice in config

Edit `config/voice_to_speaker.yaml`:

```yaml
tts-1-hd:
  french_woman:
    model: xtts
    speaker: voices/french_woman.wav
    language: fr          # fr, en, de, es, it, pt, pl, tr, ru, nl, cs, ar, zh-cn, ja, hu, ko, hi
    temperature: 0.75     # 0.5 = more monotone, 1.1 = more expressive
    speed: 1.0            # 0.5–2.0
```

### 3. Build and run

```bash
docker compose build       # First build: downloads XTTS-v2 model (~1.8 GB), takes a few minutes
docker compose up
```

The server is ready when you see:
```
Uvicorn running on http://0.0.0.0:8000
```

---

## Usage

### cURL

```bash
# French voice cloning
curl http://localhost:8001/v1/audio/speech \
  -H "Content-Type: application/json" \
  -d '{
    "model": "tts-1-hd",
    "voice": "french_woman",
    "input": "Bonjour, je suis ravie de vous parler aujourd'\''hui.",
    "response_format": "mp3"
  }' \
  --output speech_fr.mp3

# Fast CPU English (no WAV needed)
curl http://localhost:8001/v1/audio/speech \
  -H "Content-Type: application/json" \
  -d '{
    "model": "tts-1",
    "voice": "alloy",
    "input": "Hello, this uses Piper TTS on CPU.",
    "response_format": "mp3"
  }' \
  --output speech_en.mp3
```

### Python (openai SDK)

```python
from openai import OpenAI

client = OpenAI(
    base_url="http://localhost:8001/v1",
    api_key="not-needed",
)

response = client.audio.speech.create(
    model="tts-1-hd",
    voice="french_woman",
    input="Bonjour, je suis ravie de vous parler.",
    response_format="mp3",
)
response.stream_to_file("output.mp3")
```

### Open WebUI

1. Settings → Audio → TTS Provider → **OpenAI**
2. API Base URL: `http://localhost:8001/v1`
3. API Key: `anything`
4. TTS Voice: `french_woman`

---

## Models

| API model | Backend | Speed | Voice cloning | Use case |
|---|---|---|---|---|
| `tts-1` | Piper TTS (CPU) | Very fast | ❌ | English fallback, low latency |
| `tts-1-hd` | XTTS-v2 (GPU) | ~3s/sentence | ✅ | Multilingual, voice cloning |

---

## Voice Configuration

`config/voice_to_speaker.yaml` maps API voice names to backends.

### XTTS-v2 voice options

```yaml
tts-1-hd:
  my_voice:
    model: xtts
    speaker: voices/my_voice.wav   # path relative to /app inside container
    language: fr                   # language code for generation

    # Optional fine-tuning (defaults shown):
    temperature: 0.75        # expressiveness: 0.5 (flat) → 1.1 (varied)
    repetition_penalty: 10   # penalise repeated patterns
    length_penalty: 1.0      # affects output length
    top_k: 50
    top_p: 0.85
    speed: 1.0               # speaking rate: 0.5–2.0
    enable_text_splitting: true
```

### Cross-lingual cloning

XTTS-v2 can generate speech in a different language than the reference:

```yaml
tts-1-hd:
  # English reference voice speaking French
  alloy_fr:
    model: xtts
    speaker: voices/alloy.wav   # English reference
    language: fr                 # generates French
```

### Intonation control

XTTS-v2 has no direct prosody controls (no SSML, no pitch curves). The most effective approach is **multiple reference clips** with different emotional styles:

```yaml
tts-1-hd:
  french_calm:
    model: xtts
    speaker: voices/french_calm.wav
    language: fr
    temperature: 0.6

  french_expressive:
    model: xtts
    speaker: voices/french_expressive.wav
    language: fr
    temperature: 1.0
```

---

## Compatibility Patches

The Dockerfile applies three patches to make XTTS-v2 work on ROCm:

**Patch 1 — `isin_mps_friendly`**
`transformers` removed `isin_mps_friendly` in a recent release. Replaced with an inline `torch.isin` lambda in `tortoise/autoregressive.py`.

**Patch 2 — torchcodec ImportError**
`TTS/__init__.py` raises `ImportError` when torchcodec (NVIDIA-only) isn't loadable. Changed to `warnings.warn` so startup continues. Coqui uses soundfile for actual audio I/O.

**Patch 3 — torchaudio torchcodec shim**
`patch_torchaudio.py` stubs `torchaudio/_torchcodec.py` and rewrites `torchaudio/__init__.py` to use a soundfile-based fallback for audio loading (same fix as the F5-TTS bridge).

---

## Troubleshooting

**`UnboundLocalError: media_type referenced before assignment`**
Your speaker WAV doesn't exist at the path listed in `voice_to_speaker.yaml`, or it's in the wrong format. XTTS silently fails and the code hits an unhandled path. Check:
```bash
docker exec xtts-bridge ls /app/voices/
docker exec xtts-bridge ffprobe /app/voices/french_woman.wav 2>&1 | grep Stream
```
The stream should show: `Audio: pcm_s16le, 22050 Hz, mono`.

**Output is noise**
The reference WAV format is wrong. Re-convert:
```bash
ffmpeg -i input.mp3 -ac 1 -ar 22050 -sample_fmt s16 -t 10 voices/french_woman.wav
```

**MIOpen workspace warnings in logs**
```
MIOpen(HIP): Warning [IsEnoughWorkspace] ...
```
Harmless. These are ROCm's kernel auto-tuning messages on first run. They disappear after the first request.

**GPU not detected**
```bash
groups $USER   # must include 'render' and 'video'
rocminfo | grep "Marketing Name"
```

**Port conflict**
Change host port in `docker-compose.yml`: `"8002:8000"`.

---

## Compared to F5-TTS Bridge (port 8000)

| | F5-TTS (8000) | XTTS-v2 (8001) |
|---|---|---|
| Voice cloning | ✅ | ✅ |
| French quality | ⭐⭐⭐ | ⭐⭐⭐⭐ |
| Speed | Faster | ~3s/sentence |
| Transcript needed | Optional (Whisper fallback) | ❌ Never |
| Long text | Chunked automatically | Built-in splitting |
| License | CC-BY-NC (model) | Coqui CPML (non-commercial) |

---

## License

The server infrastructure code is AGPL-3.0 (inherited from openedai-speech).
XTTS-v2 model weights are licensed under the [Coqui Public Model License](https://coqui.ai/cpml) (non-commercial use). For commercial use contact licensing@coqui.ai.

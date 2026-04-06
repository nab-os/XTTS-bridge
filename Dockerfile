# ─────────────────────────────────────────────────────────────────────────────
#  XTTS-v2  →  OpenAI-compatible TTS bridge
#  AMD RDNA 4 / ROCm
# ─────────────────────────────────────────────────────────────────────────────
FROM rocm/pytorch:rocm7.2.1_ubuntu22.04_py3.10_pytorch_release_2.9.1

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        curl \
        git \
        ffmpeg \
        espeak-ng \
        libsndfile1 \
        libgomp1 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Clone amd-open-speech source
RUN git clone --depth 1 https://github.com/hchasens/amd-open-speech.git .

# Install into the venv the base image already activated in PATH
RUN pip install --no-cache-dir \
        fastapi \
        "uvicorn[standard]" \
        loguru \
        pyyaml \
        soundfile \
        piper-tts==1.2.0 \
        "coqui-tts[codec]>=0.26.0"

# ── Patch 1: isin_mps_friendly removed from transformers ─────────────────────
RUN BROKEN=$(find /opt/venv -path "*/tortoise/autoregressive.py" | head -1) && \
    echo "Patching isin: $BROKEN" && \
    sed -i \
      's|from transformers.pytorch_utils import isin_mps_friendly as isin|import torch; isin = lambda elements, test_elements: torch.isin(elements, torch.tensor(test_elements, device=elements.device))|' \
      "$BROKEN"

# ── Patch 2: TTS/__init__.py raises on missing torchcodec (NVIDIA-only) ──────
RUN INIT=$(find /opt/venv -path "*/TTS/__init__.py" | head -1) && \
    echo "Patching TTS init: $INIT" && \
    sed -i \
      's|raise ImportError(TORCHCODEC_IMPORT_ERROR)|import warnings; warnings.warn(str(TORCHCODEC_IMPORT_ERROR))|' \
      "$INIT"

# ── Patch 3: stub torchaudio's torchcodec shim ───────────────────────────────
COPY patch_torchaudio.py /tmp/patch_torchaudio.py
RUN python /tmp/patch_torchaudio.py

# ── Verify import at build time ───────────────────────────────────────────────
RUN python -c "from TTS.tts.configs.xtts_config import XttsConfig; print('TTS import OK')"

# ── Pre-download XTTS-v2 model into the image ─────────────────────────────────
# Bakes the model (~1.8 GB) in so it is always available at runtime.
ENV TTS_HOME=/root/.local/share
ENV COQUI_TOS_AGREED=1
COPY download_model.py /tmp/download_model.py
RUN python /tmp/download_model.py

# ── ROCm / HIP ────────────────────────────────────────────────────────────────
ENV PYTORCH_ROCM_ARCH="gfx1201"
ENV HIP_VISIBLE_DEVICES=0
ENV USE_ROCM=1

RUN mkdir -p /app/voices /app/config

EXPOSE 8000

CMD ["bash", "startup.sh"]

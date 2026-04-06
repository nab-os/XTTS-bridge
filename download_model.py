from TTS.api import TTS
print("Downloading XTTS-v2 model...")
TTS(model_name="tts_models/multilingual/multi-dataset/xtts_v2", progress_bar=True)
print("Model download complete.")

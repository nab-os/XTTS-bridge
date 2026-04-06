import importlib.util, pathlib, re, sys

spec = importlib.util.find_spec('torchaudio')
ta_dir = pathlib.Path(spec.origin).parent

# ── 1. Stub out _torchcodec.py (keep as valid module) ────────────────────────
torchcodec_shim = ta_dir / '_torchcodec.py'
torchcodec_shim.write_text('''\
def load_with_torchcodec(*a, **kw):
    raise ImportError("torchcodec disabled: ROCm build")
def save_with_torchcodec(*a, **kw):
    raise ImportError("torchcodec disabled: ROCm build")
''')
print('Stubbed:', torchcodec_shim)

# ── 2. Patch torchaudio/__init__.py: replace the load() dispatcher ────────────
init_path = ta_dir / '__init__.py'
src = init_path.read_text()

# Find the load() function and replace its body with a soundfile-based call.
# The pattern we replace:  `return load_with_torchcodec(...)`
# with:                    `return _soundfile_load(...)`
old = 'return load_with_torchcodec('
new = 'return _fallback_load('

if old not in src:
    print("WARNING: could not find load_with_torchcodec call in __init__.py — printing context around line 86:")
    lines = src.splitlines()
    for i, l in enumerate(lines[80:95], 81):
        print(f"  {i}: {l}")
else:
    src = src.replace(old, new, 1)

    # Inject the fallback loader at the top of the file
    fallback = '''\
def _fallback_load(filepath, frame_offset=0, num_frames=-1, normalize=True,
                   channels_first=True, format=None, buffer_size=4096, backend=None,
                   **kwargs):
    """Soundfile-based audio loader used on ROCm (torchcodec is CUDA-only)."""
    import soundfile as _sf
    import torch as _torch
    data, sr = _sf.read(str(filepath), dtype="float32", always_2d=True)
    # data shape: (samples, channels) -> convert to (channels, samples)
    tensor = _torch.from_numpy(data.T)
    if not channels_first:
        tensor = tensor.T
    if frame_offset:
        tensor = tensor[..., frame_offset:]
    if num_frames > 0:
        tensor = tensor[..., :num_frames]
    return tensor, sr

'''
    src = fallback + src
    init_path.write_text(src)
    print('Patched:', init_path)

print('Done.')

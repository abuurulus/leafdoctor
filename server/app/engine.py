"""Model loading, preprocessing and the diagnosis rule.

The ONNX file comes from notebook cell 28.6 (app_model.onnx). /255, ImageNet
normalisation and the temperature are baked into it, so the server feeds raw
0-255 RGB pixels, exactly like the phone does with the TFLite twin.
The decision rule here is the single source of truth; the Flutter app mirrors it
in lib/core/verdict.dart for offline use.
"""
from __future__ import annotations

import io
import json
import os
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps, UnidentifiedImageError

HEALTHY_TOKENS = ('healthy', 'health', 'fresh', 'normal', 'disease_free')


def is_healthy(label: str) -> bool:
    return any(t in label.lower() for t in HEALTHY_TOKENS)


def crop_of(label: str) -> str:
    return label.split('__', 1)[0] if '__' in label else 'unknown'


@dataclass
class ModelBundle:
    session: object
    labels: list[str]
    size: int
    reject_below: float
    min_crop_mass: float
    version: str
    nchw: bool
    metrics: dict = field(default_factory=dict)
    reject_by_crop: dict = field(default_factory=dict)    # crop, or one class like mango__healthy -> its own minimum confidence
    likely_from: float = float('inf')                     # from here up to the sure limit: "probably"
    likely_by_crop: dict = field(default_factory=dict)
    finder: object = None                                 # rice model only: marks the leaf in front

    @property
    def crops(self) -> list[str]:
        return sorted({crop_of(l) for l in self.labels})


def load_bundle(model_dir: str | Path) -> ModelBundle:
    import onnxruntime as ort
    d = Path(model_dir)
    cfg = json.loads((d / 'app_config.json').read_text(encoding='utf-8'))
    labels = [l.strip() for l in (d / 'labels.txt').read_text(encoding='utf-8').splitlines() if l.strip()]
    so = ort.SessionOptions()
    so.intra_op_num_threads = int(os.environ.get('MODEL_THREADS', 0))      # 1 on a small host; 0 = all cores
    so.enable_cpu_mem_arena = False     # give the memory back after every photo: Render's free plan has 512 MB
    open_ = lambda f: ort.InferenceSession(str(d / f), so, providers=['CPUExecutionProvider'])
    sess = open_('app_model.onnx')
    shape = sess.get_inputs()[0].shape            # [1,3,S,S] (NCHW) or [1,S,S,3]
    nchw = shape[1] == 3
    size = int(cfg.get('input', {}).get('shape', [1, 300, 300, 3])[1])
    n_out = sess.get_outputs()[0].shape[-1]
    if isinstance(n_out, int) and n_out != len(labels):
        raise ValueError(f'model has {n_out} outputs but labels.txt has {len(labels)} lines')
    return ModelBundle(session=sess, labels=labels, size=size,
                       reject_below=float(cfg.get('reject_below_confidence', 0.70)),
                       min_crop_mass=float(cfg.get('min_crop_mass', 0.30)),
                       version=str(cfg.get('model_version') or cfg.get('split_id') or cfg.get('model', 'unknown')),
                       nchw=nchw, metrics=cfg.get('metrics', {}),
                       reject_by_crop={str(k): float(v) for k, v in cfg.get('reject_below_by_crop', {}).items()},
                       likely_from=float(cfg.get('likely_from_confidence', 'inf')),
                       likely_by_crop={str(k): float(v) for k, v in cfg.get('likely_from_by_crop', {}).items()},
                       finder=open_('finder.onnx') if (d / 'finder.onnx').exists() else None)


def open_photo(data: bytes) -> Image.Image:
    """Decoded, upright, RGB. A big JPEG is decoded at 1/2, 1/4 or 1/8 of its size, never below 1024 px: at full size
    a 48-megapixel photo takes more memory than a small server has. (The apps send 1024 px.)"""
    im = Image.open(io.BytesIO(data))
    pixels = im.width * im.height
    im.draft('RGB', (1024, 1024))
    if pixels > 50e6 or im.width * im.height > 16e6:
        raise UnidentifiedImageError('the photo has too many pixels')
    return ImageOps.exif_transpose(im).convert('RGB')


def preprocess(data: bytes, size: int, nchw: bool) -> np.ndarray:
    """Decode -> EXIF orientation -> RGB -> squash-resize (bilinear, antialiased) -> float32 0..255."""
    im = open_photo(data).resize((size, size), Image.Resampling.BILINEAR)
    x = np.asarray(im, dtype=np.float32)[None]          # 1,S,S,3
    return x.transpose(0, 3, 1, 2).copy() if nchw else x


def rice_views(bundle: ModelBundle, data: bytes) -> dict:
    """What the rice model sees, made like on the phone (lib/core/vein.dart): the whole photo, and the leaf in front turned upright."""
    import cv2
    from . import vein
    im = open_photo(data)
    im.thumbnail((1024, 1024), Image.Resampling.BOX)        # the app sends 1024 px; a bigger photo only costs time
    rgb = np.asarray(im)
    small = cv2.resize(rgb, (320, 320), interpolation=cv2.INTER_AREA)
    seen = bundle.finder.run(None, {'photo': small.transpose(2, 0, 1)[None].astype(np.float32) / 255})[0][0]
    whole = cv2.resize(rgb, (bundle.size, bundle.size), interpolation=cv2.INTER_AREA)
    blade = vein.view(rgb, vein.blade(rgb, vein.front_only(1 / (1 + np.exp(-seen)))), 256)
    return {k: v.transpose(2, 0, 1)[None].astype(np.float32) for k, v in (('whole', whole), ('blade', blade))}


def run(bundle: ModelBundle, data: bytes) -> np.ndarray:
    x = rice_views(bundle, data) if bundle.finder else \
        {bundle.session.get_inputs()[0].name: preprocess(data, bundle.size, bundle.nchw)}
    p = bundle.session.run(None, x)[0][0].astype(np.float64)
    s = p.sum()
    return p / s if s > 0 else p


def decide(labels: list[str], probs: np.ndarray, reject_below: float, crop: str | None = None,
           min_crop_mass: float = 0.30, k: int = 3, reject_by_crop: dict | None = None,
           likely_from: float = float('inf'), likely_by_crop: dict | None = None) -> dict:
    """not_sure | wrong_crop | healthy | likely | disease, plus the top-k it is based on.

    If the farmer named the crop, probabilities are renormalised inside that crop:
    the model no longer has to tell rice from cotton, only which rice disease.
    If the model puts less than `min_crop_mass` on that crop at all, the photo
    probably is not that crop and the answer is `wrong_crop`.
    Between `likely_from` and the sure limit the first guess is `likely`, but only a disease: a sick
    plant must never be called probably healthy.
    """
    reject_by_crop, likely_by_crop = reject_by_crop or {}, likely_by_crop or {}
    probs = np.asarray(probs, dtype=np.float64)
    idx = np.arange(len(labels))
    crop_mass = None
    if crop:
        keep = np.array([crop_of(l) == crop for l in labels])
        if keep.any():
            crop_mass = float(probs[keep].sum())
            idx = idx[keep]
            probs = np.where(keep, probs, 0.0)
            probs = probs / probs.sum() if probs.sum() > 0 else probs
    order = idx[np.argsort(-probs[idx])][:k]
    top = [{'label': labels[i], 'confidence': round(float(probs[i]), 4), 'healthy': is_healthy(labels[i])}
           for i in order]
    best, of, p = top[0], crop_of(top[0]['label']), float(probs[order[0]])      # p: not rounded, as on the phone
    if crop_mass is not None and crop_mass < min_crop_mass:
        verdict = 'wrong_crop'
    elif p < reject_by_crop.get(best['label'], reject_by_crop.get(of, reject_below)):
        verdict = 'likely' if not best['healthy'] and p >= likely_by_crop.get(of, likely_from) else 'not_sure'
    elif best['healthy']:
        verdict = 'healthy'
    else:
        verdict = 'disease'
    return {'verdict': verdict, 'top': top, 'crop_mass': crop_mass}

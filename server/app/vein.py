"""Vein alignment: rotate the leaf in front so that its parallel veins run vertically.
1) structure tensor on a small grey copy gives, at every pixel, the direction across the veins and how strongly the
pixels agree on it; 2) its doubled-angle average inside the front leaf gives the vein direction; 3) the front leaf
gives position and width across the veins; 4) one affine warp of the original photo."""
import cv2
import numpy as np

SIDE = 512          # long side of the grey analysis copy
ASPECT = 2.0        # crop height (along the veins) / width (across them)
MARGIN = 1.12       # crop width / blade width: keeps both leaf edges visible
MIN_LEAF = 0.03     # outlines for the training: a leaf in front covers at least this share of the photo


def vein_field(rgb):
    """-> grey-copy scale, doubled-angle field (c, s) of the vein direction, weight = sharpness x agreement."""
    h, w = rgb.shape[:2]
    k = SIDE / max(h, w)
    g = cv2.cvtColor(cv2.resize(rgb, (max(1, round(w * k)), max(1, round(h * k))), interpolation=cv2.INTER_AREA), cv2.COLOR_RGB2GRAY)
    g = cv2.GaussianBlur(g.astype(np.float32), (0, 0), 1.0)
    gx, gy = cv2.Scharr(g, cv2.CV_32F, 1, 0) / 32, cv2.Scharr(g, cv2.CV_32F, 0, 1) / 32
    a, b, c = (cv2.GaussianBlur(z, (0, 0), 6.0) for z in (gx * gx, gy * gy, gx * gy))
    e = a + b                                    # gradient energy: high only where the picture is in focus
    d = np.sqrt((a - b) ** 2 + 4 * c * c)        # coherent part of it: high where one direction dominates
    coh = d / (e + 1e-3)
    le = np.log(cv2.GaussianBlur(gx * gx + gy * gy, (0, 0), 2.5) + 1e-3); lo, hi = np.percentile(le, [25, 85])
    sharp = np.clip((le - lo) / (hi - lo + 1e-6), 0, 1)   # log scale: faint veins count, bright leaf edges cannot dominate
    # vein direction = gradient direction + 90 deg, so its doubled-angle vector is the negated gradient one
    return k, -(a - b) / (d + 1e-6), -2 * c / (d + 1e-6), sharp * coh ** 2


def front_only(leaf, rel=0.5, low=0.2, least=0.01):
    """Map of the leaf finder -> only the leaf with the highest total certainty, values 0..1 with its edge at 0.5; all zero = no leaf in front.
    A finder that is unsure gives low values everywhere, so the cut-off follows its strongest answer."""
    m = np.asarray(leaf, np.float32); top = float(m.max()); cut = min(0.5, rel * top)
    if top < low: return np.zeros_like(m)
    k, lab = cv2.connectedComponents((m > cut).astype(np.uint8), connectivity=8)
    if k < 2: return np.zeros_like(m)
    on = lab == 1 + int(np.argmax(np.bincount(lab.ravel(), m.ravel(), minlength=k)[1:]))
    return np.where(on, np.clip(m / (2 * cut), 0, 1), 0).astype(np.float32) if on.mean() >= least else np.zeros_like(m)


def blade(rgb, leaf):
    """leaf: map 0..1 of the front leaf over the whole photo, any size (front_only or an outline).
    -> dict(angle: vein direction in radians, cx, cy: window centre, width, coherence 0..1, single: one leaf in front), in input pixels."""
    k, c2, s2, w = vein_field(rgb)
    h, wd = w.shape; side = min(h, wd)
    m = cv2.resize(np.asarray(leaf, np.float32), (wd, h), interpolation=cv2.INTER_LINEAR)
    single = bool((m > 0.5).mean() >= 0.005)     # no leaf in front = a bunch of plants: use the middle of the photo
    yy, xx = np.mgrid[0:h, 0:wd].astype(np.float32); x, y = xx - (wd - 1) / 2, yy - (h - 1) / 2
    near = np.exp(-(x * x + y * y) / (2 * (0.35 * side) ** 2))      # people centre what they photograph
    ww = w * near * m if single else w * near
    C, S = (ww * c2).sum(), (ww * s2).sum()
    for _ in range(5):                           # keep only pixels that agree with the main direction, re-average
        n = np.hypot(C, S) + 1e-9
        agree = np.clip(c2 * C / n + s2 * S / n, 0, 1) ** 4
        C, S = (ww * agree * c2).sum(), (ww * agree * s2).sum()
    t = 0.5 * np.arctan2(S, C); ct, st = np.cos(t), np.sin(t)
    coherence = float(np.hypot(C, S) / (ww.sum() + 1e-9))
    u0, v0, width = 0.0, 0.0, 0.5 * side
    if single:
        on = m > 0.5; u, v = (-x * st + y * ct)[on], (x * ct + y * st)[on]      # across and along the veins
        b = np.floor((v - v.min()) / 4).astype(int); n = np.bincount(b); at = v.min() + 4 * np.arange(len(n)) + 2
        lo, hi = np.full(len(n), np.inf), np.full(len(n), -np.inf); np.minimum.at(lo, b, u); np.maximum.at(hi, b, u)
        full = n * 1.0 >= 0.35 * np.percentile(n[n > 0], 90)                    # leave out the thin tip and stray pieces
        lo, hi, at = lo[full], hi[full], at[full]
        for _ in range(3):                       # window as near the photo centre as possible, but on the leaf
            half = width * MARGIN * ASPECT / 2; a0, a1 = at[0], at[-1]
            v0 = float(np.clip(0, a0 + half, a1 - half)) if a1 - a0 > 2 * half else float((a0 + a1) / 2)
            q = np.abs(at - v0) <= half
            if not q.any(): q = np.abs(at - v0) <= np.abs(at - v0).min() + 1
            u0 = float(np.median((lo + hi)[q]) / 2); width = max(float(np.percentile((hi - lo)[q], 90)), 0.2 * side)   # floor: never a sliver
    cx, cy = (wd - 1) / 2 - u0 * st + v0 * ct, (h - 1) / 2 + u0 * ct + v0 * st
    return dict(angle=float(t), cx=float(cx / k), cy=float(cy / k), width=float(width / k), coherence=coherence, single=single)


def matrix(b, out_w, rotate=True, aspect=ASPECT):
    """2x3 affine from the photo to an out_w x (aspect*out_w) view: x runs across the blade, y along its veins."""
    s = out_w / (b['width'] * MARGIN); t = b['angle'] if rotate else np.pi / 2
    if t < 0: t += np.pi                         # 180 deg ambiguity: keep the photo's own up side up
    ax, ay = np.sin(t) * s, -np.cos(t) * s       # across the veins -> +x
    bx, by = np.cos(t) * s, np.sin(t) * s        # along the veins  -> +y
    M = np.array([[ax, ay, 0], [bx, by, 0]], np.float64)
    M[:, 2] = np.array([out_w / 2, out_w * aspect / 2]) - M[:, :2] @ np.array([b['cx'], b['cy']])
    return M


def view(rgb, b, out_w=224, rotate=True, aspect=ASPECT):
    M = matrix(b, out_w, rotate, aspect); s = np.hypot(*M[0, :2])
    src = rgb
    if s < 0.5 and min(rgb.shape[:2]) * 2 * s >= 1:      # shrink first, or the warp would skip pixels (aliasing)
        f = 2 * s; src = cv2.resize(rgb, None, fx=f, fy=f, interpolation=cv2.INTER_AREA); M = M.copy(); M[:, :2] /= f
    return cv2.warpAffine(src, M, (out_w, round(out_w * aspect)), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=(114, 114, 114))


if __name__ == '__main__':                       # self-check: stripes drawn at a known angle must be recovered
    z = np.zeros((80, 80)); z[10:70, 10:20] = .36; z[10:30, 50:60] = .4; z[0, 0] = .1
    c = front_only(z) > .5; assert c[10:70, 10:20].all() and c.sum() == 600 and not front_only(z / 3).any()      # unsure finder: the larger leaf stays
    yy, xx = np.mgrid[0:900, 0:600].astype(np.float32)
    rng = np.random.default_rng(0)
    for deg in (0, 17, 45, 73, 90, 120, 165):
        t = np.deg2rad(deg); u = -(xx - 300) * np.sin(t) + (yy - 450) * np.cos(t)
        im = np.where(np.abs(u - 20) < 90, 120 + 40 * np.sin(u / 3), 90) + rng.normal(0, 2, u.shape)
        b = blade(np.repeat(im[..., None], 3, 2).clip(0, 255).astype(np.uint8), np.abs(u - 20) < 90)
        err = abs((np.rad2deg(b['angle']) - deg + 90) % 180 - 90)
        assert err < 2 and abs(b['width'] - 180) < 12, (deg, err, b)
    print('vein.py self-check passed')

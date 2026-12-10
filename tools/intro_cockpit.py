"""The ship's cockpit for the opening cutscene, seen from inside: one 3D model, two cameras.

The rest of the game is drawn through one camera (2:1 isometric, orthographic). A cutscene needs
to sit in the pilot's seat, so this module ray-marches the same kind of SDF model through a
PERSPECTIVE camera instead (owner's request, AGENTS.md section 12). Everything else is the house
style: the shared primitives and ramps (astronaut_sprite_gen, mars_map_gen O_RAMPS), four-tone cel
shading, darker inner lines where one part passes in front of another, and the #22182c outline.

  pov    the pilot's eyes: the huge slanted windshield, the dash and its screens, the yoke and the
         pilot's own gloved hands on it, the ship's nose and its strobe out past the glass.
  osh    over the pilot's right shoulder: helmet, antenna, arms, seat, the same windshield ahead.

The cabin is dark: the game lights it. So each camera writes LAYERS, all 384x216 with the glass
see-through (alpha 0), which scripts/intro_cutscene.gd stacks and tints as the light changes:

  <cam>_base.png   every surface, cel-shaded by a soft fill: the game shows it very dark
  <cam>_glow.png   only what light through the windshield reaches (shadows cast by the frame,
                   the dash, the pilot): tinted by the planet's glow, or by re-entry fire
  <cam>_red.png    only what the two red alarm lamps in the ceiling reach
  <cam>_emit.png   only what glows on its own (screens, the antenna bulb): drawn untinted

and intro.json gets each camera's anchors in plate pixels: vanish (where the ship is heading),
window (the glass's bounding rect), alarms, strobe (the nose light), leds (console lights that
blink, with colours), screens (rects that flicker), sparks, and for osh the antenna bulb.

planet_big.png is Araxys at about 150 px radius, turning, for the view through the windshield.
"""
import math

import numpy as np

import astronaut_sprite_gen as A
import mars_map_gen as M

P_ = M.P_
OID = M.OID
W, H = 384, 216
TAU = 2 * math.pi

# ---------------------------------------------------------------- the cabin's shape
HULL_C = np.array([0.0, 3.0, 13.0])
HULL_R = np.array([28.0, 30.0, 22.0])         # the cabin's inside: an egg round the seat
HULL_T = 1.6
WIN_APEX = np.array([0.0, -8.0, 12.0])         # the windshield is every direction, seen from here,
WIN_PITCH = (math.radians(-1.5), math.radians(27.0))   # between these pitches...
WIN_YAW = math.radians(30.0)                   # ...and this far either side
EYE = np.array([0.0, 0.6, 20.4])               # inside the helmet, behind the visor
POV_LOOK = np.array([0.0, 40.0, 12.2])
OSH_EYE = np.array([13.5, -14.0, 26.5])
OSH_LOOK = np.array([-3.0, 24.0, 15.0])
GLOW_FROM = np.array([0.0, 300.0, 40.0])       # the planet's glow comes in through the glass
ALARMS = [np.array([-11.0, 7.0, 33.6]), np.array([11.0, 7.0, 33.6])]
FACE_C = np.array([0.0, 16.6, 9.2])            # the instrument face, turned up toward the pilot
FACE_R = A.rx(math.radians(-22))
SCREENS = ((-12.0, 4.4), (0.0, 4.8), (12.0, 4.4))
STALK = (np.array([2.2, -2.0, 24.4]), np.array([3.0, -2.8, 27.4]))
BULB = np.array([3.1, -2.9, 27.9])
NOSE_TIP = np.array([0.0, 62.0, 6.4])


class Shell:
    """A hollow egg: solid between two ellipsoids."""

    def __init__(self, c, inner, t):
        self.c = np.asarray(c, float)
        self.inner = A.Ellipsoid(c, inner)
        self.outer = A.Ellipsoid(c, np.asarray(inner, float) + t)

    def local(self, P):
        return P - self.c

    def __call__(self, P):
        return np.maximum(-self.inner(P), self.outer(P))


class Wedge:
    """Every point whose direction from an apex lies in a pitch band and a yaw band: the window."""

    def __init__(self, apex, pitch, yaw):
        self.apex = np.asarray(apex, float)
        lo, hi = pitch
        self.planes = [np.array([0.0, math.sin(lo), -math.cos(lo)]),    # below the sill pitch: out
                       np.array([0.0, -math.sin(hi), math.cos(hi)]),     # above the top: out
                       np.array([math.cos(yaw), -math.sin(yaw), 0.0]),   # past the right edge: out
                       np.array([-math.cos(yaw), -math.sin(yaw), 0.0])]  # past the left: out

    def local(self, P):
        return P - self.apex

    def __call__(self, P):
        q = P - self.apex
        d = np.max(np.stack([q @ n for n in self.planes]), axis=0)
        return np.maximum(d, 6.0 - q[:, 1])          # and only in front of the apex


class Cut:
    """One SDF with another carved out of it."""

    def __init__(self, a, b):
        self.a, self.b = a, b

    def local(self, P):
        return self.a.local(P)

    def __call__(self, P):
        return np.maximum(self.a(P), -self.b(P))


WINDOW = Wedge(WIN_APEX, WIN_PITCH, WIN_YAW)


def inner_point(x, z, inset=0.9):
    """A point on the cabin's inner wall, at the front, a little inside it."""
    q = 1.0 - (x / HULL_R[0]) ** 2 - ((z - HULL_C[2]) / HULL_R[2]) ** 2
    y = HULL_C[1] + (HULL_R[1] - inset) * math.sqrt(max(q, 0.0))
    s = 1.0 - inset / float(HULL_R.min())
    return np.array([x * s, y, HULL_C[2] + (z - HULL_C[2]) * s])


# ---------------------------------------------------------------- decals
def decal_hull(part, P):
    out = np.full(len(P), OID['white'])
    q = part.sdf.local(P)
    out[np.abs(q[:, 2] + 2.0) < 0.9] = OID['coral']                       # the coral strip round the cabin
    seam = (np.mod(np.arctan2(q[:, 0], q[:, 1]) * 9.0 / math.pi + 0.5, 1.0) < 0.06) & (q[:, 2] < 12.0)
    out[seam] = OID['dark']                                               # panel seams below the window
    out[WINDOW(P) > -1.8] = OID['dark']                                   # the window's rubber-dark lip
    out[q[:, 2] < -10.5] = OID['dark']                                    # the floor's kick plate
    return out


def decal_panel(part, P):
    """A dark console face with rows of little lit buttons."""
    q = part.sdf.local(P)
    out = np.full(len(P), OID['dark'])
    hx = part.sdf.half[0]
    gx = np.mod(q[:, 0] + 50.0, 2.6)
    row = np.floor((q[:, 1] + 50.0) / 2.4)
    btn = (gx < 1.1) & (np.mod(q[:, 1] + 50.0, 2.4) < 1.0) & (np.abs(q[:, 0]) < hx - 1.2)
    out[btn & (row % 3 == 0)] = OID['mustard']
    out[btn & (row % 3 == 1)] = OID['coral']
    out[btn & (row % 3 == 2)] = OID['teal']
    return out


def decal_face(part, P):
    """The instrument face: three screens and a strip of gauges."""
    q = part.sdf.local(P)
    out = np.full(len(P), OID['dark'])
    front = q[:, 1] < 0.0
    for i, (cx, w) in enumerate(SCREENS):
        scr = front & (np.abs(q[:, 0] - cx) < w) & (q[:, 2] > -1.4) & (q[:, 2] < 3.2)
        out[scr] = OID['screen']
        # what each screen shows: scan lines, and a trace (a horizon, a radar sweep, a gauge)
        u, v = q[:, 0] - cx, q[:, 2] - 0.9
        lines = scr & (np.mod(q[:, 2] + 50.0, 0.9) < 0.3)
        trace = [np.abs(v - 0.9 * np.sin(u * 0.9)) < 0.28,
                 np.abs(np.hypot(u, v + 2.2) - 3.2) < 0.25,
                 (np.abs(v) < 0.3) & (u < 1.5)][i]
        out[lines & ~trace] = OID['tglass']
        rim = front & (np.abs(q[:, 0] - cx) < w + 0.7) & (q[:, 2] > -2.0) & (q[:, 2] < 3.8) & ~scr
        out[rim] = OID['tire']
    gauge = front & (q[:, 2] < -2.6) & (np.mod(q[:, 0] + 50.0, 3.4) < 1.6) & (np.abs(q[:, 0]) < 18.0)
    out[gauge] = OID['metal']
    return out


def decal_seat(part, P):
    q = part.sdf.local(P)
    out = np.full(len(P), OID['coral'])
    out[np.abs(q[:, 0]) > part.sdf.half[0] - 1.1] = OID['dark']
    return out


def decal_helmet(part, P):
    q = part.sdf.local(P) / part.sdf.r
    out = np.full(len(P), OID['metal'])
    out[q[:, 2] < -0.72] = OID['coral']                                   # the neck ring
    out[(q[:, 1] > 0.35) & (np.abs(q[:, 0]) < 0.78) & (q[:, 2] > -0.45) & (q[:, 2] < 0.62)] = OID['darkwin']  # visor
    return out


def decal_arm(part, P):
    t = part.sdf.local(P)
    out = np.full(len(P), OID['metal'])
    out[(t > 0.84) & (t < 0.97)] = OID['coral']                           # the cuff
    return out


def decal_nose(part, P):
    t = part.sdf.local(P)
    out = np.full(len(P), OID['white'])
    q = P - part.sdf.a
    out[(np.abs(q[:, 0]) < 1.4) & (t < 0.9)] = OID['coral']               # the stripe down the nose
    out[t > 0.93] = OID['dark']
    return out


def decal_overhead(part, P):
    q = part.sdf.local(P)
    out = np.full(len(P), OID['dark'])
    sw = (np.mod(q[:, 0] + 50.0, 2.2) < 0.9) & (np.mod(q[:, 1] + 50.0, 3.0) < 1.6) & (np.abs(q[:, 0]) < part.sdf.half[0] - 1.0)
    out[sw & (q[:, 2] < 0)] = OID['metal']
    return out


# ---------------------------------------------------------------- the model
def cabin_parts(pilot):
    parts = [P_('hull', Cut(Shell(HULL_C, HULL_R, HULL_T), WINDOW), 'white', 'hull', decal_hull),
             P_('floor', A.RoundBox([0.0, 6.0, -0.6], [24.0, 22.0, 0.6], 0.3), 'tire', 'floor'),
             # the dash: its body, the instrument face turned up toward the pilot, the glare hood
             P_('dash', A.RoundBox([0.0, 21.0, 5.0], [23.0, 6.0, 5.6], 1.5), 'dark', 'dash'),
             P_('face', A.RoundBox(FACE_C, [19.0, 0.7, 4.4], 0.5, FACE_R), 'dark', 'face', decal_face),
             P_('hood', A.RoundBox([0.0, 19.4, 12.9], [20.5, 2.0, 0.6], 0.5, A.rx(math.radians(6))), 'dark', 'hood'),
             # the windshield's header beam across the top of the glass
             P_('header', A.RoundBox([0.0, 23.4, 28.4], [27.0, 2.4, 1.6], 0.8, A.rx(math.radians(-28))), 'dark', 'header'),
             P_('deck', A.RoundBox([0.0, 23.0, 11.4], [22.0, 4.0, 1.0], 0.8), 'white', 'deck'),
             # side consoles with their button rows, and the overhead switch panel
             P_('sidel', A.RoundBox([-15.5, 4.0, 8.4], [5.2, 9.0, 1.4], 0.6, A.ry(math.radians(-12))), 'dark', 'sidel', decal_panel),
             P_('sider', A.RoundBox([15.5, 4.0, 8.4], [5.2, 9.0, 1.4], 0.6, A.ry(math.radians(12))), 'dark', 'sider', decal_panel),
             P_('sidelb', A.RoundBox([-15.5, 4.0, 3.6], [4.6, 8.4, 3.6], 0.8), 'white', 'sidel'),
             P_('siderb', A.RoundBox([15.5, 4.0, 3.6], [4.6, 8.4, 3.6], 0.8), 'white', 'sider'),
             P_('over', A.RoundBox([0.0, 4.0, 34.2], [9.0, 7.0, 1.2], 0.6), 'dark', 'over', decal_overhead),
             # the yoke, and the throttles on the pedestal between the knees
             P_('column', A.RoundCone([0.0, 16.0, 7.0], [0.0, 10.9, 12.4], 1.2, 0.9), 'dark', 'yoke'),
             P_('bar', A.RoundCone([-5.0, 10.6, 12.8], [5.0, 10.6, 12.8], 0.8, 0.8), 'dark', 'yoke'),
             P_('gripl', A.RoundCone([-5.0, 10.6, 10.8], [-5.0, 10.5, 14.3], 0.9, 0.8), 'dark', 'yoke'),
             P_('gripr', A.RoundCone([5.0, 10.6, 10.8], [5.0, 10.5, 14.3], 0.9, 0.8), 'dark', 'yoke'),
             P_('btnl', A.Sphere([-5.0, 10.5, 14.9], 0.5), 'coral', 'yoke'),
             P_('btnr', A.Sphere([5.0, 10.5, 14.9], 0.5), 'mustard', 'yoke'),
             # the alarm lamps, dim until they are lit
             P_('alarm', A.Sphere(ALARMS[0], 1.2), 'beacon', 'over'),
             P_('alarm', A.Sphere(ALARMS[1], 1.2), 'beacon', 'over'),
             # the ship's nose past the glass, its strobe at the tip
             P_('nose', A.RoundCone([0.0, 33.0, 8.6], NOSE_TIP, 6.0, 1.4), 'white', 'nose', decal_nose),
             P_('strobe', A.Sphere(NOSE_TIP + [0.0, 1.4, 0.6], 1.0), 'beacon', 'nose')]
    # the windshield's two struts, laid along the inside of the wall
    for x0 in (-10.0, 10.0):
        parts.append(P_('strut', A.RoundCone(inner_point(x0, 13.0, 1.4), inner_point(x0 * 0.78, 31.0, 1.4), 1.1, 0.9),
                        'dark', 'strut'))
    for side in (-1.0, 1.0):
        elbow = np.array([8.4 * side, 3.8, 9.6])
        wrist = np.array([5.7 * side, 9.4, 12.2])
        parts += [P_('fore', A.RoundCone(elbow, wrist, 1.5, 1.2), 'metal', 'arms', decal_arm),
                  P_('glove', A.Ellipsoid([5.2 * side, 10.3, 12.6], [1.6, 1.5, 1.9]), 'pack', 'arms'),
                  P_('thumb', A.RoundCone([5.2 * side - 1.1 * side, 9.8, 13.4], [5.0 * side - 1.6 * side, 10.6, 14.0], 0.55, 0.5),
                     'pack', 'arms')]
        if pilot:
            parts.append(P_('upper', A.RoundCone([4.6 * side, -1.8, 16.4], elbow, 1.9, 1.6), 'metal', 'arms'))
    if pilot:
        parts += [P_('seat', A.RoundBox([0.0, -1.0, 6.2], [5.6, 5.0, 1.2], 0.8), 'coral', 'seat', decal_seat),
                  P_('back', A.RoundBox([0.0, -6.6, 13.0], [5.4, 1.2, 6.4], 0.9, A.rx(math.radians(-10))), 'coral', 'seat', decal_seat),
                  P_('torso', A.RoundBox([0.0, -2.4, 13.8], [4.8, 3.0, 5.0], 2.0), 'metal', 'pilot'),
                  P_('helmet', A.Sphere([0.0, -1.0, 21.4], 4.3), 'metal', 'pilot', decal_helmet),
                  P_('stalk', A.RoundCone(STALK[0], STALK[1], 0.3, 0.25), 'dark', 'pilot'),
                  P_('bulb', A.Sphere(BULB, 0.55), 'glow', 'pilot')]
    return parts


# ---------------------------------------------------------------- the perspective camera
class Cam:
    def __init__(self, eye, look, hfov_deg, w=W, h=H):
        self.eye = np.asarray(eye, float)
        self.f = A.nz(np.asarray(look, float) - self.eye)
        self.r = A.nz(np.cross(self.f, [0.0, 0.0, 1.0]))
        self.u = np.cross(self.r, self.f)
        self.w, self.h = w, h
        self.tx = math.tan(math.radians(hfov_deg) / 2)
        self.ty = self.tx * h / w
        jj, ii = np.mgrid[0:h, 0:w]
        x = ((ii + 0.5) / w * 2 - 1).reshape(-1, 1) * self.tx
        y = (1 - (jj + 0.5) / h * 2).reshape(-1, 1) * self.ty
        d = self.f + x * self.r + y * self.u
        self.dirs = d / np.linalg.norm(d, axis=1, keepdims=True)

    def px(self, P):
        v = np.asarray(P, float) - self.eye
        z = v @ self.f
        return [round(float((v @ self.r / z / self.tx + 1) / 2 * self.w), 1),
                round(float((1 - v @ self.u / z / self.ty) / 2 * self.h), 1)]


def march(scene, O, D, tmax=420.0, steps=360):
    n = len(D)
    t = np.full(n, 0.3)
    hit = np.zeros(n, bool)
    active = np.arange(n)
    for _ in range(steps):
        if active.size == 0:
            break
        P = O + t[active, None] * D[active]
        d = scene(P)
        t[active] += d * 0.85
        h = d < 0.004 + 0.0012 * t[active]
        hit[active[h]] = True
        active = active[(~h) & (t[active] < tmax)]
    return hit, t


def visible(scene, P, L, dist, steps=120):
    """Which points see a light: march toward it, stop on the first surface."""
    t = np.full(len(P), 0.5)
    lit = np.ones(len(P), bool)
    active = np.arange(len(P))
    for _ in range(steps):
        if active.size == 0:
            break
        d = scene(P[active] + t[active, None] * L[active])
        blocked = d < 0.02
        lit[active[blocked]] = False
        t[active] += np.maximum(d, 0.08)
        active = active[(~blocked) & (t[active] < dist[active])]
    return lit


def render(parts, cam):
    scene = A.Scene(parts)
    hit, t = march(scene, cam.eye, cam.dirs)
    idx = np.nonzero(hit)[0]
    P = cam.eye + t[idx, None] * cam.dirs[idx]
    e = 0.03
    n = np.zeros_like(P)
    for k in range(3):
        dv = np.zeros(3)
        dv[k] = e
        n[:, k] = scene(P + dv) - scene(P - dv)
    n /= np.maximum(np.linalg.norm(n, axis=1), 1e-9)[:, None]
    Dall = scene.dist_all(P)
    mat = np.argmin(Dall, axis=0)
    ramp = np.array([OID[parts[m].ramp] for m in mat])
    for i, p in enumerate(parts):
        if p.decal is not None:
            sel = mat == i
            if sel.any():
                ramp[sel] = p.decal(p, P[sel])
    names = np.array([p.name for p in parts])[mat]

    def levels(x):
        w = (x + 0.3) / 1.3
        return (w > 0.24).astype(int) + (w > 0.55) + (w > 0.86)

    # contact occlusion: a surface hugging a different part is a shade darker, as in the game
    other = Dall.copy()
    other[scene.group_of[:, None] == scene.group_of[mat][None, :]] = np.inf
    near = other.min(axis=0) < 0.5

    # the fill: from over the viewer's left shoulder, the game's own light direction
    Lf = A.nz(-0.45 * cam.r + 0.7 * cam.u - 0.55 * cam.f)
    base = np.clip(levels(n @ Lf) - near, 0, 3)

    # light through the windshield
    toL = GLOW_FROM - P
    dist = np.linalg.norm(toL, axis=1)
    Lg = toL / dist[:, None]
    seen = visible(scene, P + n * 0.05, Lg, np.minimum(dist, 120.0))
    soft = (np.einsum('ij,ij->i', n, Lg) + 0.55) / 1.55                 # a planet is a big, soft light
    lit = (soft > 0.24).astype(int) + (soft > 0.55) + (soft > 0.86)
    glow = np.where(seen & (lit > 0), np.clip(lit + 1 - near, 1, 3), 0)  # and a bright one: one step up

    # the red alarm lamps
    red = np.zeros(len(P), int)
    for lamp in ALARMS:
        v = lamp - P
        d = np.linalg.norm(v, axis=1)
        k = np.clip(np.einsum('ij,ij->i', n, v / d[:, None]), 0, 1) * np.clip(1.25 - d / 34.0, 0, 1)
        red = np.maximum(red, (k > 0.12).astype(int) + (k > 0.32) + (k > 0.6))
    red = np.where(names == 'alarm', 3, red)

    emissive = np.isin(ramp, [OID['screen'], OID['glow']])
    beacon = names == 'alarm'
    beacon |= names == 'strobe'
    depth = np.full(cam.w * cam.h, np.inf)
    depth[idx] = t[idx]
    group = np.full(cam.w * cam.h, -1)
    group[idx] = scene.group_of[mat]
    rmap = np.full(cam.w * cam.h, -1)
    rmap[idx] = ramp

    def layer(level, keep):
        img = np.zeros((cam.w * cam.h, 4), np.uint8)
        col = np.zeros((len(P), 3), np.uint8)
        for ri in np.unique(ramp):
            sel = ramp == ri
            col[sel] = M.O_RGB[ri][level[sel]]
        img[idx[keep], :3] = col[keep]
        img[idx[keep], 3] = 255
        return img.reshape(cam.h, cam.w, 4)

    solid = np.ones(len(P), bool)
    out = dict(base=layer(np.where(beacon, 0, base), solid),
               glow=layer(glow, (glow > 0) & ~emissive & ~beacon),
               red=layer(red, (red > 0) & ~emissive),
               emit=layer(np.where(ramp == OID['glow'], 2, np.where(n @ -cam.f > 0.5, 3, 2)), emissive))
    # emissive surfaces are drawn by the emit layer: the others keep them dark
    for k in ('base',):
        im = out[k].reshape(-1, 4)
        im[idx[emissive], :3] = M.O_RGB[OID['dark']][0]

    # inner lines (a farther surface beside a nearer, different part) and the outline on the glass
    dep = depth.reshape(cam.h, cam.w)
    grp = group.reshape(cam.h, cam.w)
    rm = rmap.reshape(cam.h, cam.w)
    filled = grp >= 0
    line = np.zeros_like(filled)
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        nd = np.full_like(dep, np.inf)
        ng = np.full_like(grp, -1)
        ys, yd = slice(max(dy, 0), cam.h + min(dy, 0)), slice(max(-dy, 0), cam.h + min(-dy, 0))
        xs, xd = slice(max(dx, 0), cam.w + min(dx, 0)), slice(max(-dx, 0), cam.w + min(-dx, 0))
        nd[yd, xd] = dep[ys, xs]
        ng[yd, xd] = grp[ys, xs]
        line |= filled & (ng >= 0) & (ng != grp) & (nd < dep * 0.94 - 0.3)
    ys_, xs_ = np.nonzero(line)
    for k in ('base', 'glow', 'red'):
        im = out[k]
        for y, x in zip(ys_, xs_):
            if im[y, x, 3]:
                im[y, x, :3] = M.O_RGB[rm[y, x]][0]
    pad = np.pad(filled, 1)
    ring = (pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:]) & ~filled
    out['base'][ring] = [*M.OUTLINE, 255]
    out['window'] = ~filled & ~ring
    return out


def window_rect(win):
    ys, xs = np.nonzero(win)
    return [int(xs.min()), int(ys.min()), int(xs.max() - xs.min() + 1), int(ys.max() - ys.min() + 1)]


def anchors(cam, layers, pilot):
    d = dict(vanish=cam.px(cam.eye + np.array([0.0, 1000.0, -60.0])), window=window_rect(layers['window']),
             alarms=[cam.px(a) for a in ALARMS], strobe=cam.px(NOSE_TIP + [0.0, 1.4, 0.6]),
             leds=[], screens=[], sparks=[])
    rs = np.random.default_rng(31 if pilot else 17)
    cols = ['#ff5a4a', '#ffb24a', '#7fe6cf', '#7fe6cf', '#efb950']
    for side in (-1.0, 1.0):                       # lamps along the side consoles' edges
        for k in range(6):
            P = np.array([15.5 * side - 3.4 * side, -3.0 + k * 2.6, 9.9])
            d['leds'].append(dict(px=cam.px(P), col=cols[rs.integers(len(cols))], rate=round(float(rs.uniform(0.4, 2.2)), 2),
                                  phase=round(float(rs.uniform(0, TAU)), 2)))
    for k in range(9):                             # and along the hood's edge
        P = np.array([-16.0 + k * 4.0, 15.4, 13.9])
        d['leds'].append(dict(px=cam.px(P), col=cols[rs.integers(len(cols))], rate=round(float(rs.uniform(0.3, 1.6)), 2),
                              phase=round(float(rs.uniform(0, TAU)), 2)))
    for cx, w in SCREENS:                          # the three screens' corners on the instrument face
        tl = FACE_C + FACE_R @ np.array([cx - w, -0.75, 3.2])
        br = FACE_C + FACE_R @ np.array([cx + w, -0.75, -1.4])
        a, b = cam.px(tl), cam.px(br)
        d['screens'].append([min(a[0], b[0]), min(a[1], b[1]), abs(b[0] - a[0]), abs(b[1] - a[1])])
    for P in ([-8.0, 15.0, 12.6], [9.0, 15.0, 12.4], [15.0, 6.0, 10.2], [-15.0, 2.0, 10.2]):
        d['sparks'].append(cam.px(np.array(P)))
    d = {k: (v if not isinstance(v, np.ndarray) else v.tolist()) for k, v in d.items()}
    if pilot:
        d['bulb'] = cam.px(BULB)
    return d


def render_views():
    """Both cameras: {name: (layers, anchors)}."""
    views = {}
    for name, cam, pilot in (('pov', Cam(EYE, POV_LOOK, 88.0), False),
                             ('osh', Cam(OSH_EYE, OSH_LOOK, 74.0), True)):
        layers = render(cabin_parts(pilot), cam)
        views[name] = (layers, anchors(cam, layers, pilot))
    return views

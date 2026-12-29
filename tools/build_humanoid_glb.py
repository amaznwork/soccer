#!/usr/bin/env python3
"""
Procedural anatomical skinned humanoid glTF 2.0 (.glb) generator for Soccer 3D (Godot 4.3).
Generates smooth-shaded, UV-mapped, 19-bone Skeleton3D-rigged human models:
  - assets/models/characters/footballer_human.glb (1.80 m, 7.8-head athletic proportions)
  - assets/models/characters/goalkeeper_human.glb (1.88 m, long sleeves, padded gloves)

Coordinate convention: Godot/glTF right-handed (+X right, +Y up, -Z forward, +Z back).
Pure Python 3 standard library only (zero external dependencies).
"""

import json
import math
import os
import struct
from pathlib import Path
from typing import Dict, List, Tuple

Vec3 = Tuple[float, float, float]
Vec2 = Tuple[float, float]


def v_add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_mul(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def v_cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_len(a: Vec3) -> float:
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def v_norm(a: Vec3) -> Vec3:
    l = v_len(a)
    if l < 1e-8:
        return (0.0, 1.0, 0.0)
    return (a[0] / l, a[1] / l, a[2] / l)


def clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if abs(edge1 - edge0) < 1e-8:
        return 0.0 if x < edge0 else 1.0
    t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


# 19-bone Godot Humanoid / Mixamo-compatible skeleton specification
BONE_NAMES: List[str] = [
    "Hips",        # 0
    "Spine",       # 1
    "Chest",       # 2
    "Neck",        # 3
    "Head",        # 4
    "UpperArm_L",  # 5
    "LowerArm_L",  # 6
    "Hand_L",      # 7
    "UpperArm_R",  # 8
    "LowerArm_R",  # 9
    "Hand_R",      # 10
    "Thigh_L",     # 11
    "Shin_L",      # 12
    "Foot_L",      # 13
    "Toe_L",       # 14
    "Thigh_R",     # 15
    "Shin_R",      # 16
    "Foot_R",      # 17
    "Toe_R",       # 18
]

BONE_PARENTS: List[int] = [
    -1,  # 0  Hips
    0,   # 1  Spine
    1,   # 2  Chest
    2,   # 3  Neck
    3,   # 4  Head
    2,   # 5  UpperArm_L
    5,   # 6  LowerArm_L
    6,   # 7  Hand_L
    2,   # 8  UpperArm_R
    8,   # 9  LowerArm_R
    9,   # 10 Hand_R
    0,   # 11 Thigh_L
    11,  # 12 Shin_L
    12,  # 13 Foot_L
    13,  # 14 Toe_L
    0,   # 15 Thigh_R
    15,  # 16 Shin_R
    16,  # 17 Foot_R
    17,  # 18 Toe_R
]


def get_base_joint_positions(scale: float = 1.0, shoulder_w_mult: float = 1.0) -> List[Vec3]:
    """World rest-pose joint positions for a 1.80 m base athlete scaled by `scale`."""
    sw = shoulder_w_mult
    raw: List[Vec3] = [
        (0.0, 0.96, 0.0),                  # 0  Hips
        (0.0, 1.08, 0.0),                  # 1  Spine
        (0.0, 1.29, -0.005),               # 2  Chest
        (0.0, 1.49, -0.008),               # 3  Neck
        (0.0, 1.59, -0.012),               # 4  Head
        (-0.215 * sw, 1.435, 0.005),       # 5  UpperArm_L
        (-0.275 * sw, 1.155, 0.012),       # 6  LowerArm_L
        (-0.315 * sw, 0.905, -0.015),      # 7  Hand_L
        (0.215 * sw, 1.435, 0.005),        # 8  UpperArm_R
        (0.275 * sw, 1.155, 0.012),        # 9  LowerArm_R
        (0.315 * sw, 0.905, -0.015),       # 10 Hand_R
        (-0.105, 0.92, 0.0),               # 11 Thigh_L
        (-0.105, 0.50, -0.008),            # 12 Shin_L
        (-0.105, 0.085, 0.012),            # 13 Foot_L
        (-0.105, 0.025, -0.115),           # 14 Toe_L
        (0.105, 0.92, 0.0),                # 15 Thigh_R
        (0.105, 0.50, -0.008),             # 16 Shin_R
        (0.105, 0.085, 0.012),             # 17 Foot_R
        (0.105, 0.025, -0.115),            # 18 Toe_R
    ]
    return [(p[0] * scale, p[1] * scale, p[2] * scale) for p in raw]


class SurfaceBuilder:
    """Accumulates vertices, triangles, UVs, and skinning weights for a single material surface."""

    def __init__(self, name: str, material_index: int) -> None:
        self.name = name
        self.material_index = material_index
        self.positions: List[Vec3] = []
        self.uvs: List[Vec2] = []
        self.joints: List[Tuple[int, int, int, int]] = []
        self.weights: List[Tuple[float, float, float, float]] = []
        self.indices: List[int] = []

    def add_vertex(
        self,
        pos: Vec3,
        uv: Vec2,
        bone_weights: List[Tuple[int, float]],
    ) -> int:
        # Normalize up to 4 strongest bone weights
        filtered = [(b, w) for b, w in bone_weights if w > 1e-5]
        filtered.sort(key=lambda bw: bw[1], reverse=True)
        filtered = filtered[:4]
        if not filtered:
            filtered = [(0, 1.0)]
        total = sum(w for _, w in filtered)
        j = [0, 0, 0, 0]
        w = [0.0, 0.0, 0.0, 0.0]
        for i, (bi, wi) in enumerate(filtered):
            j[i] = bi
            w[i] = wi / total
        idx = len(self.positions)
        self.positions.append(pos)
        self.uvs.append(uv)
        self.joints.append((j[0], j[1], j[2], j[3]))
        self.weights.append((w[0], w[1], w[2], w[3]))
        return idx

    def add_tri(self, i0: int, i1: int, i2: int) -> None:
        if i0 == i1 or i1 == i2 or i2 == i0:
            return
        p0 = self.positions[i0]
        p1 = self.positions[i1]
        p2 = self.positions[i2]
        e01 = v_sub(p1, p0)
        e02 = v_sub(p2, p0)
        e12 = v_sub(p2, p1)
        l01 = v_len(e01)
        l02 = v_len(e02)
        l12 = v_len(e12)
        if l01 < 1.0e-3 or l02 < 1.0e-3 or l12 < 1.0e-3:
            return
        area2 = v_len(v_cross(e01, e02))
        if area2 < 2.5e-6 or (area2 / (l01 * l02)) < 0.025:
            return
        self.indices.extend([i0, i1, i2])

    def add_quad(self, i0: int, i1: int, i2: int, i3: int) -> None:
        self.add_tri(i0, i1, i2)
        self.add_tri(i0, i2, i3)

    def add_loft(
        self,
        rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]],
        closed_ring: bool = True,
        cap_bottom: bool = False,
        cap_top: bool = False,
        invert_winding: bool = False,
    ) -> None:
        """
        Builds a smooth lofted mesh from rings of (pos, uv, weights).
        Rings should be ordered bottom -> top, and each ring runs CCW around +Y when viewed from above
        (angle theta going 0 -> 2*pi where x = rx*cos(theta), z = -rz*sin(theta) or x = rx*sin(theta), z = -rz*cos(theta)).
        We automatically verify outward radial winding on the first non-degenerate quad.
        """
        if len(rings) < 2:
            return
        ring_len = len(rings[0])
        ring_indices: List[List[int]] = []
        for ring in rings:
            r_idx: List[int] = []
            for pos, uv, bw in ring:
                r_idx.append(self.add_vertex(pos, uv, bw))
            ring_indices.append(r_idx)

        # Auto-check winding against ring center on middle ring
        mid_r = len(rings) // 2
        r0 = ring_indices[mid_r - 1]
        r1 = ring_indices[mid_r]
        center_x = sum(self.positions[i][0] for i in r0) / len(r0)
        center_y = sum(self.positions[i][1] for i in r0) / len(r0)
        center_z = sum(self.positions[i][2] for i in r0) / len(r0)
        center = (center_x, center_y, center_z)

        flip = invert_winding
        # Test normal orientation on a valid quad
        test_count = ring_len if closed_ring else ring_len - 1
        outward_score = 0.0
        for s in range(test_count):
            sn = (s + 1) % ring_len
            p00 = self.positions[r0[s]]
            p01 = self.positions[r0[sn]]
            p10 = self.positions[r1[s]]
            n = v_cross(v_sub(p01, p00), v_sub(p10, p00))
            rad = v_sub(p00, center)
            outward_score += v_dot(n, rad)
        if outward_score < 0.0:
            flip = not flip

        seg_count = ring_len if closed_ring else ring_len - 1
        for ri in range(len(ring_indices) - 1):
            a = ring_indices[ri]
            b = ring_indices[ri + 1]
            for s in range(seg_count):
                sn = (s + 1) % ring_len
                if not flip:
                    self.add_quad(a[s], a[sn], b[sn], b[s])
                else:
                    self.add_quad(a[s], b[s], b[sn], a[sn])

        if cap_bottom and closed_ring:
            bot = ring_indices[0]
            cx = sum(self.positions[i][0] for i in bot) / len(bot)
            cy = sum(self.positions[i][1] for i in bot) / len(bot)
            cz = sum(self.positions[i][2] for i in bot) / len(bot)
            cu = sum(self.uvs[i][0] for i in bot) / len(bot)
            cv = sum(self.uvs[i][1] for i in bot) / len(bot)
            cbw = rings[0][0][2]
            c_idx = self.add_vertex((cx, cy, cz), (cu, cv), cbw)
            for s in range(ring_len):
                sn = (s + 1) % ring_len
                if not flip:
                    self.add_tri(c_idx, bot[sn], bot[s])
                else:
                    self.add_tri(c_idx, bot[s], bot[sn])

        if cap_top and closed_ring:
            top = ring_indices[-1]
            cx = sum(self.positions[i][0] for i in top) / len(top)
            cy = sum(self.positions[i][1] for i in top) / len(top)
            cz = sum(self.positions[i][2] for i in top) / len(top)
            cu = sum(self.uvs[i][0] for i in top) / len(top)
            cv = sum(self.uvs[i][1] for i in top) / len(top)
            cbw = rings[-1][0][2]
            c_idx = self.add_vertex((cx, cy, cz), (cu, cv), cbw)
            for s in range(ring_len):
                sn = (s + 1) % ring_len
                if not flip:
                    self.add_tri(c_idx, top[s], top[sn])
                else:
                    self.add_tri(c_idx, top[sn], top[s])

    def add_sculpted_ellipsoid(
        self,
        center: Vec3,
        radii: Vec3,
        weights: List[Tuple[int, float]],
        u_segs: int = 16,
        v_segs: int = 10,
        uv_offset: Vec2 = (0.5, 0.5),
        uv_scale: Vec2 = (0.4, 0.4),
        deform_fn=None,
    ) -> None:
        """Adds a smooth UV sphere/ellipsoid with optional local sculpting function."""
        rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
        for iv in range(v_segs + 1):
            v_frac = iv / v_segs
            phi = -math.pi * 0.5 + math.pi * v_frac
            cp = math.cos(phi)
            sp = math.sin(phi)
            # Clamp poles slightly off zero so normal math stays crisp
            r_ring = max(cp, 0.008)
            ring: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
            for iu in range(u_segs):
                u_frac = iu / u_segs
                theta = u_frac * 2.0 * math.pi
                lx = r_ring * math.sin(theta) * radii[0]
                ly = sp * radii[1]
                lz = -r_ring * math.cos(theta) * radii[2]
                if deform_fn is not None:
                    lx, ly, lz = deform_fn(lx, ly, lz, theta, phi)
                pos = (center[0] + lx, center[1] + ly, center[2] + lz)
                uv = (uv_offset[0] + u_frac * uv_scale[0], uv_offset[1] + v_frac * uv_scale[1])
                ring.append((pos, uv, weights))
            rings.append(ring)
        self.add_loft(rings, closed_ring=True, cap_bottom=True, cap_top=True)

    def compute_smooth_normals(self) -> List[Vec3]:
        """
        Computes smooth vertex normals welded by spatial position (so UV seams still shade seamlessly!).
        """
        n_verts = len(self.positions)
        raw_normals: List[List[float]] = [[0.0, 0.0, 0.0] for _ in range(n_verts)]
        for t in range(0, len(self.indices), 3):
            i0, i1, i2 = self.indices[t], self.indices[t + 1], self.indices[t + 2]
            p0 = self.positions[i0]
            p1 = self.positions[i1]
            p2 = self.positions[i2]
            fn = v_cross(v_sub(p1, p0), v_sub(p2, p0))
            for idx in (i0, i1, i2):
                raw_normals[idx][0] += fn[0]
                raw_normals[idx][1] += fn[1]
                raw_normals[idx][2] += fn[2]

        # Weld normals across duplicate UV-seam positions (quantized to 0.25mm)
        weld_buckets: Dict[Tuple[int, int, int], List[float]] = {}
        keys: List[Tuple[int, int, int]] = []
        for i in range(n_verts):
            p = self.positions[i]
            key = (round(p[0] * 4000.0), round(p[1] * 4000.0), round(p[2] * 4000.0))
            keys.append(key)
            if key not in weld_buckets:
                weld_buckets[key] = [0.0, 0.0, 0.0]
            weld_buckets[key][0] += raw_normals[i][0]
            weld_buckets[key][1] += raw_normals[i][1]
            weld_buckets[key][2] += raw_normals[i][2]

        out: List[Vec3] = []
        for i in range(n_verts):
            acc = weld_buckets[keys[i]]
            out.append(v_norm((acc[0], acc[1], acc[2])))
        return out


def torso_weights_for_y(y_norm: float) -> List[Tuple[int, float]]:
    """Smooth spinal weights from hips (y=0.92) -> spine (1.08) -> chest (1.29) -> neck (1.49)."""
    w_hips = 1.0 - smoothstep(0.95, 1.12, y_norm)
    w_spine = smoothstep(0.95, 1.10, y_norm) * (1.0 - smoothstep(1.16, 1.32, y_norm))
    w_chest = smoothstep(1.14, 1.30, y_norm) * (1.0 - smoothstep(1.44, 1.54, y_norm))
    w_neck = smoothstep(1.43, 1.52, y_norm)
    return [(0, w_hips), (1, w_spine), (2, w_chest), (3, w_neck)]


def build_torso_jersey(
    surf: SurfaceBuilder,
    scale: float,
    shoulder_w_mult: float,
    is_goalkeeper: bool,
) -> None:
    """
    Sculpted athletic jersey torso with chest/pec contours, shoulder yoke, V-neck collar,
    and distortion-free planar front/back UV mapping for club crest + dorsal numbers.
    """
    # Profile slices: (y_base, rx, rz_front, rz_back, z_center, chest_sculpt)
    profile = [
        (0.945, 0.174, 0.125, 0.128, 0.000, 0.00),  # relaxed jersey hem draping cleanly outside shorts
        (1.005, 0.162, 0.116, 0.118, 0.000, 0.00),  # lower waist
        (1.080, 0.152, 0.110, 0.110, -0.002, 0.02),  # athletic waist
        (1.150, 0.160, 0.116, 0.112, -0.004, 0.05),  # ribcage
        (1.225, 0.176, 0.126, 0.118, -0.005, 0.12),  # lower pecs / lats
        (1.300, 0.195, 0.135, 0.122, -0.005, 0.18),  # upper chest / broad lats
        (1.375, 0.214, 0.125, 0.116, -0.003, 0.10),  # deltoid / clavicle shelf
        (1.435, 0.205, 0.106, 0.103, -0.002, 0.04),  # upper shoulder slope
        (1.475, 0.134, 0.086, 0.086, -0.006, 0.00),  # trapezius slope
        (1.505, 0.080, 0.074, 0.074, -0.008, 0.00),  # collar opening
    ]

    # Build FRONT half and BACK half as a clean continuous ring with explicit seam at sides (x = +-rx)
    # Using non-closed ring with 33 vertices (0..32) so UV.x splits cleanly into Front [0..0.5] and Back [0.5..1.0]!
    # Angle theta runs from -pi/2 (-X left) -> 0 (-Z front) -> +pi/2 (+X right) -> pi (+Z back) -> 3*pi/2 (-X left)
    n_front = 16
    n_back = 16
    total_pts = n_front + n_back + 1  # wrap seam duplicated cleanly for UV

    y_min = profile[0][0]
    y_max = profile[-1][0]

    rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
    for (yb, rx, rzf, rzb, zc, pec) in profile:
        rx_s = rx * shoulder_w_mult if yb >= 1.25 else lerp(rx, rx * shoulder_w_mult, smoothstep(1.08, 1.25, yb))
        v_uv = clamp((yb - y_min) / (y_max - y_min), 0.0, 1.0)
        ring: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []

        for i in range(total_pts):
            if i <= n_front:
                # Front arc: t in [0..1] goes Left (-X) -> Front (-Z) -> Right (+X)
                t = i / n_front
                ang = -math.pi * 0.5 + t * math.pi  # -pi/2 .. +pi/2
                sx = math.sin(ang)   # -1 (left) .. 0 (front) .. +1 (right)
                cz = math.cos(ang)   # 0 .. 1 (front) .. 0
                # Superellipse fullness for athletic torso cross-section
                sgn_x = 1.0 if sx >= 0 else -1.0
                x = sgn_x * (abs(sx) ** 0.88) * rx_s
                z_front_bulge = (cz ** 0.85) * rzf
                # Sculpted pecs (slight twin chest fullness + sternum groove)
                if pec > 0.01:
                    pec_lobe = math.exp(-((abs(sx) - 0.38) / 0.28) ** 2) * pec * 0.055 * cz
                    sternum_dip = math.exp(-((sx) / 0.12) ** 2) * pec * 0.022 * cz
                    z_front_bulge += pec_lobe - sternum_dip
                z = zc - z_front_bulge
                # Clean planar front UV in [0.02 .. 0.48]: looking at front (-Z->+Z), viewer's left is +X, viewer's right is -X
                # Wait: when viewer looks AT the player's front (camera at -Z looking +Z),
                # world +X is on viewer's LEFT and world -X is on viewer's RIGHT!
                # Let's map UV.x = 0.25 - (x / (0.21 * shoulder_w_mult)) * 0.22 so text reads LEFT-to-RIGHT when looking at chest!
                u_uv = clamp(0.25 - (x / (0.22 * shoulder_w_mult)) * 0.225, 0.01, 0.49)
            else:
                # Back arc: t in [0..1] goes Right (+X) -> Back (+Z) -> Left (-X)
                t = (i - n_front) / n_back
                ang = math.pi * 0.5 + t * math.pi  # +pi/2 .. +3*pi/2
                sx = math.sin(ang)   # +1 (right) .. 0 (back) .. -1 (left)
                cz = -math.cos(ang)  # 0 .. 1 (back) .. 0
                sgn_x = 1.0 if sx >= 0 else -1.0
                x = sgn_x * (abs(sx) ** 0.88) * rx_s
                z_back_bulge = (cz ** 0.86) * rzb
                # Sculpted shoulder blades & subtle spine groove on back
                if pec > 0.01:
                    scapula = math.exp(-((abs(sx) - 0.36) / 0.26) ** 2) * pec * 0.045 * cz
                    spine_dip = math.exp(-((sx) / 0.10) ** 2) * pec * 0.032 * cz
                    z_back_bulge += scapula - spine_dip
                z = zc + z_back_bulge
                # Clean planar back UV in [0.52 .. 0.98]: when viewer looks AT the player's back (camera at +Z looking -Z),
                # world -X is on viewer's LEFT and world +X is on viewer's RIGHT!
                # So UV.x increases with +x: reads LEFT-to-RIGHT cleanly on the back!
                u_uv = clamp(0.75 + (x / (0.22 * shoulder_w_mult)) * 0.225, 0.51, 0.99)

            # Slight V-dip at front collar
            y_adj = yb
            if yb > 1.46 and z < zc:
                front_center = max(0.0, 1.0 - abs(x) / 0.08)
                y_adj -= front_center * 0.028

            bw = torso_weights_for_y(yb)
            # Blend outer shoulder area slightly with UpperArm so armpit/deltoid moves smoothly
            if yb >= 1.32 and abs(x) > 0.145 * shoulder_w_mult:
                arm_w = smoothstep(0.145 * shoulder_w_mult, 0.225 * shoulder_w_mult, abs(x)) * 0.42
                arm_bone = 8 if x > 0 else 5
                bw = [(b, w * (1.0 - arm_w)) for b, w in bw] + [(arm_bone, arm_w)]

            ring.append(((x * scale, y_adj * scale, z * scale), (u_uv, v_uv), bw))
        rings.append(ring)

    surf.add_loft(rings, closed_ring=False, cap_bottom=False, cap_top=False)


def build_arm_chain(
    jersey_surf: SurfaceBuilder,
    skin_surf: SurfaceBuilder,
    glove_surf: SurfaceBuilder,
    joints: List[Vec3],
    side: int,  # -1 = Left, +1 = Right
    scale: float,
    is_goalkeeper: bool,
) -> None:
    """
    Sculpted continuous arm: deltoid shoulder cap, bicep, elbow taper, forearm, wrist,
    and anatomically sculpted hand (or padded goalkeeper glove).
    """
    b_chest = 2
    b_upper = 8 if side > 0 else 5
    b_lower = 9 if side > 0 else 6
    b_hand = 10 if side > 0 else 7

    p_sh = joints[b_upper]
    p_el = joints[b_lower]
    p_wr = joints[b_hand]

    # Sleeve extends to mid-bicep (t=0.58) for footballer, or full wrist (t=0.98) for goalkeeper
    # Parameter u_arm in [0..2]: [0..1] upper arm, [1..2] forearm
    def sample_arm_center(u: float) -> Vec3:
        if u <= 1.0:
            return (
                lerp(p_sh[0], p_el[0], u),
                lerp(p_sh[1], p_el[1], u),
                lerp(p_sh[2], p_el[2], u),
            )
        t = u - 1.0
        return (
            lerp(p_el[0], p_wr[0], t),
            lerp(p_el[1], p_wr[1], t),
            lerp(p_el[2], p_wr[2], t),
        )

    def arm_weights(u: float) -> List[Tuple[int, float]]:
        if u < 0.20:
            w_c = (1.0 - smoothstep(0.0, 0.20, u)) * 0.45
            return [(b_chest, w_c), (b_upper, 1.0 - w_c)]
        if u < 0.78:
            return [(b_upper, 1.0)]
        if u < 1.22:
            w_l = smoothstep(0.78, 1.22, u)
            return [(b_upper, 1.0 - w_l), (b_lower, w_l)]
        if u < 1.82:
            return [(b_lower, 1.0)]
        w_h = smoothstep(1.82, 2.02, u)
        return [(b_lower, 1.0 - w_h), (b_hand, w_h)]

    def make_arm_ring(
        u: float,
        rx: float,
        rz: float,
        uv_y: float,
        segs: int = 16,
        seam_offset: float = 0.0,
    ) -> List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]:
        c = sample_arm_center(u)
        c_prev = sample_arm_center(max(0.0, u - 0.05))
        c_next = sample_arm_center(min(2.0, u + 0.05))
        axis = v_norm(v_sub(c_next, c_prev))  # points roughly downward
        ref_fwd = (0.0, 0.0, -1.0)
        right = v_norm(v_cross(axis, ref_fwd))
        fwd = v_norm(v_cross(right, axis))
        bw = arm_weights(u)
        ring: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
        # Explicit segs+1 ring (closed_ring=False) eliminates UV wrap tangent discontinuities!
        for s in range(segs + 1):
            ang = seam_offset + (s / segs) * 2.0 * math.pi
            ca = math.cos(ang)
            sa = math.sin(ang)
            offset = v_add(v_mul(right, ca * rx * scale), v_mul(fwd, sa * rz * scale))
            pos = v_add(c, offset)
            ring.append((pos, (s / segs, uv_y), bw))
        return ring

    # Place arm UV seam discreetly on inner-back side of arm
    arm_seam = math.pi * 0.75 if side > 0 else -math.pi * 0.25

    # 1. Sleeve section (UV.y in [1.15..1.85] marks sleeve fabric in character_kit.gdshader)
    if is_goalkeeper:
        sleeve_slices = [
            (-0.02, 0.056, 0.056),  # smooth tucked shoulder cap
            (0.09,  0.065, 0.064),  # athletic deltoid contour
            (0.28,  0.061, 0.061),  # bicep
            (0.55,  0.058, 0.058),  # lower bicep
            (0.82,  0.053, 0.053),  # elbow
            (1.02,  0.051, 0.051),  # elbow fold
            (1.30,  0.050, 0.048),  # upper forearm
            (1.65,  0.044, 0.042),  # lower forearm
            (1.92,  0.040, 0.037),  # wrist cuff
        ]
    else:
        sleeve_slices = [
            (-0.02, 0.054, 0.054),  # smooth tucked shoulder cap (zero square corners)
            (0.09,  0.064, 0.063),  # athletic deltoid curve
            (0.26,  0.061, 0.060),  # mid sleeve
            (0.45,  0.060, 0.059),  # sleeve hem
            (0.55,  0.061, 0.060),  # sleeve cuff lip
        ]

    sleeve_rings = []
    for idx, (u_val, rx, rz) in enumerate(sleeve_slices):
        u_clamped = clamp(u_val, 0.0, 2.0)
        v_coord = 1.15 + (idx / max(len(sleeve_slices) - 1, 1)) * 0.70
        ring = make_arm_ring(u_clamped, rx, rz, v_coord, segs=16, seam_offset=arm_seam)
        if u_val < 0.0:
            ring = [((p[0] - side * 0.026 * scale, p[1] - 0.008 * scale, p[2]), uv, bw) for (p, uv, bw) in ring]
        sleeve_rings.append(ring)
    jersey_surf.add_loft(sleeve_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 2. Bare Arm + Continuous Seamless Hand (Footballer) or Goalkeeper Padded Glove
    hand_dir = v_norm(v_sub(p_wr, p_el))
    ref_fwd = (0.0, 0.0, -1.0)
    h_right = v_norm(v_cross(hand_dir, ref_fwd))
    h_fwd = v_norm(v_cross(h_right, hand_dir))
    bw_hand = [(b_hand, 1.0)]

    if not is_goalkeeper:
        # Single continuous loft from inside sleeve -> bicep -> elbow -> forearm -> wrist -> palm -> fingertips!
        # Guarantees 100% seamless smooth normals, identical UV scale, and zero dark shade step at the wrist.
        arm_hand_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
        bare_slices = [
            (0.45, 0.052, 0.052, 0.00),  # inside sleeve
            (0.62, 0.051, 0.050, 0.14),  # lower bicep
            (0.84, 0.046, 0.046, 0.28),  # above elbow
            (1.00, 0.044, 0.045, 0.38),  # elbow
            (1.22, 0.047, 0.045, 0.50),  # forearm brachioradialis
            (1.52, 0.041, 0.039, 0.62),  # mid forearm
            (1.80, 0.034, 0.032, 0.72),  # lower forearm
            (1.98, 0.031, 0.029, 0.78),  # smooth anatomical wrist
        ]
        for (u, rx, rz, vy) in bare_slices:
            arm_hand_rings.append(make_arm_ring(u, rx, rz, vy, segs=16, seam_offset=arm_seam))

        # Hand slices continue directly from wrist using the exact same ring topology (segs=16, arm_seam)
        hand_ext_slices = [
            # (dist_past_wrist, rx_thickness, rz_width, inward_curl, vy, hand_weight)
            (0.026, 0.026, 0.039, 0.003, 0.83, 0.96),  # palm heel
            (0.068, 0.023, 0.043, 0.006, 0.88, 1.00),  # knuckles / broad palm
            (0.112, 0.019, 0.039, 0.010, 0.92, 1.00),  # mid fingers gently cupped
            (0.150, 0.014, 0.031, 0.013, 0.95, 1.00),  # distal fingers
            (0.172, 0.009, 0.019, 0.014, 0.98, 1.00),  # rounded fingertips
        ]
        for (dist, rx_h, rz_h, curl_in, vy, hw_val) in hand_ext_slices:
            c = v_add(
                v_add(p_wr, v_mul(hand_dir, dist * scale)),
                v_mul(h_right, -side * curl_in * scale),
            )
            bw_h = [(b_hand, 1.0)] if hw_val >= 0.999 else [(b_lower, 1.0 - hw_val), (b_hand, hw_val)]
            ring = []
            for s in range(17):
                ang = arm_seam + (s / 16.0) * 2.0 * math.pi
                ca, sa = math.cos(ang), math.sin(ang)
                off = v_add(v_mul(h_right, ca * rx_h * scale), v_mul(h_fwd, sa * rz_h * scale))
                ring.append((v_add(c, off), (s / 16.0, vy), bw_h))
            arm_hand_rings.append(ring)

        skin_surf.add_loft(arm_hand_rings, closed_ring=False, cap_bottom=False, cap_top=False)

        # Clean rounded fingertip cap matching outer winding without degenerate slivers
        tip_ring = arm_hand_rings[-1]
        tip_c = v_add(
            v_add(p_wr, v_mul(hand_dir, 0.180 * scale)),
            v_mul(h_right, -side * 0.015 * scale),
        )
        # Sculpted smooth thumb cleanly integrated on forward-inner side of palm
        thumb_center = v_add(
            v_add(p_wr, v_mul(hand_dir, 0.064 * scale)),
            v_add(v_mul(h_fwd, 0.042 * scale), v_mul(h_right, -side * 0.012 * scale)),
        )
        skin_surf.add_sculpted_ellipsoid(
            thumb_center,
            (0.015 * scale, 0.034 * scale, 0.017 * scale),
            bw_hand,
            u_segs=10,
            v_segs=6,
            uv_offset=(0.2, 0.72),
            uv_scale=(0.3, 0.16),
        )
        # Small rounded palm fingertip closure ellipsoid so fingertips are completely solid
        skin_surf.add_sculpted_ellipsoid(
            tip_c,
            (0.009 * scale, 0.010 * scale, 0.018 * scale),
            bw_hand,
            u_segs=10,
            v_segs=5,
            uv_offset=(0.2, 0.85),
            uv_scale=(0.3, 0.10),
        )
    else:
        # Padded athletic goalkeeper glove: thick wrist strap + wide padded palm + sculpted finger mitt & thumb
        glove_slices = [
            (-0.025, 0.044, 0.040, 0.00),  # velcro wrist strap
            (0.010,  0.045, 0.042, 0.00),  # strap top
            (0.045,  0.042, 0.058, 0.005), # palm base
            (0.095,  0.036, 0.068, 0.008), # padded knuckles / latex grip
            (0.145,  0.030, 0.062, 0.006), # padded fingers
            (185 / 1000.0, 0.022, 0.046, 0.002), # fingertips
            (0.200,  0.014, 0.026, 0.000), # rounded tip
        ]
        g_rings = []
        for idx, (dist, thick_x, width_z, fwd_off) in enumerate(glove_slices):
            c = v_add(v_add(p_wr, v_mul(hand_dir, dist * scale)), v_mul(h_fwd, fwd_off * scale))
            ring = []
            for s in range(17):
                ang = arm_seam + (s / 16.0) * 2.0 * math.pi
                ca, sa = math.cos(ang), math.sin(ang)
                off = v_add(v_mul(h_right, ca * thick_x * scale), v_mul(h_fwd, sa * width_z * scale))
                ring.append((v_add(c, off), (s / 16.0, idx / (len(glove_slices) - 1)), bw_hand))
            g_rings.append(ring)
        glove_surf.add_loft(g_rings, closed_ring=False, cap_bottom=False, cap_top=False)

        tip_gc = v_add(p_wr, v_mul(hand_dir, 0.202 * scale))
        glove_surf.add_sculpted_ellipsoid(
            tip_gc,
            (0.014 * scale, 0.012 * scale, 0.025 * scale),
            bw_hand,
            u_segs=10,
            v_segs=5,
        )

        # Sculpted padded thumb angled forward-inward
        thumb_center = v_add(
            v_add(p_wr, v_mul(hand_dir, 0.075 * scale)),
            v_add(v_mul(h_fwd, 0.062 * scale), v_mul(h_right, -side * 0.016 * scale)),
        )
        glove_surf.add_sculpted_ellipsoid(
            thumb_center,
            (0.022 * scale, 0.046 * scale, 0.026 * scale),
            bw_hand,
            u_segs=10,
            v_segs=8,
        )


def build_shorts_and_pelvis(shorts_surf: SurfaceBuilder, scale: float) -> None:
    """
    Sculpted football shorts: seamless front pelvis + dual tailored athletic short legs
    with UV seams strictly on the back/inner-thigh so there is ZERO vertical dark seam in front!
    Pelvis uses UV.y in [1.05..1.95] (outer hips at UV.x=0.25/0.75, front center smooth at UV.x=0.50).
    Short legs use UV.y in [0.00..0.95] (outer thigh at UV.x=0.50, inner thigh seam at UV.x=0.0/1.0).
    """
    # 1. Pelvis / waistband section (y = 0.815 .. 1.000) — seam strictly at BACK (+Z, ang=-pi/+pi)
    pelvis_slices = [
        (0.815, 0.168, 0.118, 0.126),  # lower hip / crotch bridge (clean smooth drape)
        (0.865, 0.175, 0.123, 0.132),  # full hip / glutes
        (0.925, 0.171, 0.120, 0.126),  # mid hip
        (0.972, 0.161, 0.114, 0.115),  # waistband
        (1.000, 0.155, 0.110, 0.110),  # tucked cleanly under jersey hem
    ]
    segs = 24
    rings = []
    for idx, (yb, rx, rzf, rzb) in enumerate(pelvis_slices):
        ring = []
        v_uv = 1.05 + (idx / (len(pelvis_slices) - 1)) * 0.90
        for s in range(segs + 1):
            # ang goes -pi (+Z back) -> -pi/2 (-X left) -> 0 (-Z front, UV.x=0.50!) -> +pi/2 (+X right) -> +pi (+Z back)
            u_frac = s / segs
            ang = -math.pi + u_frac * 2.0 * math.pi
            sx = math.sin(ang)
            cz = -math.cos(ang)  # -1 front (-Z), +1 back (+Z)
            rz = rzf if cz < 0 else rzb
            sgn_x = 1.0 if sx >= 0 else -1.0
            x = sgn_x * (abs(sx) ** 0.88) * rx
            z = cz * rz
            if cz > 0.2 and yb < 0.93:
                glute = math.exp(-((abs(sx) - 0.35) / 0.32) ** 2) * 0.016 * cz
                z += glute
            if yb < 0.91 and abs(x) > 0.025:
                tw = smoothstep(0.91, 0.815, yb) * smoothstep(0.02, 0.10, abs(x)) * 0.58
                tb = 15 if x > 0 else 11
                bw = [(0, 1.0 - tw), (tb, tw)]
            else:
                bw = [(0, 1.0)]
            ring.append(((x * scale, yb * scale, z * scale), (u_frac, v_uv), bw))
        rings.append(ring)
    shorts_surf.add_loft(rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 2. Left and Right tailored short legs (y = 0.625 .. 0.890)
    # Seam placed strictly on INNER thigh so OUTER side sits cleanly at UV.x = 0.50 on both legs!
    for side in (-1, 1):
        b_thigh = 15 if side > 0 else 11
        leg_slices = [
            (0.625, 0.106, 0.094, 0.102),  # relaxed athletic hem flare
            (0.690, 0.106, 0.092, 0.100),
            (0.765, 0.106, 0.091, 0.102),
            (0.830, 0.104, 0.088, 0.102),  # clean hip taper inside pelvis (zero center crease overlap!)
            (0.885, 0.098, 0.082, 0.096),  # tucked cleanly inside pelvis
        ]
        leg_rings = []
        # Inner thigh direction is -side*X -> ang_start:
        # for side=-1 (Left): inner is +X (ang = +pi/2), outer is -X (ang = +3*pi/2 -> u=0.50!)
        # for side=+1 (Right): inner is -X (ang = -pi/2), outer is +X (ang = +pi/2 -> u=0.50!)
        ang_start = (math.pi * 0.5) if side < 0 else (-math.pi * 0.5)
        for idx, (yb, cx_off, rx, rz) in enumerate(leg_slices):
            v_uv = (idx / (len(leg_slices) - 1)) * 0.95
            ring = []
            for s in range(19):
                u_frac = s / 18.0
                ang = ang_start + u_frac * 2.0 * math.pi
                sx = math.sin(ang)
                cz = -math.cos(ang)
                # Slightly flatten inner face so left/right short legs never collide/z-fight at x=0
                is_inner = (sx * side) < 0.0
                rx_eff = rx * (0.90 if is_inner else 1.04)
                x = side * cx_off + sx * rx_eff
                z = cz * rz
                if yb > 0.80:
                    hw = smoothstep(0.80, 0.885, yb) * 0.72
                    bw = [(0, hw), (b_thigh, 1.0 - hw)]
                else:
                    bw = [(b_thigh, 1.0)]
                ring.append(((x * scale, yb * scale, z * scale), (u_frac, v_uv), bw))
            leg_rings.append(ring)
        shorts_surf.add_loft(leg_rings, closed_ring=False, cap_bottom=False, cap_top=False)


def build_leg_and_boot(
    skin_surf: SurfaceBuilder,
    sock_surf: SurfaceBuilder,
    boot_surf: SurfaceBuilder,
    side: int,  # -1 = Left, +1 = Right
    scale: float,
) -> None:
    """
    Sculpted muscular thigh, knee, high football sock with calf + shin-guard contour,
    and aerodynamic sculpted cleat/boot with studs.
    """
    b_thigh = 15 if side > 0 else 11
    b_shin = 16 if side > 0 else 12
    b_foot = 17 if side > 0 else 13
    b_toe = 18 if side > 0 else 14
    cx = side * 0.105

    def leg_weights(yb: float) -> List[Tuple[int, float]]:
        if yb > 0.56:
            return [(b_thigh, 1.0)]
        if yb > 0.44:
            ws = smoothstep(0.56, 0.44, yb)
            return [(b_thigh, 1.0 - ws), (b_shin, ws)]
        if yb > 0.14:
            return [(b_shin, 1.0)]
        wf = smoothstep(0.14, 0.06, yb)
        return [(b_shin, 1.0 - wf), (b_foot, wf)]

    # 1. Exposed muscular lower thigh & knee (y = 0.415 .. 0.675, overlapping cleanly under shorts & sock cuff)
    thigh_slices = [
        (0.415, 0.060, 0.062, -0.004),  # tucked into sock top
        (0.460, 0.062, 0.065, -0.008),  # patella / lower knee
        (0.505, 0.065, 0.069, -0.011),  # knee joint (slight forward patella)
        (0.555, 0.072, 0.076, -0.008),  # vastus / lower quad bulge
        (0.615, 0.082, 0.086, -0.004),  # mid thigh
        (0.675, 0.089, 0.092, 0.000),   # inside shorts hem
    ]
    t_rings = []
    for idx, (yb, rx, rz, zc) in enumerate(thigh_slices):
        v_uv = idx / (len(thigh_slices) - 1)
        bw = leg_weights(yb)
        ring = []
        for s in range(18):
            ang = (s / 18.0) * 2.0 * math.pi
            sx = math.sin(ang)
            cz = -math.cos(ang)
            x = cx + sx * rx
            z = zc + cz * rz
            ring.append(((x * scale, yb * scale, z * scale), (s / 18.0, v_uv), bw))
        t_rings.append(ring)
    skin_surf.add_loft(t_rings, closed_ring=True, cap_bottom=True, cap_top=True)

    # 2. High athletic sock with sculpted calf gastrocnemius & front shin-guard contour (y = 0.075 .. 0.445)
    # UV.y in [0.0..1.0] from ankle (0) to knee cuff (1) so shader renders pro club top stripes!
    sock_slices = [
        (0.075, 0.044, 0.050, 0.008, 0.000, 0.000),  # inside boot collar
        (0.115, 0.044, 0.049, 0.008, 0.000, 0.000),  # Achilles / ankle
        (0.175, 0.048, 0.054, 0.006, 0.004, 0.005),  # lower shin
        (0.255, 0.057, 0.065, 0.008, 0.012, 0.009),  # lower calf + shin guard
        (0.335, 0.066, 0.074, 0.012, 0.018, 0.008),  # peak gastrocnemius calf muscle!
        (0.395, 0.064, 0.069, 0.004, 0.007, 0.004),  # upper calf taper
        (0.432, 0.064, 0.066, -0.003, 0.000, 0.000), # sock fold cuff
        (0.445, 0.066, 0.068, -0.004, 0.000, 0.000), # sock cuff top lip
    ]
    s_rings = []
    for idx, (yb, rx, rz, zc, calf_bulge, shinguard) in enumerate(sock_slices):
        v_uv = (yb - 0.075) / (0.445 - 0.075)
        bw = leg_weights(yb)
        ring = []
        for s in range(18):
            ang = (s / 18.0) * 2.0 * math.pi
            sx = math.sin(ang)
            cz = -math.cos(ang)  # -1 front, +1 back
            x = cx + sx * rx
            z = zc + cz * rz
            # Calf muscle bulge on back (+Z)
            if cz > 0.0:
                z += (cz ** 1.4) * calf_bulge
            # Subtle flat anatomical shin-guard profile on front (-Z)
            if cz < -0.35:
                z -= ((-cz - 0.35) / 0.65) * shinguard
            ring.append(((x * scale, yb * scale, z * scale), (s / 18.0, v_uv), bw))
        s_rings.append(ring)
    sock_surf.add_loft(s_rings, closed_ring=True, cap_bottom=True, cap_top=True)

    # 3. Aerodynamic sculpted football boot (heel z=+0.065 -> sleek tapered toe box z=-0.185)
    # Lofted along Z from heel (+Z) to toe (-Z) so the silhouette is genuinely curved like a real cleat!
    boot_slices = [
        # (z_pos, y_bot, y_top, half_w, x_asym_inner)
        (0.065,  0.018, 0.088, 0.034, 0.000),  # rounded heel counter back
        (0.042,  0.014, 0.105, 0.044, 0.000),  # Achilles collar
        (0.005,  0.013, 0.102, 0.047, 0.002),  # ankle collar
        (-0.040, 0.014, 0.088, 0.046, 0.004),  # arched instep / laces
        (-0.095, 0.013, 0.066, 0.050, 0.005),  # forefoot / metatarsal widest part
        (-0.145, 0.014, 0.046, 0.044, 0.003),  # sleek curved toe box
        (-0.178, 0.018, 0.032, 0.028, 0.000),  # rounded aerodynamic toe tip
        (-0.192, 0.022, 0.026, 0.012, 0.000),  # front tip cap
    ]
    b_rings = []
    segs = 16
    for idx, (zb, y_bot, y_top, hw, asym) in enumerate(boot_slices):
        u_uv = idx / (len(boot_slices) - 1)
        # Weight smoothly from Foot -> Toe across forefoot (-0.075 .. -0.135)
        w_toe = smoothstep(-0.075, -0.135, zb)
        bw = [(b_foot, 1.0 - w_toe), (b_toe, w_toe)] if w_toe > 0.001 else [(b_foot, 1.0)]
        yc = 0.5 * (y_bot + y_top)
        ry = 0.5 * (y_top - y_bot)
        ring = []
        for s in range(segs):
            ang = (s / segs) * 2.0 * math.pi
            ca = math.cos(ang)  # -1..+1 in X
            sa = math.sin(ang)  # -1 (sole) .. +1 (upper)
            # Flatten bottom soleplate cleanly while keeping sleek domed upper
            if sa < 0.0:
                y = y_bot + (1.0 + sa) * ry * 0.25
                w_scale = 0.92
            else:
                y = yc + (sa ** 0.85) * ry
                w_scale = 1.0 - 0.18 * (sa ** 1.5)
            x = cx - side * asym + ca * hw * w_scale
            # UV.y = 0 at soleplate, 1 at upper collar (shader draws soleplate + speed stripe!)
            v_uv = clamp((y - 0.012) / 0.095, 0.0, 1.0)
            ring.append(((x * scale, y * scale, zb * scale), (u_uv, v_uv), bw))
        b_rings.append(ring)
    boot_surf.add_loft(b_rings, closed_ring=True, cap_bottom=True, cap_top=True)

    # 4. Sculpted cleats / studs under the soleplate touching Y = 0.000!
    stud_coords = [
        (cx - 0.026, 0.032, b_foot),
        (cx + 0.026, 0.032, b_foot),
        (cx - 0.028, -0.075, b_foot),
        (cx + 0.028, -0.075, b_foot),
        (cx - 0.026, -0.135, b_toe),
        (cx + 0.026, -0.135, b_toe),
    ]
    for (sx, sz, sb) in stud_coords:
        boot_surf.add_sculpted_ellipsoid(
            (sx * scale, 0.008 * scale, sz * scale),
            (0.008 * scale, 0.008 * scale, 0.010 * scale),
            [(sb, 1.0)],
            u_segs=6,
            v_segs=4,
            uv_offset=(0.5, 0.02),
            uv_scale=(0.05, 0.02),
        )


def build_neck_head_hair_eyes(
    skin_surf: SurfaceBuilder,
    hair_surf: SurfaceBuilder,
    eyes_surf: SurfaceBuilder,
    scale: float,
) -> None:
    """
    Sculpted realistic human neck, athletic cranium with back-placed UV seam (UV.x=0.50 dead center face,
    UV.y in [1.05..1.95] for facial shading + stubble/beard), sculpted brow/nose/lips/ears,
    front-projected sclera+iris+pupil eyes, arched eyebrows, and non-degenerate sporty fade+quiff hair.
    """
    # 1. Athletic Neck (y = 1.460 .. 1.595) with seam placed strictly at back (+Z)
    neck_slices = [
        (1.460, 0.076, 0.071, -0.005),
        (1.495, 0.065, 0.064, -0.007),
        (1.530, 0.059, 0.061, -0.009),
        (1.565, 0.058, 0.062, -0.010),
        (1.595, 0.056, 0.060, -0.010),
    ]
    n_rings = []
    for idx, (yb, rx, rz, zc) in enumerate(neck_slices):
        w_head = smoothstep(1.525, 1.585, yb)
        w_chest = (1.0 - smoothstep(1.460, 1.505, yb)) * 0.45
        w_neck = max(0.0, 1.0 - w_head - w_chest)
        bw = [(2, w_chest), (3, w_neck), (4, w_head)]
        ring = []
        v_uv = (idx / (len(neck_slices) - 1)) * 0.90
        for s in range(17):
            u_frac = s / 16.0
            ang = -math.pi + u_frac * 2.0 * math.pi
            x = math.sin(ang) * rx
            z = zc - math.cos(ang) * rz
            ring.append(((x * scale, yb * scale, z * scale), (u_frac, v_uv), bw))
        n_rings.append(ring)
    skin_surf.add_loft(n_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 2. Sculpted Anatomical Head (chin y=1.556 -> crown y=1.792)
    # UV.x = 0.50 is exact center front face (-Z); seam at BACK (+Z, u=0.0/1.0) hidden under hair!
    # UV.y in [1.05..1.95] identifies head skin in character_kit.gdshader for crisp facial detail & beard.
    head_center = (0.0, 1.674 * scale, -0.010 * scale)
    head_radii = (0.088 * scale, 0.118 * scale, 0.104 * scale)

    u_segs_h = 32
    v_segs_h = 24
    head_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
    for iv in range(v_segs_h + 1):
        v_frac = iv / v_segs_h
        # Keep poles slightly inside [-pi/2, +pi/2] so caps stay clean & non-degenerate
        phi = lerp(-math.pi * 0.47, math.pi * 0.47, v_frac)
        cp = math.cos(phi)
        sp = math.sin(phi)
        ring_h: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
        for iu in range(u_segs_h + 1):
            u_frac = iu / u_segs_h
            theta = -math.pi + u_frac * 2.0 * math.pi  # 0 at u=0.50 (front -Z)
            lx = cp * math.sin(theta) * head_radii[0]
            ly = sp * head_radii[1]
            lz = -cp * math.cos(theta) * head_radii[2]

            nx = lx / head_radii[0]
            ny = ly / head_radii[1]
            nz = lz / head_radii[2]  # -1 = front (-Z), +1 = back (+Z)

            # Athletic square-oval jawline (less pointy, stronger masculine footballer jaw)
            if ny < -0.08:
                jaw_t = smoothstep(-0.08, -0.92, ny)
                lx *= lerp(1.0, 0.74, jaw_t * (0.55 + 0.45 * max(0.0, -nz)))
                if nz < 0.0:
                    chin_bump = math.exp(-((nx) / 0.44) ** 2) * math.exp(-((ny + 0.76) / 0.25) ** 2)
                    lz -= chin_bump * 0.012 * scale
                else:
                    lz *= lerp(1.0, 0.78, jaw_t)

            # Cranium occiput fullness at back
            if ny > 0.10 and nz > 0.0:
                occ = smoothstep(0.10, 0.65, ny) * smoothstep(0.0, 0.85, nz)
                lz += occ * 0.014 * scale
                lx *= 1.0 + occ * 0.04

            # Sculpted front facial planes (cheeks, brow ridge, eye sockets, nose bridge/tip/wings, lips)
            if nz < -0.22:
                front_w = smoothstep(-0.22, -0.58, nz)
                cheek = math.exp(-((abs(nx) - 0.56) / 0.25) ** 2) * math.exp(-((ny + 0.06) / 0.22) ** 2)
                lz -= cheek * 0.008 * scale * front_w
                lx += (1.0 if nx >= 0 else -1.0) * cheek * 0.005 * scale * front_w

                # Defined brow ridge above eyes (ny ~ +0.25)
                brow = math.exp(-((ny - 0.25) / 0.12) ** 2) * smoothstep(0.88, 0.14, abs(nx))
                lz -= brow * 0.010 * scale * front_w

                # Subtle recessed orbital sockets around eyes (ny ~ +0.09, |nx| ~ 0.36)
                eye_sock = math.exp(-((abs(nx) - 0.36) / 0.18) ** 2) * math.exp(-((ny - 0.09) / 0.13) ** 2)
                lz += eye_sock * 0.009 * scale * front_w

                # Distinct sculpted nose: bridge + tip + alar nostril wings
                nose_bridge = math.exp(-((nx) / 0.13) ** 2) * math.exp(-((ny - 0.02) / 0.19) ** 2)
                nose_tip = math.exp(-((nx) / 0.13) ** 2) * math.exp(-((ny + 0.15) / 0.11) ** 2)
                nose_wings = math.exp(-((abs(nx) - 0.15) / 0.08) ** 2) * math.exp(-((ny + 0.18) / 0.07) ** 2)
                lz -= (nose_bridge * 0.014 + nose_tip * 0.017 + nose_wings * 0.007) * scale * front_w

                # Sculpted upper & lower athletic lips (ny ~ -0.37 and -0.46) with parting crease
                upper_lip = math.exp(-((nx) / 0.25) ** 2) * math.exp(-((ny + 0.37) / 0.055) ** 2)
                lower_lip = math.exp(-((nx) / 0.23) ** 2) * math.exp(-((ny + 0.45) / 0.060) ** 2)
                mouth_crease = math.exp(-((nx) / 0.24) ** 2) * math.exp(-((ny + 0.412) / 0.024) ** 2)
                lz -= (upper_lip * 0.0075 + lower_lip * 0.0080 - mouth_crease * 0.0045) * scale * front_w

            pos = (head_center[0] + lx, head_center[1] + ly, head_center[2] + lz)
            uv = (u_frac, 1.05 + v_frac * 0.90)
            ring_h.append((pos, uv, [(4, 1.0)]))
        head_rings.append(ring_h)
    skin_surf.add_loft(head_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 3. Sculpted Ears (Left & Right, UV.y kept in body range [0.2..0.6])
    for side in (-1, 1):
        skin_surf.add_sculpted_ellipsoid(
            (side * 0.089 * scale, 1.672 * scale, -0.004 * scale),
            (0.014 * scale, 0.028 * scale, 0.018 * scale),
            [(4, 1.0)],
            u_segs=10,
            v_segs=8,
            uv_offset=(0.2, 0.2),
            uv_scale=(0.4, 0.4),
        )

    # 4. Expressive Sculpted Eyes (Front-projected UV for crisp sclera + iris + pupil!) + Arched Eyebrows
    for side in (-1, 1):
        eye_center = (side * 0.031 * scale, 1.685 * scale, -0.097 * scale)
        eye_rx = 0.0138 * scale
        eye_ry = 0.0096 * scale
        eye_rz = 0.0088 * scale
        e_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
        for iv in range(9):
            vf = iv / 8.0
            phi_e = lerp(-math.pi * 0.44, math.pi * 0.44, vf)
            cp_e = math.cos(phi_e)
            sp_e = math.sin(phi_e)
            ering: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
            for iu in range(13):
                uf = iu / 12.0
                th_e = -math.pi + uf * 2.0 * math.pi
                ex = cp_e * math.sin(th_e) * eye_rx
                ey = sp_e * eye_ry
                ez = -cp_e * math.cos(th_e) * eye_rz
                # Planar front-facing UV centered at (0.5, 0.5) on cornea (-Z front of eyeball!)
                # On back of eyeball (ez > 0), push UV toward outer sclera edge
                u_eye = clamp(0.5 + (ex / (eye_rx * 2.05)), 0.02, 0.98)
                v_eye = clamp(0.5 + (ey / (eye_ry * 2.05)), 0.02, 0.98)
                if ez > 0.0:
                    u_eye = 0.02
                    v_eye = 0.5
                ering.append(((eye_center[0] + ex, eye_center[1] + ey, eye_center[2] + ez), (u_eye, v_eye), [(4, 1.0)]))
            e_rings.append(ering)
        eyes_surf.add_loft(e_rings, closed_ring=False, cap_bottom=False, cap_top=False)

        # Arched expressive athletic eyebrow following the brow ridge
        brow_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
        brow_pts = [
            # (t_across, x_local, y_local, z_local, r_y, r_z)
            (0.00, side * 0.011, 1.703, -0.104, 0.0038, 0.0055),
            (0.30, side * 0.024, 1.707, -0.105, 0.0052, 0.0062),
            (0.68, side * 0.039, 1.708, -0.099, 0.0048, 0.0058),
            (1.00, side * 0.051, 1.704, -0.091, 0.0030, 0.0046),
        ]
        for (tb, bx, by, bz, bry, brz) in brow_pts:
            ring_b = []
            for s in range(9):
                ang = (s / 8.0) * 2.0 * math.pi
                py = by + math.sin(ang) * bry
                pz = bz + math.cos(ang) * brz
                ring_b.append(((bx * scale, py * scale, pz * scale), (tb, s / 8.0), [(4, 1.0)]))
            brow_rings.append(ring_b)
        hair_surf.add_loft(brow_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 5. Sculpted Modern Sporty Haircut (Non-degenerate domed loft: zero collapsed rings, clean fade + quiff!)
    hair_center = (0.0, 1.690 * scale, -0.003 * scale)
    hair_radii = (0.094 * scale, 0.118 * scale, 0.111 * scale)
    u_segs_hr = 28
    v_segs_hr = 14
    hair_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
    for iv in range(v_segs_hr + 1):
        vf = iv / v_segs_hr  # 0 = lower hairline border, 1 = top crown
        ring_hr: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
        for iu in range(u_segs_hr + 1):
            uf = iu / u_segs_hr
            theta = -math.pi + uf * 2.0 * math.pi  # 0 = front (-Z), +-pi = back (+Z)
            sin_t = math.sin(theta)
            cos_t = math.cos(theta)  # +1 front, -1 back
            # Smoothly vary hairline phi_min around head: high across forehead, tapered down sides & nape!
            if cos_t >= 0.0:
                # Forehead & temples
                temple_dip = 0.20 * (abs(sin_t) ** 1.4)
                phi_min = 0.29 - temple_dip
            else:
                # Back & lower fade behind ears
                phi_min = -0.46 + 0.36 * (1.0 + cos_t)
            phi_max = math.pi * 0.475
            phi_h = lerp(phi_min, phi_max, vf)
            cp_h = math.cos(phi_h)
            sp_h = math.sin(phi_h)
            # Tuck hairline rim slightly inward into skull at vf=0 so there's zero floating gap
            rim_tuck = lerp(0.935, 1.0, smoothstep(0.0, 0.22, vf))
            lx = cp_h * sin_t * hair_radii[0] * rim_tuck
            ly = sp_h * hair_radii[1]
            lz = -cp_h * cos_t * hair_radii[2] * rim_tuck

            # Sculpted textured top volume + athletic swept front quiff
            top_v = smoothstep(0.28, 0.92, vf)
            wave = math.sin(sin_t * 5.5 - cos_t * 3.8) * 0.0045 * scale * top_v
            ly += top_v * 0.017 * scale + wave
            if cos_t > -0.15:
                quiff = smoothstep(-0.15, 0.80, cos_t) * smoothstep(0.35, 0.88, vf) * smoothstep(0.85, 0.12, abs(sin_t))
                ly += quiff * 0.020 * scale
                lz -= quiff * 0.014 * scale

            pos = (hair_center[0] + lx, hair_center[1] + ly, hair_center[2] + lz)
            ring_hr.append((pos, (uf, vf), [(4, 1.0)]))
        hair_rings.append(ring_hr)
    hair_surf.add_loft(hair_rings, closed_ring=False, cap_bottom=False, cap_top=False)


def pad4(data: bytearray) -> None:
    while len(data) % 4 != 0:
        data.append(0)


def export_glb(
    output_path: Path,
    model_name: str,
    joints: List[Vec3],
    surfaces: List[SurfaceBuilder],
    materials_meta: List[Dict],
) -> Dict:
    """Packs skeleton, inverse bind matrices, and skinned multi-primitive mesh into a valid glTF 2.0 GLB."""
    bin_buf = bytearray()
    buffer_views: List[Dict] = []
    accessors: List[Dict] = []

    def append_buffer_view(raw_bytes: bytes, target: int = 0) -> int:
        pad4(bin_buf)
        offset = len(bin_buf)
        bin_buf.extend(raw_bytes)
        bv: Dict = {
            "buffer": 0,
            "byteOffset": offset,
            "byteLength": len(raw_bytes),
        }
        if target != 0:
            bv["target"] = target
        idx = len(buffer_views)
        buffer_views.append(bv)
        return idx

    def append_accessor(
        bv_idx: int,
        comp_type: int,
        count: int,
        acc_type: str,
        min_v: List[float] = None,
        max_v: List[float] = None,
    ) -> int:
        acc: Dict = {
            "bufferView": bv_idx,
            "componentType": comp_type,
            "count": count,
            "type": acc_type,
        }
        if min_v is not None:
            acc["min"] = min_v
        if max_v is not None:
            acc["max"] = max_v
        idx = len(accessors)
        accessors.append(acc)
        return idx

    # 1. Inverse bind matrices (19 x MAT4 column-major float32)
    # Since every joint has identity rest rotation, IBM = translate(-joint_world_pos)
    ibm_bytes = bytearray()
    for (jx, jy, jz) in joints:
        mat = [
            1.0, 0.0, 0.0, 0.0,
            0.0, 1.0, 0.0, 0.0,
            0.0, 0.0, 1.0, 0.0,
            -jx, -jy, -jz, 1.0,
        ]
        ibm_bytes.extend(struct.pack("<16f", *mat))
    ibm_bv = append_buffer_view(bytes(ibm_bytes))
    ibm_acc = append_accessor(ibm_bv, 5126, len(joints), "MAT4")

    # 2. Build mesh primitives (one per material surface)
    primitives: List[Dict] = []
    total_verts = 0
    total_tris = 0

    for surf in surfaces:
        if not surf.positions or not surf.indices:
            continue
        normals = surf.compute_smooth_normals()
        nv = len(surf.positions)
        ni = len(surf.indices)
        total_verts += nv
        total_tris += ni // 3

        # Positions (VEC3 float32)
        min_p = [min(p[k] for p in surf.positions) for k in range(3)]
        max_p = [max(p[k] for p in surf.positions) for k in range(3)]
        pos_bytes = bytearray()
        for p in surf.positions:
            pos_bytes.extend(struct.pack("<3f", p[0], p[1], p[2]))
        pos_bv = append_buffer_view(bytes(pos_bytes), 34962)
        pos_acc = append_accessor(pos_bv, 5126, nv, "VEC3", min_p, max_p)

        # Normals (VEC3 float32)
        nrm_bytes = bytearray()
        for n in normals:
            nrm_bytes.extend(struct.pack("<3f", n[0], n[1], n[2]))
        nrm_bv = append_buffer_view(bytes(nrm_bytes), 34962)
        nrm_acc = append_accessor(nrm_bv, 5126, nv, "VEC3")

        # Texcoords (VEC2 float32)
        uv_bytes = bytearray()
        for uv in surf.uvs:
            uv_bytes.extend(struct.pack("<2f", uv[0], uv[1]))
        uv_bv = append_buffer_view(bytes(uv_bytes), 34962)
        uv_acc = append_accessor(uv_bv, 5126, nv, "VEC2")

        # JOINTS_0 (VEC4 unsigned short 5123)
        j_bytes = bytearray()
        for j4 in surf.joints:
            j_bytes.extend(struct.pack("<4H", j4[0], j4[1], j4[2], j4[3]))
        j_bv = append_buffer_view(bytes(j_bytes), 34962)
        j_acc = append_accessor(j_bv, 5123, nv, "VEC4")

        # WEIGHTS_0 (VEC4 float32)
        w_bytes = bytearray()
        for w4 in surf.weights:
            w_bytes.extend(struct.pack("<4f", w4[0], w4[1], w4[2], w4[3]))
        w_bv = append_buffer_view(bytes(w_bytes), 34962)
        w_acc = append_accessor(w_bv, 5126, nv, "VEC4")

        # Indices (SCALAR unsigned int 5125)
        idx_bytes = bytearray()
        for idx_val in surf.indices:
            idx_bytes.extend(struct.pack("<I", idx_val))
        idx_bv = append_buffer_view(bytes(idx_bytes), 34963)
        idx_acc = append_accessor(idx_bv, 5125, ni, "SCALAR")

        primitives.append({
            "attributes": {
                "POSITION": pos_acc,
                "NORMAL": nrm_acc,
                "TEXCOORD_0": uv_acc,
                "JOINTS_0": j_acc,
                "WEIGHTS_0": w_acc,
            },
            "indices": idx_acc,
            "material": surf.material_index,
            "mode": 4,
        })

    # 3. Scene Node Hierarchy:
    # Node 0: CharacterRoot -> children: [1 (Hips), 20 (BodyMesh)]
    # Nodes 1..19: 19 bones (bone index bi -> glTF node bi + 1)
    # Node 20: Skinned BodyMesh referencing skin 0 & mesh 0
    nodes: List[Dict] = []

    # Node 0: root
    nodes.append({
        "name": model_name,
        "children": [1, len(joints) + 1],
    })

    # Compute bone children map
    bone_children: Dict[int, List[int]] = {i: [] for i in range(len(joints))}
    for bi, parent_i in enumerate(BONE_PARENTS):
        if parent_i >= 0:
            bone_children[parent_i].append(bi + 1)

    for bi, name in enumerate(BONE_NAMES):
        parent_i = BONE_PARENTS[bi]
        if parent_i < 0:
            local_t = joints[bi]
        else:
            local_t = v_sub(joints[bi], joints[parent_i])
        node_def: Dict = {
            "name": name,
            "translation": [round(local_t[0], 6), round(local_t[1], 6), round(local_t[2], 6)],
            "rotation": [0.0, 0.0, 0.0, 1.0],
        }
        if bone_children[bi]:
            node_def["children"] = bone_children[bi]
        nodes.append(node_def)

    # Skinned mesh node
    nodes.append({
        "name": "BodyMesh",
        "mesh": 0,
        "skin": 0,
    })

    joint_node_indices = [bi + 1 for bi in range(len(joints))]

    gltf_doc = {
        "asset": {
            "version": "2.0",
            "generator": "Soccer3D Anatomical Humanoid Builder (build_humanoid_glb.py)",
        },
        "scene": 0,
        "scenes": [
            {
                "name": "Scene",
                "nodes": [0],
            }
        ],
        "nodes": nodes,
        "meshes": [
            {
                "name": f"{model_name}_Mesh",
                "primitives": primitives,
            }
        ],
        "skins": [
            {
                "name": "Skeleton3D",
                "inverseBindMatrices": ibm_acc,
                "joints": joint_node_indices,
                "skeleton": 1,
            }
        ],
        "materials": materials_meta,
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [
            {
                "byteLength": len(bin_buf),
            }
        ],
    }

    pad4(bin_buf)
    json_bytes = json.dumps(gltf_doc, separators=(",", ":")).encode("utf-8")
    while len(json_bytes) % 4 != 0:
        json_bytes += b" "

    total_length = 12 + 8 + len(json_bytes) + 8 + len(bin_buf)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    with open(output_path, "wb") as f:
        # GLB Header: magic, version 2, total_length
        f.write(struct.pack("<3I", 0x46546C67, 2, total_length))
        # JSON Chunk
        f.write(struct.pack("<2I", len(json_bytes), 0x4E4F534A))
        f.write(json_bytes)
        # BIN Chunk
        f.write(struct.pack("<2I", len(bin_buf), 0x004E4942))
        f.write(bin_buf)

    return {
        "path": str(output_path),
        "bytes": total_length,
        "bones": len(joints),
        "surfaces": len(primitives),
        "vertices": total_verts,
        "triangles": total_tris,
    }


def build_character(is_goalkeeper: bool, out_path: Path) -> Dict:
    scale = (1.88 / 1.80) if is_goalkeeper else 1.0
    shoulder_w_mult = 1.05 if is_goalkeeper else 1.0
    joints = get_base_joint_positions(scale=scale, shoulder_w_mult=shoulder_w_mult)

    # Consistent surface slots across footballer and goalkeeper:
    # 0: Jersey, 1: Shorts, 2: Skin, 3: Hair, 4: Socks, 5: Boots, 6: Eyes, (7: Gloves on GK)
    surf_jersey = SurfaceBuilder("Jersey", 0)
    surf_shorts = SurfaceBuilder("Shorts", 1)
    surf_skin = SurfaceBuilder("Skin", 2)
    surf_hair = SurfaceBuilder("Hair", 3)
    surf_socks = SurfaceBuilder("Socks", 4)
    surf_boots = SurfaceBuilder("Boots", 5)
    surf_eyes = SurfaceBuilder("Eyes", 6)
    surf_gloves = SurfaceBuilder("Gloves", 7)

    build_torso_jersey(surf_jersey, scale, shoulder_w_mult, is_goalkeeper)
    build_shorts_and_pelvis(surf_shorts, scale)
    build_neck_head_hair_eyes(surf_skin, surf_hair, surf_eyes, scale)

    for side in (-1, 1):
        build_arm_chain(surf_jersey, surf_skin, surf_gloves, joints, side, scale, is_goalkeeper)
        build_leg_and_boot(surf_skin, surf_socks, surf_boots, side, scale)

    materials_meta = [
        {
            "name": "Mat_Jersey",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.98, 0.44, 0.06, 1.0] if is_goalkeeper else [0.09, 0.34, 0.86, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 0.62,
            },
        },
        {
            "name": "Mat_Shorts",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.09, 0.10, 0.14, 1.0] if is_goalkeeper else [0.06, 0.11, 0.24, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 0.66,
            },
        },
        {
            "name": "Mat_Skin",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.86, 0.66, 0.52, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 0.56,
            },
        },
        {
            "name": "Mat_Hair",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.11, 0.08, 0.06, 1.0],
                "metallicFactor": 0.02,
                "roughnessFactor": 0.64,
            },
        },
        {
            "name": "Mat_Socks",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.94, 0.95, 0.98, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 0.68,
            },
        },
        {
            "name": "Mat_Boots",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.98, 0.62, 0.08, 1.0],
                "metallicFactor": 0.12,
                "roughnessFactor": 0.34,
            },
        },
        {
            "name": "Mat_Eyes",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.06, 0.07, 0.09, 1.0],
                "metallicFactor": 0.05,
                "roughnessFactor": 0.15,
            },
        },
    ]

    surfaces = [surf_jersey, surf_shorts, surf_skin, surf_hair, surf_socks, surf_boots, surf_eyes]
    if is_goalkeeper:
        materials_meta.append({
            "name": "Mat_Gloves",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.76, 0.98, 0.18, 1.0],
                "metallicFactor": 0.02,
                "roughnessFactor": 0.38,
            },
        })
        surfaces.append(surf_gloves)

    model_name = "GoalkeeperHuman" if is_goalkeeper else "FootballerHuman"
    stats = export_glb(out_path, model_name, joints, surfaces, materials_meta)
    return stats


def main() -> None:
    repo_root = Path(__file__).resolve().parent.parent
    out_dir = repo_root / "assets" / "models" / "characters"
    out_dir.mkdir(parents=True, exist_ok=True)

    stats_field = build_character(False, out_dir / "footballer_human.glb")
    stats_gk = build_character(True, out_dir / "goalkeeper_human.glb")

    print("[build_humanoid_glb] Generated footballer_human.glb:", json.dumps(stats_field))
    print("[build_humanoid_glb] Generated goalkeeper_human.glb:", json.dumps(stats_gk))


if __name__ == "__main__":
    main()

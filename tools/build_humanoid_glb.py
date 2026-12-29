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
        (0.0, 1.495, -0.008),              # 3  Neck
        (0.0, 1.565, -0.011),              # 4  Head
        (-0.208 * sw, 1.430, 0.004),       # 5  UpperArm_L
        (-0.268 * sw, 1.155, 0.012),       # 6  LowerArm_L
        (-0.308 * sw, 0.905, -0.014),      # 7  Hand_L
        (0.208 * sw, 1.430, 0.004),        # 8  UpperArm_R
        (0.268 * sw, 1.155, 0.012),        # 9  LowerArm_R
        (0.308 * sw, 0.905, -0.014),       # 10 Hand_R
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
        if l01 < 4.5e-4 or l02 < 4.5e-4 or l12 < 4.5e-4:
            return
        area2 = v_len(v_cross(e01, e02))
        if area2 < 8.0e-7 or (area2 / (l01 * l02)) < 0.015:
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
            phi = lerp(-math.pi * 0.44, math.pi * 0.44, v_frac)
            cp = math.cos(phi)
            sp = math.sin(phi)
            ring: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
            for iu in range(u_segs):
                u_frac = iu / u_segs
                theta = u_frac * 2.0 * math.pi
                lx = cp * math.sin(theta) * radii[0]
                ly = sp * radii[1]
                lz = -cp * math.cos(theta) * radii[2]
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

    def compute_tangents(self, normals: List[Vec3]) -> List[Tuple[float, float, float, float]]:
        """Computes orthonormal VEC4 glTF tangents (xyz + handedness w) per vertex for artifact-free GL Compatibility shading."""
        n_verts = len(self.positions)
        tan1: List[List[float]] = [[0.0, 0.0, 0.0] for _ in range(n_verts)]
        tan2: List[List[float]] = [[0.0, 0.0, 0.0] for _ in range(n_verts)]

        for t in range(0, len(self.indices), 3):
            i0, i1, i2 = self.indices[t], self.indices[t + 1], self.indices[t + 2]
            p0, p1, p2 = self.positions[i0], self.positions[i1], self.positions[i2]
            uv0, uv1, uv2 = self.uvs[i0], self.uvs[i1], self.uvs[i2]
            x1, y1, z1 = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
            x2, y2, z2 = p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]
            s1, t1 = uv1[0] - uv0[0], uv1[1] - uv0[1]
            s2, t2 = uv2[0] - uv0[0], uv2[1] - uv0[1]
            denom = s1 * t2 - s2 * t1
            if abs(denom) < 1e-8:
                continue
            r = 1.0 / denom
            sdir = ((t2 * x1 - t1 * x2) * r, (t2 * y1 - t1 * y2) * r, (t2 * z1 - t1 * z2) * r)
            tdir = ((s1 * x2 - s2 * x1) * r, (s1 * y2 - s2 * y1) * r, (s1 * z2 - s2 * z1) * r)
            for idx in (i0, i1, i2):
                tan1[idx][0] += sdir[0]
                tan1[idx][1] += sdir[1]
                tan1[idx][2] += sdir[2]
                tan2[idx][0] += tdir[0]
                tan2[idx][1] += tdir[1]
                tan2[idx][2] += tdir[2]

        out: List[Tuple[float, float, float, float]] = []
        for i in range(n_verts):
            n = normals[i]
            t_vec = (tan1[i][0], tan1[i][1], tan1[i][2])
            dot_nt = v_dot(n, t_vec)
            ortho = (t_vec[0] - n[0] * dot_nt, t_vec[1] - n[1] * dot_nt, t_vec[2] - n[2] * dot_nt)
            if v_len(ortho) < 1e-6:
                ref = (1.0, 0.0, 0.0) if abs(n[0]) < 0.85 else (0.0, 0.0, 1.0)
                ortho = v_norm(v_cross(n, ref))
                w_sign = 1.0
            else:
                ortho = v_norm(ortho)
                b_vec = (tan2[i][0], tan2[i][1], tan2[i][2])
                w_sign = -1.0 if v_dot(v_cross(n, ortho), b_vec) < 0.0 else 1.0
            out.append((ortho[0], ortho[1], ortho[2], w_sign))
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
        (1.300, 0.194, 0.134, 0.122, -0.005, 0.18),  # upper chest / broad lats
        (1.375, 0.208, 0.124, 0.116, -0.003, 0.10),  # deltoid / clavicle shelf
        (1.430, 0.192, 0.106, 0.104, -0.003, 0.04),  # smooth rounded shoulder slope
        (1.472, 0.132, 0.088, 0.089, -0.006, 0.00),  # athletic trapezius slope
        (1.512, 0.082, 0.075, 0.076, -0.008, 0.00),  # raised collar opening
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
                u_uv = clamp(0.75 + (x / (0.22 * shoulder_w_mult)) * 0.225, 0.51, 0.99)

            # Slight V-dip at front collar
            y_adj = yb
            if yb > 1.46 and z < zc:
                front_center = max(0.0, 1.0 - abs(x) / 0.08)
                y_adj -= front_center * 0.026

            bw = torso_weights_for_y(yb)
            # Blend outer shoulder area slightly with UpperArm so armpit/deltoid moves smoothly
            if yb >= 1.32 and abs(x) > 0.140 * shoulder_w_mult:
                arm_w = smoothstep(0.140 * shoulder_w_mult, 0.220 * shoulder_w_mult, abs(x)) * 0.42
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
    Sculpted continuous arm: smooth rounded deltoid shoulder cap, bicep, elbow taper, forearm, wrist,
    and seamless anatomically sculpted hand (or padded goalkeeper glove).
    """
    b_chest = 2
    b_upper = 8 if side > 0 else 5
    b_lower = 9 if side > 0 else 6
    b_hand = 10 if side > 0 else 7

    p_sh = joints[b_upper]
    p_el = joints[b_lower]
    p_wr = joints[b_hand]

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
        if u < 0.22:
            w_c = (1.0 - smoothstep(0.0, 0.22, u)) * 0.48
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
        axis = v_norm(v_sub(c_next, c_prev))
        ref_fwd = (0.0, 0.0, -1.0)
        right = v_norm(v_cross(axis, ref_fwd))
        fwd = v_norm(v_cross(right, axis))
        bw = arm_weights(u)
        ring: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
        for s in range(segs + 1):
            ang = seam_offset + (s / segs) * 2.0 * math.pi
            ca = math.cos(ang)
            sa = math.sin(ang)
            offset = v_add(v_mul(right, ca * rx * scale), v_mul(fwd, sa * rz * scale))
            pos = v_add(c, offset)
            ring.append((pos, (s / segs, uv_y), bw))
        return ring

    arm_seam = math.pi * 0.75 if side > 0 else -math.pi * 0.25

    # 1. Smoothly contoured sleeve curving naturally out of the deltoid/yoke (zero square step!)
    if is_goalkeeper:
        sleeve_slices = [
            (-0.04, 0.044, 0.048),  # deeply tucked inside torso yoke
            (0.04,  0.058, 0.059),  # smooth rounded deltoid dome
            (0.16,  0.062, 0.062),  # upper bicep
            (0.36,  0.060, 0.060),  # mid bicep
            (0.60,  0.057, 0.057),  # lower bicep
            (0.84,  0.052, 0.052),  # elbow
            (1.04,  0.050, 0.050),  # elbow fold
            (1.32,  0.049, 0.047),  # upper forearm
            (1.66,  0.043, 0.041),  # lower forearm
            (1.92,  0.039, 0.036),  # wrist cuff
        ]
    else:
        sleeve_slices = [
            (-0.04, 0.042, 0.046),  # deeply tucked inside shoulder yoke
            (0.05,  0.057, 0.058),  # smooth deltoid curve
            (0.16,  0.062, 0.061),  # athletic upper bicep
            (0.32,  0.060, 0.059),  # mid sleeve
            (0.47,  0.059, 0.058),  # sleeve hem
            (0.55,  0.060, 0.059),  # sleeve cuff lip
        ]

    sleeve_rings = []
    for idx, (u_val, rx, rz) in enumerate(sleeve_slices):
        u_clamped = clamp(u_val, 0.0, 2.0)
        v_coord = 1.15 + (idx / max(len(sleeve_slices) - 1, 1)) * 0.70
        ring = make_arm_ring(u_clamped, rx, rz, v_coord, segs=16, seam_offset=arm_seam)
        if u_val < 0.0:
            ring = [((p[0] - side * 0.036 * scale, p[1] - 0.014 * scale, p[2]), uv, bw) for (p, uv, bw) in ring]
        elif u_val < 0.08:
            ring = [((p[0] - side * 0.014 * scale, p[1] - 0.004 * scale, p[2]), uv, bw) for (p, uv, bw) in ring]
        sleeve_rings.append(ring)
    jersey_surf.add_loft(sleeve_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 2. Bare Arm + Seamless Continuous Hand (Footballer) or Goalkeeper Padded Glove
    hand_dir = v_norm(v_sub(p_wr, p_el))
    ref_fwd = (0.0, 0.0, -1.0)
    h_right = v_norm(v_cross(hand_dir, ref_fwd))
    h_fwd = v_norm(v_cross(h_right, hand_dir))
    bw_hand = [(b_hand, 1.0)]

    if not is_goalkeeper:
        # Single continuous welded loft from inside sleeve -> forearm -> wrist -> palm -> rounded fingertips!
        # Identical smooth normals, tangents, and skin UV range (<1.0) guarantee exact skin match with forearms.
        arm_hand_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
        bare_slices = [
            (0.45, 0.051, 0.051, 0.00),  # inside sleeve
            (0.62, 0.050, 0.049, 0.14),  # lower bicep
            (0.84, 0.045, 0.045, 0.28),  # above elbow
            (1.00, 0.043, 0.044, 0.38),  # elbow
            (1.22, 0.046, 0.044, 0.50),  # forearm brachioradialis
            (1.52, 0.040, 0.038, 0.62),  # mid forearm
            (1.80, 0.034, 0.032, 0.72),  # lower forearm
            (1.98, 0.030, 0.029, 0.78),  # smooth anatomical wrist
        ]
        for (u, rx, rz, vy) in bare_slices:
            arm_hand_rings.append(make_arm_ring(u, rx, rz, vy, segs=16, seam_offset=arm_seam))

        hand_ext_slices = [
            # (dist_past_wrist, rx_thickness, rz_width, inward_curl, vy, hand_weight)
            (0.022, 0.025, 0.034, 0.002, 0.82, 0.94),  # palm heel
            (0.056, 0.023, 0.036, 0.005, 0.86, 1.00),  # knuckles / athletic palm
            (0.092, 0.019, 0.033, 0.008, 0.90, 1.00),  # mid fingers gently cupped
            (0.124, 0.015, 0.027, 0.011, 0.93, 1.00),  # distal fingers
            (0.145, 0.011, 0.019, 0.012, 0.96, 1.00),  # rounded fingertip bevel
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

        # Clean closed thumb as a tapered loft (zero pole slivers, exact skin lighting!)
        thumb_base = v_add(
            v_add(p_wr, v_mul(hand_dir, 0.024 * scale)),
            v_add(v_mul(h_fwd, 0.022 * scale), v_mul(h_right, -side * 0.008 * scale)),
        )
        thumb_dir = v_norm(v_add(v_mul(hand_dir, 0.80), v_add(v_mul(h_fwd, 0.54), v_mul(h_right, -side * 0.24))))
        t_right = v_norm(v_cross(thumb_dir, h_fwd))
        t_fwd = v_norm(v_cross(t_right, thumb_dir))
        thumb_slices = [
            (0.000, 0.014, 0.015, 0.80),
            (0.022, 0.013, 0.014, 0.84),
            (0.044, 0.011, 0.012, 0.88),
            (0.064, 0.009, 0.010, 0.93),
        ]
        th_rings = []
        for (td, rx_t, rz_t, vy_t) in thumb_slices:
            tc = v_add(thumb_base, v_mul(thumb_dir, td * scale))
            tring = []
            for s in range(8):
                ang = (s / 8.0) * 2.0 * math.pi
                off_t = v_add(v_mul(t_right, math.cos(ang) * rx_t * scale), v_mul(t_fwd, math.sin(ang) * rz_t * scale))
                tring.append((v_add(tc, off_t), (s / 8.0, vy_t), bw_hand))
            th_rings.append(tring)
        skin_surf.add_loft(th_rings, closed_ring=True, cap_bottom=False, cap_top=True)

        # Rounded fingertip dome cap cleanly closing the hand without tiny pole slivers
        cap_rings = []
        for (c_dist, c_rx, c_rz, c_curl, c_vy) in [
            (0.143, 0.0115, 0.0195, 0.012, 0.96),
            (0.154, 0.0085, 0.0140, 0.013, 0.98),
        ]:
            cc = v_add(v_add(p_wr, v_mul(hand_dir, c_dist * scale)), v_mul(h_right, -side * c_curl * scale))
            cring = []
            for s in range(8):
                ang = arm_seam + (s / 8.0) * 2.0 * math.pi
                off_c = v_add(v_mul(h_right, math.cos(ang) * c_rx * scale), v_mul(h_fwd, math.sin(ang) * c_rz * scale))
                cring.append((v_add(cc, off_c), (s / 8.0, c_vy), bw_hand))
            cap_rings.append(cring)
        skin_surf.add_loft(cap_rings, closed_ring=True, cap_bottom=False, cap_top=True)
    else:
        # Padded athletic goalkeeper glove: thick wrist strap + wide padded palm + sculpted finger mitt & thumb
        glove_slices = [
            (-0.025, 0.044, 0.040, 0.00),  # velcro wrist strap
            (0.010,  0.045, 0.042, 0.00),  # strap top
            (0.045,  0.042, 0.058, 0.005), # palm base
            (0.095,  0.036, 0.068, 0.008), # padded knuckles / latex grip
            (0.145,  0.030, 0.062, 0.006), # padded fingers
            (0.185,  0.022, 0.046, 0.002), # fingertips
            (0.200,  0.012, 0.022, 0.000), # rounded tip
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
            (0.013 * scale, 0.011 * scale, 0.023 * scale),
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
    Sculpted realistic athletic neck, proportioned masculine cranium (UV.x=0.50 dead center face,
    UV.y in [1.05..1.95] for facial shading + stubble/beard), sculpted ears with helix/concha/lobe,
    almond sclera+iris+pupil eyes, natural tapered eyebrows, and a snug rounded sporty haircut (ZERO cone!).
    """
    # 1. Proportioned Athletic Neck (y = 1.455 .. 1.580) tapering cleanly from traps into jaw/cranium
    neck_slices = [
        (1.455, 0.078, 0.073, -0.005),  # trapezius / collar base
        (1.490, 0.066, 0.065, -0.007),  # lower neck
        (1.522, 0.061, 0.062, -0.009),  # mid athletic neck
        (1.552, 0.060, 0.062, -0.010),  # upper neck under jaw
        (1.580, 0.058, 0.060, -0.010),  # tucked smoothly into skull base
    ]
    n_rings = []
    for idx, (yb, rx, rz, zc) in enumerate(neck_slices):
        w_head = smoothstep(1.515, 1.572, yb)
        w_chest = (1.0 - smoothstep(1.455, 1.500, yb)) * 0.48
        w_neck = max(0.0, 1.0 - w_head - w_chest)
        bw = [(2, w_chest), (3, w_neck), (4, w_head)]
        ring = []
        v_uv = (idx / (len(neck_slices) - 1)) * 0.85
        for s in range(17):
            u_frac = s / 16.0
            ang = -math.pi + u_frac * 2.0 * math.pi
            x = math.sin(ang) * rx
            z = zc - math.cos(ang) * rz
            ring.append(((x * scale, yb * scale, z * scale), (u_frac, v_uv), bw))
        n_rings.append(ring)
    skin_surf.add_loft(n_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 2. Sculpted Anatomical Head (chin y=1.533 -> crown y=1.763; balanced 7.6-head pro athlete ratio)
    # UV.x = 0.50 is exact center front face (-Z); seam at BACK (+Z, u=0.0/1.0) hidden under hair!
    # UV.y in [1.05..1.95] identifies head skin in character_kit.gdshader for crisp facial detail & beard.
    head_center = (0.0, 1.648 * scale, -0.010 * scale)
    head_radii = (0.095 * scale, 0.115 * scale, 0.107 * scale)

    u_segs_h = 34
    v_segs_h = 26
    head_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
    for iv in range(v_segs_h + 1):
        v_frac = iv / v_segs_h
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

            # Defined athletic masculine jawline (strong gonial angles, smooth rounded chin)
            if ny < -0.06:
                jaw_t = smoothstep(-0.06, -0.92, ny)
                # Keep side jaw corners firmer around ny=-0.45 before rounding smoothly into chin
                gonial = math.exp(-((abs(nx) - 0.68) / 0.24) ** 2) * math.exp(-((ny + 0.46) / 0.22) ** 2)
                lx *= lerp(1.0, 0.78, jaw_t * (0.48 + 0.52 * max(0.0, -nz)))
                lx += (1.0 if nx >= 0 else -1.0) * gonial * 0.008 * scale
                if nz < 0.0:
                    chin_pad = math.exp(-((nx) / 0.42) ** 2) * math.exp(-((ny + 0.76) / 0.22) ** 2)
                    lz -= chin_pad * 0.010 * scale
                else:
                    lz *= lerp(1.0, 0.76, jaw_t)

            # Cranium occiput fullness at back
            if ny > 0.08 and nz > 0.0:
                occ = smoothstep(0.08, 0.62, ny) * smoothstep(0.0, 0.85, nz)
                lz += occ * 0.013 * scale
                lx *= 1.0 + occ * 0.035

            # Sculpted front facial planes (cheekbones, brow ridge, eye sockets, nose, lips)
            if nz < -0.20:
                front_w = smoothstep(-0.20, -0.56, nz)
                cheek = math.exp(-((abs(nx) - 0.54) / 0.24) ** 2) * math.exp(-((ny + 0.08) / 0.20) ** 2)
                lz -= cheek * 0.0085 * scale * front_w
                lx += (1.0 if nx >= 0 else -1.0) * cheek * 0.0055 * scale * front_w

                # Defined athletic brow ridge above eyes (ny ~ +0.23)
                brow = math.exp(-((ny - 0.23) / 0.11) ** 2) * smoothstep(0.86, 0.12, abs(nx))
                lz -= brow * 0.0095 * scale * front_w

                # Recessed orbital eye sockets aligned cleanly to eyeballs (ny ~ +0.06, |nx| ~ 0.34)
                eye_sock = math.exp(-((abs(nx) - 0.34) / 0.17) ** 2) * math.exp(-((ny - 0.06) / 0.12) ** 2)
                lz += eye_sock * 0.0095 * scale * front_w

                # Crisp sculpted nose: narrow bridge + rounded tip + subtle nostril wings
                nose_bridge = math.exp(-((nx) / 0.11) ** 2) * math.exp(-((ny - 0.01) / 0.18) ** 2)
                nose_tip = math.exp(-((nx) / 0.12) ** 2) * math.exp(-((ny + 0.15) / 0.10) ** 2)
                nose_wings = math.exp(-((abs(nx) - 0.145) / 0.075) ** 2) * math.exp(-((ny + 0.185) / 0.065) ** 2)
                lz -= (nose_bridge * 0.0145 + nose_tip * 0.0185 + nose_wings * 0.0075) * scale * front_w

                # Sculpted athletic upper & lower lips (ny ~ -0.37 and -0.45) with clean parting crease
                upper_lip = math.exp(-((nx) / 0.24) ** 2) * math.exp(-((ny + 0.37) / 0.052) ** 2)
                lower_lip = math.exp(-((nx) / 0.22) ** 2) * math.exp(-((ny + 0.45) / 0.056) ** 2)
                mouth_crease = math.exp(-((nx) / 0.23) ** 2) * math.exp(-((ny + 0.41) / 0.022) ** 2)
                lz -= (upper_lip * 0.0072 + lower_lip * 0.0078 - mouth_crease * 0.0046) * scale * front_w

            pos = (head_center[0] + lx, head_center[1] + ly, head_center[2] + lz)
            uv = (u_frac, 1.05 + v_frac * 0.90)
            ring_h.append((pos, uv, [(4, 1.0)]))
        head_rings.append(ring_h)
    skin_surf.add_loft(head_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 3. Sculpted Anatomical Ears (Left & Right: tilted helix rim, inner concha concavity, rounded lobe)
    for side in (-1, 1):
        def ear_deform(lx: float, ly: float, lz: float, theta: float, phi: float, s: int = side) -> Vec3:
            # Angle ear slightly backward at top and flare outer helix gently away from skull
            ny_e = clamp(ly / (0.031 * scale), -1.0, 1.0)
            nz_e = clamp(lz / (0.019 * scale), -1.0, 1.0)
            # Tilt top of ear slightly toward +Z (back) and taper bottom into natural earlobe
            lz_out = lz + ny_e * 0.0055 * scale
            if ny_e < -0.25:
                lobe_t = smoothstep(-0.25, -1.0, ny_e)
                lz_out *= lerp(1.0, 0.72, lobe_t)
            # Flare outer rear helix slightly outward and press front-outer concha inward for realism
            out_side = (lx * s) > 0.0
            lx_out = lx
            if out_side:
                helix_flare = smoothstep(-0.2, 0.85, nz_e) * (1.0 - 0.35 * abs(ny_e))
                concha_dip = smoothstep(0.25, -0.65, nz_e) * math.exp(-((ny_e + 0.05) / 0.55) ** 2)
                lx_out += s * (helix_flare * 0.0045 - concha_dip * 0.0042) * scale
            return (lx_out, ly, lz_out)

        skin_surf.add_sculpted_ellipsoid(
            (side * 0.094 * scale, 1.646 * scale, 0.003 * scale),
            (0.0125 * scale, 0.031 * scale, 0.019 * scale),
            [(4, 1.0)],
            u_segs=10,
            v_segs=8,
            uv_offset=(0.15, 0.22),
            uv_scale=(0.35, 0.28),
            deform_fn=ear_deform,
        )

    # 4. Crisp Almond-Proportioned Eyes + Natural Tapered Eyebrows
    for side in (-1, 1):
        eye_center = (side * 0.0320 * scale, 1.6545 * scale, -0.1016 * scale)
        eye_rx = 0.0146 * scale
        eye_ry = 0.0084 * scale
        eye_rz = 0.0090 * scale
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
                u_eye = clamp(0.5 + (ex / (eye_rx * 1.92)), 0.02, 0.98)
                v_eye = clamp(0.5 + (ey / (eye_ry * 1.92)), 0.02, 0.98)
                if ez > 0.0:
                    u_eye = 0.02
                    v_eye = 0.5
                ering.append(((eye_center[0] + ex, eye_center[1] + ey, eye_center[2] + ez), (u_eye, v_eye), [(4, 1.0)]))
            e_rings.append(ering)
        eyes_surf.add_loft(e_rings, closed_ring=False, cap_bottom=False, cap_top=False)

        # Natural tapered athletic eyebrow hugging the brow ridge cleanly (UV.y in [1.20..1.80] marks eyebrow!)
        brow_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
        brow_pts = [
            # (t_across, x_local, y_local, z_local, r_y, r_z)
            (0.00, side * 0.012, 1.6685, -0.1118, 0.0024, 0.0032),
            (0.28, side * 0.025, 1.6718, -0.1128, 0.0038, 0.0040),
            (0.66, side * 0.041, 1.6722, -0.1066, 0.0034, 0.0036),
            (1.00, side * 0.054, 1.6682, -0.0978, 0.0018, 0.0026),
        ]
        for (tb, bx, by, bz, bry, brz) in brow_pts:
            ring_b = []
            for s in range(9):
                ang = (s / 8.0) * 2.0 * math.pi
                py = by + math.sin(ang) * bry
                pz = bz + math.cos(ang) * brz
                ring_b.append(((bx * scale, py * scale, pz * scale), (tb, 1.25 + (s / 8.0) * 0.50), [(4, 1.0)]))
            brow_rings.append(ring_b)
        hair_surf.add_loft(brow_rings, closed_ring=False, cap_bottom=False, cap_top=False)

    # 5. Snug Rounded Athletic Footballer Haircut (ZERO cone / ZERO beanie ridges!)
    # Conforms directly to the skull cranium with a smooth constant-offset spherical dome + tapered fade.
    u_segs_hr = 32
    v_segs_hr = 16
    hair_rings: List[List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]]] = []
    for iv in range(v_segs_hr + 1):
        vf = iv / v_segs_hr  # 0 = lower hairline border, 1 = rounded crown ring before flat dome cap
        ring_hr: List[Tuple[Vec3, Vec2, List[Tuple[int, float]]]] = []
        for iu in range(u_segs_hr):
            uf = iu / u_segs_hr
            theta = -math.pi + uf * 2.0 * math.pi  # 0 = front (-Z), +-pi = back (+Z)
            sin_t = math.sin(theta)
            cos_t = math.cos(theta)  # +1 front, -1 back

            # Natural athletic hairline: crisp forehead line, subtle temple corners, sideburns, ear arch & tapered nape
            if cos_t >= 0.0:
                temple_corner = 0.055 * math.exp(-((abs(sin_t) - 0.52) / 0.18) ** 2)
                sideburn_drop = 0.42 * (abs(sin_t) ** 2.2)
                phi_min = 0.40 + temple_corner - sideburn_drop
            else:
                # Sweep cleanly around top of ear (|sin_t|~1) and taper smoothly down nape (cos_t=-1)
                ear_arch = 0.12 * math.exp(-((abs(sin_t) - 0.94) / 0.14) ** 2)
                nape_t = smoothstep(0.0, -0.85, cos_t)
                phi_min = lerp(-0.02, -0.34, nape_t) + ear_arch

            phi_max = math.pi * 0.468
            phi_h = lerp(phi_min, phi_max, vf)
            cp_h = math.cos(phi_h)
            sp_h = math.sin(phi_h)

            # Exact underlying skull position (including occiput fullness)
            lx_s = cp_h * sin_t * head_radii[0]
            ly_s = sp_h * head_radii[1]
            lz_s = -cp_h * cos_t * head_radii[2]
            ny_s = sp_h
            nz_s = -cp_h * cos_t
            if ny_s > 0.08 and nz_s > 0.0:
                occ = smoothstep(0.08, 0.62, ny_s) * smoothstep(0.0, 0.85, nz_s)
                lz_s += occ * 0.013 * scale
                lx_s *= 1.0 + occ * 0.035

            # Outward skull normal
            n_dir = v_norm((
                lx_s / (head_radii[0] * head_radii[0]),
                ly_s / (head_radii[1] * head_radii[1]),
                lz_s / (head_radii[2] * head_radii[2]),
            ))

            # Rounded snug hair thickness: tucks flush into scalp at hairline, tight fade on sides,
            # smooth uniform rounded crop (~11mm) across entire top dome (flat derivative at crown -> ZERO cone!)
            edge_blend = smoothstep(0.0, 0.16, vf)
            top_plateau = smoothstep(0.18, 0.64, sp_h)
            side_fade_thick = lerp(0.0032, 0.0052, smoothstep(-0.25, 0.35, sp_h))
            crop_thick = lerp(side_fade_thick, 0.0112, top_plateau)
            # Gentle rounded front texture (broad, never peaked)
            front_full = smoothstep(0.25, 0.92, cos_t) * smoothstep(0.20, 0.55, vf) * (1.0 - smoothstep(0.62, 0.92, vf)) * (1.0 - smoothstep(0.35, 0.78, abs(sin_t)))
            organic_wave = math.sin(theta * 6.0 + vf * 4.0) * 0.0009 * top_plateau * cp_h
            radial_off = lerp(-0.0024, crop_thick + front_full * 0.0038 + organic_wave, edge_blend) * scale

            pos = (
                head_center[0] + lx_s + n_dir[0] * radial_off,
                head_center[1] + ly_s + n_dir[1] * radial_off,
                head_center[2] + lz_s + n_dir[2] * radial_off,
            )
            ring_hr.append((pos, (uf, vf), [(4, 1.0)]))
        hair_rings.append(ring_hr)
    # Closed ring + flat rounded crown cap guarantees 100% spherical dome silhouette with zero cone & zero pole hole!
    hair_surf.add_loft(hair_rings, closed_ring=True, cap_bottom=False, cap_top=True)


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

    # 2. Build mesh primitives (one per material surface) with smooth NORMAL + explicit TANGENT
    primitives: List[Dict] = []
    total_verts = 0
    total_tris = 0

    for surf in surfaces:
        if not surf.positions or not surf.indices:
            continue
        normals = surf.compute_smooth_normals()
        tangents = surf.compute_tangents(normals)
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

        # Tangents (VEC4 float32)
        tan_bytes = bytearray()
        for tn in tangents:
            tan_bytes.extend(struct.pack("<4f", tn[0], tn[1], tn[2], tn[3]))
        tan_bv = append_buffer_view(bytes(tan_bytes), 34962)
        tan_acc = append_accessor(tan_bv, 5126, nv, "VEC4")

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
                "TANGENT": tan_acc,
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

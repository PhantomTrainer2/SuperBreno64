"""Leitura de BFRES para o conversor, sobre o parser do addon io_scene_bfres.

O addon importa so o primeiro quadro das animacoes; aqui as curvas sao avaliadas
por inteiro. Tudo em numpy, no espaco do jogo (Y para cima, centimetros).
"""

import importlib
import io
from pathlib import Path

import addon_utils
import numpy as np

ADDON = "bl_ext.user_default.io_scene_bfres"
SEGMENT_SCALE_COMPENSATE = 1 << 23
CURVE_CUBIC, CURVE_LINEAR = 0, 1 << 4
# Deslocamento do canal dentro da estrutura do osso, em bytes: indice em
# [escala xyz, translacao xyz, rotacao xyzw]
CHANNEL_BY_OFFSET = {
    0x04: 0, 0x08: 1, 0x0C: 2,
    0x10: 3, 0x14: 4, 0x18: 5,
    0x20: 6, 0x24: 7, 0x28: 8, 0x2C: 9,
}


def addon_module(name: str):
    return importlib.import_module(f"{ADDON}.{name}")


def enable_addon():
    if addon_utils.enable(ADDON) is None:
        raise SystemExit(f"Addon '{ADDON}' nao encontrado neste Blender.")


class Archive:
    """Um .bfres: modelo (se houver), animacoes e texturas embutidas."""

    def __init__(self, extracted: Path, name: str):
        self.name = name
        data = (extracted / name / f"{name}.bfres").read_bytes()
        self.res = addon_module("bfrespy.res_file").ResFile(io.BytesIO(data))
        self.model = next(iter(self.res.models.values()), None)
        self.anims = {anim.name: anim for anim in self.res.skeletal_anims.values()}

    def textures(self, wanted=None, as_stored=False) -> dict:
        """nome -> pixels float32 [altura, largura, 4], de cima para baixo, como gravados
        (sRGB nas cores). Normais BC5 ja vem com o Z reconstruido, em 0..1.
        wanted: so estes nomes; None = todos. as_stored: nao mexe nas cores gravadas lineares."""
        result = {}
        bntx = addon_module("bntx")
        for entry in self.res.external_files:
            data = entry.value.data
            if not data or bytes(data[:4]) != b"BNTX":
                continue
            for tex in bntx.BNTX(io.BytesIO(data)).nx.textures:
                if wanted is not None and tex.name not in wanted:
                    continue
                raw = tex.pixels[: tex.width * tex.height * 4]
                pixels = np.array(tex.format_.decodepixels(raw), dtype=np.float32)
                pixels = pixels.reshape(tex.height, tex.width, 4)
                if tex.format_.__name__ == "BC5":
                    # O addon soma 0,5 sem dividir por 2: aqui X e Y voltam a -1..1
                    pixels = _encode_normal(pixels[..., :2] - 0.5)
                else:
                    pixels = _apply_channel_swizzle(pixels, tex.channel_types)
                    # As cores cinza, como o branco do olho, usam um formato sem versao sRGB
                    if not as_stored and "_alb" in tex.name and tex.fmt_dtype == tex.TextureDataType.UNORM:
                        pixels[..., :3] = linear_to_srgb(pixels[..., :3])
                result[tex.name] = pixels
        return result


def linear_to_srgb(c):
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-9) ** (1 / 2.4) - 0.055)


def _encode_normal(xy):
    z = np.sqrt(np.clip(1.0 - (xy**2).sum(-1), 0.0, 1.0))
    normal = np.dstack((xy, z))
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    return np.dstack((normal * 0.5 + 0.5, np.ones(z.shape))).astype(np.float32)


def _apply_channel_swizzle(pixels, channel_types):
    out = np.empty_like(pixels)
    for channel in range(4):
        source = channel_types[channel]
        out[..., channel] = source if source < 2 else pixels[..., source - 2]
    return out


# --- Matrizes ---------------------------------------------------------------


def euler_to_matrix(angles):
    """XYZ em radianos, [..., 3] -> [..., 3, 3] (Rz * Ry * Rx)."""
    (sx, sy, sz), (cx, cy, cz) = np.moveaxis(np.sin(angles), -1, 0), np.moveaxis(np.cos(angles), -1, 0)
    rows = [
        [cy * cz, sx * sy * cz - cx * sz, cx * sy * cz + sx * sz],
        [cy * sz, sx * sy * sz + cx * cz, cx * sy * sz - sx * cz],
        [-sy, sx * cy, cx * cy],
    ]
    return np.stack([np.stack(row, -1) for row in rows], -2)


def local_matrices(scale, translate, rotate, inverse_parent_scale):
    """T * S_pai^-1 * R * S: a compensacao de escala do Maya, que o glTF nao tem."""
    linear = euler_to_matrix(rotate) * scale[..., None, :]
    linear = linear * inverse_parent_scale[..., :, None]
    out = np.zeros(translate.shape[:-1] + (4, 4))
    out[..., :3, :3] = linear
    out[..., :3, 3] = translate
    out[..., 3, 3] = 1.0
    return out


class Skeleton:
    def __init__(self, fskl):
        bones = list(fskl.bones.values())
        self.names = [bone.name for bone in bones]
        self.parents = [bone.parent_idx for bone in bones]
        self.visible = [bool(bone.visible) for bone in bones]
        self.matrix_to_bone = list(fskl.mtx_to_bone_list)
        self.translate = np.array([bone.position[:3] for bone in bones], float)
        self.rotate = np.array([bone.rotation[:3] for bone in bones], float)
        self.scale = np.array([bone.scale[:3] for bone in bones], float)
        maya = fskl.flags_scaling.name == "MAYA"
        self.compensate = [maya and bool(bone._flags & SEGMENT_SCALE_COMPENSATE) for bone in bones]
        self.rest_local = self.locals(self.scale, self.translate, self.rotate)
        self.rest_world = self.worlds(self.rest_local)

    def locals(self, scale, translate, rotate):
        """Arrays [ossos, ..., 3] -> matrizes locais [ossos, ..., 4, 4]."""
        inverse = np.ones_like(scale)
        for i, parent in enumerate(self.parents):
            if parent >= 0 and self.compensate[i]:
                inverse[i] = 1.0 / np.where(np.abs(scale[parent]) < 1e-6, 1.0, scale[parent])
        return local_matrices(scale, translate, rotate, inverse)

    def worlds(self, local):
        world = np.empty_like(local)
        for i, parent in enumerate(self.parents):
            world[i] = local[i] if parent < 0 else world[parent] @ local[i]
        return world

    def sample(self, anim, frames, rigid=()):
        """Matrizes locais [ossos, quadros, 4, 4] de uma .fska nos quadros pedidos; rigid: ossos que nao esticam."""
        frames = np.asarray(frames, float)
        if anim.loop and anim.frame_cnt > 0:
            frames = np.where(frames > anim.frame_cnt, frames % anim.frame_cnt, frames)
        frames = np.minimum(frames, anim.frame_cnt)
        count = len(frames)
        values = np.concatenate([self.scale, self.translate, self.rotate, np.ones((len(self.names), 1))], 1)
        values = np.repeat(values[:, None, :], count, 1)
        index = {name: i for i, name in enumerate(self.names)}
        for bone_anim in anim.bone_anims:
            bone = index.get(bone_anim.name)
            if bone is None:
                continue
            base, flags = bone_anim.base_data, int(bone_anim.flags_base)
            if flags & (1 << 3):
                values[bone, :, 0:3] = base.scale
            if flags & (1 << 5):
                values[bone, :, 3:6] = base.translate
            if flags & (1 << 4):
                values[bone, :, 6:10] = base.rotate
            for curve in bone_anim.curves:
                values[bone, :, CHANNEL_BY_OFFSET[curve.anim_data_offset]] = evaluate_curve(curve, frames)
        for name in rigid:
            values[index[name], :, 0:3] = 1.0
        return self.locals(values[..., 0:3], values[..., 3:6], values[..., 6:9])


def evaluate_curve(curve, frames):
    times = np.array(list(curve.frames), float)  # os quadros de 8 bits vem como bytes
    keys = np.asarray(curve.keys, float) * curve.scale
    keys[:, 0] += curve.offs
    frames = np.clip(frames, times[0], times[-1])
    index = np.clip(np.searchsorted(times, frames, side="right") - 1, 0, len(times) - 1)
    following = np.minimum(index + 1, len(times) - 1)
    span = times[following] - times[index]
    t = np.where(span > 0, (frames - times[index]) / np.where(span > 0, span, 1), 0)
    curve_type = int(curve.curve_type)
    if curve_type == CURVE_CUBIC:
        c0, c1, c2, c3 = keys[index].T
        return c0 + t * (c1 + t * (c2 + t * c3))
    if curve_type == CURVE_LINEAR:
        c0, c1 = keys[index].T
        return c0 + t * c1
    return keys[index, 0]


# --- Malhas -----------------------------------------------------------------


class Shape:
    """Vertices no espaco do modelo, na pose de descanso."""

    def __init__(self, model, skeleton: Skeleton, fshp):
        importer = addon_module("mesh_importer")
        read_attributes = vars(importer)["__get_vtx_attributes"]
        mesh = fshp.meshes[0]
        attributes = read_attributes(fshp.vtx_buffer, mesh.first_vtx)

        self.name = fshp.name
        self.material = list(model.materials.values())[fshp.material_idx]
        self.owner_bone = fshp.bone_idx
        position = attributes["_p0"][:, :3].astype(float)
        normal = attributes["_n0"][:, :3].astype(float)
        count, influences = len(position), fshp.vtx_skin_count

        if influences == 0:
            self.bones = np.full((count, 1), fshp.bone_idx)
            self.weights = np.ones((count, 1))
        else:
            table = np.array(skeleton.matrix_to_bone)
            self.bones = table[attributes["_i0"][:, :influences].astype(int)]
            if influences == 1:
                self.weights = np.ones((count, 1))
            else:
                self.weights = attributes["_w0"][:, :influences].astype(float)
                self.weights /= self.weights.sum(1, keepdims=True)
        if influences <= 1:
            # Rigido: os vertices estao no espaco do osso
            world = skeleton.rest_world[self.bones[:, 0]]
            position = np.einsum("nij,nj->ni", world[:, :3, :3], position) + world[:, :3, 3]
            normal = np.einsum("nij,nj->ni", world[:, :3, :3], normal)
        self.position = position
        self.normal = normal / np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
        self.tangent = attributes.get("_t0")
        self.uv = (attributes["_u0"][:, :2] if "_u0" in attributes else np.zeros((len(position), 2))).astype(float)
        self.uv1 = attributes["_u1"][:, :2].astype(float) if "_u1" in attributes else None
        self.triangles = vars(importer)["_get_face_indices"](mesh).reshape(-1, 3).astype(int)

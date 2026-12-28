"""Converte personagens do Odyssey para .glb. Roda dentro do Blender:

    blender -b --python tools/smo/convert.py -- mario goomba coin ...

Junta as partes (corpo, cabeca, rosto, olhos, maos) num esqueleto so, encaixadas
como nos InitPartsFixInfo*.byml do jogo, e funde as animacoes de mesmo nome.
mario e goomba vem de characters.py, montados a mao; os demais, de models.py.
"""

import os
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

import bpy
import mathutils
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from bfres_data import Archive, Shape, Skeleton, enable_addon, euler_to_matrix, linear_to_srgb  # noqa: E402
from players import CHARACTERS
from classics import build as build_classic  # noqa: E402
from glb import Glb  # noqa: E402
from models import MODELS  # noqa: E402
from retarget import dress, retarget, spread_skirt  # noqa: E402
from sm64_anims import transfer  # noqa: E402

sys.stdout.reconfigure(line_buffering=True)  # O assistente acompanha por aqui

ROOT = Path(__file__).resolve().parents[2]
EXTRACTED = Path(os.environ.get("SMO_EXTRACTED") or ROOT / "build" / "smo_extracted")
OUTPUT = Path(os.environ.get("SMO_OUTPUT") or ROOT / "godot_project" / "assets" / "smo")
SCALE = 0.01  # centimetros -> metros
FPS = 60.0
FRAME_STEP = 2
Y_UP_TO_Z_UP = np.array([[1, 0, 0, 0], [0, 0, -1, 0], [0, 1, 0, 0], [0, 0, 0, 1]], float)


@dataclass
class Bone:
    name: str
    parent: int
    rest_local: np.ndarray
    rest_world: np.ndarray
    used: bool = False


@dataclass
class Part:
    config: dict
    archive: Archive
    skeleton: Skeleton
    anims: dict
    placement: np.ndarray  # raiz da parte em relacao ao osso onde encaixa
    bones: list = field(default_factory=list)  # indice na parte -> indice no esqueleto unido


def load_parts(character):
    parts, bones, textures = [], [], {}
    for config in character["parts"]:
        archive = Archive(EXTRACTED, config["archive"])
        textures.update(archive.textures())
        for name in config.get("textures", []):
            textures.update(Archive(EXTRACTED, name).textures())
        anims = Archive(EXTRACTED, config["anims"]).anims if "anims" in config else archive.anims
        placement = np.eye(4)
        placement[:3, :3] = euler_to_matrix(np.radians(config.get("rotate", (0, 0, 0))))
        part = Part(config, archive, Skeleton(archive.model.skeleton), anims, placement)

        attach = next((i for i, b in enumerate(bones) if b.name == config.get("bone")), -1)
        if "bone" in config and attach < 0:
            raise SystemExit(f"osso {config['bone']} nao encontrado para {config['archive']}")
        for i, name in enumerate(part.skeleton.names):
            parent, local = part.skeleton.parents[i], part.skeleton.rest_local[i]
            if parent < 0:
                parent, local = attach, placement @ local
            else:
                parent = part.bones[parent]
            world = local if parent < 0 else bones[parent].rest_world @ local
            part.bones.append(len(bones))
            bones.append(Bone(config.get("prefix", "") + name, parent, local, world))
        parts.append(part)
    return parts, bones, textures


def to_blender(world):
    world = Y_UP_TO_Z_UP @ world
    world[:3, 3] *= SCALE
    return mathutils.Matrix(world)


# --- Malhas -----------------------------------------------------------------


def crop(shape, low, high, origin):
    """Fica so com os triangulos dentro da caixa, em volta da nova origem (em metros)."""
    position = shape.position * SCALE
    inside = ((position > low) & (position < high)).all(1)
    shape.triangles = shape.triangles[inside[shape.triangles].all(1)]
    kept = np.unique(shape.triangles)
    shape.triangles = np.searchsorted(kept, shape.triangles)
    for attribute in ("position", "normal", "uv", "bones", "weights"):
        setattr(shape, attribute, getattr(shape, attribute)[kept])
    shape.position = shape.position - np.array(origin) / SCALE
    return len(kept) > 0


def crease(shape, degrees):
    """Refaz as normais pela geometria, com quina onde as faces dobram mais que isto. As
    dos cenarios do Odyssey contam com o relevo do jogo, e sem ele mancham as faces."""
    corners = shape.triangles.ravel()
    points = shape.position[corners].reshape(-1, 3, 3)
    faces = np.cross(points[:, 1] - points[:, 0], points[:, 2] - points[:, 0])
    size = np.linalg.norm(faces, axis=1, keepdims=True)
    unit = faces / np.maximum(size, 1e-9)
    around = {}
    for corner, point in enumerate(points.reshape(-1, 3).round(2)):
        around.setdefault(tuple(point), []).append(corner // 3)
    normal = np.empty((len(corners), 3))
    for corner, point in enumerate(points.reshape(-1, 3).round(2)):
        near = np.array(around[tuple(point)])
        near = near[unit[near] @ unit[corner // 3] > np.cos(np.radians(degrees))]
        normal[corner] = faces[near].sum(0) if len(near) else faces[corner // 3]
    for attribute in ("position", "uv", "bones", "weights"):
        setattr(shape, attribute, getattr(shape, attribute)[corners])
    shape.normal = normal / np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    shape.triangles = np.arange(len(corners)).reshape(-1, 3)


def collect_meshes(parts, bones):
    """Uma malha por (grupo, material), com os vertices na pose de descanso unida."""
    groups = {}
    for part in parts:
        shapes = part.config["shapes"]
        attach_world = bones[part.bones[0]].rest_world @ np.linalg.inv(part.skeleton.rest_local[0])
        for fshp in part.archive.model.shapes.values():
            if fshp.name not in shapes:
                continue
            shape = Shape(part.archive.model, part.skeleton, fshp)
            shape.position = shape.position @ attach_world[:3, :3].T + attach_world[:3, 3]
            shape.normal = shape.normal @ attach_world[:3, :3].T
            if "crop" in part.config and not crop(shape, *part.config["crop"]):
                continue
            if "crease" in part.config:
                crease(shape, part.config["crease"])
            shape.bones = np.array(part.bones)[shape.bones]
            if part.config.get("weld"):
                # Presa ao osso onde encaixa, porque os da propria parte so existem neste traje
                shape.bones[:] = bones[part.bones[0]].parent
            for index in np.unique(shape.bones[shape.weights > 0]):
                while index >= 0 and not bones[index].used:
                    bones[index].used = True
                    index = bones[index].parent
            groups.setdefault(shapes[fshp.name], []).append(shape)
        missing = set(shapes) - {s.name for s in part.archive.model.shapes.values()}
        if missing:
            raise SystemExit(f"{part.config['archive']}: malhas ausentes: {missing}")
    return groups


def build_armature(name, bones):
    data = bpy.data.armatures.new(name)
    armature = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(armature)
    bpy.context.view_layer.objects.active = armature
    bpy.ops.object.mode_set(mode="EDIT")
    for bone in bones:
        if bone.used:
            edit_bone = data.edit_bones.new(bone.name)
            edit_bone.length = 0.05
            edit_bone.matrix = to_blender(bone.rest_world)
            if bone.parent >= 0:
                edit_bone.parent = data.edit_bones[bones[bone.parent].name]
    bpy.ops.object.mode_set(mode="OBJECT")
    return armature


def build_mesh(name, shapes, bones, material, armature, uv_scale):
    offsets = np.cumsum([0] + [len(s.position) for s in shapes[:-1]])
    position = np.concatenate([s.position for s in shapes]) @ Y_UP_TO_Z_UP[:3, :3].T * SCALE
    normal = np.concatenate([s.normal for s in shapes]) @ Y_UP_TO_Z_UP[:3, :3].T
    triangles = np.concatenate([s.triangles + o for s, o in zip(shapes, offsets)])
    uv = np.concatenate([s.uv for s in shapes]) * uv_scale

    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(position.tolist(), [], triangles.tolist())
    mesh.polygons.foreach_set("use_smooth", np.ones(len(triangles), bool))
    layer = mesh.uv_layers.new(name="UVMap")
    flipped = np.stack((uv[:, 0], 1.0 - uv[:, 1]), 1)
    layer.data.foreach_set("uv", flipped[triangles.ravel()].astype(np.float32).ravel())
    mesh.materials.append(material)
    mesh.normals_split_custom_set_from_vertices(normal.tolist())
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    if armature is None:
        return obj
    obj.parent = armature
    obj.modifiers.new("Armature", "ARMATURE").object = armature
    groups = {}
    for shape, offset in zip(shapes, offsets):
        for vertex in range(len(shape.position)):
            for bone, weight in zip(shape.bones[vertex], shape.weights[vertex]):
                if weight > 0:
                    if bone not in groups:
                        groups[bone] = obj.vertex_groups.new(name=bones[bone].name)
                    groups[bone].add([int(vertex + offset)], float(weight), "ADD")
    return obj


# --- Materiais --------------------------------------------------------------


def srgb_to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((np.maximum(c, 0) + 0.055) / 1.055) ** 2.4)


def tint(pixels, color):
    """Multiplica em espaco linear, como o shader do jogo."""
    out = pixels.copy()
    out[..., :3] = np.clip(linear_to_srgb(srgb_to_linear(pixels[..., :3]) * np.array(color)), 0, 1)
    return out


def dye(pixels, rules):
    """Troca de cor o que for de um matiz, sem mexer no resto; ver dyed() em players.py."""
    rgb = pixels[..., :3].astype(np.float64)
    value, low = rgb.max(2), rgb.min(2)
    chroma = value - low
    span = np.maximum(chroma, 1e-6)
    r, g, b = np.moveaxis(rgb, 2, 0)
    hue = np.where(value == r, (g - b) / span % 6, np.where(value == g, (b - r) / span + 2, (r - g) / span + 4)) * 60
    saturation = chroma / np.maximum(value, 1e-6)
    out = rgb.copy()
    for source, width, target, more_color, brighter in rules:
        away = np.abs((hue - source + 180) % 360 - 180)
        amount = np.clip((width - away) / 8, 0, 1) * np.clip((saturation - 0.12) / 0.15, 0, 1)
        s, v = np.clip(saturation * more_color, 0, 1), np.clip(value * brighter, 0, 1)
        k = (np.array([5, 3, 1]) + target / 60) % 6
        color = v[..., None] * (1 - s[..., None] * np.clip(np.minimum(k, 4 - k), 0, 1))
        out += (color - rgb) * amount[..., None]
    return np.dstack((out, pixels[..., 3])).astype(np.float32)


def resize(pixels, height, width):
    ys = (np.arange(height) * pixels.shape[0] // height)[:, None]
    xs = (np.arange(width) * pixels.shape[1] // width)[None, :]
    return pixels[ys, xs]


def fold(shapes, axes):
    """A mesma repeticao, sem dobrar a textura: traz a malha para dentro do quadrado. So serve
    quando nenhum triangulo atravessa a borda dele."""
    for shape in shapes:
        for axis in axes:
            values = shape.uv[:, "xy".index(axis)]
            corners = values[shape.triangles]
            if (np.floor(corners.min(1) + 0.01) < np.floor(corners.max(1) - 0.01)).any():
                raise SystemExit(f"a malha atravessa a borda da textura em {axis}")
            values[:] = 1.0 - np.abs(values % 2.0 - 1.0)


def mirror(pixels, axes):
    """Assa a repeticao espelhada, que o material padrao do Godot nao tem."""
    pixels = np.concatenate((pixels, pixels[:, ::-1] if "x" in axes else pixels), 1)
    return np.concatenate((pixels, pixels[::-1] if "y" in axes else pixels), 0)


def blur(pixels, sigma):
    """Gaussiana, com a borda refletida."""
    radius = max(int(np.ceil(sigma * 3)), 1)
    kernel = np.exp(-0.5 * (np.arange(-radius, radius + 1) / sigma) ** 2)
    kernel /= kernel.sum()
    for axis in (0, 1):
        padding = [(radius, radius) if a == axis else (0, 0) for a in range(3)]
        padded = np.pad(pixels, padding, mode="symmetric")
        length = pixels.shape[axis]
        pixels = sum(weight * np.take(padded, np.arange(length) + i, axis) for i, weight in enumerate(kernel))
    return pixels


def enlarge(pixels, factor):
    """Interpolacao cubica (Catmull-Rom), com a borda repetida."""
    for axis in (0, 1):
        length = pixels.shape[axis]
        at = (np.arange(length * factor) + 0.5) / factor - 0.5
        base = np.floor(at).astype(int)
        t = (at - base).reshape([-1 if a == axis else 1 for a in range(3)])
        weights = (((-0.5 * t + 1) * t - 0.5) * t, (1.5 * t - 2.5) * t * t + 1,
                   ((-1.5 * t + 2) * t + 0.5) * t, (0.5 * t - 0.5) * t * t)
        pixels = sum(w * np.take(pixels, np.clip(base + i - 1, 0, length - 1), axis) for i, w in enumerate(weights))
    return pixels


def extreme(pixels, radius, function):
    """Minimo ou maximo da vizinhanca quadrada."""
    for axis in (0, 1):
        length = pixels.shape[axis]
        pixels = function.reduce([np.take(pixels, np.clip(np.arange(length) + i, 0, length - 1), axis)
                                  for i in range(-radius, radius + 1)])
    return pixels


def refine(pixels, factor):
    """Amplia uma textura pequena: apaga os degraus dos contornos fortes, como o das
    letras do bone, e os refaz nitidos; o resto so fica mais suave."""
    pixels = pixels.astype(np.float64)
    plain = enlarge(pixels, factor)
    smooth = enlarge(blur(pixels, 0.9), factor)
    low, high = extreme(smooth, factor * 2, np.minimum), extreme(smooth, factor * 2, np.maximum)
    t = np.clip(((smooth - low) / np.maximum(high - low, 1e-4) - 0.5) * 2.2 + 0.5, 0, 1)
    sharp = low + (high - low) * t * t * (3 - 2 * t)
    contrast = blur((high - low)[..., :3].max(2, keepdims=True), factor)
    amount = np.clip((contrast - 0.2) / 0.15, 0, 1)
    return np.clip(plain + (sharp - plain) * amount, 0, 1).astype(np.float32)


def make_image(name, pixels, is_data, cache):
    """Texturas iguais em materiais diferentes viram uma imagem so."""
    key = (pixels.shape, is_data, pixels.tobytes())
    if key in cache:
        return cache[key]
    height, width = pixels.shape[:2]
    image = bpy.data.images.new(name, width, height, alpha=True, is_data=is_data)
    image.pixels.foreach_set(np.flipud(pixels).astype(np.float32).ravel())
    image.pack()
    image.file_format = "PNG"
    cache[key] = image
    return image


def limit_size(pixels, size):
    while max(pixels.shape[:2]) > size and min(pixels.shape[:2]) > 1:
        height, width = pixels.shape[0] // 2 * 2, pixels.shape[1] // 2 * 2
        pixels = pixels[:height, :width].reshape(height // 2, 2, width // 2, 2, -1).mean((1, 3))
    return pixels.astype(np.float32)


def build_material(name, config, textures, images):
    if "refine" in config:
        used = {config.get(key) for key in ("albedo", "roughness", "metal")} & set(textures)
        refined = {key: refine(textures[key], config["refine"]) for key in used}
        if "normal" in config:
            # Ampliado, o relevo de poucos pixels vira serra: suaviza e abranda
            bump = enlarge(blur(textures[config["normal"]].astype(np.float64), 1.0), config["refine"])
            bump[..., :2] = 0.5 + (bump[..., :2] - 0.5) * config.get("normal_strength", 1.0)
            refined[config["normal"]] = np.clip(bump, 0, 1).astype(np.float32)
        textures = {**textures, **refined}
    if "mirror" in config:
        textures = {**textures, **{key: mirror(textures[key], axes) for key, axes in config["mirror"].items()}}
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    material.use_backface_culling = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = nodes["Principled BSDF"]

    def texture_node(suffix, pixels, is_data):
        node = nodes.new("ShaderNodeTexImage")
        node.image = make_image(f"{name}_{suffix}", pixels, is_data, images)
        if config.get("clamp"):
            node.extension = "EXTEND"  # A textura nao se repete fora do quadrado
        return node

    albedo = textures.get(config["albedo"], np.ones((4, 4, 4), np.float32))
    if "alpha_from" in config:
        mask = textures[config["alpha_from"]]
        height, width = np.maximum(albedo.shape[:2], mask.shape[:2])
        albedo = resize(albedo, height, width).copy()
        albedo[..., 3] = resize(mask, height, width)[..., 0]
    if "multiply" in config:
        other = textures[config["multiply"]]
        height, width = np.maximum(albedo.shape[:2], other.shape[:2])
        a, b = resize(albedo, height, width), resize(other, height, width)
        rgb = linear_to_srgb(srgb_to_linear(a[..., :3]) * srgb_to_linear(b[..., :3]))
        albedo = np.dstack((np.clip(rgb, 0, 1), a[..., 3])).astype(np.float32)
    if "tint" in config:
        albedo = tint(albedo, config["tint"])
    node = texture_node("albedo", albedo, False)
    links.new(node.outputs["Color"], shader.inputs["Base Color"])
    if config.get("alpha_mask"):
        links.new(node.outputs["Alpha"], shader.inputs["Alpha"])

    # R livre (1 = sem oclusao), G rugosidade, B metal: o arranjo do glTF
    roughness = config["roughness"]
    roughness = textures[roughness][..., 0] if isinstance(roughness, str) else np.full((4, 4), roughness)
    metal = config.get("metal", 0.0)
    if isinstance(metal, str):
        metal = textures[metal][..., 0] * config.get("metal_scale", 1.0)
        height, width = np.maximum(roughness.shape, metal.shape)
        roughness, metal = resize(roughness, height, width), resize(metal, height, width)
    low, high = config.get("roughness_range", (0.0, 1.0))
    roughness = np.clip(roughness, low, high)
    orm = np.dstack((np.ones_like(roughness), roughness, np.broadcast_to(metal, roughness.shape), np.ones_like(roughness)))
    separate = nodes.new("ShaderNodeSeparateColor")
    links.new(texture_node("orm", orm.astype(np.float32), True).outputs["Color"], separate.inputs["Color"])
    links.new(separate.outputs["Green"], shader.inputs["Roughness"])
    links.new(separate.outputs["Blue"], shader.inputs["Metallic"])

    if "normal" in config:
        normal_map = nodes.new("ShaderNodeNormalMap")
        links.new(texture_node("normal", textures[config["normal"]], True).outputs["Color"], normal_map.inputs["Color"])
        links.new(normal_map.outputs["Normal"], shader.inputs["Normal"])
    if "emission" in config:
        pixels, color = textures[config["emission"]], config.get("emission_tint", (1, 1, 1))
        links.new(texture_node("emission", tint(pixels, color), False).outputs["Color"], shader.inputs["Emission Color"])
        shader.inputs["Emission Strength"].default_value = 1.0
    return material


# --- Animacoes --------------------------------------------------------------


def decompose(matrices):
    """[n,4,4] -> translacao, quaternio xyzw continuo, escala."""
    translate = matrices[:, :3, 3] * SCALE
    scale, rotate = np.empty((len(matrices), 3)), np.empty((len(matrices), 4))
    for i, matrix in enumerate(matrices):
        _, quaternion, scale[i] = mathutils.Matrix(matrix).decompose()
        rotate[i] = (*quaternion[1:], quaternion[0])
    for i in range(1, len(rotate)):
        if rotate[i] @ rotate[i - 1] < 0:
            rotate[i] *= -1
    return translate, rotate, scale


def find_anim(part, name):
    """As partes menores nem sempre tem par para a animacao do corpo."""
    for candidate in (part.config.get("replace_anims", {}).get(name, name), part.config.get("default_anim")):
        if candidate in part.anims:
            return part.anims[candidate]
    return None


def add_animations(glb, parts, bones, character):
    main = parts[0]
    for name in character["anims"]:
        if name not in main.anims:
            raise SystemExit(f"animacao {name} nao existe em {main.config.get('anims', main.archive.name)}")
        anim = main.anims[name]
        last = max(anim.frame_cnt, 1)
        frames = np.unique(np.append(np.arange(0, last, FRAME_STEP), last)).astype(float)
        tracks = {}
        for part in parts:
            part_anim = find_anim(part, name)
            if part_anim is None:
                continue
            locals_ = part.skeleton.sample(part_anim, frames, character.get("rigid", {}).get(name, ()))
            for i, index in enumerate(part.bones):
                if bones[index].used:
                    placed = part.placement @ locals_[i] if part.skeleton.parents[i] < 0 else locals_[i]
                    tracks[bones[index].name] = decompose(placed)
        if name in character.get("grounded", ()):
            height = tracks["JointRoot"][0][:, 1]
            np.minimum(height, height[0], out=height)
        glb.add_animation(name + ("-loop" if anim.loop else ""), frames / FPS, tracks)


def add_retargeted(glb, parts, bones, character, groups):
    """As animacoes de outro personagem, no esqueleto deste; config["own"] troca algumas pelas dele."""
    config = character.get("retarget")
    if not config:
        return
    part = parts[0]
    skeleton = part.skeleton
    source = Skeleton(Archive(EXTRACTED, config["skeleton"]).model.skeleton)
    anims = Archive(EXTRACTED, config["from"]).anims
    base = skeleton.sample(part.anims[config["base"]], np.zeros(1))[:, 0]
    for i, name in enumerate(skeleton.names):
        if name in source.names:
            base[i] = skeleton.rest_local[i]
    outline = get_outline(groups, bones) if "seated" in config else None
    skin = outline and {i: outline[index] for i, index in enumerate(part.bones) if index in outline}
    for name in config["anims"]:
        own = name in config["own"]
        anim = part.anims[config["own"][name]] if own else anims[name]
        last = max(anim.frame_cnt, 1)
        frames = np.unique(np.append(np.arange(0, last, FRAME_STEP), last)).astype(float)
        locals_ = skeleton.sample(anim, frames) if own else \
            retarget(source, anim, frames, skeleton, base, config, config["grip"].get(name))
        if name in config.get("seated", ()):
            spread_skirt(skeleton, locals_, skin)
        tracks = {bones[index].name: decompose(locals_[i]) for i, index in enumerate(part.bones) if bones[index].used}
        glb.add_animation(name + ("-loop" if anim.loop else ""), frames / FPS, tracks)


def _turn_toward(world, start, end):
    """Gira um osso, no espaco do modelo, da direcao start para a end."""
    turned = np.array(mathutils.Vector(start).rotation_difference(mathutils.Vector(end)).to_matrix())
    world[:3, :3] = turned @ world[:3, :3]


def add_reaches(glb, parts, bones, character):
    """Outra animacao, com uma das maos levada a alguns pontos: ver "reaches" em models.py."""
    part = parts[0]
    skeleton = part.skeleton
    for name, reach in character.get("reaches", {}).items():
        base, path = part.anims[reach["base"]], reach["path"]
        loops = len(path) == 1
        last = base.frame_cnt if loops else path[-1][0]
        frames = np.unique(np.append(np.arange(0, last, FRAME_STEP), last)).astype(float)
        locals_ = skeleton.sample(base, frames)
        arm = [skeleton.names.index(bone) for bone in reach["bones"]]
        for f, frame in enumerate(frames):
            world = skeleton.worlds(locals_[:, f])
            shoulder, elbow, wrist = (world[i][:3, 3].copy() for i in arm)
            goals = [np.array(goal, float) if goal else wrist for _, goal in path]
            goal = np.array([np.interp(frame, [time for time, _ in path], [point[axis] for point in goals]) for axis in range(3)])
            upper, lower = np.linalg.norm(elbow - shoulder), np.linalg.norm(wrist - elbow)
            away = goal - shoulder
            length = min(np.linalg.norm(away), (upper + lower) * 0.98)
            away /= np.linalg.norm(away)
            # O cotovelo dobra para baixo
            side = np.array([0.0, -1.0, 0.0]) - away * -away[1]
            along = (upper**2 - lower**2 + length**2) / (2 * length)
            bent = shoulder + away * along + side / np.linalg.norm(side) * np.sqrt(max(upper**2 - along**2, 0.0))
            _turn_toward(world[arm[0]], elbow - shoulder, bent - shoulder)
            world[arm[1]][:3, 3] = bent
            _turn_toward(world[arm[1]], wrist - elbow, shoulder + away * length - bent)
            world[arm[2]] = world[arm[1]] @ locals_[arm[2], f]
            for i in arm[:2]:
                locals_[i, f] = np.linalg.inv(world[skeleton.parents[i]]) @ world[i]
        tracks = {bones[index].name: decompose(locals_[i]) for i, index in enumerate(part.bones) if bones[index].used}
        glb.add_animation(name + ("-loop" if loops else ""), frames / FPS, tracks)


def get_outline(groups, bones):
    """osso -> os vertices mais afastados que ele leva, no espaco dele: bastam para saber o que toca o chao"""
    directions = np.array([(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)], float)
    directions /= np.linalg.norm(directions, axis=1, keepdims=True)
    result = {}
    shapes = [shape for group in groups.values() for shape in group]
    owner = np.concatenate([s.bones[np.arange(len(s.bones)), s.weights.argmax(1)] for s in shapes])
    position = np.concatenate([s.position for s in shapes])
    for bone in np.unique(owner):
        inverse = np.linalg.inv(bones[bone].rest_world)
        points = position[owner == bone] @ inverse[:3, :3].T + inverse[:3, 3]
        result[int(bone)] = points[np.unique((points @ directions.T).argmax(0))]
    return result


def add_sm64_clips(glb, parts, bones, character, groups):
    """Animacoes do proprio SM64, no esqueleto do Odyssey: Sm64_<numero>."""
    config = character.get("sm64")
    if not config:
        return
    base = np.empty((len(bones), 4, 4))
    for part in parts:
        anim = find_anim(part, config["base"])
        locals_ = part.skeleton.rest_local[:, None] if anim is None else part.skeleton.sample(anim, np.zeros(1))
        for i, index in enumerate(part.bones):
            base[index] = part.placement @ locals_[i, 0] if part.skeleton.parents[i] < 0 else locals_[i, 0]
    life = None
    if config.get("life"):
        # So para personagens de uma parte: o respiro da animacao de base e, se houver, os olhos fechados de outra
        part = parts[0]
        order = np.argsort(part.bones)
        anim = find_anim(part, config["base"])
        life = {"idle": part.skeleton.sample(anim, np.arange(anim.frame_cnt, dtype=float))[order],
                "closed": part.skeleton.sample(find_anim(part, config["eyes_closed"]), np.zeros(1))[order][:, 0] if "eyes_closed" in config else None,
                "skin": get_outline(groups, bones)}
    clips = transfer(config["rig"], config["clips"], [b.name for b in bones], [b.parent for b in bones],
                     np.array([b.rest_world for b in bones]), base, config["size"], life)
    for number, (times, locals_, loops) in clips.items():
        if "retarget" in character:
            dress(parts[0].skeleton, locals_, character["retarget"], loops)
            if number in character["retarget"].get("seated", ()):
                spread_skirt(parts[0].skeleton, locals_, get_outline(groups, bones))
        tracks = {bone.name: decompose(locals_[i]) for i, bone in enumerate(bones) if bone.used}
        glb.add_animation(f"Sm64_{number}" + ("-loop" if loops else ""), times, tracks)


def check_rest_pose(glb, bones):
    """O Blender nao pode ter alterado a pose de descanso."""
    for bone in bones:
        if bone.used:
            node = glb.json["nodes"][glb.nodes[bone.name]]
            translate, rotate, _ = decompose(bone.rest_local[None])
            difference = np.abs(np.array(node.get("translation", (0, 0, 0))) - translate[0]).max()
            alignment = abs(np.array(node.get("rotation", (0, 0, 0, 1))) @ rotate[0])
            if difference > 1e-3 or alignment < 0.9999:
                raise SystemExit(f"pose de descanso de {bone.name} mudou: {node}")


# --- Conversao automatica ---------------------------------------------------


def auto_material(archive, material, textures, override, shapes):
    refs = [ref if isinstance(ref, str) else ref.name for ref in material.texture_refs]
    refs = [ref for ref in refs if ref in textures]

    def find(*suffixes):
        return next((ref for suffix in suffixes for ref in refs if suffix in ref), None)

    config = {"albedo": find("_alb") or "", "roughness": find("_rgh") or 0.7, "metal": find("_mtl") or 0.0}
    if find("_nrm"):
        config["normal"] = find("_nrm")
    if override.get("emission") and find("_emm"):
        config["emission"] = find("_emm")
    if override.get("normal") is False:
        config.pop("normal", None)
    if "tint" in override:
        config["tint"] = override["tint"]
    for key in ("roughness", "metal"):
        config[key] = override.get(key, config[key])
    if override.get("alpha"):
        config["alpha_mask"] = True
        opaque = config["albedo"] and textures[config["albedo"]][..., 3].min() > 0.9
        mask = find("_alpha", "_mask", "_msk")
        if opaque and mask:
            config["alpha_from"] = mask

    # O que a textura faz quando a malha sai do quadrado dela: 0 repete, 1 espelha, 2 para na borda
    sampler = next(iter(material.samplers.values()), None)
    sampler = getattr(sampler, "tex_sampler", sampler)
    uv = np.concatenate([s.uv for s in shapes])
    axes = ""
    for axis, attribute, column in (("x", "clamp_x", 0), ("y", "clamp_y", 1)):
        if uv[:, column].min() < -0.01 or uv[:, column].max() > 1.01:
            mode = int(getattr(sampler, attribute, 0))
            if mode == 1:
                axes += axis
            elif mode == 2:
                config["clamp"] = True
    if axes:
        used = {v for k, v in config.items() if k in ("albedo", "roughness", "metal", "normal", "emission", "alpha_from") and v in textures}
        config["mirror"] = {texture: axes for texture in used}
    return config


def auto_character(name):
    """Descreve um item de models.py no formato de characters.py."""
    config = MODELS[name]
    archive = Archive(EXTRACTED, config["archive"])
    textures = archive.textures()
    for extra in config.get("textures", []):
        textures.update(Archive(EXTRACTED, extra).textures())
    hide = re.compile(config.get("hide", "$^"))
    skeleton = Skeleton(archive.model.skeleton)
    shapes, by_material = {}, {}
    for fshp in archive.model.shapes.values():
        if not hide.search(fshp.name):
            shape = Shape(archive.model, skeleton, fshp)
            shapes[fshp.name] = shape.material.name
            by_material.setdefault(shape.material.name, (shape.material, []))[1].append(shape)
    materials = {
        key: auto_material(archive, material, textures, config.get("materials", {}).get(key, {}), used)
        for key, (material, used) in by_material.items()
    }
    part = {"archive": config["archive"], "textures": config.get("textures", []), "shapes": shapes}
    part.update({key: config[key] for key in ("crop", "crease") if key in config})
    available = archive.anims
    if "anims_from" in config:
        part["anims"] = config["anims_from"]
        available = Archive(EXTRACTED, config["anims_from"]).anims
    missing = [a for a in config.get("anims", []) if a not in available]
    if missing:
        print(f"{name}.glb: animacoes ausentes: {missing}")
    return {"parts": [part], "materials": materials, "size": config.get("size", 512), "reaches": config.get("reaches", {}), "rigid": config.get("rigid", {}), "sm64": config.get("sm64"),
            "skinned": config.get("skinned", False),
            "anims": [a for a in config.get("anims", []) if a in available]}


def load_costume(name):
    """(malhas, ossos, texturas) de outro personagem, sem converte-lo."""
    parts, bones, textures = load_parts(CHARACTERS[name])
    return collect_meshes(parts, bones), bones, textures


def convert(name):
    character = CHARACTERS[name] if name in CHARACTERS else auto_character(name)
    for collection in (bpy.data.objects, bpy.data.meshes, bpy.data.armatures, bpy.data.materials, bpy.data.images):
        bpy.data.batch_remove(list(collection))
    parts, bones, textures = load_parts(character)
    if "size" in character:
        textures = {key: limit_size(pixels, character["size"]) for key, pixels in textures.items()}
    for texture, rules in character.get("dye", {}).items():
        textures[texture] = dye(textures[texture], rules)
    groups = collect_meshes(parts, bones)
    if "classic" in character:
        groups = build_classic(character["classic"], bones, textures, load_costume, groups)
    armature = build_armature(name.capitalize(), bones) if character["anims"] or character.get("skinned") else None
    images = {}
    for group, shapes in groups.items():
        config = character["materials"][group]
        material = build_material(group, config, textures, images)
        fold(shapes, config.get("fold", ""))
        # As texturas espelhadas tem o dobro do tamanho em cada eixo
        build_mesh(group, shapes, bones, material, armature, 0.5 if "mirror" in config else 1.0)

    OUTPUT.mkdir(parents=True, exist_ok=True)
    path = OUTPUT / f"{name}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", export_animations=False, export_yup=True,
        export_skins=True, export_def_bones=False, export_tangents=False, export_image_format="AUTO")

    glb = Glb(path)
    if armature is not None:
        check_rest_pose(glb, bones)
    for material in glb.json["materials"]:
        config = character["materials"][material["name"]]
        if config.get("alpha_mask"):
            material["alphaMode"], material["alphaCutoff"] = "MASK", 0.5
    if armature is not None:
        add_animations(glb, parts, bones, character)
        add_retargeted(glb, parts, bones, character, groups)
        add_reaches(glb, parts, bones, character)
        add_sm64_clips(glb, parts, bones, character, groups)
    glb.save(path)
    vertices = sum(len(s.position) for shapes in groups.values() for s in shapes)
    triangles = sum(len(s.triangles) for shapes in groups.values() for s in shapes)
    print(f"{path.name}: {path.stat().st_size / 1e6:.1f} MB, {len(groups)} malhas, {vertices} vertices, "
          f"{triangles} triangulos, {sum(b.used for b in bones)} ossos, {len(character['anims'])} animacoes")


if __name__ == "__main__":
    enable_addon()
    for character_name in sys.argv[sys.argv.index("--") + 1 :]:
        convert(character_name)

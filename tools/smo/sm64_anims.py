"""Transfere animacoes do SM64 para os esqueletos do Odyssey.

O Odyssey nao tem par para tudo que o Mario e o Bowser do SM64 fazem. Aqui as animacoes
locais de vendor/sm64ex viram clipes do modelo novo: cada osso copia o quanto o osso
correspondente girou desde uma pose de referencia, e o quadril copia o percurso.
"""

import os
import re
from dataclasses import dataclass
from functools import partial
from pathlib import Path

import numpy as np

from bfres_data import euler_to_matrix

SM64 = Path(os.environ.get("SM64EX_DIR") or Path(__file__).resolve().parents[2] / "vendor" / "sm64ex")
FPS = 30.0
NO_LOOP = 1
# Raiz da animacao: qual parte do percurso vale (ANIM_FLAG_HOR_TRANS, VERT_TRANS e 6)
ONLY_VERTICAL, ONLY_LATERAL, NO_TRANSLATION = 1 << 3, 1 << 4, 1 << 6


@dataclass
class Animation:
    flags: int
    loop_start: int
    length: int
    values: np.ndarray
    indices: np.ndarray

    def channel(self, index, frame):
        count, start = self.indices[index * 2], self.indices[index * 2 + 1]
        return self.values[start + min(frame, count - 1)]


def _numbers(text):
    values = np.array([int(n, 0) for n in re.findall(r"-?0x[0-9A-Fa-f]+|-?\b\d+\b", re.sub(r"//.*|/\*.*?\*/", "", text))])
    return np.where(values > 0x7FFF, values - 0x10000, values)


def read_animations(text):
    """nome -> Animation, de um .inc.c"""
    arrays = {name: body for name, body in re.findall(r"(\w+)\[\]\s*=\s*\{(.*?)\};", text, re.S)}
    result = {}
    for name, body in re.findall(r"struct Animation (\w+)(?:\[\])?\s*=\s*\{(.*?)\};", text, re.S):
        fields = [field.strip() for field in body.split(",")]
        flags, _, _, loop_start, length = (int(field, 0) for field in fields[:5])
        indices = _numbers(arrays[fields[7]]) & 0xFFFF
        result[name] = Animation(flags, loop_start, length, _numbers(arrays[fields[6]]), indices)
    return result


def mario_animations():
    """Numero da animacao (include/mario_animation_ids.h) -> Animation"""
    result = {}
    for path in (SM64 / "assets" / "anims").glob("anim_*.inc.c"):
        for name, animation in read_animations(path.read_text()).items():
            for number in re.findall(r"[0-9A-F]{2}", name):
                result[int(number, 16)] = animation
    return result


def actor_animations(actor):
    folder = SM64 / "actors" / actor / "anims"
    found = {}
    for path in folder.glob("anim_*.inc.c"):
        found.update(read_animations(path.read_text()))
    order = re.findall(r"&(\w+)", (folder / "table.inc.c").read_text())
    return {i: found[name] for i, name in enumerate(order)}


def read_parts(actor, layout):
    """As partes animadas de um actors/*/geo.inc.c, na ordem do jogo: [(pai, deslocamento)]"""
    text = re.sub(r"//.*|/\*.*?\*/", "", (SM64 / "actors" / actor / "geo.inc.c").read_text())
    layouts = dict(re.findall(r"GeoLayout (\w+)\[\]\s*=\s*\{(.*?)\};", text, re.S))
    parts = []

    def walk(name, parent):
        # Cada nivel: de quem as partes dele sao filhas, e se e uma escolha, de que so vale a primeira
        levels, last, choice, skip = [(parent, False)], parent, False, None
        for command, values in re.findall(r"GEO_(\w+)\(([^)]*)\)", layouts[name]):
            if command == "OPEN_NODE":
                levels.append((last, choice))
                choice, first = False, True
            elif command == "CLOSE_NODE":
                levels.pop()
                last = levels[-1][0]
                if skip is not None and len(levels) < skip:
                    skip = None
            elif skip is None:
                last, choice = levels[-1][0], command == "SWITCH_CASE"
                if levels[-1][1] and not first:
                    skip = len(levels)
                    continue
                if command == "ANIMATED_PART":
                    parts.append((last, tuple(int(value, 0) for value in values.split(",")[1:4])))
                    last = len(parts) - 1
                elif command == "BRANCH" and values.split(",")[1].strip() in layouts:
                    walk(values.split(",")[1].strip(), last)
                first = False

    walk(layout, -1)
    return parts


class Puppet:
    """O esqueleto do SM64: as partes animadas, na ordem em que o jogo as percorre."""

    def __init__(self, parts, scale):
        self.parents = [parent for parent, _ in parts]
        self.offsets = np.array([offset for _, offset in parts], float)
        self.scale = scale

    def pose(self, animation, frame):
        """Giros [partes, 3, 3] e posicoes [partes, 3], no espaco do objeto, em metros."""
        count = len(self.parents)
        rotation, position = np.empty((count, 3, 3)), np.empty((count, 3))
        root = np.array([animation.channel(i, frame) for i in range(3)], float)
        if animation.flags & ONLY_VERTICAL:
            root[[0, 2]] = 0
        elif animation.flags & ONLY_LATERAL:
            root[1] = 0
        elif animation.flags & NO_TRANSLATION:
            root[:] = 0
        for i, parent in enumerate(self.parents):
            angles = [animation.channel(3 + i * 3 + axis, frame) for axis in range(3)]
            local = euler_to_matrix(np.array(angles, float) * np.pi / 0x8000)
            offset = self.offsets[i] * self.scale
            if parent < 0:
                rotation[i], position[i] = local, offset + root * self.scale
            else:
                rotation[i] = rotation[parent] @ local
                position[i] = position[parent] + rotation[parent] @ offset
        return rotation, position


# osso do Odyssey: (parte do SM64, como alinhar as duas poses de referencia)
#   (a, b)    a direcao da parte a para a b, no SM64, com a do osso para o proximo da lista
#   "flat"    so o giro em torno do eixo vertical, para os pes
#   "same"    o mesmo ajuste do osso anterior da lista
#   None      as duas ja olham para o mesmo lado
#   graus     o mesmo, mais uma inclinacao para a frente
# A parte pode ser (a, b): a media das duas.
MARIO_MAP = {
    "JointRoot": (1, None), "Hip": (1, None), "Spine1": ((1, 2), None), "Spine2": (2, None), "Head": (3, None),
    "ShoulderL": (4, None), "ArmL1": (5, (5, 6)), "ArmL2": (6, (6, 7)), "HandL": (7, "same"),
    "ShoulderR": (8, None), "ArmR1": (9, (9, 10)), "ArmR2": (10, (10, 11)), "HandR": (11, "same"),
    "LegL1": (13, (13, 14)), "LegL2": (14, (14, 15)), "FootL": (15, None),
    "LegR1": (17, (17, 18)), "LegR2": (18, (18, 19)), "FootR": (19, None),
}
BOWSER_MAP = {
    "Center": (0, None), "Hip1": (0, 5.0), "Spine": (0, 12.0), "Neck": ((0, 18), 9.0), "Face": (18, None), "Mouth1": (19, -8.0),
    "Tail1": (8, None),
    "ArmL1": (11, (11, 12)), "ArmL2": (12, (12, 13)), "WristL": (13, "same"),
    "ArmR1": (23, (23, 24)), "ArmR2": (24, (24, 25)), "WristR": (25, "same"),
    "LegL1": (30, (30, 31)), "LegL2": (31, (31, 32)), "FootL1": (32, "flat"),
    "LegR1": (2, (2, 3)), "LegR2": (3, (3, 4)), "FootR1": (4, "flat"),
}
KOOPA_MAP = {
    "JointRoot": (1, None), "Hip": (1, None), "Spine1": (1, 8.0), "Head": (2, None),
    "ArmL1": (13, (13, 14)), "ArmL2": (13, "same"), "HandL": (14, "same"),
    "ArmR1": (10, (10, 11)), "ArmR2": (10, "same"), "HandR": (11, "same"),
    "LegL1": (4, (4, 5)), "LegL2": (4, "same"), "FootL": (5, None),
    "LegR1": (7, (7, 8)), "LegR2": (7, "same"), "FootR": (8, None),
}
PEACH_MAP = {
    "JointRoot": (20, None), "Spine1": (1, None), "Spine2": (2, None), "Neck": ((2, 3), None), "Head": (3, None),
    "ArmL1": (9, (9, 10)), "ArmL2": (10, (10, 11)), "HandL": (11, "same"),
    "ArmR1": (14, (14, 15)), "ArmR2": (15, (15, 16)), "HandR": (16, "same"),
}
TOAD_MAP = {
    "JointRoot": (1, None), "Hip": (1, None), "Spine1": (1, None), "Head": (3, None),
    "ArmL1": (15, (15, 16)), "ArmL2": (16, "same"), "HandL": (16, "same"),
    "ArmR1": (18, (18, 19)), "ArmR2": (19, "same"), "HandR": (19, "same"),
    "LegL1": (7, (7, 8)), "LegL2": (7, "same"), "FootL": (9, None),
    "LegR1": (11, (11, 12)), "LegR2": (11, "same"), "FootR": (13, None),
}

RIGS = {
    # reference: animacao cujo primeiro quadro e a pose de referencia
    # root: osso que recebe o percurso; legs: as juntas das duas coxas, e a perna para a escala
    "mario": {"animations": mario_animations, "parts": partial(read_parts, "mario", "mario_geo_body"), "unit": 0.0025, "map": MARIO_MAP, "reference": 14,
              "root": "JointRoot", "legs": (13, 17), "leg": (13, 14, 15), "leg_bones": ("LegL1", "LegL2", "FootL"),
              "leg_joints": ("LegL1", "LegR1")},
    "bowser": {"animations": partial(actor_animations, "bowser"), "parts": partial(read_parts, "bowser", "bowser_geo_0000D8"), "unit": 0.01, "map": BOWSER_MAP, "reference": 12,
               "root": "Center", "legs": (2, 30), "leg": (30, 31, 32), "leg_bones": ("LegL1", "LegL2", "FootL1"),
               "leg_joints": ("LegL1", "LegR1"),
              # Mais um giro na pose de referencia, em graus: em torno do proprio osso ("along") ou para o
              # lado ("side"). As palmas das maos para dentro e as pernas abertas, como na espera dele
              "stance": {"ArmL2": ("along", -30.0), "WristL": ("along", -65.0), "ArmR2": ("along", 30.0), "WristR": ("along", 65.0),
                         "LegL1": ("side", 9.0), "LegL2": ("side", 6.0), "LegR1": ("side", -9.0), "LegR2": ("side", -6.0)},
              # Com a cabeca erguida alem de tantos graus, o tronco se inclina junto, e ela nao entra no casco
              "lean": {"Spine": (0, 18, 32.0, 0.6)},
              # De barriga no chao, o tronco fica a tantos graus, como o dele no Odyssey: no SM64 quem
              # deita e o casco, que ja e quase plano com o Bowser de pe
              "prone": {"Hip1": 46.0, "Spine": 50.0},
              # O corpo do Odyssey e mais grosso: quanto cada osso pode entrar no chao, em centimetros,
              # antes de o conjunto subir. Do casco, so a ponta dos espinhos
              "sink": {"Armor": 24.0, "": 5.0},
              # O Mario o segura pela ponta da cauda, que no Odyssey e mais curta: nestas animacoes ela se
              # estica ate as maos dele. {animacao: quadros ate chegar la}; o ponto, em metros do SM64
              "grip": {"clips": {3: 10, 2: 0}, "bones": ("Tail1", "Tail2", "Tail3"), "at": (0.0, 0.5, -2.95)},
              # Acompanham parte do giro do braco, em relacao ao tronco: {osso: (tronco, braco, quanto)}
              "shoulders": {"ShoulderL": (0, 11, 0.3), "ShoulderR1": (0, 23, 0.3)},
              # Pendem do corpo e chegam atrasados: {comeco do nome: quanto do caminho fazem por quadro}
              "loose": {"Tail2": 0.45, "Tail3": 0.35, "BackL": 0.4, "BackR": 0.4, "Hair": 0.5, "Ribbon": 0.45}},
    "koopa": {"animations": partial(actor_animations, "koopa"), "parts": partial(read_parts, "koopa", "koopa_without_shell_geo"), "unit": 0.0025, "map": KOOPA_MAP, "reference": 7,
              "root": "JointRoot", "legs": (4, 7), "leg": (4, 5, 5), "leg_bones": ("LegL1", "FootL", "FootL"), "leg_joints": ("LegL1", "LegR1"),
              "prone": {"JointRoot": 72.0, "Hip": 72.0, "Spine1": 78.0}, "sink": {"": 3.0}},
    "peach": {"animations": partial(actor_animations, "peach"), "parts": partial(read_parts, "peach", "peach_geo_000098"), "unit": 0.0025, "map": PEACH_MAP, "reference": 0,
              "root": "JointRoot", "legs": (1, 1), "leg": (1, 1, 1), "leg_bones": ("JointRoot",) * 3, "leg_joints": ("JointRoot", "JointRoot")},
    "toad": {"animations": partial(actor_animations, "toad"), "parts": partial(read_parts, "toad", "toad_geo_000114"), "unit": 0.0025, "map": TOAD_MAP, "reference": 6,
             "root": "JointRoot", "legs": (7, 11), "leg": (7, 8, 9), "leg_bones": ("LegL1", "LegL2", "FootL"), "leg_joints": ("LegL1", "LegR1"),
             # Para onde ele olha na pose de referencia, em graus
             "front": 30.0},
}
LOOSE_LIMIT = np.radians(28.0)
LOOSE_ROUNDS = 6
BLINK_EVERY, BLINK = 75, (0.6, 1.0, 1.0, 0.5)


def _unit(vector):
    return vector / max(np.linalg.norm(vector), 1e-9)


def _turn_between(start, end):
    """O menor giro que leva uma direcao a outra."""
    start, end = _unit(start), _unit(end)
    axis, cosine = np.cross(start, end), float(start @ end)
    if cosine < -0.9999:
        axis = _unit(np.cross(start, [0.0, 1.0, 0.0]))
        return 2 * np.outer(axis, axis) - np.eye(3)
    skew = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + skew + skew @ skew / (1 + cosine)


def _average(a, b):
    left, _, right = np.linalg.svd(a + b)
    return left @ right


def _axis_angle(turn):
    angle = np.arccos(np.clip((np.trace(turn) - 1) / 2, -1.0, 1.0))
    axis = np.array([turn[2, 1] - turn[1, 2], turn[0, 2] - turn[2, 0], turn[1, 0] - turn[0, 1]])
    return (_unit(axis), angle) if angle > 1e-5 else (np.array([1.0, 0.0, 0.0]), 0.0)


def _turn(axis, angle):
    skew = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + np.sin(angle) * skew + (1 - np.cos(angle)) * skew @ skew


def _lean(turns, reference, body, head, limit, share):
    """Quanto o tronco vai para tras, para acompanhar a cabeca erguida alem do limite, em graus."""
    body_turn, head_turn = (turns[part] @ reference[part].T for part in (body, head))
    ahead = body_turn.T @ head_turn[:, 2]
    raised = np.degrees(np.arctan2(ahead[1], max(np.hypot(ahead[0], ahead[2]), 1e-6)))
    return _turn(body_turn[:, 0], -np.radians(max(raised - limit, 0.0) * share))


def _lie_down(turns, places, reference, reference_places, body, angle):
    """Quanto falta para o tronco ficar a tantos graus, conforme o quadril chega perto do chao."""
    body_turn = turns[body] @ reference[body].T
    height = places[body][1] / reference_places[body][1]
    pitch = np.degrees(np.arctan2(-body_turn[1, 2], body_turn[1, 1]))
    low = np.clip((0.88 - height) / 0.24, 0.0, 1.0)
    amount = low * low * (3 - 2 * low) * np.clip((pitch + 10.0) / 20.0, 0.0, 1.0)
    return _turn(body_turn[:, 0], np.radians(max(angle - pitch, 0.0) * amount))


def _part_way(turn, amount):
    axis, angle = _axis_angle(turn)
    return _turn(axis, angle * amount)


def _add_life(names, local, frames, life, mapped):
    """Os ossos que o SM64 nao tem respiram como no Odyssey, e os olhos piscam."""
    idle, closed = life["idle"], life["closed"]
    cycles = max(1, round(len(frames) / FPS / (idle.shape[1] / 60.0)))
    phase = np.arange(len(frames)) * cycles * idle.shape[1] / max(len(frames) - 1, 1)
    for i, name in enumerate(names):
        if name in mapped:
            continue
        local[i] = idle[i, np.round(phase).astype(int) % idle.shape[1]]
        if name.startswith("EyeLid") and closed is not None:
            for start in range(BLINK_EVERY // 3, len(frames) - len(BLINK), BLINK_EVERY):
                for step, amount in enumerate(BLINK):
                    opened = local[i, start + step, :3, :3].copy()
                    local[i, start + step, :3, :3] = opened @ _part_way(opened.T @ closed[i, :3, :3], amount)


def _stretch(worlds, parents, local, chain, tip, target, frames):
    """Aponta uma corrente de ossos para um ponto e a estica ate la."""
    for f in range(local.shape[1]):
        near = min(1.0, f / frames) if frames else 1.0
        near = near * near * (3 - 2 * near)
        ends = [worlds[f, i][:3, 3] for i in chain] + [(worlds[f, chain[-1]] @ tip)[:3]]
        length = sum(np.linalg.norm(b - a) for a, b in zip(ends, ends[1:]))
        toward = target - ends[0]
        place = ends[0]
        for step, i in enumerate(chain):
            along = ends[step + 1] - ends[step]
            size = np.linalg.norm(along)
            along = _unit(along)
            new = _unit(along + (_unit(toward) - along) * near)
            above = worlds[f, parents[i]]
            worlds[f, i][:3, :3] = _turn_between(along, new) @ worlds[f, i][:3, :3]
            worlds[f, i][:3, 3] = place
            local[i, f] = np.linalg.inv(above) @ worlds[f, i]
            place = place + new * size * (1 + (np.linalg.norm(toward) / length - 1) * near)


def _loosen(names, parents, worlds, local, loose, loops):
    """O que pende do corpo segue o osso de cima com atraso."""
    speed = {i: value for i, name in enumerate(names) for start, value in loose.items() if name.startswith(start)}
    lag = {}
    rounds = LOOSE_ROUNDS if loops else 1
    for repeat in range(rounds):  # Depois de algumas voltas, o comeco emenda com o fim
        for f in range(1 if repeat else 0, local.shape[1]):  # O primeiro quadro e o ultimo, de novo
            for i, amount in speed.items():
                above = worlds[f, parents[i]]
                target = above @ local[i, f]
                goal = target[:3, :3]
                if i in lag:
                    axis, angle = _axis_angle(goal @ lag[i].T)
                    left = min(angle * (1 - amount), LOOSE_LIMIT)
                    goal = _turn(axis, -left) @ goal
                lag[i] = goal
                target[:3, :3] = goal
                worlds[f, i] = target
                if repeat == rounds - 1:
                    local[i, f] = np.linalg.inv(above) @ target
    if loops:
        for i in speed:
            local[i, 0] = local[i, -1]


def _get_depth(world, skin, sink, names):
    """Quanto o corpo passa do que pode entrar no chao."""
    return max(0.0, *(-sink.get(names[bone], sink[""]) - (points @ world[bone][1, :3] + world[bone][1, 3]).min()
                      for bone, points in skin.items()))


def transfer(rig_name, numbers, names, parents, rest_world, base_local, size=1.0, life=None):
    """Gera os clipes: {numero: (tempos, matrizes locais [ossos, quadros, 4, 4], repete)}.

    names, parents e rest_world descrevem o esqueleto do Odyssey, em centimetros; base_local
    e a pose dos ossos sem par no SM64. size: a escala com que o Godot desenha o modelo.
    """
    rig = RIGS[rig_name]
    animations, puppet = rig["animations"](), Puppet(rig["parts"](), rig["unit"] * 100.0)
    index = {name: i for i, name in enumerate(names)}
    source_turn, source_place = puppet.pose(animations[rig["reference"]], 0)
    rest_turn = np.array([np.linalg.qr(world[:3, :3])[0] for world in rest_world])
    for i, world in enumerate(rest_world):
        rest_turn[i] *= np.sign(np.einsum("ij,ij->j", rest_turn[i], world[:3, :3]))

    def source_part(turns, part):
        """O giro de uma parte; no caso de duas, a media do quanto cada uma girou desde a referencia.
        As partes tem eixos proprios: a media direta passaria por meia volta e viraria o osso."""
        if not isinstance(part, tuple):
            return turns[part]
        return _average(*(turns[i] @ source_turn[i].T for i in part))

    order, offsets, bones = list(rig["map"]), {}, rig["map"]
    front = _turn(np.array([0.0, 1.0, 0.0]), np.radians(rig.get("front", 0.0)))
    adjust = front
    along = np.array([0.0, 0.0, 1.0])
    for place, name in enumerate(order):
        part, align = bones[name]
        if align is None:
            adjust = front
        elif isinstance(align, float):
            adjust = front @ _turn(np.array([1.0, 0.0, 0.0]), np.radians(align))
        elif align == "flat":
            toe = source_turn[part][:, 0] * [1, 0, 1]
            adjust = _turn_between(np.array([0.0, 0.0, 1.0]), toe)
        elif align != "same":
            following = index[order[place + 1]]
            along = _unit(source_place[align[1]] - source_place[align[0]])
            adjust = _turn_between(front @ (rest_world[following][:3, 3] - rest_world[index[name]][:3, 3]), along) @ front
        kind, degrees = rig.get("stance", {}).get(name, ("along", 0.0))
        stance = _turn(along if kind == "along" else np.array([0.0, 0.0, 1.0]), np.radians(degrees))
        offsets[name] = source_part(source_turn, part).T @ stance @ adjust @ rest_turn[index[name]]

    def reach(points):
        return np.linalg.norm(points[1] - points[0]) + np.linalg.norm(points[2] - points[1]) + points[2][1]

    scale = reach([rest_world[index[name]][:3, 3] for name in rig["leg_bones"]]) / reach([source_place[i] for i in rig["leg"]])
    joints = [index[name] for name in rig["leg_joints"]]
    root = index[rig["root"]]
    # O que pende do corpo nao o segura
    skin = {bone: points for bone, points in life["skin"].items() if not names[bone].startswith((*rig.get("loose", {}), "Tail"))} if life and "sink" in rig else {}
    result = {}
    for number in numbers:
        animation = animations[number]
        if len(animation.indices) < (len(puppet.parents) + 1) * 6:
            raise SystemExit(f"a animacao {number} do SM64 nao e deste personagem")
        loops = not animation.flags & NO_LOOP
        frames = list(range(animation.length)) + ([animation.loop_start] if loops else [])
        local = np.repeat(base_local[:, None], len(frames), 1)
        shoulders = rig.get("shoulders", {}) if life else {}
        if life:
            _add_life(names, local, frames, life, {*bones, *shoulders})
        worlds = np.empty((len(frames), len(names), 4, 4))
        for f, frame in enumerate(frames):
            turns, places = puppet.pose(animation, frame)
            world = np.empty((len(names), 4, 4))
            for i, parent in enumerate(parents):
                above = np.eye(4) if parent < 0 else world[parent]
                here = above @ local[i, f]
                if names[i] in bones:
                    here[:3, :3] = source_part(turns, bones[names[i]][0]) @ offsets[names[i]]
                    if names[i] in rig.get("prone", {}):
                        here[:3, :3] = _lie_down(turns, places, source_turn, source_place, 0, rig["prone"][names[i]]) @ here[:3, :3]
                    if names[i] in rig.get("lean", {}):
                        here[:3, :3] = _lean(turns, source_turn, *rig["lean"][names[i]]) @ here[:3, :3]
                elif names[i] in shoulders:
                    body, arm, amount = shoulders[names[i]]
                    body_turn, arm_turn = (turns[part] @ source_turn[part].T for part in (body, arm))
                    here[:3, :3] = body_turn @ _part_way(body_turn.T @ arm_turn, amount) @ body_turn.T @ here[:3, :3]
                world[i] = here
                local[i, f] = np.linalg.inv(above) @ here
            worlds[f] = world
            # O percurso leva o meio das duas coxas ao mesmo lugar que no SM64
            goal = (places[rig["legs"][0]] + places[rig["legs"][1]]) / 2 * [1 / size, scale, 1 / size]
            offset = np.zeros(4)
            offset[:3] = goal - (world[joints[0]][:3, 3] + world[joints[1]][:3, 3]) / 2
            world[:, :3, 3] += offset[:3]
            if skin:
                offset[1] += (lift := _get_depth(world, skin, rig["sink"], names))
                world[:, 1, 3] += lift
            above = np.eye(4) if parents[root] < 0 else world[parents[root]]
            local[root, f, :, 3] += np.linalg.inv(above) @ offset
        if "loose" in rig:
            grip = rig["grip"]
            held = number in grip["clips"]
            _loosen(names, parents, worlds, local, {k: v for k, v in rig["loose"].items() if not (held and k.startswith("Tail"))}, loops)
            if held:
                chain = [index[name] for name in grip["bones"]]
                tip = max(life["skin"][chain[-1]], key=np.linalg.norm)
                _stretch(worlds, parents, local, chain, np.append(tip, 1.0), np.array(grip["at"]) * 100.0 / size, grip["clips"][number])
        result[number] = (np.arange(len(frames)) / FPS, local, loops)
    return result

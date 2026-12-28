"""Passa as animacoes do Mario do Odyssey para outros personagens do jogo.

Na pose de descanso os ossos de todos olham para o mesmo lado, entao cada osso copia o
quanto o do Mario girou desde ela. O quadril copia o percurso, na medida das pernas novas.
O que o Mario nao tem, como a saia e o cabelo da Peach, acompanha o resto com atraso.
"""

import numpy as np

from sm64_anims import _average, _loosen, _part_way, _turn_between

LEGS = ("LegL1", "LegR1")
FEET = ("FootL", "FootR")
HANDS = ("HandL", "HandR")
LEG_SPREAD = 0.5
SHORTEST_SKIRT = 0.35
# Correndo, a saia balanca pouco, e as pernas nao saem de dentro dela: o quanto cada osso pode
# se afastar do meio dela, em radianos
SKIRT_SWING = 0.3
STRIDE_LIMITS = {"Leg{}1": np.radians(12.0), "Leg{}2": np.radians(17.0)}
FOOT_LIMIT = np.radians(35.0) # em relacao a canela
RUNNING_SKIRT = 0.94
# O quanto a saia pode se achatar contra o chao
THINNEST_SKIRT = 0.3
# e, se nao bastar, subir, em centimetros
HIGHEST_SKIRT = 18.0
# Quanto ela esta deitada (o seno do angulo com a vertical): sem achatar e achatada de todo
UPRIGHT_SKIRT, LYING_SKIRT = 0.7, 0.95


def turns(worlds):
    """So o giro de matrizes [..., 4, 4]."""
    left, _, right = np.linalg.svd(worlds[..., :3, :3])
    return left @ right


def middle(names, worlds, pair):
    return (worlds[names.index(pair[0])][..., :3, 3] + worlds[names.index(pair[1])][..., :3, 3]) / 2


def _within(turn, back, limit):
    """O giro de um osso, sem deixar que ele se afaste mais do que limit de onde back o poria."""
    angle = np.arccos(np.clip((np.trace(back) - 1) / 2, -1.0, 1.0))
    return _part_way(back, 1 - limit / angle) @ turn if angle > limit else turn


def _calm(values, amount):
    """Quase a media do ciclo, com so uma parte do que ele varia."""
    mean = values[:-1].mean(0)
    return mean + amount * (values - mean)


def dress(skeleton, local, config, loops, running=False):
    """O que o Mario nao tem: a saia cai dos quadris para os pes, e o que e solto se atrasa.

    config["skirt"]: {osso: quanto da direcao dos pes ele segue}; config["loose"]: como em _loosen().
    """
    names = skeleton.names
    world = skeleton.worlds(local)
    if "skirt" in config:
        rest = turns(skeleton.rest_world)

        def turned(name):
            i = names.index(name)
            return turns(world[i]) @ rest[i].T

        # As pernas abrem menos, para caberem na saia
        goals = {"JointRoot": turned("JointRoot")}
        for bone in ("Leg{}1", "Leg{}2", "Foot{}", "Toe{}"):
            left, right = (turned(bone.format(side)) for side in "LR")
            both = [_average(a, b) for a, b in zip(left, right)]
            for side, legs in (("L", left), ("R", right)):
                goals[bone.format(side)] = np.array([a @ _part_way(a.T @ b, LEG_SPREAD) for a, b in zip(both, legs)])
        straight = middle(names, skeleton.rest_world, FEET) - middle(names, skeleton.rest_world, LEGS)
        if running:
            fall = middle(names, world, FEET) - middle(names, world, LEGS)
            fall = _calm(fall, SKIRT_SWING)
            for side in "LR":
                for bone, limit in STRIDE_LIMITS.items():
                    goals[bone.format(side)] = np.array([_within(turn, _turn_between(turn @ straight, way), limit)
                                                         for turn, way in zip(goals[bone.format(side)], fall)])
                for bone in ("Foot", "Toe"):
                    goals[bone + side] = np.array([_within(turn, shin @ turn.T, FOOT_LIMIT)
                                                   for turn, shin in zip(goals[bone + side], goals[f"Leg{side}2"])])
            # As pernas quase retas chegam mais longe: o corpo sobe, para os pes nao afundarem
            def reach_down(turned_legs):
                lows = []
                for side in "LR":
                    thigh, shin, foot = (skeleton.rest_world[names.index(b)][:3, 3] for b in (f"Leg{side}1", f"Leg{side}2", f"Foot{side}"))
                    hip = world[names.index(f"Leg{side}1")][:, 1, 3]
                    lows.append(hip + (turned_legs[f"Leg{side}1"] @ (shin - thigh))[:, 1] + (turned_legs[f"Leg{side}2"] @ (foot - shin))[:, 1])
                return np.min(lows)
            sole = middle(names, skeleton.rest_world, FEET)[1]
            root = names.index("JointRoot")
            lift = np.array([0.0, max(sole - reach_down(goals), 0.0), 0.0])
            world[root][:, :3, 3] += lift
            local[root] = np.linalg.inv(world[skeleton.parents[root]]) @ world[root]
        reach = None
        for i, (name, parent) in enumerate(zip(names, skeleton.parents)):
            if parent < 0:
                continue
            if name in config["skirt"]:
                if reach is None:
                    # As pernas vem antes no esqueleto, entao os pes ja estao no lugar
                    if not running:
                        fall = middle(names, world, FEET) - middle(names, world, LEGS)
                    reach = np.clip(np.linalg.norm(fall, axis=1) / np.linalg.norm(straight), RUNNING_SKIRT if running else SHORTEST_SKIRT, 1.0)
                    tilt = [_turn_between(body @ straight, way) for body, way in zip(goals["JointRoot"], fall)]
                goals[name] = np.array([_part_way(a, config["skirt"][name]) @ b for a, b in zip(tilt, goals["JointRoot"])])
                if not name.startswith("Skirt1"):
                    local[i, :, :3, 3] *= reach[:, None]
            world[i] = world[parent] @ local[i]
            if name in goals and name != "JointRoot":
                world[i, :, :3, :3] = goals[name] @ rest[i]
                local[i] = np.linalg.inv(world[parent]) @ world[i]
    if "loose" in config:
        _loosen(names, skeleton.parents, np.swapaxes(world, 0, 1).copy(), local, config["loose"], loops)


def spread_skirt(skeleton, local, skin):
    """No chao, a saia achata-se contra ele, em vez de atravessa-lo. skin: como em get_outline()."""
    world = skeleton.worlds(local)
    skirt = [i for i, name in enumerate(skeleton.names) if name.startswith("Skirt") and i in skin]
    squash = {i: np.ones((local.shape[1], 3)) for i in skirt}
    rise = {i: np.zeros(local.shape[1]) for i in skirt}
    for i in skirt:
        points = skin[i]
        for f, matrix in enumerate(world[i]):
            height = matrix[1, 3] + points[:, 0] * matrix[1, 0]
            below = -(points[:, 1:] @ matrix[1, 1:3])
            under = below > 1.0
            if not under.any():
                continue
            left = np.clip((np.maximum(height[under], 0.0) / below[under]).min(), THINNEST_SKIRT, 1.0)
            up = matrix[1, 1:3] ** 2
            # De pe, ela so desce; deitada, achata-se
            lying = np.clip((np.sqrt(up.sum()) - UPRIGHT_SKIRT) / (LYING_SKIRT - UPRIGHT_SKIRT), 0.0, 1.0)
            lying *= lying * (3 - 2 * lying)
            squash[i][f, 1:] = 1 - (1 - left) * lying * np.minimum(1.0, 2 * up / up.sum())
            lowest = matrix[1, 3] + (points @ (matrix[1, :3] * squash[i][f])).min()
            rise[i][f] = np.clip(-lowest, 0.0, HIGHEST_SKIRT) * lying
    above = {}
    for i in skirt:
        parent = skeleton.parents[i]
        squashed = world[i].copy()
        squashed[:, :3, :3] *= squash[i][:, None]
        squashed[:, 1, 3] += rise[i]
        over = above.get(parent, world[parent])
        local[i] = np.linalg.inv(over) @ squashed
        # Um osso so guarda giro e escala: fica a direcao dele, e o que se perde nao passa para o seguinte
        turn, size = np.linalg.qr(local[i][:, :3, :3])
        local[i][:, :3, :3] = turn * np.diagonal(size, axis1=1, axis2=2)[:, None]
        above[i] = over @ local[i]


def retarget(source, anim, frames, target, base, config, grip=None):
    """Matrizes locais [ossos, quadros, 4, 4] de target para uma animacao de source.

    base: pose dos ossos que o Mario nao tem. grip: quadros [inicio, fim] em que as maos
    ficam na altura das do Mario, porque seguram algo da fase.
    """
    posed = source.worlds(source.sample(anim, frames))
    rest_source, rest_target = turns(source.rest_world), turns(target.rest_world)
    turned = {name: turns(posed[i]) @ rest_source[i].T for i, name in enumerate(source.names) if name in target.names}
    skip = set(config.get("keep", ())) | {"nw4f_root", "AllRoot"}

    count = len(frames)
    local = np.repeat(base[:, None], count, 1)
    world = np.empty_like(local)
    for i, (name, parent) in enumerate(zip(target.names, target.parents)):
        above = np.repeat(np.eye(4)[None], count, 0) if parent < 0 else world[parent]
        here = above @ local[i]
        if name in turned and name not in skip:
            here[:, :3, :3] = turned[name] @ rest_target[i]
        world[i] = here
        local[i] = np.linalg.inv(above) @ here

    # O meio das coxas faz o percurso do Mario, com a altura contada a partir da sola
    def leg_length(skeleton):
        return (middle(skeleton.names, skeleton.rest_world, LEGS) - middle(skeleton.names, skeleton.rest_world, FEET))[1]

    ratio = leg_length(target) / leg_length(source)
    sole = [middle(s.names, s.rest_world, FEET)[1] for s in (source, target)]
    goal = middle(source.names, posed, LEGS) * ratio
    goal[:, 1] = (middle(source.names, posed, LEGS)[:, 1] - sole[0]) * ratio + sole[1]
    offset = goal - middle(target.names, world, LEGS)
    if grip is not None:
        hands = middle(source.names, posed, HANDS) - (middle(target.names, world, HANDS) + offset)
        fade = np.clip((grip[1] - frames) / max(grip[1] - grip[0], 1e-6), 0.0, 1.0)
        offset += hands * (fade * fade * (3 - 2 * fade))[:, None]
    root = target.names.index("JointRoot")
    above = world[target.parents[root]]
    local[root, :, :, 3] += np.einsum("fij,fj->fi", np.linalg.inv(above), np.concatenate((offset, np.zeros((count, 1))), 1))

    dress(target, local, config, bool(anim.loop), anim.name in config.get("strides", ()))
    return local

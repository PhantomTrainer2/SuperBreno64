"""Acrescenta animacoes de esqueleto a um .glb ja exportado pelo Blender."""

import json
import struct
from pathlib import Path

import numpy as np

FLOAT = 5126


class Glb:
    def __init__(self, path: Path):
        data = path.read_bytes()
        json_size = struct.unpack_from("<I", data, 12)[0]
        self.json = json.loads(data[20 : 20 + json_size])
        self.binary = bytearray(data[28 + json_size :])
        self.nodes = {node.get("name"): i for i, node in enumerate(self.json["nodes"])}

    def _accessor(self, array, kind: str, bounds=False) -> int:
        array = np.ascontiguousarray(array, dtype="<f4")
        self.binary += b"\0" * (-len(self.binary) % 4)
        views, accessors = self.json["bufferViews"], self.json["accessors"]
        views.append({"buffer": 0, "byteOffset": len(self.binary), "byteLength": array.nbytes})
        accessor = {"bufferView": len(views) - 1, "componentType": FLOAT, "count": len(array), "type": kind}
        if bounds:
            accessor["min"], accessor["max"] = [float(array.min())], [float(array.max())]
        self.binary += array.tobytes()
        accessors.append(accessor)
        return len(accessors) - 1

    def add_animation(self, name: str, times, tracks: dict):
        """tracks: osso -> (translacao [n,3], quaternio xyzw [n,4], escala [n,3])"""
        time_accessor = self._accessor(times, "SCALAR", bounds=True)
        still_accessor = self._accessor(times[:1], "SCALAR", bounds=True)
        animation = {"name": name, "samplers": [], "channels": []}
        for bone, values in tracks.items():
            for path, kind, value in zip(("translation", "rotation", "scale"), ("VEC3", "VEC4", "VEC3"), values):
                still = np.abs(value - value[0]).max() < 1e-5
                if path == "scale" and still and np.abs(value[0] - 1).max() < 1e-4:
                    continue
                animation["samplers"].append({
                    "input": still_accessor if still else time_accessor,
                    "output": self._accessor(value[:1] if still else value, kind),
                    "interpolation": "LINEAR",
                })
                animation["channels"].append({
                    "sampler": len(animation["samplers"]) - 1,
                    "target": {"node": self.nodes[bone], "path": path},
                })
        self.json.setdefault("animations", []).append(animation)

    def save(self, path: Path):
        self.json["buffers"][0]["byteLength"] = len(self.binary)
        text = json.dumps(self.json, separators=(",", ":")).encode()
        text += b" " * (-len(text) % 4)
        binary = bytes(self.binary) + b"\0" * (-len(self.binary) % 4)
        total = 12 + 8 + len(text) + 8 + len(binary)
        with path.open("wb") as f:
            f.write(struct.pack("<4sII", b"glTF", 2, total))
            f.write(struct.pack("<I4s", len(text), b"JSON") + text)
            f.write(struct.pack("<I4s", len(binary), b"BIN\0") + binary)

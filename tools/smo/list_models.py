"""Lista os modelos conhecidos e os .szs de que cada um precisa.

Com --archives, so os nomes de todos os .szs usados, um por linha.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from players import CHARACTERS  # noqa: E402
from models import MODELS  # noqa: E402

# As usadas por detail.py
DETAIL = [f"{world}WorldHomeStageTexture" for world in ("Peach", "Sea", "Waterfall", "Cap", "Snow", "Lake")] + [
    "PeachWorldCastleTexture", "MoonWorldCaptureParadeStageTexture"]

models = {}
for name, character in CHARACTERS.items():
    files = []
    for part in character["parts"]:
        files += [part["archive"], *part.get("textures", []), *([part["anims"]] if "anims" in part else [])]
    if "retarget" in character:
        files += [character["retarget"]["skeleton"], character["retarget"]["from"]]
    models[name] = files
for name, model in MODELS.items():
    models[name] = [model["archive"], *model.get("textures", []), *([model["anims_from"]] if "anims_from" in model else [])]

if "--archives" in sys.argv:
    print(*sorted({file for files in models.values() for file in files} | set(DETAIL)), sep="\n")
else:
    for name, files in models.items():
        print(name, *dict.fromkeys(files))

"""Lista os modelos conhecidos e os .szs de que cada um precisa."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from characters import CHARACTERS  # noqa: E402
from models import MODELS  # noqa: E402

for name, character in CHARACTERS.items():
    files = []
    for part in character["parts"]:
        files += [part["archive"], *part.get("textures", []), *([part["anims"]] if "anims" in part else [])]
    print(name, *dict.fromkeys(files))
for name, model in MODELS.items():
    print(name, model["archive"], *model.get("textures", []), *([model["anims_from"]] if "anims_from" in model else []))

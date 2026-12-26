"""Liga a compressao de VRAM (BC1/BC3/BC5/BC7) e os mipmaps nos .import das texturas."""

import re
import sys
from pathlib import Path

changed = 0
for path in Path(sys.argv[1]).rglob("*.png.import"):
    if path.name.startswith(("detail_", "skin_", "water_", "lava")):
        continue  # detail.py ja escolhe a compressao delas
    text = original = path.read_text(encoding="utf-8")
    normal = path.name.endswith("_normal.png.import")
    for key, value in {"compress/mode": 2, "mipmaps/generate": "true", "detect_3d/compress_to": 0,
                       "compress/normal_map": 1 if normal else 2}.items():
        text = re.sub(rf"^{key}=.*$", f"{key}={value}", text, flags=re.M)
    if text != original:
        path.write_text(text, encoding="utf-8", newline="\n")
        changed += 1
print(f"texturas: {changed} arquivos ajustados")

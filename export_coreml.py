import os
import shutil
import zipfile

import coremltools as ct
from ultralytics import YOLO

TMP_PT = "tmp_best.pt"
TARGET_DIR = os.path.join("ios", "RoadSafePothole")
TARGET_MLPACKAGE = os.path.join(TARGET_DIR, "best.mlpackage")


def pack_best_pt(src_dir: str, out_pt: str) -> None:
    """Re-pack unzipped best.pt/best folder into a standard PyTorch zip archive."""
    with zipfile.ZipFile(out_pt, "w", compression=zipfile.ZIP_STORED) as zf:
        for root, _, files in os.walk(src_dir):
            for fname in sorted(files):
                full_path = os.path.join(root, fname)
                arcname = os.path.relpath(full_path, src_dir).replace("\\", "/")
                zf.write(full_path, arcname)


def dir_size_mb(path: str) -> float:
    total = 0
    for root, _, files in os.walk(path):
        for f in files:
            total += os.path.getsize(os.path.join(root, f))
    return total / (1024 * 1024)


def main() -> None:
    if os.path.exists(TMP_PT):
        os.remove(TMP_PT)

    pack_best_pt("best.pt", TMP_PT)
    model = YOLO(TMP_PT)
    exported = model.export(format="coreml", imgsz=640, half=True, nms=False)

    os.makedirs(TARGET_DIR, exist_ok=True)
    if os.path.exists(TARGET_MLPACKAGE):
        shutil.rmtree(TARGET_MLPACKAGE)
    shutil.move(exported, TARGET_MLPACKAGE)

    mlmodel = ct.models.MLModel(TARGET_MLPACKAGE, skip_model_load=True)
    spec = mlmodel.get_spec()
    print(f"\nExported: {TARGET_MLPACKAGE} ({dir_size_mb(TARGET_MLPACKAGE):.2f} MB)")
    print("Inputs:")
    for inp in spec.description.input:
        print(f"  - {inp.name}: {inp.type.WhichOneof('Type')}")
    print("Outputs:")
    for out in spec.description.output:
        t = out.type.WhichOneof("Type")
        shape = list(out.type.multiArrayType.shape) if t == "multiArrayType" else None
        print(f"  - {out.name}: {t} shape={shape}")

    if os.path.exists(TMP_PT):
        os.remove(TMP_PT)
    print("Done and cleaned temporary files.")


if __name__ == "__main__":
    main()

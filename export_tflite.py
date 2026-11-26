import os
import shutil
import subprocess
import sys
import time
import zipfile

import numpy as np
import torch
from ai_edge_litert.interpreter import Interpreter
from ultralytics import YOLO

TMP_PT = "tmp_best.pt"
TMP_ONNX = "best_320.onnx"
OUT_DIR = "tflite_tmp"
ASSETS_DIR = os.path.join("app", "src", "main", "assets")
OLD_TFLITE = os.path.join(ASSETS_DIR, "best_float16.tflite")
TARGET_TFLITE = os.path.join(ASSETS_DIR, "best_model.tflite")


def pack_best_pt(src_dir: str, out_pt: str) -> None:
    """Re-pack unzipped best.pt/best folder into a standard PyTorch zip archive."""
    with zipfile.ZipFile(out_pt, "w", compression=zipfile.ZIP_STORED) as zf:
        for root, _, files in os.walk(src_dir):
            for fname in sorted(files):
                full_path = os.path.join(root, fname)
                arcname = os.path.relpath(full_path, src_dir).replace("\\", "/")
                zf.write(full_path, arcname)


def inspect_and_bench(tflite_path: str, dummy_nhwc: np.ndarray) -> float:
    interp = Interpreter(model_path=tflite_path, num_threads=4)
    interp.allocate_tensors()
    in_det = interp.get_input_details()
    out_det = interp.get_output_details()
    print(f"\n=== {os.path.basename(tflite_path)} ({os.path.getsize(tflite_path) / 1024 / 1024:.2f} MB) ===")
    print("Inputs:", [(d["index"], tuple(d["shape"]), str(d["dtype"])) for d in in_det])
    print("Outputs:", [(d["index"], tuple(d["shape"]), str(d["dtype"])) for d in out_det])

    # Warmup + 3 timed runs
    interp.set_tensor(in_det[0]["index"], dummy_nhwc)
    interp.invoke()
    times = []
    for _ in range(3):
        t0 = time.perf_counter()
        interp.set_tensor(in_det[0]["index"], dummy_nhwc)
        interp.invoke()
        times.append((time.perf_counter() - t0) * 1000.0)
    avg_ms = sum(times) / len(times)

    for d in out_det:
        arr = interp.get_tensor(d["index"])
        assert np.all(np.isfinite(arr)), f"Non-finite output in {tflite_path} tensor {d['index']}"
        print(f"  out[{d['index']}] shape={arr.shape} min={arr.min():.4f} max={arr.max():.4f}")
        if len(arr.shape) == 3 and arr.shape[1] == 37:
            cx_max = float(np.max(arr[0, 0, :]))
            cy_max = float(np.max(arr[0, 1, :]))
            print(f"  Detection coords check: cx_max={cx_max:.2f}, cy_max={cy_max:.2f}")
    print(f"  Desktop CPU 4-thread avg: {avg_ms:.1f} ms")
    return avg_ms


def main() -> None:
    for p in (OUT_DIR, TMP_PT, TMP_ONNX):
        if os.path.isdir(p):
            shutil.rmtree(p)
        elif os.path.exists(p):
            os.remove(p)

    pack_best_pt("best.pt", TMP_PT)
    # Force legacy TorchScript ONNX exporter so ConvTranspose keeps standard NCHW constant weights for onnx2tf
    _orig_onnx_export = torch.onnx.export
    torch.onnx.export = lambda *a, **kw: _orig_onnx_export(*a, **{**kw, "dynamo": False})
    model = YOLO(TMP_PT)
    exported = model.export(format="onnx", imgsz=320, opset=17, simplify=True)
    if os.path.abspath(exported) != os.path.abspath(TMP_ONNX):
        shutil.move(exported, TMP_ONNX)

    cmd = [
        sys.executable, "-m", "onnx2tf",
        "-i", TMP_ONNX,
        "-o", OUT_DIR,
        "-osd",
        "-tb", "tf_converter",
    ]
    res = subprocess.run(cmd)
    if res.returncode != 0:
        res = subprocess.run(["onnx2tf", *cmd[3:]])
        if res.returncode != 0:
            raise RuntimeError(f"onnx2tf failed with code {res.returncode}")

    fp16_path = os.path.join(OUT_DIR, "best_320_float16.tflite")
    if not os.path.exists(fp16_path):
        cands = [f for f in os.listdir(OUT_DIR) if "float16" in f and f.endswith(".tflite")]
        if not cands:
            raise FileNotFoundError(f"No float16 tflite found in {OUT_DIR}: {os.listdir(OUT_DIR)}")
        fp16_path = os.path.join(OUT_DIR, cands[0])

    dummy = np.full((1, 320, 320, 3), 0.5, dtype=np.float32)
    inspect_and_bench(fp16_path, dummy)

    os.makedirs(ASSETS_DIR, exist_ok=True)
    if os.path.exists(OLD_TFLITE):
        os.remove(OLD_TFLITE)
    shutil.copy2(fp16_path, TARGET_TFLITE)
    print(f"\nBundled {fp16_path} -> {TARGET_TFLITE}")

    for p in (OUT_DIR, TMP_PT, TMP_ONNX):
        if os.path.isdir(p):
            shutil.rmtree(p)
        elif os.path.exists(p):
            os.remove(p)
    print("Done and cleaned temporary artifacts.")


if __name__ == "__main__":
    main()

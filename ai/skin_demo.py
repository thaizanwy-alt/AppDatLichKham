"""Local demo worker. No cloud, disk image cache, training or clinical activation."""
import argparse
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from PIL import Image, ImageOps, ImageStat
from inspect_v3_state import BEST, load_model
from research_v3 import prepare_rgb
from verify_v3_archive import require

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend" / "scripts"))


# Kiểm đầu vào trước khi chuyển ảnh sang biểu diễn dùng cho worker.
def decode(blob):
    require(0 < len(blob) <= 12 * 1024 * 1024, "SIZE")
    with Image.open(io.BytesIO(blob), formats=["JPEG"]) as im:
        require(min(im.size) >= 128 and max(im.size) <= 2048, "RESOLUTION")
        rgb = ImageOps.exif_transpose(im).convert("RGB")
    luminance = ImageStat.Stat(rgb.convert("L"))
    require(luminance.stddev[0] >= 5 and 10 < luminance.mean[0] < 245, "EXPOSURE")
    return rgb


# Điểm trả về luôn lấy từ ảnh gốc. Các góc xoay chỉ kiểm độ ổn định.
def run(model, req, *, check_rotation=False):
    import torch
    from torchvision import transforms
    ident = req["id"]
    if "sample" in req:
        import runpy
        make = runpy.run_path(str(ROOT / "backend/scripts/admin-image-research.py"))["synthetic_png"]
        data = make(req["sample"])
        rgb = Image.open(io.BytesIO(data)).convert("RGB")
    else:
        data = base64.b64decode(req["jpeg"], validate=True)
        try:
            rgb = decode(data)
        except (ValueError, OSError):
            return {"id": ident, "error": "QUALITY"}
    x = prepare_rgb(rgb, transforms)
    # Preserve original prediction. Mirroring is only a sensitivity check.
    with torch.inference_mode():
        logits = model(torch.cat([x, x.flip(-1)]))
        require(logits.shape == (2, 2) and torch.isfinite(logits).all(), "LOGITS")
        scores = logits.softmax(1)
        stable = bool(scores[0].argmax() == scores[1].argmax())
        # QA55: reapply the exact production preprocessing to each
        # rotated source. Do not average, replace or calibrate scores.
        if check_rotation and "sample" not in req:
            batch = torch.cat([prepare_rgb(rgb.rotate(angle, expand=True), transforms)
                               for angle in (90, 180, 270)])
            turns = model(batch)
            require(turns.shape == (3, 2) and torch.isfinite(turns).all(), "ROTATIONS")
            stable = stable and bool((turns.argmax(1) == logits[0].argmax()).all())
        out = dict(id=ident, scores=scores[0].tolist(), sha=BEST,
                   consistent=stable,
                   digest=hashlib.sha256(data).hexdigest())
    if "sample" in req:
        out["preview"] = base64.b64encode(data).decode("ascii")
    return out


# Nạp trọng số một lần cho tiến trình cục bộ và xử lý lần lượt các yêu cầu.
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("target", choices=["medai65test", "medai65quy", "medai54qa", "medai55qa", "medai56qa", "medai64qa"])
    parser.add_argument("checkpoint", type=Path)
    args = parser.parse_args()
    started = time.monotonic()
    model, _ = load_model(args.checkpoint)
    model.eval()
    # docker exec uses a local pipe; there is no published worker port.
    with subprocess.Popen(["docker", "exec", "-i", args.target + "-api-1",
                           "node", "dist/src/ai/skin-bridge.js", args.target],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          env=os.environ.copy()) as pipe:
        print("LOADED", args.target, BEST, round(time.monotonic() - started, 2), flush=True)
        for line in pipe.stdout:
            started = time.monotonic()
            try:
                response = run(model, json.loads(line), check_rotation=args.target in {"medai55qa", "medai56qa", "medai64qa"})
            except Exception:
                response = {"error": "UNAVAILABLE"}
            pipe.stdin.write(json.dumps(response, separators=(",", ":")).encode() + b"\n")
            pipe.stdin.flush()
            print("processed_ms", round(1000*(time.monotonic()-started)), flush=True)
        status = pipe.wait()
        if status:
            # Docker also closes exec when the demo stack is stopped.
            state = subprocess.run(
                ["docker", "inspect", "--format", "{{.State.Status}}", args.target + "-api-1"],
                capture_output=True, timeout=8, check=False,
            )
            if state.stdout.strip() not in (b"exited", b"stopping", b"dead"):
                print("BRIDGE_EXIT", status, file=sys.stderr)
                sys.exit(1)


if __name__ == "__main__":
    if os.getenv("MEDAI_SKIN_WORKER_LOG") == "1" and sys.argv[1:2] in (
            ["medai65test"], ["medai65quy"], ["medai54qa"], ["medai55qa"], ["medai56qa"], ["medai64qa"]):
        # Own the two diagnostic streams rather than extending the lifetime
        # of a PowerShell pipeline used to start the background worker.
        with open(sys.argv[1] + "-worker.log", "w", encoding="utf-8") as out, \
                open(sys.argv[1] + "-worker.err", "w", encoding="utf-8") as err:
            sys.stdout, sys.stderr = out, err
            try:
                main()
            except Exception as exc:
                print("Worker stopped", type(exc).__name__, file=err)
                sys.exit(1)
            finally:
                sys.stdout, sys.stderr = sys.__stdout__, sys.__stderr__
    else:
        main()

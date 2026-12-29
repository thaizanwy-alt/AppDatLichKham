"""Local CPU inference for the Admin demo's two synthetic PNGs."""
import base64
import io
import json
from pathlib import Path
import sys



class Blocked(Exception):
    pass


def synthetic_png(sample_id):
    from PIL import Image, ImageDraw
    image = Image.new("RGB", (280, 224), (233, 236, 242))
    draw = ImageDraw.Draw(image)
    if sample_id == "synthetic-ring":
        draw.ellipse((54, 26, 226, 198), outline=(81, 74, 168), width=16)
        draw.ellipse((106, 78, 174, 146), fill=(41, 149, 151))
    elif sample_id == "synthetic-grid":
        for row in range(4):
            for column in range(5):
                x, y = 40 + 42 * column, 35 + 41 * row
                color = (41, 149, 151) if (row + column) % 2 else (81, 74, 168)
                draw.rectangle((x, y, x + 32, y + 31), fill=color)
    else:
        raise ValueError("Unknown synthetic sample")
    output = io.BytesIO()
    image.save(output, format="PNG")
    return output.getvalue()


def main(root, sample_id):
    if sample_id not in ("synthetic-ring", "synthetic-grid", "--check"):
        raise Blocked("INVALID_SAMPLE")
    if not Path(root).is_absolute() or not Path(root).is_dir():
        raise Blocked("INVALID_ROOT")
    root = Path(root).resolve(strict=True)
    checkpoint = root / "evaluation" / "v3-public-evaluation-r2" / "colab" / "best.pt"
    if not checkpoint.is_file():
        raise Blocked("MODEL_MISSING")
    source = Path(__file__).resolve().parents[2] / "ai"
    if not all((source / name).is_file() for name in
               ("research_v3.py", "inspect_v3_state.py", "verify_v3_archive.py")):
        raise Blocked("PAYLOAD_MISSING")
    sys.path.insert(0, str(source))
    from research_v3 import predict
    blob = synthetic_png("synthetic-ring" if sample_id == "--check" else sample_id)
    try:
        scores, metrics = predict(checkpoint, blob)
    except ValueError as exc:
        if str(exc) == "BEST_SHA256":
            raise Blocked("MODEL_VERSION_MISMATCH") from exc
        raise
    if sample_id == "--check":
        return "READY"
    print(json.dumps({"scores": scores, "metrics": metrics, "preview": base64.b64encode(blob).decode("ascii")}))


if __name__ == "__main__":
    try:
        status = main(*sys.argv[1:])
    except Blocked as exc:
        status = str(exc)
    except (ImportError, ModuleNotFoundError):
        status = "DEPENDENCY_MISSING"
    except Exception:
        status = "WORKER_UNAVAILABLE"
    if status:
        print(json.dumps({"status": status, "app_activation_allowed": False}))
        sys.exit(0 if status == "READY" else 2)

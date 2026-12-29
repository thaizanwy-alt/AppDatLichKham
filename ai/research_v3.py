"""Research-only V3 reconstruction. The original Colab helper bundle is absent."""
from PIL import Image, ImageOps
import io
import time

from inspect_v3_state import load_model
from verify_v3_archive import require


def preprocess(blob, transforms):
    # Center and fill from ai/colab_training.py v1. V3 pixel parity unverified.
    with Image.open(io.BytesIO(blob)) as src:
        require(src.format == "PNG" and src.size == (280, 224), "SYNTHETIC_ONLY")
        rgb = ImageOps.exif_transpose(src).convert("RGB")
    return prepare_rgb(rgb, transforms)


# Giữ tỉ lệ khi đưa ảnh về khung và chuẩn hóa giống cấu hình huấn luyện.
def prepare_rgb(rgb, transforms):
    """Same geometry and normalization for already decoded, oriented RGB."""
    scaled = ImageOps.contain(rgb, (224, 224), Image.Resampling.BICUBIC)
    padded = Image.new("RGB", (224, 224), (123, 116, 103))
    padded.paste(scaled, ((224 - scaled.width) // 2, (224 - scaled.height) // 2))
    return transforms.Normalize([.485, .456, .406], [.229, .224, .225])(
        transforms.ToTensor()(padded)).unsqueeze(0)


# So sánh hai lớp nghiên cứu, không diễn giải điểm thành xác suất mắc bệnh.
def predict(checkpoint, blob):
    require(checkpoint is not None, "MODEL_MISSING")
    model, report = load_model(checkpoint)
    import torch
    from torchvision import transforms
    tensor = preprocess(blob, transforms)
    with torch.inference_mode():
        start = time.perf_counter()
        logits = model(tensor)
        elapsed = time.perf_counter() - start
        require(logits.shape == (1, 2) and torch.isfinite(logits).all(), "INVALID_LOGITS")
        scores = torch.softmax(logits, dim=1)[0].tolist()
        require(abs(sum(scores) - 1) < 1e-5, "INVALID_SCORES")
    report.update(inference_executed=True, forward_ms=round(elapsed * 1000, 3))
    return scores, report

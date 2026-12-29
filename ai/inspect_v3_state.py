"""Offline structural check for the pinned, reviewed V3 checkpoint. No forward pass."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import sys
import time

if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify_v3_archive import BEST, require


# Kiểm hàm băm checkpoint trước khi giải mã cấu trúc trọng số.
def verified_bytes(path):
    with path.open("rb") as stream:
        data = stream.read((128 << 20) + 1)
    require(hashlib.sha256(data).hexdigest() == BEST, "BEST_SHA256")
    return data


def architecture(timm):
    model = timm.create_model("mobilenetv3_small_100", pretrained=False, num_classes=2)
    from torch import nn
    model.classifier = nn.Sequential(nn.Dropout(0.2), model.classifier)
    model.cpu().eval()
    require(tuple(model.classifier[1].weight.shape) == (2, 1024), "CLASSIFIER")
    parts = {key: sum(p.numel() for p in model.get_submodule(key).parameters())
             for key in ("blocks.5", "conv_head", "classifier")}
    require(parts["blocks.5"] + parts["classifier"] == 58498, "STAGE_COUNT")
    return model, parts


# So khóa và kích thước tensor với kiến trúc dự kiến trước khi nạp.
def select_state(obj, reference, tensor_type):
    require(isinstance(obj, dict), "CHECKPOINT_TYPE")
    choices = [("", obj)] + [(key, value) for key, value in obj.items()
                              if isinstance(key, str) and isinstance(value, dict)]
    matches = [(key, state) for key, state in choices if state.keys() == reference.keys()]
    require(len(matches) == 1, "MISSING_UNEXPECTED_OR_AMBIGUOUS_KEYS")
    key, state = matches[0]
    for name, target in reference.items():
        value = state[name]
        require(isinstance(value, tensor_type) and value.shape == target.shape and
                value.dtype == target.dtype, "TENSOR_SPEC")
        require(value.isfinite().all().item(), "NONFINITE")
    return key, state


# Chỉ nạp trạng thái phù hợp với mô hình gốc để tái lập thí nghiệm.
def load_model(path=None):
    data = verified_bytes(path) if path is not None else None
    os.environ.update(HF_HUB_OFFLINE="1", CUDA_VISIBLE_DEVICES="",
                      TORCH_FORCE_WEIGHTS_ONLY_LOAD="1")
    import torch
    import timm
    torch.set_num_threads(2)
    start = time.perf_counter()
    model, parts = architecture(timm)
    result = dict(parts=parts, state_entries=len(model.state_dict()), loaded=False,
                  inference_executed=False, app_activation_allowed=False)
    if data is not None:
        obj = torch.load(io.BytesIO(data), map_location="cpu", weights_only=True)
        cfg = obj["signature"]["config"]
        require(obj["epoch"] == 3 and cfg["class_order"] == ["Tinea Corporis", "Psoriasis"]
                and cfg["architecture"] == "timm:mobilenetv3_small_100"
                and cfg["head_dropout"] == 0.2 and cfg["app_activation_allowed"] is False
                and cfg["preprocessing"] == "exif-rgb-bicubic-contain-pad224-imagenet-timm-v2",
                "INVALID_SIGNATURE")
        key, state = select_state(obj, model.state_dict(), torch.Tensor)
        report = model.load_state_dict(state, strict=True)
        require(not report.missing_keys and not report.unexpected_keys, "STATE_MISMATCH")
        result.update(loaded=True, sha256=BEST, state_key=key,
                      create_and_load_ms=round((time.perf_counter() - start) * 1000, 2))
    return model, result


def inspect(path=None):
    return load_model(path)[1]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--checkpoint", type=Path)
    args = parser.parse_args()
    print(json.dumps(inspect(args.checkpoint)))

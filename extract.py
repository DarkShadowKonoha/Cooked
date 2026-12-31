"""Isolated import worker. Only the edited recipe is committed by the UI."""
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile
from urllib.parse import urljoin, urlsplit

import requests
from PIL import Image, ImageOps
from yt_dlp import YoutubeDL
from yt_dlp.utils import DownloadError

from recipe import ACTION, YIELD_RANGE, canonical, parse

ROOT = Path(__file__).resolve().parent
MODELS = Path(sys.executable).parent / ".models" if getattr(sys, "frozen", False) else ROOT / ".models"
LIMIT = 250 * 1024 * 1024


def progress(message):
    if (__name__ == "__main__" or getattr(sys, "frozen", False)) and sys.stdout:
        print(message.replace("…", "..."), flush=True)


def photo(source, dest):
    with Image.open(source) as img:
        if img.width * img.height > 40_000_000:
            raise ValueError("Use a photo smaller than 40 megapixels.")
        img = ImageOps.exif_transpose(img)
        img.thumbnail((1280, 1280))
        img.convert("RGB").save(dest, quality=87)


def thumbnail(url, folder):
    if not url or urlsplit(url).scheme != "https":
        return ""
    try:
        with requests.get(url, stream=True, timeout=8) as r, tempfile.SpooledTemporaryFile() as f:
            r.raise_for_status()
            for block in r.iter_content(65536):
                f.write(block)
                if f.tell() > 8_000_000:
                    return ""
            dest = folder / "cover.jpg"
            photo(f, dest)
            return str(dest)
    except (OSError, ValueError, Image.DecompressionBombError):
        return ""


def stamp(seconds):
    minutes, secs = divmod(int(seconds), 60)
    return f"[{minutes:02}:{secs:02}]"


def captions(info):
    for field in ("subtitles", "automatic_captions"):
        tracks = info.get(field) or {}
        for lang in dict.fromkeys([info.get("language"), "en", "en-orig", *tracks]):
            track = next((s for s in tracks.get(lang, []) if s["ext"] == "json3"), None)
            if not track:
                continue
            try:
                data = requests.get(track["url"], timeout=10).json()
                lines = []
                for event in data["events"]:
                    words = "".join(seg.get("utf8", "") for seg in event.get("segs", [])).strip()
                    if words:
                        lines.append(stamp(event["tStartMs"]/1000) + " " + words)
                if lines:
                    return "\n".join(lines)
            except (requests.RequestException, ValueError, KeyError):
                pass
            break
    return ""


def analyze(path, folder, transcribe):
    import av
    import numpy as np
    from rapidocr_onnxruntime import RapidOCR

    if path.stat().st_size > LIMIT:
        raise ValueError("Choose a clip under 250 MB.")
    with av.open(str(path), options={"protocol_whitelist": "file"}) as media:
        duration = (media.duration or 0) / av.time_base
        if duration > 1200:
            raise ValueError("Choose a clip up to 20 minutes.")
        audio = bool(media.streams.audio)
        video = bool(media.streams.video)
    evidence, frames = [], []
    if transcribe and audio:
        progress("Transcribing speech on this PC…")
        os.environ["HF_HOME"] = str(MODELS / "hf")
        os.environ["HF_HUB_DISABLE_XET"] = "1"
        os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"
        from faster_whisper import WhisperModel
        model = WhisperModel("tiny", device="cpu", compute_type="int8", download_root=str(MODELS / "whisper"))
        segments, _ = model.transcribe(str(path), beam_size=2, vad_filter=True)
        evidence.extend(stamp(s.start) + " " + s.text.strip() for s in segments)
        del model
    if video and duration:
        progress("Reading on-screen text…")
        ocr = RapidOCR(intra_op_num_threads=3, inter_op_num_threads=1)
        seen = set()
        with av.open(str(path), options={"protocol_whitelist": "file"}) as media:
            stream = media.streams.video[0]
            count = min(36, max(3, int(duration/2)))
            for i in range(count):
                target = duration * (i + 0.5) / count
                media.seek(int(target / stream.time_base), stream=stream)
                frame = next((f for f in media.decode(stream) if f.time >= target), None)
                if frame is None:
                    continue
                image = frame.to_image()
                image.thumbnail((800, 800))
                if not frames:
                    dest = folder / "preview.jpg"
                    image.save(dest, quality=86)
                    frames.append(str(dest))
                results, _ = ocr(np.array(image)[:, :, ::-1].copy())
                for _, line, score in results or []:
                    key = line.casefold().strip()
                    if score >= 0.78 and key not in seen:
                        evidence.append(stamp(target) + " " + line)
                        seen.add(key)
    return "\n".join(evidence), frames


def resolve_share(link):
    """Follow only Instagram share redirects, validating each target before requesting it."""
    for _ in range(3):
        if not link.startswith("https://www.instagram.com/share/"):
            return link
        progress("Opening Instagram share link…")
        with requests.get(link, allow_redirects=False, stream=True, timeout=10) as response:
            if not response.is_redirect:
                break
            target = urljoin(link, response.headers["Location"])
        try:
            link = canonical(target)
        except ValueError:
            break
        if not link.startswith("https://www.instagram.com/"):
            break
    raise ValueError("Instagram could not open this share link. Copy the direct Reel or post link, or paste the caption.")


def acquire(link, folder, deep=False, local=""):
    info, transcript, frames = {}, "", []
    warning, cover = "", ""
    if local:
        transcript, frames = analyze(Path(local), folder, True)
        cover = frames[-1] if frames else ""
    else:
        link = canonical(link)
        progress("Reading the video description…")
        opts = dict(quiet=True, no_warnings=True, noprogress=True, noplaylist=True, cachedir=False,
                    retries=1, extractor_retries=1, socket_timeout=12, max_filesize=LIMIT,
                    outtmpl=str(folder / "clip.%(ext)s"), format="best[height<=720]/best",
                    js_runtimes={"node": {}} if shutil.which("node") else {"deno": {}})
        try:
            link = resolve_share(link)
            with YoutubeDL(opts) as ydl:
                info = ydl.extract_info(link, download=False)
                if info.get("entries") is not None:
                    raise ValueError("Select one video, or paste the caption below.")
                cover = thumbnail(info.get("thumbnail"), folder)
                progress("Checking captions…")
                transcript = captions(info)
                if deep:
                    if (info.get("duration") or 0) > 1200:
                        raise ValueError("Choose a video up to 20 minutes.")
                    progress("Fetching a temporary clip…")
                    ydl.process_info(info)
                    path = next(folder.glob("clip.*"), None)
                    if not path or path.suffix == ".part":
                        raise ValueError("The clip was unavailable or over 250 MB.")
                    extra, frames = analyze(path, folder, not transcript)
                    transcript += "\n" + extra
                    path.unlink(missing_ok=True)
        except (DownloadError, ValueError, OSError) as exc:
            warning = str(exc) if isinstance(exc, ValueError) else (
                "Instagram did not return public media. Paste the caption or choose a local video."
                if "instagram.com" in link else "YouTube could not provide this clip. Check the link or paste the recipe text.")
    title = re.split(r"\s+(?:#|\||- )", info.get("title") or "")[0].strip()
    description = info.get("description") or ""
    if re.match(r"^(?:video|reel|post) by ", title, re.I) and description.strip():
        title = re.split(r"[.!?\n]", description.strip())[0][:100]
    draft = parse(description)
    # Subtitle text remains available even if the description has complete directions.
    if transcript:
        plain = re.sub(r"(?m)^\[\d+:\d+\]\s*", "", transcript)
        spoken = parse(plain)
        if not draft["ingredients"] and not draft["steps"]:
            draft = spoken
        else:
            draft["servings"] = draft["servings"] or spoken["servings"]
        if not draft["steps"]:
            sentences = re.split(r"(?<=[.!?])\s+", " ".join(plain.split()))
            draft["steps"] = spoken["steps"] or "\n".join(s for s in sentences if ACTION.match(s))
        if not draft["ingredients"]:
            draft["ingredients"] = spoken["ingredients"]
        if draft.get("components"):
            # Attach unassigned subtitle content once; never assume it belongs to the last component.
            for field in ("ingredients", "steps"):
                if draft[field] and not any(part[field] for part in draft["components"]):
                    draft["components"].append(dict(name="General method" if field == "steps" else "Other ingredients",
                                                    ingredients=draft[field] if field=="ingredients" else "",
                                                    steps=draft[field] if field=="steps" else ""))
    evidence = (description + "\n\n" + transcript).strip()
    if not draft["servings"] and (yield_match := YIELD_RANGE.search(evidence)):
        warning += f" The source says “{yield_match[0]}”. Choose a base yield before scaling by serving."
    if not warning and (not draft["ingredients"] or not draft["steps"]):
        warning = "This draft is missing ingredients or steps. Check the source text or add the missing details manually."
    return dict(**draft, title=title, source=link, creator=info.get("uploader") or "",
                evidence=evidence, cover=cover,
                frames=frames, warning=warning)


def run_worker(folder):
    args = json.loads((folder / "input.json").read_text(encoding="utf8"))
    try:
        result = acquire(folder=folder, **args)
    except Exception as exc:
        result = {"warning": f"Could not finish analysis ({type(exc).__name__}). Paste the recipe or try again."}
    (folder / "result.json").write_text(json.dumps(result), encoding="utf8")


if __name__ == "__main__":
    run_worker(Path(sys.argv[1]))

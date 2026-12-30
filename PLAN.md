# Cooked · Windows app plan

**Implementation status** · The first Windows build includes imports, on-device speech recognition and OCR, editable drafts, photos, a searchable library and portion controls. The [README](README.md) covers the tested features and current limitations. The sections below describe the target design, including work still planned.

## Product

Paste a YouTube video, Short, Instagram Reel or video post. Review a recipe alongside evidence from the video, save it to a private library, then adjust servings while cooking. The first release targets a single user on Windows x64. Saved recipes, images and serving controls work offline.

## Stack decision

| Candidate | Fit for Cooked | Decision |
| --- | --- | --- |
| Python 3.12 + PySide6 and Qt Quick | Direct access to video extraction, speech recognition, image processing and SQLite. QML supports a custom desktop layout. Native packages and models increase download size. | Use for v1. Run expensive work in a separate process. |
| Rust + Tauri | A good desktop shell with WebView2. Reusing the planned Python analysis libraries would add a worker integration, a second language and another build toolchain. | Revisit only if profiling identifies a specific bottleneck. |
| Blood | Native Windows support and a UI package. The project's Windows notes report that desktop tests still need a rerun after compiler changes. We'd need to validate packaging and media and model integrations up front. | Defer for this release. |

References for the decision include [Qt deployment](https://doc.qt.io/qtforpython-6/deployment/deployment-PyInstaller.html), [Tauri WebView2](https://v2.tauri.app/reference/webview-versions/), [Blood](https://github.com/anomalyco/blood) and [Blood Windows test status](https://github.com/anomalyco/blood/blob/dev/docs/windows-bootstrap.md).

## What the user sees

* **Library** opens with search, a prominent **Import video** action, and filters for favorites, tags and cooking time. Photo cards show the dish, title, time when known and servings. The empty library offers a link field and manual entry. An import can run while the user browses.
* **Import** accepts one link at a time. Show the creator, thumbnail and progress through fetching, transcription, on-screen text and recipe assembly. Include cancel, retry, and a way to supply a local clip or paste the recipe text if a link fails.
* **Review** pairs editable fields with the source excerpt or timestamp for the selected item. Flag missing quantities, conflicting measurements and uncertain steps. Let users reorder steps, choose images, correct the yield, save an incomplete draft, or confirm the recipe. Detect duplicates before downloading and offer to open the saved copy.
* **Recipe** leads with the finished dish, title, creator and source link. Show prep, cook and total time, servings, equipment and notes where available. Keep the serving control and illustrated ingredient checklist beside numbered steps. Include favorites, edit, reset servings and a large-type cooking view. Stack the columns on narrow windows.
* **Settings** covers model downloads, storage use, backup and restore, and optional cloud analysis.

Use a warm ivory background, charcoal text, deep olive controls and a small amount of paprika orange. Pair a serif dish title with Segoe UI controls. Let food photos carry most of the color. Use consistent crops, generous spacing, keyboard navigation, visible focus and text labels for warnings. Check at 100%, 150% and 200% display scaling.

## From link to recipe

1. Accept HTTPS links on recognized YouTube and Instagram hosts. Normalize share URLs to platform and video ID, strip tracking parameters and disable playlists. Run a short feasibility test with public examples from each platform before committing to the full UI. A platform may restrict a post, require login or change how it serves media. Explain the failure and preserve the URL for a manual import.
2. Use [yt-dlp](https://github.com/yt-dlp/yt-dlp) for accessible metadata, descriptions, captions and temporary media. Include the matching EJS component and a private Deno runtime for YouTube. Use app-local FFmpeg for audio and frame extraction. Cap download size and duration, show progress, and clean up temporary files on success, cancellation and interrupted startup. Keep helper versions pinned and independently updatable.
3. Start with description text, captions and subtitle timing. Use [faster-whisper](https://github.com/SYSTRAN/faster-whisper) on CPU with 8-bit inference for missing speech, then run local OCR on sampled frames for ingredient overlays, timers and temperatures. Benchmark a small multilingual speech model and a lightweight ONNX OCR engine on this PC. Show download sizes before fetching models. Cache models per user.
4. Keep each excerpt with its source type and time range. Parse quantities, units, yields, durations and temperatures using deterministic rules. For free-form narration, evaluate a small quantized instruction model via llama.cpp against hand-checked recipes. Require structured output with references to excerpts. Validate numbers and units against those excerpts, keep conflicting claims for review, and leave unsupported fields blank. If the model is unavailable, offer parsed lists and editable transcript excerpts. A silent demonstration without text may require manual annotations.
5. Default to on-device analysis. When the user selects **Analyze with cloud**, preview the exact text and optional frames to send, name the provider and request confirmation for that import. Use the same validation and review screen. Keep credentials in Windows Credential Manager. A failed local job never triggers an automatic upload. Select the provider and evaluate cost during the cloud milestone.
6. For the dish, rank clear frames from the opening and plating scenes and let the user pick or crop one. For each ingredient, prefer a relevant frame near its mention, then a matching photo from a curated, licensed local catalog with attribution. Allow photo replacement and reuse across recipes. Use a labeled placeholder for uncertain matches. Store the selected pictures and small thumbnails locally.

## Recipe data and servings

Use SQLite under %LOCALAPPDATA%\Cooked with versioned migrations. Keep photos in a managed media folder and reference them by ID. Store recipes, source IDs and URLs, author, original yield, times, ordered ingredient groups, steps, equipment, evidence, notes, tags, favorites and photo credits. Keep raw ingredient wording alongside exact rational amounts, ranges, units, preparation notes and scaling rules. Link ingredient mentions in instructions to the same amounts.

Calculate each display quantity from the original amount × requested servings ÷ original servings. Changing 4 to 6 servings turns 1½ cups into 2¼ cups and 2–3 cloves into 3–4½ cloves. Preserve “to taste”, “as needed”, temperatures and times. Flag fractional whole items and allow per-ingredient overrides. If yield is unknown, offer ½×, 1× and 2× until the user supplies a base yield. Reset restores the source measurements. Keep the preferred serving count separate from the original.

The UI owns database writes. A worker process returns progress and a draft through a structured local channel. Stage media before committing the recipe, recover orphaned files after an interruption and keep shared photos until their final reference is removed. Back up the database and photos together. Validate a restore before replacing the library.

## Build order and release checks

| Phase | Deliverable | Acceptance check |
| --- | --- | --- |
| 1. Feasibility | Test public long-form, short-form and Reel links plus captionless and text-only clips. Measure time, peak RAM and model size. | Record platform access, missing fields and wrong quantities against manually reviewed references. Choose the local model based on results. |
| 2. Library | Qt Quick screens, persistent storage, manual editing, photos and scaling. | Save, restart, search and reopen offline. Scale up and back exactly. Test ranges, fractions, missing yields and fixed amounts. |
| 3. Local import | Background extraction, review, frame selection and fallback inputs. | Complete an import from each accessible platform. Test conflicting amounts, duplicates, cancellation, interrupted downloads and restricted posts. Verify every extracted measurement has evidence. |
| 4. Optional cloud | Per-import consent, preview and provider adapter. | Verify local analysis sends no content to a model service. Test declined consent, timeouts and invalid responses. |
| 5. Windows release | Package with PyInstaller in standalone mode and a per-user installer. Include helper binaries and attribution. | Test on clean Windows x64 without development tools. Verify high DPI, offline use, backup and restore, and upgrade with an existing library. |

## Development environment

The project uses Python 3.12 with a locked uv environment. See the [README](README.md) for the setup, build and verification commands.

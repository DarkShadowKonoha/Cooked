# Cooked

Cooked is a Windows desktop recipe library. Paste a YouTube or Instagram link, review the ingredients and method against the original caption, and save a recipe you can scale while cooking.

## Plan, shop and cook

1. **Plan meals.** Choose **Meal plan** and add any number of recipes to a day. Set servings for each meal. You can also change portions in an open recipe and use **Plan meal**. Each entry remembers its own yield.
2. **Shop this week.** Build a grocery list from the selected week, or select **+ Groceries** on one recipe. Cooked adds matching quantities and keeps different units separate. Check off items, add extras and use **Copy remaining** to take the list to another device. Re-adding the same meal updates its contribution. Remove it from the list separately if your plans change.
3. **Start cooking.** Open a recipe and follow the steps with the arrow keys or the on-screen buttons. Check off ingredients as you prepare them. Start a suggested countdown or choose a number of minutes. The timer follows you between steps. Exiting cooking mode stops it.

The plan, grocery list and purchases are stored locally alongside the recipes. Ingredient checks and timers last for the current cooking session.

## Import a recipe

1. Choose **Import video** and paste a public YouTube video, Short, Instagram Reel or post link. The default import reads the description, available captions and cover photo.
2. For a clip with ingredient overlays or missing captions, enable local analysis. Cooked samples up to 36 frames, reads on-screen text and transcribes audio when captions are unavailable. A local video works too. The analysis limit is 20 minutes and 250 MB.
3. Compare the draft with **Source text**. Edit the dish name, creator, yield, time, ingredients, steps and notes. Put each ingredient and each step on its own line. The video cover is added automatically when available.
4. Save the recipe. Search by dish, ingredient, creator or notes, mark favorites, and check off ingredients while cooking.

If Instagram withholds the media, keep the link in the review screen, paste the caption into **Source text** and select **Extract from text**. Use separate *Ingredients* and *Method* headings for best results. You can also choose **Local video** or write the recipe manually. Reopening an imported link takes you to the saved recipe.

### Optional Gemini review

Local extraction is the default. **Improve draft** is a separate text review that you can skip. It works on a new import or an existing recipe in Edit.

1. Use **Improve draft** beside **Source text**. Enter the key in the masked control and choose **Save key**. Create a dedicated key restricted to the Gemini API in [Google AI Studio](https://aistudio.google.com/apikey). Keep the key out of chats, recipe fields and project files.
2. Read the preview. It starts with each recipe part, its ingredients and directions, followed by the source text. Remove personal details and links you want to keep private. Preview edits change only the request.
3. **Send to Gemini** sends that text with recipe instructions and a response format to Google's Gemini 3.1 Flash-Lite API. Each request needs this explicit action. Cooked sends no video, photos, library database or other recipes. Source text itself can include links and names. Check [Google's data terms](https://ai.google.dev/gemini-api/terms) and [pricing](https://ai.google.dev/gemini-api/docs/pricing).
4. Check each suggested change against the quoted source. Select the ones you want, then **Apply selected**. If Gemini finds nothing, Cooked says so. If all proposed edits fail validation, Cooked shows a separate message. Cooked checks that quotes appear in the text and filters unsupported numbers. An authentic quote can still be misinterpreted. If a quantity is absent from the source, check the video and fill it in yourself. **Discard** leaves the draft alone. **Save recipe** is still required.

**Key storage.** By default Cooked saves your key in Windows Credential Manager for your account on this PC. Enter it once via **Improve draft**. Choose **Manage key → Forget key** to remove that credential. Revoke a key at Google AI Studio to disable it at Google.

**Optional local file.** Press **Win + R**, type `notepad "%LOCALAPPDATA%\Cooked\.env"` and press Enter. On the first line, type `GEMINI_API_KEY=` and paste your key immediately after the equals sign. Save as UTF-8. Keep it outside the repository. This file stores plaintext. Exclude it from backups and sharing. The app rereads it on review. A filled entry takes precedence over Credential Manager. To return to the saved Windows credential, clear the value after the equals sign and reopen **Improve draft**. The app ignores project environment files.

A separate process retrieves the key for a confirmed review and authenticates through the `x-goog-api-key` header over certificate-verified HTTPS to `generativelanguage.googleapis.com`. It rejects redirects and suppresses raw server errors. The key stays out of recipe storage, command arguments, review previews and logs.

The repository ignores environment and common key files. Enable the included local Git checks in a new checkout with `git config --local core.hooksPath .githooks`. They reject environment files and common key signatures on commit and push. Offline tests use generated dummy values and a mocked connection.

### Recipe parts

Use **+ Add part** to give a dough, filling, topping or sauce its own ingredient list and method. Leave the name blank for a single-part recipe. For a step that combines the parts, add **Assembly** and fill in only the method.

When importing text, use headings like the ones below. Cooked matches repeated part names and keeps the headings out of the shopping list.

```text
For the dough
1 cup flour
2 tbsp butter
Method
Rub the butter into the flour.

For the filling
1 cup chopped apples
1 tsp cinnamon
Method
Toss the apples with cinnamon.
```

Scaling changes the amounts in every part. Cooking mode shows the part name above its steps. Older recipes open with their original details and any recognized section labels.

### Portions

Set the original yield when reviewing the recipe. Changing a recipe from four to six servings turns `1½ cups | 190g flour` into `2 1/4 cups | 285g flour`. Cooked scales leading amounts and ranges from the saved original. It preserves unmeasured ingredients, cooking times, temperatures and the wording of method steps. Use **Reset** to restore the base portions. With an unknown yield, the control scales whole batches. A range such as 3–4 people needs a single base value for per-serving scaling.

## Run from source on Windows x64

Install [uv](https://docs.astral.sh/uv/) and open PowerShell in the project directory. The following commands keep the Python runtime, environment and package cache inside the project.

```powershell
$env:UV_PYTHON_INSTALL_DIR = "$PWD\.uv-python"
$env:UV_CACHE_DIR = "$PWD\.uv-cache"
uv python install 3.12 --no-bin --no-registry
uv sync --locked --extra analysis --python 3.12
.\.venv\Scripts\python.exe main.py
```

The `analysis` extra installs the speech, video decoding and OCR libraries. For description and caption imports only, use `uv sync --locked --python 3.12`. Some YouTube links require a supported JavaScript runtime. The importer checks for Node.js and falls back to Deno. See the [yt-dlp runtime guide](https://github.com/yt-dlp/yt-dlp/wiki/EJS).

### Build the Windows app

Run `.\build.ps1` from PowerShell in the project directory. The script syncs the locked dependencies, including analysis support, and builds a PyInstaller folder. Launch **dist\Cooked\Cooked.exe**. Keep the whole Cooked folder together. Rebuilding replaces that output directory.

## Storage and network use

* Recipes, edits, source excerpts and photos live in `%LOCALAPPDATA%\Cooked`. Close Cooked and back up the recipe database and photos folder only. Exclude the optional local .env file.
* Online imports contact the video platform and media hosts. Speech recognition and optical character recognition run locally. The first transcription may download the multilingual Whisper tiny model (about 75 MB). Its cache lives in `.models` beside the source or executable. Keep the application in a writable directory.
* Recipe parsing uses English headings, quantities and cooking verbs. Narration without a written recipe, mixed languages and fast-changing overlays can leave gaps. Review quantities, yields and steps before saving.
* This version supports a local library. Gemini review requires an explicit request for each draft.

## Verify the build

```powershell
.\.venv\Scripts\python.exe -m unittest -v
.\.venv\Scripts\python.exe probe.py
.\.venv\Scripts\python.exe probe.py --deep
```

The offline tests exercise the Qt interface with temporary libraries, including review, saving, reopening, pictures, portion scaling, duplicate links and restricted imports. The live probes contact public links and discard temporary media. The deep probe also samples the Short and Reel. Results depend on platform availability and the creator's current description.

| Live sample | Ingredients | Steps | Yield | Automatic preview from deep analysis |
| --- | ---: | ---: | --- | ---: |
| YouTube pancake video | 8 | 7 | 3–4 people, flagged for review | — |
| YouTube banana pancake Short | 13 | 4 | 2 | 1 |
| Instagram ginger glazed chicken Reel | 9 | 5 | 2 | 1 |
| Two additional Instagram Reels | — | — | Public media unavailable, link retained for manual entry | — |

The sample measures extraction on these five links. See [probe.py](probe.py) for the source URLs and assertions.

## Project layout

| File | Responsibility |
| --- | --- |
| [Main.qml](Main.qml) | Library, import dialog, review editor and cooking view |
| [main.py](main.py) | Qt application, background process management, SQLite and automatic covers |
| [extract.py](extract.py) | Platform metadata, captions, stills, speech and OCR |
| [recipe.py](recipe.py) | Link normalization, text parsing and fraction arithmetic |
| [test_cooked.py](test_cooked.py) | Offline unit and desktop tests |
| [PLAN.md](PLAN.md) | Design decisions and future milestones |

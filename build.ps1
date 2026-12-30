$ErrorActionPreference = "Stop"
Set-Location -LiteralPath $PSScriptRoot
$env:UV_PYTHON_INSTALL_DIR = "$PSScriptRoot\.uv-python"
$env:UV_CACHE_DIR = "$PSScriptRoot\.uv-cache"
$env:PYINSTALLER_CONFIG_DIR = "$PSScriptRoot\build\cache"
uv sync --locked --extra analysis
if ($LASTEXITCODE) { exit $LASTEXITCODE }
.\.venv\Scripts\python.exe -m PyInstaller --noconfirm --windowed --onedir --name Cooked --specpath build --add-data "$PSScriptRoot\Main.qml;." --collect-data rapidocr_onnxruntime --collect-data faster_whisper --collect-all yt_dlp_ejs --collect-data yt_dlp main.py
exit $LASTEXITCODE

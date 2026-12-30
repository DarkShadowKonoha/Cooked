import json
from fractions import Fraction
from pathlib import Path
import shutil
import sqlite3
import sys
import tempfile
from uuid import uuid4

from PySide6.QtCore import QObject, Signal, Slot, QProcess, QUrl, QStandardPaths
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine

from extract import photo
from recipe import canonical, parse, scale

ROOT = Path(__file__).resolve().parent


class Library(QObject):
    changed = Signal()
    progress = Signal(str)
    reviewed = Signal("QVariantMap")
    problem = Signal(str)

    def __init__(self, folder):
        super().__init__()
        self.folder = folder
        folder.mkdir(exist_ok=True, parents=True)
        self.media = folder / "photos"
        self.media.mkdir(exist_ok=True)
        self.db = sqlite3.connect(folder / "recipes.db")
        self.db.execute("CREATE TABLE IF NOT EXISTS recipes (id TEXT PRIMARY KEY, data TEXT)")
        self.worker = QProcess(self)
        self.worker.readyReadStandardOutput.connect(self.read_progress)
        self.worker.finished.connect(self.finish)
        self.worker.setWorkingDirectory(str(folder))
        self.worker.setStandardErrorFile(QProcess.nullDevice())
        self.temp = None
        self.cancelled = False

    @Slot(result="QVariantList")
    def recipes(self):
        return [json.loads(row[0]) for row in self.db.execute("SELECT data FROM recipes ORDER BY rowid DESC")]

    @Slot(str, result="QVariantMap")
    def parseText(self, text):
        return parse(text)

    @Slot(str, int, int, result="QVariantList")
    def portions(self, text, target, base):
        return [scale(line, Fraction(target, base)) for line in text.splitlines() if line.strip()]

    @Slot(str, result=str)
    def normalize(self, link):
        try:
            return canonical(link)
        except ValueError as error:
            self.problem.emit(str(error))
            return ""

    @Slot(str, bool, str)
    def start(self, link, deep, local):
        if self.worker.state() != QProcess.NotRunning:
            return
        self.cleanup()
        self.temp = tempfile.TemporaryDirectory(dir=self.folder, prefix="import-")
        folder = Path(self.temp.name)
        self.cancelled = False
        args = dict(link=link, deep=deep, local=QUrl(local).toLocalFile())
        (folder / "input.json").write_text(json.dumps(args), encoding="utf8")
        args = ["--worker", str(folder)] if getattr(sys, "frozen", False) else [str(ROOT / "extract.py"), str(folder)]
        self.worker.start(sys.executable, args)
        if not self.worker.waitForStarted(1500):
            self.cleanup()
            self.problem.emit("Windows could not launch the import worker.")

    def read_progress(self):
        lines = bytes(self.worker.readAllStandardOutput()).decode(errors="replace").splitlines()
        if lines:
            self.progress.emit(lines[-1])

    def finish(self, code, status):
        if self.cancelled:
            self.cleanup()
            return
        try:
            folder = Path(self.temp.name)
            result = json.loads((folder / "result.json").read_text(encoding="utf8"))
            if result.get("cover"):
                result["cover"] = Path(result["cover"]).as_uri()
            result["frames"] = [Path(p).as_uri() for p in result.get("frames", [])]
            self.reviewed.emit(result)
        except (OSError, ValueError):
            self.problem.emit("The analysis stopped. Retry or paste the recipe text.")

    @Slot()
    def cancel(self):
        self.cancelled = True
        self.worker.kill()
        self.worker.waitForFinished(3000)
        self.cleanup()

    @Slot()
    def cleanup(self):
        if self.temp:
            self.temp.cleanup()
            self.temp = None

    def update(self, record):
        with self.db:
            self.db.execute("INSERT INTO recipes VALUES (?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data",
                            (record["id"], json.dumps(record)))

    @Slot("QVariantMap", result="QVariantMap")
    def save(self, record):
        uid = record.get("id") or uuid4().hex
        record["id"] = uid
        record.pop("frames", None)
        record.pop("warning", None)
        if record.get("source"):
            record["source"] = self.normalize(record["source"])
            if not record["source"]:
                return {}
        previous = self.db.execute("SELECT data FROM recipes WHERE id=?", (uid,)).fetchone()
        staged = Path(tempfile.mkdtemp(dir=self.media))
        try:
            refs = [record.get("cover", ""), *record.get("pictures", [])]
            saved = {}
            for url in filter(None, refs):
                if url not in saved:
                    name = f"{len(saved)}.jpg"
                    photo(QUrl(url).toLocalFile(), staged / name)
                    saved[url] = (staged / name).as_uri()
            record["cover"] = saved.get(refs[0], "")
            record["pictures"] = [saved.get(url, "") for url in refs[1:]]
            record["target"] = record.get("servings") or 1
            if previous:
                old = json.loads(previous[0])
                if old["servings"] == record["servings"]:
                    record["target"] = old.get("target", record["target"])
            self.update(record)
        except (OSError, ValueError, sqlite3.Error) as error:
            shutil.rmtree(staged, ignore_errors=True)
            self.problem.emit("Recipe could not be saved. Check the photos and disk space. " + str(error))
            return {}
        # Each save owns a new folder. Remove the previous one only after commit.
        if previous:
            self.release(old)
        self.changed.emit()
        self.cleanup()
        return record

    def release(self, row):
        for url in filter(None, [row.get("cover"), *row.get("pictures", [])]):
            directory = Path(QUrl(url).toLocalFile()).parent
            if directory.parent == self.media and directory.name.startswith("tmp") and directory.is_dir():
                shutil.rmtree(directory, ignore_errors=True)

    @Slot(str, str, int)
    def preference(self, uid, key, value):
        row = self.db.execute("SELECT data FROM recipes WHERE id=?", (uid,)).fetchone()
        if row and key in ("target", "favorite"):
            data = json.loads(row[0])
            data[key] = value
            self.update(data)
            self.changed.emit()

    @Slot(str)
    def remove(self, uid):
        with self.db:
            deleted = self.db.execute("DELETE FROM recipes WHERE id=? RETURNING data", (uid,)).fetchone()
        if deleted:
            self.release(json.loads(deleted[0]))
        self.changed.emit()


def main():
    app = QGuiApplication(sys.argv)
    app.setApplicationName("Cooked")
    folder = Path(QStandardPaths.writableLocation(QStandardPaths.GenericDataLocation)) / "Cooked"
    library = Library(folder)
    app.aboutToQuit.connect(library.cancel)
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("library", library)
    engine.load(ROOT / "Main.qml")
    if not engine.rootObjects():
        return 1
    return app.exec()


if __name__ == "__main__":
    if sys.argv[1:2] == ["--worker"]:
        from extract import run_worker
        run_worker(Path(sys.argv[2]))
    else:
        sys.exit(main())

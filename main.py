import json
from datetime import date, timedelta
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
from gemini import preview, request_body, ReviewError
from vault import WindowsVault, VaultError, local_key
from recipe import canonical, grocery_items, parse, scale, group_recipe, sections_for

ROOT = Path(__file__).resolve().parent


class Library(QObject):
    suggestionsReady = Signal("QVariantMap")
    kitchenChanged = Signal()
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
        self.db.executescript("""
            CREATE TABLE IF NOT EXISTS meals (
                id TEXT PRIMARY KEY, day TEXT, recipe TEXT, portions INTEGER
            );
            CREATE TABLE IF NOT EXISTS groceries (id TEXT PRIMARY KEY, data TEXT);
            CREATE TABLE IF NOT EXISTS purchased (item TEXT PRIMARY KEY);
        """)
        self.worker = QProcess(self)
        # A separate pipe avoids using the video importer's on-disk job files.
        self.assistant = QProcess(self)
        self.assistant.setWorkingDirectory(str(ROOT))
        self.assistant.setStandardErrorFile(QProcess.nullDevice())
        self.assistant.finished.connect(self.finishImprove)
        self.ignoreResult = False
        self.worker.readyReadStandardOutput.connect(self.read_progress)
        self.worker.finished.connect(self.finish)
        self.worker.setWorkingDirectory(str(folder))
        self.worker.setStandardErrorFile(QProcess.nullDevice())
        self.temp = None
        self.cancelled = False

    @Slot(result=str)
    def keyState(self):
        try:
            if local_key():
                return "file"
            return "saved" if WindowsVault().read(check_only=True) else "empty"
        except (OSError, VaultError):
            return "unavailable"

    @Slot(str, result=str)
    def storeKey(self, text):
        try:
            WindowsVault().save(text)
            return ""
        except VaultError as exc:
            return str(exc)
        except OSError:
            return "Windows Credential Manager is unavailable."

    @Slot(result=str)
    def forgetKey(self):
        try:
            WindowsVault().forget()
            return ""
        except (OSError, VaultError):
            return "Check the Cooked entry in Windows Credential Manager."

    @Slot("QVariantList", str, result=str)
    def reviewText(self, groups, evidence):
        return preview(groups, evidence)

    @Slot("QVariantList", str, result=str)
    def improve(self, groups, text):
        if self.assistant.state() != QProcess.NotRunning:
            return "A review is already running."
        try:
            request_body(text)
        except ReviewError as exc:
            return str(exc)
        self.ignoreResult = False
        self.assistant.readAllStandardOutput()
        args = [] if getattr(sys, "frozen", False) else [str(ROOT / "main.py")]
        self.assistant.start(sys.executable, args + ["--improve"])
        if not self.assistant.waitForStarted(2000):
            return "The review process could not start."
        payload = json.dumps(dict(parts=groups, text=text)).encode("utf8")
        self.assistant.write(payload)
        self.assistant.closeWriteChannel()
        return ""

    @Slot()
    def stopImprove(self):
        self.ignoreResult = True
        if self.assistant.state() != QProcess.NotRunning:
            self.assistant.kill()
            self.assistant.waitForFinished(2500)

    def finishImprove(self, code, status):
        data = bytes(self.assistant.readAllStandardOutput())
        if self.ignoreResult:
            return
        try:
            result = json.loads(data)
            if code or not isinstance(result, dict):
                raise ValueError
        except (ValueError, UnicodeError):
            result = {"error": "Review stopped. The original draft is intact."}
        self.suggestionsReady.emit(result)

    @Slot(result="QVariantList")
    def recipes(self):
        return [self.withSections(json.loads(row[0])) for row in self.db.execute("SELECT data FROM recipes ORDER BY rowid DESC")]

    @staticmethod
    def withSections(row):
        if not row.get("components"):
            row.update(group_recipe(sections_for(row)))
        return row

    @Slot(int, result="QVariantList")
    def week(self, offset):
        today = date.today()
        start = today + timedelta(days=offset * 7 - today.weekday())
        days = {}
        for index in range(7):
            day = start + timedelta(days=index)
            days[day.isoformat()] = dict(date=day.isoformat(), name=day.strftime("%A"),
                                         label=day.strftime("%d %b"), today=day == today, meals=[])
        query = """SELECT meals.id, day, portions, data FROM meals JOIN recipes ON recipes.id=meals.recipe
                   WHERE day BETWEEN ? AND ? ORDER BY meals.rowid"""
        for uid, day, count, data in self.db.execute(query, (min(days), max(days))):
            row = json.loads(data)
            days[day]["meals"].append(dict(id=uid, recipe=row["id"], title=row["title"],
                                           cover=row.get("cover", ""), count=count, serves=bool(row["servings"])))
        return list(days.values())

    @Slot(str, str, int)
    def planMeal(self, day, uid, count):
        with self.db:
            self.db.execute("""INSERT INTO meals SELECT ?,?,id,? FROM recipes WHERE id=?""",
                            (uuid4().hex, date.fromisoformat(day).isoformat(), max(1, count), uid))
        self.kitchenChanged.emit()

    @Slot(str)
    def unplan(self, uid):
        with self.db:
            self.db.execute("DELETE FROM meals WHERE id=?", (uid,))
        self.kitchenChanged.emit()

    @Slot(result="QVariantMap")
    def shopping(self):
        sources = [dict(json.loads(data), id=uid) for uid, data in
                   self.db.execute("SELECT id,data FROM groceries ORDER BY rowid")]
        checked = {row[0] for row in self.db.execute("SELECT item FROM purchased")}
        items = grocery_items(sources)
        for item in items:
            item["done"] = item["text"] in checked
        return dict(items=items, sources=sources)

    @Slot("QVariantList")
    def shopFor(self, selections):
        # Snapshot the chosen portions. Re-adding a recipe or planned meal replaces that entry.
        with self.db:
            for entry in selections:
                uid = entry["recipe"]
                found = self.db.execute("SELECT data FROM recipes WHERE id=?", (uid,)).fetchone()
                if not found:
                    continue
                row = json.loads(found[0])
                target = entry["count"]
                lines = self.portions(self.withSections(row)["ingredients"], target, row["servings"] or 1)
                if lines:
                    unit = "servings" if row["servings"] else "× batch"
                    self.putItems(entry.get("id") or uid, f"{row['title']} · {target} {unit}", lines)
            self.refreshChecks()
        self.kitchenChanged.emit()

    def putItems(self, uid, title, lines):
        data = json.dumps(dict(title=title, lines=lines, manual=title == "Extra"))
        self.db.execute("INSERT INTO groceries VALUES (?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data",
                        (uid, data))

    def refreshChecks(self):
        valid = {item["text"] for item in self.shopping()["items"]}
        self.db.executemany("DELETE FROM purchased WHERE item=?",
                            [(text,) for text, in self.db.execute("SELECT item FROM purchased") if text not in valid])

    @Slot(str)
    def extra(self, text):
        if text.strip():
            with self.db:
                self.putItems(uuid4().hex, "Extra", [text.strip()])
            self.kitchenChanged.emit()

    @Slot(str, bool)
    def tick(self, text, done):
        with self.db:
            if done:
                self.db.execute("INSERT OR IGNORE INTO purchased VALUES (?)", (text,))
            else:
                self.db.execute("DELETE FROM purchased WHERE item=?", (text,))
        self.kitchenChanged.emit()

    @Slot(str)
    def dropSource(self, uid):
        with self.db:
            if uid:
                self.db.execute("DELETE FROM groceries WHERE id=?", (uid,))
            else:
                self.db.execute("DELETE FROM groceries")
            self.refreshChecks()
        self.kitchenChanged.emit()

    @Slot(str)
    def copyText(self, text):
        QGuiApplication.clipboard().setText(text)

    @Slot()
    def ring(self):
        import winsound
        winsound.MessageBeep()
        window = QGuiApplication.focusWindow()
        if window:
            window.alert(4000)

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
        if "components" in record:
            parts = record.pop("components")
            record.update(group_recipe(parts))
        if record.get("source"):
            record["source"] = self.normalize(record["source"])
            if not record["source"]:
                return {}
        previous = self.db.execute("SELECT data FROM recipes WHERE id=?", (uid,)).fetchone()
        staged = Path(tempfile.mkdtemp(dir=self.media))
        try:
            if previous:
                # Preserve existing user photos even though attachment controls have retired.
                record["pictures"] = json.loads(previous[0]).get("pictures", [])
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
            self.db.execute("DELETE FROM meals WHERE recipe=?", (uid,))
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
    app.aboutToQuit.connect(library.stopImprove)
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("library", library)
    engine.load(ROOT / "Main.qml")
    if not engine.rootObjects():
        return 1
    return app.exec()


if __name__ == "__main__":
    if sys.argv[1:2] == ["--improve"]:
        from gemini import run
        sys.exit(run())
    elif sys.argv[1:2] == ["--worker"]:
        from extract import run_worker
        run_worker(Path(sys.argv[2]))
    else:
        sys.exit(main())

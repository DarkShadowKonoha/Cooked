import os
os.environ["QT_QPA_PLATFORM"] = "offscreen"
os.environ["QSG_RHI_BACKEND"] = "software"

from fractions import Fraction
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from contextlib import nullcontext
from types import SimpleNamespace

from PIL import Image
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine, QQmlExpression
from PySide6.QtCore import QUrl

from main import Library, ROOT
from extract import resolve_share
from recipe import canonical, parse, scale


class RecipeTests(unittest.TestCase):
    @patch("extract.requests.get")
    def test_share_redirect(self, get):
        link = canonical("https://www.instagram.com/share/AbC955x2z/?igsh=abc")
        self.assertEqual(link, "https://www.instagram.com/share/AbC955x2z")
        get.return_value = nullcontext(SimpleNamespace(is_redirect=True, headers={
            "Location": "/reel/Dh123456789/?igsh=abc"
        }))
        self.assertEqual(resolve_share(link), "https://www.instagram.com/reel/Dh123456789/")
        get.assert_called_once_with(link, allow_redirects=False, stream=True, timeout=10)

    @patch("extract.requests.get")
    def test_share_redirect_restrictions(self, get):
        for location in ("https://example.org/reel/abcdef/", "/accounts/login/", "http://instagram.com/p/abcdef/"):
            get.reset_mock()
            get.return_value = nullcontext(SimpleNamespace(is_redirect=True, headers={"Location": location}))
            with self.assertRaisesRegex(ValueError, "share link"):
                resolve_share(canonical("https://instagram.com/share/Abcdef123"))
            get.assert_called_once()
        with self.assertRaises(ValueError):
            canonical("https://instagram.com/share/abcdef/extra")

    def test_grouped_caption(self):
        data = parse("For the chicken:\n-2 thighs\n-Seasoning: paprika and salt\nFor the salad:\n-1 onion\n1. In a bowl, toss the chicken.\n2. Cook it.")
        self.assertEqual(data["ingredients"].splitlines(), ["2 thighs", "Seasoning: paprika and salt", "1 onion"])
        self.assertEqual(data["steps"].splitlines(), ["In a bowl, toss the chicken.", "Cook it."])

    def test_standalone_filling_label_and_shared_method(self):
        data = parse("Ingredients:\n30 g unsweetened Dutch process cocoa powder\nFor the filling\n1/2 cup hazelnut spread\nMethod:\n1. Roll the dough.\n2. Bake.")
        self.assertEqual(data["ingredients"].splitlines(),
                         ["30 g unsweetened Dutch process cocoa powder", "1/2 cup hazelnut spread"])
        self.assertEqual([g["name"] for g in data["components"]], ["","Filling","General method"])
        self.assertEqual(data["components"][2]["steps"], "Roll the dough.\nBake.")

    def test_component_heading_variants(self):
        data = parse("Ingredients (Dough)\n120g flour\nFilling ingredients:\n3 tbsp jam\n"
                     "Method for the dough:\nKnead.\nFilling method:\nStir well.")
        self.assertEqual([g["name"] for g in data["components"]], ["Dough", "Filling"])
        self.assertEqual(data["components"][0]["steps"], "Knead.")
        self.assertEqual(data["components"][1]["steps"], "Stir well.")
        self.assertEqual(data["ingredients"], "120g flour\n3 tbsp jam")

    def test_normalize(self):
        self.assertEqual(canonical("Try this for dinner! https://instagram.com/share/Example99/?igsh=abc\nEnjoy"),
                         "https://www.instagram.com/share/Example99")
        with self.assertRaises(ValueError):
            canonical("https://youtu.be/abcdefghijk https://youtu.be/abcdefghijx")
        for url in ("https://youtu.be/abcdefghijk?t=4", "https://youtube.com/shorts/abcdefghijk?si=1"):
            self.assertEqual(canonical(url), "https://www.youtube.com/watch?v=abcdefghijk")
        self.assertEqual(canonical("https://instagram.com/reel/abcdef/?igsh=1"), "https://www.instagram.com/reel/abcdef/")
        for url in ("file:///test", "https://youtube.com.example.com/watch?v=abcdefghijk", "https://youtube.com/playlist"):
            with self.assertRaises(ValueError):
                canonical(url)

    def test_portions(self):
        self.assertEqual(scale("1 cup yogurt + ½ cup milk", Fraction(2)), "2 cup yogurt + 1 cup milk")
        for text, result in [("1½ cups | 190g flour", "2 1/4 cups | 285g flour"),
                             ("2–3 eggs", "3–4 1/2 eggs"), ("1 1/3 tbsp", "2 tbsp"),
                             ("salt to taste", "salt to taste"), ("0.5 g ginger", "3/4 g ginger")]:
            self.assertEqual(scale(text, Fraction(3, 2)), result)
            self.assertEqual(scale(text, Fraction(1)), text)

    def test_caption(self):
        self.assertEqual(parse("This recipe makes enough for 3-4 people")["servings"], 0)
        data = parse("Ingredients for about 2 servings:\n* 2 bananas\n* 3–6 g cinnamon\nInstructions:\n1. Mix.\n2. Cook.\nNutrition facts:\n120 kcal")
        self.assertEqual(data, dict(servings=2, ingredients="2 bananas\n3–6 g cinnamon", steps="Mix.\nCook."))


class DesktopTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QGuiApplication.instance() or QGuiApplication([])

    def setUp(self):
        env = patch("main.local_key",return_value=None)
        self.mock_env = env.start()
        self.addCleanup(env.stop)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.library = Library(self.root)
        self.addCleanup(self.library.db.close)
        self.engine = QQmlApplicationEngine()
        self.engine.rootContext().setContextProperty("library", self.library)
        self.engine.load(ROOT / "Main.qml")
        self.window = self.engine.rootObjects()[0]
        self.addCleanup(self.window.close)

    def js(self, source):
        expr = QQmlExpression(self.engine.contextForObject(self.window), self.window, source)
        value, _ = expr.evaluate()
        if expr.hasError():
            self.fail(expr.error().toString())
        self.app.processEvents()
        return value

    def test_plan_to_shopping(self):
        self.js('review({title:"Soup", servings:2, ingredients:"1/2 cup stock\\n1 onion", steps:"Mix.\\nSimmer for 20 minutes."}); saveAction.clicked()')
        self.js("schedule(dish, weekDays[0], 4); schedule(dish, weekDays[2], 2); browse('plan')")
        self.assertEqual(self.js("meals.length"), 2)
        self.js("showWeek(1)")
        self.assertEqual(self.js("meals.length"), 0)
        self.js("showWeek(0); shopWeek()")
        self.assertEqual(self.js("page"), "shopping")
        self.assertEqual(self.js("remaining"), 2)
        self.assertEqual(self.js("cart.items[0].text"), "1 1/2 cup stock")
        self.js("library.tick(cart.items[0].text, true)")
        self.assertEqual(self.js("remaining"), 1)
        self.js("shopWeek()")
        self.assertEqual(self.js("remaining"), 1)
        other = Library(self.root)
        self.addCleanup(other.db.close)
        self.assertTrue(other.shopping()["items"][0]["done"])
        self.assertEqual(other.week(0)[0]["meals"][0]["count"], 4)
        self.js("library.dropSource(cart.sources[0].id)")
        self.assertEqual(self.js("cart.items[0].text"), "1/2 cup stock")
        self.assertEqual(self.js("remaining"), 2)
        self.js("library.remove(rows[0].id)")
        self.assertEqual(self.js("meals.length"), 0)
        self.assertEqual(self.js("remaining"), 2)
        self.library.dropSource("")
        self.assertEqual(self.js("remaining"), 0)

    def test_combining_ingredients(self):
        self.library.putItems("first", "Cake", ["1/2 cup flour", "1 tsp salt", "1–2 eggs"])
        self.library.putItems("second", "Bread", ["2 cups flour", "1 tbsp salt", "1 egg"])
        self.library.extra("Paper towels")
        self.assertEqual([i["text"] for i in self.library.shopping()["items"]],
                         ["2 1/2 cups flour", "1 tsp salt", "1–2 eggs", "1 tbsp salt", "1 egg", "Paper towels"])
        self.library.dropSource(self.library.shopping()["items"][-1]["extraIds"][0])
        self.assertEqual(len(self.library.shopping()["items"]), 5)

    def test_cooking(self):
        self.js('review({title:"Soup", servings:2, ingredients:"1 cup stock", steps:"Mix.\\nSimmer for 20 minutes."}); saveAction.clicked()')
        self.js("servings.value=4; toggleReady(0); beginCooking(); moveStep(1)")
        self.assertEqual(self.js("scaled[0]"), "2 cup stock")
        self.assertEqual(self.js("ready.length"), 1)
        self.assertEqual(self.js("durationIn(directions[stepIndex])"), 1200)
        self.assertEqual(self.js("durationIn('Rest for 1.5 hours')"), 5400)
        self.assertEqual(self.js("durationIn('Roast at 220 degrees')"), 0)
        self.js("startClock(45); moveStep(0)")
        self.assertEqual(self.js("clockStep"), 2)
        self.assertEqual(self.js("timeText(secondsLeft)"), "0:45")
        self.js("cooking.leave(); addDish()")
        self.assertEqual(self.js("secondsLeft"), 0)
        self.assertEqual(self.js("cart.items[0].text"), "2 cup stock")

    def test_component_roundtrip(self):
        caption = ("For the dough\n245 g all-purpose flour\n30 g unsweetened Dutch process cocoa powder\n"
                   "For the filling\n1/2 cup Nutella\nInstructions\nFor the dough:\nMix and chill.\n"
                   "For the filling:\nFreeze for 15 minutes.\nAssembly:\nWrap and bake.")
        self.js('review({title:"Filled cookies"})')
        self.js("loadParts(library.parseText("+repr(caption)+")); portion.value=2")
        self.assertEqual(self.js("otherParts.count"), 2)
        self.js("saveAction.clicked()")
        self.assertEqual(self.js("page"), "recipe")
        self.assertEqual(self.js("ingredientRows.length"), 3)
        self.assertEqual(self.js("scaled[1]"), "30 g unsweetened Dutch process cocoa powder")
        self.assertEqual(self.js("instructionRows[1].name"), "Filling")
        self.assertEqual(self.js("instructionRows[2].name"), "Assembly")
        self.js("servings.value=4; toggleReady(1); beginCooking(); moveStep(1)")
        self.assertEqual(self.js("scaled[2]"), "1 cup Nutella")
        self.assertEqual(self.js("directions[stepIndex]"), "Freeze for 15 minutes.")
        self.js("cooking.leave(); addDish()")
        self.assertEqual([i["text"] for i in self.library.shopping()["items"]],
                         ["490 g all-purpose flour","60 g unsweetened Dutch process cocoa powder","1 cup Nutella"])
        self.js("openDish(rows[0]); review(dish); appendPart()")
        self.js('otherParts.itemAt(2).populate({name:"Glaze",ingredients:"30 g sugar",steps:"Whisk."})')
        self.js("dropPart(1); saveAction.clicked()")
        other = Library(self.root)
        self.addCleanup(other.db.close)
        row = other.recipes()[0]
        self.assertEqual([part["name"] for part in row["components"]], ["Dough", "Assembly", "Glaze"])
        self.assertEqual(row["steps"], "Mix and chill.\nWrap and bake.\nWhisk.")

    def test_simple_and_legacy(self):
        self.library.update(dict(id="legacy",title="Cookies",servings=1,ingredients="245 g flour\nFor the filling\n1 cup jam",steps="Bake."))
        row = self.library.recipes()[0]
        self.assertEqual(row["components"][1]["name"], "Filling")
        self.assertEqual(row["ingredients"], "245 g flour\n1 cup jam")
        self.js("review(library.recipes()[0]); saveAction.clicked()")
        self.assertEqual(self.js("scaled.length"),2)
        self.js('review({title:"Soup"}); ingredients.text="2 cups stock"; method.text="Simmer."; saveAction.clicked()')
        self.assertEqual(self.js("ingredientRows.length"),1)
        self.assertEqual(self.js("scaled[0]"),"2 cups stock")

    def test_gemini_is_opt_in(self):
        with patch("main.WindowsVault") as vault, patch.object(self.library,"improve",return_value="") as review:
            vault.return_value.read.return_value = True
            self.js('review({title:"My pancakes", creator:"Private name", evidence:"Add 2 cups milk.", notes:"My secret notes", ingredients:"Milk", steps:"Combine."})')
            vault.assert_not_called()
            self.js('improveButton.clicked()')
            self.assertEqual(self.js("improveSheet.phase"), "confirm")
            self.assertNotIn("Private name", self.js("payload.text"))
            self.assertNotIn("My secret notes", self.js("payload.text"))
            self.assertIn("2 cups milk",self.js("payload.text"))
            review.assert_not_called()
            self.js('payload.text="Only this reviewed snippet"; improveSheet.send()')
            self.assertEqual(review.call_args.args[1], "Only this reviewed snippet")
            self.assertEqual(self.js("improveSheet.phase"), "sending")
            self.library.suggestionsReady.emit({"items":[
                dict(part=0, kind="quantity", text="2 cups milk", original="Milk", after="", quote="Add 2 cups milk"),
                dict(part=0, kind="step", text="Bake.", original="", after="Combine.", quote="Bake.")
            ]})
            self.assertEqual(self.js("improveSheet.phase"), "results")
            self.assertEqual(self.js("ingredients.text"), "Milk")
            self.js("improveSheet.selectChange(0); improveSheet.applyChanges()")
            self.assertEqual(self.js("ingredients.text"), "2 cups milk")
            self.assertEqual(self.js("method.text"), "Combine.")
            self.assertFalse(self.library.recipes())

    def test_local_file_key_needs_confirmation(self):
        self.mock_env.return_value = b"local-only"
        with patch.object(self.library, "improve", return_value="") as send:
            self.js('review({title:"Soup", ingredients:"Milk"}); improveButton.clicked()')
            self.assertEqual(self.js("improveSheet.keyStatus"),"file")
            self.assertEqual(self.js("improveSheet.phase"),"confirm")
            send.assert_not_called()
            self.js("improveSheet.send()")
            send.assert_called_once()
            self.library.suggestionsReady.emit({"items":[],"filtered":2})
            self.assertTrue(self.js("improveSheet.filteredAll"))
            self.assertEqual(self.js("ingredients.text"),"Milk")
            self.js("improveSheet.close()")

    def test_local_key_controls(self):
        with patch("main.WindowsVault") as vault, patch.object(self.library,"improve") as send:
            vault.return_value.read.return_value = None
            self.js('review({title:"Soup"}); improveButton.clicked()')
            self.assertEqual(self.js("improveSheet.phase"), "key")
            self.assertTrue(self.js("tokenEntry.echoMode === TextInput.Password"))
            self.js('tokenEntry.text="dummy"; improveSheet.storeKey()')
            self.assertEqual(self.js("tokenEntry.text"), "")
            send.assert_not_called()
            self.js("improveSheet.close()")

    def test_desktop(self):
        self.js('importer.open()')
        self.js('importer.close(); review({title:"Soup", evidence:"Serves 2\\nIngredients\\n1 cup stock\\nMethod\\nBoil."})')
        self.js('let data = library.parseText(original.text); ingredients.text=data.ingredients; method.text=data.steps; portion.value=data.servings')
        self.js('saveAction.clicked()')
        self.assertEqual(self.js("page"), "recipe")
        self.assertEqual(self.js("dish.steps"), "Boil.")
        self.js('servings.value=4; servings.valueModified()')
        self.assertEqual(self.js("servings.value"), 4)
        self.js("browse()")
        self.js('search.text="stock"')
        self.assertEqual(self.js("filtered.length"), 1)
        self.js("openDish(rows[0])")
        self.assertEqual(self.js("servings.value"), 4)
        self.js("review(dish)")
        self.js("browse()")

    def test_photos_and_restart(self):
        picture = self.root / "source.png"
        Image.new("RGB", (200,200), "red").save(picture)
        item = self.library.save(dict(title="Soup", ingredients="1 egg", servings=2,
                                     cover=picture.as_uri(), pictures=[picture.as_uri()]))
        self.assertEqual(item["cover"], item["pictures"][0])
        copied = Path(QUrl(item["cover"]).toLocalFile())
        self.assertTrue(copied.exists())
        self.library.preference(item["id"], "target", 4)
        item = self.library.save(item)
        self.assertFalse(copied.exists())
        copied = Path(QUrl(item["cover"]).toLocalFile())
        self.assertTrue(copied.exists())
        self.js("openDish(rows[0])")
        self.js("review(dish)")
        self.js("openDish(dish)")
        other = Library(self.root)
        self.assertEqual(other.recipes()[0]["target"], 4)
        other.remove(item["id"])
        other.db.close()
        self.assertFalse(copied.exists())
        self.assertTrue(picture.exists())

    def test_restricted(self):
        self.js('importer.open(); link.text="https://instagram.com/reel/ABC12345678/"; checkedSource=library.normalize(link.text); importer.close()')
        self.library.reviewed.emit({"warning":"Paste a caption."})
        self.assertEqual(self.js("page"), "review")
        self.assertEqual(self.js("source.text"), "https://www.instagram.com/reel/ABC12345678/")
        self.js('nameField.text="Salad"; ingredients.text="Fresh mint"; saveAction.clicked()')
        self.js("browse(); importLink('')")
        self.assertEqual(self.js("page"), "recipe")
        self.assertEqual(len(self.library.recipes()), 1)

    def test_share_import_dialog(self):
        with patch.object(self.library, "start") as start:
            self.js('importer.open(); link.text="https://www.instagram.com/share/AbC955x2z"; deep.checked=true; importLink("")')
            start.assert_called_once_with("https://www.instagram.com/share/AbC955x2z", True, "")
        self.assertTrue(self.js("busy"))
        self.library.reviewed.emit({"source":"https://www.instagram.com/reel/Dh123456789/", "title":"Rice"})
        self.assertEqual(self.js("page"), "review")
        self.assertEqual(self.js("source.text"), "https://www.instagram.com/reel/Dh123456789/")

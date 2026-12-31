"""Offline review and privacy checks. Never use the real Cooked credential or a live endpoint."""
import json
import secrets
import ssl
import sys
import unittest
from unittest.mock import patch
from uuid import uuid4

import gemini
from vault import WindowsVault, VaultError


def proposal(**changes):
    return dict(dict(part=0, kind="quantity", original="Milk", text="2 cups milk",
                     after="", quote="Whisk in 2 cups milk"), **changes)


class ReviewTests(unittest.TestCase):
    def setUp(self):
        self.parts = [dict(name="Dough", ingredients="Milk\nFlour", steps="Mix.")]
        self.text = gemini.preview(self.parts, "Whisk in 2 cups milk. Add 3 eggs.")
        self.key = secrets.token_urlsafe(32).encode()
        vault = patch("gemini.WindowsVault")
        self.vault = vault.start().return_value
        self.addCleanup(vault.stop)
        self.vault.read.return_value = self.key
        network = patch("gemini.http.client.HTTPSConnection")
        self.connect = network.start()
        self.addCleanup(network.stop)
        self.connection = self.connect.return_value
        self.response = self.connection.getresponse.return_value
        self.response.status = 200
        self.args = dict(text=self.text, parts=self.parts)

    def reply(self, rows):
        data = json.dumps({"suggestions":[dict(r,part=r["part"]+1) if type(r.get("part")) is int else r for r in rows]})
        content = {"parts":[{"text":data}]}
        self.response.read.return_value = json.dumps(
            {"candidates":[dict(content=content, finishReason="STOP")]}).encode()

    def test_header_and_destination(self):
        self.reply([proposal()])
        self.assertEqual(gemini.improve(self.args), {"items":[proposal()]})
        self.connect.assert_called_once()
        self.assertEqual(self.connect.call_args.args, ("generativelanguage.googleapis.com",))
        context = self.connect.call_args.kwargs["context"]
        self.assertTrue(context.check_hostname)
        self.assertEqual(context.verify_mode, ssl.CERT_REQUIRED)
        self.assertIsNone(context.keylog_filename)
        self.connection.request.assert_called_once()
        request = self.connection.request.call_args
        self.assertEqual(request.args, ("POST", gemini.PATH))
        self.assertNotIn("?", request.args[1])
        self.assertEqual(request.kwargs["headers"]["x-goog-api-key"], self.key)
        self.assertNotIn(self.key, request.kwargs["body"])
        msg = json.loads(request.kwargs["body"])
        self.assertEqual(msg["contents"][0]["parts"], [{"text":self.text}])
        self.connection.close.assert_called_once()

    def test_credential_absent_or_in_preview(self):
        self.vault.read.return_value = None
        self.assertIn("error",gemini.improve(self.args))
        self.vault.read.return_value = self.key
        self.assertIn("error",gemini.improve(dict(self.args, text=self.key.decode())))
        self.assertIn("error",gemini.improve(dict(self.args, text="api_key="+self.key.decode())))
        self.connect.assert_not_called()

    def test_errors_never_echo_remote_text_or_retry(self):
        self.response.read.return_value = self.key
        for code in (301, 307, 400, 401, 403, 429, 503):
            self.response.status = code
            result = gemini.improve(self.args)
            self.assertIn("error",result)
            self.assertNotIn(self.key, json.dumps(result).encode())
        self.assertEqual(self.connection.request.call_count, 7)
        self.response.read.assert_not_called()
        self.connection.request.side_effect = OSError(self.key)
        self.assertNotIn(self.key, json.dumps(gemini.improve(self.args)).encode())

    def test_echo_or_invalid_json(self):
        self.reply([proposal(text=self.key.decode())])
        self.assertIn("error", gemini.improve(self.args))
        self.response.read.return_value = b"{"
        self.assertIn("error", gemini.improve(self.args))

    def test_grounding(self):
        egg = proposal(kind="ingredient", text="3 eggs", original="", quote="Add 3 eggs")
        edits = [proposal(), proposal(part=2), proposal(part=-1), proposal(part=False),
                 proposal(original="Flour and milk"), proposal(quote="Unrelated quote"),
                 proposal(text="22 cups milk"), proposal(text="Milk\nDelete this"),
                 proposal(text="https://example.org"), proposal(), egg]
        self.reply(edits)
        self.assertEqual(gemini.improve(self.args)["items"], [proposal(),egg])

    @unittest.skipUnless(sys.platform=="win32", "Windows-specific credential integration")
    def test_windows_vault_random_temporary_target(self):
        vault = WindowsVault("Cooked-test/" + uuid4().hex)
        self.assertIsNone(vault.read(check_only=True))
        try:
            vault.save(self.key.decode())
            self.assertTrue(vault.read(check_only=True))
            self.assertTrue(vault.read() == self.key)
            with self.assertRaises(VaultError):
                vault.save("bad input")
            self.assertTrue(vault.read() == self.key)
        finally:
            vault.forget()
        self.assertIsNone(vault.read())

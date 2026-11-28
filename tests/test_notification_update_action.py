"""Only the unified update notification may expose the apply action."""

import pathlib
import tempfile
import unittest

from backend.notifications import NotificationService


class NotificationUpdateActionTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.service = NotificationService(pathlib.Path(self.tmp.name) / "notifications.json")

    def tearDown(self):
        self.tmp.cleanup()

    def test_apply_update_action_round_trips(self):
        entry = self.service.post({
            "id": "u1",
            "title": "ArchyOS Update",
            "body": "Atualização baixada",
            "actions": [
                {"id": "applyUpdate"},
                {"id": "dismiss"},
            ],
        })
        self.assertEqual([item["id"] for item in entry["actions"]],
                         ["applyUpdate", "dismiss"])
        descriptor = self.service.action("u1", "applyUpdate")
        self.assertEqual(descriptor["action"], "applyUpdate")

    def test_unknown_action_is_rejected(self):
        self.service.post({
            "id": "u2",
            "title": "ArchyOS Update",
            "actions": [{"id": "applyUpdate"}],
        })
        self.assertIsNone(self.service.action("u2", "applySystemUpdate"))


if __name__ == "__main__":
    unittest.main()

"""App Store 版本创建保护。运行 python3 -B tests/test_app_store_versions.py"""

import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

SCRIPTS = Path(__file__).resolve().parents[1] / "devkit/Resources/AppStoreReleaseScripts"
sys.path.insert(0, str(SCRIPTS))
import app_store_versions as versions
from upload_localizations import AppStoreConnectApiError


def version(number, state, day, field="appStoreState"):
    return {
        "id": number,
        "attributes": {
            "platform": "IOS",
            "versionString": number,
            "createdDate": f"2026-12-{day:02}T12:00:00Z",
            field: state,
        },
    }


class AppStoreVersionTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.output = Path(temporary.name) / "versions.json"
        self.client = Mock()
        self.client.request_json.return_value = {"data": {"attributes": {"bundleId": "example.app"}}}
        self.released = version("3.5.0", "READY_FOR_SALE", 15)
        self.pending = version("3.6.0", "WAITING_FOR_REVIEW", 22)

    def run_command(self, command):
        config = (versions.AuthConfig("issuer", "key", None),
                  versions.AppConfig("app-id", "example.app", "IOS", None), None)
        args = ["versions", "--config", "unused", "--output", str(self.output),
                command, "--version-string", "3.6.1"]
        with patch.object(sys, "argv", args), patch.object(versions, "load_config", return_value=config), \
             patch.object(versions, "AppStoreConnectClient", return_value=self.client):
            self.assertEqual(versions.main(), 0)
        return json.loads(self.output.read_text())

    def test_waiting_for_review_is_reported_and_never_posted(self):
        self.client.list_all.return_value = [self.released, self.pending]
        self.client.request_json.side_effect = [self.client.request_json.return_value,
                                               AssertionError("不应在等待审核时创建版本")]
        with self.assertRaises(ValueError) as failure:
            self.run_command("create")
        self.client.request_json.assert_called_once_with("GET", "/v1/apps/app-id")
        self.client.request_json.side_effect = None
        listing = self.run_command("list")
        self.assertIn("3.6.0", listing["creationBlockedReason"])
        self.assertIn(listing["creationBlockedReason"], str(failure.exception))

    def test_other_unreleased_states_block_creation_with_new_state_field(self):
        for state in ("PREPARE_FOR_SUBMISSION", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "REJECTED"):
            with self.subTest(state=state):
                self.client.list_all.return_value = [version("3.6.0", state, 22, "appVersionState")]
                self.assertIn("3.6.0", self.run_command("list")["creationBlockedReason"])

    def test_ready_version_allows_one_post_and_waits_for_visibility(self):
        for state in ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION"):
            with self.subTest(state=state):
                self.client.reset_mock()
                ready = version("3.6.0", state, 22)
                created = version("3.6.1", "PREPARE_FOR_SUBMISSION", 26)
                self.client.list_all.side_effect = [[ready], [ready], [ready, created]]
                with patch.object(versions.time, "sleep"):
                    result = self.run_command("create")
                self.assertEqual(self.client.list_all.call_count, 3)
                self.assertEqual(self.client.request_json.call_count, 2)
                self.client.request_json.assert_called_with(
                    "POST", "/v1/appStoreVersions",
                    payload=versions.version_payload("app-id", "3.6.1", "IOS"),
                )
                self.assertEqual(result["versions"][0]["versionString"], "3.6.1")
                self.assertIn("3.6.1", result["creationBlockedReason"])

    def test_state_conflict_after_check_does_not_retry_or_hide_other_errors(self):
        self.client.list_all.return_value = [self.released]
        for detail, expected_error in [
            ("[409/ENTITY_ERROR.RELATIONSHIP.INVALID] You cannot create a new version of the App in the current state.", ValueError),
            ("[409/ENTITY_ERROR.ATTRIBUTE.INVALID] Invalid version number", AppStoreConnectApiError),
        ]:
            with self.subTest(detail=detail):
                self.client.reset_mock()
                self.client.request_json.side_effect = [self.client.request_json.return_value,
                                                       AppStoreConnectApiError(detail)]
                with self.assertRaises(expected_error):
                    self.run_command("create")
                self.assertEqual(self.client.request_json.call_count, 2)


if __name__ == "__main__":
    unittest.main()

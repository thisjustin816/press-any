"""Check public promotion against recorded TestFlight runs without contacting Apple."""

import importlib.util
import os
from pathlib import Path
import sys
import unittest
from unittest import mock

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
spec = importlib.util.spec_from_file_location("testflight_release", SCRIPTS / "testflight-release.py")
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class UploadVerificationTests(unittest.TestCase):
    def setUp(self):
        self.repo = "owner/game"
        self.commit = "a" * 40
        self.run = {
            "id": 123, "run_number": 87, "run_attempt": 1, "event": "workflow_run",
            "head_sha": self.commit, "head_branch": "main", "head_repository": {"full_name": self.repo},
            "path": ".github/workflows/testflight.yml", "conclusion": "success",
        }
        env = mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": self.repo})
        env.start()
        self.addCleanup(env.stop)

    @staticmethod
    def job(name, conclusion="success"):
        return {"jobs": [{"name": name, "conclusion": conclusion}]}

    def test_legacy_main_tag_has_a_successful_upload_record(self):
        pages = [{"workflow_runs": [self.run]}]
        with mock.patch.object(release, "github_api", side_effect=[pages, self.run, self.job("Tag the uploaded commit")]):
            self.assertTrue(release.verified_upload("87", self.commit, ""))

    def test_annotated_tag_uses_the_exact_source_and_attempt(self):
        run = dict(self.run, run_attempt=2)
        job = self.job(f"Tag TestFlight build 87.2 from {self.commit}")
        with mock.patch.object(release, "github_api", side_effect=[run, job]) as api:
            self.assertTrue(release.verified_upload("87.2", self.commit, "TestFlight workflow run 123"))
            self.assertTrue(api.call_args_list[0].args[0].endswith("/runs/123/attempts/2"))

    def test_internal_branch_upload_is_outside_public_promotion_scope(self):
        run = dict(self.run, event="workflow_dispatch", head_branch="feature/controller")
        with mock.patch.object(release, "github_api", return_value=run) as api:
            self.assertFalse(release.verified_upload("87", self.commit, "TestFlight workflow run 123"))
            api.assert_called_once()

    def test_skipped_tag_job_does_not_verify_an_upload(self):
        job = self.job(f"Tag TestFlight build 87 from {self.commit}", "skipped")
        with mock.patch.object(release, "github_api", side_effect=[self.run, job]):
            self.assertFalse(release.verified_upload("87", self.commit, "TestFlight workflow run 123"))


if __name__ == "__main__":
    unittest.main()

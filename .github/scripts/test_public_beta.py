"""Offline checks for the exact-build Public Beta workflow."""

import contextlib
import io
import json
import unittest
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit

from public_beta import APP, BUNDLE_ID, GROUP, READY, TESTING, distribute, error_summary


def item(kind, identifier, **attributes):
    return {"type": kind, "id": identifier, "attributes": attributes}


class Apple:
    def __init__(self):
        self.groups = [item("betaGroups", "public", name=GROUP, isInternalGroup=False,
                            publicLinkEnabled=True, publicLink="https://testflight.apple.com/join/Csv8kc87",
                            publicLinkId="Csv8kc87", hasAccessToAllBuilds=False)]
        self.apps = [item("apps", APP, bundleId=BUNDLE_ID)]
        self.builds = [item("builds", "maintenance", version="360.2", processingState="VALID",
                            expired=False, buildAudienceType="APP_STORE_ELIGIBLE",
                            expirationDate="2099-01-01T00:00:00Z", uploadedDate="2026-12-28T05:51:00Z")]
        self.release = item("preReleaseVersions", "release", version="1.2.1", platform="IOS")
        self.notes = [item("betaBuildLocalizations", "notes", locale="en-US", whatsNew="Filename fixes")]
        self.assigned = False
        self.external = READY
        self.reviews = []
        self.posts = []
        self.conflict = False
        self.next_page = None
        self.descriptions = ["Example"]

    def request(self, method, path, body=None):
        resource = urlsplit(path).path
        params = parse_qs(urlsplit(path).query)
        if method == "POST":
            self.posts.append(path)
            if self.conflict:
                raise HTTPError(path, 409, "Conflict", {}, io.BytesIO())
            if path == "/betaGroups/public/relationships/builds":
                assert body == {"data": [{"type": "builds", "id": "maintenance"}]}
                self.assigned = True
            elif path == "/betaAppReviewSubmissions":
                assert body["data"]["relationships"]["build"]["data"]["id"] == "maintenance"
                self.external = "WAITING_FOR_BETA_REVIEW"
                self.reviews = [item("betaAppReviewSubmissions", "submission", betaReviewState="WAITING_FOR_REVIEW")]
            else:
                raise AssertionError(path)
            return {}
        assert method == "GET"
        if resource == f"/apps/{APP}/betaAppLocalizations":
            return {"data": [item("betaAppLocalizations", "test", description=d) for d in self.descriptions]}
        if resource == "/builds":
            assert params == {"filter[app]": [APP], "filter[version]": ["360.2"]}
        if resource == "/betaGroups":
            assert params == {"filter[app]": [APP], "filter[name]": [GROUP]}
        if resource == "/betaGroups/public/relationships/builds":
            assert params == {"limit": ["200"]}
            rows = [{"type": "builds", "id": "previous"}]
            if self.assigned:
                rows.append({"type": "builds", "id": "maintenance"})
            return {"data": rows, "links": {"next": self.next_page}}
        if resource == "/betaAppReviewSubmissions":
            assert params == {"filter[build]": ["maintenance"]}
        return {"data": {
            "/apps": self.apps, "/betaGroups": self.groups, "/builds": self.builds,
            "/builds/maintenance/preReleaseVersion": self.release,
            "/builds/maintenance/betaBuildLocalizations": self.notes,
            "/builds/maintenance/buildBetaDetail": item("buildBetaDetails", "detail", externalBuildState=self.external),
            "/betaAppReviewSubmissions": self.reviews,
        }[resource]}


class PublicBetaTests(unittest.TestCase):
    def setUp(self):
        self.apple = Apple()

    def apply(self):
        return distribute(self.apple, "1.2.1", "360.2", GROUP, True, "maintenance")

    def test_preview_then_apply_twice(self):
        self.assertFalse(distribute(self.apple, "1.2.1", "360.2", GROUP).assigned)
        self.assertFalse(self.apple.posts)
        self.assertEqual(self.apply().review, "WAITING_FOR_REVIEW")
        self.assertTrue(self.apply().assigned)
        self.assertEqual(self.apple.posts, ["/betaGroups/public/relationships/builds", "/betaAppReviewSubmissions"])

    def test_review_retry_requires_previous_assignment(self):
        def retry(ids):
            return distribute(self.apple, "1.2.1", "360.2", GROUP, True, "maintenance", assigned_ids=ids)

        with self.assertRaises(ValueError):
            retry(("maintenance", "public"))
        self.apple.assigned = True
        for wrong in [("other", "public"), ("maintenance", "other")]:
            with self.assertRaises(ValueError):
                retry(wrong)
        self.assertFalse(self.apple.posts)
        retry(("maintenance", "public"))
        retry(("maintenance", "public"))
        self.assertEqual(self.apple.posts, ["/betaAppReviewSubmissions"])

    def test_each_localization_requires_a_description(self):
        self.apple.assigned = True
        for descriptions in [[], ["First", None], ["First", " "]]:
            self.apple.descriptions = descriptions
            with self.assertRaisesRegex(ValueError, "Missing beta app description"):
                self.apply()
        self.assertFalse(self.apple.posts)

    def test_error_summary_never_prints_response_text(self):
        body = json.dumps({"errors": [
            {"code": "ENTITY_ERROR.INVALID", "detail": "Missing feedback email private@example.org"},
            {"code": "unsafe::warning", "title": "private", "source": {"pointer": "secret"}},
        ]}).encode()
        with HTTPError("private", 422, "private", {}, io.BytesIO(body)) as error:
            result = error_summary(error)
        self.assertEqual(result, "Apple HTTP 422 ENTITY_ERROR.INVALID (feedback contact, missing field); UNKNOWN (unclassified)")

    def test_explicit_inputs_only(self):
        for args in [("2.0", "365", GROUP), ("1.2.1", "360", GROUP), ("1.2.1", "360.2", "Internal"),
                     ("1.2.1", "360.2", GROUP)]:
            with self.subTest(args=args), self.assertRaises(ValueError):
                distribute(self.apple, *args, apply=True, preview_id="wrong")
        self.assertFalse(self.apple.posts)

    def test_missing_and_ambiguous(self):
        for key in ["apps", "builds", "groups"]:
            for count in [0, 2]:
                self.apple = Apple()
                setattr(self.apple, key, getattr(self.apple, key) * count)
                with self.subTest(key=key, count=count), self.assertRaises(ValueError):
                    self.apply()
                self.assertFalse(self.apple.posts)

    def test_reject_mismatches_before_any_write(self):
        for field, key, value in [
            ("groups", "isInternalGroup", True), ("groups", "publicLinkEnabled", False),
            ("groups", "name", "Private"), ("apps", "bundleId", "other"),
            ("builds", "processingState", "PROCESSING"), ("builds", "expired", True),
            ("builds", "version", "365"), ("builds", "buildAudienceType", "INTERNAL_ONLY"),
            ("builds", "uploadedDate", "2026-12-28T06:00:00Z"), ("notes", "whatsNew", ""),
            ("release", "platform", "MAC_OS"), ("release", "version", "2.0")]:
            self.apple = Apple()
            row = self.apple.release if field == "release" else getattr(self.apple, field)[0]
            row["attributes"][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.apply()
            self.assertFalse(self.apple.posts)

    def test_explicit_null_uses_exact_membership_and_link_id(self):
        attrs = self.apple.groups[0]["attributes"]
        attrs["hasAccessToAllBuilds"] = None
        for assigned in [True, False]:
            self.apple.assigned = assigned
            self.assertEqual(distribute(self.apple, "1.2.1", "360.2", GROUP).assigned, assigned)
        attrs["publicLinkId"] = "other"
        with self.assertRaisesRegex(ValueError, "publicLinkId"):
            self.apply()
        self.assertFalse(self.apple.posts)

    def test_access_must_be_explicit_false_or_null(self):
        attrs = self.apple.groups[0]["attributes"]
        for value in [True, 0, "false", "null"]:
            attrs["hasAccessToAllBuilds"] = value
            with self.assertRaisesRegex(ValueError, "hasAccessToAllBuilds"):
                self.apply()
        del attrs["hasAccessToAllBuilds"]
        with self.assertRaisesRegex(ValueError, "hasAccessToAllBuilds"):
            self.apply()
        self.assertFalse(self.apple.posts)

    def test_replaced_public_link_between_preview_and_apply(self):
        distribute(self.apple, "1.2.1", "360.2", GROUP)
        self.apple.groups[0]["attributes"]["publicLink"] = "https://testflight.apple.com/join/Csv8kc87other"
        with self.assertRaisesRegex(ValueError, "existing public"):
            self.apply()
        self.assertFalse(self.apple.posts)

    def test_group_diagnostics_identify_each_blocker_without_printing_another_link(self):
        attrs = self.apple.groups[0]["attributes"]
        attrs["publicLink"] = "https://testflight.apple.com/join/another"
        attrs["publicLinkEnabled"] = False
        del attrs["hasAccessToAllBuilds"]
        log = io.StringIO()
        with contextlib.redirect_stdout(log), self.assertRaises(ValueError):
            self.apply()
        self.assertIn("publicLink: different URL", log.getvalue())
        self.assertIn("publicLinkEnabled: False", log.getvalue())
        self.assertIn("hasAccessToAllBuilds: missing", log.getvalue())
        self.assertNotIn("another", log.getvalue())
        self.assertFalse(self.apple.posts)

    def test_partial_relationship_page_blocks_even_when_target_is_present(self):
        self.apple.next_page = "next"
        for assigned in [True, False]:
            self.apple.assigned = assigned
            with self.assertRaisesRegex(ValueError, "Incomplete group membership"):
                self.apply()
        self.assertFalse(self.apple.posts)

    def test_assignment_must_be_visible_before_review(self):
        original = self.apple.request

        def delayed(method, path, body=None):
            response = original(method, path, body)
            if method == "POST":
                self.apple.assigned = False
            return response

        self.apple.request = delayed
        with self.assertRaisesRegex(ValueError, "Assignment not confirmed"):
            self.apply()
        self.assertEqual(self.apple.posts, ["/betaGroups/public/relationships/builds"])

    def test_existing_review_prevents_duplicate_even_if_state_lags(self):
        self.apple.assigned = True
        self.apple.reviews = [item("betaAppReviewSubmissions", "review", betaReviewState="IN_REVIEW")]
        self.apply()
        self.assertFalse(self.apple.posts)

    def test_external_testing_needs_only_missing_membership(self):
        self.apple.external = TESTING
        self.apply()
        self.apply()
        self.assertEqual(self.apple.posts, ["/betaGroups/public/relationships/builds"])

    def test_blockers_and_conflicts_are_not_success(self):
        self.apple.external = "MISSING_EXPORT_COMPLIANCE"
        with self.assertRaises(ValueError):
            self.apply()
        self.assertFalse(self.apple.posts)
        self.apple.external = READY
        self.apple.assigned = True
        self.apple.conflict = True
        with self.assertRaises(HTTPError) as failure:
            self.apply()
        failure.exception.close()


if __name__ == "__main__":
    with contextlib.redirect_stdout(io.StringIO()):
        unittest.main()

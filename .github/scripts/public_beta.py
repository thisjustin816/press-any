"""Distribute one reviewed maintenance upload without building or publishing a release."""

import os
import sys
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Scripts"))
from appstoreconnect import BUNDLE_ID, client_from_environment

APP = "6819330326"
GROUP = "Public Beta"
PUBLIC_LINK = "https://testflight.apple.com/join/Csv8kc87"
TARGET = ("1.2.1", "360.2")
# Upload job 161521500529, run 52228500833 attempt 2, release/1.2 at 823a1ff6.
START = datetime.fromisoformat("2026-12-28T05:44:54+00:00")
END = datetime.fromisoformat("2026-12-28T05:54:04+00:00")
READY = "READY_FOR_BETA_SUBMISSION"
TESTING = "IN_BETA_TESTING"
PENDING = {"WAITING_FOR_BETA_REVIEW", "IN_BETA_REVIEW"}
APPROVED = {"BETA_APPROVED", "READY_FOR_BETA_TESTING", TESTING}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def query(client, resource, **filters):
    path = "/" + resource + "?" + urlencode({f"filter[{key}]": value for key, value in filters.items()})
    response = client.request("GET", path)
    require(not response.get("links", {}).get("next"), "Ambiguous paginated result")
    return response["data"]


def one(rows, kind):
    require(len(rows) == 1 and rows[0]["type"] == kind and rows[0]["id"], f"Expected one {kind} result")
    return rows[0]


def select(client, version, number, group):
    require((version, number) == TARGET and group == GROUP, "Unapproved version, build or group")
    app = one(query(client, "apps", bundleId=BUNDLE_ID), "apps")
    require(app["id"] == APP and app["attributes"]["bundleId"] == BUNDLE_ID, "App mismatch")
    selected = one(query(client, "betaGroups", app=APP, name=group), "betaGroups")
    attrs = selected["attributes"]
    # Apple returned an explicit null for this external group. Never infer access
    # from it. Membership comes from the complete build relationship below.
    access = attrs.get("hasAccessToAllBuilds")
    checks = {
        "name": attrs.get("name") == group,
        "isInternalGroup": attrs.get("isInternalGroup") is False,
        "publicLinkEnabled": attrs.get("publicLinkEnabled") is True,
        "publicLink": attrs.get("publicLink") == PUBLIC_LINK,
        "publicLinkId": attrs.get("publicLinkId") == PUBLIC_LINK.rsplit("/", 1)[1],
        "hasAccessToAllBuilds": "hasAccessToAllBuilds" in attrs and (access is False or access is None),
    }
    failed = [field for field, valid in checks.items() if not valid]
    if failed:
        for field in failed:
            value = attrs.get(field)
            if field == "publicLink" and value:
                value = "different URL"
            elif field == "publicLinkId" and value:
                value = "different identifier"
            elif field == "name":
                value = "different name"
            elif field not in attrs:
                value = "missing"
            print(f"Group check failed for {field}: {value}")
        raise ValueError("Expected the existing public external group. Check " + ", ".join(failed))
    print(f"Verified external group {GROUP} ({selected['id']}) at {PUBLIC_LINK}")
    build = one(query(client, "builds", app=APP, version=number), "builds")
    attrs = build["attributes"]
    require(attrs["version"] == number and attrs["processingState"] == "VALID"
            and attrs["expired"] is False and attrs["buildAudienceType"] == "APP_STORE_ELIGIBLE"
            and datetime.fromisoformat(attrs["expirationDate"]) > datetime.now(timezone.utc)
            and START <= datetime.fromisoformat(attrs["uploadedDate"]) <= END,
            "Build identity, processing, eligibility or expiration check failed")
    build_id = build["id"]
    release = client.request("GET", f"/builds/{build_id}/preReleaseVersion")["data"]
    require(release["type"] == "preReleaseVersions" and release["attributes"]["platform"] == "IOS"
            and release["attributes"]["version"] == version, "Platform or version mismatch")
    notes = client.request("GET", f"/builds/{build_id}/betaBuildLocalizations")["data"]
    require(any(row["attributes"]["locale"] == "en-US" and
                (row["attributes"]["whatsNew"] or "").strip() for row in notes), "Missing English What to Test")
    return build_id, selected["id"]


@dataclass(frozen=True)
class State:
    assigned: bool
    external: str
    review: str | None


def read(client, build, group):
    members = client.request("GET", f"/betaGroups/{group}/relationships/builds?limit=200")
    require(not members.get("links", {}).get("next"), "Incomplete group membership page")
    rows = members["data"]
    require(isinstance(rows, list) and all(row["type"] == "builds" and row["id"] for row in rows),
            "Invalid build relationship")
    assigned = any(row["id"] == build for row in rows)
    detail = client.request("GET", f"/builds/{build}/buildBetaDetail")["data"]["attributes"]
    external = detail["externalBuildState"]
    reviews = query(client, "betaAppReviewSubmissions", build=build)
    review = one(reviews, "betaAppReviewSubmissions") if reviews else None
    status = review["attributes"]["betaReviewState"] if review is not None else None
    require(review is None or status, "Review state unavailable")
    print(f"Public Beta assigned={assigned}, external={external}, review={status}")
    require(external in APPROVED | PENDING | {READY} and status in
            {None, "WAITING_FOR_REVIEW", "IN_REVIEW", "APPROVED"}, "Apple eligibility or review blocker")
    return State(assigned, external, status)


def distribute(client, version, number, group_name, apply=False, preview_id=""):
    build, group = select(client, version, number, group_name)
    print(f"iOS {version} ({number}), Apple build ID {build}, Public Beta ID {group}")
    state = read(client, build, group)
    if not apply:
        print("Preview only. No changes made.")
        return state
    require(build == preview_id, "Preview this exact build before applying")
    if not state.assigned:
        client.request("POST", f"/betaGroups/{group}/relationships/builds",
                       {"data": [{"type": "builds", "id": build}]})
        state = read(client, build, group)
        require(state.assigned, "Assignment not confirmed. Preview again before retrying.")
    if state.external == READY and state.review is None:
        client.request("POST", "/betaAppReviewSubmissions", {"data": {
            "type": "betaAppReviewSubmissions",
            "relationships": {"build": {"data": {"type": "builds", "id": build}}},
        }})
        for _ in range(6):
            state = read(client, build, group)
            if state.review or state.external != READY:
                break
            time.sleep(5)
        require(state.assigned and (state.review or state.external != READY),
                "Submission not confirmed. Check Apple before retrying.")
    return state


if __name__ == "__main__":
    try:
        with client_from_environment() as api:
            distribute(api, os.environ["VERSION"], os.environ["BUILD"], os.environ["GROUP"],
                       os.environ["APPLY"] == "true", os.environ.get("PREVIEW_ID", ""))
    except HTTPError as error:
        sys.exit(f"Apple returned HTTP {error.code}. Check a fresh preview before any retry.")
    except (ValueError, KeyError) as error:
        sys.exit(str(error))

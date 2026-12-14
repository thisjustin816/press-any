#!/usr/bin/env python3
"""GitHub releases for TestFlight and the App Store.

`notes` writes a release's notes: the changes on main since the previous release. A beta counts
from the previous release of either kind, a stable release from the previous stable one.
`beta` gives the public TestFlight group the build a beta release points at and submits it for
Beta App Review, with the notes as its What to Test.

Release tags are `v<version>`, with a hyphenated suffix such as `v0.2.0-beta.1` for a beta. A
release's build is the nearest `testflight/<build>` tag at or before its commit (testflight.yml
tags each main upload). Standard library only.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse

from appstoreconnect import client_from_environment, describe
from changelog import change_titles, fit, git, nearest_tag


def notes_command(args):
    commit = f"{args.tag}^{{commit}}"
    previous = nearest_tag(f"{commit}^", "v*", exclude=None if args.beta else "v*-*")
    if previous:
        titles = change_titles([f"{previous}..{commit}"])
        header = f"Changes since {previous}:" if titles else f"No changes since {previous}."
    else:
        titles = change_titles(["-20", commit])
        header = "Recent changes:"
    text = fit(header, titles)
    with open(args.output, "w", encoding="utf-8") as output:
        output.write(text + "\n")
    print(text)


def github_api(path, *options):
    result = subprocess.run(["gh", "api", path, *options], check=True, capture_output=True, text=True)
    return json.loads(result.stdout)


def verified_upload(number, commit, marker):
    """Check that the tag points to a build uploaded by the repository's main TestFlight workflow."""
    version = re.fullmatch(r"([1-9][0-9]{0,5})(?:\.([1-9][0-9]?))?", number)
    if not version or (version[2] is not None and int(version[2]) == 1):
        return False
    run_number = int(version[1])
    attempt = int(version[2] or "1")
    repo = os.environ["GITHUB_REPOSITORY"]
    actions = f"repos/{repo}/actions"
    if marker:
        match = re.fullmatch(r"TestFlight workflow run ([1-9][0-9]*)", marker)
        if not match:
            return False
        run_ids = [int(match[1])]
    else:
        # Existing lightweight tags recorded only the source commit.
        pages = github_api(f"{actions}/workflows/testflight.yml/runs?head_sha={commit}&per_page=100",
                           "--paginate", "--slurp")
        run_ids = [run["id"] for page in pages for run in page["workflow_runs"]
                   if run["run_number"] == run_number]
    for run_id in run_ids:
        path = f"{actions}/runs/{run_id}/attempts/{attempt}"
        run = github_api(path)
        if (run["run_number"] != run_number or run["run_attempt"] != attempt
                or run["path"] != ".github/workflows/testflight.yml"
                or run["event"] not in {"workflow_run", "workflow_dispatch"}
                or run["head_branch"] != "main" or run["head_repository"]["full_name"] != repo
                or run["conclusion"] != "success"):
            continue
        if not marker and run["head_sha"] != commit:
            continue
        job_name = f"Tag TestFlight build {number} from {commit}" if marker else "Tag the uploaded commit"
        jobs = github_api(f"{path}/jobs")["jobs"]
        if any(job["name"] == job_name and job["conclusion"] == "success" for job in jobs):
            return True
    return False


def build_for(tag):
    """The verified TestFlight build number and source commit for a release."""
    upload = nearest_tag(f"{tag}^{{commit}}", "testflight/*")
    if not upload:
        sys.exit(f"No TestFlight upload is at or before {tag}.")
    number = upload.removeprefix("testflight/")
    ref = f"refs/tags/{upload}"
    built = git("rev-parse", f"{ref}^{{commit}}").strip()
    marker = ""
    if git("cat-file", "-t", ref).strip() == "tag":
        marker = git("for-each-ref", "--format=%(contents:subject)", ref).strip()
        if not marker:
            sys.exit(f"{upload} has no TestFlight run reference.")
    try:
        verified = verified_upload(number, built, marker)
    except subprocess.CalledProcessError as error:
        sys.exit(f"Could not check the GitHub Actions record for {upload}: {error.stderr.strip()}")
    if not verified:
        sys.exit(f"{upload} does not match a successful main TestFlight upload.")
    return number, built


def verify_command(args):
    number, commit = build_for(args.tag)
    print(f"{number} {commit}")


def beta_command(args):
    number, built = build_for(args.tag)
    release = git("rev-list", "-n", "1", args.tag).strip()
    if built != release:
        print(f"{args.tag} is past the last upload; build {number} has the same app, from {built[:7]}.")
    with open(args.notes, encoding="utf-8") as source:
        notes = source.read().strip()

    with client_from_environment() as client:
        app_id = client.app_id()
        builds = client.request(
            "GET", f"/builds?filter[app]={app_id}&filter[version]={number}&fields[builds]=version,processingState"
        )["data"]
        if not builds:
            sys.exit(f"App Store Connect has no build {number}.")
        build_id = builds[0]["id"]
        name = urllib.parse.quote(args.group)
        groups = client.request(
            "GET", f"/betaGroups?filter[app]={app_id}&filter[name]={name}&fields[betaGroups]=name,isInternalGroup"
        )["data"]
        if not groups:
            sys.exit(f"No TestFlight group is named {args.group!r}.")
        group = groups[0]
        if group["attributes"]["isInternalGroup"]:
            sys.exit(f"{args.group!r} is an internal group, which gets every build already.")

        if notes:
            client.set_whats_new(build_id, notes)
        client.request("POST", f"/betaGroups/{group['id']}/relationships/builds",
                       {"data": [{"type": "builds", "id": build_id}]})
        print(f"Added build {number} to {args.group}.")
        try:
            client.request("POST", "/betaAppReviewSubmissions", {"data": {
                "type": "betaAppReviewSubmissions",
                "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
            }})
            print(f"Submitted build {number} for Beta App Review.")
        except urllib.error.HTTPError as error:
            # A build already submitted, or approved, answers 409; anything else is a real failure.
            if error.code != 409:
                sys.exit(f"Beta App Review submission failed ({error.code}): {describe(error)}")
            print(f"Build {number} was already submitted: {describe(error)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(required=True)

    notes = commands.add_parser("notes", help="write a release's notes")
    notes.add_argument("--tag", required=True)
    notes.add_argument("--beta", action="store_true", help="count from the previous release of either kind")
    notes.add_argument("--output", required=True)
    notes.set_defaults(run=notes_command)

    verify = commands.add_parser("verify", help="identify a verified main TestFlight upload")
    verify.add_argument("--tag", required=True)
    verify.set_defaults(run=verify_command)

    beta = commands.add_parser("beta", help="give the public group a beta release's build")
    beta.add_argument("--tag", required=True)
    beta.add_argument("--group", required=True, help="the public TestFlight group's name")
    beta.add_argument("--notes", required=True)
    beta.set_defaults(run=beta_command)

    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()

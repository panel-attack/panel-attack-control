#!/usr/bin/env python3
"""Uploads screenshots and videos as GitHub attachments and prints a pull request body that shows them.

    attachMedia.py <owner>/<repo> body.md before.png after.png fix.mp4 > body.final.md

Each file goes to the same private store as an image dragged into a PR on github.com: nothing is committed and
no branch or release holds it, and only people who can read the repo can see it. So it only uploads to a private
repo owned by $GITHUB_OWNER when set, otherwise by the account gh is logged in as. A reference to a file in the
body, by the path given or by its name alone as in ![the bug](./before.png), is pointed at its upload; a video's
reference becomes the bare URL that GitHub plays as a video. Files the body doesn't mention are added at its end.

It uploads through REST (uploads.github.com/user-attachments/assets), not GraphQL, so it also works where only
REST reaches GitHub. Open or edit the PR with REST too:

    gh api repos/<owner>/<repo>/pulls -X POST -f head=<branch> -f base=<default branch> -f title=... -F body=@body.final.md
"""
import json
import os
import re
import subprocess
import sys
import urllib.parse
from pathlib import Path

UPLOAD = "https://uploads.github.com/user-attachments/assets?content_type=%s&name=%s&repository_id=%d"
CONTENT_TYPES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".gif": "image/gif",
                 ".webp": "image/webp", ".svg": "image/svg+xml",
                 ".mp4": "video/mp4", ".mov": "video/quicktime", ".webm": "video/webm"}


class AttachError(Exception):
    pass


def content_type(path):
    kind = CONTENT_TYPES.get(Path(path).suffix.lower())
    if kind is None:
        raise AttachError("%s is not an image or video GitHub can show" % path)
    return kind


def check_repo(repo, info, user):
    """Refuses anything but a private repo the user owns, since an attachment is readable by whoever reads the repo."""
    if not info.get("private") or info.get("owner", {}).get("login", "").lower() != user.lower():
        raise AttachError("%s is not a private repo %s owns; nothing is uploaded anywhere public" % (repo, user))


def is_video(path):
    return content_type(path).startswith("video/")


def rewrite(body, urls):
    """The body with each file's references pointed at its upload, and unreferenced files appended."""
    appended = []
    for path, url in urls.items():
        # the body may name a file by the path it was given or by its name alone
        names = "|".join(re.escape(name) for name in {path.removeprefix("./"), Path(path).name})
        reference = re.compile(r"!\[([^\]]*)\]\((?:\./)?(?:%s)\)" % names)
        if reference.search(body):
            replacement = url if is_video(path) else r"![\1](%s)" % url
            body = reference.sub(lambda match: match.expand(replacement), body)
        else:
            appended.append(url if is_video(path) else "![%s](%s)" % (Path(path).name, url))
    body = body.rstrip("\n")
    for line in appended:
        body += "\n\n" + line

    return body + "\n"


def gh_json(*args):
    result = subprocess.run(["gh", "api", *args], capture_output=True, text=True)
    if result.returncode != 0:
        raise AttachError("gh api %s failed: %s" % (args[0], result.stderr.strip()))
    return json.loads(result.stdout)


def user(environ=os.environ):
    return environ.get("GITHUB_OWNER") or gh_json("user")["login"]


def upload(path, repository_id):
    url = UPLOAD % (urllib.parse.quote(content_type(path), safe=""), urllib.parse.quote(Path(path).name), repository_id)
    return gh_json("-X", "POST", url, "-H", "Content-Type: application/octet-stream", "--input", str(path))["url"]


def main(argv):
    if len(argv) < 3:
        raise AttachError("usage: attachMedia.py <owner/repo> <body.md> <file>...")
    repo, body_path, files = argv[0], argv[1], argv[2:]
    for path in files:
        content_type(path)
    info = gh_json("repos/" + repo)
    check_repo(repo, info, user())
    urls = {path: upload(path, info["id"]) for path in files}
    sys.stdout.write(rewrite(Path(body_path).read_text(), urls))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except AttachError as error:
        print(error, file=sys.stderr)
        sys.exit(1)

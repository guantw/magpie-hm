"""Plan a pinned HarmonyOS build, then publish only the resulting artifact."""
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "guantw/magpie-hm"
UPSTREAM = "yetone/magpie"
MARK = "<!-- ohos-build "
BLOCKED = "<!-- ohos-sync-conflict -->"
PLACEHOLDER = "请在发布前逐条填写鸿蒙变更"
CHANGES = "build/ohos/changes/"
KINDS = {"breaking": "不兼容变更", "support": "新增适配", "fix": "问题修复", "improve": "体验优化"}
TEMP = Path(os.environ.get("RUNNER_TEMP", "/tmp"))


def run(*args, data=None):
    return subprocess.run(args, input=data, check=True, stdout=subprocess.PIPE, text=True).stdout.strip()


def git(*args):
    return run("git", *args)


def api(path, method="GET", **fields):
    args = ["gh", "api", f"repos/{REPO}/{path}", "--method", method]
    if fields:
        args.extend(["--input", "-"])
    return json.loads(run(*args, data=json.dumps(fields) if fields else None))


def pages(path):
    data = run("gh", "api", "--paginate", "--slurp", f"repos/{REPO}/{path}per_page=100")
    for page in json.loads(data):
        yield from page


def releases():
    for item in pages("releases?"):
        if item["author"]["login"] != "github-actions[bot]":
            continue
        body = item["body"] or ""
        match = re.search(re.escape(MARK) + r"(.+?) -->", body)
        if match:
            yield item, json.loads(match[1])


def tag(build):
    if build["channel"] == "Nightly":
        return f'nightly-{build["version"]}-{build["code"]}'
    return "hm-" + build["version"]


def title(build):
    name = "Magpie HarmonyOS " + build["version"]
    if build["channel"] != "Release":
        name += f' {build["channel"]} ({build["date"]})'
    return name


def changesets(build, stable):
    # Read both trees by revision. The runner checks out nightly even when
    # the candidate comes from a much older Weekly.
    start = stable["commit"] if stable else build["upstream"]
    source = build["commit"]
    files = git("diff", "--no-renames", "--name-status", "-z", start, source, "--", CHANGES).split("\0")
    groups = {kind: [] for kind in KINDS}
    audit, added = [], []
    for status, path in zip(files[::2], files[1::2]):
        if status != "A":
            audit.append(f"- ⚠️ 已发布的记录被修改或移除，请核对历史版本 · `{path}`")
            continue
        text = git("show", f"{source}:{path}") if path.endswith(".md") else ""
        entry = re.fullmatch(r"---\ntype: ([a-z]+)\narea: ([a-z0-9-]+)\n---\n\n(\S[^\n]*)", text)
        if not entry or entry[1] not in KINDS or MARK in text:
            audit.append(f"- ⚠️ 格式有误，未收录 · `{path}`")
            continue
        kind, area, message = entry.groups()
        groups[kind].append("- " + message)
        added.append(path)
        audit.append(f"- {KINDS[kind]} · {area} · `{path}`")
    sections = [f"#### {KINDS[kind]}\n\n" + "\n".join(items)
                for kind, items in groups.items() if items]
    if not sections and build["channel"] == "Release":
        audit.append("- 未找到可用的新条目。请核对差异，并在发布前补充正式版说明。")
    return "\n\n".join(sections) or "- " + PLACEHOLDER, audit, added


def patch_changes(build, stable, added):
    def paths(base, head):
        names = git("diff", "--no-renames", "--name-only", "-z", base, head,
                    "--", ".", f":(exclude){CHANGES}**")
        return set(names.split("\0")) - {""}

    # Compare the net patch for each file against its own upstream.
    # Zero context and patch-id ignore line shifts during a rebase.
    def patch_id(revision, path):
        patch = subprocess.check_output(["git", "--literal-pathspecs", "diff", "--binary", "-U0",
                                         revision["upstream"], revision["commit"], "--", path])
        return subprocess.check_output(["git", "patch-id", "--verbatim"], input=patch)

    current = paths(build["upstream"], build["commit"])
    if not stable:
        return {"新增补丁": current}
    previous = paths(stable["upstream"], stable["commit"])
    upstream = paths(stable["upstream"], build["upstream"])
    touched = upstream | paths(stable["commit"], build["commit"])
    changed = {path for path in previous & current & touched
               if patch_id(stable, path) != patch_id(build, path)}
    # Commit membership is a review hint only. A squash or a later edit
    # can separate an entry from the implementation it describes.
    covered = set()
    if added:
        commits = git("log", "--format=%H", "--diff-filter=A", "--no-renames",
                      f"{build['upstream']}..{build['commit']}", "--", *added)
        if commits:
            names = run("git", "diff-tree", "--stdin", "-r", "--no-commit-id", "--name-only", "-z",
                        data=commits + "\n")
            covered = set(names.split("\0"))
    unmatched = {p for p in (previous ^ current) | changed if p not in covered
                 and not p.endswith(".md") and not p.startswith(".github/workflows/")}
    return {"需核对 · 未与新条目一同提交的文件": unmatched, "新增补丁": current - previous,
            "调整补丁": changed, "移除补丁": previous - current,
            "上游也修改过的适配文件": upstream & (previous | current)}


def review(build, stable):
    port, records, added = changesets(build, stable)
    baseline = tag(stable) if stable else "首版"
    sections = []
    if build["channel"] == "Release":
        sections.extend(["## 正式版说明预览 · " + build["version"], notes(build, stable, port), "---"])
    sections.extend([f"## 鸿蒙适配审核 · {baseline} → `{build['commit'][:12]}`",
                     f"上游基线 `{build['upstream'][:12]}`。请核对功能差异表、遗漏的修改和历史版本中的修复。",
                     "### 变更记录\n\n" + ("\n".join(records) or "暂无新增条目。")])
    for label, paths in patch_changes(build, stable, added).items():
        if paths:
            sections.append(f"### {label}（{len(paths)}）\n\n" +
                            "\n".join("    " + path for path in sorted(paths)))
    return "\n\n".join(sections)


def notes(build, stable, port=None):
    upstream = build["upstream"]
    if stable:
        base = stable["upstream"]
        changes = f"[{base[:12]} → {upstream[:12]}](https://github.com/{UPSTREAM}/compare/{base}...{upstream})"
    else:
        changes = f"[{upstream[:12]}](https://github.com/{UPSTREAM}/commit/{upstream})"
    if build["channel"] == "Release":
        intro = ""
        if port is None:
            port, _, _ = changesets(build, stable)
    else:
        intro = "此版本由 GitHub Actions 自动构建。\n\n"
        port = f'沿用 [正式版 {stable["version"]}](https://github.com/{REPO}/releases/tag/{tag(stable)}) 的鸿蒙适配。'
    return (f"{intro}### 上游更新\n\nMagpie {changes}\n\n### 鸿蒙适配\n\n{port}\n\n"
            "### 安装说明\n\n本版本提供未签名 HAP，请自行签名后安装。")


def next_version(channel, history, stable):
    # The installed development package already uses code 2. Reserve the
    # next block for candidates while the current cycle keeps building.
    cycle = int(stable["version"].split(".")[2]) if stable else 0
    if stable and channel == "Release":
        cycle += 1
    floor = cycle * 10000
    codes = [b["code"] for _, b in history if b["code"] // 10000 == cycle]
    code = max(codes + [floor - 1 if cycle else 2]) + 1
    if code // 10000 != cycle or code > 2147483647:
        sys.exit("The versionCode block is exhausted")
    revision = 0
    if channel == "Nightly":
        revision = 1
    if channel == "Weekly":
        revision = 1 + max([1] + [int(b["version"].split(".")[3]) for r, b in history
                                  if not r["draft"] and b["channel"] == "Weekly" and b["code"] // 10000 == cycle])
    return f"0.1.{cycle}.{revision}", code


def check_asset(item, build):
    assets = item["assets"]
    if (len(assets) != 1 or assets[0]["state"] != "uploaded" or
            assets[0]["name"] != build["file"] or assets[0]["digest"] != build["digest"] or
            item["target_commitish"] != build["commit"]):
        sys.exit("Release source or HAP digest differs from the prepared build")


def promote(history, stable):
    requested = int(os.environ["DRAFT_ID"])
    for item, build in history:
        if item["id"] != requested or not item["draft"] or build["channel"] != "Release":
            continue
        check_asset(item, build)
        if build["base"] != (tag(stable) if stable else ""):
            sys.exit("The release baseline changed. Prepare a new candidate.")
        if PLACEHOLDER in item["body"] or not re.search(r"(?m)^- \S", item["body"]):
            sys.exit("Fill in the HarmonyOS changes in the draft first")
        result = api(f"releases/{requested}", "PATCH", tag_name=tag(build),
                     target_commitish=build["commit"], name=title(build), draft=False,
                     prerelease=False, make_latest="true")
        check_asset(result, build)
        if api("releases/latest")["id"] != requested:
            sys.exit("Check the Latest marker before continuing")
        print(result["html_url"])
        return build
    sys.exit("Select an unpublished HarmonyOS candidate by draft ID")


def conflict(paths, detail, preview):
    report = f"{detail}\n\n" + "\n".join("    " + name for name in paths)
    print(report, file=sys.stderr)
    if not preview:
        url = f'https://github.com/{REPO}/actions/runs/{os.environ["GITHUB_RUN_ID"]}'
        guide = f"https://github.com/{REPO}/blob/nightly/build/ohos/README.md#resume-a-paused-nightly"
        issue = api("issues", "POST", title="HarmonyOS nightly rebase paused",
                    body=f"{BLOCKED}\n{report}\n\n[Run]({url}) · [Recovery instructions]({guide})\n\n"
                         "Resolve on `nightly`. For the first Nightly after a release, include the "
                         "release tag in its ancestry. Run `check` before closing this issue.",
                    assignees=[REPO.split("/")[0]])
        print(issue["html_url"])
    sys.exit(1)


def commit_tree(tree, parent, subject, body):
    return git("commit-tree", tree, "-p", parent, "-m", subject, "-m", body)


def replay(source, main, preview):
    base = git("merge-base", source, main)
    if base == main:
        return source
    # A weekly fix may include a manually resolved upstream merge. Preserve
    # the resolved files that ordinary rebase would omit with the merge.
    if git("rev-list", "-1", "--merges", f"{base}..{source}"):
        source = commit_tree(f"{source}^{{tree}}", base, "ohos: retain the HarmonyOS adaptations",
                             "Keep the resolved platform changes relative to the integrated upstream revision.")
    result = subprocess.run(["git", "rebase", "--onto", main, base, source])
    if result.returncode:
        paths = git("diff", "--name-only", "--diff-filter=U").splitlines()
        if paths:
            git("rebase", "--abort")
            conflict(paths, f"Replay {source} from {base} onto {main}.", preview)
        sys.exit("Git could not replay the HarmonyOS commits")
    return git("rev-parse", "HEAD")


def nightly_source(stable, previous, head, main, preview):
    # On the first run of a new cycle, start with the released branch.
    # Compare both lines to the frozen Weekly on the SAME upstream tree.
    # This retains fixes made on nightly while an older Weekly was tested.
    # A maintainer can merge the release and main into nightly to resolve
    # conflicts. Replaying the original release would hit them all over again.
    if (not stable or (previous and previous["base"] == tag(stable)) or
            git("merge-base", stable["commit"], head) == stable["commit"]):
        return replay(head, main, preview)
    released = replay(stable["commit"], main, preview)
    if head == stable["start"]:
        return released
    pending = replay(head, main, preview)
    start = replay(stable["start"], main, preview)
    result = subprocess.run(["git", "merge-tree", "--write-tree", "--name-only",
                             f"--merge-base={start}", released, pending], text=True, stdout=subprocess.PIPE)
    if result.returncode == 1:
        conflict(result.stdout.split("\n\n")[0].splitlines()[1:],
                 f"Reconcile {tag(stable)} with nightly {head} on {main}.", preview)
    result.check_returncode()
    tree = result.stdout.strip()
    if tree == git("rev-parse", released + "^{tree}"):
        return released
    return commit_tree(tree, released, "ohos: retain pending nightly changes",
                       "Keep compatibility fixes introduced after the selected weekly snapshot.")


def sync_main(preview):
    # Never turn a divergent mirror into a merge branch.
    git("fetch", "--no-tags", f"https://github.com/{UPSTREAM}.git", "refs/heads/main")
    upstream = git("rev-parse", "FETCH_HEAD")
    git("merge-base", "--is-ancestor", "origin/main", upstream)
    if preview:
        return upstream
    if git("diff", "--name-only", "--no-renames", "origin/main", upstream, "--", ".github/workflows/"):
        # Only the isolated mirror job can write workflows. Plan against the
        # exact same commit it will fast-forward to before the HAP build.
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print(f"workflow_sha={upstream}", file=out)
        return upstream
    api("merge-upstream", "POST", branch="main")
    git("fetch", "--no-tags", "origin", "refs/heads/main")
    main = git("rev-parse", "FETCH_HEAD")
    if main != upstream:
        git("fetch", "--no-tags", f"https://github.com/{UPSTREAM}.git", "refs/heads/main")
        git("merge-base", "--is-ancestor", main, "FETCH_HEAD")
        git("merge-base", "--is-ancestor", upstream, main)
    return main


def plan(operation):
    head = git("rev-parse", "origin/nightly")
    if head != os.environ["GITHUB_SHA"]:
        sys.exit("Nightly advanced. Start a fresh run.")
    history = list(releases())
    published = [b for item, b in history if not item["draft"]]
    stable = max((b for b in published if b["channel"] == "Release"), key=lambda b: b["code"], default=None)
    previous = max((b for b in published if b["channel"] == "Nightly"), key=lambda b: b["code"], default=None)
    today = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).date()
    if operation == "publish":
        stable = promote(history, stable)
        operation = "nightly"
    if not stable and operation in ("nightly", "weekly"):
        print("Waiting for the first approved release.")
        return
    branch = "nightly"
    if operation in ("nightly", "check"):
        preview = operation == "check"
        main = sync_main(preview)
        if not preview:
            for issue in pages("issues?state=open&"):
                if issue["user"]["login"] == "github-actions[bot]" and BLOCKED in (issue["body"] or ""):
                    print("Paused at", issue["html_url"])
                    return
        source = nightly_source(stable, previous, head, main, preview)
        git("merge-base", "--is-ancestor", main, source)
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
            print(review(dict(channel="Nightly", commit=source, upstream=main), stable), file=out)
        if preview:
            print(f"Preview only. Upstream {main}, candidate {source}")
            print(git("diff", "--stat", main, source))
            return
        channel = "Nightly"
        start = source
        git("update-ref", "refs/ohos/candidate", source)
        git("bundle", "create", str(TEMP / "nightly.bundle"), "refs/ohos/candidate", "^" + main)
    elif operation == "weekly":
        channel = "Weekly"
        saturday = today - datetime.timedelta(days=(today.weekday() - 5) % 7)
        branch = f"weekly-{saturday:%Y%m%d}"
        if any(b["branch"] == branch and b["channel"] == channel for b in published):
            print(branch, "already published")
            return
        if (not previous or previous["base"] != tag(stable) or
                (today - datetime.date.fromisoformat(previous["date"])).days >= 7):
            sys.exit("No successful Nightly from this cycle in the past week")
        source = start = previous["commit"]
        main = previous["upstream"]
    elif operation in ("candidate", "notes"):
        channel = "Release"
        if stable:
            branch = os.environ["WEEKLY"]
            if not re.fullmatch(r"weekly-[0-9]{8}", branch):
                sys.exit("Choose the weekly-YYYYMMDD branch containing the fixes")
            snapshot = next((b for b in published if b["branch"] == branch and b["channel"] == "Weekly"), None)
            if not snapshot:
                sys.exit("No published Weekly for that branch")
            start = snapshot["commit"]
        else:
            start = head
        source = git("rev-parse", f"origin/{branch}")
        git("merge-base", "--is-ancestor", start, source)
        main = git("merge-base", "origin/main", source)
    else:
        sys.exit("Unknown operation")

    version, code = next_version(channel, history, stable)
    build = dict(channel=channel, version=version, code=code, date=today.isoformat(),
                 commit=source, branch=branch, upstream=main, start=start,
                 base=tag(stable) if stable else "")
    if channel == "Release":
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
            print(review(build, stable), file=out)
        if operation == "notes":
            return
    print(json.dumps(build))
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        print("build=" + json.dumps(build, separators=(",", ":")), file=out)


def finish(build):
    history = list(releases())
    stable = max((b for r, b in history if not r["draft"] and b["channel"] == "Release"),
                 key=lambda b: b["code"], default=None)
    if build["base"] != (tag(stable) if stable else ""):
        sys.exit("The release baseline changed while building")
    channel = build["channel"]
    sha = build["commit"]
    branch = build["branch"]
    hap = TEMP / "hap" / "magpie-unsigned.hap"
    build["digest"] = "sha256:" + hashlib.sha256(hap.read_bytes()).hexdigest()
    build["file"] = f'magpie-hm-{build["version"]}-arm64-unsigned.hap'
    artifact = hap.rename(hap.with_name(build["file"]))
    if channel == "Nightly":
        git("bundle", "unbundle", str(TEMP / "nightly.bundle"))
        expected = os.environ["GITHUB_SHA"]
        git("push", "origin", f"--force-with-lease=refs/heads/nightly:{expected}", f"{sha}:refs/heads/nightly")
    elif channel == "Weekly":
        git("push", "origin", f"{sha}:refs/heads/{branch}")
    else:
        if api(f"branches/{branch}")["commit"]["sha"] != sha:
            sys.exit("Candidate branch changed during the build")

    draft = channel == "Release"
    ref = f'candidate-{build["version"]}-{build["code"]}' if draft else tag(build)
    options = ["--draft"] if draft else ["--latest=false"]
    if channel == "Nightly":
        options.append("--prerelease")
    body = notes(build, stable) + f"\n\n{MARK}{json.dumps(build, separators=(',', ':'))} -->"
    print(run("gh", "release", "create", ref, str(artifact), "--repo", REPO, "--target", sha,
              "--title", title(build), "--notes-file", "-", *options, data=body))
    item = next(r for r, b in releases() if r["tag_name"] == ref)
    check_asset(item, build)
    if item["draft"] != draft or item["prerelease"] != (channel == "Nightly"):
        sys.exit("Unexpected release state")
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
        print(f'[{title(build)}]({item["html_url"]}) · {build["digest"]}', file=out)
        if draft:
            print(f'\nDraft ID for manual publication: **{item["id"]}**', file=out)
    if channel == "Nightly":
        # Leave the last good download in place until its replacement exists.
        for old, metadata in history:
            if (old["prerelease"] and not old["draft"] and metadata["channel"] == "Nightly"
                    and old["tag_name"] == tag(metadata) and metadata["code"] < build["code"]):
                run("gh", "release", "delete", old["tag_name"], "--cleanup-tag", "--yes", "--repo", REPO)


if __name__ == "__main__":
    if os.environ.get("GITHUB_REPOSITORY") != REPO or os.environ.get("GITHUB_REF") != "refs/heads/nightly":
        sys.exit("Run the HarmonyOS workflow on nightly")
    if sys.argv[1] == "finish":
        finish(json.loads(os.environ["OHOS_BUILD"]))
    else:
        plan(sys.argv[1])

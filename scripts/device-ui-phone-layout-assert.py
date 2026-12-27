"""Check measured ArkUI bounds in a phone mock capture directory."""
import argparse
import json
import re
from pathlib import Path


def walk(node):
    yield node["attributes"]
    for child in node["children"]:
        yield from walk(child)


def process_height(path, density):
    def find(node):
        if node["attributes"]["type"] == "Button" and any(
                a.get("text") == "工作过程" for a in walk(node)):
            return node["attributes"]["bounds"]
        for child in node["children"]:
            match = find(child)
            if match:
                return match
        return None

    for tree in json.loads(path.read_text(encoding="utf-8-sig")):
        bounds = find(tree)
        if bounds:
            _, y, _, bottom = map(int, re.findall(r"-?\d+", bounds))
            return (bottom - y) / density
    raise ValueError(f"No process control in {path}")


def verify(root, density):
    count = 0
    for theme in ("light", "dark"):
        def scene(state, screen="conversation"):
            path = root / f"{state}-{theme}-{screen}" / "layout.json"
            trees = json.loads(path.read_text(encoding="utf-8-sig"))
            return {a["id"]: [int(x) / density for x in re.findall(r"-?\d+", a["bounds"])]
                    for tree in trees for a in walk(tree) if a["id"]}

        def check(actual, expected, label):
            nonlocal count
            if abs(actual - expected) > 2 / density:
                raise ValueError(f"{theme} {label}: expected {expected}vp, got {actual:.2f}vp")
            count += 1

        process = root / f"completed-{theme}-process" / "layout.json"
        check(process_height(process, density), 44, "process toggle")
        if theme == "dark":
            disclosure = root / "disclosure-process-diff-dark-disclosure" / "layout.json"
            check(process_height(disclosure, density), 44, "disclosure toggle")
        chat = scene("completed")
        left, _, right, _ = chat["conversation-composer"]
        check(left, 16, "composer left")
        check(right, chat["workspace-utility-more"][2], "composer right alignment")
        for key in ("permission-chip", "composer-send"):
            x, y, r, b = chat[key]
            check(r - x, 44, key)
            check(b - y, 44, key)
        for state, screen, key, height in (
            ("interaction-approval", "conversation", "approval-allow-once", 44),
            ("interaction-approval", "conversation", "approval-reject", 44),
            ("interaction-question", "conversation", "question-skip", 44),
            ("interaction-question", "conversation", "question-submit", 44),
            ("dock-queue-many", "conversation", "queue-expand", 44),
            ("live-change", "conversation", "composer-stop", 44),
            ("completed", "settings", "settings-open-dsh", 48),
            ("completed", "browser", "file-entry-docs", 48),
            ("document-preview", "preview", "document-close", 44),
            ("iteration-notice", "launch", "iteration-notice-confirm", 48),
            ("subagent-continuable", "subagent", "workspace-subagent-back", 44),
            ("plan-subagent", "lineage", "subagent-row-showcase-child-continuable", 52),
            ("plugins-list", "plugins", "plugin-install-@dsh/code-search", 44),
            ("automation-list", "automation", "automation-task-automation-review", 76),
            ("completed", "sidebar", "sidebar-new-session", 44),
            ("more-actions", "more", "sidebar-more", 44),
        ):
            _, y, _, b = scene(state, screen)[key]
            check(b - y, height, key)
    print(f"Passed {count} phone geometry checks at default font scale")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--density", type=float, required=True)
    args = parser.parse_args()
    verify(args.root, args.density)

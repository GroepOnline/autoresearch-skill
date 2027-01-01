"""Require the preview's root context to track the package files contract."""
import json
from pathlib import Path
import shlex
import unittest

ROOT = Path(__file__).resolve().parents[1]
DOCKERFILE = ROOT / "preview/Dockerfile"
IGNORE = DOCKERFILE.with_name("Dockerfile.dockerignore")
PACKAGE = ROOT / "package.json"
DENY = {"**/.git", "**/node_modules", "**/.env", "**/.env.*", "**/*.env",
        "**/.npmrc", "**/*.pem", "**/*.key", "**/*.log", "**/dist",
        "**/coverage", "**/__pycache__"}


def check_context(dockerfile, ignore, package):
    sources = set()
    for line in dockerfile.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = shlex.split(line)
        if parts[0].upper() == "ADD":
            raise ValueError("ADD needs context review")
        if parts[0].upper() == "COPY" and not parts[1].startswith("--from="):
            if any(part.startswith("--") for part in parts[1:]):
                raise ValueError("unreviewed COPY flags")
            sources.update(parts[1:-1])
    if sources != {"package.json", "package-lock.json", ".", "preview/smoke.sh"}:
        raise ValueError(f"unreviewed COPY inputs: {sources}")
    expected = {"!package.json", "!package-lock.json", "!.gitignore",
                "!preview", "!preview/smoke.sh"}
    for entry in package["files"]:
        if entry.endswith("/"):
            parent = entry.rstrip("/")
            expected.update({f"!{parent}", f"!{parent}/**"})
        elif entry.startswith("scripts/") and "*" in entry:
            expected.update({"!scripts", f"!{entry}"})
        elif "/" not in entry and "*" not in entry:
            expected.add(f"!{entry}")
        else:
            raise ValueError(f"new package files pattern requires context review: {entry}")
    patterns = [line.strip() for line in ignore.splitlines()
                if line.strip() and not line.startswith("#")]
    if not patterns or patterns[0] != "**":
        raise ValueError("default deny required")
    exclusions = [p for p in patterns if not p.startswith("!")]
    expected_exclusions = DENY | {"**", "scripts/**", "preview/**"}
    if len(exclusions) != len(expected_exclusions) or set(exclusions) != expected_exclusions:
        raise ValueError("context exclusions differ from the declared file contract")
    reopens = [p for p in patterns if p.startswith("!")]
    if len(reopens) != len(expected) or set(reopens) != expected:
        raise ValueError("package allowlist differs from the declared file contract")
    for parent in ("scripts", "preview"):
        parent_index = patterns.index(f"!{parent}")
        close_index = patterns.index(f"{parent}/**")
        if parent_index >= close_index or any(
            patterns.index(p) <= close_index for p in expected if p.startswith(f"!{parent}/")
        ):
            raise ValueError(f"invalid {parent} reopen order")
    last_allow = max(patterns.index(p) for p in expected)
    for entry in DENY:
        if entry not in patterns or patterns.index(entry) <= last_allow:
            raise ValueError(f"missing late exclusion: {entry}")


class PreviewContextTests(unittest.TestCase):
    def setUp(self):
        self.dockerfile = DOCKERFILE.read_text()
        self.ignore = IGNORE.read_text()
        self.package = json.loads(PACKAGE.read_text())

    def test_exact_context(self):
        check_context(self.dockerfile, self.ignore, self.package)

    def test_new_package_file_requires_context_review(self):
        with self.assertRaises(ValueError):
            check_context(self.dockerfile, self.ignore,
                          {**self.package, "files": [*self.package["files"], "new.ts"]})

    def test_new_copy_requires_review(self):
        with self.assertRaises(ValueError):
            check_context(self.dockerfile + "\nCOPY extra /extra\n", self.ignore, self.package)

    def test_extra_exclusions_cannot_hide_required_inputs(self):
        for exclusion in ("package-lock.json", "extensions/autoresearch/index.ts",
                          "CHANGELOG.md", "**/package.json", "**",
                          "scripts/**", "**/.env"):
            with self.subTest(exclusion=exclusion), self.assertRaises(ValueError):
                check_context(self.dockerfile, f"{self.ignore}\n{exclusion}\n", self.package)

    def test_lost_or_reopened_secret_exclusion_fails(self):
        for bad in (self.ignore.replace("**/.env\n", ""), self.ignore + "\n!other-secret.env\n",
                    self.ignore + "\n!extensions/**\n"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                check_context(self.dockerfile, bad, self.package)


if __name__ == "__main__":
    unittest.main()

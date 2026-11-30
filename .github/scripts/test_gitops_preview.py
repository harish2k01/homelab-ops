"""Checks for the live-to-sync preview exposed in pull request comments."""
import copy
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import yaml
import gitops as g


spec = importlib.util.spec_from_file_location("preview_presentation", Path(__file__).with_name("gitops-pr-preview.py"))
preview = importlib.util.module_from_spec(spec)
spec.loader.exec_module(preview)


def resource(name, version="1"):
    return {"apiVersion": "v1", "kind": "ConfigMap", "metadata": {"name": name, "namespace": "demo"},
            "data": {"version": version}}


def claim(name):
    return {"apiVersion": "v1", "kind": "PersistentVolumeClaim", "metadata": {"name": name, "namespace": "demo"},
            "spec": {"resources": {"requests": {"storage": "1Gi"}}}}


def entry(resources, *, deleted=False):
    document = {"apiVersion": "argoproj.io/v1alpha1", "kind": "Application", "metadata": {"name": "demo"},
                "spec": {"destination": {"server": "https://kubernetes.default.svc", "namespace": "demo"}}}
    side = {"document": document, "resources": resources}
    return {"name": "demo", "action": "delete" if deleted else "update", "notices": [],
            "before": side, "after": None if deleted else copy.deepcopy(side)}


class Renderer:
    def __init__(self, *args):
        self.identities = []

    def render(self, app, **kwargs):
        return copy.deepcopy(app["resources"])


class LivePreviewTests(unittest.TestCase):
    def evaluate(self, app_entry, live, *, offline=False, failure=None):
        app = copy.deepcopy(app_entry["before"]["document"])
        app["status"] = {"resources": [{"group": "", "kind": "ConfigMap", "namespace": "demo", "name": "sample"}]}
        data = {"base": "base-sha", "head": "proposed-sha", "repository": "https://github.com/example/ops",
                "applications": [app_entry]}
        def diff(before, after, *labels):
            return "resource fields changed\n" if any(g.change_counts(before, after).values()) else ""
        # No cluster in tests: built-in kinds (such as a PersistentVolumeClaim)
        # resolve from the fixed table instead of API discovery.
        with tempfile.TemporaryDirectory() as temp, patch.object(preview, "inventory", return_value={"demo": app}), \
                patch.object(g.ScopeRegistry, "discover", lambda self, cluster: None), \
                patch.object(g, "Renderer", Renderer), patch.object(g, "manifest_diff", side_effect=diff), \
                patch.object(g, "preview_sync", create=True,
                             side_effect=lambda live_app, proposed_doc, live, target: (live, target, [], [])), \
                patch.object(g, "argo", side_effect=failure, return_value=yaml.safe_dump_all(live)):
            return data, preview.evaluate(Path(temp), data, Path(temp), offline=offline)

    def test_counts_and_comment_describe_live_not_base(self):
        data, rows = self.evaluate(entry([resource("shared", "2"), resource("new")]),
                                   [resource("shared"), resource("old")])
        self.assertEqual(rows[0]["resourceCounts"], {"added": 1, "deleted": 1, "modified": 1})
        body = preview.render_comment(data, rows)
        self.assertIn("| `demo` | 1 | 1 | 1 | 0 | Changes after sync |", body)
        self.assertEqual(body.count("```diff"), 1)
        for unwanted in ("base-sha", "proposed-sha", "Revision", "PR head", "base → proposed", "Application configuration"):
            self.assertNotIn(unwanted, body)

    def test_unchanged_resources_have_no_empty_block(self):
        data, rows = self.evaluate(entry([resource("same")]), [resource("same")])
        body = preview.render_comment(data, rows)
        self.assertIn("No resource changes after sync", body)
        self.assertNotIn("```", body)

    def test_deleted_application_warns_about_data_it_removes(self):
        data, rows = self.evaluate(entry([resource("same")], deleted=True), [resource("same"), claim("data")])
        self.assertEqual(rows[0]["resourceCounts"]["deleted"], 2)
        self.assertEqual(rows[0]["result"], "Application and its resources deleted")
        body = preview.render_comment(data, rows)
        self.assertIn("Deletes data", body)
        self.assertIn("PersistentVolumeClaim demo/data", body)

    def test_kept_claims_are_not_reported_as_data_loss(self):
        data, rows = self.evaluate(entry([claim("data")]), [claim("data")])
        self.assertNotIn("destructive", rows[0])
        self.assertNotIn("Deletes data", preview.render_comment(data, rows))

    def adopt(self, old_removed):
        """demo proposes a ConfigMap that the live Application old tracks."""
        demo = entry([resource("shared")])
        old_doc = copy.deepcopy(demo["before"]["document"])
        old_doc["metadata"]["name"] = "old"
        old_side = {"document": old_doc, "resources": [resource("shared")]}
        apps = [demo]
        if old_removed:
            apps.append({"name": "old", "action": "delete", "notices": [], "before": old_side, "after": None})
        live_apps = {}
        for name, document in (("demo", demo["before"]["document"]), ("old", old_doc)):
            live_apps[name] = {**copy.deepcopy(document), "status": {"resources": []}}
        live_apps["old"]["status"]["resources"] = [{"group": "", "kind": "ConfigMap", "namespace": "demo", "name": "shared"}]
        data = {"base": "b", "head": "h", "repository": "https://github.com/example/ops", "applications": apps}
        with tempfile.TemporaryDirectory() as temp, patch.object(preview, "inventory", return_value=live_apps),                 patch.object(g, "Renderer", Renderer), patch.object(g, "manifest_diff", return_value=""),                 patch.object(g, "preview_sync", create=True,
                             side_effect=lambda live_app, proposed_doc, live, target: (live, target, [], [])),                 patch.object(g, "argo", return_value=yaml.safe_dump_all([resource("shared")])):
            return {row["name"]: row for row in preview.evaluate(Path(temp), data, Path(temp))}

    def test_rename_hands_resources_over_with_a_warning(self):
        rows = self.adopt(True)
        self.assertFalse(rows["demo"].get("error"), rows["demo"].get("error"))
        self.assertTrue(any("Takes over 1 resources from old" in n for n in rows["demo"]["notices"]),
                        rows["demo"]["notices"])

    def test_resources_of_a_kept_application_are_not_adopted(self):
        rows = self.adopt(False)
        self.assertIn("already tracked by old", rows["demo"].get("error", ""))

    def test_cascaded_deletion_counts_live_resources(self):
        _, rows = self.evaluate(entry([resource("old")], deleted=True), [resource("same"), resource("other")])
        self.assertEqual(rows[0]["resourceCounts"]["deleted"], 2)

    def test_failed_live_read_is_not_zero_changes(self):
        data, rows = self.evaluate(entry([resource("same")]), [], failure=g.GitOpsError("live read unavailable"))
        body = preview.render_comment(data, rows)
        self.assertIn("| `demo` | — | — | — | — | FAILED |", body)
        self.assertIn("live read unavailable", body)
        self.assertNotIn("```", body)

    def test_offline_never_claims_live_counts(self):
        data, rows = self.evaluate(entry([resource("same")]), [], offline=True)
        body = preview.render_comment(data, rows, offline=True)
        self.assertNotIn("resourceCounts", rows[0])
        self.assertIn("Live comparison unavailable", body)
        self.assertNotIn("| 0 | 0 | 0 |", body)

    def test_truncated_comment_keeps_full_diff_link_and_summary(self):
        rows = [{"name": f"app-{i}", "result": "Changes after sync", "resourceCounts": {"added": 1, "deleted": 2, "modified": 3},
                 "liveDiff": "x" * 20000, "error": "", "notices": []} for i in range(10)]
        body = preview.render_comment({}, rows)
        self.assertLess(len(body), 60000)
        self.assertIn("| `app-9` | 1 | 2 | 3 | 0 |", body)
        self.assertIn("Some resource details are omitted", body)
        self.assertIn("[Full diff]({{GITOPS_PREVIEW_ARTIFACT_URL}})", body)


if __name__ == "__main__":
    unittest.main()

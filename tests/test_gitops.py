"""Static checks for gitops/: run with `pytest tests/` (needs helm + kubectl on PATH).

These pin the behaviours a reviewer can't see by reading one file: label-driven
generators, project fences, the freeze window's break-glass, add-on ordering,
and teardown safety (PVCs deleted with the app)."""

import pathlib
import subprocess

import pytest
import yaml

ROOT = pathlib.Path(__file__).resolve().parents[1]
GITOPS = ROOT / "gitops"
REGIONS = ["ap-south-1", "us-east-1"]


def docs(path: pathlib.Path):
    return [d for d in yaml.safe_load_all(path.read_text()) if d]


def render_addons(**values) -> list[dict]:
    args = ["helm", "template", "addons", str(GITOPS / "addons")]
    for k, v in values.items():
        args += ["--set", f"{k}={v}"]
    return [d for d in yaml.safe_load_all(subprocess.check_output(args, text=True)) if d]


def kustomize(region: str) -> list[dict]:
    out = subprocess.check_output(["kubectl", "kustomize", str(GITOPS / "apps/ecommerce/overlays" / region)], text=True)
    return [d for d in yaml.safe_load_all(out) if d]


def projects() -> dict:
    return {d["metadata"]["name"]: d for d in docs(GITOPS / "root/projects.yaml")}


def appsets() -> list[dict]:
    return [d for f in sorted((GITOPS / "root").glob("appset-*.yaml")) for d in docs(f)]


def test_appsets_use_go_templates_and_cluster_generator():
    sets = appsets()
    assert {s["metadata"]["name"] for s in sets} == {"cluster-addons", "ecommerce"}
    for s in sets:
        assert s["spec"]["goTemplate"] is True
        assert s["spec"]["goTemplateOptions"] == ["missingkey=error"]
        assert "clusters" in s["spec"]["generators"][0]
        assert s["spec"]["template"]["spec"]["project"] in projects()


def test_ecommerce_selects_by_label_and_region_overlay():
    s = next(a for a in appsets() if a["metadata"]["name"] == "ecommerce")
    assert s["spec"]["generators"][0]["clusters"]["selector"]["matchLabels"] == {"workload/ecommerce": "true"}
    assert s["spec"]["template"]["spec"]["source"]["path"].endswith('{{index .metadata.labels "region"}}')
    assert "resources-finalizer.argocd.argoproj.io" in s["spec"]["template"]["metadata"]["finalizers"]


def test_workloads_project_is_namespaced_only():
    w = projects()["workloads"]["spec"]
    assert w["clusterResourceWhitelist"] == [{"group": "", "kind": "Namespace"}]
    assert all(d["namespace"] == "ecommerce-*" for d in w["destinations"])


def test_freeze_window_keeps_break_glass_and_targets_spokes_only():
    windows = projects()["workloads"]["spec"]["syncWindows"]
    assert windows, "expected a sync window"
    for w in windows:
        assert w["kind"] == "deny"
        assert w["manualSync"] is True
        assert w["clusters"] == ["mcgitops-spoke-*"]


def test_addons_waves_order_crds_before_controllers():
    waves = {d["metadata"]["name"]: int(d["metadata"]["annotations"]["argocd.argoproj.io/sync-wave"]) for d in render_addons()}
    assert waves["in-cluster-prometheus-crds"] == 0
    assert waves["in-cluster-storage"] == waves["in-cluster-metrics-server"] == waves["in-cluster-cert-manager"] == 1
    assert waves["in-cluster-aws-lbc"] == 2  # after cert-manager, which issues its webhook cert


def test_monitoring_only_when_labelled():
    assert not any(d["metadata"]["name"].endswith("-monitoring") for d in render_addons())
    mon = [d for d in render_addons(monitoring="true") if d["metadata"]["name"].endswith("-monitoring")]
    assert len(mon) == 1 and mon[0]["spec"]["source"]["helm"]["valuesObject"]["crds"]["enabled"] is False


def test_lbc_gets_per_cluster_values():
    apps = render_addons(**{"cluster.name": "mcgitops-spoke-use1", "cluster.awsName": "mcgitops-spoke-use1",
                            "cluster.region": "us-east-1", "cluster.vpcId": "vpc-123"})
    lbc = next(d for d in apps if d["metadata"]["name"] == "mcgitops-spoke-use1-aws-lbc")
    v = lbc["spec"]["source"]["helm"]["valuesObject"]
    assert (v["clusterName"], v["region"], v["vpcId"]) == ("mcgitops-spoke-use1", "us-east-1", "vpc-123")
    assert lbc["spec"]["destination"]["name"] == "mcgitops-spoke-use1"
    # Regression: helm-generated webhook certs drift between renders under GitOps.
    assert v["enableCertManager"] is True
    assert "ignoreDifferences" not in lbc["spec"]


def test_platform_project_allows_every_addon_source():
    repos = set(projects()["platform"]["spec"]["sourceRepos"])
    for d in render_addons(monitoring="true"):
        assert d["spec"]["source"]["repoURL"] in repos, d["metadata"]["name"]


def test_every_addon_app_cascades_and_stays_in_platform_project():
    for d in render_addons(monitoring="true"):
        assert d["spec"]["project"] == "platform"
        assert d["metadata"]["finalizers"] == ["resources-finalizer.argocd.argoproj.io"]


@pytest.mark.parametrize("region", REGIONS)
def test_overlay_pins_images_and_deletes_pvcs(region):
    objs = kustomize(region)
    images = {c["image"] for o in objs if o["kind"] == "Deployment" for c in o["spec"]["template"]["spec"]["containers"]}
    assert {i for i in images if "vinay9838" in i} == {
        "docker.io/vinay9838/ecommerce-api:sha-d6762bd",
        "docker.io/vinay9838/ecommerce-frontend:sha-d6762bd",
    }
    redis = next(o for o in objs if o["kind"] == "StatefulSet")
    assert redis["spec"]["persistentVolumeClaimRetentionPolicy"]["whenDeleted"] == "Delete"
    assert all(o["metadata"].get("namespace", "ecommerce-dev") == "ecommerce-dev" for o in objs if o["kind"] != "Namespace")


def test_hub_overlay_caps_autoscaling():
    hpa = {r: next(o for o in kustomize(r) if o["kind"] == "HorizontalPodAutoscaler") for r in REGIONS}
    assert hpa["ap-south-1"]["spec"]["maxReplicas"] == 4
    assert hpa["us-east-1"]["spec"]["maxReplicas"] == 8

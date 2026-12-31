impl driver -> dyn Driver | None {
    named = os.environ.get("SANDJAC_DRIVER", "").strip();
    if named == "fake" and os.environ.get("SANDJAC_ALLOW_FAKE", "") == "1" {
        return Fake();
    }
    if named == "gvisor" {
        return Container(runtime="runsc");
    }
    if named == "docker" and os.environ.get("SANDJAC_ALLOW_CONTAINER", "") == "1" {
        return Container(runtime="runc");
    }
    return None;
}

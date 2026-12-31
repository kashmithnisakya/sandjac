impl driver -> dyn Driver | None {
    named = os.environ.get("SANDJAC_DRIVER", "").strip();
    if named == "fake" and os.environ.get("SANDJAC_ALLOW_FAKE", "") == "1" {
        return Fake();
    }
    return None;
}

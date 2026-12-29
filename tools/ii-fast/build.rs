fn main() {
    println!("cargo:rerun-if-changed=src/c/atspi_shim.c");
    println!("cargo:rerun-if-changed=src/c/bluez_agent_shim.c");
    println!("cargo:rerun-if-changed=protocols/input-method-unstable-v2.xml");

    let atspi = pkg_config::Config::new()
        .cargo_metadata(false)
        .probe("atspi-2")
        .expect("atspi-2 development library is required");
    let gio = pkg_config::Config::new()
        .cargo_metadata(false)
        .probe("gio-2.0")
        .expect("gio-2.0 development library is required");

    let mut build = cc::Build::new();
    build.file("src/c/atspi_shim.c");
    build.file("src/c/bluez_agent_shim.c");
    for inc in atspi.include_paths.iter().chain(gio.include_paths.iter()) {
        build.include(inc);
    }
    build.flag_if_supported("-Wall");
    build.flag_if_supported("-Wno-unused-parameter");
    // Emit static shim archive BEFORE dynamic pkg-config libs for GNU ld ordering.
    build.compile("ii_fast_shims");

    pkg_config::Config::new()
        .probe("atspi-2")
        .expect("atspi-2 development library is required");
    pkg_config::Config::new()
        .probe("gio-2.0")
        .expect("gio-2.0 development library is required");
}

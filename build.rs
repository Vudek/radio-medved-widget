use std::env;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-changed=assets/app.rc");
    println!("cargo:rerun-if-changed=assets/radio/tray-idle.ico");
    println!("cargo:rerun-if-changed=assets/radio/tray-medved.ico");
    println!("cargo:rerun-if-changed=assets/radio/tray-zoomer.ico");

    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    let target = env::var("TARGET").unwrap_or_default();
    let windres = if target.starts_with("x86_64") {
        "x86_64-w64-mingw32-windres"
    } else if target.starts_with("i686") {
        "i686-w64-mingw32-windres"
    } else {
        "windres"
    };
    let out_dir = PathBuf::from(env::var("OUT_DIR").unwrap());
    let obj = out_dir.join("app-resource.o");
    let manifest_dir = PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap());
    let status = Command::new(windres)
        .current_dir(&manifest_dir)
        .args(["-O", "coff", "-i", "assets/app.rc", "-o"])
        .arg(&obj)
        .status();
    match status {
        Ok(status) if status.success() => {
            println!("cargo:rustc-link-arg={}", obj.display());
        }
        Ok(status) => panic!("windres failed with status {status}"),
        Err(err) => panic!("failed to run {windres}: {err}"),
    }
}

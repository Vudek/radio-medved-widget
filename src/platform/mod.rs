//! Platform abstraction layer (GTK3/AppIndicator on Linux, Win32/winit on
//! Windows).

#[cfg(target_os = "linux")]
pub mod linux;
#[cfg(target_os = "linux")]
mod mpris;
#[cfg(target_os = "windows")]
mod smtc;
#[cfg(target_os = "windows")]
pub mod windows;

pub fn run_platform(show_initially: bool) -> Result<(), String> {
    #[cfg(target_os = "linux")]
    {
        linux::run(show_initially)
    }
    #[cfg(target_os = "windows")]
    {
        windows::run(show_initially)
    }
    #[cfg(not(any(target_os = "linux", target_os = "windows")))]
    {
        let _ = show_initially;
        Err("поддерживаются только Windows и Linux".to_string())
    }
}

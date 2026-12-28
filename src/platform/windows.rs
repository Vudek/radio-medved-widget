//! Windows backend: winit window, softbuffer presentation and native Win32 tray
//! icon/menu.

use std::num::NonZeroU32;
use std::ptr;
use std::rc::Rc;
use std::sync::OnceLock;
use std::time::{Duration, Instant};

use crossbeam_channel::{unbounded, Receiver, Sender};
use softbuffer::{Context as SoftContext, Surface as SoftSurface};
use winit::application::ApplicationHandler;
use winit::dpi::PhysicalPosition;
use winit::event::{ElementState, MouseButton, WindowEvent};
use winit::event_loop::{ActiveEventLoop, ControlFlow, EventLoop, OwnedDisplayHandle};
use winit::keyboard::{Key, NamedKey};
use winit::raw_window_handle::{HasWindowHandle, RawWindowHandle};
use winit::window::{Window, WindowLevel};

use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, WPARAM};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::UI::Shell::{
    Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NIM_MODIFY,
    NOTIFYICONDATAW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    AppendMenuW, CreatePopupMenu, CreateWindowExW, DefWindowProcW, DestroyIcon, DestroyMenu,
    DestroyWindow, GetCursorPos, GetSystemMetrics, LoadCursorW, LoadImageW, PostMessageW,
    RegisterClassW, SetForegroundWindow, TrackPopupMenu, IDC_ARROW, IMAGE_ICON, LR_DEFAULTCOLOR,
    MF_CHECKED, MF_GRAYED, MF_POPUP, MF_SEPARATOR, MF_STRING, SM_CXSCREEN, SM_CYSCREEN,
    TPM_BOTTOMALIGN, TPM_LEFTALIGN, TPM_NONOTIFY, TPM_RETURNCMD, TPM_RIGHTBUTTON, WM_APP,
    WM_CONTEXTMENU, WM_LBUTTONDBLCLK, WM_LBUTTONUP, WM_NULL, WM_RBUTTONUP, WNDCLASSW,
};

use crate::controller::Controller;
use crate::model::{Shortcut, TrayAction, TrayState, UiEvent, UiHit, WINDOW_H, WINDOW_W};
use crate::platform::smtc::MediaKeys;
use crate::ui::{self, Renderer};

const WM_TRAY: u32 = WM_APP + 1;
const TRAY_UID: u32 = 1;

static TRAY_TX: OnceLock<Sender<UiEvent>> = OnceLock::new();

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain(std::iter::once(0)).collect()
}

fn copy_wide(dst: &mut [u16], text: &str) {
    let mut encoded: Vec<u16> = text.encode_utf16().collect();
    let max = dst.len().saturating_sub(1);
    if encoded.len() > max {
        encoded.truncate(max);
    }
    dst[..encoded.len()].copy_from_slice(&encoded);
    dst[encoded.len()] = 0;
}

unsafe extern "system" fn tray_wndproc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    if msg == WM_TRAY {
        let event = (lparam as usize & 0xFFFF) as u32;
        if let Some(tx) = TRAY_TX.get() {
            match event {
                WM_LBUTTONUP | WM_LBUTTONDBLCLK => {
                    let _ = tx.send(UiEvent::TrayClick);
                }
                WM_RBUTTONUP | WM_CONTEXTMENU => {
                    let _ = tx.send(UiEvent::TrayContextMenu);
                }
                _ => {}
            }
        }
        return 0;
    }
    DefWindowProcW(hwnd, msg, wparam, lparam)
}

struct Tray {
    hwnd: HWND,
    hicon: *mut core::ffi::c_void,
    resource_id: u16,
    tooltip: String,
    added: bool,
}

impl Tray {
    fn new(tx: Sender<UiEvent>) -> Result<Self, String> {
        let _ = TRAY_TX.set(tx);
        unsafe {
            let hinstance = GetModuleHandleW(ptr::null());
            let class_name = wide("RadioMedvedTrayWindow");
            let window_name = wide("Radio Medved");
            let wndclass = WNDCLASSW {
                style: 0,
                lpfnWndProc: Some(tray_wndproc),
                cbClsExtra: 0,
                cbWndExtra: 0,
                hInstance: hinstance,
                hIcon: ptr::null_mut(),
                hCursor: LoadCursorW(ptr::null_mut(), IDC_ARROW),
                hbrBackground: ptr::null_mut(),
                lpszMenuName: ptr::null(),
                lpszClassName: class_name.as_ptr(),
            };
            RegisterClassW(&wndclass);
            let hwnd = CreateWindowExW(
                0,
                class_name.as_ptr(),
                window_name.as_ptr(),
                0,
                0,
                0,
                0,
                0,
                ptr::null_mut(),
                ptr::null_mut(),
                hinstance,
                ptr::null(),
            );
            if hwnd.is_null() {
                return Err("не удалось создать окно трея".to_string());
            }
            let mut tray = Self {
                hwnd,
                hicon: ptr::null_mut(),
                resource_id: 1,
                tooltip: "Radio Medved".to_string(),
                added: false,
            };
            tray.load_icon(1)?;
            tray.apply()?;
            Ok(tray)
        }
    }

    fn load_icon(&mut self, resource_id: u16) -> Result<(), String> {
        unsafe {
            let hinstance = GetModuleHandleW(ptr::null());
            let hicon = LoadImageW(
                hinstance,
                resource_id as usize as *const u16,
                IMAGE_ICON,
                0,
                0,
                LR_DEFAULTCOLOR,
            );
            if hicon.is_null() {
                return Err("не удалось загрузить иконку трея".to_string());
            }
            if !self.hicon.is_null() {
                DestroyIcon(self.hicon);
            }
            self.hicon = hicon;
            self.resource_id = resource_id;
            Ok(())
        }
    }

    fn apply(&mut self) -> Result<(), String> {
        unsafe {
            let mut nid: NOTIFYICONDATAW = std::mem::zeroed();
            nid.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
            nid.hWnd = self.hwnd;
            nid.uID = TRAY_UID;
            nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
            nid.uCallbackMessage = WM_TRAY;
            nid.hIcon = self.hicon;
            copy_wide(&mut nid.szTip, &self.tooltip);
            let message = if self.added { NIM_MODIFY } else { NIM_ADD };
            if Shell_NotifyIconW(message, &nid) == 0 {
                return Err("Shell_NotifyIconW завершился ошибкой".to_string());
            }
            self.added = true;
            Ok(())
        }
    }

    fn set_state(&mut self, state: &TrayState) -> Result<(), String> {
        let resource = state.icon.resource_id();
        if resource != self.resource_id || self.hicon.is_null() {
            self.load_icon(resource)?;
        }
        if self.tooltip != state.tooltip {
            self.tooltip = state.tooltip.clone();
        }
        self.apply()
    }

    fn show_context_menu(&self, state: &TrayState, selected: Option<usize>) -> Option<TrayAction> {
        unsafe {
            let menu = CreatePopupMenu();
            if menu.is_null() {
                return None;
            }
            let open = wide("Открыть Radio Medved");
            AppendMenuW(menu, MF_STRING, 100, open.as_ptr());
            let track = wide(&state.track_label);
            AppendMenuW(menu, MF_STRING | MF_GRAYED, 101, track.as_ptr());
            AppendMenuW(menu, MF_SEPARATOR, 0, ptr::null());
            let medved = wide("Medved");
            let zoomer = wide("Zoomer Radio");
            let stop = wide("Остановить эфир");
            let site = wide("Открыть radiomedved.ru");
            let update = wide(&state.update_label);
            let exit = wide("Выход");
            let medved_flags = MF_STRING | if selected == Some(0) { MF_CHECKED } else { 0 };
            let zoomer_flags = MF_STRING | if selected == Some(1) { MF_CHECKED } else { 0 };
            AppendMenuW(menu, medved_flags, 102, medved.as_ptr());
            AppendMenuW(menu, zoomer_flags, 103, zoomer.as_ptr());

            let quality_menu = CreatePopupMenu();
            if !quality_menu.is_null() {
                for (index, option) in state.qualities.iter().enumerate() {
                    let label = wide(option.label);
                    let flags = MF_STRING | if option.checked { MF_CHECKED } else { 0 };
                    AppendMenuW(quality_menu, flags, 200 + index, label.as_ptr());
                }
                let quality_label = wide("Качество вещания");
                AppendMenuW(
                    menu,
                    MF_POPUP,
                    quality_menu as usize,
                    quality_label.as_ptr(),
                );
            }
            let devices_menu = CreatePopupMenu();
            if !devices_menu.is_null() {
                for (index, entry) in state.devices.iter().enumerate() {
                    let label = wide(&entry.label);
                    let mut flags = MF_STRING;
                    if entry.checked {
                        flags |= MF_CHECKED;
                    }
                    if !entry.enabled {
                        flags |= MF_GRAYED;
                    }
                    AppendMenuW(devices_menu, flags, 300 + index, label.as_ptr());
                }
                let devices_label = wide("Устройство воспроизведения");
                AppendMenuW(
                    menu,
                    MF_POPUP,
                    devices_menu as usize,
                    devices_label.as_ptr(),
                );
            }
            AppendMenuW(menu, MF_SEPARATOR, 0, ptr::null());
            let stop_flags = MF_STRING | if selected.is_none() { MF_GRAYED } else { 0 };
            AppendMenuW(menu, stop_flags, 104, stop.as_ptr());
            AppendMenuW(menu, MF_SEPARATOR, 0, ptr::null());
            AppendMenuW(menu, MF_STRING, 106, site.as_ptr());
            let update_flags = MF_STRING | if state.update_enabled { 0 } else { MF_GRAYED };
            AppendMenuW(menu, update_flags, 107, update.as_ptr());
            AppendMenuW(menu, MF_SEPARATOR, 0, ptr::null());
            AppendMenuW(menu, MF_STRING, 105, exit.as_ptr());

            let mut point = POINT { x: 0, y: 0 };
            GetCursorPos(&mut point);
            SetForegroundWindow(self.hwnd);
            let command = TrackPopupMenu(
                menu,
                TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY | TPM_BOTTOMALIGN | TPM_LEFTALIGN,
                point.x,
                point.y,
                0,
                self.hwnd,
                ptr::null(),
            );
            PostMessageW(self.hwnd, WM_NULL, 0, 0);
            DestroyMenu(menu);
            let command = command as usize;
            match command {
                100 => Some(TrayAction::Show),
                102 => Some(TrayAction::PlayStation(0)),
                103 => Some(TrayAction::PlayStation(1)),
                104 => Some(TrayAction::Stop),
                105 => Some(TrayAction::Exit),
                106 => Some(TrayAction::OpenWebsite),
                107 => Some(if state.update_install {
                    TrayAction::InstallUpdate
                } else {
                    TrayAction::CheckUpdates
                }),
                value if (200..300).contains(&value) => state
                    .qualities
                    .get(value - 200)
                    .map(|option| TrayAction::SetQuality(option.id)),
                value if value >= 300 => state
                    .devices
                    .get(value - 300)
                    .filter(|entry| entry.enabled)
                    .map(|entry| TrayAction::SelectDevice(entry.device_id.clone())),
                _ => None,
            }
        }
    }
}

impl Drop for Tray {
    fn drop(&mut self) {
        unsafe {
            let mut nid: NOTIFYICONDATAW = std::mem::zeroed();
            nid.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
            nid.hWnd = self.hwnd;
            nid.uID = TRAY_UID;
            if self.added {
                Shell_NotifyIconW(NIM_DELETE, &nid);
            }
            if !self.hicon.is_null() {
                DestroyIcon(self.hicon);
            }
            DestroyWindow(self.hwnd);
        }
    }
}

struct App {
    controller: Controller,
    renderer: Renderer,
    tx: Sender<UiEvent>,
    rx: Receiver<UiEvent>,
    media_keys: Option<MediaKeys>,
    window: Option<Rc<Window>>,
    _context: Option<SoftContext<OwnedDisplayHandle>>,
    surface: Option<SoftSurface<OwnedDisplayHandle, Rc<Window>>>,
    tray: Option<Tray>,
    last_tray: Option<TrayState>,
    cursor: (f64, f64),
    initial_show: bool,
    exiting: bool,
    had_focus: bool,
}

impl App {
    fn new(rx: Receiver<UiEvent>, tx: Sender<UiEvent>, initial_show: bool) -> Result<Self, String> {
        let controller = Controller::new(tx.clone());
        let renderer = Renderer::new()?;
        Ok(Self {
            controller,
            renderer,
            tx,
            rx,
            media_keys: None,
            window: None,
            _context: None,
            surface: None,
            tray: None,
            last_tray: None,
            cursor: (0.0, 0.0),
            initial_show,
            exiting: false,
            had_focus: false,
        })
    }

    fn request_redraw(&self) {
        if let Some(window) = &self.window {
            window.request_redraw();
        }
    }

    fn hide_window(&mut self) {
        self.controller.close_menus();
        if let Some(window) = &self.window {
            window.set_visible(false);
        }
        self.had_focus = false;
    }

    fn show_window(&self) {
        let Some(window) = &self.window else {
            return;
        };
        let mut point = POINT { x: 0, y: 0 };
        unsafe {
            GetCursorPos(&mut point);
        }
        let screen_w = unsafe { GetSystemMetrics(SM_CXSCREEN) };
        let screen_h = unsafe { GetSystemMetrics(SM_CYSCREEN) };
        let w = WINDOW_W as i32;
        let h = WINDOW_H as i32;
        let x = (point.x - w / 2).clamp(8, (screen_w - w - 8).max(8));
        let y = if point.y > screen_h / 2 {
            (point.y - h - 12).clamp(8, (screen_h - h - 8).max(8))
        } else {
            (point.y + 12).clamp(8, (screen_h - h - 8).max(8))
        };
        window.set_outer_position(PhysicalPosition::new(x, y));
        window.set_visible(true);
        window.focus_window();
        window.request_redraw();
    }

    fn toggle_window(&mut self) {
        if let Some(window) = &self.window {
            if window.is_visible().unwrap_or(false) {
                window.set_visible(false);
                self.had_focus = false;
            } else {
                self.show_window();
            }
        }
    }

    fn apply_tray_action(&mut self, action: TrayAction) {
        match action {
            TrayAction::Show => self.show_window(),
            TrayAction::PlayStation(index) => {
                self.controller.play_station(index);
                self.show_window();
            }
            TrayAction::Stop => {
                self.controller.stop();
                self.request_redraw();
            }
            TrayAction::SetQuality(id) => {
                self.controller.set_quality_id(id);
                self.request_redraw();
            }
            TrayAction::SelectDevice(id) => {
                if self.controller.select_active_device(&id) {
                    self.request_redraw();
                }
            }
            TrayAction::OpenWebsite => self.controller.open_website(),
            TrayAction::CheckUpdates => {
                self.show_window();
                self.controller.handle_update_menu_action();
                self.request_redraw();
            }
            TrayAction::InstallUpdate => {
                self.show_window();
                self.controller.install_update();
                self.request_redraw();
            }
            TrayAction::Exit => {
                self.controller.shutdown();
                self.tray = None;
                self.exiting = true;
            }
        }
    }

    fn update_tray(&mut self) {
        if self.tray.is_none() {
            if let Ok(tray) = Tray::new(self.tx.clone()) {
                self.tray = Some(tray);
            } else {
                return;
            }
        }
        let tray_state = self.controller.tray_state();
        if self.last_tray.as_ref() == Some(&tray_state) {
            return;
        }
        if let Some(tray) = self.tray.as_mut() {
            let _ = tray.set_state(&tray_state);
            self.last_tray = Some(tray_state);
        }
    }

    fn init_media_keys(&mut self, window: &Window) {
        let hwnd = match window.window_handle().map(|handle| handle.as_raw()) {
            Ok(RawWindowHandle::Win32(handle)) => handle.hwnd.get() as *mut core::ffi::c_void,
            _ => return,
        };
        // Optional: the widget works without media keys if SMTC is unavailable.
        self.media_keys = MediaKeys::new(self.tx.clone(), hwnd)
            .map_err(|err| eprintln!("radio-medved-widget: {err}"))
            .ok();
    }

    fn redraw(&mut self) {
        let Some(window) = self.window.clone() else {
            return;
        };
        if !window.is_visible().unwrap_or(true) {
            return;
        }
        let Some(surface) = self.surface.as_mut() else {
            return;
        };
        let size = window.inner_size();
        let Some(width) = NonZeroU32::new(size.width) else {
            return;
        };
        let Some(height) = NonZeroU32::new(size.height) else {
            return;
        };
        if surface.resize(width, height).is_err() {
            return;
        }
        let Ok(frame) = self.renderer.render(&self.controller.state) else {
            return;
        };
        let Ok(mut buffer) = surface.buffer_mut() else {
            return;
        };
        if size.width == WINDOW_W as u32 && size.height == WINDOW_H as u32 {
            for (dst, src) in buffer.iter_mut().zip(frame.as_chunks::<4>().0.iter()) {
                *dst = ((src[0] as u32) << 16) | ((src[1] as u32) << 8) | (src[2] as u32);
            }
        } else {
            let fw = WINDOW_W as usize;
            let fh = WINDOW_H as usize;
            let bw = size.width as usize;
            let bh = size.height as usize;
            for y in 0..bh {
                let sy = (y * fh / bh.max(1)).min(fh - 1);
                for x in 0..bw {
                    let sx = (x * fw / bw.max(1)).min(fw - 1);
                    let idx = (sy * fw + sx) * 4;
                    buffer[y * bw + x] = ((frame[idx] as u32) << 16)
                        | ((frame[idx + 1] as u32) << 8)
                        | (frame[idx + 2] as u32);
                }
            }
        }
        let _ = buffer.present();
    }

    fn handle_pointer_down(&mut self, x: f64, y: f64) {
        let hit = ui::hit_at(x as f32, y as f32, &self.controller.state);
        match hit {
            Some(UiHit::Close) => self.hide_window(),
            Some(UiHit::Station(index)) => {
                self.controller.select_station_from_header(index);
                self.request_redraw();
            }
            Some(UiHit::PlayPause) => {
                self.controller.toggle_play_pause();
                self.request_redraw();
            }
            Some(UiHit::Quality) => {
                self.controller.toggle_quality_menu();
                self.request_redraw();
            }
            Some(UiHit::QualityOption(index)) => {
                self.controller.select_quality_index(index);
                self.request_redraw();
            }
            Some(UiHit::Preset(index)) => {
                self.controller.apply_equalizer_preset(index);
                self.request_redraw();
            }
            Some(UiHit::StationsTab) => {
                self.controller.show_stations_tab();
                self.request_redraw();
            }
            Some(UiHit::EqualizerTab) => {
                self.controller.show_equalizer_tab();
                self.request_redraw();
            }
            Some(UiHit::EqualizerPower) => {
                self.controller.toggle_equalizer_power();
                self.request_redraw();
            }
            Some(UiHit::EqualizerReset) => {
                self.controller.reset_equalizer();
                self.request_redraw();
            }
            Some(UiHit::EqBand(index)) => {
                self.controller.begin_eq_band_drag(index, y as f32);
                self.request_redraw();
            }
            Some(UiHit::EqPreamp) => {
                self.controller.begin_eq_preamp_drag(x as f32);
                self.request_redraw();
            }
            Some(UiHit::DismissMenu) => {
                self.controller.close_menus();
                self.request_redraw();
            }
            Some(UiHit::UpdateAction) => {
                self.controller.activate_update_banner_action();
                self.request_redraw();
            }
            Some(UiHit::UpdateDismiss) => {
                self.controller.dismiss_update_banner();
                self.request_redraw();
            }
            Some(UiHit::UpdateBanner) => {}
            Some(UiHit::PrevStation) => {
                self.controller.step_station(-1);
                self.request_redraw();
            }
            Some(UiHit::NextStation) => {
                self.controller.step_station(1);
                self.request_redraw();
            }
            Some(UiHit::VolumeMute) => {
                self.controller.toggle_mute();
                self.request_redraw();
            }
            Some(UiHit::VolumeSlider) => {
                self.controller.begin_volume_drag(x as f32);
                self.request_redraw();
            }
            None => {}
        }
    }

    fn drain_events(&mut self) -> bool {
        let mut dirty = false;
        while let Ok(event) = self.rx.try_recv() {
            match event {
                UiEvent::TrayClick => {
                    self.toggle_window();
                }
                UiEvent::TrayContextMenu => {
                    if let Some(tray) = &self.tray {
                        let state = self.controller.tray_state();
                        let action = tray.show_context_menu(&state, self.controller.state.selected);
                        if let Some(action) = action {
                            self.apply_tray_action(action);
                        }
                    }
                }
                UiEvent::TrayAction(action) => self.apply_tray_action(action),
                other => {
                    if self.controller.process_event(other) {
                        dirty = true;
                    }
                }
            }
        }
        if dirty {
            self.request_redraw();
        }
        dirty
    }
}

impl ApplicationHandler for App {
    fn resumed(&mut self, event_loop: &ActiveEventLoop) {
        if self.window.is_some() {
            return;
        }
        let attributes = Window::default_attributes()
            .with_title("Radio Medved")
            .with_inner_size(winit::dpi::PhysicalSize::new(
                WINDOW_W as u32,
                WINDOW_H as u32,
            ))
            .with_resizable(false)
            .with_decorations(false)
            .with_window_level(WindowLevel::AlwaysOnTop)
            .with_visible(self.initial_show);
        let window = match event_loop.create_window(attributes) {
            Ok(window) => Rc::new(window),
            Err(err) => {
                eprintln!("radio-medved-widget: окно: {err}");
                event_loop.exit();
                return;
            }
        };
        let context = match SoftContext::new(event_loop.owned_display_handle()) {
            Ok(context) => context,
            Err(err) => {
                eprintln!("radio-medved-widget: softbuffer context: {err}");
                event_loop.exit();
                return;
            }
        };
        let surface = match SoftSurface::new(&context, window.clone()) {
            Ok(surface) => surface,
            Err(err) => {
                eprintln!("radio-medved-widget: softbuffer surface: {err}");
                event_loop.exit();
                return;
            }
        };
        self.window = Some(window.clone());
        self._context = Some(context);
        self.surface = Some(surface);
        self.init_media_keys(&window);
        self.update_tray();
        if self.initial_show {
            window.focus_window();
        }
        window.request_redraw();
        event_loop.set_control_flow(ControlFlow::WaitUntil(
            Instant::now() + Duration::from_millis(50),
        ));
    }

    fn window_event(
        &mut self,
        _event_loop: &ActiveEventLoop,
        _window_id: winit::window::WindowId,
        event: WindowEvent,
    ) {
        match event {
            WindowEvent::CloseRequested => self.hide_window(),
            WindowEvent::RedrawRequested => self.redraw(),
            WindowEvent::CursorMoved { position, .. } => {
                self.cursor = (position.x, position.y);
                let x = position.x as f32;
                let y = position.y as f32;
                let hit = ui::hit_at(x, y, &self.controller.state);
                let mut dirty = self.controller.set_hover(hit);
                if self.controller.state.dragging_volume {
                    self.controller.drag_volume(x);
                    dirty = true;
                }
                if self.controller.state.eq_drag.is_some() {
                    self.controller.drag_equalizer(x, y);
                    dirty = true;
                }
                if dirty {
                    self.request_redraw();
                }
            }
            WindowEvent::CursorLeft { .. } => {
                if self.controller.set_hover(None) {
                    self.request_redraw();
                }
            }
            WindowEvent::MouseInput { state, button, .. } => {
                if button == MouseButton::Left {
                    match state {
                        ElementState::Pressed => {
                            self.handle_pointer_down(self.cursor.0, self.cursor.1);
                        }
                        ElementState::Released => {
                            self.controller.end_volume_drag();
                            self.controller.end_equalizer_drag();
                            self.request_redraw();
                        }
                    }
                }
            }
            WindowEvent::KeyboardInput { event, .. } => {
                if event.state != ElementState::Pressed {
                    return;
                }
                if event.logical_key == Key::Named(NamedKey::Escape) {
                    if self.controller.state.quality_menu_open {
                        self.controller.close_menus();
                        self.request_redraw();
                    } else if self.controller.state.equalizer_open {
                        self.controller.show_stations_tab();
                        self.request_redraw();
                    } else {
                        self.hide_window();
                    }
                    return;
                }
                if let Some(shortcut) = shortcut_for_key(&event.logical_key) {
                    self.controller.handle_shortcut(shortcut);
                    self.request_redraw();
                }
            }
            WindowEvent::Focused(true) => self.had_focus = true,
            WindowEvent::Focused(false) => {
                self.controller.end_volume_drag();
                self.controller.end_equalizer_drag();
                let hover_cleared = self.controller.state.hover.is_some();
                if hover_cleared {
                    self.controller.set_hover(None);
                }
                if self.had_focus {
                    self.hide_window();
                } else if hover_cleared {
                    self.request_redraw();
                }
            }
            WindowEvent::Resized(_) => self.request_redraw(),
            _ => {}
        }
    }

    fn about_to_wait(&mut self, event_loop: &ActiveEventLoop) {
        if self.exiting {
            event_loop.exit();
            return;
        }
        if self.controller.tick_animation(0.05) {
            self.request_redraw();
        }
        self.drain_events();
        if self.exiting {
            event_loop.exit();
            return;
        }
        if self.controller.take_exit_request() {
            self.controller.shutdown();
            self.tray = None;
            self.exiting = true;
            event_loop.exit();
            return;
        }
        if self.controller.take_update_reveal_request() {
            self.show_window();
        }
        if self.controller.lan_tick() {
            self.request_redraw();
        }
        self.update_tray();
        if let Some(media_keys) = self.media_keys.as_mut() {
            media_keys.update(&self.controller.state);
        }
        event_loop.set_control_flow(ControlFlow::WaitUntil(
            Instant::now() + Duration::from_millis(50),
        ));
    }
}

fn shortcut_for_key(key: &Key) -> Option<Shortcut> {
    match key {
        Key::Named(NamedKey::Space) => Some(Shortcut::PlayPause),
        Key::Named(NamedKey::ArrowUp) => Some(Shortcut::VolumeUp),
        Key::Named(NamedKey::ArrowDown) => Some(Shortcut::VolumeDown),
        Key::Named(NamedKey::ArrowLeft) => Some(Shortcut::PreviousStation),
        Key::Named(NamedKey::ArrowRight) => Some(Shortcut::NextStation),
        Key::Character(ch) => {
            let lower = ch.to_lowercase();
            match lower.as_str() {
                "m" | "ь" => Some(Shortcut::Mute),
                "q" | "й" => Some(Shortcut::CycleQuality),
                "1" => Some(Shortcut::SelectStation(0)),
                "2" => Some(Shortcut::SelectStation(1)),
                _ => None,
            }
        }
        _ => None,
    }
}

pub fn run(show_initially: bool) -> Result<(), String> {
    let (tx, rx) = unbounded::<UiEvent>();
    let mut app = App::new(rx, tx, show_initially)?;
    let event_loop = EventLoop::new().map_err(|err| format!("event loop: {err}"))?;
    event_loop
        .run_app(&mut app)
        .map_err(|err| format!("event loop: {err}"))?;
    app.controller.shutdown();
    Ok(())
}

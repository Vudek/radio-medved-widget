//! Linux backend: GTK3 window, Cairo presentation and AppIndicator tray menu.

use std::cell::RefCell;
use std::fs;
use std::rc::Rc;
use std::time::Duration;

use crossbeam_channel::{unbounded, Sender};
use gtk::prelude::*;
use gtk::{gdk, glib};
use libappindicator::{AppIndicator, AppIndicatorStatus};

use crate::controller::Controller;
use crate::model::{
    Shortcut, TrayAction, TrayIconKind, TrayState, UiEvent, UiHit, WINDOW_H, WINDOW_W,
};
use crate::platform::mpris::MediaKeys;
use crate::ui::{self, Renderer};

pub fn run(show_initially: bool) -> Result<(), String> {
    gtk::init().map_err(|err| format!("gtk init: {err}"))?;

    let (tx, rx) = unbounded::<UiEvent>();
    let controller = Rc::new(RefCell::new(Controller::new(tx.clone())));
    let renderer = Rc::new(RefCell::new(Renderer::new()?));

    let window = gtk::Window::new(gtk::WindowType::Toplevel);
    window.set_title("Radio Medved");
    window.set_default_size(WINDOW_W as i32, WINDOW_H as i32);
    window.set_decorated(false);
    window.set_resizable(false);
    window.set_keep_above(true);
    window.set_skip_taskbar_hint(true);
    window.set_skip_pager_hint(true);
    window.set_type_hint(gdk::WindowTypeHint::Utility);
    window.set_accept_focus(true);
    window.set_focus_on_map(true);

    let area = gtk::DrawingArea::new();
    area.set_size_request(WINDOW_W as i32, WINDOW_H as i32);
    area.add_events(
        gdk::EventMask::BUTTON_PRESS_MASK
            | gdk::EventMask::BUTTON_RELEASE_MASK
            | gdk::EventMask::POINTER_MOTION_MASK
            | gdk::EventMask::BUTTON1_MOTION_MASK
            | gdk::EventMask::KEY_PRESS_MASK
            | gdk::EventMask::ENTER_NOTIFY_MASK
            | gdk::EventMask::LEAVE_NOTIFY_MASK,
    );
    area.set_can_focus(true);
    window.add(&area);

    {
        let controller = controller.clone();
        let renderer = renderer.clone();
        area.connect_draw(move |_, cr| {
            let state = controller.borrow();
            let frame = match renderer.borrow_mut().render(&state.state) {
                Ok(frame) => frame,
                Err(_) => return glib::Propagation::Proceed,
            };
            let mut bgra = vec![0u8; (WINDOW_W as usize) * (WINDOW_H as usize) * 4];
            for (dst, src) in bgra
                .as_chunks_mut::<4>()
                .0
                .iter_mut()
                .zip(frame.as_chunks::<4>().0.iter())
            {
                dst[0] = src[2];
                dst[1] = src[1];
                dst[2] = src[0];
                dst[3] = 0;
            }
            if let Ok(surface) = gtk::cairo::ImageSurface::create_for_data(
                bgra,
                gtk::cairo::Format::Rgb24,
                WINDOW_W as i32,
                WINDOW_H as i32,
                (WINDOW_W as i32) * 4,
            ) {
                let _ = cr.set_source_surface(&surface, 0.0, 0.0);
                let _ = cr.paint();
            }
            glib::Propagation::Proceed
        });
    }

    {
        let controller = controller.clone();
        let area_press = area.clone();
        let window_press = window.clone();
        area.connect_button_press_event(move |_, event| {
            area_press.grab_focus();
            if event.button() != 1 {
                return glib::Propagation::Proceed;
            }
            let (x, y) = event.position();
            let hit = {
                let ctrl = controller.borrow();
                ui::hit_at(x as f32, y as f32, &ctrl.state)
            };
            match hit {
                Some(UiHit::Close) => {
                    controller.borrow_mut().close_menus();
                    window_press.hide();
                }
                Some(UiHit::Station(index)) => {
                    controller.borrow_mut().select_station_from_header(index);
                    area_press.queue_draw();
                }
                Some(UiHit::PlayPause) => {
                    controller.borrow_mut().toggle_play_pause();
                    area_press.queue_draw();
                }
                Some(UiHit::Quality) => {
                    controller.borrow_mut().toggle_quality_menu();
                    area_press.queue_draw();
                }
                Some(UiHit::QualityOption(index)) => {
                    controller.borrow_mut().select_quality_index(index);
                    area_press.queue_draw();
                }
                Some(UiHit::Preset(index)) => {
                    controller.borrow_mut().apply_equalizer_preset(index);
                    area_press.queue_draw();
                }
                Some(UiHit::StationsTab) => {
                    controller.borrow_mut().show_stations_tab();
                    area_press.queue_draw();
                }
                Some(UiHit::EqualizerTab) => {
                    controller.borrow_mut().show_equalizer_tab();
                    area_press.queue_draw();
                }
                Some(UiHit::EqualizerPower) => {
                    controller.borrow_mut().toggle_equalizer_power();
                    area_press.queue_draw();
                }
                Some(UiHit::EqualizerReset) => {
                    controller.borrow_mut().reset_equalizer();
                    area_press.queue_draw();
                }
                Some(UiHit::EqBand(index)) => {
                    controller.borrow_mut().begin_eq_band_drag(index, y as f32);
                    area_press.queue_draw();
                }
                Some(UiHit::EqPreamp) => {
                    controller.borrow_mut().begin_eq_preamp_drag(x as f32);
                    area_press.queue_draw();
                }
                Some(UiHit::DismissMenu) => {
                    controller.borrow_mut().close_menus();
                    area_press.queue_draw();
                }
                Some(UiHit::UpdateAction) => {
                    controller.borrow_mut().activate_update_banner_action();
                    area_press.queue_draw();
                }
                Some(UiHit::UpdateDismiss) => {
                    controller.borrow_mut().dismiss_update_banner();
                    area_press.queue_draw();
                }
                Some(UiHit::UpdateBanner) => {}
                Some(UiHit::PrevStation) => {
                    controller.borrow_mut().step_station(-1);
                    area_press.queue_draw();
                }
                Some(UiHit::NextStation) => {
                    controller.borrow_mut().step_station(1);
                    area_press.queue_draw();
                }
                Some(UiHit::VolumeMute) => {
                    controller.borrow_mut().toggle_mute();
                    area_press.queue_draw();
                }
                Some(UiHit::VolumeSlider) => {
                    controller.borrow_mut().begin_volume_drag(x as f32);
                    area_press.queue_draw();
                }
                None => {}
            }
            glib::Propagation::Proceed
        });
    }

    {
        let controller = controller.clone();
        let area_motion = area.clone();
        area.connect_motion_notify_event(move |_, event| {
            let (x, y) = event.position();
            let xf = x as f32;
            let yf = y as f32;
            let mut ctrl = controller.borrow_mut();
            let hit = ui::hit_at(xf, yf, &ctrl.state);
            let mut dirty = ctrl.set_hover(hit);
            if ctrl.state.dragging_volume {
                ctrl.drag_volume(xf);
                dirty = true;
            }
            if ctrl.state.eq_drag.is_some() {
                ctrl.drag_equalizer(xf, yf);
                dirty = true;
            }
            drop(ctrl);
            if dirty {
                area_motion.queue_draw();
            }
            glib::Propagation::Proceed
        });
    }

    {
        let controller = controller.clone();
        let area_release = area.clone();
        area.connect_button_release_event(move |_, event| {
            if event.button() == 1 {
                let mut ctrl = controller.borrow_mut();
                ctrl.end_volume_drag();
                ctrl.end_equalizer_drag();
                drop(ctrl);
                area_release.queue_draw();
            }
            glib::Propagation::Proceed
        });
    }

    {
        let controller = controller.clone();
        let area_leave = area.clone();
        area.connect_leave_notify_event(move |_, _| {
            let dirty = controller.borrow_mut().set_hover(None);
            if dirty {
                area_leave.queue_draw();
            }
            glib::Propagation::Proceed
        });
    }

    {
        let controller = controller.clone();
        let area_key = area.clone();
        let window_key = window.clone();
        area.connect_key_press_event(move |_, event| {
            let key = event.keyval();
            if key == gdk::keys::constants::Escape {
                let mut ctrl = controller.borrow_mut();
                if ctrl.state.quality_menu_open {
                    ctrl.close_menus();
                    drop(ctrl);
                    area_key.queue_draw();
                } else if ctrl.state.equalizer_open {
                    ctrl.show_stations_tab();
                    drop(ctrl);
                    area_key.queue_draw();
                } else {
                    drop(ctrl);
                    window_key.hide();
                }
                return glib::Propagation::Stop;
            }
            if (key == gdk::keys::constants::q || key == gdk::keys::constants::Q)
                && event.state().contains(gdk::ModifierType::CONTROL_MASK)
            {
                controller.borrow_mut().shutdown();
                gtk::main_quit();
                return glib::Propagation::Stop;
            }
            let modifier = event.state().contains(gdk::ModifierType::CONTROL_MASK)
                || event.state().contains(gdk::ModifierType::MOD1_MASK);
            let shortcut = if modifier {
                None
            } else {
                ui_shortcut_for_key(key)
            };
            if let Some(shortcut) = shortcut {
                controller.borrow_mut().handle_shortcut(shortcut);
                area_key.queue_draw();
                return glib::Propagation::Stop;
            }
            glib::Propagation::Proceed
        });
    }

    {
        let window_delete = window.clone();
        window.connect_delete_event(move |_, _| {
            window_delete.hide();
            glib::Propagation::Stop
        });
    }

    // Tray indicator (AppIndicator / StatusNotifier).
    let mut indicator = AppIndicator::new("Radio Medved", "");
    indicator.set_status(AppIndicatorStatus::Active);
    let mut menu = gtk::Menu::new();
    let open_item = gtk::MenuItem::with_label("Открыть Radio Medved");
    let track_item = gtk::MenuItem::with_label("Сейчас: эфир остановлен");
    track_item.set_sensitive(false);
    let medved_item = gtk::MenuItem::with_label("Medved");
    let zoomer_item = gtk::MenuItem::with_label("Zoomer Radio");
    let quality_submenu = gtk::Menu::new();
    let quality_item = gtk::MenuItem::with_label("Качество вещания");
    quality_item.set_submenu(Some(&quality_submenu));
    let devices_submenu = gtk::Menu::new();
    let devices_item = gtk::MenuItem::with_label("Устройство воспроизведения");
    devices_item.set_submenu(Some(&devices_submenu));
    let website_item = gtk::MenuItem::with_label("Открыть radiomedved.ru");
    let update_item = gtk::MenuItem::with_label("Проверить обновления");
    let stop_item = gtk::MenuItem::with_label("Остановить эфир");
    let exit_item = gtk::MenuItem::with_label("Выход");
    menu.append(&open_item);
    menu.append(&track_item);
    menu.append(&gtk::SeparatorMenuItem::new());
    menu.append(&medved_item);
    menu.append(&zoomer_item);
    menu.append(&quality_item);
    menu.append(&devices_item);
    menu.append(&gtk::SeparatorMenuItem::new());
    menu.append(&stop_item);
    menu.append(&gtk::SeparatorMenuItem::new());
    menu.append(&website_item);
    menu.append(&update_item);
    menu.append(&gtk::SeparatorMenuItem::new());
    menu.append(&exit_item);
    menu.show_all();
    indicator.set_menu(&mut menu);

    {
        let tx = tx.clone();
        open_item.connect_activate(move |_| {
            let _ = tx.send(UiEvent::TrayAction(TrayAction::Show));
        });
    }
    {
        let tx0 = tx.clone();
        medved_item.connect_activate(move |_| {
            let _ = tx0.send(UiEvent::TrayAction(TrayAction::PlayStation(0)));
        });
        let tx1 = tx.clone();
        zoomer_item.connect_activate(move |_| {
            let _ = tx1.send(UiEvent::TrayAction(TrayAction::PlayStation(1)));
        });
        let tx_stop = tx.clone();
        stop_item.connect_activate(move |_| {
            let _ = tx_stop.send(UiEvent::TrayAction(TrayAction::Stop));
        });
        let tx_site = tx.clone();
        website_item.connect_activate(move |_| {
            let _ = tx_site.send(UiEvent::TrayAction(TrayAction::OpenWebsite));
        });
        let tx_update = tx.clone();
        update_item.connect_activate(move |_| {
            let _ = tx_update.send(UiEvent::TrayAction(TrayAction::CheckUpdates));
        });
        let tx_exit = tx.clone();
        exit_item.connect_activate(move |_| {
            let _ = tx_exit.send(UiEvent::TrayAction(TrayAction::Exit));
        });
    }

    let icon_dir = std::env::temp_dir().join("radio-medved-widget");
    let _ = fs::create_dir_all(&icon_dir);
    if let Some(dir_str) = icon_dir.to_str() {
        indicator.set_icon_theme_path(dir_str);
    }
    let mut last_tray: Option<TrayState> = None;
    update_tray(
        &mut indicator,
        &icon_dir,
        &medved_item,
        &zoomer_item,
        &quality_submenu,
        &devices_submenu,
        &stop_item,
        &track_item,
        &update_item,
        &tx,
        &controller.borrow().tray_state(),
        &mut last_tray,
    );

    // Optional: without a D-Bus session the widget works, just without media keys.
    let mut media_keys = MediaKeys::new(tx.clone(), &controller.borrow().state)
        .map_err(|err| eprintln!("radio-medved-widget: {err}"))
        .ok();

    let window_for_poll = window.clone();
    let area_for_poll = area.clone();
    let controller_for_poll = controller.clone();
    glib::timeout_add_local(Duration::from_millis(50), move || {
        let mut dirty = controller_for_poll.borrow_mut().tick_animation(0.05);
        while let Ok(event) = rx.try_recv() {
            match event {
                UiEvent::TrayAction(action) => match action {
                    TrayAction::Show => {
                        show_window(&window_for_poll);
                        area_for_poll.grab_focus();
                        dirty = true;
                    }
                    TrayAction::PlayStation(index) => {
                        controller_for_poll.borrow_mut().play_station(index);
                        show_window(&window_for_poll);
                        area_for_poll.grab_focus();
                        dirty = true;
                    }
                    TrayAction::Stop => {
                        controller_for_poll.borrow_mut().stop();
                        dirty = true;
                    }
                    TrayAction::SetQuality(id) => {
                        controller_for_poll.borrow_mut().set_quality_id(id);
                        dirty = true;
                    }
                    TrayAction::SelectDevice(id) => {
                        if controller_for_poll.borrow_mut().select_active_device(&id) {
                            dirty = true;
                        }
                    }
                    TrayAction::OpenWebsite => {
                        controller_for_poll.borrow_mut().open_website();
                    }
                    TrayAction::CheckUpdates => {
                        controller_for_poll.borrow_mut().handle_update_menu_action();
                        show_window(&window_for_poll);
                        area_for_poll.grab_focus();
                        dirty = true;
                    }
                    TrayAction::InstallUpdate => {
                        controller_for_poll.borrow_mut().install_update();
                        show_window(&window_for_poll);
                        area_for_poll.grab_focus();
                        dirty = true;
                    }
                    TrayAction::Exit => {
                        controller_for_poll.borrow_mut().shutdown();
                        gtk::main_quit();
                        return glib::ControlFlow::Break;
                    }
                },
                UiEvent::TrayClick => {
                    if window_for_poll.get_visible() {
                        controller_for_poll.borrow_mut().close_menus();
                        window_for_poll.hide();
                    } else {
                        show_window(&window_for_poll);
                        area_for_poll.grab_focus();
                    }
                }
                UiEvent::TrayContextMenu => {}
                other => {
                    if controller_for_poll.borrow_mut().process_event(other) {
                        dirty = true;
                    }
                }
            }
        }
        if controller_for_poll.borrow_mut().take_exit_request() {
            controller_for_poll.borrow_mut().shutdown();
            gtk::main_quit();
            return glib::ControlFlow::Break;
        }
        let reveal_update = controller_for_poll
            .borrow_mut()
            .take_update_reveal_request();
        if reveal_update {
            show_window(&window_for_poll);
            area_for_poll.grab_focus();
            dirty = true;
        }
        if controller_for_poll.borrow_mut().lan_tick() {
            dirty = true;
        }
        update_tray(
            &mut indicator,
            &icon_dir,
            &medved_item,
            &zoomer_item,
            &quality_submenu,
            &devices_submenu,
            &stop_item,
            &track_item,
            &update_item,
            &tx,
            &controller_for_poll.borrow().tray_state(),
            &mut last_tray,
        );
        if let Some(media_keys) = media_keys.as_mut() {
            media_keys.update(&controller_for_poll.borrow().state);
        }
        if dirty {
            area_for_poll.queue_draw();
        }
        glib::ControlFlow::Continue
    });

    // Keep the menu alive for the whole main loop.
    let _menu = menu;
    if show_initially {
        show_window(&window);
        area.grab_focus();
    }
    gtk::main();
    controller.borrow_mut().shutdown();
    Ok(())
}

fn ui_shortcut_for_key(key: gdk::keys::Key) -> Option<Shortcut> {
    use gdk::keys::constants as k;
    match key {
        k::space | k::KP_Space => Some(Shortcut::PlayPause),
        k::m | k::M | k::Cyrillic_em | k::Cyrillic_EM => Some(Shortcut::Mute),
        k::Up | k::KP_Up | k::plus | k::KP_Add => Some(Shortcut::VolumeUp),
        k::Down | k::KP_Down | k::minus | k::KP_Subtract => Some(Shortcut::VolumeDown),
        k::Left | k::KP_Left => Some(Shortcut::PreviousStation),
        k::Right | k::KP_Right => Some(Shortcut::NextStation),
        k::_1 | k::KP_1 => Some(Shortcut::SelectStation(0)),
        k::_2 | k::KP_2 => Some(Shortcut::SelectStation(1)),
        k::q | k::Q | k::Cyrillic_shorti | k::Cyrillic_SHORTI => Some(Shortcut::CycleQuality),
        _ => None,
    }
}

fn show_window(window: &gtk::Window) {
    let display = gdk::Display::default();
    let mut px = 0;
    let mut py = 0;
    let mut have_pos = false;
    if let Some(display) = &display {
        if let Some(seat) = display.default_seat() {
            if let Some(pointer) = seat.pointer() {
                let (_, x, y) = pointer.position();
                px = x;
                py = y;
                have_pos = true;
            }
        }
    }
    if let Some(display) = &display {
        if let Some(monitor) = display
            .monitor_at_point(px, py)
            .or_else(|| display.primary_monitor())
        {
            let geom = monitor.geometry();
            let w = WINDOW_W as i32;
            let h = WINDOW_H as i32;
            let x = if have_pos {
                (px - w / 2).clamp(
                    geom.x() + 8,
                    (geom.x() + geom.width() - w - 8).max(geom.x() + 8),
                )
            } else {
                geom.x() + (geom.width() - w).max(0) / 2
            };
            let y = if have_pos {
                let mid = geom.y() + geom.height() / 2;
                if py >= mid {
                    (py - h - 12).clamp(
                        geom.y() + 8,
                        (geom.y() + geom.height() - h - 8).max(geom.y() + 8),
                    )
                } else {
                    (py + 12).clamp(
                        geom.y() + 8,
                        (geom.y() + geom.height() - h - 8).max(geom.y() + 8),
                    )
                }
            } else {
                geom.y() + (geom.height() - h).max(0) / 2
            };
            window.move_(x, y);
        }
    }
    window.show_all();
    window.present();
}

#[allow(clippy::too_many_arguments)]
fn update_tray(
    indicator: &mut AppIndicator,
    icon_dir: &std::path::Path,
    medved_item: &gtk::MenuItem,
    zoomer_item: &gtk::MenuItem,
    quality_submenu: &gtk::Menu,
    devices_submenu: &gtk::Menu,
    stop_item: &gtk::MenuItem,
    track_item: &gtk::MenuItem,
    update_item: &gtk::MenuItem,
    tx: &Sender<UiEvent>,
    tray: &TrayState,
    last: &mut Option<TrayState>,
) {
    if last.as_ref() == Some(tray) {
        return;
    }
    let qualities_changed = last
        .as_ref()
        .map(|previous| previous.qualities != tray.qualities)
        .unwrap_or(true);
    let devices_changed = last
        .as_ref()
        .map(|previous| previous.devices != tray.devices)
        .unwrap_or(true);
    let name = match tray.icon {
        TrayIconKind::Idle => "idle",
        TrayIconKind::Station(0) => "medved",
        TrayIconKind::Station(_) => "zoomer",
    };
    let path = icon_dir.join(format!("panel-{name}.png"));
    if fs::write(&path, tray.icon.png_bytes()).is_ok() {
        if let Some(path_str) = path.to_str() {
            indicator.set_icon_full(path_str, "Radio Medved");
        }
    }
    indicator.set_title(&tray.tooltip);
    track_item.set_label(&tray.track_label);
    update_item.set_label(&tray.update_label);
    update_item.set_sensitive(tray.update_enabled);
    stop_item.set_sensitive(tray.icon != TrayIconKind::Idle);
    medved_item.set_label(if tray.icon == TrayIconKind::Station(0) {
        "• Medved"
    } else {
        "Medved"
    });
    zoomer_item.set_label(if tray.icon == TrayIconKind::Station(1) {
        "• Zoomer Radio"
    } else {
        "Zoomer Radio"
    });
    if qualities_changed {
        for child in quality_submenu.children() {
            quality_submenu.remove(&child);
        }
        for entry in &tray.qualities {
            let item = gtk::CheckMenuItem::with_label(entry.label);
            item.set_active(entry.checked);
            let tx = tx.clone();
            let id = entry.id;
            item.connect_activate(move |_| {
                let _ = tx.send(UiEvent::TrayAction(TrayAction::SetQuality(id)));
            });
            quality_submenu.append(&item);
        }
        quality_submenu.show_all();
    }
    if devices_changed {
        for child in devices_submenu.children() {
            devices_submenu.remove(&child);
        }
        for entry in &tray.devices {
            let label = if entry.checked {
                format!("• {}", entry.label)
            } else {
                entry.label.clone()
            };
            let item = gtk::MenuItem::with_label(&label);
            item.set_sensitive(entry.enabled);
            if entry.enabled {
                let tx = tx.clone();
                let device_id = entry.device_id.clone();
                item.connect_activate(move |_| {
                    let _ = tx.send(UiEvent::TrayAction(TrayAction::SelectDevice(
                        device_id.clone(),
                    )));
                });
            }
            devices_submenu.append(&item);
        }
        devices_submenu.show_all();
    }
    *last = Some(tray.clone());
}

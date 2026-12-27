//! Linux media keys: a minimal MPRIS player on the session bus, served by GIO
//! from the GTK main loop. Desktop environments route multimedia keys to it.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use crossbeam_channel::Sender;
use gtk::gio;
use gtk::glib::variant::ObjectPath;
use gtk::glib::{ToVariant, Variant};

use crate::model::{AppState, MediaKey, NowPlaying, Playback, TrayAction, UiEvent};

const BUS_NAME: &str = "org.mpris.MediaPlayer2.radio_medved_widget";
const OBJECT_PATH: &str = "/org/mpris/MediaPlayer2";
const PLAYER_INTERFACE: &str = "org.mpris.MediaPlayer2.Player";
const TRACK_ID: &str = "/ru/radiomedved/widget/live";

const INTROSPECTION: &str = r#"
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek"><arg name="Offset" type="x" direction="in"/></method>
    <method name="SetPosition">
      <arg name="TrackId" type="o" direction="in"/>
      <arg name="Position" type="x" direction="in"/>
    </method>
    <method name="OpenUri"><arg name="Uri" type="s" direction="in"/></method>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Position" type="x" access="read"/>
    <property name="Rate" type="d" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>"#;

pub struct MediaKeys {
    connection: gio::DBusConnection,
    now: Arc<Mutex<NowPlaying>>,
}

impl MediaKeys {
    pub fn new(tx: Sender<UiEvent>, state: &AppState) -> Result<Self, String> {
        let error = |err: gtk::glib::Error| format!("медиа-кнопки: {err}");
        let connection =
            gio::bus_get_sync(gio::BusType::Session, gio::Cancellable::NONE).map_err(error)?;
        // GIO would otherwise terminate the process when the bus goes away.
        connection.set_exit_on_close(false);
        let now = Arc::new(Mutex::new(state.now_playing()));
        let node = gio::DBusNodeInfo::for_xml(INTROSPECTION).map_err(error)?;
        for name in ["org.mpris.MediaPlayer2", PLAYER_INTERFACE] {
            let interface = node
                .lookup_interface(name)
                .ok_or_else(|| format!("медиа-кнопки: нет интерфейса {name}"))?;
            let tx = tx.clone();
            let now = now.clone();
            connection
                .register_object(
                    OBJECT_PATH,
                    &interface,
                    move |_, _, _, _, method, _, invocation| {
                        if let Some(event) = ui_event(method) {
                            let _ = tx.send(event);
                        }
                        invocation.return_value(None);
                    },
                    move |_, _, _, _, property| {
                        property_value(property, &now.lock().unwrap_or_else(|e| e.into_inner()))
                    },
                    |_, _, _, _, _, _| false,
                )
                .map_err(error)?;
        }
        // A second widget instance just waits in the queue for the name.
        gio::bus_own_name_on_connection(
            &connection,
            BUS_NAME,
            gio::BusNameOwnerFlags::NONE,
            |_, _| {},
            |_, _| {},
        );
        Ok(Self { connection, now })
    }

    /// Publishes playback status and track when they change.
    pub fn update(&mut self, state: &AppState) {
        let current = state.now_playing();
        let mut now = self.now.lock().unwrap_or_else(|e| e.into_inner());
        if *now == current {
            return;
        }
        *now = current;
        let changed: HashMap<&str, Variant> = ["PlaybackStatus", "Metadata"]
            .into_iter()
            .map(|name| (name, property_value(name, &now)))
            .collect();
        let _ = self.connection.emit_signal(
            None,
            OBJECT_PATH,
            "org.freedesktop.DBus.Properties",
            "PropertiesChanged",
            Some(&(PLAYER_INTERFACE, changed, Vec::<String>::new()).to_variant()),
        );
    }
}

fn ui_event(method: &str) -> Option<UiEvent> {
    Some(match method {
        "Play" => UiEvent::MediaKey(MediaKey::Play),
        "Pause" => UiEvent::MediaKey(MediaKey::Pause),
        "PlayPause" => UiEvent::MediaKey(MediaKey::PlayPause),
        "Stop" => UiEvent::MediaKey(MediaKey::Stop),
        "Next" => UiEvent::MediaKey(MediaKey::Next),
        "Previous" => UiEvent::MediaKey(MediaKey::Previous),
        "Raise" => UiEvent::TrayAction(TrayAction::Show),
        "Quit" => UiEvent::TrayAction(TrayAction::Exit),
        // A live stream cannot be seeked.
        _ => return None,
    })
}

fn property_value(name: &str, now: &NowPlaying) -> Variant {
    match name {
        "Identity" => "Radio Medved".to_variant(),
        "SupportedUriSchemes" | "SupportedMimeTypes" => Vec::<String>::new().to_variant(),
        "PlaybackStatus" => match now.playback {
            Playback::Stopped => "Stopped",
            Playback::Paused => "Paused",
            Playback::Playing => "Playing",
        }
        .to_variant(),
        "Metadata" => metadata(now),
        "Position" => 0i64.to_variant(),
        "Rate" | "MinimumRate" | "MaximumRate" => 1.0f64.to_variant(),
        "HasTrackList" | "CanSeek" => false.to_variant(),
        // Every remaining property in INTROSPECTION is a supported "Can*" flag.
        _ => true.to_variant(),
    }
}

fn metadata(now: &NowPlaying) -> Variant {
    let mut dict: HashMap<&str, Variant> = HashMap::new();
    if let Ok(track_id) = ObjectPath::try_from(TRACK_ID.to_string()) {
        dict.insert("mpris:trackid", track_id.to_variant());
    }
    dict.insert("xesam:title", now.title.to_variant());
    if !now.artist.is_empty() {
        dict.insert("xesam:artist", vec![now.artist.as_str()].to_variant());
    }
    dict.to_variant()
}

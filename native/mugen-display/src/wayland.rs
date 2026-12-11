//! hyprland-ctm-control-v1 client. The compositor keeps the CTM only while our manager lives, and
//! resets every output to identity when it is destroyed or this process dies, so a crash can
//! never leave the screen tinted.

use std::os::fd::{AsFd, BorrowedFd};

use wayland_client::protocol::{wl_callback, wl_display, wl_output, wl_registry};
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle};

use crate::color;

pub mod proto {
    #![allow(
        dead_code,
        non_camel_case_types,
        unused_unsafe,
        unused_variables,
        clippy::all
    )]
    use wayland_client;
    use wayland_client::protocol::*;
    pub mod __interfaces {
        use wayland_client::protocol::__interfaces::*;
        wayland_scanner::generate_interfaces!("protocols/hyprland-ctm-control-v1.xml");
    }
    use self::__interfaces::*;
    wayland_scanner::generate_client_code!("protocols/hyprland-ctm-control-v1.xml");
}

use proto::hyprland_ctm_control_manager_v1::{self as ctm_mgr, HyprlandCtmControlManagerV1};

const CTM_INTERFACE: &str = "hyprland_ctm_control_manager_v1";
/// v2 adds `blocked`, the only way to learn another client owns the CTM.
const CTM_VERSION: u32 = 2;
const OUTPUT_VERSION: u32 = 4;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CtmStatus {
    /// No global yet (or not this compositor).
    Unavailable,
    /// Bound; waiting for the round trip that tells us whether we were blocked.
    Pending,
    Active,
    /// Another client holds the CTM; our requests would be ignored.
    Blocked,
}

impl CtmStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Unavailable => "unavailable",
            Self::Pending => "connecting",
            Self::Active => "active",
            Self::Blocked => "blocked",
        }
    }
}

pub struct Output {
    global: u32,
    proxy: wl_output::WlOutput,
    pub name: String,
    pub description: String,
}

pub struct State {
    display: wl_display::WlDisplay,
    registry: wl_registry::WlRegistry,
    ctm_global: Option<(u32, u32)>,
    ctm: Option<HyprlandCtmControlManagerV1>,
    pub status: CtmStatus,
    pub version: u32,
    pub outputs: Vec<Output>,
    /// Set when outputs or ownership change: the current matrix must be committed again.
    pub dirty: bool,
    /// Set when something the UI shows changed (outputs, status).
    pub changed: bool,
}

pub struct Wayland {
    conn: Connection,
    queue: EventQueue<State>,
    pub state: State,
}

impl Wayland {
    pub fn connect() -> Result<Self, String> {
        let conn = Connection::connect_to_env().map_err(|e| format!("wayland: {e}"))?;
        let queue = conn.new_event_queue();
        let qh = queue.handle();
        let display = conn.display();
        let registry = display.get_registry(&qh, ());
        let mut w = Self {
            conn,
            queue,
            state: State {
                display,
                registry,
                ctm_global: None,
                ctm: None,
                status: CtmStatus::Unavailable,
                version: 0,
                outputs: Vec::new(),
                dirty: true,
                changed: true,
            },
        };
        // Globals, then the output names and the blocked verdict they trigger.
        w.queue
            .roundtrip(&mut w.state)
            .map_err(|e| format!("wayland: {e}"))?;
        w.queue
            .roundtrip(&mut w.state)
            .map_err(|e| format!("wayland: {e}"))?;
        Ok(w)
    }

    pub fn fd(&self) -> BorrowedFd<'_> {
        self.conn.as_fd()
    }

    /// Sends queued requests. A full socket is retried on the next loop turn.
    pub fn flush(&self) -> Result<(), String> {
        match self.conn.flush() {
            Ok(()) => Ok(()),
            Err(wayland_client::backend::WaylandError::Io(e))
                if e.kind() == std::io::ErrorKind::WouldBlock =>
            {
                Ok(())
            }
            Err(e) => Err(format!("wayland: {e}")),
        }
    }

    /// Reads whatever the compositor sent (the fd polled readable) and dispatches it.
    pub fn read_and_dispatch(&mut self) -> Result<(), String> {
        self.queue
            .dispatch_pending(&mut self.state)
            .map_err(|e| format!("wayland: {e}"))?;
        if let Some(guard) = self.queue.prepare_read() {
            match guard.read() {
                Ok(_) => {}
                Err(wayland_client::backend::WaylandError::Io(e))
                    if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(e) => return Err(format!("wayland: {e}")),
            }
        }
        self.queue
            .dispatch_pending(&mut self.state)
            .map_err(|e| format!("wayland: {e}"))?;
        Ok(())
    }

    /// Before polling: anything already queued must be dispatched, or poll would sleep on it.
    pub fn dispatch_pending(&mut self) -> Result<(), String> {
        self.queue
            .dispatch_pending(&mut self.state)
            .map(|_| ())
            .map_err(|e| format!("wayland: {e}"))
    }

    /// Commits `m` to every output. Returns false when nothing was sent.
    pub fn commit(&mut self, m: &[f64; 9]) -> bool {
        if self.state.status != CtmStatus::Active || !color::valid_ctm(m) {
            return false;
        }
        let Some(mgr) = &self.state.ctm else {
            return false;
        };
        for o in &self.state.outputs {
            mgr.set_ctm_for_output(
                &o.proxy, m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8],
            );
        }
        mgr.commit();
        self.state.dirty = false;
        true
    }

    /// Bind the CTM global again after a block; another client may have let go.
    pub fn retry(&mut self) {
        if self.state.status != CtmStatus::Blocked {
            return;
        }
        if let Some(old) = self.state.ctm.take() {
            old.destroy();
        }
        let qh = self.queue.handle();
        self.state.bind_ctm(&qh);
    }

    /// Destroying the manager resets every output to identity.
    pub fn release(&mut self) {
        if let Some(mgr) = self.state.ctm.take() {
            mgr.destroy();
        }
        self.state.status = CtmStatus::Unavailable;
        let _ = self.conn.flush();
    }
}

impl State {
    fn bind_ctm(&mut self, qh: &QueueHandle<State>) {
        let Some((name, version)) = self.ctm_global else {
            return;
        };
        let v = version.min(CTM_VERSION);
        self.ctm = Some(
            self.registry
                .bind::<HyprlandCtmControlManagerV1, _, _>(name, v, qh, ()),
        );
        self.version = v;
        if v >= 2 {
            // `blocked` is sent at bind time; a sync after it closes the window.
            self.status = CtmStatus::Pending;
            self.display.sync(qh, SyncTag::CtmBind);
        } else {
            // v1 cannot report a block, so ownership is assumed.
            self.status = CtmStatus::Active;
            self.dirty = true;
        }
        self.changed = true;
    }
}

#[derive(Clone, Copy)]
enum SyncTag {
    CtmBind,
}

impl Dispatch<wl_registry::WlRegistry, ()> for State {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        match event {
            wl_registry::Event::Global {
                name,
                interface,
                version,
            } => {
                if interface == wl_output::WlOutput::interface().name {
                    let proxy = registry.bind::<wl_output::WlOutput, _, _>(
                        name,
                        version.min(OUTPUT_VERSION),
                        qh,
                        name,
                    );
                    state.outputs.push(Output {
                        global: name,
                        proxy,
                        name: String::new(),
                        description: String::new(),
                    });
                    state.dirty = true;
                    state.changed = true;
                } else if interface == CTM_INTERFACE && state.ctm_global.is_none() {
                    state.ctm_global = Some((name, version));
                    state.bind_ctm(qh);
                }
            }
            wl_registry::Event::GlobalRemove { name } => {
                if let Some(i) = state.outputs.iter().position(|o| o.global == name) {
                    let o = state.outputs.remove(i);
                    if o.proxy.version() >= 3 {
                        o.proxy.release();
                    }
                    state.changed = true;
                } else if state.ctm_global.map(|(n, _)| n) == Some(name) {
                    state.ctm_global = None;
                    state.ctm = None;
                    state.status = CtmStatus::Unavailable;
                    state.changed = true;
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<wl_output::WlOutput, u32> for State {
    fn event(
        state: &mut Self,
        _: &wl_output::WlOutput,
        event: wl_output::Event,
        global: &u32,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let Some(o) = state.outputs.iter_mut().find(|o| o.global == *global) else {
            return;
        };
        match event {
            wl_output::Event::Name { name } => {
                o.name = name;
                state.changed = true;
            }
            wl_output::Event::Description { description } => {
                o.description = description;
                state.changed = true;
            }
            _ => {}
        }
    }
}

impl Dispatch<HyprlandCtmControlManagerV1, ()> for State {
    fn event(
        state: &mut Self,
        mgr: &HyprlandCtmControlManagerV1,
        event: ctm_mgr::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        // `blocked` is the manager's only event. The protocol asks a blocked client to destroy it.
        let ctm_mgr::Event::Blocked = event;
        mgr.destroy();
        if state.ctm.as_ref() == Some(mgr) {
            state.ctm = None;
        }
        state.status = CtmStatus::Blocked;
        state.changed = true;
    }
}

impl Dispatch<wl_callback::WlCallback, SyncTag> for State {
    fn event(
        state: &mut Self,
        _: &wl_callback::WlCallback,
        event: wl_callback::Event,
        tag: &SyncTag,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        // The only callback we create is the one after binding the CTM manager.
        let SyncTag::CtmBind = tag;
        if let wl_callback::Event::Done { .. } = event
            && state.status == CtmStatus::Pending
            && state.ctm.is_some()
        {
            state.status = CtmStatus::Active;
            state.dirty = true;
            state.changed = true;
        }
    }
}

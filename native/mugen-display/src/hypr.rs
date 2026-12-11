//! Hyprland's IPC sockets, spoken directly (no hyprctl processes). Only the screen-shader
//! fallback needs them: the CTM itself goes through Wayland.

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::time::Duration;

const TIMEOUT: Duration = Duration::from_millis(1500);

pub struct Hyprland {
    dir: PathBuf,
}

#[derive(Debug, PartialEq, Eq)]
pub enum ShaderOwner {
    None,
    Ours(String),
    Hyprshade(String),
    Other(String),
}

impl Hyprland {
    /// The instance serving our WAYLAND_DISPLAY: HYPRLAND_INSTANCE_SIGNATURE when present,
    /// otherwise the instance whose lock file names our display (a unit started before the
    /// session imported the signature still finds it).
    pub fn discover(runtime: &Path) -> Option<Self> {
        let base = runtime.join("hypr");
        if let Some(sig) = std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE") {
            let dir = base.join(sig);
            if dir.join(".socket.sock").exists() {
                return Some(Self { dir });
            }
        }
        let display = std::env::var("WAYLAND_DISPLAY").ok()?;
        for entry in std::fs::read_dir(&base).ok()?.flatten() {
            let dir = entry.path();
            let Ok(lock) = std::fs::read_to_string(dir.join("hyprland.lock")) else {
                continue;
            };
            if lock.lines().nth(1).map(str::trim) == Some(display.as_str())
                && dir.join(".socket.sock").exists()
            {
                return Some(Self { dir });
            }
        }
        None
    }

    fn request(&self, cmd: &str) -> std::io::Result<String> {
        let mut s = UnixStream::connect(self.dir.join(".socket.sock"))?;
        s.set_read_timeout(Some(TIMEOUT))?;
        s.set_write_timeout(Some(TIMEOUT))?;
        // A leading "/" means "no flags": without it Hyprland would read flags up to the
        // first "/" inside the command, which a path in the Lua would provide.
        s.write_all(cmd.as_bytes())?;
        let mut out = String::new();
        s.read_to_string(&mut out)?;
        Ok(out)
    }

    pub fn screen_shader(&self) -> std::io::Result<Option<String>> {
        let reply = self.request("j/getoption decoration.screen_shader")?;
        let v: serde_json::Value = serde_json::from_str(&reply).map_err(|e| {
            std::io::Error::new(
                std::io::ErrorKind::InvalidData,
                format!("getoption: {e}: {reply}"),
            )
        })?;
        Ok(v.get("str")
            .and_then(|s| s.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "[[EMPTY]]")
            .map(str::to_owned))
    }

    pub fn owner(&self, ours: &Path) -> std::io::Result<ShaderOwner> {
        Ok(match self.screen_shader()? {
            None => ShaderOwner::None,
            Some(p) if Path::new(&p).starts_with(ours) => ShaderOwner::Ours(p),
            Some(p) if p.contains("/hyprshade/") || p.contains("/hypr/shaders/") => {
                ShaderOwner::Hyprshade(p)
            }
            Some(p) => ShaderOwner::Other(p),
        })
    }

    /// Sets (or with None clears) `decoration:screen_shader` at run time.
    pub fn set_screen_shader(&self, path: Option<&Path>) -> std::io::Result<()> {
        let value = match path {
            Some(p) => {
                let s = p.to_str().filter(|s| {
                    s.chars()
                        .all(|c| c.is_ascii_alphanumeric() || "/._-".contains(c))
                });
                s.ok_or_else(|| {
                    std::io::Error::new(std::io::ErrorKind::InvalidInput, "unsafe shader path")
                })?
                .to_owned()
            }
            // Hyprland's sentinel for an empty string option.
            None => "[[EMPTY]]".to_owned(),
        };
        let reply = self.request(&format!(
            "/eval hl.config({{ decoration = {{ screen_shader = '{value}' }} }})"
        ))?;
        if reply.trim() == "ok" {
            Ok(())
        } else {
            Err(std::io::Error::other(format!("hyprland: {}", reply.trim())))
        }
    }

    /// The event stream; only `configreloaded` matters here.
    pub fn events(&self) -> std::io::Result<UnixStream> {
        let s = UnixStream::connect(self.dir.join(".socket2.sock"))?;
        s.set_nonblocking(true)?;
        Ok(s)
    }
}

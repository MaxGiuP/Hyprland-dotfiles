pub mod config;
pub mod ipc;
pub mod model;
pub mod paths;
pub mod quickshell_compat;
pub mod theme;

pub use config::PhoneLinkConfig;
pub use ipc::{Request, Response, StreamEvent};
pub use model::*;

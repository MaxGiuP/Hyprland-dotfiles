mod agent_telemetry;
mod brave_bridge;
mod bt_audio_guard;
mod clipboard;
mod dynamic_wallpaper;
mod game_qa_watch;
mod keyboard_layout;
mod launcher_files;
mod typing;
mod workspace_stream;

use std::process::ExitCode;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let Some(cmd) = args.first().map(String::as_str) else {
        eprintln!(
            "usage: ii-fast <launcher-files|keyboard-layout|workspace-stream|clipboard-watch|clipboard-capture|agent-telemetry|typing-assistant|brave-bridge|bt-audio-guard|dynamic-wallpaper|game-qa-watch> [args...]"
        );
        return ExitCode::from(2);
    };

    let res = match cmd {
        "launcher-files" => {
            if args.len() != 2 {
                Err("usage: ii-fast launcher-files <query>".to_string())
            } else {
                launcher_files::run(&args[1])
            }
        }
        "keyboard-layout" => {
            if args.get(1).map(String::as_str) != Some("next") || args.len() != 2 {
                Err("usage: ii-fast keyboard-layout next".to_string())
            } else {
                keyboard_layout::run_next()
            }
        }
        "workspace-stream" => {
            if args.len() != 2 {
                Err("usage: ii-fast workspace-stream <socket2_path>".to_string())
            } else {
                workspace_stream::run(&args[1])
            }
        }
        "clipboard-watch" => clipboard::run_watch(),
        "clipboard-capture" => clipboard::run_capture(),
        "agent-telemetry" => {
            let watch = args.iter().skip(1).any(|a| a == "--watch");
            agent_telemetry::run(watch)
        }
        "typing-assistant" => typing::run(),
        "brave-bridge" => brave_bridge::run(),
        "bt-audio-guard" => bt_audio_guard::run(),
        "dynamic-wallpaper" => dynamic_wallpaper::run(&args[1..]),
        "game-qa-watch" => {
            let status_only = args.iter().skip(1).any(|a| a == "--status");
            game_qa_watch::run(status_only)
        }
        other => Err(format!("unknown subcommand: {other}")),
    };

    match res {
        Ok(()) => ExitCode::SUCCESS,
        Err(msg) => {
            eprintln!("ii-fast: {msg}");
            ExitCode::FAILURE
        }
    }
}

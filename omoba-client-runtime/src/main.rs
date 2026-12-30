//! 獨立執行檔：讀命令列與環境變數，其餘在 `omoba_client_runtime::runtime::run`。

mod launch_cut;
use omoba_client_runtime::{
    config::ClientRuntimeConfig,
    runtime::{run, run_with_cuts, RuntimeOptions},
    shutdown::{ShutdownReason, ShutdownToken},
};

#[cfg(target_os = "windows")]
#[link(name = "winmm")]
extern "system" {
    fn timeBeginPeriod(u_period: u32) -> u32;
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    #[cfg(target_os = "windows")]
    unsafe {
        timeBeginPeriod(1);
    }
    env_logger::init();
    let _trace = om_trace::session!("omoba-client-runtime");
    // Keeps the content marker in the binary for the launch preflight (E125).
    log::info!("{}", std::hint::black_box(omoba_template_ids::CONTENT_CATALOG_MARKER));
    // Every thread of this process on the cores of one die.
    omoba_core::core_die::of_process(omoba_core::runtime::StateInitializer::ecs_workers_from_env().map_err(anyhow::Error::msg)?).map_err(anyhow::Error::msg)?;
    omoba_core::runtime::dev_map::install_from_env().map_err(anyhow::Error::msg)?;
    // Only the trusted launcher may provide a fresh pair of private pipes.
    // The command line pins the match, never authorizes a generation or a cursor.
    let mut args = std::env::args().skip(1).peekable();
    let pinned = if args.peek().is_some_and(|s| s == "--cut-stdio-v1") {
        args.next();
        let mut id = [0u8; 16];
        hex::decode_to_slice(args.next().ok_or_else(|| anyhow::anyhow!("missing match id"))?, &mut id)?;
        anyhow::ensure!(id != [0; 16], "empty match id");
        Some(id)
    } else { None };
    let config = ClientRuntimeConfig::from_process_args(args)?;
    let options = RuntimeOptions::from_env()?;
    let (shutdown, shutdown_rx) = ShutdownToken::new();
    let ctrl_c = shutdown.clone();
    tokio::spawn(async move {
        if tokio::signal::ctrl_c().await.is_ok() {
            ctrl_c.cancel(ShutdownReason::Requested);
        }
    });
    if let Some(id) = pinned {
        let source = launch_cut::source(&config, id)?;
        run_with_cuts(config, options, shutdown, shutdown_rx, source).await
    } else {
        run(config, options, shutdown, shutdown_rx).await
    }
}

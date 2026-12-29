//! 獨立執行檔：讀命令列與環境變數，其餘在 `omoba_client_runtime::runtime::run`。

use omoba_client_runtime::{
    config::ClientRuntimeConfig,
    runtime::{run, RuntimeOptions},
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
    let config = ClientRuntimeConfig::from_env_args()?;
    let options = RuntimeOptions::from_env()?;
    let (shutdown, shutdown_rx) = ShutdownToken::new();
    let ctrl_c = shutdown.clone();
    tokio::spawn(async move {
        if tokio::signal::ctrl_c().await.is_ok() {
            ctrl_c.cancel(ShutdownReason::Requested);
        }
    });
    run(config, options, shutdown, shutdown_rx).await
}

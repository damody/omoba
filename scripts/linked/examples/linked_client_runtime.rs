//! 和 `omoba-client-runtime` 相同的用戶端，但 script 模組靜態連結，不載入任何 DLL。
//! 在 Windows 上驗證 Android 會走的路徑：伺服器要用 `OMB_SCRIPT_HANDSHAKE=content-version`。
use omoba_client_runtime::{
    config::ClientRuntimeConfig,
    runtime::{run, RuntimeOptions},
    shutdown::{ShutdownReason, ShutdownToken},
};
use omoba_core::scripting::loader::ScriptSource;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    env_logger::init();
    let config = ClientRuntimeConfig::from_env_args()?;
    let mut options = RuntimeOptions::from_env()?;
    options.replica.scripts = ScriptSource::Linked(omoba_linked_scripts::manifests);
    let (shutdown, shutdown_rx) = ShutdownToken::new();
    let ctrl_c = shutdown.clone();
    tokio::spawn(async move {
        if tokio::signal::ctrl_c().await.is_ok() {
            ctrl_c.cancel(ShutdownReason::Requested);
        }
    });
    run(config, options, shutdown, shutdown_rx).await
}

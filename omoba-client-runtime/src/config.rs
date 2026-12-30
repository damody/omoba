use std::{net::SocketAddr, path::PathBuf};

use crate::ClientRuntimeError;

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ClientRuntimeConfig {
    pub player_id: u32,
    pub team_id: u32,
    pub player_name: String,
    pub server_addr: SocketAddr,
    pub presentation_bind: SocketAddr,
    pub presentation_hz: u32,
    pub evidence_dir: Option<PathBuf>,
    pub test_mode: bool,
    pub protocol_version: u32,
    pub content_hash: String,
    pub scripted_move_tick: Option<u64>,
    pub scripted_move_interval_ticks: Option<u64>,
    pub scripted_stall_tick: Option<u64>,
    pub scripted_stall_ms: Option<u64>,
    pub scripted_hidden_target_tick: Option<u64>,
    pub screenshot_tick: Option<u64>,
    pub fault_tick: Option<u64>,
    pub rebase_probe_tick: Option<u64>,
    pub shutdown_file: Option<PathBuf>,
    /// Admission ticket of a matchmade match (32 bytes); empty for a private match.
    /// Comes from the environment, never from the visible command line.
    pub join_ticket: JoinTicket,
}

/// The environment variable with the ticket as 64 hex digits.
pub const JOIN_TICKET_ENV: &str = "OMB_JOIN_TICKET";

/// Its text never appears in logs.
#[derive(Clone, Default, Eq, PartialEq)]
pub struct JoinTicket(pub Vec<u8>);

impl std::fmt::Debug for JoinTicket {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(if self.0.is_empty() { "none" } else { "present" })
    }
}

impl std::str::FromStr for JoinTicket {
    type Err = ClientRuntimeError;
    fn from_str(text: &str) -> Result<Self, ClientRuntimeError> {
        let digit = |at: usize| text.get(at..at + 2).and_then(|pair| u8::from_str_radix(pair, 16).ok());
        let bytes: Option<Vec<u8>> = (0..32).map(|at| digit(at * 2)).collect();
        bytes
            .filter(|_| text.len() == 64 && text.bytes().all(|b| b.is_ascii_hexdigit()))
            .map(Self)
            .ok_or_else(|| ClientRuntimeError::Config(format!("{JOIN_TICKET_ENV} must be 64 hex digits")))
    }
}

impl ClientRuntimeConfig {
    pub fn from_env_args() -> Result<Self, ClientRuntimeError> {
        Self::from_process_args(std::env::args().skip(1))
    }

    pub fn from_process_args(args: impl IntoIterator<Item = String>) -> Result<Self, ClientRuntimeError> {
        let mut config = Self::parse(args)?;
        if let Some(ticket) = std::env::var(JOIN_TICKET_ENV).ok().filter(|text| !text.is_empty()) {
            config.join_ticket = ticket.parse()?;
        }
        Ok(config)
    }

    pub fn parse(args: impl IntoIterator<Item = String>) -> Result<Self, ClientRuntimeError> {
        let mut player_id = None;
        let mut team_id = None;
        let mut player_name = None;
        let mut server_addr = None;
        let mut presentation_bind = None;
        let mut presentation_hz = 120;
        let mut evidence_dir = None;
        let mut test_mode = false;
        let mut protocol_version = omoba_core::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION;
        let mut content_hash = String::new();
        let mut scripted_move_tick = None;
        let mut scripted_move_interval_ticks = None;
        let mut scripted_stall_tick = None;
        let mut scripted_stall_ms = None;
        let mut scripted_hidden_target_tick = None;
        let mut screenshot_tick = None;
        let mut fault_tick = None;
        let mut rebase_probe_tick = None;
        let mut shutdown_file = None;
        let mut args = args.into_iter();
        while let Some(flag) = args.next() {
            let value = |args: &mut dyn Iterator<Item = String>| {
                args.next()
                    .ok_or_else(|| ClientRuntimeError::Config(format!("missing value for {flag}")))
            };
            match flag.as_str() {
                "--player-id" => player_id = Some(parse_u32(&value(&mut args)?, &flag)?),
                "--team" | "--team-id" => team_id = Some(parse_u32(&value(&mut args)?, &flag)?),
                "--player-name" => player_name = Some(value(&mut args)?),
                "--server" => server_addr = Some(parse_addr(&value(&mut args)?, &flag)?),
                "--presentation-bind" => {
                    presentation_bind = Some(parse_addr(&value(&mut args)?, &flag)?)
                }
                "--presentation-hz" => presentation_hz = parse_u32(&value(&mut args)?, &flag)?,
                "--evidence-dir" => evidence_dir = Some(PathBuf::from(value(&mut args)?)),
                "--test-mode" => test_mode = true,
                "--protocol-version" => protocol_version = parse_u32(&value(&mut args)?, &flag)?,
                "--content-hash" => content_hash = value(&mut args)?,
                "--scripted-move-tick" => {
                    scripted_move_tick = Some(value(&mut args)?.parse().map_err(|_| {
                        ClientRuntimeError::Config("invalid scripted move tick".into())
                    })?)
                }
                "--scripted-move-interval-ticks" => {
                    scripted_move_interval_ticks =
                        Some(value(&mut args)?.parse().map_err(|_| {
                            ClientRuntimeError::Config(
                                "invalid scripted move interval ticks".into(),
                            )
                        })?)
                }
                "--scripted-stall-tick" => {
                    scripted_stall_tick = Some(value(&mut args)?.parse().map_err(|_| {
                        ClientRuntimeError::Config("invalid scripted stall tick".into())
                    })?)
                }
                "--scripted-stall-ms" => {
                    scripted_stall_ms = Some(value(&mut args)?.parse().map_err(|_| {
                        ClientRuntimeError::Config("invalid scripted stall milliseconds".into())
                    })?)
                }
                "--scripted-hidden-target-tick" => {
                    scripted_hidden_target_tick = Some(value(&mut args)?.parse().map_err(|_| {
                        ClientRuntimeError::Config("invalid scripted hidden target tick".into())
                    })?)
                }
                "--screenshot-tick" => {
                    screenshot_tick = Some(value(&mut args)?.parse().map_err(|_| {
                        ClientRuntimeError::Config("invalid screenshot tick".into())
                    })?)
                }
                "--fault-tick" => {
                    fault_tick = Some(
                        value(&mut args)?
                            .parse()
                            .map_err(|_| ClientRuntimeError::Config("invalid fault tick".into()))?,
                    )
                }
                "--rebase-probe-tick" => {
                    rebase_probe_tick = Some(value(&mut args)?.parse().map_err(|_| {
                        ClientRuntimeError::Config("invalid rebase probe tick".into())
                    })?)
                }
                "--shutdown-file" => shutdown_file = Some(PathBuf::from(value(&mut args)?)),
                _ => {
                    return Err(ClientRuntimeError::Config(format!(
                        "unknown argument {flag}"
                    )))
                }
            }
        }
        let team_id =
            team_id.ok_or_else(|| ClientRuntimeError::Config("--team is required".into()))?;
        if !matches!(team_id, 1 | 2) {
            return Err(ClientRuntimeError::Config("--team must be 1 or 2".into()));
        }
        let player_id = player_id
            .ok_or_else(|| ClientRuntimeError::Config("--player-id is required".into()))?;
        if player_id == 0 {
            return Err(ClientRuntimeError::Config(
                "--player-id must be non-zero".into(),
            ));
        }
        if presentation_hz != 120 {
            return Err(ClientRuntimeError::Config(
                "rate30 requires --presentation-hz 120".into(),
            ));
        }
        if protocol_version != omoba_core::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION {
            return Err(ClientRuntimeError::Config(
                "secure runtime requires current selective protocol version".into(),
            ));
        }
        // Content identity is what this binary was compiled with. Renderers reject a
        // RuntimeReady without it, and no launcher can know it better than the
        // binary itself; an explicit --content-hash only asserts the same value.
        let compiled_content = omoba_template_ids::CONTENT_CATALOG_DATA_HASH;
        if content_hash.is_empty() {
            content_hash = compiled_content.to_owned();
        } else if content_hash != compiled_content {
            return Err(ClientRuntimeError::Config(format!(
                "--content-hash {content_hash} does not match compiled content {compiled_content}"
            )));
        }
        if scripted_move_interval_ticks == Some(0) {
            return Err(ClientRuntimeError::Config(
                "--scripted-move-interval-ticks must be non-zero".into(),
            ));
        }
        if scripted_stall_ms.is_some() != scripted_stall_tick.is_some() {
            return Err(ClientRuntimeError::Config(
                "--scripted-stall-tick and --scripted-stall-ms must be used together".into(),
            ));
        }
        let presentation_bind = presentation_bind
            .ok_or_else(|| ClientRuntimeError::Config("--presentation-bind is required".into()))?;
        if !presentation_bind.ip().is_loopback() {
            return Err(ClientRuntimeError::Config(
                "presentation IPC must bind to a loopback address".into(),
            ));
        }
        Ok(Self {
            player_id,
            team_id,
            player_name: player_name.unwrap_or_else(|| format!("team-{team_id}-runtime")),
            server_addr: server_addr
                .ok_or_else(|| ClientRuntimeError::Config("--server is required".into()))?,
            presentation_bind,
            presentation_hz,
            evidence_dir,
            test_mode,
            protocol_version,
            content_hash,
            scripted_move_tick,
            scripted_move_interval_ticks,
            scripted_stall_tick,
            scripted_stall_ms,
            scripted_hidden_target_tick,
            screenshot_tick,
            fault_tick,
            rebase_probe_tick,
            shutdown_file,
            join_ticket: JoinTicket::default(),
        })
    }
}

fn parse_u32(value: &str, flag: &str) -> Result<u32, ClientRuntimeError> {
    value
        .parse()
        .map_err(|_| ClientRuntimeError::Config(format!("invalid integer for {flag}")))
}

fn parse_addr(value: &str, flag: &str) -> Result<SocketAddr, ClientRuntimeError> {
    value
        .parse()
        .map_err(|_| ClientRuntimeError::Config(format!("invalid socket address for {flag}")))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_join_ticket_is_32_hex_bytes_and_never_printed() {
        let text = "0aFf".repeat(16);
        let ticket: JoinTicket = text.parse().unwrap();
        assert_eq!((ticket.0.len(), ticket.0[0], ticket.0[1]), (32, 0x0a, 0xff));
        assert_eq!(format!("{ticket:?} {:?}", JoinTicket::default()), "present none");
        for bad in ["", "0a", &"zz".repeat(32), &"0a".repeat(33), &"+a".repeat(32), &"é".repeat(32)] {
            let error = bad.parse::<JoinTicket>().unwrap_err().to_string();
            assert!(bad.is_empty() || !error.contains(bad), "{error}");
        }
    }

    #[test]
    fn rejects_wrong_team_remote_ip_and_protocol_downgrade() {
        let base = |team: &str, bind: &str, protocol: &str| {
            vec![
                "--player-id",
                "1",
                "--team",
                team,
                "--server",
                "127.0.0.1:50061",
                "--presentation-bind",
                bind,
                "--protocol-version",
                protocol,
            ]
            .into_iter()
            .map(str::to_owned)
            .collect::<Vec<_>>()
        };
        let version = omoba_core::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION.to_string();
        assert!(ClientRuntimeConfig::parse(base("3", "127.0.0.1:62001", &version)).is_err());
        assert!(ClientRuntimeConfig::parse(base("1", "10.0.0.2:62001", &version)).is_err());
        assert!(ClientRuntimeConfig::parse(base("1", "127.0.0.1:62001", "2")).is_err());
        assert!(ClientRuntimeConfig::parse(base("1", "127.0.0.1:62001", &version)).is_ok());
        assert!(ClientRuntimeConfig::parse(base("1", "127.0.0.1:62001", "1")).is_err());
    }

    #[test]
    fn content_identity_defaults_to_compiled_catalog_and_rejects_mismatch() {
        let base = |extra: &[&str]| {
            let mut args = vec!["--player-id", "1", "--team", "1", "--server", "127.0.0.1:50061",
                "--presentation-bind", "127.0.0.1:62001"];
            args.extend_from_slice(extra);
            args.into_iter().map(str::to_owned).collect::<Vec<_>>()
        };
        let compiled = omoba_template_ids::CONTENT_CATALOG_DATA_HASH;
        assert_eq!(ClientRuntimeConfig::parse(base(&[])).unwrap().content_hash, compiled);
        assert_eq!(ClientRuntimeConfig::parse(base(&["--content-hash", compiled])).unwrap().content_hash, compiled);
        assert!(ClientRuntimeConfig::parse(base(&["--content-hash", "0000000000000000"])).is_err());
    }

    #[test]
    fn parses_test_shutdown_file() {
        let args = vec![
            "--player-id",
            "1",
            "--team",
            "1",
            "--server",
            "127.0.0.1:50061",
            "--presentation-bind",
            "127.0.0.1:62001",
            "--test-mode",
            "--evidence-dir",
            "evidence",
            "--shutdown-file",
            "shutdown.signal",
        ]
        .into_iter()
        .map(str::to_owned)
        .collect::<Vec<_>>();
        let config = ClientRuntimeConfig::parse(args).expect("shutdown-file config should parse");
        assert_eq!(config.shutdown_file, Some(PathBuf::from("shutdown.signal")));
        assert!(config.test_mode);
    }
}

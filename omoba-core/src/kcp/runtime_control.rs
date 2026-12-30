//! Parent half of the opt-in runtime control channel. The caller owns
//! admission, the staged executable, child lifecycle and the W7 controller.
use std::{
    io::{self, BufRead, BufReader, Read, Write},
    net::SocketAddr,
    os::windows::process::CommandExt,
    path::Path,
    process::{Child, ChildStdin, ChildStdout, Command, Stdio},
};

const LIMIT: usize = 1024;

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "runtime control closed")
}

/// Construct before appending ordinary runtime options. Never infer the
/// binding from the first request. Staging and process registration stay
/// with the existing launcher. No ticket or progress on the command line.
pub fn command(
    staged: &Path,
    server: SocketAddr,
    match_id: [u8; 16],
    player: u32,
    team: u32,
    presentation: SocketAddr,
    admission: &[u8; 32],
) -> io::Result<Command> {
    if !staged.is_absolute() || !staged.is_file() || match_id == [0; 16]
        || player == 0 || !matches!(team, 1 | 2) || !presentation.ip().is_loopback()
        || server.port() == 0 || server.ip().is_unspecified()
    {
        return Err(invalid());
    }
    fn hex(bytes: &[u8]) -> String {
        use std::fmt::Write;
        let mut s = String::with_capacity(2 * bytes.len());
        for byte in bytes { write!(s, "{byte:02x}").unwrap(); }
        s
    }
    let mut cmd = Command::new(staged);
    cmd.creation_flags(0x0800_0000) // CREATE_NO_WINDOW
        .args(["--cut-stdio-v1", &hex(&match_id), "--player-id", &player.to_string(),
            "--team", &team.to_string(), "--server", &server.to_string(),
            "--presentation-bind", &presentation.to_string()])
        .env("OMB_JOIN_TICKET", hex(admission))
        .stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::inherit());
    Ok(cmd)
}

/// Transfer both ends once, from the same child. Never use wait_with_output
/// or a log collector on the control pipe.
pub struct Pipes {
    input: BufReader<ChildStdout>,
    output: ChildStdin,
}

impl Pipes {
    pub fn take(child: &mut Child) -> io::Result<Self> {
        match (child.stdout.take(), child.stdin.take()) {
            (Some(requests), Some(replies)) => Ok(Self {
                input: BufReader::with_capacity(LIMIT, requests), output: replies,
            }),
            _ => Err(invalid()),
        }
    }

    /// Run on a dedicated blocking worker. The closure owns a single
    /// Controller for this channel and calls answer with independent proof.
    /// Reject and close on any error, without logging either frame.
    pub fn serve(mut self, mut answer: impl FnMut(&[u8]) -> Option<Vec<u8>>) -> io::Result<()> {
        let mut request = Vec::with_capacity(LIMIT);
        loop {
            request.clear();
            let n = self.input.by_ref().take(LIMIT as u64).read_until(b'\n', &mut request)?;
            if n == 0 { return Ok(()); }
            if !frame(&request) { return Err(invalid()); }
            let reply = answer(&request).ok_or_else(invalid)?;
            if !frame(&reply) { return Err(invalid()); }
            self.output.write_all(&reply)?;
            self.output.flush()?;
        }
    }
}

fn frame(bytes: &[u8]) -> bool {
    bytes.len() <= LIMIT && bytes.first() == Some(&b'{') && bytes.ends_with(b"}\n")
        && !bytes[..bytes.len() - 1].contains(&b'\n')
}

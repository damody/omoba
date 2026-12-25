//! 選角房與對局要開在哪個位址。預設只有本機連得到；可以對區網開放，不對外網開放。
use std::net::{Ipv4Addr, SocketAddr, UdpSocket};

/// 要往 `target` 時，系統會從哪個位址出去。只查路由，不送任何封包。
fn leaving_for(target: Ipv4Addr) -> Option<Ipv4Addr> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    socket.connect((target, 9)).ok()?;
    match socket.local_addr().ok()? {
        SocketAddr::V4(address) => Some(*address.ip()),
        SocketAddr::V6(_) => None,
    }
}

/// `--bind` 的值 → 要用的位址。`lan` 是自動找這台的區網位址。
pub fn bind_address(given: &str) -> Result<Ipv4Addr, String> {
    if given == "lan" {
        // 192.0.2.1 是文件專用、沒有人用的位址，會走預設的對外網卡。
        return leaving_for(Ipv4Addr::new(192, 0, 2, 1)).filter(Ipv4Addr::is_private)
            .ok_or_else(|| "找不到這台的區網位址；請用 --bind 直接給，例如 --bind 192.168.1.20".into());
    }
    let address: Ipv4Addr = given.parse().map_err(|_| format!("--bind 要是 IPv4 位址或 lan：{given}"))?;
    if !address.is_loopback() && !address.is_private() {
        return Err(format!("--bind 只能用本機或區網位址（10.x、172.16～31.x、192.168.x）：{given}"));
    }
    // 去自己的位址時，出去的也是自己；別台的位址則會得到這台真正的位址。
    if !address.is_loopback() && leaving_for(address) != Some(address) {
        return Err(format!("{given} 不是這台電腦的位址；用 --bind lan 自動找"));
    }
    Ok(address)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_this_machine_or_its_local_network() {
        assert_eq!(bind_address("127.0.0.1"), Ok(Ipv4Addr::LOCALHOST));
        assert_eq!(bind_address("127.0.0.2"), Ok(Ipv4Addr::new(127, 0, 0, 2)));
        for (given, why) in [("0.0.0.0", "只能用"), ("8.8.8.8", "只能用"), ("100.64.1.2", "只能用"), ("localhost", "IPv4"), ("10.255.255.254", "不是這台")] {
            assert!(bind_address(given).unwrap_err().contains(why), "{given}");
        }
        // 沒有網路的機器找不到，找得到就一定是區網位址，而且直接給也收。
        if let Ok(found) = bind_address("lan") {
            assert!(found.is_private());
            assert_eq!(bind_address(&found.to_string()), Ok(found));
        }
    }
}

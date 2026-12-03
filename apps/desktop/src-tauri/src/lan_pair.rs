//! Desktop re-export of shared pure-Rust ephemeral LAN HTTPS pairing
//! (`quizradar_core::sync::lan_server`).

pub use quizradar_core::sync::lan_server::*;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use quizradar_core::store::Store;
    use std::net::Ipv4Addr;
    use std::time::Duration;

    #[tokio::test]
    async fn desktop_reexport_starts_and_stops_ephemeral_lan_session() {
        let store = Store::open_in_memory().await.unwrap();
        let manager = LanPairManager::new();
        let info = manager
            .start_for_host(store, Ipv4Addr::LOCALHOST, Duration::from_secs(30), |_| {})
            .await
            .unwrap();
        assert!(info.uri.starts_with("quizradar://lan?"));
        assert_eq!(info.pin.len(), 6);
        manager.stop().await;
    }
}

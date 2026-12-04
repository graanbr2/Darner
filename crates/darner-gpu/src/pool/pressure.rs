//! Reopen a texture pool after its memory headroom has recovered.

const RECOVERY_MS: u64 = 3_000;

pub(super) struct GrowthGate {
    blocked: bool,
    clear_since_ms: Option<u64>,
}

impl GrowthGate {
    pub(super) const fn new() -> Self {
        Self { blocked: false, clear_since_ms: None }
    }

    pub(super) fn update(&mut self, free: Option<u64>, stop: u64, resume: u64, now_ms: u64) -> (bool, bool) {
        let was_blocked = self.blocked;
        match free {
            Some(free) if free <= stop => {
                self.blocked = true;
                self.clear_since_ms = None;
            }
            Some(free) if self.blocked && free >= resume => {
                let since = *self.clear_since_ms.get_or_insert(now_ms);
                if now_ms.saturating_sub(since) >= RECOVERY_MS {
                    self.blocked = false;
                    self.clear_since_ms = None;
                }
            }
            _ => self.clear_since_ms = None,
        }
        (!self.blocked, self.blocked != was_blocked)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pressure_closes_immediately_and_recovery_requires_sustained_headroom() {
        let mut gate = GrowthGate::new();
        assert_eq!(gate.update(Some(900), 512, 896, 0), (true, false));
        assert_eq!(gate.update(Some(512), 512, 896, 1), (false, true));
        assert_eq!(gate.update(Some(895), 512, 896, 4000), (false, false));
        assert_eq!(gate.update(Some(896), 512, 896, 5000), (false, false));
        assert_eq!(gate.update(Some(905), 512, 896, 7999), (false, false));
        assert_eq!(gate.update(Some(900), 512, 896, 8000), (true, true));
    }

    #[test]
    fn an_absent_sample_does_not_clear_pressure_or_count_as_recovery() {
        let mut gate = GrowthGate::new();
        assert_eq!(gate.update(None, 512, 896, 0), (true, false));
        assert_eq!(gate.update(Some(0), 512, 896, 1000), (false, true));
        assert_eq!(gate.update(Some(1000), 512, 896, 2000), (false, false));
        assert_eq!(gate.update(None, 512, 896, 3000), (false, false));
        assert_eq!(gate.update(Some(1000), 512, 896, 5000), (false, false));
        assert_eq!(gate.update(Some(1000), 512, 896, 8000), (true, true));
    }
}

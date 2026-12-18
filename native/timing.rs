// One consumer per lane key. Match Windows readings to Godot events instead
// of creating a second input path (important for Alt, focus and key repeats).
const MAX_AGE_US: u64 = 120_000;
const HISTORY: usize = 64;

struct Matcher {
    consumed: [u64; 256],
}

impl Matcher {
    fn reset(&mut self, now: u64) {
        self.consumed.fill(now);
    }

    // Readings arrive newest first. Take the oldest unconsumed edge of the
    // right polarity so two taps inside one frame keep their spacing.
    fn take(&mut self, key: u8, pressed: bool, now: u64, times: &[u64], states: &[u8]) -> i64 {
        let last = &mut self.consumed[key as usize];
        let since = (*last).max(now.saturating_sub(MAX_AGE_US));
        for i in (0..times.len()).rev() {
            let t = times[i];
            if t <= since || t > now || (states[i] != 0) != pressed {
                continue;
            }
            if states.get(i + 1) == Some(&states[i]) {
                continue;
            }
            *last = t;
            return t as i64;
        }
        *last = now;
        -1
    }
}

#[cfg(not(test))]
mod windows {
    use super::*;
    use std::{cell::RefCell, ffi::c_void};

    extern "C" {
        fn setup(api: *mut c_void, lib: *mut c_void, info: *mut c_void) -> u8;
        fn input_now() -> u64;
        fn endpoint_id() -> i64;
        fn read_history(
            key: i32,
            since: u64,
            times: *mut u64,
            states: *mut u8,
            capacity: i32,
        ) -> i32;
    }

    thread_local! {
        static MATCHER: RefCell<Matcher> = const { RefCell::new(Matcher { consumed: [0; 256] }) };
    }

    #[no_mangle]
    pub unsafe extern "C" fn hrc_init(api: *mut c_void, lib: *mut c_void, info: *mut c_void) -> u8 {
        setup(api, lib, info)
    }

    // -1: endpoint, 0: reset + clock sync, 1..255: down, 257..511: up.
    #[no_mangle]
    pub extern "C" fn timing_query(code: i64) -> i64 {
        if code == -1 {
            return unsafe { endpoint_id() };
        }
        let now = unsafe { input_now() };
        if now == 0 {
            return -1;
        }
        MATCHER.with(|cell| {
            let mut matcher = cell.borrow_mut();
            if code == 0 {
                matcher.reset(now);
                return now as i64;
            }
            if !(1..=511).contains(&code) || code == 256 {
                return -1;
            }
            let key = code as u8;
            let mut times = [0u64; HISTORY];
            let mut states = [0u8; HISTORY];
            let since = matcher.consumed[key as usize].max(now.saturating_sub(MAX_AGE_US));
            // The SDK adapter only reads the requested gameplay key, only
            // when this process owns the foreground window.
            let count = unsafe {
                read_history(
                    key.into(),
                    since,
                    times.as_mut_ptr(),
                    states.as_mut_ptr(),
                    HISTORY as i32,
                )
            } as usize;
            matcher.take(key, code < 256, now, &times[..count], &states[..count])
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fast_taps_chords_and_repeats() {
        let mut m = Matcher { consumed: [0; 256] };
        let times = [5100, 5000, 4000, 3000, 2000];
        let keys = [1, 1, 0, 1, 0];
        assert_eq!(m.take(83, true, 5200, &times, &keys), 3000);
        assert_eq!(m.take(68, true, 5200, &times, &keys), 3000);
        assert_eq!(m.take(83, false, 5200, &times, &keys), 4000);
        assert_eq!(m.take(83, true, 5200, &times, &keys), 5000);
        assert_eq!(m.take(83, true, 5200, &times, &keys), -1);
    }
    #[test]
    fn rejects_stale_future_and_paused() {
        let mut m = Matcher { consumed: [0; 256] };
        m.reset(3000);
        assert_eq!(m.take(1, true, 5000, &[2500], &[1]), -1);
        assert_eq!(m.take(1, true, 6000, &[6100], &[1]), -1);
        assert_eq!(m.take(1, true, 200000, &[7000], &[1]), -1);
        assert_eq!(m.take(1, true, 210000, &[], &[]), -1);
        assert!(HISTORY > 4);
    }
}

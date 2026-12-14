use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

use num::{BigRational, ToPrimitive};

pub fn pi() {
    const STEP: u64 = 1024;
    let workers = thread::available_parallelism().unwrap().get();
    let counter = AtomicU64::new(1); // odd denominators, stride 2*STEP
    let (tx, rx) = mpsc::channel::<BigRational>();

    thread::scope(|s| {
        // scatter: workers pull work from a shared counter
        for _ in 0..workers {
            let tx = tx.clone();
            let counter = &counter;
            s.spawn(move || loop {
                let start = counter.fetch_add(2 * STEP, Ordering::Relaxed);
                let sum: BigRational = (0..STEP)
                    .map(|o| {
                        let sign = if o % 2 == 0 { 1 } else { -1 };
                        BigRational::new(sign.into(), (start + 2 * o).into())
                    })
                    .sum();
                tx.send(sum).unwrap();
            });
        }
        drop(tx);

        // gather: single channel, consumed as an iterator
        let mut total = BigRational::ZERO;
        let mut t = Instant::now();
        for partial in rx {
            total += partial;
            if t.elapsed() >= Duration::from_secs(1) {
                t = Instant::now();
                println!("pi: {}", total.to_f64().unwrap() * 4.0);
            }
        }
    });
}

use std::collections::HashMap;
use std::error::Error;
use std::io::{self, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::{mpsc, RwLock};
use std::thread;
use std::time::{Duration, Instant};

const OP_GET: u8 = 0;
const OP_SET: u8 = 1;
const OP_ERROR: u8 = 2;

enum Request {
    Get { key: Vec<u8> },
    Set { key: Vec<u8>, value: Vec<u8> },
}

enum Response {
    Get { value: Option<Vec<u8>> },
    Set,
    Error,
}

type HandleResult = Result<(), Box<dyn Error>>;

fn parse_message(stream: &mut TcpStream) -> Result<Request, Box<dyn Error>> {
    let mut op = [0u8; 1];
    stream.read_exact(&mut op)?;

    let mut klen = [0u8; 8];
    stream.read_exact(&mut klen)?;
    let mut key = vec![0u8; u64::from_be_bytes(klen) as usize];
    stream.read_exact(&mut key)?;

    let msg = match op[0] {
        OP_GET => Request::Get { key: key },
        OP_SET => {
            let mut vlen = [0u8; 8];
            stream.read_exact(&mut vlen)?;
            let mut value = vec![0u8; u64::from_be_bytes(vlen) as usize];
            stream.read_exact(&mut value)?;

            Request::Set { key, value: value }
        }
        _ => return Err("invalid operation code".into()),
    };

    Ok(msg)
}

fn send_response(stream: &mut TcpStream, response: Response) -> io::Result<()> {
    match response {
        Response::Get { value } => {
            stream.write_all(&[OP_GET])?;
            if let Some(value) = value {
                stream.write_all(&(value.len() as u64).to_be_bytes())?;
                stream.write_all(&value)?;
            } else {
                stream.write_all(&[0; 8])?;
            }
        }
        Response::Set => {
            stream.write_all(&[OP_SET])?;
        }
        Response::Error => {
            stream.write_all(&[OP_ERROR])?;
        }
    }

    Ok(())
}

fn handle_conn(mut stream: TcpStream, store: &RwLock<HashMap<Vec<u8>, Vec<u8>>>) -> HandleResult {
    let msg = parse_message(&mut stream);
    let resp = match msg {
        Ok(Request::Get { key }) => {
            let v = {
                let kv = store.read().unwrap();
                kv.get(&key).cloned()
            };

            Response::Get { value: v }
        }
        Ok(Request::Set { value, .. }) if value.is_empty() => Response::Error,
        Ok(Request::Set { key, value }) => {
            let mut kv = store.write().unwrap();
            kv.insert(key, value);

            Response::Set
        }
        Err(e) => {
            eprintln!("Could not parse message: {e}");
            Response::Error
        }
    };

    send_response(&mut stream, resp)?;

    Ok(())
}

pub fn get(addr: &str, key: &[u8]) -> Result<Option<Vec<u8>>, Box<dyn Error>> {
    let mut stream = TcpStream::connect(addr)?;
    stream.write_all(&[OP_GET])?;
    stream.write_all(&(key.len() as u64).to_be_bytes())?;
    stream.write_all(key)?;

    let mut op = [0u8; 1];
    stream.read_exact(&mut op)?;
    if op[0] != OP_GET {
        return Err(format!("unexpected response op {}", op[0]).into());
    }

    let mut vlen = [0u8; 8];
    stream.read_exact(&mut vlen)?;
    let vlen = u64::from_be_bytes(vlen) as usize;
    if vlen == 0 {
        return Ok(None);
    }

    let mut value = vec![0u8; vlen];
    stream.read_exact(&mut value)?;
    Ok(Some(value))
}

pub fn set(addr: &str, key: &[u8], value: &[u8]) -> Result<(), Box<dyn Error>> {
    if value.is_empty() {
        return Err("empty values are not allowed".into());
    }
    let mut stream = TcpStream::connect(addr)?;
    stream.write_all(&[OP_SET])?;
    stream.write_all(&(key.len() as u64).to_be_bytes())?;
    stream.write_all(key)?;
    stream.write_all(&(value.len() as u64).to_be_bytes())?;
    stream.write_all(value)?;

    let mut op = [0u8; 1];
    stream.read_exact(&mut op)?;
    match op[0] {
        OP_SET => Ok(()),
        other => Err(format!("unexpected response op {other}").into()),
    }
}

pub fn kv_stress(addr: &str) {
    use rand::Rng;

    thread::scope(|s| {
        for _ in 0..4 {
            s.spawn(move || {
                let mut rng = rand::rng();
                loop {
                    let t0 = Instant::now();
                    let result = get(addr, b"foo");
                    let latency = t0.elapsed();
                    match result {
                        Ok(Some(v)) => {
                            println!("GET foo -> {} ({latency:?})", String::from_utf8_lossy(&v))
                        }
                        Ok(None) => println!("GET foo -> (not found) ({latency:?})"),
                        Err(e) => eprintln!("GET foo failed: {e}"),
                    }
                    thread::sleep(Duration::from_millis(rng.random_range(0..400)));
                }
            });
        }

        s.spawn(move || {
            for n in 0u64.. {
                match set(addr, b"foo", n.to_string().as_bytes()) {
                    Ok(()) => println!("SET foo <- {n}"),
                    Err(e) => eprintln!("SET foo failed: {e}"),
                }
                thread::sleep(Duration::from_millis(500));
            }
        });
    });
}

pub fn kv_server(addr: &str) -> io::Result<()> {
    let workers = thread::available_parallelism()?.get();
    let store = RwLock::new(HashMap::<Vec<u8>, Vec<u8>>::new());
    let listener = TcpListener::bind(addr)?;

    thread::scope(|s| {
        let txs: Vec<_> = (0..workers)
            .map(|_| {
                let store = &store;
                let (tx, rx) = mpsc::channel::<TcpStream>();
                s.spawn(move || {
                    for stream in rx {
                        if let Err(e) = handle_conn(stream, &store) {
                            eprintln!("Operation error: {e}");
                        }
                    }
                });
                tx
            })
            .collect();

        for (i, stream) in listener.incoming().enumerate() {
            match stream {
                Ok(conn) => txs[i % workers].send(conn).unwrap(),
                Err(e) => eprintln!("Connection error: {e}"),
            }
        }
        Ok(())
    })
}

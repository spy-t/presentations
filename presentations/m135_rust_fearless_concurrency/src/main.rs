mod kv;
mod pi;

use clap::{Parser, Subcommand};

#[derive(Parser)]
#[command(version, about = "fearless concurrency demos")]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Run the parallel Leibniz pi demo
    Pi,
    /// Run the key-value server
    #[command(name = "kv_server")]
    KvServer {
        #[arg(long, default_value = "127.0.0.1:7878")]
        addr: String,
    },
    /// Stress test a running kv server (4 readers + 1 writer)
    #[command(name = "kv_stress")]
    KvStress {
        #[arg(long, default_value = "127.0.0.1:7878")]
        addr: String,
    },
    /// Talk to a running kv server
    Kv {
        #[arg(long, default_value = "127.0.0.1:7878")]
        addr: String,
        #[command(subcommand)]
        op: KvOp,
    },
}

#[derive(Subcommand)]
enum KvOp {
    Get { key: String },
    Set { key: String, value: String },
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    match Cli::parse().command {
        Command::Pi => {
            pi::pi();
            Ok(())
        }
        Command::KvServer { addr } => {
            println!("KV server listening on {addr}");
            Ok(kv::kv_server(&addr)?)
        }
        Command::KvStress { addr } => {
            kv::kv_stress(&addr);
            Ok(())
        }
        Command::Kv { addr, op } => match op {
            KvOp::Get { key } => {
                match kv::get(&addr, key.as_bytes())? {
                    Some(value) => println!("{}", String::from_utf8_lossy(&value)),
                    None => println!("(not found)"),
                }
                Ok(())
            }
            KvOp::Set { key, value } => {
                kv::set(&addr, key.as_bytes(), value.as_bytes())?;
                println!("OK");
                Ok(())
            }
        },
    }
}

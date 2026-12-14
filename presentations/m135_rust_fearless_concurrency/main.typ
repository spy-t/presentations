#import "@preview/touying:0.8.0": *
#import themes.simple: *
#import "@preview/cetz:0.5.2"
#import "@preview/cetz-plot:0.1.4": chart, plot
#import "@preview/fletcher:0.5.8" as fletcher: edge, node
#import "@preview/codly:1.3.0" as codly
#import "@preview/codly-languages:0.1.10": *

#show: codly.codly-init.with()
#show raw.where(block: true): set text(size: 0.7em)

#codly.codly(
  languages: (
    rust: (name: "Rust"),
  ),
  display-icon: false,
  display-name: false,
  zebra-fill: none,
)


#let fletcher-diagram = touying-reduce.with(fletcher)

#show: simple-theme.with(aspect-ratio: "16-9", config-common(show-notes-on-second-screen: right))

#title-slide[
  #text(1.4em, weight: "bold")[
    Fearless Concurrency with Rust
  ]
]

== Ownership recap

A value ```rust T``` has a single owner.

```rust
fn consume(s: String) { ... }

fn main() {
  let t = String::from("Hello!"); // t is the owner of the string

  let t2 = t; // ownership is transferred to t2

  consume(t2); // ownership is transferred to consume()

  let t3 = t2; // error, t2 has moved
}
```

---

#text(size: 0.55em)[
  #codly.local(number-format: none)[
    ```
    error[E0382]: use of moved value: `t2`
      --> src/main.rs:26:12
       |
    22 |   let t2 = t; // ownership is transferred to t2
       |       -- move occurs because `t2` has type `String`, which does not implement the `Copy` trait
    23 |
    24 |   consume(t2); // ownership is transferred to consume()
       |           -- value moved here
    25 |
    26 |   let t3 = t2;
       |            ^^ value used here after move
       |
    note: consider changing this parameter type in function `consume` to borrow instead if owning the value isn't necessary
      --> src/main.rs:15:15
       |
    15 | fn consume(s: String) { 
       |    -------    ^^^^^^ this parameter takes ownership of the value
       |    |
       |    in this function
    help: consider cloning the value if the performance cost is acceptable
       |
    24 |   consume(t2.clone()); // ownership is transferred to consume()
       |             ++++++++
    ```
  ]
]

---

An owned value ```rust T``` is _dropped_ at the end of the scope.

```rust
fn consume(s: String) {
  println!("{s}");

  // s dropped here
}
```

== References and Borrowing recap

Owned values can be borrowed.

```rust
fn borrow_print(s: &String) {
  println!("{s}");
}

fn main() {
  let s = String::from("hello");
  borrow_print(&s); // borrows s
}
```

---

Mutable borrows are exclusive. Aliased XOR Mutable

```rust
fn borrow_print(s: &String) { println!("{s}"); }

fn mutable_borrow_clear(s: &mut String) { s.clear(); }

fn main() {
  let mut s = String::from("hello");
  let borrowed = &s;
  mutable_borrow_clear(&mut s); // tries to borrow mutably
  borrow_print(borrowed);       // but an immutable borrow is used later
}
```

---

#codly.local(number-format: none)[
  ```
  error[E0502]: cannot borrow `s` as mutable because it is also borrowed as immutable
    --> src/main.rs:27:24
     |
  26 |   let borrowed = &s;
     |                  -- immutable borrow occurs here
  27 |   mutable_borrow_clear(&mut s);
     |                        ^^^^^^ mutable borrow occurs here
  28 |   borrow_print(borrowed);
     |                -------- immutable borrow later used here
  ```
]

---

References are _*NOT*_ pointers.

```rust
fn dangle() -> &String {
  let s = String::from("hello");

  &s

  // s dropped here
}

fn main() {
  let dangling_reference = dangle(); // this would be really bad
}
```

---

#speaker-note[
  Foreshadowing...
]

#text(size: 0.75em)[
  #codly.local(number-format: none)[
    ```
    error[E0106]: missing lifetime specifier
      --> src/main.rs:15:16
       |
    15 | fn dangle() -> &String {
       |                ^ expected named lifetime parameter
       |
       = help: this function's return type contains a borrowed value, but there is no value for it to be borrowed from
    help: consider using the `'static` lifetime, but this is uncommon unless you're returning a borrowed value from a `const` or a `static`
       |
    15 | fn dangle() -> &'static String {
       |                 +++++++
    help: instead, you are more likely to want to return an owned value
       |
    15 - fn dangle() -> &String {
    15 + fn dangle() -> String {
    ```
  ]
]

== Onto threads

Spawn threads with ```rust thread::spawn()``` and wait for them to finish with ```rust .join()```

#grid(
  columns: (9fr, 6fr),
  [
    ```rust
    fn f() {
      let tid = std::thread::current().id();
      println!("Hello from thread {tid:?}");
    }

    fn main() {
      println!("Hello from main thread");
      std::thread::spawn(f).join().unwrap();
    }
    ```
  ],
  [
    ```
    Hello from main thread
    Hello from thread ThreadId(2)
    ```
  ],
)

== But how do we pass arguments to threads?

#pause

Easy! Just use closures

```rust
fn f(s: String) {
  println!("Meaning of life: {s}");
}

fn main() {
  let meaning = String::from("42");
  std::thread::spawn(|| {
    f(meaning);
  }).join().unwrap();
}
```

== Be careful though

The rust compiler cannot ensure that the thread won't outlive the thread that spawned it

```rust
fn f(s: &String) { println!("Meaning of life: {s}"); }

fn main() {
  let meaning = String::from("42");
  std::thread::spawn(|| {
    f(&meaning);
  }).join().unwrap();
}
```

---

#text(size: 0.65em)[
  #codly.local(number-format: none)[
    ```
    error[E0373]: closure may outlive the current function, but it borrows `meaning`, which is owned by the current function
      --> src/main.rs:20:22
       |
    20 |   std::thread::spawn(|| {
       |                      ^^ may outlive borrowed value `meaning`
    21 |     f(&meaning);
       |        ------- `meaning` is borrowed here
       |
    note: function requires argument type to outlive `'static`
      --> src/main.rs:20:3
       |
    20 | /   std::thread::spawn(|| {
    21 | |     f(&meaning);
    22 | |   })
       | |____^
    help: to force the closure to take ownership of `meaning` (and any other referenced variables), use the `move` keyword
       |
    20 |   std::thread::spawn(move || {
       |                      ++++
    ```
  ]
]

== Quick intro to lifetimes

References have an associated lifetime. This is often omitted and figured out automatically by the compiler.

```rust
fn main() {
    let x = 5;            // ----------+-- 'b
                          //           |
    let r = &x;           // --+-- 'a  |
                          //   |       |
    println!("r: {r}");   //   |       |
                          // --+       |
}                         // ----------+
```

---

But they sometimes need to be explicitly marked

```rust
fn max(a: &u32, b: &u32) -> &u32 {
    if a > b { a } else { b }
}
```

---

#codly.local(number-format: none)[
  ```
  error[E0106]: missing lifetime specifier
    --> src/main.rs:14:29
     |
  14 | fn max(a: &u32, b: &u32) -> &u32 {
     |           ----     ----     ^ expected named lifetime parameter
     |
     = help: this function's return type contains a borrowed value, but the signature does not say whether it is borrowed from `a` or `b`
  help: consider introducing a named lifetime parameter
     |
  14 | fn max<'a>(a: &'a u32, b: &'a u32) -> &'a u32 {
     |       ++++     ++          ++          ++
  ```
]

---

```rust
fn max<'a>(a: &'a u32, b: &'a u32) -> &'a u32 {
    if a > b { a } else { b }
}
```

== Back to threads

So what if we want to actually borrow from the parent thread?

#pause

Use a thread scope

```rust
fn f(s: &String) { println!("Meaning of life: {s}"); }

fn main() {
  let meaning = String::from("42");
  std::thread::scope(|s| {
    s.spawn(|| { f(&meaning); });
  });
}
```

== Poor man's garbage collector

#speaker-note[
  - What will happen if we try to send the `Rc` to another thread?
]

Let's use reference counting to implement a poor man's garbage collector

#text(size: 0.65em)[
  ```rust
  use std::rc::Rc;
  struct Parent { name: String }
  struct Child { name: String, parent: Rc<Parent> }

  fn main() {
    let p = Rc::new(Parent { name: String::from("parent") });
    let child_a = Child { name: String::from("child_a"), parent: p.clone() };
    let child_b = Child { name: String::from("child_b"), parent: p.clone() };
    println!("Child A parent: {}", child_a.parent.name);
    drop(p);
    println!("Child B parent: {}", child_b.parent.name);
  }
  ```
]

== It's nice to have someone watch your back

#speaker-note[
  - Why does rust prevent this?
]

#text(size: 0.65em)[
  ```rust
  fn main() {
    // snip
    std::thread::spawn(move || {
      let cloned_parent = child_b.parent.clone();
      println!("Cloned parent: {}", cloned_parent.name);
    }).join().unwrap();
  }
  ```
]

#text(size: 0.49em)[
  #codly.local(number-format: none)[

    ```
    error[E0277]: `Rc<Parent>` cannot be sent between threads safely
       --> src/main.rs:26:28
        |
     26 |           std::thread::spawn(move || {
        |           ------------------ ^------
        |           |                  |
        |  _________|__________________within this `{closure@src/main.rs:26:28: 26:35}`
        | |         |
        | |         required by a bound introduced by this call
     27 | |       let cloned_parent = child_b.parent.clone();
     28 | |       println!("Cloned parent: {}", cloned_parent.name);
     29 | |     }).join().unwrap();
        | |_____^ `Rc<Parent>` cannot be sent between threads safely
        |
        = help: within `{closure@src/main.rs:26:28: 26:35}`, the trait `Send` is not implemented for `Rc<Parent>`
    note: required because `child_b.parent` is used within this closure
    ```
  ]
]

== Atomics to the rescue

#text(size: 0.75em)[
  ```rust
  use std::sync::Arc;
  struct Parent { name: String }
  struct Child { name: String, parent: Arc<Parent> }

  fn main() {
    let p = Arc::new(Parent { name: String::from("parent") });
    let child_a = Child { name: String::from("child_a"), parent: p.clone() };
    let child_b = Child { name: String::from("child_b"), parent: p.clone() };
    println!("Child A parent: {}", child_a.parent.name);
    drop(p);
    println!("Child B parent: {}", child_b.parent.name);

    std::thread::spawn(move || {
      let cloned_parent = child_b.parent.clone();
      println!("Cloned parent: {}", cloned_parent.name);
    }).join().unwrap();
  }
  ```
]

== A note on ```rust Send``` and ```rust Sync```

```rust Send``` and ```rust Sync``` are the marker traits rust uses to model thread safety.

#pause

- A type ```rust T``` is ```rust Send``` IFF it is safe to send to another thread
#pause
- A type ```rust T``` is ```rust Sync``` IFF it is safe to _share_ between threads ie. ```rust T``` is ```rust Sync``` IFF ```rust &T``` is ```rust Send```.

== Traditional concurrency primitives

Rust supports traditional concurrency primitives like ```rust Mutex``` and ```rust Condvar``` (and various utilities built on them).


#text(size: 0.60em)[
  ```rust
  use std::sync::Mutex;

  fn main() {
    let v = vec![1, 2, 3, 4, 5];
    let len = v.len();
    let nums = Mutex::new(v);

    std::thread::scope(|s| {
      for _ in 0..len {
          s.spawn(|| {
              let num = nums.lock().unwrap().pop().unwrap();
              println!("{num}");
          });
      }
    });
  }
  ```
]

---

#text(size: 0.45em)[
  ```rust
  use std::sync::{Mutex, Condvar};

  fn main() {
    let v = vec![1, 2, 3, 4, 5];
    let len = v.len();
    let nums = Mutex::new(v);
    let start = Mutex::new(false);
    let start_cond = Condvar::new();

    std::thread::scope(|s| {
      for _ in 0..len {
          s.spawn(|| {
              let mut started = start.lock().unwrap();
              while !*started {
                  started = start_cond.wait(started).unwrap();
              }
              let num = nums.lock().unwrap().pop().unwrap();
              println!("{num}");
          });
      }
      
      println!("Wait 2 secs");
      std::thread::sleep(std::time::Duration::from_secs(2));
      let mut started = start.lock().unwrap();
      *started = true;
      start_cond.notify_all();
    });
  }
  ```
]

== But we can do better

#pause

#quote(block: true, attribution: [Go proverb])[
  Don't communicate by sharing memory; share memory by communicating.
]

== Message passing

Use channels to communicate between threads

#text(size: 0.8em)[
  ```rust
  use std::sync::mpsc;

  fn main() {
      let (tx, rx) = mpsc::channel();
      std::thread::spawn(move || loop {
          let msg = rx.recv().unwrap();
          println!("Received: {}", msg);
      });

      loop {
          tx.send(String::from("ping")).unwrap();
          std::thread::sleep(std::time::Duration::from_secs(2));
      }
  }
  ```
]

#focus-slide[Demo time!]

== An embarrassingly parallel problem

#pause

Calculate digits of #sym.pi using Leibniz's formula

$ frac(#sym.pi, 4) = sum_(k=0)^(#sym.infinity) frac((-1)^k, 2k + 1) $

ie.

$ #sym.pi = 4 (1 - frac(1, 3) + frac(1, 5) - frac(1, 7) + frac(1, 9) - ...) $

== Scatter Gather

#fletcher-diagram(
  node-fill: orange.lighten(60%),
  node-stroke: 0.7pt + black,
  node-inset: 16pt,
  node((1.5, 0), [Main thread], name: <main>),
  pause,
  node((0, 1), [Worker], name: <worker1>),
  node((1, 1), [Worker], name: <worker2>),
  node((2, 1), [Worker], name: <worker3>),
  node((3, 1), [Worker], name: <worker4>),

  edge(<main>, <worker1>, "->", [Scatter]),
  edge(<main>, <worker2>, "->"),
  edge(<main>, <worker3>, "->"),
  edge(<main>, <worker4>, "->"),

  pause,

  node((1.5, 2), [Main thread], name: <gather>),

  edge(<worker1>, <gather>, "->", [Gather], label-anchor: "east", label-sep: -10pt),
  edge(<worker2>, <gather>, "->"),
  edge(<worker3>, <gather>, "->"),
  edge(<worker4>, <gather>, "->"),
)

== Scatter Gather

=== Scatter

#text(size: 0.55em)[
  ```rust
  const STEP: u64 = 1024;
  let workers = thread::available_parallelism().unwrap().get();
  let counter = AtomicU64::new(1);
  let (tx, rx) = mpsc::channel::<BigRational>();
  thread::scope(|s| {
      for _ in 0..workers {
          let tx = tx.clone();
          let counter = &counter;
          s.spawn(move || loop {
              let start = counter.fetch_add(2 * STEP, Ordering::Relaxed);
              let sum = (0..STEP)
                  .map(|o| {
                      let sign = if o % 2 == 0 { 1 } else { -1i64 };
                      BigRational::new(sign.into(), (start + 2 * o).into())
                  })
                  .sum();
              tx.send(sum).unwrap();
          });
      }
  });
  ```
]

---

=== Gather

```rust
let mut total = BigRational::ZERO;
let mut t = Instant::now();
for partial in rx {
    total += partial;
    if t.elapsed() >= Duration::from_secs(1) {
        t = Instant::now();
        println!("pi: {}", total.to_f64().unwrap() * 4.0);
    }
}
```

== A less embarrassingly parallel problem

#pause

Network KV store

Clients send requests and receive responses
- `SET <key> <value>` #sym.arrow `ACK`
- `GET <key>` #sym.arrow `<value>`

== Fan out

#fletcher-diagram(
  node-fill: orange.lighten(60%),
  node-stroke: 0.7pt + black,
  node-inset: 16pt,
  node((1.5, 0), [Main thread], name: <main>),
  pause,
  node((0, 1), [Worker], name: <worker1>),
  node((1, 1), [Worker], name: <worker2>),
  node((2, 1), [Worker], name: <worker3>),
  node((3, 1), [Worker], name: <worker4>),

  edge(<main>, <worker1>, "->", [Fan out]),
  edge(<main>, <worker2>, "->"),
  edge(<main>, <worker3>, "->"),
  edge(<main>, <worker4>, "->"),

  pause,

  node((0, 2), [Client], name: <client1>),
  node((1, 2), [Client], name: <client2>),
  node((2, 2), [Client], name: <client3>),
  node((3, 2), [Client], name: <client4>),

  edge(<worker1>, <client1>, "->", [], label-anchor: "east", label-sep: -10pt),
  edge(<worker2>, <client2>, "->"),
  edge(<worker3>, <client3>, "->"),
  edge(<worker4>, <client4>, "->"),
)

== Some legwork

#text(size: 0.8em)[
```rust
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
```
]

== Setup

#text(size: 0.75em)[
  ```rust
  let store = RwLock::new(HashMap::<Vec<u8>, Vec<u8>>::new());
  let listener = TcpListener::bind(addr)?;
  thread::scope(|s| {
      let txs: Vec<_> = (0..workers)
          .map(|_| {
              let store = &store;
              let (tx, rx) = mpsc::channel::<TcpStream>();
              s.spawn(move || {
                  for stream in rx {
                      if let Err(e) = handle_conn(stream, &store) { eprintln!("Operation error: {e}"); }
                  }
              });
              tx
          }).collect();

          // fan out
  })
  ```
]

== Fan out

#speaker-note[
- Γιατί δεν είναι καλό αυτό;
]

```rust
for (i, stream) in listener.incoming().enumerate() {
    match stream {
        Ok(conn) => txs[i % workers].send(conn).unwrap(),
        Err(e) => eprintln!("Connection error: {e}"),
    }
}
```

== Connection handling

#speaker-note[
- Γιατί αυτό είναι πιο inefficient απο ότι θα μπορούσε;
]

#text(size: 0.5em)[
```rust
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
```
]

#focus-slide[
Thank you for listening!

Source at

https://github.com/spy-t/presentations
]

#import "@preview/touying:0.8.0": *
#import themes.simple: *
#import "@preview/cetz:0.5.2"
#import "@preview/cetz-plot:0.1.4": plot, chart
#import "@preview/fletcher:0.5.8" as fletcher: node, edge


#let fletcher-diagram = touying-reduce.with(fletcher)

  #show: simple-theme.with(aspect-ratio: "16-9", subtitle: "by Vinay Banakar et al.", config-common(show-notes-on-second-screen: right))

#title-slide[
 #text(1.4em, weight: "bold")[
   OBASE: Object-Based Address-Space Engineering to Improve Memory Tiering
 ]

 #v(0.5em)

 A system description paper of OBASE. An object-aware page layout optimization system.

 #text(size: 0.8em, fill: gray)[_by Vinay Banakar et al. — OSDI '26_]
]

== But first, a problem!

DRAM is the cost driver of modern datacenters.

Datacenter-scale workloads require copious amounts of DRAM (think KV stores, in-memory caches, packet processors etc.)

#pause

#align(horizon)[
  $ "big need" #sym.times "big cost" #sym.eq "not good" $
]

== A solution!

Tier memory with larger but slower tiers (compressed memory, CXL-attached memory, SSDs)

#let memory-pyramid(arrow: false) = cetz.canvas({
  import cetz.draw: *
  chart.pyramid(
    (
      "CPU cache",
      "DRAM",
      "CXL-attached memory",
      "SSD"
    ),
    name: "pyramid",
    side-label: (content: "LABEL"),
    inner-label: (content: none),
    level-height: 2,
    level-style: gradient.linear(..color.map.crest)
  )
  if arrow {
    line(
      (rel: (1.5, 0), to: "pyramid.chart.levels.3.east"),
      ((rel: (1.5, 0), to: "pyramid.chart.levels.3.east"), "|-", "pyramid.chart.levels.0.east"),
      mark: (end: ">"),
      name: "arrow"
    )
    content((rel: (0.3, 0), to: "arrow.end"), anchor: "west")[Frequent access]
    content((rel: (0.3, 0), to: "arrow.start"), anchor: "west")[Infrequent access]
  }
})

#memory-pyramid()

== A solution! But we can do better

Use kernel page table metrics and hardware counters to demote infrequently accessed pages to slower tiers.

#memory-pyramid(arrow: true)

#speaker-note[
- Cache -> DRAM: CPU
- DRAM -> CXL-attached memory: kernel (NUMA, Meta's TPP)
- Any memory -> SSD: kernel (swap)

kswapd, Meta's Transparent Memory Offloading (TMO), Meta's Transparent Page Placement
]

== The solution to the problem has a problem

Unfortunately page-based hotness tracking falls short.

#pause

A page can be marked hot due to a hot object residing within it, while made up of mostly cold bytes.

#align(center)[
#cetz.canvas({
  import cetz.draw: *

  // Four pages
  set-style(fill: blue.lighten(60%), stroke: black)

  rect((0.5, 0.5), (3.5, 2), name: "p1")

  // Second page has 4 objects
  rect((4, 0.5), (4.75, 2), name: "c1")
  rect((4.75, 0.5), (5.5, 2), name: "c2")
  rect((5.5, 0.5), (6.25, 2), fill: red, name: "hot-object")
  rect((6.25, 0.5), (7, 2), name: "c3")
  rect-around("c1", "c2", "hot-object", "c3", fill: none, stroke: (paint: orange, thickness: 4pt), padding: 0.2,  name: "hot-page")

  rect((7.5, 0.5), (10.5, 2))
  rect((11, 0.5), (12.5, 2), name: "p4")

  on-layer(-1, {
    rect-around("p1", "p4", fill: gray.lighten(60%), padding: 0.5, name: "address_space")
  })
  content((rel: (1.1, -1), to: "address_space.south-west"))[Address space]
})
]

== Cold is the new hot

Traces from production Google workloads confirm the phenomenon called *hotness fragmentation*.

#align(center)[
  #image("granularity_gap.png", width: 60%)
]

The ratio of bytes to pages accessed is often suboptimal and sometimes abysmal.

== Hotness is transient

Not only is hotness fragmented, it also changes over time.

#align(center)[
  #figure(
    image("meta_trace.png"),
    supplement: none,
    caption: [Production traces from Meta workload]
  )
]

#speaker-note[
- Ο χρόνος είναι λογικός, ανα 10 εκ. operations πάνω στο data structure
- Ο άξονας X είναι τα 5 εκ. πιο accessed κλειδιά (συνολικά)
- Το χρώμα υποδηλώνει πόσες φορές αυτο το κλειδί έγινε access την δεδομένη λογική χρονική στιγμή
- Οι οριζόντιες άσπρες μπάντες υποδηλώνουν οτι πολλά κλειδιά "κρυώσανε" ταυτόχρονα
- Το workload έχει "φάσεις"
]

----

#align(center)[
  #figure(
    image("twitter_trace.png"),
    supplement: none,
    caption: [Production traces from Twitter workload]
  )
]

#speaker-note[
- Το workload είναι σποραδικό και bursty
- Πολλά κλειδιά γίνονται access πολύ για κάποιο διάστημα και μετά καθόλου για κάποιο άλλο διάστημα
]

== How to solve this?
#pause

-- Easy! Just classify objects as "hot" or "cold" and move them around in the heap so hot objects cluster together!

#pause

-- But these are datacenter-scale workloads.
#list(
indent: 1em,
[mostly using unmanaged languages that assume stable object addresses],
[cannot afford to stop the world and inefficiencies are magnified due to scale]
)

== Enter OBASE

OBASE tries to address this problem space.

#pause

- How to relocate objects safely and transparently
#pause
- Without degrading performance
#pause
- While hotness shifts with time
#pause
- Without stopping the world and while the objects have live references


== We need a guide

Programmers annotate relocatable objects with ```cs Guide<T>```.

#pause

Guides contain the current location of the object + metadata.

#pause

Enforced through 3 compiler passes:
- Type level pass rewrites annotated pointer dereferences to invoke the guide.
- Instrumentation pass injects hooks at access sites so OBASE can observe uses
- Validation pass ensures that annotated objects are not used in unsupported ways

== Guide to tracker

Guides themselves track per-object accesses with low overhead.

Use high unreserved pointer bits for metadata storage.

Use atomic `Read-Modify-Write` (RMW) to set a single `accessed` bit to avoid cache-coherence traffic.

// NOTE: guide pointer diagram

== Somebody call the collector

A separate component called the `Object Collector` (OC) operates as a control loop.

#pause 

A bitmap called `Sparse Object Data Activity` (SODA) which records virtual regions containing managed objects is periodically scanned.

#pause

Objects are classified as `HOT`, `COLD`, and `NEW`.

Objects that change classification are moved between heaps managed by the `Spatially-Aware Memory Allocator` (SAMA) 

== Not so fast

Reacting to a single inactive window would make classification jittery.

#pause

Solution: Track per-object `Consecutive Inactive Window` (CIW) counter in guide metadata.

#pause

Define threshold $C_t$ and classify as `COLD` when $"CIW" > C_t$.

== We need some tuning

Remember, workloads display time-variable hotness patterns.

#pause

Adapt $C_t$ dynamically using a `promotion rate` (PR) target:

$
"PR" = frac("unique COLD pages accessed", "working set size") #sym.times frac(60, "scan interval (s)")
$

- $"PR" >= "PR target" #sym.arrow.r.double C_t #sym.arrow C_t + 1$ (demotions revisited too often; demote more conservatively)
- $"PR" < "PR target" #sym.arrow.r.double C_t #sym.arrow C_t - 1$ (slack in the budget; reclaim more aggressively)

#speaker-note[
Ο στόχος δεν είναι να ελαχιστοποιηθούν τα COLD accesses αλλά να εγγυηθεί οτι τα COLD pages είναι ασφαλώς COLD
]

== Ok, can I relocate now?

Relocation must happen while references to the object are live.

#pause

Track per-object `Active Thread Count` (ATC) in the guide metadata.
- $"ATC" = 0 #sym.arrow$ safe to migrate

#pause

Guides register to a `Thread-local Active scope guard` (TAG) that is installed at public function entry and increment their count.

The TAG decrements the counts of all registered objects at function exit.

== Busy tracking

This is still too much overhead.

#pause

Turn ATC tracking on only during migration windows.

Coordinate with threads by epoch transition.

#align(center)[
  #image("atc_flow.png")
]

#speaker-note[
Εδώ αυξάνεται και το CIW
]

== Relocation time

Copy the object to the new heap and atomically change the guide to the new address.

#pause

But $"ATC" = 0$ means that the object is safe to _start_ relocating not that a thread will not try to access it again during relocation.

#pause

Take a page out of RDBMS' book and use an optimistic protocol.

---

#speaker-note[
Κάνουμε set και το `migration` bit
]

#align(center)[

#fletcher-diagram(
  node-fill: orange.lighten(60%),
  node-stroke: 0.7pt + black,
  node-inset: 16pt,
  node((.5, 0), [ATC = 0], name: "0", extrude: (0, 3)),
  pause,
  edge("->", [Start migration]),
  node((.5, 1), [Copy object to new heap]),
  pause,
  edge("->", [Atomic CAS], label-pos: 70%),
  
  node((0, 2), [Relocation successful]),
  pause,

  node((1, 2), [Commit fails]),
  edge((.5, 1), (1, 2), "->", [Thread access; CAS fails], label-pos: 70%),

)
]


== The devil is in the details

=== Guide layout

#align(center)[
  #block(height: 1fr)[
    #cetz.canvas({
     import cetz.draw: *

     let w = 1          // total width
     let unit = 0.15    // height per bit

     let segments = (
       (id: "atc", label: "ATC (up to 128 threads)", bits: 7, color: red.lighten(60%)),
       (id: "ciw", label: "CIW (up to 32 windows)", bits: 5, color: yellow.lighten(60%)),
       (id: "heap", label: "Heap", bits: 2, color: orange.lighten(60%)),
       (id: "access_bits", label: "Access & Migration", bits: 2, color: green.lighten(60%)),
       (id: "reserved", label: "Reserved", bits: 48, color: blue.lighten(60%)),
     )

     let prev = none
     for (i, s) in segments.enumerate() {
       let name = s.id
       let h = s.bits * unit

       if prev == none {
         // first segment: top-left at origin
         rect((0, 0), (rel: (w, -h)), name: name, stroke: 0.8pt, fill: s.color)
       } else {
         let sw = (name: prev, anchor: "south-west")
         rect(sw, (rel: (w, -h), to: sw), name: name, stroke: 0.8pt, fill: s.color)
       }

       content(name + ".east", anchor: "base-west", padding: 0.15, text(9pt)[#s.label])
       content((name: name, anchor: "west"),
         anchor: "west", padding: 0.15,
         text(8pt)[#s.bits bits])

       prev = name
     }

     // annotate the whole thing using outer anchors
     content("atc.north-west", anchor: "south-east", padding: 0.1, text(8pt)[bit 63])
     content("reserved.south-west", anchor: "north-east", padding: 0.1, text(8pt)[bit 0])
   })
  ]
]

---

=== TAG layout

Exploit pointer locality to achieve sparsity.

Encode 16 close pointers  as a base address + 32-bit deltas in 2 cache lines.

#pause

#align(center)[
  #table(
    columns: 2,
    [Address], [Value],
    [0x0100], [0xf800],
    [0x0108], [32],
    [0x010C], [256],
    [...], [...]
  )
]

---

=== SODA layout

#speaker-note[
2 level data structure
]

Divide address space into 8MiB blocks.

Divide each block into a dynamically sized bitmap of up to 16384 64-bit words.

#pause

#align(center)[
#scale(150%, reflow: true)[
#cetz.canvas({
  import cetz.draw: *

  let bw = 1.4   // block width
  let bh = 0.55  // block height
  let n = 3      // blocks shown before dots

  // --- virtual address space: vertical stack of blocks ---
  let prev = none
  for i in range(n) {
    let name = "blk" + str(i)
    let tl = if prev == none { (0, 0) } else { (name: prev, anchor: "south-west") }
    rect(tl, (rel: (bw, -bh), to: tl), name: name, stroke: 0.8pt,
         fill: if i == 1 { gray.lighten(80%) } else { none })
    content(name + ".west", anchor: "base-east", padding: 0.15, text(8pt)[Block #i])
    prev = name
  }
  content((rel: (0, -0.1), to: "blk2.south"), anchor: "north", text(12pt)[#sym.dots.v])
  content((rel: (0, -0.65), to: "blk2.south"), anchor: "north", text(8pt)[virtual address space])

  // --- zoom: fixed-size slots of block 1 ---
  let s = 0.42   // slot width
  let sh = 0.55  // slot height
  let bits = (1, 0, 1, 1, 0, 1, 0, 0)

  prev = none
  for i in range(bits.len()) {
    let name = "slot" + str(i)
    let tl = if prev == none {
      (rel: (2.8, 0.3), to: "blk1.north-east")
    } else {
      (name: prev, anchor: "north-east")
    }
    rect(tl, (rel: (s, -sh), to: tl), name: name, stroke: 0.8pt,
         fill: if bits.at(i) == 1 { orange.lighten(60%) } else { none })
    prev = name
  }
  content((rel: (0.25, 0), to: "slot7.east"), anchor: "west", text(10pt)[#sym.dots.h])

  // zoom guides
  line("blk1.north-east", "slot0.north-west", stroke: (dash: "dashed", paint: gray))
  line("blk1.south-east", "slot0.south-west", stroke: (dash: "dashed", paint: gray))

  // --- 64-bit bitmap above the slots ---
  prev = none
  for i in range(bits.len()) {
    let name = "bit" + str(i)
    let tl = if prev == none {
      (rel: (0, 1.0), to: "slot0.north-west")
    } else {
      (name: prev, anchor: "north-east")
    }
    rect(tl, (rel: (s, -0.35), to: tl), name: name, stroke: 0.8pt,
         fill: blue.lighten(70%))
    content(name + ".center", text(9pt)[#bits.at(i)])
    // map set bits to their slot
    if bits.at(i) == 1 {
      line(name + ".south", "slot" + str(i) + ".north",
           stroke: (dash: "dotted", thickness: 0.6pt), mark: (end: ">"))
    }
    prev = name
  }
  content((rel: (0.25, 0), to: "bit7.east"), anchor: "west", text(10pt)[#sym.dots.h])

  // labels
  content("bit0.west", anchor: "base-east", padding: 0.15, text(8pt)[64-bit bitmap])
  content((rel: (0, -0.3), to: "slot0.south-west"), anchor: "north-east", text(8pt)[fixed-size slots])

  // legend
  let lg = (rel: (1.4, -0.7), to: "slot0.south-west")
  rect(lg, (rel: (0.25, -0.25), to: lg), fill: orange.lighten(60%), stroke: 0.8pt, name: "lg")
  content("lg.east", anchor: "base-west", padding: 0.1, text(8pt)[guide present])
})
]
]

---

=== Kernel hints and optimization

Use `MADV_` hints to nudge the kernel to do the right thing.

#align(center)[
  #image("./heap_states.png")
]

#pause

Unfortunately `MADV_PAGEOUT` hits an inefficient code path, so a kernel patch was needed to batch the operation.

== Evaluation: is it any good?

#speaker-note[
- Intel Xeon Gold 5218 (16 cores, SMT disabled)
- Ubuntu 22.04, Linux 6.12
- 2 memory tiers
  - 2 #sym.times 16GB DDR4 @ 2400MHz
  - 4 #sym.times 128GB Intel Optane DC Persistent Memory 100
- 512GB Intel P4800X Optane SSD for swap tests
- CrestDB concurrent in-memory KV store integrating popular data structures
]

Evaluate across 4 axis:

#pause
- *Effectiveness*: does it reduce hotness fragmentation and memory footprint?
#pause
- *Backend synergy*: how much does it improve effectiveness of existing page-based reclamation and tiering backends?
#pause
- *Overhead & Scalability*: what overheads does it introduce and do they scale with thread count?
#pause
- *Dynamic behavior*: does it adapt to long-running, real-world workloads?

---

=== Effectiveness #emoji.checkmark.box

#speaker-note[
- CHM #sym.arrow Linux, HAProxy hash table
- Herlihy #sym.arrow Cassandra, CockroachDB skip list
- Workloads
  - A #sym.arrow 50% writes
  - B #sym.arrow 5% writes
  - C #sym.arrow read-only
- Figure (b) #sym.arrow page utilization after 3 OBASE scan intervals
]

Evaluate with CrestDB + the Yahoo! Cloud Serving Benchmark

#align(center)[
  #image("obase_effectiveness.png", width: 37%)
]

---

=== Backend synergy #emoji.checkmark.box

#speaker-note[
- Active working set of 4GB
- Cgroup has hard limit but performance collapses as hot objects are evicted
- Other backends achieve better RSS reduction with higher throughput
]

RSS reduction without throughput loss for page-based reclamation backends.

#align(center)[
  #image("backend_synergy.png", width: 70%)
]

=== Backend synergy #emoji.checkmark.box + #emoji.checkmark.box

#speaker-note[
- Compared with baseline where all data resides on the slow tier
- Better performance across all backends since page utilization increased
]

Stable performance even with low DRAM:CXL ratios for memory tiering backends.

#align(center)[
  #image("tiering.png", width: 80%)
]

---

=== Overhead & Scalability #emoji.checkmark.box

#speaker-note[
- Impact measured with no reclamation or tiering backends active
- Normalized to uninstrumented baseline
- Corelated with number of guides touched by operation
  - Hash table touches few guides
  - Skip lists and B+Trees touch a lot
]

Single digit percentage performance impact.

#align(center)[
  #image("overhead.png", width: 70%)
]

---

=== Overhead & Scalability #emoji.checkmark.box + #emoji.checkmark.box

#speaker-note[
- Throughput scales with thread count
- Overhead remains bounded
- Measured against DRAM-only baseline with *no memory pressure*
]

Bounded performance overhead as thread count scales.

#align(center)[
  #image("./overhead_scalability.png", width: 70%)
]


---

=== Real-world adaptability #emoji.checkmark.box

#speaker-note[
- Replay each trace on CrestDB
- TMO is a tiering backend by Meta
- Meta CacheLib #sym.arrow read-heavy (83%) with gradually shifting popular keys
- DBench Mixgraph #sym.arrow read-heavy (85%)
- Twitter Cluster 7 #sym.arrow high skew with small concetrated working set of reads and writes
  - High skew concentrates working set into fewer hot objects #sym.arrow large reduction
- Twitter Cluster 23 #sym.arrow write heavy (60%) with low skew and deletes
]

Increases page utilization and reduces memory use.

#align(center)[
  #image("./production_results.png")
]

---

=== Real-world adaptability #emoji.checkmark.box + #emoji.checkmark.box

#speaker-note[
- Workload shift at $t=5400s$ causes spike that is dampened by the controller
]

Cold threshold adapts and maintains target promotion rate.

#align(center)[
  #image("./cold_threshold_adaptation.png")
]

== My take: Advantages

#pause
- It works!
#pause
- Requires minimal source changes.
#pause
- Stays mostly out of the way of application threads.

== My take: Disadvantages

#pause
- Still requires source changes.
#pause
- Imposes constraints. Can't use pointer arithmetic or cache addresses. 
#pause
- Does not generalize. Some data structures like doubly-linked lists and graphs are completely unsupported.
#pause
- Pointer metadata smuggling could conflict with other tooling that does the same thing.


#focus-slide[Thank you for listening!]

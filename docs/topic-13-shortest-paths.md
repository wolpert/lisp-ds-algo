# Topic 13: Shortest paths, and a second package

Breadth-first search finds the path with the fewest edges. Real maps have
edges with *lengths*, and the fewest-edges route is often not the shortest
one. In this topic you'll add weighted shortest paths to your graph:
Dijkstra's algorithm, built on the binary heap from Topic 8, and the slower
but more forgiving Bellman-Ford algorithm.

The new code goes in a **second package**. Until now everything has lived
in `DS-ALGO`. A library with two packages is the normal case in Lisp, and
getting them to see each other is a skill of its own: this lesson shows you
the error messages you get when you get it wrong, so you recognize them.

Read the [introduction](introduction.md) if you haven't. This lesson needs
Topic 8 (heap) and Topic 12 (graph).

## Goals

By the end you will be able to:

- Explain Dijkstra's algorithm, and why it needs non-negative weights.
- Implement it with a binary heap and *lazy deletion*, because the heap has
  no "decrease priority" operation.
- Explain what Bellman-Ford buys you and what it costs.
- Create a package, export from it, and make it use another package in
  three different ways, and say when each is the right choice.
- Recognize the three errors you get when a package can't see a name.
- Return several values from a function and use them in tests.

## What you'll build

In package `DS-ALGO.PATHS`, in `src/paths-package.lisp` and
`src/paths.lisp`:

| Name | Does |
|------|------|
| `(dijkstra source graph)` | `(values distances predecessors)`, both `equal` hash tables. Signals `negative-weight` for a negative edge |
| `(bellman-ford source graph)` | Same two values, but negative edges are fine. Signals `negative-cycle` |
| `(shortest-path source target graph &key (algorithm :dijkstra))` | `(values path total-distance)`, or `(values NIL NIL)` if `target` is unreachable |
| `negative-weight` | Error; reader `negative-weight-edge` returns the list `(from to weight)` |
| `negative-cycle` | Error |

The two tables:

- **distances**: vertex to shortest distance from `source`, for every
  *reachable* vertex. `source` itself maps to 0. Unreachable vertices have
  no entry.
- **predecessors**: vertex to the vertex just before it on a shortest path
  from `source`. `source` and unreachable vertices have no entry.

Decisions made for you:

- An unknown `source` signals a plain `error`.
- `dijkstra` checks **every** edge in the graph for a negative weight
  before it starts, not just the edges it happens to reach.
- `shortest-path` from a vertex to itself is `(values (list source) 0)`.
- `shortest-path` with an unknown `:algorithm` signals an error.

## Before you start

```sh
make test     # green, with Topics 0 to 12 done
```

You need the Topic 12 graph API (`graph-vertices`, `graph-neighbors`,
`graph-edge-weight`, and the small `graph-has-vertex-p`), and the Topic 8
heap: `make-heap` with `:key`, `heap-insert`, `heap-pop`, `heap-empty-p`.

---

## Concepts

### Shortest paths in a weighted graph

The weight of a path is the sum of its edge weights. **Single-source
shortest paths** asks for the lightest path from one *source* vertex to
every other vertex. Both algorithms in this lesson answer that question,
and they answer it in two tables: the distance to each vertex, and, for
each vertex, the *predecessor* on its best path. The predecessor table is
compact: a whole shortest-path tree stored as one hash table. To get the
path to a vertex, start there and keep asking "who was your predecessor?"
until you reach the source.

Here is the graph the tests use (edge labels are weights):

```
          2         3
     a ------- b ------- d
      \        |        /
       \10     |1      /1
        \      |      /
         `---- c ----'
```

The direct edge `a - c` costs 10, but `a - b - c` costs 3. The shortest way
to `d` is `a, b, c, d`, total 4: more edges than the route `a, b, d`
(total 5), and lighter.

### Dijkstra's algorithm

Keep a **frontier** of vertices you've reached, each with the best distance
found so far. Repeatedly take the frontier vertex with the *smallest*
distance, and treat that distance as final. Then look at its neighbors: if
going through this vertex beats the best distance known for a neighbor,
record the better distance (and the predecessor), and put the neighbor on
the frontier.

Why is "smallest distance on the frontier is final" correct? Any other
route to that vertex would have to leave the frontier through some vertex
that is already at least as far away, and then add *more* distance. That
last step is only true if no edge has a negative weight. With a negative
edge, a route that looks long could get cheaper later, and the argument
collapses. This is why `dijkstra` refuses negative weights.

The frontier is a **priority queue**: you want "the smallest" quickly. That
is the heap. There is one snag. When you find a better distance for a
vertex that is already on the frontier, you'd like to lower its priority,
but a binary heap has no efficient "find this item and change it". The
standard workaround is **lazy deletion**: insert a *second* entry for the
vertex with the new, smaller distance, and leave the old entry in place.
The old one is now stale. When you eventually pop a stale entry, you notice
that its distance is bigger than the one in the `distances` table, and
skip it.

Heap entries are `(distance . vertex)` pairs, and your heap is told to
order them by the `car` using its `:key` option (Topic 8).

Walk through the test graph from `a`:

| Pop | Action | Frontier afterwards |
|-----|--------|---------------------|
| `(0 . a)` | `b` gets 2, `c` gets 10 | `(2 . b) (10 . c)` |
| `(2 . b)` | `d` gets 5; `c` improves from 10 to 3 | `(3 . c) (5 . d) (10 . c)` |
| `(3 . c)` | `d` improves from 5 to 4 | `(4 . d) (5 . d) (10 . c)` |
| `(4 . d)` | nothing improves | `(5 . d) (10 . c)` |
| `(5 . d)` | **stale**: `d` is already 4, skip | `(10 . c)` |
| `(10 . c)` | **stale**: `c` is already 3, skip | empty |

The total cost is about E log V: each edge can insert one entry, and the
heap does a log-time operation per entry.

### Bellman-Ford

Dijkstra's greed fails with negative edges. Bellman-Ford is plain and
robust: **relax every edge, V - 1 times**. To *relax* an edge `u -> v` with
weight `w` means "if `distance(u) + w` is less than `distance(v)`, update
`distance(v)` and its predecessor." A shortest path has at most V - 1 edges
(it never repeats a vertex), and each pass is guaranteed to fix at least
one more edge along every shortest path, so V - 1 passes are enough. The
cost is V times E, much slower than Dijkstra.

The bonus: after V - 1 passes, run **one more**. If any edge can *still*
be relaxed, there is a **negative cycle**: a loop whose total weight is
negative, so you could go around it forever, making your total ever
smaller. Shortest paths don't exist, so signal `negative-cycle`. An
undirected edge with a negative weight is the simplest negative cycle: go
`u -> v -> u -> v ...`.

(You can stop early when a whole pass changes nothing. A negative cycle the
source can't reach never affects the answer: only relax edges that start at
a vertex you've reached.)

### Packages: `:use`, `:import-from`, and local nicknames

A **package** maps names to symbols. `DS-ALGO.PATHS` is a new namespace,
so the names `dijkstra` and `shortest-path` can't collide with anything in
`DS-ALGO`. It also means that code inside `DS-ALGO.PATHS` can't see
`graph-neighbors` unless you arrange it. Three ways:

**1. `:use`** imports *every exported symbol* of the other package. Both of
these are `:use` already: `DS-ALGO/TESTS` uses `DS-ALGO` and `FIVEAM`.

```lisp
(defpackage :demo-use (:use :cl :ds-algo))
(in-package :demo-use)
'stack-pop                          ; the symbol DS-ALGO:STACK-POP
```

Convenient, but it takes the whole export list and drops it into your
namespace. If two used packages export the same name you get a conflict
(you saw one in Topic 0), and a new export added upstream next month can
break you.

**2. `:import-from`** brings in only the symbols you name.

```lisp
(defpackage :demo-import
  (:use :cl)
  (:import-from :ds-algo #:make-stack #:stack-push))
(in-package :demo-import)
(let ((s (make-stack))) (stack-push 1 s) (ds-algo:stack-pop s))   ; => 1
```

Explicit and conflict-free, but you must maintain the list. A name you
forget is not an error: the reader quietly creates a *new, unrelated*
symbol in your package (`DEMO-IMPORT::STACK-POP`). You'll get an
"undefined function" at run time. This is the Topic 0 sidebar again.

**3. Local nicknames** give another package a short name, visible only
inside this one.

```lisp
(defpackage :demo-nick
  (:use :cl)
  (:local-nicknames (:ds :ds-algo)))
(in-package :demo-nick)
'ds:stack-pop                       ; the symbol DS-ALGO:STACK-POP
(find-package :ds)                  ; => #<PACKAGE "DS-ALGO">
```

Now every use of a `DS-ALGO` name is written `ds:name`, so the code says
where each thing comes from, and nothing is imported by accident. The
nickname exists only inside `DEMO-NICK`: from `CL-USER`, `(find-package
:ds)` is `NIL`. Local nicknames are an SBCL feature (and several other
implementations), not part of standard Common Lisp; since this project
targets SBCL, that's fine.

Single colon versus double: `pkg:name` works only if `name` is
**exported**. For an internal symbol the reader refuses:

```
The symbol "GRAPH-ORDER" is not external in the DS-ALGO package.
```

`pkg::name` reaches in anyway, which is for debugging, not for library
code.

Try all three at the REPL, then clean up with `(delete-package :demo-use)`
and the same for `:demo-import` and `:demo-nick`.

This lesson uses option 3 twice: `DS-ALGO.PATHS` nicknames `DS-ALGO` as
`ds`, and the test package nicknames `DS-ALGO.PATHS` as `paths`.

### Conditions that carry data

You did this in Topic 7. `negative-weight` has a slot `edge` holding the
list `(from to weight)` and a `:report` that prints it; the reader
`negative-weight-edge` lets a handler see which edge is the problem.
`negative-cycle` needs no data.

---

## Setup

1. Create `src/paths-package.lisp`: just the package definition. (Part 1
   builds it.)
2. Create `src/paths.lisp`, starting with `(in-package :ds-algo.paths)`.
3. In `ds-algo.asd`, `paths-package` must come **after** `graph` and
   **before** `paths`, in the `ds-algo` system:

   ```lisp
   (:file "graph")
   (:file "paths-package")
   (:file "paths")
   ```

   and in `ds-algo/tests` add `(:file "paths-tests")` after the last test
   file.
4. Create `tests/paths-tests.lisp` with the header:

   ```lisp
   (in-package :ds-algo/tests)

   (def-suite paths-suite :in all-tests :description "Shortest-path tests.")
   (in-suite paths-suite)
   ```

   It's in the *same* test package as the graph tests, so it can use
   `build-graph` from Topic 12.

Note that nothing is added to the `:export` list of `DS-ALGO`. This
topic's names are exported by the new package.

---

## Part 1: A package that the tests can't see yet

You'll make the mistake on purpose, one step at a time, so each error
message is familiar.

### Tests first

Add the sample graph and a first test to `tests/paths-tests.lisp`:

```lisp
(defun distance-to (vertex table)
  (values (gethash vertex table)))

(defun sample-weighted-graph ()
  (build-graph '((a b 2) (b d 3) (a c 10) (b c 1) (c d 1))))

(test dijkstra-finds-shortest-distances
  (multiple-value-bind (dist pred) (paths:dijkstra 'a (sample-weighted-graph))
    (is (= 0 (distance-to 'a dist)))
    (is (= 2 (distance-to 'b dist)))
    (is (= 3 (distance-to 'c dist)))
    (is (= 4 (distance-to 'd dist)))
    (is (eq 'b (gethash 'c pred)))
    (is (eq 'c (gethash 'd pred)))
    (is (null (nth-value 1 (gethash 'a pred))))))
```

`distance-to` returns just the first value of `gethash` (the extra
parentheses around `values` drop the second), so it can sit in the middle
of an expression.

### Error 1: the package does not exist

Compile the test with `C-c C-c`. SLIME reports a read error. In a fresh
image the same thing under `make test` looks like this:

```
; caught ERROR:
;   READ error during COMPILE-FILE:
;
;     Package PATHS does not exist.
;
;       Line: 23, Column: 50, File-Position: 677
```

(The line and column will differ, and SLIME words the heading a little
differently, but the message `Package PATHS does not exist.` is the one to
look for.) The reader met `paths:dijkstra`, looked for a package called `PATHS`, and
found none. Nothing was compiled: this is a failure of *reading*, which
happens before compiling.

### Error 2: define the package, forget the nickname

Create `src/paths-package.lisp` with a `defpackage` form for
`:ds-algo.paths`. It needs:

- `(:use :cl)`, and nothing else;
- `(:local-nicknames (:ds :ds-algo))`;
- an `:export` list with `dijkstra`, `bellman-ford`, `shortest-path`,
  `negative-weight`, `negative-weight-edge`, and `negative-cycle`.

Add the files to `ds-algo.asd`, then `,load-system` RET `ds-algo/tests`
RET (or `C-c C-k` the package file). Recompile the test: the error from
Error 1 is still there. The package exists now, but `DS-ALGO/TESTS` has no
way to say `paths:`.

### Fix it in the test package

Open `tests/package.lisp`. You have two choices, and you should think about
which you prefer before reading on:

- add `:ds-algo.paths` to the `:use` list, so tests write `dijkstra`; or
- add a local nickname, so tests write `paths:dijkstra`.

This lesson uses the second: in the tests it's clear at a glance which
names come from the new package, and the exports of `DS-ALGO.PATHS` can
never collide with a test name. Add this line to the `defpackage`:

```lisp
  (:local-nicknames (:paths :ds-algo.paths))
```

`C-c C-c` on the `defpackage` form. Redefining a package in a running image
is fine for adding a nickname (and removing one, if you change your mind).
Recompile the test.

### Error 3: the other way to miss

Now try the opposite mistake. Temporarily change the test to use bare
`dijkstra`, with no nickname and no `:use`, and compile it. There is no
read error: the reader *interned a brand-new symbol*,
`DS-ALGO/TESTS::DIJKSTRA`. At run time:

```
The function DS-ALGO/TESTS::DIJKSTRA is undefined.
```

Your `DS-ALGO.PATHS:DIJKSTRA` is a different symbol that happens to share
a name. The same trap hides in `signals`: write `(signals negative-weight
...)` without the prefix and you get

```
unknown type specifier: NEGATIVE-WEIGHT
```

instead of a clear failure. When a name "doesn't work" and it looks right,
check `(symbol-package 'the-name)`. Put the `paths:` back.

### SLIME tip: who owns this name?

Whenever you're unsure which package a name belongs to:

```lisp
(symbol-package 'paths:dijkstra)          ; => #<PACKAGE "DS-ALGO.PATHS">
(apropos-list "DIJKSTRA" :ds-algo.paths)  ; => (DS-ALGO.PATHS:DIJKSTRA)
(describe 'paths:dijkstra)                ; docstring, arglist, source file
(sb-ext:package-local-nicknames :ds-algo/tests)
                                          ; => (("PATHS" . #<PACKAGE "DS-ALGO.PATHS">))
```

(`apropos` with no package argument searches everything, and in this
project it lists every test whose name contains `DIJKSTRA` too.) In the
source, `M-.` on `paths:dijkstra` jumps to its definition, and `C-c C-d d`
shows the docstring, as usual.

**Checkpoint:** the test now compiles. It still fails, but for the right
reason: `dijkstra` isn't defined yet (`The function DS-ALGO.PATHS:DIJKSTRA
is undefined`).

---

## Part 2: Dijkstra

### Tests first

You already have the main test. Add:

- Unreachable vertices have no entry: for edges `(a b 1) (c d 1)`, from
  `a` the distances table has 2 entries, the predecessors table 1, and
  `c` is not in the distances table.
- A single-vertex graph: one entry, distance 0.
- Direction is respected (directed edges `(a b 1) (b c 1)`: `c` is 2 from
  `a`, and from `c` there's no way to `a`).
- **A later, shorter route replaces the first one found.** With directed
  edges `(a z 10) (a b 1) (b c 1) (c z 1)`, the distance to `z` is 3, not
  10.
- Zero weights and float weights: directed `(a b 0) (b c 0.5) (a c 1)`
  gives `c` at `0.5`.
- A negative edge signals `paths:negative-weight`, and the condition's
  `paths:negative-weight-edge` is `(b c -2)` for directed edges `(a b 1)
  (b c -2)`:

  ```lisp
  (test dijkstra-signals-on-negative-weights
    (let ((g (build-graph '((a b 1) (b c -2)) :directed t)))
      (signals paths:negative-weight (paths:dijkstra 'a g))
      (handler-case (paths:dijkstra 'a g)
        (paths:negative-weight (c)
          (is (equal '(b c -2) (paths:negative-weight-edge c)))))))
  ```

- An unknown source `signals error`.

### Implement

In `src/paths.lisp`:

1. Define the two conditions first (`define-condition`, subclasses of
   `error`, each with a `:report` and a docstring through `:documentation`).
2. Write a small internal function that signals the plain error for an
   unknown source (use `ds:graph-has-vertex-p`), and one that scans every
   edge and signals `negative-weight` for the first negative one.
3. `dijkstra`: two `equal` hash tables and a heap made with
   `(ds:make-heap :key #'car)` (the default predicate `#'<` makes it a
   min-heap). Set the source's distance to 0, insert `(0 . source)`, and
   loop until the heap is empty.
4. Each iteration pops an entry. `destructuring-bind` takes it apart:

   ```lisp
   (destructuring-bind (distance . vertex) (ds:heap-pop frontier) ...)
   ```

   (A dotted pattern like `(distance . vertex)` matches a cons.) **Skip
   the entry if `distance` is greater than the recorded distance of
   `vertex`.** That's the lazy deletion.
5. Otherwise, for each neighbor, compute the candidate distance, and if
   it is better than the recorded one (or none is recorded), update the
   distance and predecessor tables and insert a new frontier entry.
   Remember that `gethash` returns a second value: a missing distance is
   not "infinity" in a hash table, it's absent, and you need the found
   flag.
6. Return `(values distances predecessors)`.

Everything from `DS-ALGO` is written with the `ds:` prefix in this file.

### SLIME tip: watch the lazy deletion

With the test passing, trace the heap while the algorithm runs. In the
REPL, with the package `DS-ALGO/TESTS`:

```lisp
(trace ds-algo:heap-pop)
(paths:shortest-path 'a 'd (sample-weighted-graph))
(untrace)
```

(`trace` takes the package-qualified name here. Each call prints the heap
as its argument, which can be long; look at the `returned` lines.) You
should see the pops from the table in Concepts, in order:

```
0: HEAP-POP returned (0 . A)
0: HEAP-POP returned (2 . B)
0: HEAP-POP returned (3 . C)
0: HEAP-POP returned (4 . D)
0: HEAP-POP returned (5 . D)      <- stale
0: HEAP-POP returned (10 . C)     <- stale
```

Two of the six pops did nothing. That's the price of lazy deletion, and
it is why the heap can hold up to one entry per *edge*, not per vertex.

**Checkpoint:** all the Dijkstra tests pass.

---

## Part 3: Bellman-Ford

### Tests first

Write the tests for `paths:bellman-ford`:

- The sample graph gives the same distances as Dijkstra (`0 2 3 4` for
  `a b c d`) and `c` as the predecessor of `d`.
- Negative edges are fine when there is no negative cycle. For directed
  edges `(a b 4) (a c 5) (c b -3) (b d 1)`: `b` is 2 (via `c`), `d` is 3,
  and `b`'s predecessor is `c`. Dijkstra would signal on this graph.
- A negative cycle signals `paths:negative-cycle`: directed `(a b 1) (b c
  -3) (c b 1)`.
- A negative cycle the source can't reach is ignored: directed `(a b 1)
  (x y -3) (y x 1)` from `a` gives `b` at 1.
- An undirected graph with one negative edge signals `negative-cycle`.
- Unknown source `signals error`.

And the most valuable test in this lesson: **Dijkstra and Bellman-Ford
must agree on every non-negative graph.** Two different algorithms,
checked against each other:

```lisp
(test dijkstra-and-bellman-ford-agree-on-random-graphs
  (let ((*random-state* (sb-ext:seed-random-state 21)))
    (dotimes (trial 60)
      (let* ((n (+ 2 (random 10)))
             (g (make-graph :directed (evenp trial))))
        (dotimes (v n)
          (graph-add-vertex v g))
        (dotimes (i (random 30))
          (graph-add-edge (random n) (random n) g (random 10)))
        (let ((d (paths:dijkstra 0 g))
              (b (paths:bellman-ford 0 g)))
          (is (= (hash-table-count d) (hash-table-count b)))
          (dotimes (v n)
            (is (equal (multiple-value-list (gethash v d))
                       (multiple-value-list (gethash v b))))))))))
```

(`multiple-value-list` turns `gethash`'s two values into one list so
`equal` can compare "distance and found" in one go.) The weights
`(random 10)` include 0, which exercises zero-weight edges too.

### Implement

- Distances table with `source` at 0, predecessors empty.
- A local function (`flet`) that does **one pass over every edge** and
  returns true if it improved any distance. Only relax edges whose start
  vertex has a distance already; otherwise you'd be adding numbers to
  "infinity".
- Run at most V - 1 passes, stopping early when a pass changes nothing.
  `loop repeat ... while ...` does both in one form.
- Then one more pass: if it still improves something, `(error
  'negative-cycle)`.

If your graph has one vertex, what happens? (`(1- 1)` is 0 passes, and the
final pass finds nothing to relax. Check that is what your code does.)

**Checkpoint:** Bellman-Ford tests pass, including the agreement test.

---

## Part 4: `shortest-path`

### Tests first

```lisp
(test shortest-path-returns-path-and-distance
  (multiple-value-bind (path total)
      (paths:shortest-path 'a 'd (sample-weighted-graph))
    (is (equal '(a b c d) path))
    (is (= 4 total)))
  (multiple-value-bind (path total)
      (paths:shortest-path 'a 'd (sample-weighted-graph)
                           :algorithm :bellman-ford)
    (is (equal '(a b c d) path))
    (is (= 4 total))))
```

Also test:

- `source` equal to `target`: `(a)` and `0`.
- Unreachable: two disconnected edges `(a b) (c d)`, from `a` to `d`, gives
  `NIL` and `NIL`. So does a target that isn't in the graph at all.
- Negative edges with `:algorithm :bellman-ford` work (`(a c b d)`, total
  3 for the graph in Part 3); with the default algorithm the same call
  `signals paths:negative-weight`.
- An unknown algorithm (`:algorithm :astar`) `signals error`.
- Randomized: for random directed graphs with weights 1 to 9, from vertex
  0 to every vertex: when a path comes back it starts at 0, ends at the
  target, and its edge weights, summed with `(loop for (a b) on path while
  b sum ...)`, equal the returned total.

### Implement

Call `dijkstra` or `bellman-ford` depending on `algorithm` (`ecase` is the
right tool: it signals an error for a keyword it doesn't know). Look up
`target` in the distances table; if it is absent, `(values nil nil)`.
Otherwise build the path by walking the predecessor table back from
`target` to `source`, `push`ing as you go.

**Checkpoint:** `(run! 'paths-suite)` is green.

---

## Part 5: Prove it from files

Everything you've done in this lesson used a warm image. The package
changes are the kind that hide there: `make test` in a fresh image is the
real check. Run it. Then swap `paths-package` and `paths` in the `.asd`,
run it again, and read the error:

```
The name "DS-ALGO.PATHS" does not designate any package.
```

It is the Topic 0 lesson again, for the new package: `paths.lisp` starts
with `(in-package :ds-algo.paths)`, which fails when no file has created
that package yet. Your warm image would have hidden it. Swap them back.

---

## Going further

- **Stop early.** `shortest-path` computes distances to every vertex, but
  Dijkstra can stop as soon as it pops `target`. Add the early exit and
  keep the tests green. Why is it safe?
- **A\*.** Add an optional heuristic function (estimated distance to the
  goal) to Dijkstra: order the heap by distance plus heuristic. On a grid,
  with the Manhattan-distance heuristic, count how many vertices each
  version pops.
- **Show the negative cycle.** Make `bellman-ford` report *which* vertices
  form the cycle by following predecessors. (Starting from the vertex
  that relaxed on pass V and walking back V times lands you inside it.)
- **Count the stale pops.** Add a special variable that counts skipped
  entries and compare it with the number of edges on random graphs.
- **Package hygiene.** Run `(do-external-symbols (s :ds-algo.paths) (print
  s))` to see the public surface, and then check that each name has a
  docstring.

## Definition of done

- [ ] `paths-package.lisp` is before `paths.lisp` in `ds-algo.asd`, and
      `tests/package.lisp` has the local nickname.
- [ ] `DS-ALGO.PATHS` uses only `:cl`, nicknames `DS-ALGO` as `ds`, and
      exports exactly the six names in the table.
- [ ] Tests cover: single vertex, unreachable vertices, direction,
      zero and float weights, a later shorter route replacing an earlier
      one, negative edges and cycles (`signals`, and the condition's
      reader), unknown source, and agreement between the two algorithms.
- [ ] `dijkstra` uses the Topic 8 heap through its public API.
- [ ] Every exported function and condition has a docstring.
- [ ] `make test` passes in a fresh image.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code>: nothing to add</summary>

`DS-ALGO` gets no new exports in this topic (the Topic 12 export
`graph-has-vertex-p` is the only addition this topic relies on). The new
names are exported from `DS-ALGO.PATHS` in the file below.
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In the `ds-algo` system, after `"graph"` (the contract order is `... "graph"
"paths-package" "paths" "memo" ...`):

```lisp
               (:file "paths-package")
               (:file "paths")
```

In `ds-algo/tests`, after `"graph-tests"`:

```lisp
               (:file "paths-tests")
```
</details>

<details><summary><code>src/paths-package.lisp</code></summary>

```lisp
;;;; paths-package.lisp --- the DS-ALGO.PATHS package

(defpackage :ds-algo.paths
  (:use :cl)
  (:local-nicknames (:ds :ds-algo))
  (:export
   #:dijkstra
   #:bellman-ford
   #:shortest-path
   #:negative-weight
   #:negative-weight-edge
   #:negative-cycle))
```
</details>

<details><summary><code>tests/package.lisp</code></summary>

```lisp
;;;; package.lisp --- test package and root suite

(defpackage :ds-algo/tests
  (:use :cl :fiveam :ds-algo)
  (:local-nicknames (:paths :ds-algo.paths))
  (:export #:all-tests))

(in-package :ds-algo/tests)

(def-suite all-tests
  :description "Every ds-algo test. Topic suites go :in this one.")
```
</details>

<details><summary><code>src/paths.lisp</code></summary>

```lisp
;;;; paths.lisp --- single-source shortest paths

(in-package :ds-algo.paths)

(define-condition negative-weight (error)
  ((edge :initarg :edge :reader negative-weight-edge))
  (:report (lambda (condition stream)
             (destructuring-bind (from to weight)
                 (negative-weight-edge condition)
               (format stream "Dijkstra's algorithm cannot handle the ~
                               negative edge ~S -> ~S (weight ~S)."
                       from to weight))))
  (:documentation "Signalled by DIJKSTRA when an edge weight is negative.
NEGATIVE-WEIGHT-EDGE is the list (FROM TO WEIGHT)."))

(define-condition negative-cycle (error)
  ()
  (:report "The graph has a negative cycle reachable from the source.")
  (:documentation "Signalled by BELLMAN-FORD when a negative-weight cycle
is reachable from the source."))

(defun check-source (source graph)
  (unless (ds:graph-has-vertex-p source graph)
    (error "Vertex ~S is not in the graph." source)))

(defun check-weights (graph)
  "Signal NEGATIVE-WEIGHT for the first negative edge found in GRAPH."
  (dolist (from (ds:graph-vertices graph))
    (dolist (to (ds:graph-neighbors from graph))
      (let ((weight (ds:graph-edge-weight from to graph)))
        (when (minusp weight)
          (error 'negative-weight :edge (list from to weight)))))))

(defun dijkstra (source graph)
  "Shortest distances from SOURCE to every reachable vertex of GRAPH.
Returns two EQUAL hash tables: distances (vertex -> distance, including
SOURCE -> 0) and predecessors (vertex -> the vertex before it on a
shortest path; SOURCE and unreachable vertices have no entry).
Signals NEGATIVE-WEIGHT if any edge in GRAPH is negative."
  (check-source source graph)
  (check-weights graph)
  (let ((distances (make-hash-table :test 'equal))
        (predecessors (make-hash-table :test 'equal))
        (frontier (ds:make-heap :key #'car)))   ; entries are (distance . vertex)
    (setf (gethash source distances) 0)
    (ds:heap-insert (cons 0 source) frontier)
    (loop until (ds:heap-empty-p frontier)
          do (destructuring-bind (distance . vertex) (ds:heap-pop frontier)
               ;; Lazy deletion: skip entries made out of date by a
               ;; shorter route found after they were inserted.
               (when (= distance (gethash vertex distances))
                 (dolist (next (ds:graph-neighbors vertex graph))
                   (let ((candidate
                           (+ distance (ds:graph-edge-weight vertex next graph))))
                     (multiple-value-bind (known found) (gethash next distances)
                       (when (or (not found) (< candidate known))
                         (setf (gethash next distances) candidate
                               (gethash next predecessors) vertex)
                         (ds:heap-insert (cons candidate next) frontier))))))))
    (values distances predecessors)))

(defun bellman-ford (source graph)
  "Like DIJKSTRA, but negative edge weights are allowed. Signals
NEGATIVE-CYCLE if a negative cycle is reachable from SOURCE."
  (check-source source graph)
  (let ((distances (make-hash-table :test 'equal))
        (predecessors (make-hash-table :test 'equal))
        (vertices (ds:graph-vertices graph)))
    (setf (gethash source distances) 0)
    (flet ((relax-all-edges ()
             ;; One pass over every edge. True if any distance improved.
             (let ((changed nil))
               (dolist (from vertices changed)
                 (multiple-value-bind (distance reached) (gethash from distances)
                   (when reached
                     (dolist (to (ds:graph-neighbors from graph))
                       (let ((candidate
                               (+ distance (ds:graph-edge-weight from to graph))))
                         (multiple-value-bind (known found) (gethash to distances)
                           (when (or (not found) (< candidate known))
                             (setf (gethash to distances) candidate
                                   (gethash to predecessors) from
                                   changed t)))))))))))
      ;; A shortest path has at most V-1 edges, so V-1 passes suffice...
      (loop repeat (1- (length vertices))
            while (relax-all-edges))
      ;; ...and if pass V still improves something, there is a negative cycle.
      (when (relax-all-edges)
        (error 'negative-cycle)))
    (values distances predecessors)))

(defun shortest-path (source target graph &key (algorithm :dijkstra))
  "Returns (values PATH DISTANCE): the vertices from SOURCE to TARGET and
the total weight, or (values NIL NIL) if TARGET is unreachable.
ALGORITHM is :DIJKSTRA or :BELLMAN-FORD."
  (multiple-value-bind (distances predecessors)
      (ecase algorithm
        (:dijkstra (dijkstra source graph))
        (:bellman-ford (bellman-ford source graph)))
    (multiple-value-bind (total reachable) (gethash target distances)
      (if (not reachable)
          (values nil nil)
          (let ((path '()))
            (loop for vertex = target then (gethash vertex predecessors)
                  do (push vertex path)
                  until (equal vertex source))
            (values path total))))))
```

Notes:

- The `(= distance (gethash vertex distances))` test is the lazy deletion.
  A popped entry's distance can only be equal to or greater than the
  recorded one; equal means "this is the current best".
- `check-weights` walks every edge before the algorithm starts, so a
  negative edge anywhere in the graph is reported, reachable or not.
- `bellman-ford`'s `loop repeat ... while` ends early when a pass changes
  nothing. The final `(when (relax-all-edges) ...)` is the V-th pass.
- Two small functions, `check-source` and `check-weights`, are internal:
  they aren't exported from the package.
</details>

<details><summary><code>tests/paths-tests.lisp</code></summary>

```lisp
;;;; paths-tests.lisp --- tests for shortest paths
;;;;
;;;; Uses BUILD-GRAPH from graph-tests.lisp (same package, loaded earlier).

(in-package :ds-algo/tests)

(def-suite paths-suite :in all-tests :description "Shortest-path tests.")
(in-suite paths-suite)

(defun distance-to (vertex table)
  (values (gethash vertex table)))

;;;           2         3
;;;      a ------- b ------- d
;;;       \        |        /
;;;        \10     |1      /1
;;;         \      |      /
;;;          `---- c ----'
(defun sample-weighted-graph ()
  (build-graph '((a b 2) (b d 3) (a c 10) (b c 1) (c d 1))))

(test dijkstra-finds-shortest-distances
  (multiple-value-bind (dist pred) (paths:dijkstra 'a (sample-weighted-graph))
    (is (= 0 (distance-to 'a dist)))
    (is (= 2 (distance-to 'b dist)))
    (is (= 3 (distance-to 'c dist)))
    (is (= 4 (distance-to 'd dist)))
    (is (eq 'b (gethash 'c pred)))
    (is (eq 'c (gethash 'd pred)))
    (is (null (nth-value 1 (gethash 'a pred))))))

(test dijkstra-omits-unreachable-vertices
  (let ((g (build-graph '((a b 1) (c d 1)))))
    (multiple-value-bind (dist pred) (paths:dijkstra 'a g)
      (is (= 2 (hash-table-count dist)))
      (is (= 1 (hash-table-count pred)))
      (is (null (nth-value 1 (gethash 'c dist)))))))

(test dijkstra-single-vertex
  (let ((g (make-graph)))
    (graph-add-vertex :x g)
    (let ((dist (paths:dijkstra :x g)))
      (is (= 1 (hash-table-count dist)))
      (is (= 0 (distance-to :x dist))))))

(test dijkstra-respects-direction
  (let ((g (build-graph '((a b 1) (b c 1)) :directed t)))
    (is (= 2 (distance-to 'c (paths:dijkstra 'a g))))
    (is (null (nth-value 1 (gethash 'a (paths:dijkstra 'c g)))))))

(test dijkstra-takes-the-cheaper-long-way
  ;; Direct edge costs 10, the detour costs 3. A later, shorter route must
  ;; replace the first distance recorded.
  (let ((g (build-graph '((a z 10) (a b 1) (b c 1) (c z 1)) :directed t)))
    (is (= 3 (distance-to 'z (paths:dijkstra 'a g))))))

(test dijkstra-handles-zero-weights-and-floats
  (let ((g (build-graph '((a b 0) (b c 0.5) (a c 1)) :directed t)))
    (is (= 0.5 (distance-to 'c (paths:dijkstra 'a g))))))

(test dijkstra-signals-on-negative-weights
  (let ((g (build-graph '((a b 1) (b c -2)) :directed t)))
    (signals paths:negative-weight (paths:dijkstra 'a g))
    (handler-case (paths:dijkstra 'a g)
      (paths:negative-weight (c)
        (is (equal '(b c -2) (paths:negative-weight-edge c)))))))

(test dijkstra-rejects-an-unknown-source
  (signals error (paths:dijkstra :nope (sample-weighted-graph))))

(test bellman-ford-agrees-on-the-sample-graph
  (multiple-value-bind (dist pred) (paths:bellman-ford 'a (sample-weighted-graph))
    (is (equal '(0 2 3 4)
               (mapcar (lambda (v) (distance-to v dist)) '(a b c d))))
    (is (eq 'c (gethash 'd pred)))))

(test bellman-ford-allows-negative-edges
  (let ((g (build-graph '((a b 4) (a c 5) (c b -3) (b d 1)) :directed t)))
    (multiple-value-bind (dist pred) (paths:bellman-ford 'a g)
      (is (= 2 (distance-to 'b dist)))
      (is (= 3 (distance-to 'd dist)))
      (is (eq 'c (gethash 'b pred))))))

(test bellman-ford-signals-on-a-negative-cycle
  (let ((g (build-graph '((a b 1) (b c -3) (c b 1)) :directed t)))
    (signals paths:negative-cycle (paths:bellman-ford 'a g))))

(test bellman-ford-ignores-a-negative-cycle-it-cannot-reach
  (let ((g (build-graph '((a b 1) (x y -3) (y x 1)) :directed t)))
    (is (= 1 (distance-to 'b (paths:bellman-ford 'a g))))))

(test bellman-ford-treats-a-negative-undirected-edge-as-a-cycle
  (signals paths:negative-cycle
    (paths:bellman-ford 'a (build-graph '((a b -1))))))

(test bellman-ford-rejects-an-unknown-source
  (signals error (paths:bellman-ford :nope (sample-weighted-graph))))

(test dijkstra-and-bellman-ford-agree-on-random-graphs
  (let ((*random-state* (sb-ext:seed-random-state 21)))
    (dotimes (trial 60)
      (let* ((n (+ 2 (random 10)))
             (g (make-graph :directed (evenp trial))))
        (dotimes (v n)
          (graph-add-vertex v g))
        (dotimes (i (random 30))
          (graph-add-edge (random n) (random n) g (random 10)))
        (let ((d (paths:dijkstra 0 g))
              (b (paths:bellman-ford 0 g)))
          (is (= (hash-table-count d) (hash-table-count b)))
          (dotimes (v n)
            (is (equal (multiple-value-list (gethash v d))
                       (multiple-value-list (gethash v b))))))))))

;;; shortest-path

(test shortest-path-returns-path-and-distance
  (multiple-value-bind (path total)
      (paths:shortest-path 'a 'd (sample-weighted-graph))
    (is (equal '(a b c d) path))
    (is (= 4 total)))
  (multiple-value-bind (path total)
      (paths:shortest-path 'a 'd (sample-weighted-graph)
                           :algorithm :bellman-ford)
    (is (equal '(a b c d) path))
    (is (= 4 total))))

(test shortest-path-source-equals-target
  (multiple-value-bind (path total)
      (paths:shortest-path 'a 'a (sample-weighted-graph))
    (is (equal '(a) path))
    (is (= 0 total))))

(test shortest-path-unreachable
  (let ((g (build-graph '((a b) (c d)))))
    (multiple-value-bind (path total) (paths:shortest-path 'a 'd g)
      (is (null path))
      (is (null total)))
    (multiple-value-bind (path total) (paths:shortest-path 'a :nope g)
      (is (null path))
      (is (null total)))))

(test shortest-path-bellman-ford-with-negative-edges
  (let ((g (build-graph '((a b 4) (a c 5) (c b -3) (b d 1)) :directed t)))
    (multiple-value-bind (path total)
        (paths:shortest-path 'a 'd g :algorithm :bellman-ford)
      (is (equal '(a c b d) path))
      (is (= 3 total)))
    (signals paths:negative-weight (paths:shortest-path 'a 'd g))))

(test shortest-path-rejects-an-unknown-algorithm
  (signals error (paths:shortest-path 'a 'd (sample-weighted-graph)
                                      :algorithm :astar)))

(test shortest-path-totals-match-the-edges-walked
  (let ((*random-state* (sb-ext:seed-random-state 22)))
    (dotimes (trial 40)
      (let* ((n (+ 2 (random 8)))
             (g (make-graph :directed t)))
        (dotimes (v n)
          (graph-add-vertex v g))
        (dotimes (i (random 25))
          (graph-add-edge (random n) (random n) g (1+ (random 9))))
        (dotimes (target n)
          (multiple-value-bind (path total) (paths:shortest-path 0 target g)
            (when path
              (is (= 0 (first path)))
              (is (= target (car (last path))))
              (is (= total
                     (loop for (a b) on path
                           while b
                           sum (graph-edge-weight a b g)))))))))))
```
</details>

## Next

[Topic 14: dynamic programming](topic-14-dynamic-programming.md): write
your own macro, `defmemo`, and use it on classic problems.

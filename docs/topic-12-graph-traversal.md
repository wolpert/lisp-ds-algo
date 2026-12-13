# Topic 12: Graph traversal

A graph is the most general structure so far: things (vertices) and
connections between them (edges). Maps, build dependencies, links between
web pages and friend networks are all graphs, and almost every question you
ask about one starts with "visit the vertices in some systematic order".
You'll build a small graph type, then three ways to walk it: breadth-first
search, depth-first search, and a topological sort. Breadth-first search
reuses your Topic 2 queue, and the iterative depth-first search reuses your
Topic 2 stack.

Read the [introduction](introduction.md) if you haven't. This lesson
assumes you finished the earlier topics, especially Topic 2 (stack and
queue).

## Goals

By the end you will be able to:

- Store a graph as an adjacency list in a hash table with `:test equal`,
  and explain why the test matters.
- Write breadth-first search with a queue and depth-first search two ways
  (recursion and an explicit stack), and say when each is the better tool.
- Find a fewest-edges path with breadth-first search.
- Order a directed acyclic graph with a topological sort, and signal a
  condition that names a vertex on a cycle.
- See a real "Control stack exhausted" error in the debugger, and know what
  to do about it.
- Use `trace` and the inspector to watch an algorithm run.

## What you'll build

In `src/graph.lisp`, package `DS-ALGO`:

| Name | Does |
|------|------|
| `graph` | The struct. Vertices are any objects, compared with `equal` |
| `(make-graph &key directed)` | New empty graph, undirected unless `:directed t` |
| `(graph-add-vertex v graph)` | Add `v` if missing; returns `v` |
| `(graph-add-edge from to graph &optional (weight 1))` | Add an edge, adding missing vertices; undirected edges go both ways |
| `(graph-vertices graph)` | Fresh list of vertices, in insertion order |
| `(graph-neighbors v graph)` | Fresh list of vertices one edge away, in the order the edges were added |
| `(graph-edge-weight from to graph)` | The weight, or `NIL` if there is no such edge |
| `(graph-directed-p graph)` | Is the graph directed? |
| `(graph-has-vertex-p v graph)` | Is `v` in the graph? (a small helper Topic 13 uses) |
| `(bfs start graph)` | Vertices reachable from `start`, breadth-first order |
| `(dfs start graph)` | Same, depth-first preorder |
| `(dfs-iterative start graph)` | Same order as `dfs`, built with an explicit stack |
| `(bfs-path start goal graph)` | Fewest-edges path as a list of vertices, or `NIL` |
| `(topological-sort graph)` | Vertices of a directed acyclic graph, prerequisites first |
| `graph-cycle` | Error signalled by `topological-sort`; reader `graph-cycle-vertex` |

Decisions made for you, so the tests are deterministic:

- `graph-vertices` and `graph-neighbors` return things in the order they
  were added.
- Adding an edge that already exists replaces its weight; it does not add
  a second copy of the neighbor.
- `graph-neighbors` on a vertex that isn't in the graph signals an error,
  and so do the traversals (they call it). `graph-edge-weight` just
  returns `NIL`.

## Before you start

```sh
make test     # must be green, with Topics 0 to 11 done
```

You need `make-queue`, `enqueue`, `dequeue`, `queue-empty-p` (Topic 2) and
`make-stack`, `stack-push`, `stack-pop`, `stack-empty-p`.

---

## Concepts

### A graph on a computer

A graph has **vertices** and **edges**. In a **directed** graph an edge
goes from one vertex to another, one way. In an **undirected** graph an
edge is two-way. A **weight** is a number attached to an edge (a distance,
a cost); Topic 13 uses them, and for now every edge weighs 1.

There are two classic ways to store one. An *adjacency matrix* is a
vertex-by-vertex grid of weights: fast to ask "is there an edge from a to
b?", but it uses space proportional to the square of the vertex count. An
*adjacency list* stores, for each vertex, just its neighbors: space
proportional to vertices plus edges, and "visit all my neighbors" is
exactly a list walk. Most real graphs are sparse, so you'll build the
adjacency list.

You want to look up a vertex by name in constant time, so the adjacency
lists live in a hash table. That brings up a Lisp question.

### Hash tables and `equal`

Hash tables compare keys with a *test*. The default is `eql`, which is
fine for numbers and symbols and hopeless for strings:

```lisp
(let ((h (make-hash-table)))
  (setf (gethash "tokyo" h) 1)
  (multiple-value-list (gethash "tokyo" h)))   ; => (NIL NIL)

(let ((h (make-hash-table :test 'equal)))
  (setf (gethash "tokyo" h) 1)
  (multiple-value-list (gethash "tokyo" h)))   ; => (1 T)
```

The two `"tokyo"` literals are different objects, and `eql` asks whether
two things are the same object. `equal` compares strings and lists by
content:

```lisp
(equal '(1 2) '(1 2))   ; => T
(equal "ab" "ab")       ; => T
(equal #(1) #(1))       ; => NIL, equal does not look inside vectors
```

That is why the contract says vertices are compared with `equal`: cities
as strings, coordinates as lists `(x y)`, symbols and integers all work. A
vertex that is a vector or a struct instance would only match itself.

`gethash` returns **two values**: the stored value and whether the key was
found. You need the second one whenever `NIL` could be a real value (here,
a vertex with no neighbors, or a vertex called `NIL`):

```lisp
(multiple-value-bind (value found) (gethash 'k table)
  (if found value :missing))
(nth-value 1 (gethash 'k table))        ; just the found flag
```

### `destructuring-bind` and `&optional`

`graph-add-edge` takes an optional weight:

```lisp
(defun greet (name &optional (greeting "hello")) ...)
```

`&optional` parameters default to `NIL`, or to the value form you give.
In the tests you'll want to describe edges as little lists, `(a b)` or
`(a b 5)`, and take them apart. `destructuring-bind` unpacks a list with
the same lambda-list syntax:

```lisp
(destructuring-bind (from to &optional (weight 1)) '(a b)
  (list from to weight))                 ; => (A B 1)
```

### `loop` that collects, and the `push`/`nreverse` idiom

`loop` can build a list as it goes:

```lisp
(loop for i from 0 below 6
      when (oddp i) collect i)           ; => (1 3 5)
(loop until (>= n 3) do (incf n))        ; loop with no iteration variable
```

When you gather results in an ordinary `dolist` instead, the idiom is
`push` (cheap, adds at the front, so the list ends up backwards) and one
`nreverse` at the end. `nreverse` reuses the list's own cells, so only call
it on a list you built yourself and won't touch afterwards.

### Breadth-first and depth-first

Both walk the graph from a starting vertex and need to remember which
vertices they have already seen, or they would loop forever on a cycle.
They differ in what they do with the vertices they have discovered but not
visited yet.

- **Breadth-first search** keeps them in a **queue**. Whatever was
  discovered first is visited first, so the walk spreads outward one layer
  at a time: all vertices one edge away, then two, and so on. That is why
  it finds *fewest-edges* paths.
- **Depth-first search** keeps them on a **stack**, so it always follows
  the newest discovery: go as deep as you can, and back up only when you
  run out of road. A recursive function gets this for free, because the
  call stack *is* the stack.

Here is a small tree, used in the tests below (vertex `7` is isolated):

```
      1
     / \
    2   3
   / \   \
  4   5   6          7
```

From `1`, breadth-first visits `1 2 3 4 5 6`, and depth-first (taking
neighbors in the order the edges were added) visits `1 2 4 5 3 6`.

### Topological sort

In a directed graph where edges mean "must come before" (put on shirt,
then tie, then jacket) a **topological order** lists every vertex after
all the vertices that point to it. One exists exactly when the graph has no
cycle, so the algorithm has to detect cycles too.

The depth-first way: visit each vertex, and mark it *active* while you are
inside its recursive visit and *done* once every vertex reachable from it
has been finished. If you reach an *active* vertex, you have found a way
back into the middle of your own visit: a cycle. Each vertex, at the moment
it becomes done, is placed in front of everything finished before it.
Think about why that produces the right order.

---

## Setup

1. Create `src/graph.lisp` starting with `(in-package :ds-algo)`.
2. In `ds-algo.asd`, add `(:file "graph")` to the `ds-algo` system, and
   `(:file "graph-tests")` to `ds-algo/tests`, each after the last entry
   already there. (The Solutions section shows the contract order.)
3. Create `tests/graph-tests.lisp` with the usual header:

   ```lisp
   (in-package :ds-algo/tests)

   (def-suite graph-suite :in all-tests :description "Graph tests.")
   (in-suite graph-suite)
   ```

4. Export each new name from `src/package.lisp` *before* you test it, under
   a `;; graph` comment (see Solutions for the full list). Remember Topic
   0: export, then use.

---

## Part 1: The graph itself

### Tests first

Tests need a quick way to build graphs. Add this helper to
`tests/graph-tests.lisp` (it uses `destructuring-bind`; later lessons reuse
it, so keep the name `build-graph`):

```lisp
(defun build-graph (edges &key directed)
  "Make a graph from EDGES, a list of (from to) or (from to weight)."
  (let ((g (make-graph :directed directed)))
    (dolist (edge edges g)
      (destructuring-bind (from to &optional (weight 1)) edge
        (graph-add-edge from to g weight)))))
```

Then write tests for each of these. Two are given in full:

```lisp
(test graph-undirected-edges-go-both-ways
  (let ((g (build-graph '((1 2 5) (2 3)))))
    (is (equal '(1 2 3) (graph-vertices g)))
    (is (equal '(1 3) (graph-neighbors 2 g)))
    (is (= 5 (graph-edge-weight 1 2 g)))
    (is (= 5 (graph-edge-weight 2 1 g)))
    (is (= 1 (graph-edge-weight 3 2 g)))
    (is (null (graph-edge-weight 1 3 g)))))

(test graph-neighbors-keep-edge-order
  (let ((g (build-graph '((a z) (a b) (a m)) :directed t)))
    (is (equal '(z b m) (graph-neighbors 'a g)))))
```

The rest:

- An empty graph: no vertices, undirected by default, `:directed t` is
  honored, and `graph-neighbors` of an unknown vertex `signals error`.
- `graph-add-vertex` returns its argument, keeps insertion order, ignores
  duplicates, and a fresh vertex has no neighbors.
- Directed edges go one way: after `(1 2)` and `(2 3)`, vertex 3 has no
  neighbors and there is no edge weight from 2 back to 1.
- Vertices compare with `equal`: strings that are equal but not the same
  object are one vertex, and so are equal lists like `(1 2)`.
- Re-adding an edge with a new weight updates the weight (in both
  directions for an undirected graph) and does *not* duplicate the
  neighbor.
- A self-loop `(a a)` gives `a` exactly one neighbor, itself, even in an
  undirected graph.
- `graph-neighbors` returns a fresh list: `setf` an element of the result
  and check the graph didn't change (the same trick as `stack-to-list` in
  Topic 0).

Compile each test with `C-c C-c`. They fail, because nothing exists yet.

### Implement

Write the type and the functions in `src/graph.lisp`.

- The struct needs three things: whether it is directed, the hash table
  from vertex to neighbors, and a list recording insertion order (a hash
  table doesn't promise any order).
- Name the directedness slot `directed-p`: the accessor `defstruct`
  writes for it is then exactly the public `graph-directed-p`. Because
  `make-graph` takes `:directed`, give the struct a different constructor
  name (`(:constructor %make-graph)`, with a `make-graph` function of your
  own) or use a BOA constructor.
- Avoid a slot called `vertices` or `neighbors`: `defstruct` would define
  `graph-vertices` or `graph-neighbors` as its accessor and collide with
  the public functions: whichever is compiled later silently replaces the
  other.
- Store, for each vertex, a list of `(neighbor . weight)` conses.
  `push` is O(1) but puts the newest edge first, so one `reverse` when
  reading gives the "order added" the tests expect. Doing the reverse on
  *read* rather than on write keeps adding an edge O(1).
- A small internal function that adds one *directed* arc makes
  `graph-add-edge` short: call it once for a directed graph and twice for
  an undirected one. Use `assoc` with `:test #'equal` to find an existing
  arc, and `(setf (cdr ...))` to update its weight.
- Error for an unknown vertex: `(error "Vertex ~S is not in the graph."
  vertex)`. Use `~S` so strings print with quotes.
- Every exported function gets a docstring.

**Checkpoint:** `(run! 'graph-suite)` is green.

---

## Part 2: Breadth-first search

### Tests first

Add the sample tree from Concepts, and tests that use it:

```lisp
(defun sample-tree ()
  (let ((g (build-graph '((1 2) (1 3) (2 4) (2 5) (3 6)))))
    (graph-add-vertex 7 g)
    g))

(test bfs-visits-level-by-level
  (is (equal '(1 2 3 4 5 6) (bfs 1 (sample-tree))))
  (is (equal '(4 2 1 5 3 6) (bfs 4 (sample-tree)))))
```

Also test:

- The isolated vertex: `(bfs 7 g)` is `(7)`.
- Cycles and self-loops terminate: for the directed graph with edges
  `(a b) (b c) (c a) (c c)`, `(bfs 'a g)` is `(a b c)`.
- Direction matters: with directed edges `(a b)` and `(c b)`, `(bfs 'a g)`
  is `(a b)`.
- A diamond, `(a b) (a c) (b d) (c d)` directed: `(bfs 'a g)` is
  `(a b c d)`. Vertex `d` must appear once even though two vertices point
  to it.
- An unknown start `signals error`.
- A vertex named `NIL` works: `(build-graph '((nil 1) (1 2)))`, then
  `(bfs nil g)` is `(nil 1 2)`. It's an odd case, but it checks that you
  tell "not found" apart from "found, and the value is `NIL`" (the second
  value of `gethash`) wherever that could matter.

### Implement

The algorithm:

1. Make a `seen` hash table (`:test 'equal`) and a queue. Mark `start`
   seen and enqueue it.
2. While the queue isn't empty: dequeue a vertex, record it as visited,
   and for each neighbor not yet seen, mark it seen **at the moment you
   enqueue it** and enqueue it.
3. Return the visited vertices in order.

Think about step 2's "at the moment you enqueue it". What goes wrong in
the diamond if you mark vertices seen only when you *dequeue* them?
(Try it, and look at the test.)

Use the queue from Topic 2 through its public API only: `make-queue`,
`enqueue`, `dequeue`, `queue-empty-p`.

**Checkpoint:** the BFS tests pass.

---

## Part 3: Depth-first search, twice

### Tests first

```lisp
(test dfs-visits-depth-first-in-neighbor-order
  (is (equal '(1 2 4 5 3 6) (dfs 1 (sample-tree))))
  (is (equal '(4 2 1 3 6 5) (dfs 4 (sample-tree)))))

(test dfs-diamond-shows-why-order-matters
  ;; a -> b -> d and a -> c -> d
  (let ((g (build-graph '((a b) (a c) (b d) (c d)) :directed t)))
    (is (equal '(a b c d) (bfs 'a g)))
    (is (equal '(a b d c) (dfs 'a g)))))
```

Add the same isolated-vertex, cycle, direction and unknown-start tests you
wrote for `bfs`, for `dfs`. Then a randomized check that the two
traversals agree on *which* vertices are reachable (not the order):

```lisp
(defun random-graph (n edge-count directed)
  "A random graph on vertices 0..N-1 (all added, so isolated ones exist)."
  (let ((g (make-graph :directed directed)))
    (dotimes (v n)
      (graph-add-vertex v g))
    (dotimes (i edge-count g)
      (graph-add-edge (random n) (random n) g))))

(test bfs-and-dfs-reach-the-same-vertices
  (let ((*random-state* (sb-ext:seed-random-state 13)))
    (dotimes (trial 50)
      (let* ((n (1+ (random 12)))
             (g (random-graph n (random 25) (oddp trial))))
        (is (equal (sort (bfs 0 g) #'<) (sort (dfs 0 g) #'<)))))))
```

`sb-ext:seed-random-state` gives a *reproducible* random sequence, so a
failure you see today is the same failure tomorrow. (`*random-state*` is
rebound with `let`, so the rest of the image is unaffected.)

### Implement `dfs` recursively

A local recursive function that marks its vertex seen, records it, and
calls itself on each unseen neighbor, in order. `labels` (Topic 1) is the
tool for the inner function, so it can share `seen` and the result list
with the outer function.

Run the tests. Then do the experiment below before you write the second
version.

### SLIME tip: a real stack overflow

Recursion uses the **control stack**, which is small (2 MB by default in
SBCL). Make a graph that is one long chain, and walk it:

```lisp
(defun chain (n)
  (let ((g (make-graph :directed t)))
    (dotimes (i n g) (graph-add-edge i (1+ i) g))))

(length (dfs 0 (chain 1000)))      ; => 1001
(length (dfs 0 (chain 10000)))     ; => 10001
(length (dfs 0 (chain 100000)))    ; the debugger opens
```

(Define `chain` at the REPL; it doesn't belong in a file.) The debugger
says:

```
Control stack exhausted (no more space for function call frames).
This is probably due to heavily nested or infinitely recursive function
calls, or a tail call that SBCL cannot or has not optimized away.
```

Look at the backtrace. After a few internal frames it is thousands of
identical lines:

```
((LABELS VISIT :IN DFS) 23033)
((LABELS VISIT :IN DFS) 23032)
...
```

The argument is the vertex, so you can read how deep the recursion got
before it died (about 23,000 on the machine this lesson was written on;
yours will differ, and it also depends on how the function was compiled).
Press `a` to abort. SBCL prints a note that it re-protected the guard
page, and the image carries on: a stack overflow is recoverable, which is
rarely true in other languages.

Now `bfs` on the same chain:

```lisp
(length (bfs 0 (chain 100000)))    ; => 100001, no problem
```

`bfs` keeps its frontier in a heap-allocated queue, not on the call stack,
so it can go as deep as memory allows. Depth-first search can too, if you
manage the stack yourself.

### Implement `dfs-iterative`

Write `dfs-iterative`, which must return **exactly** the same order as
`dfs`, using the Topic 2 stack instead of recursion. Test first:

```lisp
(test dfs-iterative-matches-recursive-dfs
  (let ((*random-state* (sb-ext:seed-random-state 12)))
    (dotimes (trial 50)
      (let* ((n (1+ (random 12)))
             (g (random-graph n (random 25) (evenp trial))))
        (dotimes (start n)
          (is (equal (dfs start g) (dfs-iterative start g))))))))
```

and repeat the isolated-vertex, cycle and unknown-start tests. Then
implement. Two things trip people up:

1. **When to mark a vertex seen.** In `bfs` you marked at enqueue time. For
   the iterative DFS to match the recursive one, a vertex may be pushed
   onto the stack several times (once from each neighbor that discovers it
   first), so mark it seen when you **pop** it, and skip it if it was
   already seen.
2. **The order of the pushes.** A stack is last-in, first-out. The
   recursive version visits the *first* neighbor first. So push the
   neighbors in **reverse**. Run the random test without the reverse once
   and watch it fail, then fix it.

Afterward, try `(length (dfs-iterative 0 (chain 100000)))`.

**Checkpoint:** all DFS tests pass, and `dfs-iterative` survives the
100,000-vertex chain.

---

## Part 4: Fewest-edges paths

### Tests first

```lisp
(test bfs-path-finds-fewest-edges
  ;; a - b - c - d is long; a - e - d is short
  (let ((g (build-graph '((a b) (b c) (c d) (a e) (e d)))))
    (is (equal '(a e d) (bfs-path 'a 'd g)))
    (is (equal '(d e a) (bfs-path 'd 'a g)))))
```

Also:

- The path from a vertex to itself is a one-element list: `(bfs-path 1 1 g)`
  is `(1)`.
- On the sample tree, `(bfs-path 4 6 g)` is `(4 2 1 3 6)`.
- Unreachable gives `NIL`: from 1 to the isolated vertex 7, and to a vertex
  that isn't in the graph at all.
- Direction is respected: with directed edges `(a b) (b c)`, the path from
  `a` to `c` is `(a b c)` and from `c` to `a` is `NIL`.
- Randomized: on random directed graphs, whenever a path exists it starts
  at the start, ends at the goal, and each consecutive pair is an actual
  edge (`member` of `graph-neighbors`). And a path exists exactly when the
  goal is in `(bfs start g)`.

### Implement

Run the same breadth-first walk, but instead of a `seen` set keep a
`came-from` table: for each discovered vertex, the vertex it was
discovered from. (The start vertex needs an entry too, so "has an entry"
works as "has been seen".) Stop as soon as you dequeue the goal. Then
build the path by following `came-from` from the goal back to the start,
`push`ing onto a list as you go; walking backwards while pushing gives you
the forward order for free.

Why does BFS find a path with the fewest edges? Because it dequeues
vertices in nondecreasing distance from the start, so the first time a
vertex is discovered is along a shortest route to it.

Use `return-from` to leave the function early: `defun` establishes a block
named after the function, so `(return-from bfs-path value)` works from
inside the `loop`.

**Checkpoint:** `bfs-path` tests pass.

---

## Part 5: Topological sort

### Tests first

```lisp
(defun valid-topological-order-p (order graph)
  "True if ORDER holds each vertex of GRAPH once, every edge going forward."
  (and (= (length order) (length (graph-vertices graph)))
       (every (lambda (v) (member v order :test #'equal))
              (graph-vertices graph))
       (every (lambda (u)
                (every (lambda (v)
                         (< (position u order :test #'equal)
                            (position v order :test #'equal)))
                       (graph-neighbors u graph)))
              (graph-vertices graph))))

(test topological-sort-of-a-chain
  (let ((g (build-graph '((a b) (b c) (c d)) :directed t)))
    (is (equal '(a b c d) (topological-sort g)))))

(test topological-sort-signals-on-a-cycle
  (let ((g (build-graph '((a b) (b c) (c a)) :directed t)))
    (signals graph-cycle (topological-sort g))
    (handler-case (topological-sort g)
      (graph-cycle (c)
        (is (member (graph-cycle-vertex c) '(a b c)))))))
```

Note that most graphs have *several* valid orders, so `valid-topological-
order-p` checks the property (every edge goes forward) instead of a
specific list. Use it for:

- The dressing example: `(shirt tie) (tie jacket) (pants shoes) (pants
  belt) (belt jacket) (socks shoes)`, directed.
- An empty graph (result `NIL`) and a one-vertex graph.
- A self-loop `(a a)` signals `graph-cycle`.
- An *undirected* graph signals a plain `error` (an undirected edge is a
  cycle of length two, so it is not a meaningful input).
- Randomized: build random DAGs by only allowing edges from a smaller
  number to a larger one (always acyclic), and check each result with
  `valid-topological-order-p`.

### The condition

Define `graph-cycle` (a subclass of `error`) with a `vertex` slot, an
`:initarg`, the reader `graph-cycle-vertex`, and a `:report` that names the
vertex. You did this in Topic 2 and Topic 7. Export the class and the
reader.

### Implement

Follow the three-state description from Concepts: a hash table mapping each
vertex to `:active` or `:done` (absent means "not visited yet"). A
recursive local function does the visit; `case` on the vertex's state
chooses what to do. Start a visit from every vertex, **in insertion
order**, so the answer is deterministic. When a vertex becomes `:done`,
`push` it onto the result list, and return that list without reversing it.
(Convince yourself why that list is already in topological order: when `v`
is pushed, everything reachable from `v` has already been pushed, so it
ends up *after* `v`.)

**Checkpoint:** `(run! 'graph-suite)` is green.

---

## Part 6: Watch it run

1. **Trace the neighbor lookups.** Put the cursor on `graph-neighbors` in
   `src/graph.lisp` and press `C-c C-t`. At the REPL (in the
   `DS-ALGO/TESTS` package, so `build-graph` is visible):

   ```lisp
   (let ((g (build-graph '((1 2) (1 3) (2 4))))) (bfs 1 g))
   ```

   Each `graph-neighbors` call prints, in the order `bfs` made them. Run
   the same graph through `dfs`, then compare the *order of the calls*:
   that is the difference between the two algorithms, made visible. (Each
   line also prints the whole graph struct; it's long but harmless.) `C-c
   C-t` again turns it off.
2. **Inspect the graph.** `C-c I`, then enter `(build-graph '((a b) (a c)))`.
   `RET` on the `ADJACENCY` slot, then on a value inside, and you are
   looking at your own representation. `q` closes the inspector.
3. **Cross-reference.** In `src/graph.lisp`, `C-c C-w c` on
   `graph-neighbors` lists everything that calls it: all four traversals.
   If you ever change what `graph-neighbors` returns, that's your checklist.

---

## Going further

- **Connected components.** Write `(graph-components graph)` returning a
  list of vertex lists, one per connected component of an undirected
  graph. Which traversal do you use, and what do you loop over?
- **Cycle in an undirected graph.** `topological-sort` rejects them
  outright. Write `(graph-has-cycle-p graph)` for undirected graphs, and
  think about why a tree edge back to the *parent* is not a cycle.
- **Shortest path in a grid.** Treat `(row col)` lists as vertices, link
  neighboring open cells, and find a path through a maze with `bfs-path`.
  This is the payoff of `equal` vertices.
- **Kahn's algorithm.** Write `topological-sort` a second way: repeatedly
  remove a vertex with no incoming edges (keep in-degree counts in a hash
  table, and a queue of vertices that reached zero). It also detects cycles:
  how?
- **Iterative topological sort.** The three-state version is recursive, so
  it has the same stack limit as `dfs`. Make it iterative, or switch to
  Kahn's algorithm, and test it on a 100,000-vertex chain.

## Definition of done

- [ ] `graph.lisp` is in `ds-algo.asd`, and all names are exported under
      `;; graph`.
- [ ] Tests cover: empty graph, one vertex, many; directed and undirected;
      isolated vertices; cycles and self-loops; duplicates (re-added edges,
      equal-but-not-eq vertices); unknown vertices (`signals error`); the
      `graph-cycle` condition and its reader.
- [ ] `bfs` uses the Topic 2 queue and `dfs-iterative` uses the Topic 2
      stack, through their public API only.
- [ ] `dfs-iterative` returns exactly what `dfs` returns, and handles the
      100,000-vertex chain.
- [ ] Every exported function and condition has a docstring (`C-c C-d d`).
- [ ] `make test` passes in a fresh image.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

```lisp
   ;; graph
   #:graph
   #:make-graph
   #:graph-add-vertex
   #:graph-add-edge
   #:graph-vertices
   #:graph-neighbors
   #:graph-edge-weight
   #:graph-directed-p
   #:graph-has-vertex-p
   #:bfs
   #:dfs
   #:dfs-iterative
   #:bfs-path
   #:topological-sort
   #:graph-cycle
   #:graph-cycle-vertex
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In the final project the `ds-algo` components run `... "union-find"
"graph" "paths-package" "paths" "memo" ...`, and the tests system mirrors
it. For this topic, add after the last entry you already have:

```lisp
               (:file "graph")
```

in the `ds-algo` system and

```lisp
               (:file "graph-tests")
```

in `ds-algo/tests`.
</details>

<details><summary><code>src/graph.lisp</code></summary>

```lisp
;;;; graph.lisp --- an adjacency-list graph, traversals, topological sort

(in-package :ds-algo)

(define-condition graph-cycle (error)
  ((vertex :initarg :vertex :reader graph-cycle-vertex))
  (:report (lambda (condition stream)
             (format stream "The graph has a cycle through vertex ~S."
                     (graph-cycle-vertex condition))))
  (:documentation "Signalled by TOPOLOGICAL-SORT when the graph has a cycle."))

(defstruct (graph (:constructor %make-graph))
  "A graph whose vertices are any objects compared with EQUAL.
Use MAKE-GRAPH to create one."
  (directed-p nil)
  ;; vertex -> list of (neighbor . weight), NEWEST FIRST
  (adjacency (make-hash-table :test 'equal) :type hash-table)
  ;; vertices, NEWEST FIRST
  (order '() :type list))

(defun make-graph (&key directed)
  "Create an empty graph. It is undirected unless DIRECTED is true."
  (%make-graph :directed-p (and directed t)))

(defun graph-has-vertex-p (vertex graph)
  "True if VERTEX is in GRAPH."
  (nth-value 1 (gethash vertex (graph-adjacency graph))))

(defun graph-add-vertex (vertex graph)
  "Add VERTEX to GRAPH if it is not already there. Returns VERTEX."
  (unless (graph-has-vertex-p vertex graph)
    (setf (gethash vertex (graph-adjacency graph)) '())
    (push vertex (graph-order graph)))
  vertex)

(defun graph-vertices (graph)
  "A fresh list of the vertices of GRAPH, in the order they were added."
  (reverse (graph-order graph)))

(defun graph-neighbors (vertex graph)
  "A fresh list of the vertices reachable from VERTEX along one edge, in
the order the edges were added. Signals an error if VERTEX is not in GRAPH."
  (multiple-value-bind (edges found) (gethash vertex (graph-adjacency graph))
    (unless found
      (error "Vertex ~S is not in the graph." vertex))
    (mapcar #'car (reverse edges))))

(defun graph-edge-weight (from to graph)
  "The weight of the edge FROM -> TO, or NIL if there is no such edge."
  (cdr (assoc to (gethash from (graph-adjacency graph)) :test #'equal)))

(defun add-arc (from to weight graph)
  "Add or update the one-way arc FROM -> TO."
  (let ((existing (assoc to (gethash from (graph-adjacency graph))
                         :test #'equal)))
    (if existing
        (setf (cdr existing) weight)
        (push (cons to weight) (gethash from (graph-adjacency graph))))))

(defun graph-add-edge (from to graph &optional (weight 1))
  "Add an edge FROM -> TO with WEIGHT, adding missing vertices. In an
undirected graph the edge goes both ways. Adding an edge that already
exists replaces its weight. Returns WEIGHT."
  (graph-add-vertex from graph)
  (graph-add-vertex to graph)
  (add-arc from to weight graph)
  (unless (graph-directed-p graph)
    (add-arc to from weight graph))
  weight)

(defun bfs (start graph)
  "Breadth-first traversal from START. Returns the vertices reached, in
visit order. Signals an error if START is not in GRAPH."
  (let ((seen (make-hash-table :test 'equal))
        (queue (make-queue))
        (order '()))
    (setf (gethash start seen) t)
    (enqueue start queue)
    (loop until (queue-empty-p queue)
          do (let ((vertex (dequeue queue)))
               (push vertex order)
               (dolist (next (graph-neighbors vertex graph))
                 (unless (gethash next seen)
                   (setf (gethash next seen) t)
                   (enqueue next queue)))))
    (nreverse order)))

(defun dfs (start graph)
  "Depth-first traversal from START, recursive. Returns the vertices
reached in preorder, taking neighbors in the order they were added.
Signals an error if START is not in GRAPH."
  (let ((seen (make-hash-table :test 'equal))
        (order '()))
    (labels ((visit (vertex)
               (setf (gethash vertex seen) t)
               (push vertex order)
               (dolist (next (graph-neighbors vertex graph))
                 (unless (gethash next seen)
                   (visit next)))))
      (visit start))
    (nreverse order)))

(defun dfs-iterative (start graph)
  "Like DFS, with an explicit stack instead of recursion. Visits
vertices in exactly the same order."
  (let ((seen (make-hash-table :test 'equal))
        (stack (make-stack))
        (order '()))
    (stack-push start stack)
    (loop until (stack-empty-p stack)
          do (let ((vertex (stack-pop stack)))
               (unless (gethash vertex seen)
                 (setf (gethash vertex seen) t)
                 (push vertex order)
                 (dolist (next (reverse (graph-neighbors vertex graph)))
                   (unless (gethash next seen)
                     (stack-push next stack))))))
    (nreverse order)))

(defun bfs-path (start goal graph)
  "A path from START to GOAL with the fewest edges, as a list of vertices
including both ends, or NIL if GOAL cannot be reached."
  (let ((came-from (make-hash-table :test 'equal))
        (queue (make-queue)))
    (setf (gethash start came-from) start)
    (enqueue start queue)
    (loop until (queue-empty-p queue)
          do (let ((vertex (dequeue queue)))
               (when (equal vertex goal)
                 (return-from bfs-path
                   (let ((path '()))
                     (loop for v = goal then (gethash v came-from)
                           do (push v path)
                           until (equal v start))
                     path)))
               (dolist (next (graph-neighbors vertex graph))
                 (unless (nth-value 1 (gethash next came-from))
                   (setf (gethash next came-from) vertex)
                   (enqueue next queue)))))
    nil))

(defun topological-sort (graph)
  "Return the vertices of the directed acyclic GRAPH in an order where
every edge goes from an earlier vertex to a later one. Signals
GRAPH-CYCLE if there is a cycle, and an error if GRAPH is undirected."
  (unless (graph-directed-p graph)
    (error "TOPOLOGICAL-SORT needs a directed graph."))
  (let ((state (make-hash-table :test 'equal)) ; :active or :done
        (result '()))
    (labels ((visit (vertex)
               (case (gethash vertex state)
                 (:done nil)
                 (:active (error 'graph-cycle :vertex vertex))
                 (t
                  (setf (gethash vertex state) :active)
                  (dolist (next (graph-neighbors vertex graph))
                    (visit next))
                  (setf (gethash vertex state) :done)
                  (push vertex result)))))
      (dolist (vertex (graph-vertices graph))
        (visit vertex)))
    result))
```

Notes:

- `bfs` marks vertices seen when they are *enqueued*, so each is queued at
  most once. `(gethash next seen)` is safe here because the stored value
  is `T`, never `NIL`.
- `dfs-iterative` marks on *pop* and pushes neighbors reversed, which
  reproduces the recursive order exactly.
- `bfs-path` stores the start as its own `came-from`, so "has an entry"
  means "discovered"; it uses `nth-value 1` because it is the *presence*
  of the entry that matters, and a vertex named `NIL` could be stored.
- `graph-neighbors` pays one `reverse` per call so that adding an edge
  can be a plain O(1) `push`. The other choice (append on every add) would
  make building a graph slower for a vertex with many edges.
</details>

<details><summary><code>tests/graph-tests.lisp</code></summary>

```lisp
;;;; graph-tests.lisp --- tests for graphs and traversals

(in-package :ds-algo/tests)

(def-suite graph-suite :in all-tests :description "Graph tests.")
(in-suite graph-suite)

(defun build-graph (edges &key directed)
  "Make a graph from EDGES, a list of (from to) or (from to weight)."
  (let ((g (make-graph :directed directed)))
    (dolist (edge edges g)
      (destructuring-bind (from to &optional (weight 1)) edge
        (graph-add-edge from to g weight)))))

(defun random-graph (n edge-count directed)
  "A random graph on vertices 0..N-1 (all added, so isolated ones exist)."
  (let ((g (make-graph :directed directed)))
    (dotimes (v n)
      (graph-add-vertex v g))
    (dotimes (i edge-count g)
      (graph-add-edge (random n) (random n) g))))

;;; Construction

(test graph-starts-empty
  (let ((g (make-graph)))
    (is (null (graph-vertices g)))
    (is (not (graph-directed-p g)))
    (is (graph-directed-p (make-graph :directed t)))
    (signals error (graph-neighbors :nope g))))

(test graph-add-vertex-keeps-insertion-order
  (let ((g (make-graph)))
    (is (eq :b (graph-add-vertex :b g)))
    (graph-add-vertex :a g)
    (graph-add-vertex :b g)             ; duplicate: ignored
    (is (equal '(:b :a) (graph-vertices g)))
    (is (null (graph-neighbors :a g)))))

(test graph-vertices-are-compared-with-equal
  (let ((g (make-graph)))
    (graph-add-edge "tokyo" "osaka" g)
    (graph-add-edge (list 1 2) "tokyo" g)
    (graph-add-edge (copy-seq "tokyo") (list 1 2) g)
    (is (= 3 (length (graph-vertices g))))
    (is (equal '("osaka" (1 2)) (graph-neighbors "tokyo" g)))))

(test graph-undirected-edges-go-both-ways
  (let ((g (build-graph '((1 2 5) (2 3)))))
    (is (equal '(1 2 3) (graph-vertices g)))
    (is (equal '(1 3) (graph-neighbors 2 g)))
    (is (= 5 (graph-edge-weight 1 2 g)))
    (is (= 5 (graph-edge-weight 2 1 g)))
    (is (= 1 (graph-edge-weight 3 2 g)))
    (is (null (graph-edge-weight 1 3 g)))))

(test graph-directed-edges-go-one-way
  (let ((g (build-graph '((1 2) (2 3)) :directed t)))
    (is (equal '(2) (graph-neighbors 1 g)))
    (is (equal '(3) (graph-neighbors 2 g)))
    (is (null (graph-neighbors 3 g)))
    (is (null (graph-edge-weight 2 1 g)))))

(test graph-neighbors-keep-edge-order
  (let ((g (build-graph '((a z) (a b) (a m)) :directed t)))
    (is (equal '(z b m) (graph-neighbors 'a g)))))

(test graph-readding-an-edge-updates-its-weight
  (let ((g (build-graph '((a b 1) (a c 1)))))
    (graph-add-edge 'a 'b g 9)
    (is (equal '(b c) (graph-neighbors 'a g)))
    (is (= 9 (graph-edge-weight 'a 'b g)))
    (is (= 9 (graph-edge-weight 'b 'a g)))))

(test graph-self-loop
  (let ((g (build-graph '((a a)))))
    (is (equal '(a) (graph-neighbors 'a g)))))

(test graph-neighbors-returns-a-fresh-list
  (let ((g (build-graph '((a b)) :directed t)))
    (setf (first (graph-neighbors 'a g)) :changed)
    (is (equal '(b) (graph-neighbors 'a g)))))

;;; Traversal

;;;      1
;;;     / \
;;;    2   3
;;;   / \   \
;;;  4   5   6      plus 7, an isolated vertex
(defun sample-tree ()
  (let ((g (build-graph '((1 2) (1 3) (2 4) (2 5) (3 6)))))
    (graph-add-vertex 7 g)
    g))

(test bfs-visits-level-by-level
  (is (equal '(1 2 3 4 5 6) (bfs 1 (sample-tree))))
  (is (equal '(4 2 1 5 3 6) (bfs 4 (sample-tree)))))

(test dfs-visits-depth-first-in-neighbor-order
  (is (equal '(1 2 4 5 3 6) (dfs 1 (sample-tree))))
  (is (equal '(4 2 1 3 6 5) (dfs 4 (sample-tree)))))

(test traversals-only-reach-the-component
  (let ((g (sample-tree)))
    (is (equal '(7) (bfs 7 g)))
    (is (equal '(7) (dfs 7 g)))
    (is (equal '(7) (dfs-iterative 7 g)))))

(test traversals-handle-cycles-and-self-loops
  (let ((g (build-graph '((a b) (b c) (c a) (c c)) :directed t)))
    (is (equal '(a b c) (bfs 'a g)))
    (is (equal '(a b c) (dfs 'a g)))
    (is (equal '(a b c) (dfs-iterative 'a g)))))

(test traversals-follow-direction
  (let ((g (build-graph '((a b) (c b)) :directed t)))
    (is (equal '(a b) (bfs 'a g)))
    (is (equal '(b) (dfs 'b g)))))

(test traversals-on-an-unknown-start-signal
  (let ((g (sample-tree)))
    (signals error (bfs :nope g))
    (signals error (dfs :nope g))
    (signals error (dfs-iterative :nope g))
    (signals error (bfs-path :nope 1 g))))

(test dfs-diamond-shows-why-order-matters
  ;; a -> b -> d and a -> c -> d
  (let ((g (build-graph '((a b) (a c) (b d) (c d)) :directed t)))
    (is (equal '(a b c d) (bfs 'a g)))
    (is (equal '(a b d c) (dfs 'a g)))))

(test dfs-iterative-matches-recursive-dfs
  (let ((*random-state* (sb-ext:seed-random-state 12)))
    (dotimes (trial 50)
      (let* ((n (1+ (random 12)))
             (g (random-graph n (random 25) (evenp trial))))
        (dotimes (start n)
          (is (equal (dfs start g) (dfs-iterative start g))))))))

(test bfs-and-dfs-reach-the-same-vertices
  (let ((*random-state* (sb-ext:seed-random-state 13)))
    (dotimes (trial 50)
      (let* ((n (1+ (random 12)))
             (g (random-graph n (random 25) (oddp trial))))
        (is (equal (sort (bfs 0 g) #'<) (sort (dfs 0 g) #'<)))))))

(test bfs-handles-a-vertex-named-nil
  (let ((g (build-graph '((nil 1) (1 2)))))
    (is (equal '(nil 1 2) (bfs nil g)))))

;;; Paths

(test bfs-path-finds-fewest-edges
  ;; a - b - c - d is long; a - e - d is short
  (let ((g (build-graph '((a b) (b c) (c d) (a e) (e d)))))
    (is (equal '(a e d) (bfs-path 'a 'd g)))
    (is (equal '(d e a) (bfs-path 'd 'a g)))))

(test bfs-path-edge-cases
  (let ((g (sample-tree)))
    (is (equal '(1) (bfs-path 1 1 g)))
    (is (equal '(4 2 1 3 6) (bfs-path 4 6 g)))
    (is (null (bfs-path 1 7 g)))
    (is (null (bfs-path 1 :nope g)))))

(test bfs-path-respects-direction
  (let ((g (build-graph '((a b) (b c)) :directed t)))
    (is (equal '(a b c) (bfs-path 'a 'c g)))
    (is (null (bfs-path 'c 'a g)))))

(test bfs-path-is-a-real-and-shortest-path
  (let ((*random-state* (sb-ext:seed-random-state 14)))
    (dotimes (trial 40)
      (let* ((n (+ 2 (random 10)))
             (g (random-graph n (random 20) t))
             (goal (random n))
             (path (bfs-path 0 goal g)))
        (when path
          (is (= 0 (first path)))
          (is (= goal (car (last path))))
          (is (every (lambda (a b) (member b (graph-neighbors a g)))
                     path (rest path))))
        ;; reachable according to bfs exactly when a path exists
        (is (eq (and path t)
                (and (member goal (bfs 0 g)) t)))))))

;;; Topological sort

(defun valid-topological-order-p (order graph)
  "True if ORDER holds each vertex of GRAPH once, every edge going forward."
  (and (= (length order) (length (graph-vertices graph)))
       (every (lambda (v) (member v order :test #'equal))
              (graph-vertices graph))
       (every (lambda (u)
                (every (lambda (v)
                         (< (position u order :test #'equal)
                            (position v order :test #'equal)))
                       (graph-neighbors u graph)))
              (graph-vertices graph))))

(test topological-sort-of-a-chain
  (let ((g (build-graph '((a b) (b c) (c d)) :directed t)))
    (is (equal '(a b c d) (topological-sort g)))))

(test topological-sort-empty-and-single
  (is (null (topological-sort (make-graph :directed t))))
  (let ((g (make-graph :directed t)))
    (graph-add-vertex :only g)
    (is (equal '(:only) (topological-sort g)))))

(test topological-sort-puts-prerequisites-first
  (let ((g (build-graph '((shirt tie) (tie jacket) (pants shoes)
                          (pants belt) (belt jacket) (socks shoes))
                        :directed t)))
    (is (valid-topological-order-p (topological-sort g) g))))

(test topological-sort-signals-on-a-cycle
  (let ((g (build-graph '((a b) (b c) (c a)) :directed t)))
    (signals graph-cycle (topological-sort g))
    (handler-case (topological-sort g)
      (graph-cycle (c)
        (is (member (graph-cycle-vertex c) '(a b c)))))))

(test topological-sort-signals-on-a-self-loop
  (let ((g (build-graph '((a a)) :directed t)))
    (signals graph-cycle (topological-sort g))))

(test topological-sort-rejects-undirected-graphs
  (signals error (topological-sort (build-graph '((a b))))))

(test topological-sort-on-random-dags
  (let ((*random-state* (sb-ext:seed-random-state 15)))
    (dotimes (trial 40)
      (let* ((n (1+ (random 12)))
             (g (make-graph :directed t)))
        (dotimes (v n)
          (graph-add-vertex v g))
        ;; edges only from a smaller to a larger number: always acyclic
        (dotimes (i (random 25))
          (let ((a (random n)) (b (random n)))
            (unless (= a b)
              (graph-add-edge (min a b) (max a b) g))))
        (is (valid-topological-order-p (topological-sort g) g))))))
```
</details>

## Next

[Topic 13: shortest paths](topic-13-shortest-paths.md): weighted edges,
Dijkstra's algorithm on your Topic 8 heap, and a second package.

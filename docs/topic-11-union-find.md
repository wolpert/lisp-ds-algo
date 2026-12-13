# Topic 11: Union-find, declarations and profiling

Union-find (also called disjoint-set union) answers one question over and
over: are these two things in the same group? It supports "merge two
groups" and "are these in the same group?" in time so close to constant
that the formal bound needs the inverse Ackermann function. It is the
engine inside Kruskal's minimum spanning tree algorithm, connected
components, and percolation simulations.

This topic has two jobs. First, build it, making it fast the *algorithmic*
way: union by rank and path compression. Second, learn what SBCL gives you
for making code fast the *compiler* way, and how to tell which of the two
you need: type declarations, `(declare (optimize speed))`, reading the
compiler's optimization notes, `time`, the statistical profiler
`sb-sprof`, and `disassemble`. The punchline is a measurement: the
algorithm change is worth hundreds of times; the declarations are worth a
modest factor. You'll see both numbers on your own machine.

Read [Topic 10](topic-10-trie.md) first if you haven't; this lesson
assumes the project builds and `make test` is green.

## Goals

By the end you will be able to:

- Implement union-find with path compression and union by rank, and say
  why each helps.
- Store the data in `(simple-array fixnum (*))` vectors and declare the
  types so SBCL can generate tight code.
- Read SBCL's optimization notes, and fix the code (not silence the
  notes) until they go away.
- Measure with `time`, and find where time goes with `sb-sprof`.
- Look at the machine code with `disassemble` (`C-c M-d`) and say what
  the difference between safe and unsafe code looks like.
- Explain why you measure before declaring, and what `(safety 0)` costs
  you.

## What you'll build

All of it in `src/union-find.lisp`, exported from `DS-ALGO`:

| Name | Does |
|------|------|
| `union-find` | the struct |
| `(make-union-find n)` | `n` elements, `0` to `n-1`, each in its own set |
| `(uf-find x uf)` | the representative (root) of `x`'s set; two elements are in the same set exactly when their representatives are equal |
| `(uf-union x y uf)` | merge the two sets; `T` if they were different sets, `NIL` if already the same |
| `(uf-connected-p x y uf)` | true if `x` and `y` are in the same set |
| `(uf-count uf)` | number of disjoint sets |
| `(uf-size uf)` | number of elements (the `n` from `make-union-find`) |

Elements outside `0` to `n-1` signal a `type-error`. `make-union-find`
signals a `type-error` unless `n` is a non-negative fixnum.

## Before you start

```sh
make test   # must be green
```

---

## Concepts

### The structure

Each set is a tree, stored in a vector `parent` where `parent[i]` is the
index of `i`'s parent; a **root** is its own parent. Two elements are in
the same set exactly when they have the same root.

```
parent: #(0 0 0 3 3 5)             sets: {0 1 2}  {3 4}  {5}

      0        3       5
     / \       |
    1   2      4
```

- **find** walks up to the root.
- **union** finds both roots and makes one the child of the other.

Done naively (as Part 1 does), the trees can become long chains, and a
find becomes O(n). Two ideas fix that:

- **Union by rank.** Each root has a *rank*, an upper bound on the height
  of its tree. When merging, hang the root of the *lower* rank under the
  other; only when the ranks are equal does the winner's rank go up by
  one. Trees never get taller than log2 n.
- **Path compression.** When a find walks from `x` up to the root, it
  rewires every node it passed to point *directly* at the root, so the
  next find from any of them is one step.

Either helps alone; together they make a find nearly constant. The tests
in this lesson check each one separately.

### Type declarations and the compiler

SBCL compiles every function to machine code, but code without type
information must handle *any* object: when it sees `(= a b)` it doesn't
know whether `a` and `b` are small integers, bignums, floats or ratios,
so it calls a general routine that checks. If you tell it they are
fixnums, it compiles one machine instruction.

You give it information three ways:

```lisp
(declaim (ftype (function (fixnum) fixnum) next))   ; about a function (not used here)

(defun next (n)
  (declare (type fixnum n))        ; about a variable: "n is a fixnum"
  (1+ n))

(defstruct counter
  (hits 0 :type fixnum))           ; about a struct slot
```

and `(the fixnum expr)` asserts the type of an expression. Recall from
Topic 8 that these are *promises*, not checks, as far as the language is
concerned. What SBCL does with a promise depends on the `safety` quality.

### `optimize`: speed and safety

`(declare (optimize speed))` asks the compiler to work hard on performance
**and to tell you every place it couldn't**. Those messages are *notes*.
SBCL prints them when `speed` is 2 or 3 (above the default of 1); at the
default setting you never see them, which is why ordinary code compiles
quietly. Three `optimize` qualities matter here:

| Quality | Range | Meaning in SBCL |
|---------|-------|-----------------|
| `speed` | 0 to 3 | higher: favor execution speed, and print notes about what could not be optimized |
| `safety` | 0 to 3 | 1 is the default: argument and declared types are checked, array bounds are checked. 0: those checks are removed, and a wrong declaration is undefined behavior |
| `debug` | 0 to 3 | higher: keep more information for the debugger (`C-u C-c C-c` compiles with a high `debug`) |

`(declare (optimize speed))` sets only `speed` (to 3) and leaves `safety`
at 1, so the code stays safe.

### Measuring: `time`

`(time form)` runs the form and prints how long it took. The numbers
vary from run to run and machine to machine, so:

- run it three times and take the *smallest*;
- use a workload that takes at least a tenth of a second;
- change one thing at a time.

```lisp
(time (loop for i below 1000000 sum i))
;; Evaluation took:
;;   0.003 seconds of real time
;;   ...
;;   0 bytes consed
```

"Bytes consed" matters too: allocation is a hidden cost, and a result of
`0` here means the loop didn't allocate at all.

### Profiling: `sb-sprof`

`time` tells you *how long*. A profiler tells you *where*. `sb-sprof` is
SBCL's **statistical** profiler: a timer interrupts the program many times a
second and records what function was running, then reports how many
samples landed where. It is a contributed module, so load it once per
image:

```lisp
(require :sb-sprof)

(sb-sprof:with-profiling (:max-samples 40000
                          :sample-interval 0.001
                          :report :flat
                          :threads :all)
  (my-workload))
```

`:report :flat` prints a table, sorted by self time, as soon as the form
finishes. The columns that matter: **Self** is samples taken inside that
function itself; **Total** includes everything it called. Short runs give
few samples, so the percentages are rough: profile a workload of at least
a few tenths of a second. (`:mode :alloc` profiles allocation instead of
time; `:report :graph` shows who called whom.)

### Reading the machine code: `disassemble`

`(disassemble 'function-name)` prints the machine code for a function. In
SLIME, put the cursor on a function name and press `C-c M-d` (it asks
"Disassemble:" in the minibuffer, with the name at point filled in).
You don't need to read x86-64 fluently. You can see three things at a
glance: how long it is, whether it contains `CALL`s to generic routines
like `GENERIC-=`, and whether array accesses are preceded by a bounds
comparison.

---

## Setup

1. Create `src/union-find.lisp`:

   ```lisp
   ;;;; union-find.lisp --- disjoint sets with path compression and union by rank

   (in-package :ds-algo)
   ```

2. Create `tests/union-find-tests.lisp`:

   ```lisp
   ;;;; union-find-tests.lisp --- tests for union-find

   (in-package :ds-algo/tests)

   (def-suite union-find-suite :in all-tests :description "Union-find tests.")
   (in-suite union-find-suite)
   ```

3. In `ds-algo.asd`, add `(:file "union-find")` after `"trie"` and
   `(:file "union-find-tests")` after `"trie-tests"`.

4. **Export first.** Add this group to the `:export` list in
   `src/package.lisp` and `C-c C-c` the `defpackage`:

   ```lisp
      ;; union-find
      #:union-find
      #:make-union-find
      #:uf-find
      #:uf-union
      #:uf-connected-p
      #:uf-count
      #:uf-size
   ```

5. `,reload-system` RET `ds-algo/tests` RET.

---

## Part 1: Correct first, and deliberately naive

Write the simplest version that is *correct*: no rank, no compression, no
declarations. Part 2 will show you why it needs more.

**Tests first.** These pin down behavior and survive every optimization
you'll make:

```lisp
(test uf-starts-with-every-element-alone
  (let ((uf (make-union-find 5)))
    (is (= 5 (uf-size uf)))
    (is (= 5 (uf-count uf)))
    (dotimes (x 5)
      (is (= x (uf-find x uf))))
    (is (uf-connected-p 3 3 uf))
    (is (not (uf-connected-p 1 2 uf)))))

(test uf-empty-and-single-element
  (let ((empty (make-union-find 0))
        (one (make-union-find 1)))
    (is (= 0 (uf-size empty)))
    (is (= 0 (uf-count empty)))
    (signals type-error (uf-find 0 empty))
    (is (= 1 (uf-count one)))
    (is (= 0 (uf-find 0 one)))
    (is (null (uf-union 0 0 one)))
    (is (= 1 (uf-count one)))))

(test uf-union-reports-whether-it-merged
  (let ((uf (make-union-find 4)))
    (is (eq t (uf-union 0 1 uf)))
    (is (= 3 (uf-count uf)))
    (is (null (uf-union 1 0 uf)))
    (is (null (uf-union 0 1 uf)))
    (is (null (uf-union 2 2 uf)))
    (is (= 3 (uf-count uf)))
    (is (eq t (uf-union 2 3 uf)))
    (is (eq t (uf-union 1 3 uf)))
    (is (= 1 (uf-count uf)))
    (is (null (uf-union 0 3 uf)))))

(test uf-connectivity-is-symmetric-and-transitive
  (let ((uf (make-union-find 6)))
    (uf-union 0 1 uf)
    (uf-union 1 2 uf)
    (uf-union 4 5 uf)
    (is (uf-connected-p 0 2 uf))
    (is (uf-connected-p 2 0 uf))
    (is (uf-connected-p 4 5 uf))
    (is (not (uf-connected-p 0 4 uf)))
    (is (not (uf-connected-p 3 0 uf)))
    (is (= 3 (uf-count uf)))
    (uf-union 2 4 uf)
    (is (uf-connected-p 0 5 uf))
    (is (not (uf-connected-p 3 5 uf)))))

(test uf-find-agrees-with-connected-p
  (let ((uf (make-union-find 6)))
    (uf-union 0 1 uf)
    (uf-union 2 3 uf)
    (uf-union 1 3 uf)
    (dotimes (a 6)
      (dotimes (b 6)
        (is (eq (uf-connected-p a b uf)
                (= (uf-find a uf) (uf-find b uf))))))))

(test uf-connected-p-returns-t-or-nil
  (let ((uf (make-union-find 3)))
    (uf-union 0 1 uf)
    (is (eq t (uf-connected-p 0 1 uf)))
    (is (eq nil (uf-connected-p 0 2 uf)))))

(test uf-rejects-bad-elements
  (let ((uf (make-union-find 3)))
    (signals type-error (uf-find 3 uf))
    (signals type-error (uf-find -1 uf))
    (signals type-error (uf-find :a uf))
    (signals type-error (uf-find 1.5 uf))
    (signals type-error (uf-union 0 3 uf))
    (signals type-error (uf-union 3 0 uf))
    (signals type-error (uf-connected-p 0 99 uf))
    (is (= 3 (uf-count uf)))))

(test make-union-find-rejects-bad-sizes
  (signals type-error (make-union-find -1))
  (signals type-error (make-union-find 2.5))
  (signals type-error (make-union-find "ten")))
```

And a randomized comparison against a model that is slow and obviously
right: a vector holding a *label* for each element, where a union
relabels everything:

```lisp
(test uf-random-operations-match-a-model
  (let* ((*random-state* (sb-ext:seed-random-state 16))
         (n 60)
         (uf (make-union-find n))
         (label (make-array n)))
    (dotimes (i n)
      (setf (aref label i) i))
    (dotimes (step 400)
      (let ((x (random n))
            (y (random n)))
        (if (< (random 10) 6)
            (let ((was-different (/= (aref label x) (aref label y))))
              (is (eq was-different (uf-union x y uf)))
              (when was-different
                (let ((old (aref label y))
                      (new (aref label x)))
                  (dotimes (i n)
                    (when (= (aref label i) old)
                      (setf (aref label i) new))))))
            (is (eq (= (aref label x) (aref label y))
                    (uf-connected-p x y uf))))))
    (is (= (length (remove-duplicates label)) (uf-count uf)))))
```

`C-c C-c` them all; they fail.

**Now implement:**

1. The struct `union-find` with slots `parent` and `count` (a BOA
   constructor named `%make-union-find`; the leading `%` is a convention
   for "internal, use the real constructor"). Docstring.
2. `make-union-find`: `check-type` that `n` is `(and fixnum unsigned-byte)`;
   make a vector of length `n`, set element `i` to `i` (each element is
   its own root); build the struct with `count` = `n`.
3. `uf-size` (the length of `parent`), `uf-count`.
4. `uf-check-element`: given `x` and the union-find, signal a `type-error`
   (with `(error 'type-error :datum x :expected-type ...)`) unless `x` is
   a fixnum with `0 <= x < (uf-size uf)`. The expected type to report is
   `(integer 0 N-1)`, which you can build with a backquote.
5. `uf-find`: validate the element, then walk `parent` from `x` until you
   reach an element whose parent is itself; return it.
6. `uf-union`: validate both, find both roots; if equal return `NIL`;
   otherwise make the first root a child of the second, decrement the
   count, and return `T`.
7. `uf-connected-p`: compare the two representatives.

**A note about the validation test.** `uf-rejects-bad-elements` will
probably pass even if you skip `uf-check-element`, because `aref` itself
signals an error (a `type-error` subclass) for an out-of-range index
while SBCL's `safety` is at its default. That is luck, not design: in
Part 6 you will see the code that makes `aref` not check. The validation
belongs in *your* code, at the entry point, so the behavior doesn't
depend on a compiler setting.

**Checkpoint:** `(run! 'union-find-suite)` is green.

---

## Part 2: Measure it

Create a scratch file *outside the project* (say `/tmp/bench.lisp`), open it
in Emacs, and put this in it:

```lisp
(in-package :ds-algo)

(defun chain-bench (n)
  "Union 0-1, 1-2, ... then find 0 N times. A worst case for naive linking."
  (let ((uf (make-union-find n)))
    (dotimes (i (1- n))
      (uf-union i (1+ i) uf))
    (dotimes (i n)
      (uf-find 0 uf))
    (uf-count uf)))

(defun bench-uf (n)
  "2N random unions, then N random connectivity queries. Returns
(connected-pairs sets)."
  (let ((uf (make-union-find n))
        (state (sb-ext:seed-random-state 42)))
    (dotimes (i (* 2 n))
      (uf-union (random n state) (random n state) uf))
    (let ((hits 0))
      (dotimes (i n)
        (when (uf-connected-p (random n state) (random n state) uf)
          (incf hits)))
      (list hits (uf-count uf)))))
```

`C-c C-k` it (compile and load the file). The `(in-package :ds-algo)` at
the top is what puts these two functions in the library's package, so
they can use `uf-union` without a prefix.

Now:

```lisp
(time (chain-bench 5000))
(time (chain-bench 10000))
(time (chain-bench 20000))
```

The unions are cheap (each `i` is already a root when it is merged), but
they build one long chain, `0 -> 1 -> 2 -> ... -> n-1`, and each of the
`n` calls to `uf-find 0` has to walk all of it: O(n) per find, O(n squared)
in total. The times quadruple when n doubles. On the machine this lesson
was written on:

```
  n =  5000    about 0.15 seconds
  n = 10000    about 0.6 seconds
  n = 20000    about 2 seconds
```

Yours will differ; the factor of about four per doubling is the point. A
million elements would take hours.

### Where does the time go?

```lisp
(require :sb-sprof)

(sb-sprof:with-profiling (:max-samples 40000
                          :sample-interval 0.001
                          :report :flat
                          :threads :all)
  (chain-bench 10000))
```

The top of the report looks like this (numbers will differ):

```
           Self        Total        Cumul
  Nr  Count     %  Count     %  Count     %    Calls  Function
------------------------------------------------------------------------
   1    200  40.8    200  40.8    200  40.8        -  SB-KERNEL:VECTOR-HAIRY-DATA-VECTOR-REF/CHECK-BOUNDS
   2    177  36.1    177  36.1    377  76.9        -  (SB-VM::OPTIMIZED-DATA-VECTOR-REF T)
   3    102  20.8    496 101.2    479  97.8        -  UF-FIND
   4     11   2.2     11   2.2    490 100.0        -  GENERIC-=
   ...
```

Read it:

- Everything is inside `UF-FIND` (its *Total* is about 100 percent), so the
  profiler confirms what the arithmetic said: the time is in the walk up
  the tree.
- Most of the *self* time is in `VECTOR-HAIRY-DATA-VECTOR-REF/CHECK-BOUNDS`,
  `OPTIMIZED-DATA-VECTOR-REF` and `GENERIC-=`. Those are SBCL's slow, fully
  general routines for "read an element of some kind of vector" and
  "compare two things that might be anything". Our code is calling them
  because it never told the compiler what kind of vector `parent` is or
  what kind of number `x` is. File that away for Part 4.

The profiler answers *where*. It doesn't tell you that the loop runs
n times too many; for that you needed the doubling experiment, or to think
about the algorithm. Fix the algorithm first: a constant-factor speedup of
a quadratic loop is the wrong repair.

**Checkpoint:** you've seen the quadratic growth and the profile.

---

## Part 3: Union by rank and path compression

**Tests first.** Each optimization gets a test that fails without it. They
use two helpers that look inside the structure (the tests call
`ds-algo::union-find-parent`, the accessor the struct generates). Add
these helpers:

```lisp
(defun uf-depth (uf x)
  "Number of parent links between X and its root, without changing UF."
  (let ((parent (ds-algo::union-find-parent uf))
        (depth 0))
    (loop until (= (aref parent x) x)
          do (setf x (aref parent x))
             (incf depth))
    depth))

(defun uf-max-depth (uf)
  "The depth of the deepest element of UF."
  (loop for x below (uf-size uf)
        maximize (uf-depth uf x)))
```

then the tests:

```lisp
(test uf-union-by-rank-keeps-the-bigger-trees-root
  ;; {0, 1} has rank 1. Merging the single element 2 into it, in either
  ;; argument order, must not change the root.
  (dolist (order '((0 2) (2 0)))
    (let ((uf (make-union-find 3)))
      (uf-union 0 1 uf)
      (let ((root (uf-find 0 uf)))
        (uf-union (first order) (second order) uf)
        (is (= root (uf-find 2 uf)))
        (is (= root (uf-find 1 uf)))))))

(test uf-union-by-rank-keeps-trees-shallow
  (let* ((n 1024)
         (uf (make-union-find n)))
    ;; Merge pairs, then pairs of pairs, and so on.
    (loop for step = 1 then (* step 2)
          while (< step n)
          do (loop for i from 0 below n by (* 2 step)
                   do (uf-union i (+ i step) uf)))
    (is (= 1 (uf-count uf)))
    (is (<= (uf-max-depth uf) 10))))

(test uf-find-compresses-paths
  (let ((uf (make-union-find 8)))
    ;; Build trees of depth 3 by merging equal-rank trees.
    (uf-union 0 1 uf)
    (uf-union 2 3 uf)
    (uf-union 4 5 uf)
    (uf-union 6 7 uf)
    (uf-union 0 2 uf)
    (uf-union 4 6 uf)
    (uf-union 0 4 uf)
    ;; Reading depths does not compress (it walks the vector directly).
    (is (>= (uf-max-depth uf) 2))
    ;; Calling uf-find on every element must point each one at the root.
    (dotimes (x 8)
      (uf-find x uf))
    (is (<= (uf-max-depth uf) 1))))
```

(Don't add a "long chain" test yet; you'll add one after the
implementation, for a reason that will be obvious.)

Which of these does your Part 1 code fail? The bigger-tree's-root test
and the compression test do. The shallow-trees test happens to pass with
the naive code *for that particular merge order*; it is still worth having
as a guard.

**Now implement:**

1. Add a `rank` slot (a vector the same length as `parent`, all zeros)
   and extend the constructor.
2. A helper `uf-find-root` taking the **parent vector** and `x`, doing path
   compression in two loops: first find the root by walking up; then
   walk up *again* from `x`, pointing each node at the root. Use the
   vector, not the struct, as an argument: it keeps the helper small and
   (in Part 4) easy to declare. `uf-find` and `uf-union` call it.
3. In `uf-union`, compare the roots' ranks: the root with the lower rank
   becomes a child of the other. If they are equal, make the **second**
   root a child of the first and add one to the first's rank. (The
   `keeps-the-bigger-trees-root` test pins the "lower rank goes under"
   rule, not the tie-break.)
4. Now add the guard test that would have been too slow to run before:

   ```lisp
   (test uf-long-chains-do-not-overflow-the-stack
     (let* ((n 200000)
            (uf (make-union-find n)))
       (dotimes (i (1- n))
         (uf-union i (1+ i) uf))
       (is (= 1 (uf-count uf)))
       (is (uf-connected-p 0 (1- n) uf))))
   ```

   With your Part 1 code this test would run for hours (that is
   Part 2's lesson, at 200,000 elements). With rank and compression it is
   instant. It also stops anyone from "improving" `uf-find-root` into a
   recursive function, which would overflow the stack on a long chain.

5. Rerun `chain-bench` and `bench-uf`:

   ```lisp
   (time (chain-bench 10000))
   (time (chain-bench 1000000))
   (time (bench-uf 1000000))
   ```

   Compare with Part 2. On the machine this lesson was written on,
   `chain-bench 10000` went from about half a second to under a
   millisecond, and `bench-uf` with a million elements (two million
   unions and a million queries) takes roughly a quarter of a second. The
   *naive* code needed almost a second for just 20,000 elements of the
   random workload. That is the algorithm's contribution: not a factor of two,
   but a different complexity class.

**Checkpoint:** the whole suite is green and you have the timings. Write
the `bench-uf 1000000` time down. Part 4 tries to beat it.

---

## Part 4: Declarations and compiler notes

**Tests first.** Declarations can change behavior (a wrong one is an
error), so first pin down what must stay true. The error tests from Part 1
are your regression guard. Add one more, which states the storage
requirement from the contract:

```lisp
(test uf-parent-and-rank-are-fixnum-vectors
  (let ((uf (make-union-find 4)))
    (is (typep (ds-algo::union-find-parent uf) '(simple-array fixnum (*))))
    (is (typep (ds-algo::union-find-rank uf) '(simple-array fixnum (*))))))
```

It fails: your vectors are general vectors (element type `T`) and can
hold anything. A `(simple-array fixnum (*))` holds *unboxed* machine
integers, which is what lets the compiler read an element without
checking what it is.

Now the work, one step at a time. After each step, `C-c C-c` the changed
form, then rerun the suite. The point is the cycle: measure, declare,
read notes, fix.

### Step 1: record the baseline

Run `(time (bench-uf 1000000))` three times. Write down the smallest
time. Run the suite. You are about to change a lot of code; these are the
two numbers (time, tests) every later step is compared against.

### Step 2: ask the compiler to complain

Add `(declare (optimize speed))` as the first form of `uf-find-root` and of
`uf-union` (after the docstring), and `C-c C-c` each. The code is exactly as
slow as before; what changed is that SBCL now tells you everything it
couldn't do well. In SLIME the notes appear in the compilation buffer and
as underlines in the source; `M-n` and `M-p` move between them, and
`C-c M-c` removes the marks. (If your editor setup uses `M-n`/`M-p` for
something else, read them in the `*SLIME Compilation*` buffer instead.)

You'll get dozens of them. For `uf-find-root`, the first ones look like this
(abridged):

```
; in: DEFUN UF-FIND-ROOT
;     (AREF PARENT ROOT)
; note: unable to
;   avoid runtime dispatch on array element type
; because:
;   Upgraded element type of array is not known at compile time.
; note: unable to
;   optimize
; due to type uncertainty:
;   The first argument is a VECTOR, not a SIMPLE-ARRAY.

;     (= (AREF PARENT ROOT) ROOT)
; note: unable to
;   open-code FLOAT to RATIONAL comparison
; due to type uncertainty:
;   The first argument is a NUMBER, not a SINGLE-FLOAT.
; ...
```

How to read a note: the line starting with `;     (` is the **form** the
note is about. "unable to X" says what the compiler wanted to do.
"due to type uncertainty" or "because" says why. And the last sentence
says what it *knows* ("The first argument is a VECTOR, not a SIMPLE-ARRAY")
versus what it would need to know. These notes match what the profiler
showed in Part 2: runtime dispatch on the array's element type
(`VECTOR-HAIRY-DATA-VECTOR-REF`) and generic comparison (`GENERIC-=`).

A note is not an error and not a request to rewrite the code. It is
information. The compiler is saying "if you told me more, I could do
better."

### Step 3: tell it about `uf-find-root`'s arguments

In `uf-find-root`, extend the declaration:

```lisp
(declare (optimize speed)
         (type (simple-array fixnum (*)) parent)
         (type fixnum x))
```

and, since `root` is assigned from array elements, declare
`(type fixnum root)` on the `let`. Also change `make-union-find` to create
**both** vectors with `:element-type 'fixnum` (the parent vector needs
its initial values set in a loop, as before; for the rank vector pass
`:initial-element 0`). If you forget this step, the declaration is a
*lie* and SBCL, at its default safety, catches it the first time you call
`uf-find-root` with an ordinary vector:

```
The value
  #(0 1 2)
is not of type
  (SIMPLE-ARRAY FIXNUM (*))
when binding PARENT
```

That is the difference from Part 3's code, where the vector could be
anything: now a wrong assumption is an immediate error, not a slowdown.
Press `a` to abort and fix the constructor.

Recompile `uf-find-root`. The notes for it disappear. `uf-union` still has
plenty: the `rank` it reads out of the struct has no declared type.

### Step 4: type the struct slots

Give the `union-find` slots types: `parent` and `rank` as
`(simple-array fixnum (*))` and `count` as `fixnum`. A slot needs an
initform that fits its type, even when the BOA constructor always supplies
one. `(make-array 0 :element-type 'fixnum)` works for the vectors.
Mark `parent` and `rank` `:read-only t`: you never replace the vectors,
only change their contents, and this tells the compiler the slot's value
cannot change between reads.

`C-c C-k` the file (a struct redefinition needs the whole file reloaded).
Now `uf-union` reads typed vectors out of a typed struct and its notes
vanish. If a few remain, they point at something specific: read them and
follow what each says is uncertain.

Also add `(declaim (inline uf-find-root))` immediately before `uf-find-root`'s
`defun`. It tells the compiler to paste the body into `uf-find` and
`uf-union` instead of calling a separate function.

### Step 5: the speed test

Run `(time (bench-uf 1000000))` three times. On the machine this lesson
was written on, the best run went from about 0.22 seconds to about 0.17
seconds, around a quarter faster for this whole workload. Your numbers
will differ, and could differ a lot.

That is a **modest** improvement, and it is the honest result: most of the
benchmark's time was already going into things the declarations don't
touch (see Part 5). A microbenchmark of just the find loop on a million
elements, where the compiled code is nothing but the loop, shows a larger
gain; a whole program shows a smaller one.

### Step 6: the safety net still works

Run the whole suite. `uf-rejects-bad-elements` still passes, but now for a
reason you control: `uf-check-element` signals the error before `uf-find-root`
runs.

One more experiment, to be undone. Change `uf-union`'s declaration to
`(declare (optimize speed (safety 0)))`, recompile, and re-time. In the
runs behind this lesson there was no measurable difference. Change it
back; `safety 0` is not part of the final code (see Part 6 for why).

**Checkpoint:** `uf-parent-and-rank-are-fixnum-vectors` and the rest of the
suite pass, `uf-union` and `uf-find-root` compile without notes, and you
have a before and after time.

---

## Part 5: Profile again

```lisp
(sb-sprof:with-profiling (:max-samples 40000
                          :sample-interval 0.0005
                          :report :flat
                          :threads :all)
  (dotimes (i 5) (bench-uf 1000000)))
```

The report from the version in the Solutions section, abridged and
rounded:

```
           Self        Total        Cumul
  Nr  Count     %  Count     %  Count     %    Calls  Function
------------------------------------------------------------------------
   1    411  49.3    452  54.3    411  49.3        -  UF-UNION
   2    136  16.3    173  20.8    547  65.7        -  RANDOM
   3    119  14.3    144  17.3    666  80.0        -  UF-FIND
   4     46   5.5     67   8.0    712  85.5        -  UF-CHECK-ELEMENT
   5     38   4.6     38   4.6    750  90.0        -  SB-KERNEL::RANDOM-MT19937-UPDATE
   6     24   2.9    815  97.8    774  92.9        -  BENCH-UF
   ...
```

Compare with Part 2:

- The `VECTOR-HAIRY-DATA-VECTOR-REF` and `GENERIC-=` rows are gone (or
  near zero): the declarations did what they were for.
- About a fifth of the time is `RANDOM`, which is *your benchmark*, not
  the data structure. A profile of a benchmark includes the benchmark.
- Half is in `UF-UNION` itself, with `uf-find-root` inlined into it. What is
  it doing now? Mostly waiting for memory. The array has a million
  entries, every access is to a random element, and the processor's cache
  can't hold them. No declaration speeds up a cache miss. This is the
  honest answer to "why was the gain from declarations only a quarter".

Profile before you optimize, and again after. Each profile tells you the
next bottleneck, and it is often not the one you expected.

**Checkpoint:** you can explain, from the two profiles, why the typed
version is faster and why it isn't faster still.

---

## Part 6: Look at the machine code

Put the cursor on `uf-find-root` in `src/union-find.lisp` and press
`C-c M-d` (or run `(disassemble 'uf-find-root)` in the REPL). A buffer with
the code appears.

For the Part 3 version, with no declarations, the listing includes lines
like:

```
; ...  CALL [RIP-17981337]  ; SB-KERNEL:VECTOR-HAIRY-DATA-VECTOR-REF/CHECK-BOUNDS
; ...  CALL #xB800001260    ; SB-VM::GENERIC-=
```

Those `CALL` lines are the "generic" routines the profiler named, and the
function is about 200 bytes long. For the final version, the function is
shorter (about 110 bytes in the run behind this lesson) and has no
`CALL` to any generic routine. The loop is a handful of instructions that
read the vector directly:

```
; ...  MOV RAX, [R8+RAX*4+1]       ; read parent[...]
; ...  CMP RSI, [R8-7]             ; compare the index to the vector length
; ...  JAE L4                      ; ... and jump to an error if it is too big
; ...  INT3 36                    ; INVALID-VECTOR-INDEX-ERROR
```

Look at the `CMP` and `JAE` pair before each array access. That is the
**bounds check** that `safety 1` keeps. In code compiled with `(safety 0)` it
is gone: a bad index reads or writes whatever memory happens to be there,
with no error. That is what `safety 0` buys, a handful of instructions,
and what it costs, the end of every guarantee in the language. It is the
reason this lesson doesn't use it, and the reason `uf-check-element` exists.
(Don't run unsafe code on bad input to see what happens. SBCL may
crash into its low-level debugger.)

Your addresses, byte counts and register names will differ.

**Checkpoint:** you can find the generic `CALL`s in one listing and the
bounds check in the other.

---

## Going further

- **Path halving**: instead of two loops, make each node on the way up point
  to its grandparent. One loop, no second pass, nearly the same effect.
  Does it show up in the benchmark?
- **Union by size** instead of rank: keep the number of elements in each
  tree. How does the tie-breaking change?
- **`(declaim (ftype ...))`** for each public function: a function type
  declaration tells callers' compiled code what the arguments and result
  are. Try it for `uf-find` and read the new notes.
- **`sb-sprof` in `:alloc` mode.** Run it on the Part 3 (untyped) version.
  Does it allocate? (Hint: `bytes consed` in `time` is about 16 MB for
  creating the two vectors, nothing for the operations. Arithmetic on
  fixnums doesn't allocate even when generic.)
- **Kruskal's algorithm.** Given a weighted graph (Topic 12 builds the
  graph type), sort the edges by weight and add each edge whose
  endpoints are not yet `uf-connected-p`, using `uf-union`. That is a
  minimum spanning tree.
- **Percolation.** On a grid of `n x n` open and blocked cells, use one
  union-find element per cell plus two virtual elements (top and
  bottom): the grid percolates when top and bottom are connected.
- **A different data structure for the same job.** A hash table from
  element to set id, relabeled on merge, is the model in the randomized
  test. How does it compare in the benchmark?

## Definition of done

- [ ] Every name in the table is exported, has a docstring, and has tests.
- [ ] Tests cover: zero elements, one element, bad elements and sizes
      (`signals`), union returning `T`/`NIL`, count after each union,
      symmetry and transitivity, rank, compression, a long chain, and a
      randomized comparison to a model.
- [ ] `parent` and `rank` are `(simple-array fixnum (*))`, and a test says so.
- [ ] `uf-find-root` and `uf-union` compile without optimization notes.
- [ ] No `(safety 0)` in the project.
- [ ] You can state the before and after `time` of `bench-uf` and which
      part of the difference came from the algorithm and which from the
      declarations.
- [ ] No profiling or benchmark code in `src/` or `tests/` (it lives in your
      scratch file).
- [ ] `(:file "union-find")` and `(:file "union-find-tests")` are in
      `ds-algo.asd`.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Add after the previous topic's group:

```lisp
   ;; union-find
   #:union-find
   #:make-union-find
   #:uf-find
   #:uf-union
   #:uf-connected-p
   #:uf-count
   #:uf-size
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

```lisp
;; in the "ds-algo" system's :components, after "trie"
(:file "union-find")

;; in the "ds-algo/tests" system's :components, after "trie-tests"
(:file "union-find-tests")
```
</details>

<details><summary><code>src/union-find.lisp</code> (final version)</summary>

```lisp
;;;; union-find.lisp --- disjoint sets with path compression and union by rank

(in-package :ds-algo)

(defstruct (union-find (:constructor %make-union-find (parent rank count)))
  "Disjoint sets over the integers 0 to N-1. PARENT links each element
toward the root of its set; RANK bounds the height of each tree."
  (parent (make-array 0 :element-type 'fixnum)
   :type (simple-array fixnum (*)) :read-only t)
  (rank (make-array 0 :element-type 'fixnum)
   :type (simple-array fixnum (*)) :read-only t)
  (count 0 :type fixnum))

(defun make-union-find (n)
  "Return a union-find over the elements 0 to N-1, each in a set of its own."
  (check-type n (and fixnum unsigned-byte))
  (let ((parent (make-array n :element-type 'fixnum))
        (rank (make-array n :element-type 'fixnum :initial-element 0)))
    (dotimes (i n)
      (setf (aref parent i) i))
    (%make-union-find parent rank n)))

(defun uf-size (uf)
  "Number of elements in UF (the N it was made with)."
  (length (union-find-parent uf)))

(defun uf-count (uf)
  "Number of disjoint sets in UF."
  (union-find-count uf))

(defun uf-check-element (x uf)
  "Signal a TYPE-ERROR unless X is an element of UF."
  (unless (and (typep x 'fixnum) (< -1 x (uf-size uf)))
    (error 'type-error
           :datum x
           :expected-type `(integer 0 ,(1- (uf-size uf)))))
  x)

(declaim (inline uf-find-root))
(defun uf-find-root (parent x)
  "Return the root of X in the vector PARENT, making every node visited on
the way point directly at it (path compression)."
  (declare (optimize speed)
           (type (simple-array fixnum (*)) parent)
           (type fixnum x))
  (let ((root x))
    (declare (type fixnum root))
    (loop until (= (aref parent root) root)
          do (setf root (aref parent root)))
    (loop until (= x root)
          do (let ((next (aref parent x)))
               (setf (aref parent x) root
                     x next)))
    root))

(defun uf-find (x uf)
  "Return the representative of the set containing X. Two elements are in
the same set exactly when UF-FIND returns the same value for both.
Signals a TYPE-ERROR if X is not an element of UF."
  (declare (optimize speed))
  (uf-check-element x uf)
  (uf-find-root (union-find-parent uf) x))

(defun uf-union (x y uf)
  "Merge the sets containing X and Y. Returns T if they were different
sets, NIL if they were already the same set."
  (declare (optimize speed))
  (uf-check-element x uf)
  (uf-check-element y uf)
  (let* ((parent (union-find-parent uf))
         (rank (union-find-rank uf))
         (root-x (uf-find-root parent x))
         (root-y (uf-find-root parent y)))
    (declare (type fixnum root-x root-y))
    (when (= root-x root-y)
      (return-from uf-union nil))
    (let ((rank-x (aref rank root-x))
          (rank-y (aref rank root-y)))
      (cond ((< rank-x rank-y)
             (setf (aref parent root-x) root-y))
            ((> rank-x rank-y)
             (setf (aref parent root-y) root-x))
            (t
             (setf (aref parent root-y) root-x)
             (setf (aref rank root-x) (1+ rank-x)))))
    (decf (union-find-count uf))
    t))

(defun uf-connected-p (x y uf)
  "True if X and Y are in the same set of UF."
  (declare (optimize speed))
  (= (the fixnum (uf-find x uf))
     (the fixnum (uf-find y uf))))
```

Notes:

- The public functions validate with `uf-check-element` *before* calling
  `uf-find-root`, so `uf-find-root` can assume a valid index and its
  declarations are true. The declarations are a promise the entry points
  keep.
- `uf-find-root` takes the parent vector, not the struct. It makes the
  declarations small and lets `uf-find` and `uf-union` share it.
- `uf-connected-p` wraps the two `uf-find` results in `(the fixnum ...)`,
  a promise that lets the compiler use a single machine comparison.
- `(declaim (inline uf-find-root))` goes *before* the `defun`, not after. An
  inline declamation after the definition is too late for callers that
  were compiled before it.
- The `make-array` initforms in the struct exist only because slot types
  need an initform of the right type; the BOA constructor always provides
  real vectors.
</details>

<details><summary>Part 1: a naive version of <code>src/union-find.lisp</code></summary>

For comparison, the version that Parts 1 and 2 describe, with no rank, no
compression and no declarations. It passes every test except the ones added in Part 3:

```lisp
(in-package :ds-algo)

(defstruct (union-find (:constructor %make-union-find (parent count)))
  "Disjoint sets over the integers 0 to N-1."
  parent
  count)

(defun make-union-find (n)
  "Return a union-find over the elements 0 to N-1, each in a set of its own."
  (check-type n (and fixnum unsigned-byte))
  (let ((parent (make-array n)))
    (dotimes (i n)
      (setf (aref parent i) i))
    (%make-union-find parent n)))

(defun uf-size (uf)
  "Number of elements in UF."
  (length (union-find-parent uf)))

(defun uf-count (uf)
  "Number of disjoint sets in UF."
  (union-find-count uf))

(defun uf-check-element (x uf)
  "Signal a TYPE-ERROR unless X is an element of UF."
  (unless (and (typep x 'fixnum) (< -1 x (uf-size uf)))
    (error 'type-error
           :datum x
           :expected-type `(integer 0 ,(1- (uf-size uf)))))
  x)

(defun uf-find (x uf)
  "Return the representative of the set containing X."
  (uf-check-element x uf)
  (let ((parent (union-find-parent uf)))
    (loop until (= (aref parent x) x)
          do (setf x (aref parent x)))
    x))

(defun uf-union (x y uf)
  "Merge the sets containing X and Y. T if they were different sets."
  (let ((root-x (uf-find x uf))
        (root-y (uf-find y uf)))
    (unless (= root-x root-y)
      (setf (aref (union-find-parent uf) root-x) root-y)
      (decf (union-find-count uf))
      t)))

(defun uf-connected-p (x y uf)
  "True if X and Y are in the same set of UF."
  (= (uf-find x uf) (uf-find y uf)))
```

It is a reference to compare against your own and to profile: it is the
code behind the Part 2 timings.
</details>

<details><summary><code>tests/union-find-tests.lisp</code></summary>

```lisp
;;;; union-find-tests.lisp --- tests for union-find

(in-package :ds-algo/tests)

(def-suite union-find-suite :in all-tests :description "Union-find tests.")
(in-suite union-find-suite)

(defun uf-depth (uf x)
  "Number of parent links between X and its root, without changing UF."
  (let ((parent (ds-algo::union-find-parent uf))
        (depth 0))
    (loop until (= (aref parent x) x)
          do (setf x (aref parent x))
             (incf depth))
    depth))

(defun uf-max-depth (uf)
  "The depth of the deepest element of UF."
  (loop for x below (uf-size uf)
        maximize (uf-depth uf x)))

(test uf-starts-with-every-element-alone
  (let ((uf (make-union-find 5)))
    (is (= 5 (uf-size uf)))
    (is (= 5 (uf-count uf)))
    (dotimes (x 5)
      (is (= x (uf-find x uf))))
    (is (uf-connected-p 3 3 uf))
    (is (not (uf-connected-p 1 2 uf)))))

(test uf-empty-and-single-element
  (let ((empty (make-union-find 0))
        (one (make-union-find 1)))
    (is (= 0 (uf-size empty)))
    (is (= 0 (uf-count empty)))
    (signals type-error (uf-find 0 empty))
    (is (= 1 (uf-count one)))
    (is (= 0 (uf-find 0 one)))
    (is (null (uf-union 0 0 one)))
    (is (= 1 (uf-count one)))))

(test uf-union-reports-whether-it-merged
  (let ((uf (make-union-find 4)))
    (is (eq t (uf-union 0 1 uf)))
    (is (= 3 (uf-count uf)))
    (is (null (uf-union 1 0 uf)))
    (is (null (uf-union 0 1 uf)))
    (is (null (uf-union 2 2 uf)))
    (is (= 3 (uf-count uf)))
    (is (eq t (uf-union 2 3 uf)))
    (is (eq t (uf-union 1 3 uf)))
    (is (= 1 (uf-count uf)))
    (is (null (uf-union 0 3 uf)))))

(test uf-connectivity-is-symmetric-and-transitive
  (let ((uf (make-union-find 6)))
    (uf-union 0 1 uf)
    (uf-union 1 2 uf)
    (uf-union 4 5 uf)
    (is (uf-connected-p 0 2 uf))
    (is (uf-connected-p 2 0 uf))
    (is (uf-connected-p 4 5 uf))
    (is (not (uf-connected-p 0 4 uf)))
    (is (not (uf-connected-p 3 0 uf)))
    (is (= 3 (uf-count uf)))
    (uf-union 2 4 uf)
    (is (uf-connected-p 0 5 uf))
    (is (not (uf-connected-p 3 5 uf)))))

(test uf-find-agrees-with-connected-p
  (let ((uf (make-union-find 6)))
    (uf-union 0 1 uf)
    (uf-union 2 3 uf)
    (uf-union 1 3 uf)
    (dotimes (a 6)
      (dotimes (b 6)
        (is (eq (uf-connected-p a b uf)
                (= (uf-find a uf) (uf-find b uf))))))))

(test uf-connected-p-returns-t-or-nil
  (let ((uf (make-union-find 3)))
    (uf-union 0 1 uf)
    (is (eq t (uf-connected-p 0 1 uf)))
    (is (eq nil (uf-connected-p 0 2 uf)))))

(test uf-rejects-bad-elements
  (let ((uf (make-union-find 3)))
    (signals type-error (uf-find 3 uf))
    (signals type-error (uf-find -1 uf))
    (signals type-error (uf-find :a uf))
    (signals type-error (uf-find 1.5 uf))
    (signals type-error (uf-union 0 3 uf))
    (signals type-error (uf-union 3 0 uf))
    (signals type-error (uf-connected-p 0 99 uf))
    (is (= 3 (uf-count uf)))))

(test make-union-find-rejects-bad-sizes
  (signals type-error (make-union-find -1))
  (signals type-error (make-union-find 2.5))
  (signals type-error (make-union-find "ten")))

(test uf-parent-and-rank-are-fixnum-vectors
  (let ((uf (make-union-find 4)))
    (is (typep (ds-algo::union-find-parent uf) '(simple-array fixnum (*))))
    (is (typep (ds-algo::union-find-rank uf) '(simple-array fixnum (*))))))

(test uf-union-by-rank-keeps-the-bigger-trees-root
  ;; {0, 1} has rank 1. Merging the single element 2 into it, in either
  ;; argument order, must not change the root.
  (dolist (order '((0 2) (2 0)))
    (let ((uf (make-union-find 3)))
      (uf-union 0 1 uf)
      (let ((root (uf-find 0 uf)))
        (uf-union (first order) (second order) uf)
        (is (= root (uf-find 2 uf)))
        (is (= root (uf-find 1 uf)))))))

(test uf-union-by-rank-keeps-trees-shallow
  (let* ((n 1024)
         (uf (make-union-find n)))
    ;; Merge pairs, then pairs of pairs, and so on. Without looking at the
    ;; trees (finds compress them), the depth of a rank-balanced tree is at
    ;; most log2 of its size.
    (loop for step = 1 then (* step 2)
          while (< step n)
          do (loop for i from 0 below n by (* 2 step)
                   do (uf-union i (+ i step) uf)))
    (is (= 1 (uf-count uf)))
    (is (<= (uf-max-depth uf) 10))))

(test uf-find-compresses-paths
  (let ((uf (make-union-find 8)))
    ;; Build trees of depth 3 by merging equal-rank trees.
    (uf-union 0 1 uf)
    (uf-union 2 3 uf)
    (uf-union 4 5 uf)
    (uf-union 6 7 uf)
    (uf-union 0 2 uf)
    (uf-union 4 6 uf)
    (uf-union 0 4 uf)
    ;; Reading depths does not compress (it walks the vector directly).
    (is (>= (uf-max-depth uf) 2))
    ;; Calling uf-find on every element must point each one at the root.
    (dotimes (x 8)
      (uf-find x uf))
    (is (<= (uf-max-depth uf) 1))))

(test uf-long-chains-do-not-overflow-the-stack
  (let* ((n 200000)
         (uf (make-union-find n)))
    (dotimes (i (1- n))
      (uf-union i (1+ i) uf))
    (is (= 1 (uf-count uf)))
    (is (uf-connected-p 0 (1- n) uf))))

(test uf-random-operations-match-a-model
  ;; The model keeps a label per element and relabels on every union:
  ;; slow and obviously correct.
  (let* ((*random-state* (sb-ext:seed-random-state 16))
         (n 60)
         (uf (make-union-find n))
         (label (make-array n)))
    (dotimes (i n)
      (setf (aref label i) i))
    (dotimes (step 400)
      (let ((x (random n))
            (y (random n)))
        (if (< (random 10) 6)
            (let ((was-different (/= (aref label x) (aref label y))))
              (is (eq was-different (uf-union x y uf)))
              (when was-different
                (let ((old (aref label y))
                      (new (aref label x)))
                  (dotimes (i n)
                    (when (= (aref label i) old)
                      (setf (aref label i) new))))))
            (is (eq (= (aref label x) (aref label y))
                    (uf-connected-p x y uf))))))
    (is (= (length (remove-duplicates label)) (uf-count uf)))))
```
</details>

## Next

[Topic 12](topic-12-graph-traversal.md): graph traversal, breadth-first and
depth-first search, built on the stack and queue from Topic 2.

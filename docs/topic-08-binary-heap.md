# Topic 8: Binary heap

A heap is a *priority queue*: you put items in any order and always get
the "best" one back first. It is stored in a plain vector, with no
pointers, using nothing but index arithmetic. That makes it a good place
to learn how Common Lisp lets you describe types to the compiler, and how
that differs from checking types at run time. Topic 13 (shortest paths)
and Topic 16 (the iteration protocol) both build on the heap you write
here, so the names in the table below are fixed.

Read [Topic 7](topic-07-hash-table.md) first if you haven't; this lesson
assumes the project builds and `make test` is green.

## Goals

By the end you will be able to:

- Explain the heap property and navigate a tree stored in an array with
  index arithmetic.
- Write `heap-sift-up` and `heap-sift-down` and say why each runs in O(log n).
- Take an ordering as a function (`predicate`) and a projection (`key`),
  the same convention as CL's `sort`.
- Say what `(declare (type fixnum i))` promises, what `check-type` does
  instead, and when to use each.
- Define a condition with a reader, and test for it with `signals`.
- Use `trace` on an internal function and the inspector on a struct to
  watch an algorithm run.

## What you'll build

All of it in `src/heap.lisp`, exported from `DS-ALGO`:

| Name | Does |
|------|------|
| `heap` | the struct |
| `(make-heap &key (predicate #'<) (key #'identity))` | new, empty heap; the top is the item for which `predicate` is true against all the others, after `key` is applied |
| `(heap-insert item heap)` | add `item`; returns `item` |
| `(heap-pop heap)` | remove and return the top; signals `heap-empty` if empty |
| `(heap-peek heap)` | return the top without removing it; signals `heap-empty` if empty |
| `(heap-size heap)` | number of items |
| `(heap-empty-p heap)` | true if there are none |
| `(heap-to-list heap)` | a **fresh** list in pop order; does not change the heap |
| `(heap-sort vector predicate &key key)` | sort `vector` destructively using a heap, return it |
| `heap-empty` | the condition (a subclass of `error`) |
| `(heap-empty-heap condition)` | reader: the heap that was empty |

## Before you start

```sh
make test   # must be green
```

---

## Concepts

### A tree in an array

A *binary heap* is a binary tree with one rule, the **heap property**:
every item sorts before (or ties with) its children. With the default
predicate `<`, that means every parent is smaller than or equal to its
children, so the smallest item is at the root. Nothing is said about
siblings: a heap is much less ordered than a search tree, and that is why
it is cheap to maintain.

The tree is *complete* (every level full except possibly the last, which
fills left to right), so it fits in a vector with no gaps. Number the
nodes row by row starting at 0:

```
            1                index 0
         /     \
       3         2           indexes 1 and 2
      / \       /
     5   9     8             indexes 3, 4 and 5

vector:  #(1 3 2 5 9 8)
```

For the node at index `i`:

| | index |
|---|---|
| left child | `2i + 1` |
| right child | `2i + 2` |
| parent | `floor((i - 1) / 2)` |

Check the picture: the children of index 1 (the 3) are indexes 3 and 4
(the 5 and the 9); the parent of index 5 (the 8) is index 2 (the 2).

Two operations keep the property true, and each walks one root-to-leaf
path, so each takes O(log n) steps:

- **sift up**: put a new item at the end, then swap it with its parent
  for as long as it belongs above that parent.
- **sift down**: after removing the root, move the last item into its
  place, then swap it with its better child for as long as that child
  belongs above it.

### Four small tools

**`floor` returns two values.** The quotient and the remainder; most of
the time you only want the first, and that is all you get when you use
the call as an argument:

```lisp
(floor 7 2)                 ; => 3, 1
(floor (1- 5) 2)            ; => 2, 0     parent of index 5
(+ 10 (floor 7 2))          ; => 13
(multiple-value-list (floor 7 2))   ; => (3 1)
```

**Vectors with a fill pointer** (from Topic 3) are the heap's storage.
`length` sees only the filled part, `vector-push-extend` grows the vector
when it is full, and `vector-pop` shrinks it:

```lisp
(defvar *v* (make-array 4 :adjustable t :fill-pointer 0))
(vector-push-extend :a *v*)       ; => 0
(vector-push-extend :b *v*)       ; => 1
*v*                               ; => #(:A :B)
(length *v*)                      ; => 2
(vector-pop *v*)                  ; => :B
```

**Functions are values.** The heap stores its ordering as a function
and calls it with `funcall`. The `key` function is applied before every
comparison, exactly like the `:key` argument of CL's `sort`:

```lisp
(funcall #'< 1 2)                       ; => T
(sort (list '(b . 2) '(a . 1)) #'< :key #'cdr)   ; => ((A . 1) (B . 2))
```

**`declare` versus `check-type`.** They look similar and mean different
things. Try both in the REPL (use `twice`, not `double`: `DOUBLE` is
already a symbol in `CL-USER`, so redefining it is an error):

```lisp
(defun twice (n)
  (declare (type fixnum n))
  (* n 2))

(defun twice-checked (n)
  (check-type n fixnum)
  (* n 2))

(twice "a")
;; The value "a" is not of type FIXNUM when binding N

(twice-checked "a")
;; The value of N is "a", which is not of type FIXNUM.
;; restarts: [STORE-VALUE] Supply a new value for N.
```

- `(declare (type ...))` is a **promise to the compiler**. The compiler
  uses it to generate better code, and *may* skip checking it. SBCL does
  check declared types at its default safety setting, which is why you got
  an error above, but the language does not require that, and in Topic 11
  you'll see code compiled with the checks turned off.
- `check-type` is **an ordinary run-time test** that you wrote on purpose,
  guaranteed to run, with a `store-value` restart that lets someone
  supply a corrected value from the debugger.

A rule of thumb: use `check-type` (or explicit errors) at the edge of
your library, where the caller is a human who may be wrong; use
`declare` inside, on values your own code already guarantees. Part 5
applies it.

### Struct slot types

`defstruct` slots can be typed too: `(predicate #'< :type function)`.
SBCL checks the type when the constructor runs. If you write
`(make-heap :predicate 5)` literally, the compiler even warns you at
compile time: *Constant 5 conflicts with its asserted type FUNCTION*.

---

## Setup

1. Create `src/heap.lisp`:

   ```lisp
   ;;;; heap.lisp --- an array-backed binary heap

   (in-package :ds-algo)
   ```

2. Create `tests/heap-tests.lisp`:

   ```lisp
   ;;;; heap-tests.lisp --- tests for the binary heap

   (in-package :ds-algo/tests)

   (def-suite heap-suite :in all-tests :description "Binary heap tests.")
   (in-suite heap-suite)
   ```

3. In `ds-algo.asd`, add `(:file "heap")` after the last component of the
   `ds-algo` system, and `(:file "heap-tests")` after the last component of
   `ds-algo/tests`. (If you did every earlier topic, those are `"hashmap"`
   and `"hashmap-tests"`.) Order matters: Topic 13's code will depend on
   the heap being loaded first.

4. **Export first.** Add this group to the `:export` list in
   `src/package.lisp`, after the previous topic's group, and `C-c C-c` the
   `defpackage`:

   ```lisp
      ;; heap
      #:heap
      #:make-heap
      #:heap-insert
      #:heap-pop
      #:heap-peek
      #:heap-size
      #:heap-empty-p
      #:heap-to-list
      #:heap-sort
      #:heap-empty
      #:heap-empty-heap
   ```

5. `,load-system` RET `ds-algo/tests` RET (or `,reload-system` if it is
   already loaded) to pick up the new files.

The solutions section lists the final version of each file.

---

## Part 1: An empty heap, and the condition

Start with what happens when there is nothing there. Popping an empty
heap must not return `NIL` (the heap may legitimately hold `NIL`), so it
signals a condition of its own, like the stack and queue did in Topic 2.

**Tests first.** In `tests/heap-tests.lisp`:

```lisp
(test heap-starts-empty
  (let ((h (make-heap)))
    (is (heap-empty-p h))
    (is (= 0 (heap-size h)))
    (is (null (heap-to-list h)))
    (signals heap-empty (heap-pop h))
    (signals heap-empty (heap-peek h))))

(test heap-empty-condition-names-the-heap
  (let* ((h (make-heap))
         (c (handler-case (heap-pop h)
              (heap-empty (c) c))))
    (is (eq h (heap-empty-heap c)))
    (is (plusp (length (princ-to-string c))))))
```

The second test checks the `:report`: printing the condition must produce
some text. `C-c C-c` both, and run `(run! 'heap-suite)`. Everything fails
with an undefined function or an undefined condition type.

**Now implement**, in `src/heap.lisp`:

1. `define-condition` `heap-empty`, a subclass of `error`, with a slot
   `heap` (initarg `:heap`, reader `heap-empty-heap`), a `:report`, and a
   `:documentation` string.
2. The struct `heap` with a BOA constructor: `(:constructor make-heap
   (&key (predicate #'<) (key #'identity)))`. Three slots: `data` (an
   adjustable vector with a fill pointer; give it an initial size of 16),
   `predicate` and `key`, the last two typed `function`. Give the struct a
   docstring.
3. `heap-size` and `heap-empty-p` (with docstrings).
4. `heap-peek` and `heap-pop` that, for now, only know how to signal
   `heap-empty`. Use `(error 'heap-empty :heap heap)`.
5. `heap-to-list` can wait: for an empty heap you can return `NIL` for
   the moment. You will replace it in Part 4.

**Checkpoint:** both tests pass.

---

## Part 2: Insert and peek (sift up)

**Tests first.** Add a helper and four tests. The helper builds a heap
from a list, and `heap-drain` (used later) empties one into a list:

```lisp
(defun heap-of (items &rest options)
  "A heap built from ITEMS by repeated insertion."
  (let ((h (apply #'make-heap options)))
    (dolist (x items h)
      (heap-insert x h))))

(defun heap-drain (heap)
  "Pop everything off HEAP, returning the items in pop order."
  (loop until (heap-empty-p heap)
        collect (heap-pop heap)))

(test heap-insert-returns-the-item
  (is (eql 7 (heap-insert 7 (make-heap)))))

(test heap-peek-sees-the-smallest
  (let ((h (heap-of '(5 3 8 1 9 2 7))))
    (is (= 7 (heap-size h)))
    (is (= 1 (heap-peek h)))))

(test heap-peek-does-not-remove
  (let ((h (heap-of '(2 1))))
    (is (= 1 (heap-peek h)))
    (is (= 1 (heap-peek h)))
    (is (= 2 (heap-size h)))))

(test heap-predicate-and-key
  (is (= 9 (heap-peek (heap-of '(5 3 8 1 9 2 7) :predicate #'>))))
  (is (equal '(a . 1)
             (heap-peek (heap-of '((c . 3) (a . 1) (b . 2)) :key #'cdr))))
  (is (equal "apple"
             (heap-peek (heap-of '("pear" "apple" "fig") :predicate #'string<)))))
```

`heap-of` and `heap-drain` are ordinary functions in the test package, not
tests, and nothing outside the test files can see them. The test package
uses `DS-ALGO`, so give helpers names that no exported symbol already has;
otherwise your `defun` would redefine the library's function.

**Now implement** `heap-insert`, with two helpers:

- `heap-before-p`: takes the heap and two items, applies the heap's `key`
  to each, and calls the heap's `predicate` on the results. Every
  comparison in the heap goes through it, so `predicate` and `key` are
  honored in exactly one place.
- `heap-sift-up`: takes the heap and an index. While the index is above 0 and
  the item at the index belongs before its parent, swap them (`rotatef`
  with two `aref` places) and continue from the parent's index.

`heap-insert` pushes the item on the end with `vector-push-extend`, sifts
up from the last index, and returns the item. Change `heap-peek` to return
the item at index 0 when the heap is not empty.

**Debugging note.** In `heap-sift-up`, "belongs before its parent" is
`(heap-before-p heap child parent)`, with the arguments in that order.
If you swap them, a default heap quietly becomes a *max*-heap, and
`heap-peek-sees-the-smallest` fails.

**Checkpoint:** all the Part 2 tests pass. At the REPL, switch to the
library package (`,in-package` RET `ds-algo` RET) and try:

```lisp
(defvar *h* (make-heap))
(dolist (x '(5 3 8 1 9 2)) (heap-insert x *h*))
*h*
;; => #S(HEAP :DATA #(1 3 2 5 9 8) :PREDICATE #<FUNCTION <> :KEY #<FUNCTION IDENTITY>)
```

The vector is the one in the picture from the Concepts section. It is not
sorted, but every parent is smaller than its children.

---

## Part 3: Pop (sift down)

**Tests first.**

```lisp
(test heap-one-element
  (let ((h (heap-of '(42))))
    (is (= 42 (heap-pop h)))
    (is (heap-empty-p h))))

(test heap-pops-smallest-first
  (let ((h (heap-of '(5 3 8 1 9 2 7))))
    (is (equal '(1 2 3 5 7 8 9) (heap-drain h)))
    (is (heap-empty-p h))))

(test heap-keeps-duplicates
  (is (equal '(1 1 2 2 3 3) (heap-drain (heap-of '(3 1 3 1 2 2))))))

(test heap-grows-past-its-initial-capacity
  (let ((h (heap-of (loop for i from 1000 above 0 collect i))))
    (is (= 1000 (heap-size h)))
    (is (equal (loop for i from 1 to 1000 collect i) (heap-drain h)))))
```

Then the randomized test, which is the one that finds real bugs. It
inserts and pops at random and compares every pop with a plain list used as
a model:

```lisp
(test heap-random-mix-of-inserts-and-pops-matches-a-model
  (let ((*random-state* (sb-ext:seed-random-state 9))
        (h (make-heap))
        (model '()))
    (dotimes (step 500)
      (if (and model (< (random 10) 4))
          (let ((expected (reduce #'min model)))
            (is (= expected (heap-pop h)))
            (setf model (remove expected model :count 1)))
          (let ((x (random 50)))
            (heap-insert x h)
            (push x model))))
    (is (= (length model) (heap-size h)))))
```

`(sb-ext:seed-random-state 9)` creates a random state from a fixed seed,
so the run is the same every time and a failure can be reproduced. The
`:count 1` removes only one copy of a duplicate.

**Now implement.** The two helper indexes and `heap-sift-down`:

- `heap-left-index` and `heap-right-index` (and `heap-parent-index` if you want it in
  `heap-sift-up`) turn the table from the Concepts section into code.
- `heap-sift-down`: loop. Starting at the given index, find which of {the
  item, its left child, its right child} belongs first, considering only
  children whose index is below `(length data)`. If the item itself is
  best, stop. Otherwise swap with the better child and continue from the
  child's index.
- `heap-pop`: take the item at index 0 as the result; `vector-pop` the
  last item; if anything remains, put that last item at index 0 and
  `heap-sift-down` from 0; return the saved top. The order of those steps
  matters for a heap of one item, which is what `heap-one-element` is
  for.

**Checkpoint:** `(run! 'heap-suite)` passes, including the random test.

---

## Part 4: `heap-to-list` and `heap-sort`

**Tests first.**

```lisp
(test heap-to-list-is-pop-order-and-non-destructive
  (let ((h (heap-of '(4 2 6 1 3))))
    (is (equal '(1 2 3 4 6) (heap-to-list h)))
    (is (= 5 (heap-size h)))
    (is (= 1 (heap-peek h)))
    (is (equal '(1 2 3 4 6) (heap-to-list h)))))

(test heap-to-list-returns-a-fresh-list
  (let ((h (heap-of '(2 1))))
    (setf (first (heap-to-list h)) :changed)
    (is (equal '(1 2) (heap-to-list h)))))

(test heap-sort-matches-cl-sort
  (let ((*random-state* (sb-ext:seed-random-state 10)))
    (dotimes (trial 50)
      (let* ((v (coerce (loop repeat (random 40) collect (random 100)) 'vector))
             (expected (sort (copy-seq v) #'<))
             (result (heap-sort v #'<)))
        (is (eq v result))
        (is (equalp expected result))))))

(test heap-sort-edge-cases
  (is (equalp #() (heap-sort (vector) #'<)))
  (is (equalp #(1) (heap-sort (vector 1) #'<)))
  (is (equalp #(3 2 1) (heap-sort (vector 1 2 3) #'>)))
  (is (equalp #(2 2 2) (heap-sort (vector 2 2 2) #'<))))

(test heap-sort-with-key
  (let* ((v (vector '(b . 2) '(c . 3) '(a . 1)))
         (result (heap-sort v #'< :key #'cdr)))
    (is (equal '(a b c) (map 'list #'car result)))))
```

Notice what the `heap-sort` tests *don't* check: that equal items keep
their original order. A heap is not a stable sort. Compare Topic 4, where
insertion sort was stable, and the `with-key` test above, which only has
distinct keys on purpose.

**Now implement:**

- `heap-to-list` must not change the heap, but popping does. So: make a
  second heap with the same `predicate` and `key`, copy the first heap's
  items into it (the vector order is already a valid heap, so copying it
  element by element is enough), and pop that one until it is empty.
  Replace the placeholder from Part 1.
- `heap-sort`: take `vector`, `predicate`, and `&key` `key` defaulting to
  `#'identity`. Build a heap with that predicate and key, insert every
  item, pop them back into the vector from index 0 up, and return the
  vector. That uses O(n) extra space; "Going further" removes it.

**Checkpoint:** the whole suite is green.

---

## Part 5: Declarations

Everything works. Now describe the types you were assuming all along.

1. In `heap-sift-up`, `heap-sift-down`, `heap-parent-index`, `heap-left-index` and
   `heap-right-index`, add `(declare (type fixnum ...))` for each index
   argument. These functions only ever get indexes your own code
   computed, so a declaration is right here and a run-time check would be
   noise.
2. Put `(declaim (inline heap-parent-index heap-left-index heap-right-index))` before
   the three one-line index functions. It asks the compiler to paste
   their bodies into the callers instead of calling them.
3. Recompile the file with `C-c C-k` and run the suite. Nothing about
   the behavior changes.
4. See what the declaration does. In the REPL, in the `DS-ALGO` package:

   ```lisp
   (heap-sift-up (make-heap) 'a)
   ;; The value A is not of type FIXNUM when binding INDEX
   ```

   Press `a` to abort.
5. Decide where `check-type` belongs. The public entry points with a
   human on the other side are `make-heap`, `heap-insert` and `heap-sort`.
   `make-heap` already has its slot types checked by `defstruct`.
   `heap-sort` already fails with a `type-error` on a non-vector because
   `across` demands a vector. So the library gets its boundary checking
   for free here, and you should not add `check-type` calls that
   duplicate it. Try `(heap-sort 42 #'<)`: the message says `42` is not
   of type `VECTOR`.

   When a check *is* missing at a boundary, the choice looks like this
   (`nth-smallest` is a made-up function, just for contrast):

   ```lisp
   (defun nth-smallest (n heap)
     (check-type n (integer 0 *))     ; user input: check it, offer a restart
     ...)

   (defun heap-sift-up (heap index)
     (declare (type fixnum index))    ; our own value: just tell the compiler
     ...)
   ```

**Checkpoint:** `make test` passes, and you can explain why `heap-sift-up` has
a `declare` and a public function would have a `check-type`.

---

## Part 6: Watch it work (SLIME tip)

You don't need the debugger for this one; `trace` and the inspector show
what the algorithm is doing.

1. At the REPL, in the `DS-ALGO` package, build a heap:

   ```lisp
   (defvar *h* (make-heap))
   (dolist (x '(5 3 8 1 9 2)) (heap-insert x *h*))
   ```

2. `C-c I` and enter `*h*`. Open the `data` slot with `RET`: you see the
   vector `#(1 3 2 5 9 8)` and its fill pointer. `q` closes it.
3. Put the cursor on `heap-sift-down` in `src/heap.lisp` and press `C-c C-t`
   (or type `(trace heap-sift-down)`). Now pop:

   ```lisp
   (heap-pop *h*)
   ```

   The REPL prints the call to `HEAP-SIFT-DOWN` with the heap *as it is when
   the call starts* (the last item has already been moved to index 0) and
   the starting index, then `HEAP-SIFT-DOWN returned NIL`:

   ```
     0: (DS-ALGO::HEAP-SIFT-DOWN
         #S(DS-ALGO:HEAP
            :DATA #(8 3 2 5 9)
            :PREDICATE #<FUNCTION <>
            :KEY #<FUNCTION IDENTITY>)
         0)
     0: HEAP-SIFT-DOWN returned NIL
   ```

   The 8 is out of place at the root; sifting it down is the whole job.
   `*h*` afterwards holds `#(2 3 8 5 9)`.
4. Trace `heap-sift-up` too, and insert something. You will see calls to
   `HEAP-SIFT-UP` but none to `HEAP-PARENT-INDEX`, even though `heap-sift-up` uses it.
   That is the `inline` declaration from Part 5: there is no call left to
   trace. This is also why you sometimes can't trace a function in
   optimized code. `C-c C-t` again on each name to turn tracing off.

---

## Going further

- **`heapify`**: build a heap from a vector in O(n) rather than n inserts
  at O(log n) each, by sifting down every non-leaf item, from the last
  parent back to index 0. Time it against repeated insertion on a
  million items with `time`.
- **In-place heap sort**: a real heapsort uses O(1) extra space. Build a
  heap *inside* the vector with the opposite predicate, repeatedly swap
  the top with the last unsorted item, shrink the heap by one, and
  sift down. You will need `heap-sift-down` to take an explicit size instead
  of `(length data)`.
- **`heap-merge`**: combine two heaps.
- **Decrease-key**: Topic 13 uses "lazy deletion" (insert a second entry
  instead of changing the first) because the heap above can't find an
  item by value. What would it take to support `heap-update`? (Hint: a
  hash table from item to index, kept up to date by every swap.)
- **A 4-ary heap**: children `4i + 1` to `4i + 4`. Fewer levels, more
  comparisons per level. Is it faster? Measure.

## Definition of done

- [ ] Every name in the table is exported, has a docstring, and has tests.
- [ ] Tests cover an empty heap, one item, many items, duplicates, a
      custom `predicate`, a custom `key`, and both `signals heap-empty`
      cases.
- [ ] At least one randomized test compares the heap with `sort` or a
      simple model.
- [ ] `heap-to-list` leaves the heap unchanged and returns a fresh list.
- [ ] The index helpers declare `fixnum`.
- [ ] `(:file "heap")` and `(:file "heap-tests")` are in `ds-algo.asd`.
- [ ] No `trace` left on, no scratch tests left in the test file.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Add after the previous topic's group:

```lisp
   ;; heap
   #:heap
   #:make-heap
   #:heap-insert
   #:heap-pop
   #:heap-peek
   #:heap-size
   #:heap-empty-p
   #:heap-to-list
   #:heap-sort
   #:heap-empty
   #:heap-empty-heap
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

```lisp
;; in the "ds-algo" system's :components
(:file "heap")

;; in the "ds-algo/tests" system's :components
(:file "heap-tests")
```
</details>

<details><summary><code>src/heap.lisp</code></summary>

```lisp
;;;; heap.lisp --- an array-backed binary heap

(in-package :ds-algo)

(define-condition heap-empty (error)
  ((heap :initarg :heap :reader heap-empty-heap))
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "The heap is empty.")))
  (:documentation "Signalled when popping or peeking at an empty heap."))

(defstruct (heap (:constructor make-heap (&key (predicate #'<)
                                            (key #'identity))))
  "A binary heap. The item for which PREDICATE holds against all the others
(after applying KEY) is at the top."
  (data (make-array 16 :adjustable t :fill-pointer 0)
   :type (and vector (not simple-array)))
  (predicate #'< :type function)
  (key #'identity :type function))

(declaim (inline heap-parent-index heap-left-index heap-right-index))
(defun heap-parent-index (i)
  (declare (type fixnum i))
  (floor (1- i) 2))

(defun heap-left-index (i)
  (declare (type fixnum i))
  (+ (* 2 i) 1))

(defun heap-right-index (i)
  (declare (type fixnum i))
  (+ (* 2 i) 2))

(defun heap-before-p (heap a b)
  "True if item A belongs above item B in HEAP."
  (funcall (heap-predicate heap)
           (funcall (heap-key heap) a)
           (funcall (heap-key heap) b)))

(defun heap-sift-up (heap index)
  "Move the item at INDEX up until its parent no longer belongs below it."
  (declare (type fixnum index))
  (let ((data (heap-data heap)))
    (loop while (> index 0)
          do (let ((parent (heap-parent-index index)))
               (if (heap-before-p heap (aref data index) (aref data parent))
                   (progn (rotatef (aref data index) (aref data parent))
                          (setf index parent))
                   (return))))))

(defun heap-sift-down (heap index)
  "Move the item at INDEX down until neither child belongs above it."
  (declare (type fixnum index))
  (let* ((data (heap-data heap))
         (size (length data)))
    (loop
      (let ((best index)
            (left (heap-left-index index))
            (right (heap-right-index index)))
        (when (and (< left size)
                   (heap-before-p heap (aref data left) (aref data best)))
          (setf best left))
        (when (and (< right size)
                   (heap-before-p heap (aref data right) (aref data best)))
          (setf best right))
        (when (= best index)
          (return))
        (rotatef (aref data index) (aref data best))
        (setf index best)))))

(defun heap-size (heap)
  "Number of items in HEAP."
  (length (heap-data heap)))

(defun heap-empty-p (heap)
  "True if HEAP holds no items."
  (zerop (heap-size heap)))

(defun heap-insert (item heap)
  "Add ITEM to HEAP. Returns ITEM."
  (vector-push-extend item (heap-data heap))
  (heap-sift-up heap (1- (heap-size heap)))
  item)

(defun heap-peek (heap)
  "Return the top item of HEAP without removing it.
Signals HEAP-EMPTY if HEAP is empty."
  (when (heap-empty-p heap)
    (error 'heap-empty :heap heap))
  (aref (heap-data heap) 0))

(defun heap-pop (heap)
  "Remove and return the top item of HEAP.
Signals HEAP-EMPTY if HEAP is empty."
  (when (heap-empty-p heap)
    (error 'heap-empty :heap heap))
  (let* ((data (heap-data heap))
         (top (aref data 0))
         (tail (vector-pop data)))
    (when (plusp (length data))
      (setf (aref data 0) tail)
      (heap-sift-down heap 0))
    top))

(defun heap-to-list (heap)
  "Return a fresh list of the items of HEAP in pop order.
HEAP itself is not changed."
  (let ((copy (make-heap :predicate (heap-predicate heap)
                         :key (heap-key heap))))
    (loop for item across (heap-data heap)
          do (vector-push-extend item (heap-data copy)))
    (loop until (heap-empty-p copy)
          collect (heap-pop copy))))

(defun heap-sort (vector predicate &key (key #'identity))
  "Sort VECTOR destructively by PREDICATE on KEY, using a heap, and return it.
Not stable."
  (let ((heap (make-heap :predicate predicate :key key)))
    (loop for item across vector
          do (heap-insert item heap))
    (loop for i from 0 below (length vector)
          do (setf (aref vector i) (heap-pop heap)))
    vector))
```

Notes:

- `heap-before-p` is the only place `predicate` and `key` are used. Every
  other function asks it.
- `heap-sift-down` picks the best of three candidates by comparing the
  current best against each child in turn. Testing `(< left size)` before
  `aref` is what keeps it from reading past the fill pointer.
- `heap-pop` takes the last item with `vector-pop` *before* it checks
  whether anything is left. When the heap had one item, `vector-pop`
  empties it and there is nothing to put at index 0.
- `heap-sort` is not stable and uses O(n) extra space; see "Going further".
</details>

<details><summary><code>tests/heap-tests.lisp</code></summary>

```lisp
;;;; heap-tests.lisp --- tests for the binary heap

(in-package :ds-algo/tests)

(def-suite heap-suite :in all-tests :description "Binary heap tests.")
(in-suite heap-suite)

(defun heap-of (items &rest options)
  "A heap built from ITEMS by repeated insertion."
  (let ((h (apply #'make-heap options)))
    (dolist (x items h)
      (heap-insert x h))))

(defun heap-drain (heap)
  "Pop everything off HEAP, returning the items in pop order."
  (loop until (heap-empty-p heap)
        collect (heap-pop heap)))

(test heap-starts-empty
  (let ((h (make-heap)))
    (is (heap-empty-p h))
    (is (= 0 (heap-size h)))
    (is (null (heap-to-list h)))
    (signals heap-empty (heap-pop h))
    (signals heap-empty (heap-peek h))))

(test heap-empty-condition-names-the-heap
  (let ((h (make-heap)))
    (let ((c (handler-case (heap-pop h)
               (heap-empty (c) c))))
      (is (eq h (heap-empty-heap c)))
      (is (plusp (length (princ-to-string c)))))))

(test heap-insert-returns-the-item
  (is (eql 7 (heap-insert 7 (make-heap)))))

(test heap-one-element
  (let ((h (heap-of '(42))))
    (is (= 1 (heap-size h)))
    (is (= 42 (heap-peek h)))
    (is (= 42 (heap-pop h)))
    (is (heap-empty-p h))))

(test heap-pops-smallest-first
  (let ((h (heap-of '(5 3 8 1 9 2 7))))
    (is (= 7 (heap-size h)))
    (is (= 1 (heap-peek h)))
    (is (equal '(1 2 3 5 7 8 9) (heap-drain h)))
    (is (heap-empty-p h))))

(test heap-peek-does-not-remove
  (let ((h (heap-of '(2 1))))
    (is (= 1 (heap-peek h)))
    (is (= 1 (heap-peek h)))
    (is (= 2 (heap-size h)))))

(test heap-keeps-duplicates
  (let ((h (heap-of '(3 1 3 1 2 2))))
    (is (equal '(1 1 2 2 3 3) (heap-drain h)))))

(test heap-predicate-makes-a-max-heap
  (let ((h (heap-of '(5 3 8 1 9 2 7) :predicate #'>)))
    (is (= 9 (heap-peek h)))
    (is (equal '(9 8 7 5 3 2 1) (heap-drain h)))))

(test heap-key-orders-by-projection
  (let ((h (heap-of '((c . 3) (a . 1) (b . 2)) :key #'cdr)))
    (is (equal '((a . 1) (b . 2) (c . 3)) (heap-drain h)))))

(test heap-works-on-strings
  (let ((h (heap-of '("pear" "apple" "fig") :predicate #'string<)))
    (is (equal '("apple" "fig" "pear") (heap-drain h)))))

(test heap-to-list-is-pop-order-and-non-destructive
  (let ((h (heap-of '(4 2 6 1 3))))
    (is (equal '(1 2 3 4 6) (heap-to-list h)))
    (is (= 5 (heap-size h)))
    (is (= 1 (heap-peek h)))
    (is (equal '(1 2 3 4 6) (heap-to-list h)))))

(test heap-to-list-returns-a-fresh-list
  (let ((h (heap-of '(2 1))))
    (setf (first (heap-to-list h)) :changed)
    (is (equal '(1 2) (heap-to-list h)))))

(test heap-grows-past-its-initial-capacity
  (let ((h (heap-of (loop for i from 1000 above 0 collect i))))
    (is (= 1000 (heap-size h)))
    (is (equal (loop for i from 1 to 1000 collect i) (heap-drain h)))))

(test heap-random-inserts-match-sort
  (let ((*random-state* (sb-ext:seed-random-state 8)))
    (dotimes (trial 50)
      (let* ((items (loop repeat (random 60) collect (random 20)))
             (h (heap-of items)))
        (is (equal (sort (copy-list items) #'<) (heap-drain h)))))))

(test heap-random-mix-of-inserts-and-pops-matches-a-model
  (let ((*random-state* (sb-ext:seed-random-state 9))
        (h (make-heap))
        (model '()))
    (dotimes (step 500)
      (if (and model (< (random 10) 4))
          (let ((expected (reduce #'min model)))
            (is (= expected (heap-pop h)))
            (setf model (remove expected model :count 1)))
          (let ((x (random 50)))
            (heap-insert x h)
            (push x model))))
    (is (= (length model) (heap-size h)))))

(test heap-sort-matches-cl-sort
  (let ((*random-state* (sb-ext:seed-random-state 10)))
    (dotimes (trial 50)
      (let* ((v (coerce (loop repeat (random 40) collect (random 100)) 'vector))
             (expected (sort (copy-seq v) #'<))
             (result (heap-sort v #'<)))
        (is (eq v result))
        (is (equalp expected result))))))

(test heap-sort-edge-cases
  (is (equalp #() (heap-sort (vector) #'<)))
  (is (equalp #(1) (heap-sort (vector 1) #'<)))
  (is (equalp #(3 2 1) (heap-sort (vector 1 2 3) #'>)))
  (is (equalp #(2 2 2) (heap-sort (vector 2 2 2) #'<))))

(test heap-sort-with-key
  (let* ((v (vector '(b . 2) '(c . 3) '(a . 1)))
         (result (heap-sort v #'< :key #'cdr)))
    (is (equal '(a b c) (map 'list #'car result)))))
```
</details>

## Next

[Topic 9](topic-09-search-trees.md): binary search trees, then AVL trees,
with CLOS method combination.

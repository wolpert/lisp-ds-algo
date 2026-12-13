# Topic 3: Dynamic array

An array in Lisp has a size fixed when you create it. A *dynamic array*
looks like it can grow without limit: you keep pushing, and it keeps
accepting. The trick is a fixed-size vector with spare room, and a
promise to move to a bigger one when the room runs out. Common Lisp
already has this built in (adjustable arrays with fill pointers), and
you'll use it at the end. First you'll build it by hand, so you know what
is happening underneath, and why pushing is cheap even though growing is
expensive.

Read the [introduction](introduction.md) first if you haven't, and finish
the earlier topics. [Topic 2](topic-02-stack-and-queue.md) is the one this
lesson leans on most (conditions, `setf` functions, structure options).
`make test` must be green before you start.

## Goals

By the end you will be able to:

- Build a growable array on a `simple-vector` with `make-array`, `svref`
  and `replace`.
- Explain, with numbers, why doubling the capacity makes `push` O(1)
  *amortized*, and show what happens if you grow by one instead.
- Keep a data structure's invariants (what the array holds, what the spare
  room holds) in mind while writing every operation.
- Signal a condition that carries data (an index and a length).
- Use `check-type` and see how it differs from a condition of your own.
- Explain what `adjustable`, `fill-pointer`, `vector-push-extend` and
  `adjust-array` do, and test your array against them.
- Use the inspector and `trace` to watch a structure change.

**What you'll build** (all in `src/dynamic-array.lisp`):

| Name | Does |
|------|------|
| `dynarray` (structure) | the growable array |
| `(make-dynarray &key (capacity 4))` | an empty one with room for `capacity` items |
| `(dynarray-push item da)` | add at the end, growing if needed; returns the index of `item` |
| `(dynarray-pop da)` | remove and return the last item; signals `dynarray-empty` |
| `(dynarray-ref da index)` | read; signals `dynarray-index-error` for a bad index |
| `(setf (dynarray-ref da index) item)` | replace; same error for a bad index |
| `(dynarray-length da)` | number of items stored |
| `(dynarray-capacity da)` | number of items it can hold before it must grow |
| `(dynarray-to-list da)` | fresh list, index order |
| `dynarray-empty`, `(dynarray-empty-dynarray condition)` | the pop-on-empty condition and its reader |
| `dynarray-index-error`, `dynarray-index-error-index`, `dynarray-index-error-length` | the bad-index condition and its readers |

Note the argument order: `(dynarray-ref da index)` puts the array first
(like `aref` and `elt`), while `dynarray-push`
puts the container last, as `stack-push` and `enqueue` do. Mutating
operations that *add* an item take the item first; accessors take the
container first.

## Before you start

```sh
make test     # every check should pass
```

---

## Concepts

### Vectors, `svref`, and `make-array`

A *vector* is a one-dimensional array. The most basic kind is a
`simple-vector`: a fixed-length array that can hold anything, and can't be
resized.

```lisp
(make-array 4 :initial-element nil)     ; => #(NIL NIL NIL NIL)
(type-of (make-array 4))                ; => (SIMPLE-VECTOR 4)

(let ((v (make-array 4 :initial-element 0)))
  (setf (svref v 0) :a)
  (svref v 0))                          ; => :A
```

`svref` is `aref` specialized to simple vectors: faster and clearer about
what you expect. Always give `:initial-element`: without it, the standard
says the contents are undefined (SBCL happens to fill with `0`, and
`(make-array 4)` prints `#(0 0 0 0)`).

Reading past the end is an error, not a silent wrong answer:

```lisp
(svref (make-array 3 :initial-element 7) 3)
;; Invalid index 3 for (SIMPLE-VECTOR 3), should be a non-negative integer below 3.
```

### `replace`

`(replace target source)` copies the elements of `source` into the front
of `target`, destructively, and returns `target`:

```lisp
(let ((new (make-array 6 :initial-element nil))
      (old (vector 1 2 3)))
  (replace new old)
  new)                                   ; => #(1 2 3 NIL NIL NIL)
```

If `source` is longer, it stops when `target` is full:
`(replace (make-array 2 :initial-element nil) (vector 1 2 3))` gives
`#(1 2)`. That's all the copying you need to grow.

### Capacity and length

Two numbers describe a dynamic array and they are not the same:

- **length**: how many items it holds. What the user sees.
- **capacity**: how many slots the underlying vector has. What the
  implementation uses.

```
 data:    [ a | b | c | _ | _ | _ | _ | _ ]
            0   1   2   3                       capacity = 8
            \_______/                           length   = 3
```

Slots from `length` on are spare. They exist but aren't part of the
array: a correct `dynarray-ref` must not look at them.

### Amortized cost

Pushing into spare room is one write. Pushing into a full array allocates
a bigger vector and copies everything: n writes. If it grows by one slot,
*every* push is a copy and N pushes cost about N²/2 steps. If it doubles,
the copies happen at sizes 4, 8, 16, 32, ... and their total is less than
twice the final size, so N pushes cost O(N) all told: O(1) per push on
average. That's what *amortized* means: expensive operations are rare
enough to be paid for by the cheap ones.

You'll measure both in Part 6.

### `check-type`

`(check-type place type)` signals a `type-error` if the value in `place`
isn't of that type, and offers a `store-value` restart so someone can
supply a different value:

```lisp
(defun half (n)
  (check-type n integer)
  (/ n 2))
```

It's a good fit for *argument validation* that really is a type
question. Your own conditions are better when callers need to react to
the situation (an empty stack, a bad index) rather than to a wrong type.

### Lisp's own growable arrays

Common Lisp's version is a vector made with `:adjustable t` and a
`:fill-pointer`: the fill pointer plays the role of your `length`, and
the array's total size plays the role of `capacity`.

```lisp
(let ((v (make-array 3 :adjustable t :fill-pointer 0)))
  (list (vector-push 'a v)              ; => 0, the index it went to
        (vector-push 'b v)              ; => 1
        v                               ; => #(A B)
        (length v)                      ; => 2       the fill pointer
        (array-total-size v)))          ; => 3       the capacity

(let ((v (make-array 2 :adjustable t :fill-pointer 0)))
  (vector-push 'a v)
  (vector-push 'b v)
  (list (vector-push 'c v) v))          ; => (NIL #(A B))    full: it refuses

(let ((v (make-array 2 :adjustable t :fill-pointer 0)))
  (list (vector-push-extend 'a v)
        (vector-push-extend 'b v)
        (vector-push-extend 'c v)       ; grows the array to make room
        v
        (array-total-size v)))          ; => (0 1 2 #(A B C) 4)
```

- `vector-push` adds at the fill pointer and returns the index, or `NIL`
  if there's no room.
- `vector-push-extend` does the same but grows the array when full: your
  `dynarray-push`.
- `vector-pop` removes the last item (and signals an error on an empty
  array).
- `adjust-array` resizes an array. On an array that's `:adjustable` it
  changes the array in place.

Two differences you'll care about:

1. These vectors are not `simple-vector`s: `(simple-vector-p v)` is `NIL`,
   so `svref` doesn't work on them and `aref` has to dispatch. That's the
   price of being adjustable.
2. `aref` ignores the fill pointer. With `(make-array 3 :adjustable t
   :fill-pointer 0)`, `(aref v 0)` happily returns `0`: the slot exists,
   it just isn't "in" the vector. Your `dynarray-ref` will refuse.

How much it grows by is up to the implementation. In SBCL, starting from
a capacity of 4, `vector-push-extend` takes the total size through 8, 16
and 32: doubling, like yours.

---

## Setup

1. Create `src/dynamic-array.lisp` with just:

   ```lisp
   ;;;; dynamic-array.lisp --- a growable array on top of a fixed-size vector

   (in-package :ds-algo)
   ```

2. Create `tests/dynamic-array-tests.lisp` with:

   ```lisp
   ;;;; dynamic-array-tests.lisp --- tests for the dynamic array

   (in-package :ds-algo/tests)

   (def-suite dynarray-suite :in all-tests :description "Dynamic array tests.")
   (in-suite dynarray-suite)

   ;;; A helper: a dynarray holding the given items, pushed in order.
   (defun dynarray-of (&rest items)
     (let ((da (make-dynarray)))
       (dolist (x items da)
         (dynarray-push x da))))
   ```

   (`dynarray-of` returns `da` as the *result form* of the `dolist`, which
   is the third element of its header.)

3. In `ds-algo.asd`, add `(:file "dynamic-array")` after `"queue"` in
   `ds-algo`, and `(:file "dynamic-array-tests")` after `"queue-tests"` in
   `ds-algo/tests`.

4. Exports go in a new `;; dynamic array` group at the end of the
   `:export` list. Add them as you reach each one (export first, then use).

---

## Part 1: The structure, its conditions, and the constructor

An empty dynarray has a length of 0 and a capacity you choose (default 4).

### Tests first

```lisp
(test new-dynarray-is-empty
  (let ((da (make-dynarray)))
    (is (= 0 (dynarray-length da)))
    (is (= 4 (dynarray-capacity da)))
    (is (null (dynarray-to-list da)))))

(test make-dynarray-capacity
  (is (= 10 (dynarray-capacity (make-dynarray :capacity 10))))
  (is (= 1 (dynarray-capacity (make-dynarray :capacity 1))))
  (is (= 0 (dynarray-capacity (make-dynarray :capacity 0)))))

(test make-dynarray-rejects-bad-capacity
  (signals type-error (make-dynarray :capacity -1))
  (signals type-error (make-dynarray :capacity 2.5))
  (signals type-error (make-dynarray :capacity "big")))
```

Note `(make-dynarray :capacity 0)` is allowed: an empty vector is a
perfectly good starting point, provided growth copes with it. (A bug
waiting for you in Part 2.)

Also write tests for the two conditions now, from these requirements:

- `dynarray-empty` and `dynarray-index-error` are both subtypes of `error`.
- `dynarray-empty` has a reader `dynarray-empty-dynarray` that returns the
  dynarray that was empty, and a report that includes the word "empty".
- `dynarray-index-error` has readers `dynarray-index-error-index` and
  `dynarray-index-error-length`, and its report mentions both numbers.

You can't trigger them until Parts 3 and 4, so write the tests there, and
leave the type check (`subtypep`) for now.

Export the first four names (`#:dynarray`, `#:make-dynarray`,
`#:dynarray-length`, `#:dynarray-capacity`), compile the tests, and watch
them fail.

### Then implement

In `src/dynamic-array.lisp`:

1. The two conditions, following the pattern from Topic 2: `error` parent,
   slots with readers, `:report`, `:documentation`.
   `dynarray-index-error` has two slots, `index` and `length`; export the
   condition types and all three readers.
2. A structure `dynarray` with two slots: `data` (a `simple-vector`) and
   `length` (a non-negative integer, starting at 0). Options: the
   constructor is the **internal** `%make-dynarray` (keyword arguments),
   the accessor prefix is `%dynarray-`, and no copier. (A slot called
   `length` is fine: the accessor is `%dynarray-length`, so nothing clashes
   with the function `length`.)
3. `make-dynarray` as a plain `defun` with `&key (capacity 4)`. It
   validates `capacity` with `check-type` (a non-negative integer) and
   builds the vector with every slot set to `NIL`.
4. `dynarray-length` (reads the slot) and `dynarray-capacity` (the length
   of the vector, which is the one thing you must *not* store separately:
   two copies of a fact can disagree).

Why a hand-written `make-dynarray` instead of `defstruct`'s own
constructor? The constructor can't make the vector or reject a bad
capacity. Wrapping the real constructor is a common pattern whenever
construction needs logic.

Try the error:

```lisp
(make-dynarray :capacity -1)
```

You get a `type-error`: *The value of CAPACITY is -1, which is not of type
UNSIGNED-BYTE.* (SBCL's name for `(integer 0)`.) Look at the restarts:
`check-type` offers `STORE-VALUE` ("Supply a new value for CAPACITY"),
which lets whoever is at the debugger correct the argument and carry on.
Your own `dynarray-index-error` will not offer that: there is no sensible
"new value" for a bad index. Press `a`. Topic 7 builds restarts like
`store-value` yourself.

**Checkpoint:** the three construction tests pass.

---

## Part 2: Push, grow, and `dynarray-to-list`

### Tests first

```lisp
(test push-returns-the-index
  (let ((da (make-dynarray)))
    (is (= 0 (dynarray-push :a da)))
    (is (= 1 (dynarray-push :b da)))
    (is (= 2 (dynarray-push :c da)))))

(test push-grows-the-length
  (let ((da (make-dynarray)))
    (dynarray-push 1 da)
    (is (= 1 (dynarray-length da)))
    (dynarray-push 2 da)
    (is (= 2 (dynarray-length da)))))

(test to-list-is-in-index-order
  (is (equal '(1 2 3) (dynarray-to-list (dynarray-of 1 2 3)))))

(test to-list-is-fresh
  (let ((da (dynarray-of 1 2)))
    (setf (first (dynarray-to-list da)) :changed)
    (is (equal '(1 2) (dynarray-to-list da)))))

(test capacity-doubles-when-full
  (let ((da (make-dynarray :capacity 4)))
    (dotimes (i 4)
      (dynarray-push i da))
    (is (= 4 (dynarray-capacity da)))
    (dynarray-push 4 da)
    (is (= 8 (dynarray-capacity da)))
    (dotimes (i 3)
      (dynarray-push i da))
    (is (= 8 (dynarray-capacity da)))
    (dynarray-push 8 da)
    (is (= 16 (dynarray-capacity da)))))

(test growing-keeps-every-item
  (let ((da (make-dynarray :capacity 1)))
    (dotimes (i 1000)
      (dynarray-push i da))
    (is (= 1000 (dynarray-length da)))
    (is (loop for i below 1000 always (= i (dynarray-ref da i))))))

(test a-zero-capacity-dynarray-can-still-grow
  (let ((da (make-dynarray :capacity 0)))
    (dynarray-push :a da)
    (is (= 1 (dynarray-capacity da)))
    (dynarray-push :b da)
    (is (= 2 (dynarray-capacity da)))
    (dynarray-push :c da)
    (is (= 4 (dynarray-capacity da)))
    (is (equal '(:a :b :c) (dynarray-to-list da)))))

(test capacity-stays-within-a-factor-of-two
  (let ((da (make-dynarray)))
    (dotimes (i 300)
      (dynarray-push i da)
      (let ((n (dynarray-length da))
            (cap (dynarray-capacity da)))
        (unless (<= n cap (max 4 (* 2 n)))
          (fail "after ~D pushes the capacity is ~D" n cap)
          (return))))))
```

The last two tests check properties rather than examples: `capacity-stays-
within-a-factor-of-two` pushes 300 items and after *each* push checks that
`length <= capacity <= max(4, 2 * length)`. It would catch an
implementation that grows too eagerly (wasting memory) as well as one that
grows too late.

Export `#:dynarray-push` and `#:dynarray-to-list`, and compile the tests.
`dynarray-of` (the helper in your test file) now needs `dynarray-push`
too. Watch them fail.

### Then implement

1. `dynarray-push`: if `length` equals `capacity`, grow first. Store the
   item at index `length`, add one to `length`, and return the index
   where the item went.
2. Write the growing in its **own function** (name it `%grow`, unexported).
   It makes a vector twice the size, copies the old items with `replace`,
   and installs the new vector. Put `max` around the new size so a
   capacity of 0 doesn't double to 0.
3. `dynarray-to-list` builds a fresh list in index order. `loop ... collect`
   is the natural tool: `(loop for i from 0 below n collect ...)`.

### Watch it grow

You'll use two of the tools from Topic 0 on your own code.

**Inspector.** At the REPL:

```lisp
(defvar *da* (make-dynarray))
(dotimes (i 5) (dynarray-push i *da*))
*da*
```

The REPL shows `#S(DYNARRAY :DATA #(0 1 2 3 4 NIL NIL NIL) :LENGTH 5)`:
five items, capacity 8, three spare slots. (If it isn't in the REPL
package, you may need the `DS-ALGO:` prefix: `ds-algo:make-dynarray`.)
Now press `C-c I`, enter `*da*`, and
browse the `DATA` slot. Push three more and look again, then one more:
the vector becomes a *different object* with capacity 16 (compare the
`{...}` addresses before and after).

**Trace.** Put the cursor on `%grow` in your source and press `C-c C-t`.
Run:

```lisp
(let ((da (make-dynarray)))
  (dotimes (i 9) (dynarray-push i da))
  da)
```

You'll see exactly two growths for nine pushes, one when the fifth item
arrives and one when the ninth does:

```
  0: (DS-ALGO::%GROW #S(DS-ALGO:DYNARRAY :DATA #(0 1 2 3) :LENGTH 4))
  0: DS-ALGO::%GROW returned #(0 1 2 3 NIL NIL NIL NIL)
  0: (DS-ALGO::%GROW #S(DS-ALGO:DYNARRAY :DATA #(0 1 2 3 4 5 6 7) :LENGTH 8))
  0: DS-ALGO::%GROW returned #(0 1 2 3 4 5 6 7 NIL NIL NIL NIL NIL NIL NIL NIL)
```

(That's why the growth lives in its own function: a function you can name
is a function you can trace.) `C-c C-t` again to turn it off.

**Checkpoint:** the tests from this part pass, including capacity 0.

---

## Part 3: Reading and writing by index

The valid indexes are the integers from 0 up to but not including
`length`. Everything else (a negative number, a number that is in the
vector's spare room but not in the array, a float, a keyword) is an
error, and the error should say what the index was and what the length was.

### Tests first

```lisp
(test ref-reads-by-index
  (let ((da (dynarray-of :a :b :c)))
    (is (eq :a (dynarray-ref da 0)))
    (is (eq :b (dynarray-ref da 1)))
    (is (eq :c (dynarray-ref da 2)))))

(test ref-signals-on-bad-indexes
  (let ((da (dynarray-of :a :b :c)))
    (signals dynarray-index-error (dynarray-ref da 3))
    (signals dynarray-index-error (dynarray-ref da -1))
    (signals dynarray-index-error (dynarray-ref da 100))
    (signals dynarray-index-error (dynarray-ref da 1.0))
    (signals dynarray-index-error (dynarray-ref da :first))))

(test ref-does-not-see-spare-capacity
  ;; Index 3 is inside the underlying vector (capacity 4) but not inside
  ;; the dynarray (length 3).
  (let ((da (dynarray-of :a :b :c)))
    (is (> (dynarray-capacity da) 3))
    (signals dynarray-index-error (dynarray-ref da 3))))

(test ref-on-an-empty-dynarray-signals
  (signals dynarray-index-error (dynarray-ref (make-dynarray) 0)))

(test index-error-carries-index-and-length
  (let* ((da (dynarray-of :a :b))
         (c (handler-case (dynarray-ref da 7)
              (dynarray-index-error (condition) condition))))
    (is (typep c 'dynarray-index-error))
    (is (= 7 (dynarray-index-error-index c)))
    (is (= 2 (dynarray-index-error-length c)))
    (let ((report (princ-to-string c)))
      (is (search "7" report))
      (is (search "2" report)))))

(test setf-ref-replaces-an-item
  (let ((da (dynarray-of :a :b :c)))
    (setf (dynarray-ref da 1) :new)
    (is (equal '(:a :new :c) (dynarray-to-list da)))
    (is (= 3 (dynarray-length da)))))

(test setf-ref-returns-the-new-value
  (let ((da (dynarray-of :a)))
    (is (eq :new (setf (dynarray-ref da 0) :new)))))

(test setf-ref-signals-on-bad-indexes
  (let ((da (dynarray-of :a :b)))
    (signals dynarray-index-error (setf (dynarray-ref da 2) :x))
    (signals dynarray-index-error (setf (dynarray-ref da -1) :x))
    (is (equal '(:a :b) (dynarray-to-list da)))
    (is (= 2 (dynarray-length da)))))

(test setf-ref-works-with-incf
  (let ((da (dynarray-of 10 20)))
    (incf (dynarray-ref da 1) 5)
    (is (equal '(10 25) (dynarray-to-list da)))))
```

`ref-does-not-see-spare-capacity` is the important one. Index 3 of a
3-item array with capacity 4 is *inside* the vector; reading it wouldn't
crash, it would silently return a leftover `NIL` instead of an error. This
is the same trap as `aref` and a fill pointer.

Export `#:dynarray-ref` (which also covers the `setf` function) and the
index-error names. Compile the tests and watch them fail.

### Then implement

1. A shared internal helper (`%check-index`) that signals
   `dynarray-index-error` with the index and the current length unless the
   index is an integer in range. One place for the rule means `ref` and
   `(setf ref)` can't disagree.
2. `dynarray-ref` and `(setf dynarray-ref)`. Note the `setf` function's
   parameters: the new value first, then `da` and `index`, in the same
   order as `dynarray-ref`.

`(setf dynarray-ref)` cannot add an item: `(setf (dynarray-ref da (dynarray-length da)) x)`
is an error. Appending is `dynarray-push`'s job.

Now look at it in the debugger. At the REPL, with `*da*` from before:

```lisp
(dynarray-ref *da* 20)
```

The report is "Index 20 is out of bounds for a dynarray of length 5." The
only restarts are SLIME's own. In the backtrace, find the
`DYNARRAY-REF` frame and press `e`, then evaluate `index` and `da`: the
values are right there. (If SBCL reports a local as unavailable,
recompile the function with `C-u C-c C-c` and try again.) Press `a`.

**Checkpoint:** the ref and setf tests pass, and the two condition tests
you postponed in Part 1 (the report, the readers) are written and pass.

---

## Part 4: Pop

`dynarray-pop` removes and returns the last item. On an empty dynarray it
signals `dynarray-empty`. It never shrinks the capacity (shrinking is a
design choice with its own trade-offs; see Going further).

### Tests first

```lisp
(test pop-returns-items-last-first
  (let ((da (dynarray-of 1 2 3)))
    (is (= 3 (dynarray-pop da)))
    (is (= 2 (dynarray-length da)))
    (is (= 2 (dynarray-pop da)))
    (is (= 1 (dynarray-pop da)))
    (is (= 0 (dynarray-length da)))))

(test pop-on-empty-signals
  (let ((da (make-dynarray)))
    (signals dynarray-empty (dynarray-pop da))
    (dynarray-push 1 da)
    (dynarray-pop da)
    (signals dynarray-empty (dynarray-pop da))))

(test dynarray-empty-carries-the-dynarray
  (let* ((da (make-dynarray))
         (c (handler-case (dynarray-pop da)
              (dynarray-empty (condition) condition))))
    (is (typep c 'dynarray-empty))
    (is (eq da (dynarray-empty-dynarray c)))
    (is (search "empty" (princ-to-string c)))))

(test pop-does-not-shrink-capacity
  (let ((da (make-dynarray :capacity 2)))
    (dotimes (i 9)
      (dynarray-push i da))
    (let ((cap (dynarray-capacity da)))
      (dotimes (i 9)
        (dynarray-pop da))
      (is (= cap (dynarray-capacity da))))))

(test push-after-pop-reuses-the-slot
  (let ((da (dynarray-of :a :b :c)))
    (dynarray-pop da)
    (is (= 2 (dynarray-push :z da)))
    (is (equal '(:a :b :z) (dynarray-to-list da)))))

(test nil-and-duplicates-are-ordinary-items
  (let ((da (dynarray-of nil 1 1 nil)))
    (is (= 4 (dynarray-length da)))
    (is (equal '(nil 1 1 nil) (dynarray-to-list da)))
    (is (null (dynarray-ref da 0)))
    (is (null (dynarray-pop da)))
    (is (= 3 (dynarray-length da)))))

(test pop-clears-the-slot
  ;; Reaches into the internals on purpose: a popped item must not stay
  ;; reachable from the storage vector, or it can never be garbage collected.
  (let ((da (dynarray-of "big object" "another")))
    (dynarray-pop da)
    (is (null (svref (ds-algo::%dynarray-data da) 1)))))
```

`pop-clears-the-slot` reaches into the internals on purpose:
`ds-algo::%dynarray-data` with `::`, because that accessor isn't exported
(Topic 0's rule: `::` means you're poking at internals). The point is a
subtle one. If `pop` only lowers `length` the popped item is still
sitting in the vector, *reachable*, so the garbage collector can never
free it. In a long-running program with large objects, that's a memory
leak with no bug in the visible behavior. It is the kind of thing a test
can only catch by looking inside.

Export `#:dynarray-pop`, `#:dynarray-empty` and
`#:dynarray-empty-dynarray`. Compile the tests, watch them fail. Also add
the `subtypep` checks from Part 1 now if you haven't:

```lisp
(test conditions-are-errors
  (is (subtypep 'dynarray-empty 'error))
  (is (subtypep 'dynarray-index-error 'error)))
```

### Then implement

`dynarray-pop`: signal `dynarray-empty` (passing the dynarray) when the
length is 0; otherwise fetch the last item, overwrite its slot with `NIL`,
lower the length, and return the item.

**Checkpoint:** every test in `dynarray-suite` passes except possibly the
model test you haven't written yet.

---

## Part 5: Compare with Lisp's own

You've written a growable array. Now check it against the real one.

### Exercise 1: a model-based test

`vector-push-extend` and `vector-pop` on an adjustable vector with a fill
pointer are, for the cases you support, the behavior you're after. A
*model-based* test runs the same random operations on both and compares
after every step: if your array ever disagrees with the model, you've
found a bug, and the seed tells you how to reproduce it.

```lisp
(test random-operations-agree-with-cl-adjustable-vector
  ;; Fixed seed so a failure is reproducible. SEED-RANDOM-STATE is SBCL's.
  (let ((*random-state* (sb-ext:seed-random-state 7))
        (da (make-dynarray :capacity 1))
        (model (make-array 0 :adjustable t :fill-pointer 0)))
    (dotimes (i 3000)
      (flet ((expect (got wanted)
               (unless (eql got wanted)
                 (fail "step ~D: got ~S, wanted ~S" i got wanted)
                 (return))))
        (let ((r (random 10)))
          (cond ((< r 5)                ; push
                 (let ((x (random 1000)))
                   (expect (dynarray-push x da) (vector-push-extend x model))))
                ((< r 7)                ; pop
                 (if (zerop (length model))
                     (unless (handler-case (dynarray-pop da)
                               (dynarray-empty () t))
                       (fail "step ~D: popping an empty dynarray did not signal" i)
                       (return))
                     (expect (dynarray-pop da) (vector-pop model))))
                ((< r 9)                ; set a random valid index
                 (unless (zerop (length model))
                   (let ((j (random (length model)))
                         (x (random 1000)))
                     (setf (aref model j) x
                           (dynarray-ref da j) x))))
                (t                      ; read a random valid index
                 (unless (zerop (length model))
                   (let ((j (random (length model))))
                     (expect (dynarray-ref da j) (aref model j)))))))
        (expect (dynarray-length da) (length model))))
    (is (equal (coerce model 'list) (dynarray-to-list da)))))

```

Read it carefully before you paste it; note:

- `seed-random-state` (SBCL) makes the "random" sequence the same every
  run.
- The operations are: push (compare the returned index with
  `vector-push-extend`'s), pop, set a random valid index, read a random
  valid index. It tests pop on an empty array by checking that
  `dynarray-empty` is signaled.
- `flet expect` fails the test with the step number and returns from the
  loop, so a failure doesn't produce thousands of lines.
- The model starts at capacity 0 and the dynarray at capacity 1, and they
  grow on different schedules. The test doesn't care: it compares
  *behavior*, not internals.

It should pass on the first run. If it doesn't, the failure message tells
you the step, and you can reproduce it by lowering `3000`.

### Exercise 2: mapping the vocabulary

At the REPL, build the same sequence both ways and print them:

```lisp
(let ((da (make-dynarray))
      (v (make-array 4 :adjustable t :fill-pointer 0)))
  (dotimes (i 6)
    (dynarray-push i da)
    (vector-push-extend i v))
  (list (dynarray-to-list da)
        (coerce v 'list)
        (dynarray-length da)   (length v)
        (dynarray-capacity da) (array-total-size v)))
```

Fill in the table in your head (or in a comment), then check it:

| Yours | Lisp's |
|-------|--------|
| `(make-dynarray :capacity 4)` | `(make-array 4 :adjustable t :fill-pointer 0)` |
| `dynarray-push` | `vector-push-extend` |
| `dynarray-pop` | `vector-pop` |
| `dynarray-ref` | `aref` (but `aref` ignores the fill pointer) |
| `dynarray-length` | `length` (the fill pointer) |
| `dynarray-capacity` | `array-total-size` |

### Exercise 3: how fast is it?

Push three million items each way:

```lisp
(defun bench-ours (n)
  (let ((da (make-dynarray)))
    (dotimes (i n) (dynarray-push i da))
    da))

(defun bench-cl (n)
  (let ((v (make-array 4 :adjustable t :fill-pointer 0)))
    (dotimes (i n) (vector-push-extend i v))
    v))

(time (bench-ours 3000000))
(time (bench-cl 3000000))
```

Both should be linear and the same order of magnitude. (On the machine
this lesson was checked on, yours took roughly 44 ms and the built-in
roughly 24 ms. Treat that as an illustration of "close", not as a number
to match.) Reasons the built-in might win: it's heavily tuned, and it
doesn't make `length` and `data` two slots to update. Reasons yours might
win in other tests: `svref` on a simple vector does less work than `aref`
on an adjustable one. Try reading every item back with each, and see.

## Part 6: Why doubling? Measure it

Make `%grow` add one slot instead of doubling. Change the new size to
`(1+ (dynarray-capacity da))` and `C-c C-c` it. Run the suite: `capacity-doubles-when-full` and
`a-zero-capacity-dynarray-can-still-grow` fail, because they pin down the
doubling schedule. (`capacity-stays-within-a-factor-of-two` still passes:
grow-by-one wastes no memory, and the problem is time. That test guards
one thing and not the other.) Then:

```lisp
(defun fill-it (n)
  (let ((da (make-dynarray)))
    (dotimes (i n) (dynarray-push i da))
    da))

(time (fill-it 20000))
(time (fill-it 40000))
(time (fill-it 80000))
```

Each time you double `n`, the time roughly quadruples: O(n²). On the check
machine: about 260 ms, 910 ms and 3,900 ms. With doubling, the same three
calls each take about a millisecond or less. Put the doubling back, and
`C-c C-c` again. Run the suite to confirm.

Then try growing by 1.5 instead of 2: what do the tests say? What does the
time do? (Many real implementations pick a factor between 1.5 and 2.)

## Part 7: Prove it from files, then commit

```sh
make test
```

It must pass in a fresh image. Then commit: one commit for the whole topic.

## Going further

Optional:

1. `dynarray-insert` at an index (shifting items right) and
   `dynarray-delete` at an index (shifting left). What's their cost? How
   would you test them against the model?
2. **Shrinking**: halve the capacity when the length falls below a quarter
   of it. Why a quarter and not a half? (Think about a pattern of push,
   pop, push, pop right at the boundary.)
3. `dynarray-from-list` and `dynarray-map` (returns a new dynarray).
4. Make `dynarray-index-error` carry the dynarray itself too, so a
   handler can see which array it was.
5. Declare the types: give `data` a more specific element type and
   `length` a `fixnum` type, and see what the compiler says. (Topic 8
   covers declarations properly.)
6. Compare with a Topic 2 queue: what would it take to build a queue on a
   dynarray? What goes wrong with `dequeue`? (A circular buffer is the
   fix.)

## Definition of done

- [ ] All names in the table are exported and documented (`C-c C-d d`
      shows a docstring for each, including the readers' conditions).
- [ ] The tests cover: empty, one item, many items, growth at the boundary
      (4 to 5), capacity 0, `NIL` and duplicate items, and every error
      (`dynarray-empty`, `dynarray-index-error` for ref and setf, bad
      capacity).
- [ ] `dynarray-ref` refuses indexes in the spare capacity.
- [ ] `dynarray-pop` clears the slot it vacates.
- [ ] The model-based test passes.
- [ ] You have measured doubling against grow-by-one and `%grow` is back to
      doubling.
- [ ] `ds-algo.asd` lists `dynamic-array` after `queue` and
      `dynamic-array-tests` after `queue-tests`.
- [ ] No `trace` left on (you don't commit that, but `(untrace)` keeps your
      image honest).
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Add at the end of the export list:

```lisp
   ;; dynamic array
   #:dynarray
   #:make-dynarray
   #:dynarray-push
   #:dynarray-pop
   #:dynarray-ref
   #:dynarray-length
   #:dynarray-capacity
   #:dynarray-to-list
   #:dynarray-empty
   #:dynarray-empty-dynarray
   #:dynarray-index-error
   #:dynarray-index-error-index
   #:dynarray-index-error-length
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

```lisp
;; ds-algo system, after (:file "queue"):
               (:file "dynamic-array")

;; ds-algo/tests system, after (:file "queue-tests"):
               (:file "dynamic-array-tests")
```
</details>

<details><summary><code>src/dynamic-array.lisp</code></summary>

```lisp
;;;; dynamic-array.lisp --- a growable array on top of a fixed-size vector
;;;;
;;;; DATA is a simple-vector with room for CAPACITY items; only the first
;;;; LENGTH slots hold live items. When it fills up, pushing allocates a
;;;; vector twice as big and copies the old items across.

(in-package :ds-algo)

(define-condition dynarray-empty (error)
  ((dynarray :initarg :dynarray :reader dynarray-empty-dynarray
             :documentation "The dynarray that was empty."))
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Cannot pop from an empty dynarray.")))
  (:documentation "Signalled when popping from an empty dynarray."))

(define-condition dynarray-index-error (error)
  ((index :initarg :index :reader dynarray-index-error-index
          :documentation "The offending index.")
   (length :initarg :length :reader dynarray-index-error-length
           :documentation "The dynarray's length when the error happened."))
  (:report (lambda (condition stream)
             (format stream "Index ~S is out of bounds for a dynarray of length ~D."
                     (dynarray-index-error-index condition)
                     (dynarray-index-error-length condition))))
  (:documentation "Signalled when an index is not an integer from 0 below the
dynarray's length."))

(defstruct (dynarray (:constructor %make-dynarray)
                     (:conc-name %dynarray-)
                     (:copier nil))
  "A growable array. Create one with MAKE-DYNARRAY."
  (data (vector) :type simple-vector)
  (length 0 :type (integer 0)))

(defun make-dynarray (&key (capacity 4))
  "Make an empty dynarray with room for CAPACITY items before it must grow."
  (check-type capacity (integer 0))
  (%make-dynarray :data (make-array capacity :initial-element nil)))

(defun dynarray-length (da)
  "Number of items stored in DA."
  (%dynarray-length da))

(defun dynarray-capacity (da)
  "Number of items DA can hold before it must grow."
  (length (%dynarray-data da)))

(defun %grow (da)
  "Replace DA's storage with a vector twice as big, keeping its items."
  (let ((new (make-array (max 1 (* 2 (dynarray-capacity da)))
                         :initial-element nil)))
    (replace new (%dynarray-data da))
    (setf (%dynarray-data da) new)))

(defun dynarray-push (item da)
  "Add ITEM at the end of DA, growing it if it is full. Returns the index
where ITEM was stored."
  (when (= (%dynarray-length da) (dynarray-capacity da))
    (%grow da))
  (let ((index (%dynarray-length da)))
    (setf (svref (%dynarray-data da) index) item)
    (incf (%dynarray-length da))
    index))

(defun dynarray-pop (da)
  "Remove and return the last item of DA. Signals DYNARRAY-EMPTY if DA is empty."
  (when (zerop (%dynarray-length da))
    (error 'dynarray-empty :dynarray da))
  (let* ((index (1- (%dynarray-length da)))
         (item (svref (%dynarray-data da) index)))
    ;; Clear the slot so the vector doesn't keep the popped item alive.
    (setf (svref (%dynarray-data da) index) nil)
    (decf (%dynarray-length da))
    item))

(defun %check-index (da index)
  "Signal DYNARRAY-INDEX-ERROR unless INDEX is a valid position in DA."
  (unless (and (integerp index)
               (<= 0 index)
               (< index (%dynarray-length da)))
    (error 'dynarray-index-error :index index :length (%dynarray-length da))))

(defun dynarray-ref (da index)
  "Return the item at INDEX in DA. Signals DYNARRAY-INDEX-ERROR if INDEX is
not an integer from 0 below the length of DA."
  (%check-index da index)
  (svref (%dynarray-data da) index))

(defun (setf dynarray-ref) (new-item da index)
  "Replace the item at INDEX in DA with NEW-ITEM and return NEW-ITEM. Signals
DYNARRAY-INDEX-ERROR if INDEX is not an integer from 0 below the length of
DA; use DYNARRAY-PUSH to add items."
  (%check-index da index)
  (setf (svref (%dynarray-data da) index) new-item))

(defun dynarray-to-list (da)
  "Return a fresh list of the items of DA, in index order."
  (loop for i from 0 below (%dynarray-length da)
        collect (svref (%dynarray-data da) i)))
```

Notes:

- Invariants: slots 0 to `length - 1` hold the items; every slot from
  `length` on holds `NIL`. `dynarray-pop` is what restores the second
  one.
- `%grow` uses `(max 1 ...)` so that a capacity of 0 grows to 1, then 2,
  then 4.
- `%check-index` is the only place that knows what a valid index is.
- `(setf dynarray-ref)` takes the new value first, then `da` and `index`.
</details>

<details><summary><code>tests/dynamic-array-tests.lisp</code></summary>

```lisp
;;;; dynamic-array-tests.lisp --- tests for the dynamic array

(in-package :ds-algo/tests)

(def-suite dynarray-suite :in all-tests :description "Dynamic array tests.")
(in-suite dynarray-suite)

;;; A helper: a dynarray holding the given items, pushed in order.
(defun dynarray-of (&rest items)
  (let ((da (make-dynarray)))
    (dolist (x items da)
      (dynarray-push x da))))

;;; construction

(test new-dynarray-is-empty
  (let ((da (make-dynarray)))
    (is (= 0 (dynarray-length da)))
    (is (= 4 (dynarray-capacity da)))
    (is (null (dynarray-to-list da)))))

(test make-dynarray-capacity
  (is (= 10 (dynarray-capacity (make-dynarray :capacity 10))))
  (is (= 1 (dynarray-capacity (make-dynarray :capacity 1))))
  (is (= 0 (dynarray-capacity (make-dynarray :capacity 0)))))

(test make-dynarray-rejects-bad-capacity
  (signals type-error (make-dynarray :capacity -1))
  (signals type-error (make-dynarray :capacity 2.5))
  (signals type-error (make-dynarray :capacity "big")))

;;; push, length, to-list

(test push-returns-the-index
  (let ((da (make-dynarray)))
    (is (= 0 (dynarray-push :a da)))
    (is (= 1 (dynarray-push :b da)))
    (is (= 2 (dynarray-push :c da)))))

(test push-grows-the-length
  (let ((da (make-dynarray)))
    (dynarray-push 1 da)
    (is (= 1 (dynarray-length da)))
    (dynarray-push 2 da)
    (is (= 2 (dynarray-length da)))))

(test to-list-is-in-index-order
  (is (equal '(1 2 3) (dynarray-to-list (dynarray-of 1 2 3)))))

(test to-list-is-fresh
  (let ((da (dynarray-of 1 2)))
    (setf (first (dynarray-to-list da)) :changed)
    (is (equal '(1 2) (dynarray-to-list da)))))

(test nil-and-duplicates-are-ordinary-items
  (let ((da (dynarray-of nil 1 1 nil)))
    (is (= 4 (dynarray-length da)))
    (is (equal '(nil 1 1 nil) (dynarray-to-list da)))
    (is (null (dynarray-ref da 0)))
    (is (null (dynarray-pop da)))
    (is (= 3 (dynarray-length da)))))

(test dynarrays-are-independent
  (let ((a (dynarray-of 1))
        (b (dynarray-of 2)))
    (dynarray-push 3 a)
    (is (equal '(1 3) (dynarray-to-list a)))
    (is (equal '(2) (dynarray-to-list b)))))

;;; growth

(test capacity-doubles-when-full
  (let ((da (make-dynarray :capacity 4)))
    (dotimes (i 4)
      (dynarray-push i da))
    (is (= 4 (dynarray-capacity da)))
    (dynarray-push 4 da)
    (is (= 8 (dynarray-capacity da)))
    (dotimes (i 3)
      (dynarray-push i da))
    (is (= 8 (dynarray-capacity da)))
    (dynarray-push 8 da)
    (is (= 16 (dynarray-capacity da)))))

(test a-zero-capacity-dynarray-can-still-grow
  (let ((da (make-dynarray :capacity 0)))
    (dynarray-push :a da)
    (is (= 1 (dynarray-capacity da)))
    (dynarray-push :b da)
    (is (= 2 (dynarray-capacity da)))
    (dynarray-push :c da)
    (is (= 4 (dynarray-capacity da)))
    (is (equal '(:a :b :c) (dynarray-to-list da)))))

(test growing-keeps-every-item
  (let ((da (make-dynarray :capacity 1)))
    (dotimes (i 1000)
      (dynarray-push i da))
    (is (= 1000 (dynarray-length da)))
    (is (loop for i below 1000 always (= i (dynarray-ref da i))))))

(test capacity-stays-within-a-factor-of-two
  (let ((da (make-dynarray)))
    (dotimes (i 300)
      (dynarray-push i da)
      (let ((n (dynarray-length da))
            (cap (dynarray-capacity da)))
        (unless (<= n cap (max 4 (* 2 n)))
          (fail "after ~D pushes the capacity is ~D" n cap)
          (return))))))

;;; ref and (setf ref)

(test ref-reads-by-index
  (let ((da (dynarray-of :a :b :c)))
    (is (eq :a (dynarray-ref da 0)))
    (is (eq :b (dynarray-ref da 1)))
    (is (eq :c (dynarray-ref da 2)))))

(test ref-signals-on-bad-indexes
  (let ((da (dynarray-of :a :b :c)))
    (signals dynarray-index-error (dynarray-ref da 3))
    (signals dynarray-index-error (dynarray-ref da -1))
    (signals dynarray-index-error (dynarray-ref da 100))
    (signals dynarray-index-error (dynarray-ref da 1.0))
    (signals dynarray-index-error (dynarray-ref da :first))))

(test ref-does-not-see-spare-capacity
  ;; Index 3 is inside the underlying vector (capacity 4) but not inside
  ;; the dynarray (length 3).
  (let ((da (dynarray-of :a :b :c)))
    (is (> (dynarray-capacity da) 3))
    (signals dynarray-index-error (dynarray-ref da 3))))

(test ref-on-an-empty-dynarray-signals
  (signals dynarray-index-error (dynarray-ref (make-dynarray) 0)))

(test index-error-carries-index-and-length
  (let* ((da (dynarray-of :a :b))
         (c (handler-case (dynarray-ref da 7)
              (dynarray-index-error (condition) condition))))
    (is (typep c 'dynarray-index-error))
    (is (= 7 (dynarray-index-error-index c)))
    (is (= 2 (dynarray-index-error-length c)))
    (let ((report (princ-to-string c)))
      (is (search "7" report))
      (is (search "2" report)))))

(test setf-ref-replaces-an-item
  (let ((da (dynarray-of :a :b :c)))
    (setf (dynarray-ref da 1) :new)
    (is (equal '(:a :new :c) (dynarray-to-list da)))
    (is (= 3 (dynarray-length da)))))

(test setf-ref-returns-the-new-value
  (let ((da (dynarray-of :a)))
    (is (eq :new (setf (dynarray-ref da 0) :new)))))

(test setf-ref-signals-on-bad-indexes
  (let ((da (dynarray-of :a :b)))
    (signals dynarray-index-error (setf (dynarray-ref da 2) :x))
    (signals dynarray-index-error (setf (dynarray-ref da -1) :x))
    (is (equal '(:a :b) (dynarray-to-list da)))
    (is (= 2 (dynarray-length da)))))

(test setf-ref-works-with-incf
  (let ((da (dynarray-of 10 20)))
    (incf (dynarray-ref da 1) 5)
    (is (equal '(10 25) (dynarray-to-list da)))))

;;; pop

(test pop-returns-items-last-first
  (let ((da (dynarray-of 1 2 3)))
    (is (= 3 (dynarray-pop da)))
    (is (= 2 (dynarray-length da)))
    (is (= 2 (dynarray-pop da)))
    (is (= 1 (dynarray-pop da)))
    (is (= 0 (dynarray-length da)))))

(test pop-on-empty-signals
  (let ((da (make-dynarray)))
    (signals dynarray-empty (dynarray-pop da))
    (dynarray-push 1 da)
    (dynarray-pop da)
    (signals dynarray-empty (dynarray-pop da))))

(test dynarray-empty-carries-the-dynarray
  (let* ((da (make-dynarray))
         (c (handler-case (dynarray-pop da)
              (dynarray-empty (condition) condition))))
    (is (typep c 'dynarray-empty))
    (is (eq da (dynarray-empty-dynarray c)))
    (is (search "empty" (princ-to-string c)))))

(test conditions-are-errors
  (is (subtypep 'dynarray-empty 'error))
  (is (subtypep 'dynarray-index-error 'error)))

(test pop-does-not-shrink-capacity
  (let ((da (make-dynarray :capacity 2)))
    (dotimes (i 9)
      (dynarray-push i da))
    (let ((cap (dynarray-capacity da)))
      (dotimes (i 9)
        (dynarray-pop da))
      (is (= cap (dynarray-capacity da))))))

(test push-after-pop-reuses-the-slot
  (let ((da (dynarray-of :a :b :c)))
    (dynarray-pop da)
    (is (= 2 (dynarray-push :z da)))
    (is (equal '(:a :b :z) (dynarray-to-list da)))))

(test pop-clears-the-slot
  ;; Reaches into the internals on purpose: a popped item must not stay
  ;; reachable from the storage vector, or it can never be garbage collected.
  (let ((da (dynarray-of "big object" "another")))
    (dynarray-pop da)
    (is (null (svref (ds-algo::%dynarray-data da) 1)))))

;;; the dynarray against CL's own adjustable vector

(test random-operations-agree-with-cl-adjustable-vector
  ;; Fixed seed so a failure is reproducible. SEED-RANDOM-STATE is SBCL's.
  (let ((*random-state* (sb-ext:seed-random-state 7))
        (da (make-dynarray :capacity 1))
        (model (make-array 0 :adjustable t :fill-pointer 0)))
    (dotimes (i 3000)
      (flet ((expect (got wanted)
               (unless (eql got wanted)
                 (fail "step ~D: got ~S, wanted ~S" i got wanted)
                 (return))))
        (let ((r (random 10)))
          (cond ((< r 5)                ; push
                 (let ((x (random 1000)))
                   (expect (dynarray-push x da) (vector-push-extend x model))))
                ((< r 7)                ; pop
                 (if (zerop (length model))
                     (unless (handler-case (dynarray-pop da)
                               (dynarray-empty () t))
                       (fail "step ~D: popping an empty dynarray did not signal" i)
                       (return))
                     (expect (dynarray-pop da) (vector-pop model))))
                ((< r 9)                ; set a random valid index
                 (unless (zerop (length model))
                   (let ((j (random (length model)))
                         (x (random 1000)))
                     (setf (aref model j) x
                           (dynarray-ref da j) x))))
                (t                      ; read a random valid index
                 (unless (zerop (length model))
                   (let ((j (random (length model))))
                     (expect (dynarray-ref da j) (aref model j)))))))
        (expect (dynarray-length da) (length model))))
    (is (equal (coerce model 'list) (dynarray-to-list da)))))
```
</details>

## Next

[Topic 4](topic-04-elementary-sorts.md): elementary sorts. Insertion,
selection and bubble sort on vectors. (Not written yet.)

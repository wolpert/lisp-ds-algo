# Topic 4: Elementary sorts

Insertion sort, selection sort and bubble sort are the sorts everyone
learns first. They are slow on big inputs (quadratic time) and nobody
ships them as their main sort, but they are short, they need real work
with vectors and `loop`, and they make good first subjects for a testing
technique you'll reuse for the rest of the course: check your code against
a trusted built-in on thousands of random inputs.

You'll write all three so that they behave like CL's own `sort`: they
rearrange the vector you give them, in place, and return it.

Read the [introduction](introduction.md) first if you haven't. Topics 0
to 3 are assumed done; this lesson doesn't call their code.

## Goals

By the end you will be able to:

- Read and write vectors with `aref` and `(setf aref)`, and swap two places
  with `rotatef`.
- Write nested `loop` forms with `for ... from ... below`, `downfrom`,
  `while` and `return`.
- Accept a function as an argument, call it with `funcall`, and give an
  `&key` parameter a default function.
- Say what a *stable* sort is, and show which of your three sorts are.
- Test an algorithm against a reference implementation on random input
  that is the same on every run.
- Use the debugger on an out-of-bounds `aref`, and `time` to see
  quadratic growth.

## What you'll build

All three take the same arguments as CL's `sort` and return the vector.

| Function | Stable? | Notes |
|----------|---------|-------|
| `(insertion-sort vector predicate &key key)` | yes | fast on nearly sorted input |
| `(selection-sort vector predicate &key key)` | no | at most n-1 swaps |
| `(bubble-sort vector predicate &key key)` | yes | stops early when a pass makes no swaps |

`predicate` says whether its first argument must come *before* its second
(`#'<` sorts ascending, `#'>` descending). `key` is applied to each element
before the predicate sees it, so `:key #'car` sorts conses by their `car`.

## Concepts

New Lisp for this topic. Type each example at the REPL.

### Vectors, `aref` and `rotatef`

A vector is a one-dimensional array with constant-time access by index.

```lisp
(defvar *v* (vector 30 10 20))
(aref *v* 0)             ; => 30
(setf (aref *v* 0) 5)    ; => 5
*v*                      ; => #(5 10 20)
(length *v*)             ; => 3
(copy-seq *v*)           ; => #(5 10 20), a new vector
```

`aref` is a *place*, like `stack-items` in Topic 0: `setf` can write to it.
Indexes start at 0. `rotatef` shifts the values of its places one step
left, with the first going around to the end; with two places that is a
swap:

```lisp
(rotatef (aref *v* 0) (aref *v* 2))
*v*                      ; => #(20 10 5)
(let ((a 1) (b 2)) (rotatef a b) (list a b))   ; => (2 1)
```

Two warnings. First, `#(1 2 3)` typed in source is a *literal constant*;
modifying it is undefined behavior. Use `(vector 1 2 3)` or `(copy-seq
#(1 2 3))` when you need something to change. Second, `length` honors a
fill pointer (Topic 3), so use it, not the array's dimension, if you want
your sort to work on adjustable vectors too.

### `loop`

You met `loop for i from 0 below n` in Topic 0. Four more things you need:

```lisp
(loop for i from 1 below 5 collect i)           ; => (1 2 3 4)
(loop for i downfrom 5 above 0 collect i)       ; => (5 4 3 2 1)
(loop for i from 1 below 1 collect i)           ; => NIL (zero iterations)
(let ((x 0)) (loop while (< x 3) do (incf x)) x)   ; => 3
(loop for i from 0 below 10
      do (when (= i 3) (return :found-three)))  ; => :FOUND-THREE
```

`downfrom` counts down, and pairs with `above` the way `from` pairs with
`below`: `above 0` stops before 0, while `downto 0` would include it.
`while` ends the loop when its test goes false. `(return value)` leaves the
nearest enclosing `loop` immediately; `(return)` leaves with `NIL`. Note
that when `from` is already past `below`, the body never runs, which is
what makes the empty-vector case work without special handling.

`do` can take several forms, and a `let` can sit inside it for
per-iteration variables. Loops nest. This is the shape of all three sorts.

### Functions as arguments: `funcall` and `&key` defaults

Functions are values. `#'<` is "the function named `<`", and `funcall`
calls a function value with arguments:

```lisp
(funcall #'< 1 2)                    ; => T
(funcall #'identity 5)               ; => 5
(funcall (lambda (x) (* x x)) 7)     ; => 49
```

A keyword parameter can have a default, and the default can be a function:

```lisp
(defun count-matching (pred list &key (key #'identity))
  (loop for x in list count (funcall pred (funcall key x))))

(count-matching #'evenp '(1 2 3 4))                       ; => 2
(count-matching #'plusp '("a" "bb" "") :key #'length)     ; => 2
```

`#'identity` returns its argument unchanged, so "no key" costs one cheap
call. Your sorts will use exactly this pattern: `&key (key #'identity)`,
and every comparison goes through `(funcall predicate (funcall key a)
(funcall key b))`.

### Stability

A sort is **stable** if elements that compare equal (neither is before the
other) stay in their original relative order. It matters when you sort by
one field after another: sort people by name, then stably by age, and
people of the same age stay in name order.

```lisp
(stable-sort (vector '(1 . :a) '(1 . :b) '(0 . :c)) #'< :key #'car)
;; => #((0 . :C) (1 . :A) (1 . :B))     :A stays ahead of :B
```

CL's `sort` is *allowed* to reorder equal elements; `stable-sort` promises
not to. That has a consequence for your tests: when you compare against a
built-in, compare against `stable-sort` if your function is stable, and
don't compare equal-key elements element by element if it isn't.

### Random tests you can repeat

```lisp
(let ((s (sb-ext:seed-random-state 42)))
  (list (random 10 s) (random 10 s) (random 10 s)))   ; => (6 3 7)
```

`seed-random-state` builds a random state from a number, so the same seed
gives the same "random" numbers on every run and every machine with this
SBCL. A failing random test is useless if you can't make it fail again.
(`sb-ext:` marks an SBCL extension; this course targets SBCL.)

---

## Setup

1. Create `src/sorting.lisp` with a header and no functions yet:

   ```lisp
   ;;;; sorting.lisp --- sorting algorithms on vectors

   (in-package :ds-algo)
   ```

2. Create `tests/sorting-tests.lisp`:

   ```lisp
   ;;;; sorting-tests.lisp --- tests for sorting and searching

   (in-package :ds-algo/tests)

   (def-suite sorting-suite :in all-tests :description "Sorting tests.")
   (in-suite sorting-suite)
   ```

3. In `ds-algo.asd`, add `(:file "sorting")` after the last component of
   `ds-algo`, and `(:file "sorting-tests")` after the last component of
   `ds-algo/tests`. The final order of the whole course is in the
   solutions at the end; for now only the order of files that exist
   matters.
4. In `src/package.lisp`, add the exports, under a comment, to the end of
   the `:export` list (mind the closing parentheses):

   ```lisp
      ;; sorting
      #:insertion-sort
      #:selection-sort
      #:bubble-sort
   ```

   `C-c C-c` the `defpackage` form.

---

## Part 1: Test scaffolding and the easy cases

Tests first, and for sorting you can write the tests once for all three
functions. Add this to `tests/sorting-tests.lisp`:

```lisp
;;; Symbols, not #'function objects: a symbol always names the *current*
;;; definition, so recompiling a sort in a live image is picked up.
(defparameter *sorters* '(insertion-sort selection-sort bubble-sort)
  "Every sorting function with the lambda list (vector predicate &key key).")

(defparameter *stable-sorters* '(insertion-sort bubble-sort)
  "The members of *SORTERS* that keep equal elements in their original order.")

(defun random-int-vector (n limit state)
  "A fresh simple-vector of N random integers below LIMIT."
  (let ((v (make-array n)))
    (dotimes (i n v)
      (setf (aref v i) (random limit state)))))
```

Why symbols? If the list held `#'insertion-sort`, it would hold the
function *object* that existed when the list was evaluated. Recompile
`insertion-sort` with `C-c C-c` and the list would still point at the old
one, so your tests would keep exercising code you've already replaced. A
symbol is looked up each time, so `(funcall name ...)` always finds the
latest. This is the same "image drifts from the files" problem the
introduction describes, in miniature.

`dotimes (i n v)` loops `n` times and returns `v` at the end; the helper
fills a fresh vector with numbers from the random state you pass it.

Now the first tests. Here is one in full, as a pattern:

```lisp
(test sorts-handle-empty-and-single-element
  (dolist (name *sorters*)
    (is (equalp #() (funcall name (vector) #'<)) "~a on an empty vector" name)
    (is (equalp #(7) (funcall name (vector 7) #'<)) "~a on one element" name)))
```

`is` takes optional format arguments after the test form; they become the
failure message, which tells you *which* sort failed inside the loop.
`equalp` compares vectors element by element (`equal` on two vectors is
`eq`, which is never what you want here).

Write these too, in the same style, each looping over `*sorters*`:

| Test | Checks |
|------|--------|
| `sorts-small-known-cases` | `#(3 1 2)` becomes `#(1 2 3)`; an already sorted vector; a reversed one; `#(2 1 2 1)` becomes `#(1 1 2 2)`; `#(5 5 5)` unchanged. Sort a `copy-seq` of each input |
| `sorts-work-in-place-and-return-the-vector` | the result is `eq` to the argument *and* the argument is now sorted |
| `sorts-respect-the-predicate` | `#'>` gives descending order; `#'string<` sorts strings |
| `sorts-respect-the-key` | `:key #'length` on strings; `:key #'car` with `#'>` on a vector of conses |
| `sorts-honor-fill-pointers` | on `(make-array 5 :adjustable t :fill-pointer 3 :initial-contents '(3 2 1 0 0))` only the first three elements are sorted, giving `(1 2 3)` |

`C-c C-c` each, then `(run! 'sorting-suite)`. Every check fails, with
*undefined function* errors: the functions are exported but not defined.

**Checkpoint:** five tests exist and fail for the right reason.

---

## Part 2: Insertion sort

Insertion sort works the way many people sort a hand of cards. Keep the
front of the vector sorted; take the next element and slide it left past
every larger neighbor until it sits in the right place.

```
  start:    3 | 1 2          the bar marks the sorted part
  take 1:   3 1 2   shift 3 right, drop 1 into the gap:   1 3 | 2
  take 2:   1 3 2   shift 3 right, drop 2 into the gap:   1 2 3
```

Before you write it, add the random test, which is the strongest test in
the file:

```lisp
(test sorts-match-cl-sort-on-random-vectors
  (let ((state (sb-ext:seed-random-state 2024)))
    (dolist (name *sorters*)
      (dotimes (trial 100)
        (let* ((input (random-int-vector (random 40 state) 15 state))
               (expected (sort (copy-seq input) #'<))
               (actual (funcall name (copy-seq input) #'<)))
          (is (equalp expected actual)
              "~a gave ~s for ~s" name actual input))))))
```

Each trial sorts a random vector (lengths from 0 to 39, values below 15,
so there are plenty of empty vectors, single elements and duplicates) with
CL's `sort` and with your function, and compares. The seed is fixed, so a
failure shows up on every run, with the offending input in the message.

**Implement `insertion-sort`.** To focus on one function at a time,
narrow the list at the REPL, in the `DS-ALGO/TESTS` package (this changes
the image only, not the file):

```lisp
(setf *sorters* '(insertion-sort))
```

What the function needs to do:

- Loop over positions 1 up to (not including) the length. Position 0 is
  a sorted prefix of length one already.
- For each, remember the element at that position, then walk an index
  leftward while there is something to the left *and* the remembered
  element must come before it (by `predicate` on `key`). Each time, move
  the left neighbor one slot right.
- Write the remembered element into the gap where the walk stopped.
- Return `vector`.
- Write a docstring that says it is stable and modifies its argument.

Two details decide whether it passes. The "something to the left" test
must be checked *before* the element is read (what happens to `aref` at
index -1?). And shift only when the remembered element is *strictly*
before its neighbor, never when they are equal. Part 4 shows why.

`C-c C-c` it and `(run! 'sorting-suite)` until green.

**Checkpoint:** all tests pass with `*sorters*` set to `(insertion-sort)`.

---

## Part 3: Break it on purpose

Using the debugger on a bug you made deliberately is the cheapest way to
get used to it. Set it up as in Topic 0:

```lisp
(setf fiveam:*on-error* :debug)
```

1. In `insertion-sort`, temporarily remove the check that stops the
   leftward walk at the start of the vector, so the walk can reach index
   -1. Compile with **`C-u C-c C-c`** so the locals are visible.
2. `(run! 'sorts-small-known-cases)`. The debugger opens with:

   ```
   Invalid index -1 for (SIMPLE-VECTOR 3), should be a non-negative
   integer below 3.
   ```

   SBCL checks array bounds by default, so a bad index is an error you
   can read, not memory corruption.
3. Find the `INSERTION-SORT` frame in the backtrace. Its arguments show
   the vector as it is at the moment of the crash, for example
   `#(3 3 2)`: one element has been shifted and the gap hasn't been
   filled. That picture is the algorithm, caught mid-step.
4. `t` on the frame to see the locals; `e` to evaluate `(aref vector 0)`
   or a comparison inside it. Which element is waiting in a local
   variable, and where was it supposed to go?
5. Put the check back, `C-c C-c`, and invoke `[RETEST]` in the debugger,
   as you did in Topic 0.
6. Set FiveAM back: `(setf fiveam:*on-error* nil)`.

**Checkpoint:** `sorts-small-known-cases` is green again and you can say
what the vector looked like when it crashed.

---

## Part 4: Selection sort, and what "stable" costs

First, the tests. Two more, which apply to every sort:

- `sorts-are-permutations-and-ordered-by-key`: for 50 random trials,
  build a vector of pairs `(key . serial)` where the key is a random
  number below 5 (lots of ties) and the serial is the position in the
  input (`(map 'vector #'cons keys serials)` builds them). Sort a copy by
  `#'<` with `:key #'car`. Check that the keys of the result are in order
  (compare `(map 'list #'car output)` with the sorted keys of the input)
  and that no pair was lost or duplicated (the sorted serials of the
  output are exactly `0 ... n-1`).
- `stable-sorts-keep-equal-elements-in-order`: the same input, but loop
  over `*stable-sorters*` and compare with `stable-sort` on the same key,
  using `equalp` on the whole vectors.

Why not compare every sort with `sort` here? Because with many equal keys,
a correct unstable sort may order the ties differently from `sort`, and
the test would fail for no good reason. The first test checks only what
*every* correct sort promises; the second checks the extra promise made
by the stable ones.

**Implement `selection-sort`.** Widen the list again:

```lisp
(setf *sorters* '(insertion-sort selection-sort))
```

The algorithm: for each position `i` except the last, scan the rest of
the vector for the element that should come first (the one no other
element is before), and swap it into position `i` with `rotatef`. Skip the
swap when it is already there. It does at most n-1 swaps, which is why it
is the choice when writes are expensive.

**An experiment.** Run this:

```lisp
(selection-sort (vector '(1 . :a) '(1 . :b) '(0 . :c)) #'< :key #'car)
```

You should get `#((0 . :C) (1 . :B) (1 . :A))`. `:A` was first among the
ones with key 1, and now it's last. The long-distance swap that put `(0 .
:C)` in front moved `(1 . :A)` past its equal. That is why it isn't
stable, and why it isn't in `*stable-sorters*`.

To see the test catch it, temporarily add `selection-sort` to
`*stable-sorters*` (REPL only) and run the stability test: it should
fail, and the failure message prints the input that broke it. Restore
the list afterward by re-evaluating its `defparameter` with `C-c C-c`.

**Checkpoint:** insertion and selection sort pass everything; selection
sort fails the stability test, as it should.

---

## Part 5: Bubble sort

Bubble sort repeatedly walks the vector comparing neighbors and swapping
any pair that is out of order. After the first pass the last element is
in its final place, after the second pass the next-to-last, and so on, so
each pass can stop one position earlier than the last. Add one more
trick: if a whole pass makes no swaps, the vector is sorted, and you can
stop.

Restore `*sorters*` (re-evaluate its `defparameter` with `C-c C-c`), so
that all three are tested.

**Implement `bubble-sort`**, with a docstring. It needs an outer loop whose
end position shrinks (that's what `downfrom ... above` is for), an inner
loop over neighbor pairs up to that end, a flag recording whether this pass
swapped, and an early `(return)` when it didn't. Swap only when the
*later* element is strictly before the earlier one; with `>=` semantics
you would break stability.

Think about whether the flag version beats the plain one on a sorted
vector, and by how much. (Then try it in Going further.)

**Checkpoint:** `(run! 'sorting-suite)` is green with all three in
`*sorters*`.

---

## Part 6: Watch the quadratic

Sorting n elements with these sorts takes about n squared steps. Don't
take that on faith. In the test package REPL:

```lisp
(defun time-sort (sorter n)
  (let ((v (random-int-vector n 1000000 (sb-ext:seed-random-state 1))))
    (time (funcall sorter v #'<))
    nil))

(time-sort 'insertion-sort 2000)
(time-sort 'insertion-sort 4000)
(time-sort 'insertion-sort 8000)
```

`time` prints, among other things, the seconds of real time. Doubling n
should multiply the time by roughly 4. On the machine these lessons were
checked on, insertion sort took about 13, 55 and 210 milliseconds for
2000, 4000 and 8000 elements, with selection sort and bubble sort slower
still (bubble sort took more than twice as long as insertion sort). Your numbers will differ; the ratio
is the point. Compare all three, then compare with the built-in
(`(time (sort v #'<))`), which will make them look silly.

(Your test file shouldn't contain `time-sort`; it's a REPL experiment. If
you typed it into the file, delete it.)

---

## Part 7: Prove it from files, then commit

```sh
make test
```

It must pass in a fresh image. Check the `.asd` order, that `*sorters*`
lists all three in the file, and that no `break` or leftover experiment
remains. Then commit: one commit for the whole topic.

## Going further

- **Count comparisons.** Pass a predicate that increments a counter (a
  closure over a variable) and report the count for sorted, reversed and
  random input. Insertion sort should make about n comparisons on sorted
  input and about n squared over 2 on reversed. Does your bubble sort
  with the early exit match?
- **Binary insertion sort.** Find the insertion point with binary search
  (you'll write one in Topic 5), then shift. How many comparisons does it
  save? How many writes?
- **Cocktail shaker sort.** Bubble sort that alternates direction.
- **Shell sort.** Insertion sort over elements `gap` apart, with
  shrinking gaps. It's the first sort to beat quadratic time and it's
  only a few lines more than insertion sort.
- **Sort a list.** `insertion-sort` on a list needs `nth`, which is slow.
  What would insertion sort look like if it built a new sorted list
  instead?

## Definition of done

- [ ] `insertion-sort`, `selection-sort` and `bubble-sort` are exported,
      have docstrings, sort in place and return their argument.
- [ ] Tests cover empty, single element, already sorted, reversed,
      duplicates, a custom predicate, a `:key`, a fill-pointer vector,
      and random input against CL (`sort` and `stable-sort`).
- [ ] The two stable sorts are tested for stability; selection sort is
      documented as not stable.
- [ ] `*sorters*` and `*stable-sorters*` hold symbols, not function
      objects.
- [ ] No debugging leftovers: no `break`, no `time-sort`, and
      `fiveam:*on-error*` isn't set in any file.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Add these to the end of the `:export` list, before the closing
parentheses.

```lisp
   ;; sorting
   #:insertion-sort
   #:selection-sort
   #:bubble-sort
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In `ds-algo`, after the last existing component:

```lisp
(:file "sorting")
```

In `ds-algo/tests`, after the last existing component:

```lisp
(:file "sorting-tests")
```
</details>

<details><summary><code>src/sorting.lisp</code></summary>

```lisp
;;;; sorting.lisp --- sorting algorithms on vectors

(in-package :ds-algo)

(defun insertion-sort (vector predicate &key (key #'identity))
  "Sort VECTOR in place by PREDICATE on KEY of each element, and return it.
Stable. Takes O(n^2) comparisons in the worst case, O(n) if already sorted."
  (loop for i from 1 below (length vector)
        do (let ((item (aref vector i))
                 (j (1- i)))
             ;; Shift larger elements right until ITEM's slot is found.
             (loop while (and (>= j 0)
                              (funcall predicate
                                       (funcall key item)
                                       (funcall key (aref vector j))))
                   do (setf (aref vector (1+ j)) (aref vector j))
                      (decf j))
             (setf (aref vector (1+ j)) item)))
  vector)

(defun selection-sort (vector predicate &key (key #'identity))
  "Sort VECTOR in place by PREDICATE on KEY of each element, and return it.
Not stable. Always O(n^2) comparisons, but at most n-1 swaps."
  (loop for i from 0 below (1- (length vector))
        do (let ((best i))
             (loop for j from (1+ i) below (length vector)
                   do (when (funcall predicate
                                     (funcall key (aref vector j))
                                     (funcall key (aref vector best)))
                        (setf best j)))
             (unless (= best i)
               (rotatef (aref vector i) (aref vector best)))))
  vector)

(defun bubble-sort (vector predicate &key (key #'identity))
  "Sort VECTOR in place by PREDICATE on KEY of each element, and return it.
Stable. Stops early when a full pass makes no swaps."
  (loop for end downfrom (1- (length vector)) above 0
        do (let ((swapped nil))
             (loop for j from 0 below end
                   do (when (funcall predicate
                                     (funcall key (aref vector (1+ j)))
                                     (funcall key (aref vector j)))
                        (rotatef (aref vector j) (aref vector (1+ j)))
                        (setf swapped t)))
             (unless swapped
               (return))))
  vector)
```

Notes. In `insertion-sort` the inner `loop` tests `(>= j 0)` before it
reads `(aref vector j)`: `and` stops at the first false, so the read never
happens at index -1. Using `<` rather than `<=` (shift only when the item
is strictly before its neighbor) is what keeps it stable. In
`selection-sort`, the swap across a distance is what breaks stability.
`bubble-sort`'s `downfrom ... above 0` shrinks the unsorted region by one
each pass, and the `swapped` flag allows the early `(return)`.
</details>

<details><summary><code>tests/sorting-tests.lisp</code></summary>

```lisp
;;;; sorting-tests.lisp --- tests for sorting and searching

(in-package :ds-algo/tests)

(def-suite sorting-suite :in all-tests :description "Sorting tests.")
(in-suite sorting-suite)

;;; Symbols, not #'function objects: a symbol always names the *current*
;;; definition, so recompiling a sort in a live image is picked up.
(defparameter *sorters* '(insertion-sort selection-sort bubble-sort)
  "Every sorting function with the lambda list (vector predicate &key key).")

(defparameter *stable-sorters* '(insertion-sort bubble-sort)
  "The members of *SORTERS* that keep equal elements in their original order.")

(defun random-int-vector (n limit state)
  "A fresh simple-vector of N random integers below LIMIT."
  (let ((v (make-array n)))
    (dotimes (i n v)
      (setf (aref v i) (random limit state)))))

(test sorts-handle-empty-and-single-element
  (dolist (name *sorters*)
    (is (equalp #() (funcall name (vector) #'<)) "~a on an empty vector" name)
    (is (equalp #(7) (funcall name (vector 7) #'<)) "~a on one element" name)))

(test sorts-small-known-cases
  (dolist (name *sorters*)
    (dolist (case '((#(3 1 2) #(1 2 3))
                    (#(1 2 3) #(1 2 3))
                    (#(3 2 1) #(1 2 3))
                    (#(2 1 2 1) #(1 1 2 2))
                    (#(5 5 5) #(5 5 5))))
      (destructuring-bind (input expected) case
        (is (equalp expected (funcall name (copy-seq input) #'<))
            "~a on ~s" name input)))))

(test sorts-work-in-place-and-return-the-vector
  (dolist (name *sorters*)
    (let* ((v (vector 3 1 2))
           (result (funcall name v #'<)))
      (is (eq v result) "~a must return its argument" name)
      (is (equalp #(1 2 3) v) "~a must modify its argument" name))))

(test sorts-respect-the-predicate
  (dolist (name *sorters*)
    (is (equalp #(3 2 1) (funcall name (vector 2 3 1) #'>)) "~a with >" name)
    (is (equalp #("a" "bb" "ccc")
                (funcall name (vector "ccc" "a" "bb") #'string<))
        "~a with string<" name)))

(test sorts-respect-the-key
  (dolist (name *sorters*)
    (is (equalp #("a" "bb" "ccc")
                (funcall name (vector "ccc" "a" "bb") #'< :key #'length))
        "~a with :key length" name)
    (is (equalp #((3 . :c) (2 . :b) (1 . :a))
                (funcall name (vector '(2 . :b) '(1 . :a) '(3 . :c))
                         #'> :key #'car))
        "~a with :key car" name)))

(test sorts-match-cl-sort-on-random-vectors
  (let ((state (sb-ext:seed-random-state 2024)))
    (dolist (name *sorters*)
      (dotimes (trial 100)
        (let* ((input (random-int-vector (random 40 state) 15 state))
               (expected (sort (copy-seq input) #'<))
               (actual (funcall name (copy-seq input) #'<)))
          (is (equalp expected actual)
              "~a gave ~s for ~s" name actual input))))))

(test sorts-are-permutations-and-ordered-by-key
  ;; Pairs (key . serial) with many equal keys. Any correct sort must
  ;; order by key and keep every pair; only stable sorts must also keep
  ;; equal keys in serial order (see the next test).
  (let ((state (sb-ext:seed-random-state 99)))
    (dolist (name *sorters*)
      (dotimes (trial 50)
        (let* ((n (random 40 state))
               (input (map 'vector #'cons
                           (random-int-vector n 5 state)
                           (loop for i below n collect i)))
               (output (funcall name (copy-seq input) #'< :key #'car)))
          (is (equal (map 'list #'car output)
                     (sort (map 'list #'car input) #'<))
              "~a: keys out of order for ~s" name input)
          (is (equal (loop for i below n collect i)
                     (sort (map 'list #'cdr output) #'<))
              "~a lost or duplicated an element of ~s" name input))))))

(test stable-sorts-keep-equal-elements-in-order
  (let ((state (sb-ext:seed-random-state 7)))
    (dolist (name *stable-sorters*)
      (dotimes (trial 50)
        (let* ((n (random 40 state))
               (input (map 'vector #'cons
                           (random-int-vector n 5 state)
                           (loop for i below n collect i)))
               (expected (stable-sort (copy-seq input) #'< :key #'car)))
          (is (equalp expected (funcall name (copy-seq input) #'< :key #'car))
              "~a is not stable on ~s" name input))))))

(test sorts-honor-fill-pointers
  (dolist (name *sorters*)
    (let ((v (make-array 5 :adjustable t :fill-pointer 3
                           :initial-contents '(3 2 1 0 0))))
      (funcall name v #'<)
      (is (equal '(1 2 3) (coerce v 'list)) "~a on a fill-pointer vector" name))))
```

Selection sort fails `stable-sorts-keep-equal-elements-in-order`
if you add it to `*stable-sorters*`: try it.
</details>

## Next

[Topic 5](topic-05-merge-and-quick-sort.md): merge sort, quicksort and
binary search: recursion on index ranges, and what makes O(n log n)
possible.

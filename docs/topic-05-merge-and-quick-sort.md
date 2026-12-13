# Topic 5: Merge sort, quicksort and binary search

The sorts from Topic 4 take quadratic time: ten times the data, a hundred
times the work. Merge sort and quicksort get that down to roughly n log n
by *dividing*: split the problem, solve the halves, put the answers
together. Both are recursive, and both are written here over **index
ranges** of one vector rather than by building smaller vectors, which is
the new technique. Then you'll write binary search, the reason to keep
data sorted in the first place.

Read the [introduction](introduction.md) first if you haven't. This lesson
continues in `src/sorting.lisp` and `tests/sorting-tests.lisp` from
[Topic 4](topic-04-elementary-sorts.md), and assumes `labels` from Topic 1.

## Goals

By the end you will be able to:

- Write recursion over a half-open index range `[start, end)` and explain
  why that convention avoids off-by-one errors.
- Say what `subseq` and displaced arrays do, and why neither is needed here.
- Use `replace` to copy part of one vector into another.
- Write a stable merge, and explain which comparison makes it stable.
- Write Hoare partitioning for quicksort, and say why it copes with sorted
  input and with many equal elements.
- Write a binary search that keeps a loop invariant, and returns the lowest
  matching index.
- Read the recursion off a debugger backtrace.

## What you'll build

| Function | Notes |
|----------|-------|
| `(merge-sort vector predicate &key key)` | stable; sorts `vector` in place and returns it |
| `(quick-sort vector predicate &key key)` | not stable; in place; returns the vector |
| `(binary-search item vector predicate &key key)` | index of `item` in a sorted vector, or `NIL` |

`merge-sort` and `quick-sort` take the same arguments as the Topic 4 sorts,
so the tests you already have can run against them unchanged.

For `binary-search`, `vector` must already be sorted by `predicate` on
`key`. `item` is compared with `(funcall key element)`, so it is a *key*,
not an element: to find a person in a vector of `("Ann" . 31)` conses by
name, you pass `"Ann"` and `:key #'car`. Two things are "equal" when
neither is before the other. If several elements match, return the lowest
index.

## Concepts

### Half-open ranges

Describe "the part of the vector from `start` up to but not including
`end`" as `[start, end)`. Three facts make this convention pleasant:

- the number of elements is `end - start`;
- the empty range is `start = end`, with no special case;
- two adjacent ranges `[a, m)` and `[m, b)` share no element and together
  cover `[a, b)`, so splitting at `m` is exactly "left part, right part".

`loop for i from start below end` is the half-open range written as a
loop. The middle of a range is `(floor (+ start end) 2)`. `floor` divides
and rounds down, and returns two values, the quotient and the remainder:

```lisp
(floor 7 2)                     ; => 3, 1
(multiple-value-list (floor 7 2))   ; => (3 1)
```

Only the first value matters here; extra values are quietly dropped when
you use a call as an ordinary argument.

### `subseq`, displaced arrays and `replace`

Three ways to talk about "part of a vector":

```lisp
(defvar *v* (vector 0 1 2 3 4 5))

(subseq *v* 2 5)                ; => #(2 3 4), a COPY
(setf (aref (subseq *v* 2 5) 0) :x)
*v*                             ; => #(0 1 2 3 4 5), unchanged

(defvar *w* (make-array 3 :displaced-to *v* :displaced-index-offset 2))
*w*                             ; => #(2 3 4), a WINDOW onto *v*
(setf (aref *w* 0) :x)
*v*                             ; => #(0 1 :X 3 4 5), it changed
```

`subseq` allocates a new vector and copies; changing the copy leaves the
original alone. A displaced array shares storage: it is a different
*view* of the same elements, offset and shorter. A merge sort that
recursed with `subseq` would allocate on every call, and would sort
copies, not the vector you passed. You'll instead pass `start` and `end`
numbers down the recursion and touch the one vector.

The displaced array has a use in your tests, though: because your sorts
use only `aref` and `length`, they work on a window too, and sorting the
window sorts that slice of the original.

`replace` copies a run of elements from one sequence into another, in
place:

```lisp
(replace (vector 1 2 3 4 5) (vector :a :b) :start1 2)
;; => #(1 2 :A :B 5)       copy all of the source in, starting at index 2
(replace (vector 1 2 3 4 5) (vector :a :b :c :d :e) :start1 1 :start2 3 :end2 5)
;; => #(1 :D :E 4 5)       copy source [3,5) in starting at index 1
```

`:start1`/`:end1` describe the target, `:start2`/`:end2` the source. It
stops at the shorter of the two ranges.

### `loop do ... while`, and plain `loop`

In Topic 4, `while` came first and tested before the body. Put `do` first
and the body runs once before the test: a do-while.

```lisp
(let ((i 0)) (loop do (incf i) while (< i 0)) i)   ; => 1
```

A `loop` with no keywords at all, `(loop form1 form2 ...)`, repeats its
body until something calls `(return ...)`. You'll want both when you write
partitioning.

### `labels`, closures and shared state

Recall `labels` from Topic 1: local functions that can call each other
and themselves. A local function can also see the variables of the function
around it. That is how `merge-sort` can pass only `start` and `end` down
the recursion: `vector`, `predicate`, `key` and a scratch buffer are
simply in scope.

### Divide and conquer, and why n log n

Merge sort splits a range in half until it's down to one element (already
sorted), then merges neighboring sorted ranges on the way back up:

```
 [5 4 3 2 1 0]                  split
 [5 4 3]   [2 1 0]              split
 [5] [4 3]  [2] [1 0]           split
 [5] [3 4]  [2] [0 1]           merged: each merge touches n elements
 [3 4 5]    [0 1 2]             merged
 [0 1 2 3 4 5]                  merged
```

Halving takes about log2(n) levels, and each level merges n elements in
total, so the work is about n log n: for a million elements, about 20
million steps rather than a trillion.

Quicksort does the same shape of work in the other order: pick a *pivot*,
rearrange so everything before the pivot's final position is no bigger and
everything after is no smaller (**partition**), then sort the two sides.
Nothing needs merging, so it needs no scratch space. Its weakness is the
pivot: a pivot that keeps landing near the smallest or largest element
produces lopsided splits, and the cost drifts toward n squared.

### Binary search

To find something in a sorted vector, look at the middle. If the target
is before it, discard the middle and everything after; otherwise discard
the middle and everything before. Each step halves what's left, so a million
elements take about 20 comparisons. The code is short and famously easy
to get subtly wrong, so you'll write down an **invariant**, a sentence
that is true before and after every trip around the loop, and make the code
maintain it.

---

## Setup

No new files. In `src/package.lisp`, add to the end of the `:export` list:

```lisp
   ;; merge sort, quicksort, binary search
   #:merge-sort
   #:quick-sort
   #:binary-search
```

`C-c C-c` the `defpackage` form. New code goes at the end of
`src/sorting.lisp`; new tests at the end of `tests/sorting-tests.lisp`.

---

## Part 1: Put the new sorts under the old tests

Your Topic 4 tests loop over `*sorters*` and `*stable-sorters*`. Add the
new functions to them, in the file:

- `*sorters*` gains `merge-sort` and `quick-sort`.
- `*stable-sorters*` gains `merge-sort`.

`C-c C-c` both `defparameter` forms and run `(run! 'sorting-suite)`.
Everything fails for the new names (undefined functions), and for nothing
else: that is the red. Every existing test now applies to the new sorts.

To work on one function at a time, narrow the list at the REPL when you
get there, as in Topic 4: `(setf *sorters* '(merge-sort))`. Re-evaluate
the `defparameter` to restore it.

Then add tests the elementary sorts didn't need.

**Large and awkward inputs.** Write `sorts-handle-larger-inputs`. For
each of `merge-sort` and `quick-sort`, with `n` = 5000, check that it
sorts: an already sorted vector (0 up to n-1), the same vector reversed
(`reverse` makes a copy), a vector of n equal elements, and a vector of
random integers below 1000 (compare with `sort`). These are the inputs
that make a careless quicksort run slowly or overflow the stack.

**A window onto a vector.** Write this one yourself from the description,
then compare with the Solutions: for each of the two sorts, make
`(vector 9 8 7 6 5 4 3)`, make a displaced array of length 3 into it at
offset 2, sort the displaced array with `#'<`, and check that the original
vector is now `#(9 8 5 6 7 4 3)`. Only the slice at indexes 2 to 4 moves.
(This also catches any code that wrongly assumes it is working on indexes
starting at 0 of a real vector.)

**Checkpoint:** `(run! 'sorting-suite)` fails for exactly the new
functions, in the old tests and the new ones.

---

## Part 2: Merge sort

Narrow the list: `(setf *sorters* '(merge-sort))`.

Design before typing. `merge-sort` is one function with local helpers in
a `labels`:

- a **buffer** the same length as `vector`, allocated once, before any
  recursion;
- a recursive local function `(sort-range start end)` that does nothing
  when the range has fewer than two elements, and otherwise finds the
  middle, sorts both halves, and merges them;
- a local function `(merge-halves start mid end)` that takes two adjacent
  sorted ranges `[start, mid)` and `[mid, end)` and makes `[start, end)`
  sorted.

For the merge, here is the idea to implement, the one that needs only
half a buffer:

1. Copy the **left** half, `[start, mid)`, into the buffer at the same
   indexes (`replace` does it in one call).
2. Walk three indexes: `i` through the buffered left half, `j` through the
   right half still in `vector`, and `k`, the write position in
   `vector`, starting at `start`.
3. While both halves have elements left, copy the earlier of
   `buffer[i]` and `vector[j]` to `vector[k]` and advance that index and
   `k`. Because the left half is safely in the buffer, writing at `k`
   never overwrites a right-half element that hasn't been read yet (`k`
   never gets ahead of `j`).
4. When the right half runs out first, copy what remains of the buffered
   left half. When the left half runs out first, you're done: the rest of
   the right half is already where it belongs.

**Stability** lives in step 3's tie-break. Take from the right half only
when the right element is *strictly* before the left one, and from the
left otherwise. Equal elements then come out left first, which is their
original order. Flip it and the stability test fails.

Write the function with a docstring (stable, in place, uses a scratch
buffer of the same length, returns the vector). `C-c C-c` and run the
suite.

**Checkpoint:** all tests pass with `*sorters*` set to `(merge-sort)`.

---

## Part 3: Read the recursion in the debugger

Recursion is easiest to understand by stopping in the middle of it.

1. In `merge-sort`, put this as the first form in the body of
   `sort-range` (use your own name for the function):

   ```lisp
   (when (and (= start 4) (= end 6))
     (break "range ~a to ~a" start end))
   ```

2. Compile with **`C-u C-c C-c`** (the prefix keeps arguments and locals
   available), and run `(merge-sort (vector 5 4 3 2 1 0) #'<)`.
3. The debugger opens. The top of the backtrace looks like this (with
   the SLIME and SBCL machinery above it and below it):

   ```
   ((LABELS SORT-RANGE :IN MERGE-SORT) 4 6)
   ((LABELS SORT-RANGE :IN MERGE-SORT) 3 6)
   ((LABELS SORT-RANGE :IN MERGE-SORT) 0 6)
   (MERGE-SORT #(5 4 3 2 1 0) ...)
   ```

   Read it from the bottom: the whole range `[0, 6)`, then its right
   half `[3, 6)`, then the right half of that, `[4, 6)`. Each frame is one
   level of the recursion and its `start` and `end` are the arguments. If
   your split differs (say you round the middle up), the numbers
   differ, but the shape is the same.
4. Move to the middle frame (`n`/`p`). Press `e` and evaluate
   `(subseq vector start end)` to see the part of the vector that frame
   is responsible for. Do the same in the frame above and below. The
   ranges nest, and the vector is one shared object.
5. Press `c` to continue (the `[CONTINUE]` restart from `break`). Remove
   the `break` and recompile.

The depth of the backtrace here is the depth of the recursion: about
log2 n for merge sort. Remember this picture for quicksort, whose depth
depends on the pivots.

**Checkpoint:** you can point at a frame and say which part of the vector
it is working on.

---

## Part 4: Quicksort

Narrow the list again: `(setf *sorters* '(quick-sort))`. The tests you
wrote in Part 1 are ready.

`quick-sort` is also a `labels` over index ranges, but this time the
ranges are **inclusive** at both ends, `[lo, hi]`, because that is how the
classic partition scheme is stated. When one function uses half-open
ranges and another inclusive ones, write which at the top of each; mixing
them up is the classic off-by-one.

The scheme is Hoare's partition:

1. Take the **pivot** to be the key of the element in the middle of the
   range, `(floor (+ lo hi) 2)`. (Take the key's value, not the position:
   elements will be swapped around it.)
2. Set `i` to one before `lo` and `j` to one after `hi`.
3. Repeat forever:
   - Move `i` right until the element at `i` is **not** before the pivot.
     (Increment first, then test: use `loop do ... while`.)
   - Move `j` left until the pivot is **not** before the element at `j`.
   - If `i` has reached or passed `j`, stop and return `j`.
   - Otherwise swap the elements at `i` and `j` with `rotatef`.
4. The recursive function `(sort-range lo hi)` does nothing if `lo` is not
   less than `hi`; otherwise it partitions to get `p` and sorts `[lo, p]`
   and `[p+1, hi]`.

Call it with `lo` = 0 and `hi` = the last index, `(1- (length vector))`.
(For an empty vector that's -1, and `(< 0 -1)` is false, so it does
nothing.)

Things worth noticing as you write it:

- The two scanning loops stop on elements that are *equal* to the pivot.
  That looks wasteful, since it swaps equal elements, but it is what keeps
  the two sides balanced when there are many duplicates. Test your sorter
  on n equal elements to see it work.
- Why the middle element? On a vector that is already sorted or reversed,
  the middle is the median, so the split is perfectly balanced. The test
  on sorted input is what would fail, by running very slowly, with a
  pivot that is always the first or last element.
- Why can't this loop run off the end of the vector? Work out why `i`
  must stop at or before the pivot's own position, and `j` too. It's the
  kind of argument you'd write in a comment.

Write it with a docstring that says it is **not** stable.

**Checkpoint:** all tests pass with `*sorters*` set to `(quick-sort)`.
Then restore the full list (re-evaluate the `defparameter`) and run
everything: five sorts, one set of tests.

### Experiment: what the pivot buys you

Temporarily change the pivot to the element at `lo`. Everything still
passes, because it's still a correct sort. Now time it on sorted input
(in the test package REPL):

```lisp
(let ((v (make-array 20000)))
  (dotimes (i 20000) (setf (aref v i) i))
  (time (quick-sort v #'<)))
```

With the middle pivot, 20000 sorted elements take a few milliseconds.
With the first element as pivot, every partition peels off a single
element and the work is quadratic: about a second and a half on the
machine these lessons were checked on. A correct but slow algorithm is
exactly what a unit test on a short vector won't catch, which is why Part 1
had a large sorted input and why you'd *time* things you care about.
Put the middle pivot back.

---

## Part 5: Binary search

Tests first. Write these in `tests/sorting-tests.lisp`; use a vector like
`(vector 1 3 5 7 9 11)` where it helps (every present value, and a value
in every gap, below the start and above the end):

| Test | Checks |
|------|--------|
| `binary-search-finds-every-element` | for each index `i`, searching for `(aref v i)` returns `i` |
| `binary-search-reports-misses-as-nil` | `0 2 4 6 8 10 12` are all absent, and the result is `NIL` |
| `binary-search-edge-cases` | empty vector; one element found; one element, target after it; one element, target before it |
| `binary-search-returns-the-lowest-index-among-duplicates` | `(vector 1 2 2 2 2 3)` finds 2 at index 1; `(vector 5 5 5 5)` finds 5 at index 0 |
| `binary-search-uses-predicate-and-key` | a descending vector with `#'>`; a vector of `(name . age)` conses sorted by name, searched by name with `#'string<` and `:key #'car`, including a name that's absent |
| `binary-search-agrees-with-position-on-random-vectors` | for 100 random vectors (sort each with your `merge-sort`) and every target from 0 to 20, `(position target v)` equals your result. `position` finds the first match, which is the same as "lowest index" |

`C-c C-c` them; they fail with an undefined function.

**Implement `binary-search`.** Use two indexes, `lo` and `hi`, as a
half-open range `[lo, hi)` of candidates, starting as the whole vector.
The invariant to maintain:

> Every element before `lo` is before `item`. Every element from `hi`
> onward is not before `item`.

Loop while the range is not empty. Look at the middle element. If its key
is before `item`, then it and everything before it are before `item`, so
`lo` moves past it. Otherwise it and everything after it are not before
`item`, so `hi` becomes the middle. The range shrinks every time, so it
terminates.

When the loop ends, `lo` equals `hi`, and the invariant says `lo` is the
first position whose key is not before `item`. That's the only place
`item` could be. It's there if `lo` is inside the vector *and* `item` is
not before the element at `lo` (so they're equal). If so, return `lo`;
otherwise return `NIL`. And because `lo` is the *first* such position,
the lowest-index rule comes for free.

Write it with a docstring that says the vector must be sorted by the same
predicate and key.

Then count the comparisons. In the REPL, pass a predicate that counts its
calls (a closure over a counter) and search a sorted vector of a million
even numbers for its last element. You should see about 20, not a million.
(Measured here: 21.)

**Checkpoint:** the six binary-search tests pass.

---

## Part 6: Race them

In the test package REPL, using your `random-int-vector`:

```lisp
(defun time-sort (sorter n)
  (let ((v (random-int-vector n 1000000 (sb-ext:seed-random-state 1))))
    (time (funcall sorter v #'<))
    nil))

(time-sort 'insertion-sort 16000)
(time-sort 'merge-sort 16000)
(time-sort 'quick-sort 16000)
(time-sort 'merge-sort 1000000)
(time-sort 'quick-sort 1000000)
```

On the machine these lessons were checked on, 16000 elements took about
850 ms with insertion sort and 3 ms with either of the new sorts; a
million elements took about 300 ms each, close to CL's own `sort` at 230 ms.
Don't try insertion sort on a million: extrapolating the quadratic growth, it would take roughly an hour.
Which of merge sort and quicksort is faster for you? Which allocates?
(Look at the "bytes consed" line.) Delete `time-sort` from the file if you
put it there.

---

## Part 7: Prove it from files, then commit

```sh
make test
```

It must pass in a fresh image. Check that no `break` or experimental pivot
is left behind, that `*sorters*` and `*stable-sorters*` are the full lists
in the file, and commit: one commit for the topic.

## Going further

- **Insertion sort for small ranges.** Make `sort-range` hand ranges of
  fewer than about 10 elements to your Topic 4 insertion sort. Time
  it: this is what production sorts do.
- **Bottom-up merge sort.** No recursion: merge runs of 1, then 2, then 4
  and so on, in a loop.
- **Bound quicksort's stack.** Recurse into the smaller side and loop on
  the larger. Why does this limit the depth to log2 n even with bad pivots?
- **Median of three.** Choose the median of the first, middle and last
  keys as the pivot.
- **Lomuto partition.** The simpler scheme (one scan index, pivot kept at
  the end) is easier to write and quadratic on many equal elements.
  Write it, run the all-equal test, and see.
- **`binary-search` variants.** The "first position not before" result is
  often more useful than the index or `NIL`: it's where you would insert
  the item. Write `(lower-bound item vector predicate &key key)` and
  rebuild `binary-search` on top of it.
- **A sorted insert.** `(sorted-insert item vector predicate)` for an
  adjustable vector with a fill pointer, using binary search to find the
  slot.

## Definition of done

- [ ] `merge-sort`, `quick-sort` and `binary-search` are exported and
      documented, and the docstrings say which is stable and what
      `binary-search` requires of its vector.
- [ ] Tests cover empty, single element, sorted, reversed, all equal,
      duplicates, random input against CL, a predicate and a `:key`, and a
      displaced window, for both new sorts.
- [ ] `binary-search` is tested on every element, every gap, both ends,
      the empty vector, duplicates, a descending vector and a `:key`.
- [ ] Neither sort allocates a vector per recursive call (one buffer for
      merge sort, none for quicksort).
- [ ] No `break` in the code; the pivot is the middle element.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

```lisp
   ;; merge sort, quicksort, binary search
   #:merge-sort
   #:quick-sort
   #:binary-search
```
</details>

<details><summary>New code at the end of <code>src/sorting.lisp</code></summary>

```lisp
(defun merge-sort (vector predicate &key (key #'identity))
  "Sort VECTOR in place by PREDICATE on KEY of each element, and return it.
Stable. O(n log n) comparisons; uses a scratch buffer of the same length."
  (let ((buffer (make-array (length vector))))
    (labels ((before-p (a b)
               (funcall predicate (funcall key a) (funcall key b)))
             (merge-halves (start mid end)
               ;; Merge the sorted ranges [start, mid) and [mid, end).
               ;; Copy the left half out of the way, then merge back into
               ;; VECTOR. Whatever is left of the right half is already
               ;; in place.
               (replace buffer vector :start1 start :start2 start :end2 mid)
               (let ((i start) (j mid) (k start))
                 (loop while (and (< i mid) (< j end))
                       do (if (before-p (aref vector j) (aref buffer i))
                              (progn (setf (aref vector k) (aref vector j))
                                     (incf j))
                              (progn (setf (aref vector k) (aref buffer i))
                                     (incf i)))
                          (incf k))
                 (replace vector buffer :start1 k :start2 i :end2 mid)))
             (sort-range (start end)
               (when (> (- end start) 1)
                 (let ((mid (floor (+ start end) 2)))
                   (sort-range start mid)
                   (sort-range mid end)
                   (merge-halves start mid end)))))
      (sort-range 0 (length vector))
      vector)))

(defun quick-sort (vector predicate &key (key #'identity))
  "Sort VECTOR in place by PREDICATE on KEY of each element, and return it.
Not stable. Average O(n log n); Hoare partitioning with a middle pivot, so
sorted input and many duplicates are fine."
  (labels ((partition (lo hi)
             ;; Rearrange [lo, hi] and return an index P with lo <= P < hi
             ;; such that everything in [lo, P] is not after the pivot and
             ;; everything in [P+1, hi] is not before it.
             (let ((pivot (funcall key (aref vector (floor (+ lo hi) 2))))
                   (i (1- lo))
                   (j (1+ hi)))
               (loop
                 (loop do (incf i)
                       while (funcall predicate (funcall key (aref vector i)) pivot))
                 (loop do (decf j)
                       while (funcall predicate pivot (funcall key (aref vector j))))
                 (when (>= i j)
                   (return j))
                 (rotatef (aref vector i) (aref vector j)))))
           (sort-range (lo hi)
             (when (< lo hi)
               (let ((p (partition lo hi)))
                 (sort-range lo p)
                 (sort-range (1+ p) hi)))))
    (sort-range 0 (1- (length vector)))
    vector))

(defun binary-search (item vector predicate &key (key #'identity))
  "Return the index of ITEM in VECTOR, or NIL if it is not there.
VECTOR must already be sorted by PREDICATE on KEY. ITEM is compared with the
result of calling KEY on each element, so it is a key, not an element. If
several elements match, the lowest index is returned. O(log n)."
  (let ((lo 0)
        (hi (length vector)))
    ;; Invariant: everything before LO is less than ITEM, and everything
    ;; from HI on is not less than ITEM.
    (loop while (< lo hi)
          do (let ((mid (floor (+ lo hi) 2)))
               (if (funcall predicate (funcall key (aref vector mid)) item)
                   (setf lo (1+ mid))
                   (setf hi mid))))
    (when (and (< lo (length vector))
               (not (funcall predicate item (funcall key (aref vector lo)))))
      lo)))
```

Notes. In `merge-halves`, `before-p` is called with the right element
first, so ties go to the left element: that is the stability rule. The
last `replace` copies the unfinished remainder of the left half (if the
right half ran out first, this is the work; if the left half ran out, `i`
equals `mid` and it copies nothing). In `quick-sort`'s `partition`,
`pivot` is a *key value* taken before any swaps, and the scanning loops
stop on elements equal to it. In `binary-search`, after the loop `lo` is
the first position whose key is not before `item`.
</details>

<details><summary>Changes to <code>tests/sorting-tests.lisp</code></summary>

Replace the two parameters at the top:

```lisp
(defparameter *sorters*
  '(insertion-sort selection-sort bubble-sort merge-sort quick-sort)
  "Every sorting function with the lambda list (vector predicate &key key).")

(defparameter *stable-sorters* '(insertion-sort bubble-sort merge-sort)
  "The members of *SORTERS* that keep equal elements in their original order.")
```

and add at the end of the file:

```lisp
;;; Topic 5: merge sort, quicksort, binary search

(test sorts-handle-larger-inputs
  ;; Sorted, reversed, all-equal and random input of a size that would
  ;; blow the stack or take forever if a sort degenerated. Only the
  ;; O(n log n) sorts are tried here.
  (let ((state (sb-ext:seed-random-state 5))
        (n 5000))
    (dolist (name '(merge-sort quick-sort))
      (let ((sorted (make-array n)))
        (dotimes (i n)
          (setf (aref sorted i) i))
        (is (equalp sorted (funcall name (copy-seq sorted) #'<))
            "~a on sorted input" name)
        (is (equalp sorted (funcall name (reverse sorted) #'<))
            "~a on reversed input" name)
        (is (equalp (make-array n :initial-element 4)
                    (funcall name (make-array n :initial-element 4) #'<))
            "~a on all-equal input" name)
        (let ((v (random-int-vector n 1000 state)))
          (is (equalp (sort (copy-seq v) #'<) (funcall name v #'<))
              "~a on random input" name))))))

(test merge-sort-and-quick-sort-work-on-part-of-a-vector
  ;; A displaced array is a window onto another array: sorting the window
  ;; sorts that slice of the original and nothing else.
  (dolist (name '(merge-sort quick-sort))
    (let* ((v (vector 9 8 7 6 5 4 3))
           (window (make-array 3 :displaced-to v :displaced-index-offset 2)))
      (funcall name window #'<)
      (is (equalp #(9 8 5 6 7 4 3) v) "~a on a displaced window" name))))

(test binary-search-finds-every-element
  (let ((v (vector 1 3 5 7 9 11)))
    (dotimes (i (length v))
      (is (= i (binary-search (aref v i) v #'<))))))

(test binary-search-reports-misses-as-nil
  (let ((v (vector 1 3 5 7 9 11)))
    (dolist (missing '(0 2 4 6 8 10 12))
      (is (null (binary-search missing v #'<)) "~a is not in ~s" missing v))))

(test binary-search-edge-cases
  (is (null (binary-search 1 (vector) #'<)))
  (is (= 0 (binary-search 1 (vector 1) #'<)))
  (is (null (binary-search 2 (vector 1) #'<)))
  (is (null (binary-search 0 (vector 1) #'<))))

(test binary-search-returns-the-lowest-index-among-duplicates
  (let ((v (vector 1 2 2 2 2 3)))
    (is (= 1 (binary-search 2 v #'<))))
  (is (= 0 (binary-search 5 (vector 5 5 5 5) #'<))))

(test binary-search-uses-predicate-and-key
  (is (= 1 (binary-search 3 (vector 5 3 1) #'>)))
  (let ((people (vector '("Ann" . 31) '("Bob" . 25) '("Cy" . 40))))
    (is (= 2 (binary-search "Cy" people #'string< :key #'car)))
    (is (null (binary-search "Bo" people #'string< :key #'car)))))

(test binary-search-agrees-with-position-on-random-vectors
  (let ((state (sb-ext:seed-random-state 11)))
    (dotimes (trial 100)
      (let ((v (merge-sort (random-int-vector (random 30 state) 20 state) #'<)))
        (dotimes (target 21)
          (is (eql (position target v) (binary-search target v #'<))
              "searching ~a in ~s" target v))))))
```
</details>

## Next

[Topic 6](topic-06-linked-lists.md): linked lists, with CLOS: classes,
generic functions and inheritance.

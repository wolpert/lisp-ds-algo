# Topic 1: List utilities

Lisp is named for its lists, and everything else in this course (stacks,
queues, hash buckets, graph adjacency) leans on them. In this lesson you
rebuild ten list functions from the three primitives underneath every
list: `cons`, `car` and `cdr`. You'll write recursive functions, learn why
some recursion is free and some runs out of stack, and meet the language
features that make functions ordinary values.

Read the [introduction](introduction.md) first if you haven't, and finish
[Topic 0](topic-00-build-and-debug.md): this lesson assumes the stack
changes from Topic 0 are in place and `make test` is green.

## Goals

By the end you will be able to:

- Draw a list as a chain of cons cells and say which functions share
  structure with their input and which build new cells.
- Write a recursive function from a base case and a recursive case, and
  turn it into a tail-recursive one with an accumulator.
- Use `labels` for local helper functions, and `funcall`, `#'` and
  `lambda` to pass functions around.
- Explain why `fold-left` and `fold-right` differ, and why a recursion that
  is fine on 10 elements can crash on 100,000.
- Recognize "Control stack exhausted", and see the difference between a
  tail call and an ordinary call in a backtrace.
- Write tests that compare your function with the CL built-in on random
  inputs.

**What you'll build** (all in `src/lists.lisp`, all exported):

| Function | Does | Example |
|----------|------|---------|
| `(reverse-list list)` | fresh list, elements reversed | `(1 2 3)` gives `(3 2 1)` |
| `(map-list fn list)` | apply `fn` to each element | `(map-list #'1+ '(1 2 3))` gives `(2 3 4)` |
| `(filter predicate list)` | keep elements where `predicate` is true | `(filter #'evenp '(1 2 3 4))` gives `(2 4)` |
| `(fold-left fn initial list)` | combine left to right | `(fold-left #'- 0 '(1 2 3))` gives `-6` |
| `(fold-right fn initial list)` | combine right to left | `(fold-right #'- 0 '(1 2 3))` gives `2` |
| `(take n list)` | first `n` elements, fresh | `(take 2 '(a b c))` gives `(A B)` |
| `(drop n list)` | everything after the first `n` | `(drop 2 '(a b c))` gives `(C)` |
| `(zip list1 list2)` | pair elements up | `(zip '(1 2) '(a b))` gives `((1 A) (2 B))` |
| `(flatten tree)` | all the atoms of a nested list | `(flatten '(1 (2 (3))))` gives `(1 2 3)` |
| `(range start end &optional (step 1))` | numbers from `start` up to, not including, `end` | `(range 0 5)` gives `(0 1 2 3 4)` |

**The rule:** inside `src/lists.lisp`, don't call a CL function that does
the same job (`reverse`, `mapcar`, `remove-if-not`, `reduce`, `subseq`,
`nthcdr`, `append`, `last`, `length`, and so on). Use `cons`, `car`,
`cdr`, `list`, `null`, `atom`, `funcall`, arithmetic and comparisons. The
tests are allowed to use the CL versions: they are your referee.

## Before you start

```sh
make test     # every check should pass
```

---

## Concepts

You can skim this if you know Lisp lists well, but run the examples. They
are short and the rest of the lesson builds on them.

### Cons cells

A *cons cell* is a pair of pointers. `car` is the first, `cdr` is the
second. A *list* is a chain of cells whose last `cdr` is `NIL`.

```lisp
(cons 1 2)                      ; => (1 . 2)         a pair, not a list
(cons 1 (cons 2 (cons 3 nil)))  ; => (1 2 3)
(cons 1 '(2 3))                 ; => (1 2 3)         cons onto the front
(car '(1 2 3))                  ; => 1
(cdr '(1 2 3))                  ; => (2 3)
(cdr '(3))                      ; => NIL             the end of the chain
(car '())                       ; => NIL             car of NIL is NIL
```

`NIL` is both the empty list and false, so `(null x)` is the test for "end
of the list": `(eq nil '())` is `T`.

Two lists can *share* cells. That's cheap, and dangerous if you mutate:

```lisp
(eq (list 1 2) (list 1 2))      ; => NIL   two separate chains
(equal (list 1 2) (list 1 2))   ; => T     same shape and contents
(let* ((a (list 1 2 3))
       (b (cons 0 (cdr a))))    ; b's tail IS a's tail
  (setf (second a) :x)
  b)                            ; => (0 :X 3)
```

Keep this in mind: later you'll decide, function by function, whether the
result is fresh (new cells) or shares structure with the input.

### Recursion, and recursion that is free

A recursive list function has a *base case* (the empty list) and a
*recursive case* (do something with `car`, recurse on `cdr`).

```lisp
(defun count-items (list)
  (if (null list)
      0
      (1+ (count-items (cdr list)))))

(count-items '(a b c))          ; => 3
```

Each call waits for the one below it, adding 1 on the way back, so a list
of N elements uses N stack frames. That's a *non-tail* call: there is work
left to do after it returns.

A *tail call* is the last thing a function does: nothing waits. You get
one by carrying the answer so far in an extra parameter, the
*accumulator*:

```lisp
(defun count-items-acc (list &optional (acc 0))
  (if (null list)
      acc
      (count-items-acc (cdr list) (1+ acc))))

(count-items-acc '(a b c))      ; => 3
```

SBCL turns a tail call into a jump, so this runs in constant stack no
matter how long the list is. (The language standard doesn't promise that;
SBCL does it at its normal settings, as you'll see in Part 4.)

One consequence you'll meet in a minute: if you build a result by consing
onto an accumulator as you walk left to right, the result comes out
*backwards*. That's why the first function you write is `reverse-list`.

### `&optional`

`&optional` in a lambda list makes trailing parameters optional, with a
default:

```lisp
(defun greet (name &optional (greeting "Hello"))
  (format nil "~a, ~a!" greeting name))

(greet "Ada")                   ; => "Hello, Ada!"
(greet "Ada" "Hi")              ; => "Hi, Ada!"
```

(`count-items-acc` above uses it for its accumulator. A public function
shouldn't expose an accumulator like that; the next section shows the
usual fix.)

### `labels`: local recursive functions

`labels` defines functions that are visible only inside its body and may
call themselves. The public function keeps a clean signature, and the
helper carries the accumulator:

```lisp
(labels ((fact (n acc)
           (if (<= n 1)
               acc
               (fact (1- n) (* n acc)))))
  (fact 5 1))                   ; => 120
```

(`flet` is the same without recursion.) A `labels` helper is a *closure*:
it can use the parameters of the function around it, which will matter in
`map-list`.

### Functions are values: `funcall`, `#'`, `lambda`

`map-list` and the folds take a function as an argument. In Common Lisp,
functions and ordinary variables live in different namespaces (a "Lisp-2").
You write `(f x)` to call the *function* named `f`, but a *variable* `f`
holding a function needs `funcall`:

```lisp
(funcall #'+ 1 2 3)             ; => 6
(funcall (lambda (x) (* x x)) 5) ; => 25

(let ((f #'1+))
  (funcall f 10))               ; => 11
```

- `#'name` (short for `(function name)`) fetches the function named `name`.
- `(lambda (x) ...)` makes an unnamed function on the spot.
- `(funcall f arg ...)` calls the function in `f`.

### Random tests with `for-all`

Hand-picked examples catch the bugs you thought of. FiveAM's `for-all`
generates inputs for the bugs you didn't:

```lisp
(for-all ((xs (gen-list :length (gen-integer :min 0 :max 20)
                        :elements (gen-integer :min -50 :max 50))))
  (is (equal (reverse xs) (reverse-list xs))))
```

The body runs 100 times with a different `xs` each time. When all 100 pass
it counts as one check. On a failure, FiveAM prints the input that broke
it, in the form `Falsifiable with ((6 9 5 1))`.

---

## Setup

1. Create `src/lists.lisp` containing just:

   ```lisp
   ;;;; lists.lisp --- list utilities built from cons, car and cdr

   (in-package :ds-algo)
   ```

2. Create `tests/lists-tests.lisp` containing:

   ```lisp
   ;;;; lists-tests.lisp --- tests for the list utilities

   (in-package :ds-algo/tests)

   (def-suite lists-suite :in all-tests :description "List utility tests.")
   (in-suite lists-suite)

   ;;; A random list generator for the comparison tests: 0 to 20 integers.
   (defun small-int-list ()
     (gen-list :length (gen-integer :min 0 :max 20)
               :elements (gen-integer :min -50 :max 50)))

   ;;; The list (0 1 2 ... N-1), built without any of the code under test.
   (defun numbers-below (n)
     (loop for i from 0 below n collect i))
   ```

3. In `ds-algo.asd`, add `(:file "lists")` to the `ds-algo` system after
   `"stack"`, and `(:file "lists-tests")` to `ds-algo/tests` after
   `"stack-tests"`. Mind the parentheses: the `)` that closes the
   `:components` list moves to the end of the new last line.

4. You'll add each function to the export list in `src/package.lisp` as
   you reach it (export first, then use). Put them under a new comment,
   after the stack group:

   ```lisp
      ;; lists
      #:reverse-list
   ```

5. Reload everything in your image (`,reload-system` RET `ds-algo/tests`
   RET), and check `(run! 'lists-suite)` runs with no tests yet.

**Checkpoint:** `make test` is still green with the empty suite in place.

---

## Part 1: `reverse-list`

`(reverse-list '(1 2 3))` returns `(3 2 1)`. The result is a **new** list;
the argument is untouched.

### Tests first

```lisp
(test reverse-list-basics
  (is (null (reverse-list '())))
  (is (equal '(1) (reverse-list '(1))))
  (is (equal '(3 2 1) (reverse-list '(1 2 3))))
  (is (equal '(a a b) (reverse-list '(b a a)))))

(test reverse-list-is-fresh
  (let ((original (list 1 2 3)))
    (reverse-list original)
    (is (equal '(1 2 3) original))))

(test reverse-list-matches-cl
  (for-all ((xs (small-int-list)))
    (is (equal (reverse xs) (reverse-list xs)))))

(test reverse-list-handles-long-lists
  ;; Only passes if the recursion is a tail call.
  (let ((big (numbers-below 200000)))
    (is (= 199999 (first (reverse-list big))))))
```

The last test builds a 200,000-element list and reverses it. It is the
proof that your recursion is a tail call: if your helper isn't, it will
fail. (More on that in Part 4.)

1. Add `#:reverse-list` to the export list, and `C-c C-c` the
   `defpackage`.
2. `C-c C-c` each test, then run `(run! 'lists-suite)`. Everything fails
   with *undefined function REVERSE-LIST*.

### Then implement

Write `reverse-list` in `src/lists.lisp` with a docstring.

Hints:

- Think of a stack of plates. Take plates off one pile and put them on
  another: the order flips. Here the "plates" are cons cells' `car`s, and
  `cons` is "put on top".
- That gives a `labels` helper with two parameters: what's left to
  process and what you've built so far. The call to the helper must be the
  last thing it does.

**Checkpoint:** the first three `reverse-list` tests pass.

---

## Part 2: `map-list` and `filter`

`map-list` returns a fresh list of `(funcall fn x)` for each element, in
order. `filter` keeps the elements for which `(funcall predicate x)` is
true (any non-`NIL` value counts), in their original order.

### Tests first

```lisp
(test map-list-basics
  (is (null (map-list #'1+ '())))
  (is (equal '(2) (map-list #'1+ '(1))))
  (is (equal '(1 4 9) (map-list (lambda (x) (* x x)) '(1 2 3))))
  (is (equal '("A" "B") (map-list #'string-upcase '("a" "b")))))

(test map-list-calls-in-order
  (let ((seen '()))
    (map-list (lambda (x) (push x seen) x) '(1 2 3))
    (is (equal '(3 2 1) seen))))

(test map-list-matches-cl
  (for-all ((xs (small-int-list)))
    (is (equal (mapcar #'1+ xs) (map-list #'1+ xs)))))
```

Note `map-list-calls-in-order`: it records the order in which `fn` is
called, so a version that walks the list right to left fails it even if
the result looks right.

Write `filter`'s tests yourself, in the same style (and look at the
solutions only to compare):

- `filter-basics`: the empty list; a list where nothing matches; a mix
  (`#'evenp` over `(1 2 3 4 5)` gives `(2 4)`); duplicates; and
  `#'identity` as the predicate over a list of numbers.
- `filter-matches-cl`: a `for-all` against `remove-if-not`.

Export `map-list` and `filter`, compile the tests, watch them fail.

### Then implement

Implement both. You've already written the pattern: walk the list with an
accumulator, then flip the result with the function you just built.

Where `fn` is a parameter, call it with `(funcall fn x)`. Try `(fn x)`
once to see what the compiler says, then undo it.

**Checkpoint:** `(run! 'lists-suite)` passes everything except the
`range`-dependent test and any test for functions you haven't reached.

---

## Part 3: `fold-left` and `fold-right`

A *fold* squashes a list into one value by combining the elements with a
two-argument function. They differ in direction, and in which argument the
accumulator is:

| | Calls `fn` as | Expands to |
|--|---------------|-----------|
| `(fold-left fn init '(1 2 3))` | `(fn acc element)` | `(fn (fn (fn init 1) 2) 3)` |
| `(fold-right fn init '(1 2 3))` | `(fn element acc)` | `(fn 1 (fn 2 (fn 3 init)))` |

With a function that isn't symmetric the difference is visible:

```lisp
(fold-left  #'- 0 '(1 2 3))     ; => -6      ((0 - 1) - 2) - 3
(fold-right #'- 0 '(1 2 3))     ; => 2       1 - (2 - (3 - 0))
(fold-left  #'list nil '(1 2 3))  ; => (((NIL 1) 2) 3)
(fold-right #'list nil '(1 2 3))  ; => (1 (2 (3 NIL)))
```

The last two make good tests: they show the call structure, so they can't
pass by accident. Many functions you've seen are folds in disguise:
`(fold-right #'cons nil xs)` copies a list, and
`(fold-left (lambda (acc x) (cons x acc)) nil xs)` reverses one.

### Tests first

```lisp
(test fold-left-basics
  (is (= 0 (fold-left #'+ 0 '())))
  (is (= 6 (fold-left #'+ 0 '(1 2 3))))
  (is (= 7 (fold-left #'+ 1 '(1 2 3))))
  (is (equal '(((nil 1) 2) 3) (fold-left #'list nil '(1 2 3))))
  (is (= -6 (fold-left #'- 0 '(1 2 3)))))

(test fold-right-basics
  (is (= 0 (fold-right #'+ 0 '())))
  (is (= 6 (fold-right #'+ 0 '(1 2 3))))
  (is (equal '(1 (2 (3 nil))) (fold-right #'list nil '(1 2 3))))
  (is (= 2 (fold-right #'- 0 '(1 2 3)))))

(test fold-right-can-rebuild-a-list
  (let ((xs '(1 2 3)))
    (is (equal xs (fold-right #'cons nil xs)))
    (is (equal '(3 2 1) (fold-left (lambda (acc x) (cons x acc)) nil xs)))))

(test folds-match-cl-reduce
  (for-all ((xs (small-int-list)))
    (is (equal (reduce #'- xs :initial-value 0)
               (fold-left #'- 0 xs)))
    (is (equal (reduce #'- xs :initial-value 0 :from-end t)
               (fold-right #'- 0 xs)))))
```

(`reduce` takes `:from-end t` for a right fold. The argument order of the
function is the same as yours.)

Export both, compile the tests, watch them fail.

### Then implement

1. `fold-left`: the accumulator version of the same walk you've written
   three times.
2. `fold-right`: write it the way the definition reads: combine the first
   element with the result of folding the rest. Don't do anything clever
   yet.

Run the suite. The folds pass, so on to the part that matters.

**Checkpoint:** `fold-left-basics`, `fold-right-basics`,
`fold-right-can-rebuild-a-list` and `folds-match-cl-reduce` pass.

---

## Part 4: When recursion is too deep

Add one more test:

```lisp
(test fold-right-handles-long-lists
  (is (= 100000 (fold-right (lambda (x acc) (declare (ignore x)) (1+ acc))
                            0
                            (numbers-below 100000)))))
```

Run it against the straightforward `fold-right` you just wrote. Don't
improve `fold-right` before you've seen this fail.

With a straightforward `fold-right` the test fails, and FiveAM reports
something like:

```
STORAGE-CONDITION: aborted for safety. #<SB-KERNEL::CONTROL-STACK-EXHAUSTED {...}>
Control stack exhausted (no more space for function call frames).
This is probably due to heavily nested or infinitely recursive function
calls, or a tail call that SBCL cannot or has not optimized away.
```

A 100,000-element list needs 100,000 stack frames, and the default stack
in SBCL holds fewer. (On the machine this lesson was checked on, a naive
recursive fold of 10,000 elements was fine and 100,000 was not. The exact
limit depends on your stack size.) `make test` reports this as an
ordinary failed test and carries on. Also look at the terminal: SBCL
prints `INFO: Control stack guard page unprotected`. It reserves a strip
of memory at the end of the stack so that it can catch the overflow and
signal a condition instead of crashing, and then re-arms it.

### Look at it in the debugger

Here `*on-error*` can't help you. Stack exhaustion is signaled as a
`storage-condition`, which is a `serious-condition` but not an `error`,
and FiveAM deliberately aborts a test on a storage condition ("aborted for
safety", as in the report above) whatever `fiveam:*on-error*` says. So
reproduce the failure outside the test runner:

1. Put the REPL in the test package, so that the `numbers-below` helper
   is visible: `,in-package` RET `ds-algo/tests` RET.
2. Evaluate the same expression the test does:

   ```lisp
   (fold-right (lambda (x acc) (declare (ignore x)) (1+ acc))
               0
               (numbers-below 100000))
   ```

3. Called directly, the overflow reaches the SLIME debugger. Read the
   condition, then look at the backtrace: it's the same frame, thousands
   of times. This is what "recursion depth" looks like. Press `a` to
   abort.

### Fix it

`fold-left` didn't have the problem, because it is a tail call. A right
fold is a left fold that starts from the other end. Can you build
`fold-right` out of `reverse-list` and a loop that doesn't recurse
through `fn`? The test above is the judge, and so are the other four
fold tests.

<details><summary>Hint</summary>

Walk the *reversed* list from its first element, with an accumulator, and
call `fn` as `(fn element acc)`. Reversing costs one extra pass over the
list but no stack.
</details>

### Trace a recursion

Once you've written `drop` (Part 5), put the cursor on its name and press
`C-c C-t`, and run `(drop 2 '(1 2 3))`. The REPL draws the recursion as it
happens:

```
  0: (DS-ALGO:DROP 2 (1 2 3))
    1: (DS-ALGO:DROP 1 (2 3))
      2: (DS-ALGO:DROP 0 (3))
      2: DROP returned (3)
    1: DROP returned (3)
  0: DROP returned (3)
```

(The `DS-ALGO:` prefix disappears if your REPL is in `DS-ALGO` or
`DS-ALGO/TESTS`.) `C-c C-t` again turns it off. Trace works on functions
that are global, like `drop`; a `labels` helper can't be traced by name.

### See a tail call disappear

Tail calls are why `reverse-list` doesn't have the problem. You can watch
it happen:

1. In your `reverse-list`, change the base case of the `labels` helper to
   `(progn (break "done") acc)` (adapting it to your own code), and
   compile with plain **`C-c C-c`**. Run `(reverse-list '(1 2 3 4 5))`.
   In the debugger the backtrace holds `REVERSE-LIST` and no helper
   frames at all: every tail call replaced the frame before it.
2. Press `c` to continue, then recompile with **`C-u C-c C-c`** and run it
   again. Now the backtrace has one frame per element, and their arguments
   show the accumulator growing:

   ```
   0: ((LABELS WALK :IN REVERSE-LIST) NIL (5 4 3 2 1))
   1: ((LABELS WALK :IN REVERSE-LIST) (5) (4 3 2 1))
   ...
   5: ((LABELS WALK :IN REVERSE-LIST) (1 2 3 4 5) NIL)
   6: (REVERSE-LIST (1 2 3 4 5))
   ```

   (Your helper's name and argument order will be your own; the point is
   the stack of frames. The listing above was captured from a `walk`
   helper taking the remaining list first.)

   The maximum-debug setting turns off tail-call merging, so every call
   keeps its frame, which makes recursion easy to read. It also means
   code compiled that way can overflow the stack on a long list even when
   the plain version can't. On a 1,000,000-element list, `reverse-list`
   works compiled normally and exhausts the stack compiled with maximum
   debug. If a long input fails under the debugger but passes in `make
   test`, this is why.
3. Remove the `break`, and recompile with plain `C-c C-c`.

**Checkpoint:** `fold-right` is stack-safe and the whole fold group passes,
with no `break` left in the code.

---

## Part 5: `take`, `drop` and `zip`

- `(take n list)`: a fresh list of the first `n` elements. If the list is
  shorter, return all of it. For `n` of zero or less, return `NIL`.
- `(drop n list)`: what remains after skipping `n` elements. Past the end
  gives `NIL`; for `n` of zero or less it gives back the list itself.
- `(zip list1 list2)`: a list of two-element lists, stopping when the
  shorter list ends: `(zip '(1 2 3) '(a b))` is `((1 A) (2 B))`.

Notice a design difference between `take` and `drop`. `take` has to build
new cells, because the result is a prefix and a prefix ends in `NIL`
sooner than the original does. `drop` can return the original cells
unchanged: the tail of a list *is* a list. So `drop` shares structure with
its argument and `take` doesn't. The tests pin that down.

### Tests first

```lisp
(test take-basics
  (is (null (take 3 '())))
  (is (null (take 0 '(1 2 3))))
  (is (null (take -2 '(1 2 3))))
  (is (equal '(1 2) (take 2 '(1 2 3))))
  (is (equal '(1 2 3) (take 3 '(1 2 3))))
  (is (equal '(1 2 3) (take 10 '(1 2 3)))))

(test take-is-fresh
  (let ((original (list 1 2 3)))
    (is (not (eq original (take 3 original))))
    (setf (first (take 3 original)) :changed)
    (is (equal '(1 2 3) original))))

(test drop-basics
  (is (null (drop 3 '())))
  (is (equal '(1 2 3) (drop 0 '(1 2 3))))
  (is (equal '(1 2 3) (drop -1 '(1 2 3))))
  (is (equal '(3) (drop 2 '(1 2 3))))
  (is (null (drop 3 '(1 2 3))))
  (is (null (drop 10 '(1 2 3)))))

(test drop-shares-structure
  (let ((original (list 1 2 3)))
    (is (eq (cddr original) (drop 2 original)))))

(test take-and-drop-split-a-list
  (for-all ((xs (small-int-list))
            (n (gen-integer :min -2 :max 25)))
    (is (equal (subseq xs 0 (min (max n 0) (length xs))) (take n xs)))
    (is (equal (nthcdr (max n 0) xs) (drop n xs)))))
```

Look at the last one: `for-all` can take several generators, and `n` runs
from -2 to 25 so negative numbers and "past the end" both happen. The
reference solution uses `subseq` and `nthcdr`.

For `zip`, write tests for: two empty lists; one empty and one not (both
ways); equal lengths; each list shorter in turn; and a `for-all` against
`(mapcar #'list xs ys)`.

Export `take`, `drop` and `zip`, compile, watch every new test fail.

### Then implement

Implement the three. `drop` can be a plain recursive `defun` (it's already
a tail call and has no accumulator). Which of the other two needs an
accumulator, and why?

**Checkpoint:** `take`, `drop` and `zip` tests pass.

---

## Part 6: `range`

`(range 0 5)` is `(0 1 2 3 4)`: the start is included, the end is not.
The optional third argument is the step. A negative step counts down.

```lisp
(range 0 5)         ; => (0 1 2 3 4)
(range 0 10 3)      ; => (0 3 6 9)
(range 5 0 -1)      ; => (5 4 3 2 1)
(range 0 1 1/4)     ; => (0 1/4 1/2 3/4)
(range 5 5)         ; => NIL
```

A step of zero would never finish, so it must signal an error.

### Tests first

```lisp
(test range-basics
  (is (equal '(0 1 2 3 4) (range 0 5)))
  (is (equal '(3 4 5) (range 3 6)))
  (is (equal '(-2 -1 0 1) (range -2 2))))

(test range-end-is-exclusive-and-empty-cases
  (is (null (range 5 5)))
  (is (null (range 5 0)))
  (is (equal '(5) (range 5 6))))

(test range-with-step
  (is (equal '(0 2 4 6 8) (range 0 10 2)))
  (is (equal '(0 3 6 9) (range 0 10 3)))
  (is (equal '(0 1/2 1 3/2) (range 0 2 1/2))))

(test range-counts-down-with-a-negative-step
  (is (equal '(5 4 3 2 1) (range 5 0 -1)))
  (is (equal '(10 7 4 1) (range 10 0 -3)))
  (is (null (range 0 5 -1))))

(test range-rejects-a-zero-step
  (signals error (range 0 5 0)))

(test range-agrees-with-loop
  (for-all ((a (gen-integer :min -20 :max 20))
            (b (gen-integer :min -20 :max 20))
            (by (gen-integer :min 1 :max 5)))
    (is (equal (loop for i from a below b by by collect i)
               (range a b by)))))
```

The last test compares with `loop for i from a below b by by`. (Yes, `by
by`: the first is the keyword, the second is the variable the generator
named. Rename the variable if that bothers you.)

Export `range`, compile, watch the tests fail.

### Then implement

Use `&optional` with a default for the step. Two things to decide:

1. How do you know when to stop? The condition depends on the direction.
2. Where does the zero-step check go? Before any work.

**Checkpoint:** the `range` tests pass.

---

## Part 7: `flatten`

`flatten` takes a tree made of nested lists and returns a flat list of the
leaves, left to right.

```lisp
(flatten '(1 (2 (3 nil)) 4))    ; => (1 2 3 4)
(flatten 5)                     ; => (5)
```

Two things to settle before you code:

- A *leaf* is an atom. `(atom x)` is true for everything that isn't a
  cons cell, **including `NIL`**. But `NIL` is also the empty list, which
  has no leaves. So `NIL` contributes nothing: `(flatten '(1 nil (2)))`
  is `(1 2)`. The test below pins this down.
- Strings are atoms too: `(flatten '("a" (b)))` keeps `"a"` whole.

### Tests first

```lisp
(test flatten-basics
  (is (null (flatten '())))
  (is (equal '(1) (flatten 1)))
  (is (equal '(1 2 3) (flatten '(1 2 3))))
  (is (equal '(1 2 3 4) (flatten '(1 (2 (3)) 4))))
  (is (equal '(1 2 3) (flatten '((((1))) ((2)) 3)))))

(test flatten-drops-nil
  (is (null (flatten '(nil))))
  (is (null (flatten '((nil) (()) ()))))
  (is (equal '(1 2) (flatten '(1 nil (2 ()))))))

(test flatten-keeps-strings-and-symbols
  (is (equal '("a" b #\c) (flatten '("a" (b (#\c)))))))

(test flatten-dotted-pairs
  (is (equal '(1 2 3) (flatten '((1 . 2) . (3))))))

(test flatten-handles-long-lists
  (is (= 100000 (length (flatten (numbers-below 100000))))))
```

`flatten-dotted-pairs` documents a corner: `(1 . 2)` has an atom in the
`cdr` position, and `flatten` treats it as another leaf. You get this for
free if you treat `car` and `cdr` symmetrically.

Export `flatten`, compile, watch the tests fail.

### Then implement

Three cases: `NIL`, an atom, a cons. The cons case has two subtrees,
`car` and `cdr`, so one recursive call can't be in tail position, but that
doesn't make the whole thing deep: think about which of the two calls
gets to be the tail call, so that a flat list of 100,000 elements doesn't
use 100,000 frames. (`flatten-handles-long-lists` is the judge. A deeply
*nested* tree will still use stack proportional to its depth, and that's
fine.)

**Checkpoint:** every test in `lists-suite` passes.

---

## Part 8: Put it together, prove it, commit

Add this test, which uses the pieces together. It is a good sanity check
that the functions agree on the shape of a list:

```lisp
(test utilities-compose
  (is (equal '(1 9 25)
             (map-list (lambda (x) (* x x))
                       (filter #'oddp (range 0 6)))))
  (is (= 55 (fold-left #'+ 0 (range 1 11))))
  (is (equal '((0 a) (1 b)) (zip (range 0 2) '(a b)))))

```

Then:

```sh
make test
```

It must pass in a fresh image. Read through `src/lists.lisp` once more
looking for any CL function you promised not to use. Then commit: one
commit for the whole topic.

## Going further

Optional, in rough order of difficulty:

1. `(append-lists a b)`, `(count-if-list pred list)` and `(last-element list)`,
   each from scratch, each with tests and a `for-all` against the CL
   version.
2. Write `map-list` and `filter` a second time using only `fold-right`, and
   compare. Which is easier to read? Which is stack-safe on a long list?
3. `(partition predicate list)`: two values, the elements that satisfy it
   and the ones that don't, in one pass. (`values` and
   `multiple-value-bind` are the tools.)
4. `(group-runs list)`: `(1 1 2 3 3 3)` becomes `((1 1) (2) (3 3 3))`.
5. `(permutations list)` and `(subsets list)`. The first thing you'll run
   into is how fast the output grows.
6. Time your `reverse-list` against `reverse` on a million elements with
   `(time ...)`. Expect `reverse` to win; look at how much.
7. Make `flatten` safe on a deeply nested tree by replacing the recursion
   with your Topic 0 stack. (This is exactly the move from recursion to an
   explicit stack that depth-first search uses in Topic 12.)

## Definition of done

- [ ] All ten functions are exported, documented (`C-c C-d d` shows a
      docstring for each) and tested.
- [ ] None of them calls the CL function it is named after.
- [ ] Tests cover the empty list, one element, many elements, and the
      error case (`range` with a zero step).
- [ ] `reverse-list`, `map-list`, `filter`, `fold-left`, `fold-right`,
      `take`, `zip`, `flatten` and `range` all survive a 100,000-element
      list (the long-list tests, plus any you add).
- [ ] No `break` left in the code; `fiveam:*on-error*` isn't set in any
      file.
- [ ] `ds-algo.asd` lists `lists` after `stack` and `lists-tests` after
      `stack-tests`.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Add after the stack group:

```lisp
   ;; lists
   #:reverse-list
   #:flatten
   #:map-list
   #:filter
   #:fold-left
   #:fold-right
   #:take
   #:drop
   #:zip
   #:range
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

```lisp
;; ds-algo system, after (:file "stack"):
               (:file "lists")

;; ds-algo/tests system, after (:file "stack-tests"):
               (:file "lists-tests")
```
</details>

<details><summary><code>src/lists.lisp</code></summary>

```lisp
;;;; lists.lisp --- list utilities built from cons, car and cdr
;;;;
;;;; Nothing here calls the CL function it is named after (no REVERSE,
;;;; MAPCAR, REMOVE-IF-NOT, REDUCE, SUBSEQ, APPEND ...). The CL versions are
;;;; what the tests compare against.

(in-package :ds-algo)

(defun reverse-list (list)
  "Return a fresh list with the elements of LIST in reverse order."
  (labels ((walk (rest acc)
             (if (null rest)
                 acc
                 (walk (cdr rest) (cons (car rest) acc)))))
    (walk list '())))

(defun map-list (fn list)
  "Return a fresh list of the results of calling FN on each element of LIST."
  (labels ((walk (rest acc)
             (if (null rest)
                 (reverse-list acc)
                 (walk (cdr rest) (cons (funcall fn (car rest)) acc)))))
    (walk list '())))

(defun filter (predicate list)
  "Return a fresh list of the elements of LIST for which PREDICATE is true,
in their original order."
  (labels ((walk (rest acc)
             (cond ((null rest) (reverse-list acc))
                   ((funcall predicate (car rest))
                    (walk (cdr rest) (cons (car rest) acc)))
                   (t (walk (cdr rest) acc)))))
    (walk list '())))

(defun fold-left (fn initial list)
  "Combine the elements of LIST from left to right.
FN is called as (FN accumulator element); INITIAL is the first accumulator.
(fold-left #'- 0 '(1 2 3)) is (- (- (- 0 1) 2) 3)."
  (labels ((walk (acc rest)
             (if (null rest)
                 acc
                 (walk (funcall fn acc (car rest)) (cdr rest)))))
    (walk initial list)))

(defun fold-right (fn initial list)
  "Combine the elements of LIST from right to left.
FN is called as (FN element accumulator); INITIAL is the last accumulator.
(fold-right #'- 0 '(1 2 3)) is (- 1 (- 2 (- 3 0)))."
  (labels ((walk (acc rest)
             (if (null rest)
                 acc
                 (walk (funcall fn (car rest) acc) (cdr rest)))))
    (walk initial (reverse-list list))))

(defun take (n list)
  "Return a fresh list of the first N elements of LIST, or all of LIST if it
has fewer than N. N of zero or less gives NIL."
  (labels ((walk (n rest acc)
             (if (or (<= n 0) (null rest))
                 (reverse-list acc)
                 (walk (1- n) (cdr rest) (cons (car rest) acc)))))
    (walk n list '())))

(defun drop (n list)
  "Return what remains of LIST after skipping N elements. The result shares
structure with LIST (it is not a copy). N of zero or less returns LIST itself."
  (if (or (<= n 0) (null list))
      list
      (drop (1- n) (cdr list))))

(defun zip (list1 list2)
  "Return a list of two-element lists pairing up the elements of LIST1 and
LIST2. Stops at the end of the shorter list."
  (labels ((walk (a b acc)
             (if (or (null a) (null b))
                 (reverse-list acc)
                 (walk (cdr a) (cdr b) (cons (list (car a) (car b)) acc)))))
    (walk list1 list2 '())))

(defun flatten (tree)
  "Return a fresh list of the non-NIL atoms in TREE, left to right.
NIL is the empty list, so it contributes nothing: (flatten '(1 nil (2))) is
(1 2). An atom flattens to a list of itself."
  (labels ((walk (node acc)
             (cond ((null node) acc)
                   ((atom node) (cons node acc))
                   (t (walk (cdr node) (walk (car node) acc))))))
    (reverse-list (walk tree '()))))

(defun range (start end &optional (step 1))
  "Return a list of numbers from START up to but not including END, counting
by STEP. A negative STEP counts down. Signals an error if STEP is zero."
  (when (zerop step)
    (error "RANGE step must not be zero."))
  (labels ((done-p (i)
             (if (plusp step) (>= i end) (<= i end)))
           (walk (i acc)
             (if (done-p i)
                 (reverse-list acc)
                 (walk (+ i step) (cons i acc)))))
    (walk start '())))
```

Design notes:

- `map-list`, `filter`, `take` and `zip` all build their result backwards
  on an accumulator and flip it with `reverse-list` at the end. That is
  the price of being a tail call.
- `fold-right` is a left walk over the reversed list. The naive recursive
  version is shorter and is the one the definition suggests, but it needs
  one stack frame per element.
- `flatten` walks the `car` first with a non-tail call, then continues
  along the `cdr` as a tail call. So the stack depth is the *nesting*
  depth of the tree, not its length.
- `drop` returns the original tail (shared structure); `take` copies.
- `range` computes "are we done?" from the sign of the step, so one helper
  handles counting up and down. A zero step is rejected up front, because
  it would otherwise loop forever.
</details>

<details><summary><code>tests/lists-tests.lisp</code></summary>

```lisp
;;;; lists-tests.lisp --- tests for the list utilities

(in-package :ds-algo/tests)

(def-suite lists-suite :in all-tests :description "List utility tests.")
(in-suite lists-suite)

;;; A random list generator for the comparison tests: 0 to 20 integers.
(defun small-int-list ()
  (gen-list :length (gen-integer :min 0 :max 20)
            :elements (gen-integer :min -50 :max 50)))

;;; The list (0 1 2 ... N-1), built without any of the code under test.
(defun numbers-below (n)
  (loop for i from 0 below n collect i))

;;; reverse-list

(test reverse-list-basics
  (is (null (reverse-list '())))
  (is (equal '(1) (reverse-list '(1))))
  (is (equal '(3 2 1) (reverse-list '(1 2 3))))
  (is (equal '(a a b) (reverse-list '(b a a)))))

(test reverse-list-is-fresh
  (let ((original (list 1 2 3)))
    (reverse-list original)
    (is (equal '(1 2 3) original))))

(test reverse-list-matches-cl
  (for-all ((xs (small-int-list)))
    (is (equal (reverse xs) (reverse-list xs)))))

(test reverse-list-handles-long-lists
  ;; Only passes if the recursion is a tail call.
  (let ((big (numbers-below 200000)))
    (is (= 199999 (first (reverse-list big))))))

;;; map-list and filter

(test map-list-basics
  (is (null (map-list #'1+ '())))
  (is (equal '(2) (map-list #'1+ '(1))))
  (is (equal '(1 4 9) (map-list (lambda (x) (* x x)) '(1 2 3))))
  (is (equal '("A" "B") (map-list #'string-upcase '("a" "b")))))

(test map-list-calls-in-order
  (let ((seen '()))
    (map-list (lambda (x) (push x seen) x) '(1 2 3))
    (is (equal '(3 2 1) seen))))

(test map-list-matches-cl
  (for-all ((xs (small-int-list)))
    (is (equal (mapcar #'1+ xs) (map-list #'1+ xs)))))

(test filter-basics
  (is (null (filter #'evenp '())))
  (is (null (filter #'evenp '(1 3 5))))
  (is (equal '(2 4) (filter #'evenp '(1 2 3 4 5))))
  (is (equal '(2 2) (filter #'evenp '(2 1 2))))
  (is (equal '(1 2 3) (filter #'identity '(1 2 3)))))

(test filter-matches-cl
  (for-all ((xs (small-int-list)))
    (is (equal (remove-if-not #'evenp xs) (filter #'evenp xs)))))

;;; folds

(test fold-left-basics
  (is (= 0 (fold-left #'+ 0 '())))
  (is (= 6 (fold-left #'+ 0 '(1 2 3))))
  (is (= 7 (fold-left #'+ 1 '(1 2 3))))
  (is (equal '(((nil 1) 2) 3) (fold-left #'list nil '(1 2 3))))
  (is (= -6 (fold-left #'- 0 '(1 2 3)))))

(test fold-right-basics
  (is (= 0 (fold-right #'+ 0 '())))
  (is (= 6 (fold-right #'+ 0 '(1 2 3))))
  (is (equal '(1 (2 (3 nil))) (fold-right #'list nil '(1 2 3))))
  (is (= 2 (fold-right #'- 0 '(1 2 3)))))

(test fold-right-can-rebuild-a-list
  (let ((xs '(1 2 3)))
    (is (equal xs (fold-right #'cons nil xs)))
    (is (equal '(3 2 1) (fold-left (lambda (acc x) (cons x acc)) nil xs)))))

(test folds-match-cl-reduce
  (for-all ((xs (small-int-list)))
    (is (equal (reduce #'- xs :initial-value 0)
               (fold-left #'- 0 xs)))
    (is (equal (reduce #'- xs :initial-value 0 :from-end t)
               (fold-right #'- 0 xs)))))

(test fold-right-handles-long-lists
  (is (= 100000 (fold-right (lambda (x acc) (declare (ignore x)) (1+ acc))
                            0
                            (numbers-below 100000)))))

;;; take and drop

(test take-basics
  (is (null (take 3 '())))
  (is (null (take 0 '(1 2 3))))
  (is (null (take -2 '(1 2 3))))
  (is (equal '(1 2) (take 2 '(1 2 3))))
  (is (equal '(1 2 3) (take 3 '(1 2 3))))
  (is (equal '(1 2 3) (take 10 '(1 2 3)))))

(test take-is-fresh
  (let ((original (list 1 2 3)))
    (is (not (eq original (take 3 original))))
    (setf (first (take 3 original)) :changed)
    (is (equal '(1 2 3) original))))

(test drop-basics
  (is (null (drop 3 '())))
  (is (equal '(1 2 3) (drop 0 '(1 2 3))))
  (is (equal '(1 2 3) (drop -1 '(1 2 3))))
  (is (equal '(3) (drop 2 '(1 2 3))))
  (is (null (drop 3 '(1 2 3))))
  (is (null (drop 10 '(1 2 3)))))

(test drop-shares-structure
  (let ((original (list 1 2 3)))
    (is (eq (cddr original) (drop 2 original)))))

(test take-and-drop-split-a-list
  (for-all ((xs (small-int-list))
            (n (gen-integer :min -2 :max 25)))
    (is (equal (subseq xs 0 (min (max n 0) (length xs))) (take n xs)))
    (is (equal (nthcdr (max n 0) xs) (drop n xs)))))

;;; zip

(test zip-basics
  (is (null (zip '() '())))
  (is (null (zip '(1 2) '())))
  (is (null (zip '() '(1 2))))
  (is (equal '((1 a)) (zip '(1) '(a))))
  (is (equal '((1 a) (2 b) (3 c)) (zip '(1 2 3) '(a b c)))))

(test zip-stops-at-the-shorter-list
  (is (equal '((1 a) (2 b)) (zip '(1 2 3) '(a b))))
  (is (equal '((1 a) (2 b)) (zip '(1 2) '(a b c)))))

(test zip-matches-cl
  (for-all ((xs (small-int-list))
            (ys (small-int-list)))
    (is (equal (mapcar #'list xs ys) (zip xs ys)))))

;;; flatten

(test flatten-basics
  (is (null (flatten '())))
  (is (equal '(1) (flatten 1)))
  (is (equal '(1 2 3) (flatten '(1 2 3))))
  (is (equal '(1 2 3 4) (flatten '(1 (2 (3)) 4))))
  (is (equal '(1 2 3) (flatten '((((1))) ((2)) 3)))))

(test flatten-drops-nil
  (is (null (flatten '(nil))))
  (is (null (flatten '((nil) (()) ()))))
  (is (equal '(1 2) (flatten '(1 nil (2 ()))))))

(test flatten-keeps-strings-and-symbols
  (is (equal '("a" b #\c) (flatten '("a" (b (#\c)))))))

(test flatten-dotted-pairs
  (is (equal '(1 2 3) (flatten '((1 . 2) . (3))))))

(test flatten-handles-long-lists
  (is (= 100000 (length (flatten (numbers-below 100000))))))

;;; range

(test range-basics
  (is (equal '(0 1 2 3 4) (range 0 5)))
  (is (equal '(3 4 5) (range 3 6)))
  (is (equal '(-2 -1 0 1) (range -2 2))))

(test range-end-is-exclusive-and-empty-cases
  (is (null (range 5 5)))
  (is (null (range 5 0)))
  (is (equal '(5) (range 5 6))))

(test range-with-step
  (is (equal '(0 2 4 6 8) (range 0 10 2)))
  (is (equal '(0 3 6 9) (range 0 10 3)))
  (is (equal '(0 1/2 1 3/2) (range 0 2 1/2))))

(test range-counts-down-with-a-negative-step
  (is (equal '(5 4 3 2 1) (range 5 0 -1)))
  (is (equal '(10 7 4 1) (range 10 0 -3)))
  (is (null (range 0 5 -1))))

(test range-rejects-a-zero-step
  (signals error (range 0 5 0)))

(test range-agrees-with-loop
  (for-all ((a (gen-integer :min -20 :max 20))
            (b (gen-integer :min -20 :max 20))
            (by (gen-integer :min 1 :max 5)))
    (is (equal (loop for i from a below b by by collect i)
               (range a b by)))))

;;; the pieces fit together

(test utilities-compose
  (is (equal '(1 9 25)
             (map-list (lambda (x) (* x x))
                       (filter #'oddp (range 0 6)))))
  (is (= 55 (fold-left #'+ 0 (range 1 11))))
  (is (equal '((0 a) (1 b)) (zip (range 0 2) '(a b)))))
```
</details>

## Next

[Topic 2](topic-02-stack-and-queue.md): stack and queue. You'll give the
stack a condition type of its own, make `stack-peek` assignable, and build
a queue with constant-time `enqueue`.

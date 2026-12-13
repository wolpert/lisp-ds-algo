# Topic 14: Dynamic programming, and writing a macro

Some problems fall apart into smaller versions of themselves, and the same
small versions turn up again and again. Solve each one once, remember the
answer, and a problem that would take longer than the age of the universe
takes a blink. That is **dynamic programming**.

You'll do it two ways. *Top-down*: take the plain recursive solution and
make the function remember its answers. For that you'll write your first
**macro**, `defmemo`, which works like `defun` but adds the memory. Then
*bottom-up*: fill in a table, smallest subproblems first, for three classic
problems: longest common subsequence, edit distance, and the 0/1 knapsack.

Read the [introduction](introduction.md) if you haven't. Nothing from
earlier topics is needed beyond Topic 0 (the debugger, and `C-c M-e` for
macros, which you used once in Part 6 there) and basic recursion.

## Goals

By the end you will be able to:

- Spot overlapping subproblems and say how much a memo table saves.
- Write a macro with `defmacro`, backquote, `,` and `,@`, and read what it
  generates with `macroexpand-1` and `C-c M-e`.
- Explain **variable capture**, trigger it on purpose, and fix it with
  `gensym`.
- Fill a two-dimensional array bottom-up, and walk it backwards to recover
  not just the best *value* but the actual answer.
- Test a clever algorithm against a slow, obviously correct one.

## What you'll build

In `src/memo.lisp`, package `DS-ALGO`:

| Name | Does |
|------|------|
| `(defmemo name lambda-list &body body)` | Like `defun`, but remembers results in an `equal` hash table keyed on the argument list. Supports a docstring |
| `(memo-clear 'name)` | Forget everything `name` has cached; signals an error if `name` isn't a `defmemo` function |
| `(lcs a b)` | One longest common subsequence of two strings, as a string |
| `(edit-distance a b)` | Levenshtein distance between two strings: an integer |
| `(knapsack items capacity)` | `items` is a list of `(weight . value)`; returns `(values best-value chosen-items)` |

Decisions made for you:

- `defmemo` caches only the **primary value** of the function. (A
  function that returns `(values a b)` loses `b`. Going further covers
  that.)
- An error inside a memoized function caches nothing.
- `lcs` returns *one* longest subsequence. Which one, when several tie, is
  up to you; the tests check the length and that the result really is a
  common subsequence.
- `knapsack` returns the chosen items in the order they appear in `items`.
  Weights and `capacity` are non-negative integers; a negative `capacity`
  signals a type error (`check-type`).

## Before you start

```sh
make test     # green, with Topics 0 to 13 done
```

---

## Concepts

### Overlapping subproblems

The Fibonacci recursion is the standard example because it fails so
visibly. At the REPL (in the `DS-ALGO/TESTS` package; this is scratch work,
not for a file):

```lisp
(defun slow-fib (n)
  (if (< n 2)
      n
      (+ (slow-fib (- n 1)) (slow-fib (- n 2)))))

(time (slow-fib 32))      ; a few hundredths of a second
(time (slow-fib 40))      ; about a second on a recent machine
```

Each increase of `n` by one multiplies the work by about 1.6. `slow-fib 40`
makes over 300 million calls; `slow-fib 80` would outlast you. The reason
is that `(slow-fib 38)` is computed from scratch inside both `(slow-fib
40)` and `(slow-fib 39)`, and each of those repeats work inside *their*
children. There are only 41 *different* subproblems (`n` from 0 to 40),
and the recursion solves some of them hundreds of millions of times.

Dynamic programming applies when a problem has:

- **Overlapping subproblems**: the same smaller problems recur.
- **Optimal substructure**: the best answer to the big problem is built
  from best answers to smaller ones.

There are two ways to cash that in:

- **Top-down (memoization).** Keep the recursive function, but the first
  time it computes an answer for some arguments, store it; the next time,
  look it up. The code stays as readable as the recursion.
- **Bottom-up (tabulation).** Skip the recursion. Make a table with one
  cell per subproblem and fill it in an order that guarantees every cell's
  ingredients are ready. No recursion means no stack-depth limit, and
  often a smaller constant factor.

### Macros: code that writes code

A function receives *values*. A **macro** receives *unevaluated code*
(lists of symbols and numbers) and returns new code, which the compiler
then compiles in its place. That lets you add syntax. `defmemo` has to be a
macro because it needs the *name* `fib` as a name, not as a value, and it
has to produce a `defun`.

```lisp
(defmacro unless-zero (n &body body)
  `(if (zerop ,n) nil (progn ,@body)))

(unless-zero 5 (print "not zero") 42)    ; prints, returns 42
(macroexpand-1 '(unless-zero 5 (print "x") 42))
;; => (IF (ZEROP 5) NIL (PROGN (PRINT "x") 42))
```

`macroexpand-1` runs the macro once and shows the code it produced, without
running that code. **It is the single most useful tool for macros.** If a
macro misbehaves, look at its expansion first.

The backquote `` ` `` builds a list from a template. Inside it, `,x`
inserts the value of `x`, and `,@xs` splices in the *elements* of the list
`xs`:

```lisp
(let ((x 3) (xs '(1 2)))
  (list `(a ,x ,@xs b)       ; => (A 3 1 2 B)
        `(a x ,xs)))         ; => (A X (1 2))
```

Anything without a comma is copied literally, which is why `if` and
`zerop` appear in the macro above as symbols to be compiled later.

`&body` in a macro's lambda list is `&rest` with a hint to editors about
indentation: it collects the remaining forms into a list.

In Emacs, put the cursor on a macro call and press `C-c M-e`: the expansion
appears in the buffer in place of the call, and `q` puts the original back.
In the REPL, `(macroexpand-1 '(your-macro ...))`. Note the quote: you want
to expand the *form*, not run it.

Macros are ordinary functions that run at compile time, which means you can
do arbitrary Lisp inside one: `let`, `when`, loops. You build up the pieces
first and then return one backquoted template.

### Variable capture, and `gensym`

A macro that introduces a variable can accidentally collide with a
variable in the code the *caller* wrote. A classic:

```lisp
(defmacro bad-swap (a b)
  `(let ((tmp ,a))
     (setf ,a ,b)
     (setf ,b tmp)))

(let ((x 1) (y 2))
  (bad-swap x y)
  (list x y))                      ; => (2 1)   fine

(let ((tmp 1) (other 2))
  (bad-swap tmp other)
  (list :tmp tmp :other other))    ; => (:TMP 1 :OTHER 2)   nothing swapped!
```

Look at the expansion:

```lisp
(macroexpand-1 '(bad-swap tmp other))
;; => (LET ((TMP TMP))
;;      (SETF TMP OTHER)
;;      (SETF OTHER TMP))
```

The macro's `tmp` and the caller's `tmp` are the *same symbol*, so the
macro's binding **captures** the caller's variable: `(setf tmp other)`
changes the macro's temporary, and the caller's `tmp` is never touched.

The fix is a symbol that can't equal anyone else's: `gensym` makes a fresh,
**uninterned** symbol (it belongs to no package, and no other symbol is
`eq` to it, even one with the same name).

```lisp
(defmacro good-swap (a b)
  (let ((tmp (gensym "TMP")))
    `(let ((,tmp ,a))
       (setf ,a ,b)
       (setf ,b ,tmp))))

(let ((tmp 1) (other 2))
  (good-swap tmp other)
  (list :tmp tmp :other other))    ; => (:TMP 2 :OTHER 1)

(macroexpand-1 '(good-swap tmp other))
;; => (LET ((#:TMP119 TMP))
;;      (SETF TMP OTHER)
;;      (SETF OTHER #:TMP119))
```

The `#:` prefix marks an uninterned symbol, and the number changes on every
expansion. **Rule: every variable a macro introduces should be a
`gensym`.** (SBCL's own macros do this: `(macroexpand-1 '(push x y))`
shows a `#:ITEM`.)

(Capture happens in the other direction too: a macro that evaluates one of
its arguments twice. That one is fixed by binding the argument to a
gensym'd variable once. `defmemo` has no such argument, so you won't meet
it here.)

### Two-dimensional arrays

Bottom-up tables are 2D arrays. `make-array` takes a list of dimensions;
`aref` takes one index per dimension:

```lisp
(let ((a (make-array '(2 3) :initial-element 0)))
  (setf (aref a 1 2) 7)
  (list a (array-dimensions a) (aref a 1 2)))
;; => (#2A((0 0 0) (0 0 7)) (2 3) 7)
```

`#2A(...)` is how Lisp prints a rank-2 array: a list of rows. `(make-array
(list m n))` is how you build a size computed at run time. Without
`:initial-element` the contents are unspecified, so you must fill every
cell you will read (the `initial-element` default of 0 is handy).

---

## Setup

1. Create `src/memo.lisp`, starting with `(in-package :ds-algo)`.
2. Add `(:file "memo")` to the `ds-algo` system in `ds-algo.asd` and
   `(:file "memo-tests")` to `ds-algo/tests`, after the last entry in each.
3. Create `tests/memo-tests.lisp`:

   ```lisp
   (in-package :ds-algo/tests)

   (def-suite memo-suite :in all-tests :description "Memoization and DP tests.")
   (in-suite memo-suite)
   ```

4. Export, under `;; dynamic programming`: `#:defmemo`, `#:memo-clear`,
   `#:lcs`, `#:edit-distance`, `#:knapsack`.

---

## Part 1: Feel the problem

At the REPL, before writing any project code:

1. Run `slow-fib` from Concepts at 32, 35, 38 and 40 with `time`. Confirm
   the growth.
2. Memoize it **by hand**: a `defvar` holding an `equal` hash table, and a
   `hand-fib` that checks the table first. Use `(multiple-value-bind
   (value found) (gethash n table) ...)`. Time `(hand-fib 40)`, then
   `(hand-fib 500)`, which has a very large answer. You're writing the
   same few lines you'd write again for every memoized function; that
   repeated shape is exactly what a macro removes.
3. Trace it: `(trace hand-fib)` and call `(hand-fib 5)` on a fresh table,
   and again. Count the calls the second time.

**Checkpoint:** you've seen exponential become linear, and you can say what
the memo table's key and value are.

---

## Part 2: `defmemo`, first draft

### Tests first

Add this to `tests/memo-tests.lisp`. The counter shows how many times a
function body *really* ran, which is how you observe a cache:

```lisp
(defvar *calls* 0
  "How many times a memoized body has really run.")

(defmemo counted-square (n)
  "Square N, counting real calls."
  (incf *calls*)
  (* n n))

(defmemo memo-fib (n)
  (incf *calls*)
  (if (< n 2)
      n
      (+ (memo-fib (- n 1)) (memo-fib (- n 2)))))

(test defmemo-runs-the-body-once-per-argument-list
  (memo-clear 'counted-square)
  (setf *calls* 0)
  (is (= 9 (counted-square 3)))
  (is (= 9 (counted-square 3)))
  (is (= 1 *calls*))
  (is (= 16 (counted-square 4)))
  (is (= 2 *calls*)))

(test defmemo-memoizes-recursive-calls
  (memo-clear 'memo-fib)
  (setf *calls* 0)
  (is (= 832040 (memo-fib 30)))
  (is (= 31 *calls*))                   ; fib 0 .. fib 30, once each
  (is (= 832040 (memo-fib 30)))
  (is (= 31 *calls*))
  (is (= 2880067194370816120 (memo-fib 90))))
```

Note that the test file *uses* `defmemo` at the top level, so the file
won't even load until the macro exists. That's fine: it's the red you want.
More tests to write (each needs its own `defmemo` function near the top,
with `(incf *calls*)` in the body):

- **Every argument is part of the key**: a two-argument `counted-add`;
  `(counted-add 1 2)` and `(counted-add 2 1)` are two real calls, and a
  repeated `(counted-add 1 2)` is not.
- **No arguments, and `&optional`**: `(defmemo greeting () ...)` returns
  the same string each time with one real call; for `(a &optional (b 10))`,
  `(f 1)` and `(f 1 10)` are separate cache entries (the key is the
  arguments *as supplied*; that is a documented limitation, not a bug).
- **`equal` keys**: a function of one string argument; calling it with
  `"abc"` and then `(copy-seq "abc")` is one real call.
- **Docstrings**: `(documentation 'counted-square 'function)` returns the
  docstring from the `defmemo`.
- **`memo-clear`** forgets results (call, clear, call again: two real
  calls), only touches the function you name (clear one, check another is
  still cached), and `signals error` for a name that isn't memoized: try
  `'car` and a symbol that doesn't exist.
- **Errors aren't cached**: a function that signals for some argument.
  Calling it twice with that argument runs the body twice.

### Implement

Write `defmemo` and `memo-clear` in `src/memo.lisp`. For this first draft,
use plain, ordinary names for the variables your macro introduces (such as
`cache`, `args`, `value`, `found`). Part 3 explains why that's a mistake,
and makes you fix it.

What the expansion of `(defmemo name lambda-list . body)` has to be:

1. **A cache**, a fresh `equal` hash table, registered in a global
   `eq` hash table (a `defvar`) under the function's *name*, so
   `memo-clear` can find it. Registration happens when the definition is
   evaluated, so reloading the file gives a fresh, empty cache.
2. **A `defun` named `name`** that accepts any arguments (`&rest`). It
   looks the argument list up in the cache and returns the stored value if
   there is one. Otherwise it computes the value, stores it, and returns it.
3. **Computing** means running the user's body with the user's lambda list
   on those arguments. `(apply (lambda ,lambda-list ,@body) args)` does
   that and supports every kind of lambda list for free (`&optional`,
   `&key`, destructuring is not needed).
4. **Recursion works** because the user's body calls `name` the ordinary
   way, which goes through the new function and its cache. Nothing special
   is needed; you'll confirm it with the `memo-fib` test.
5. **A docstring**, if the body starts with one, belongs on the `defun`.
   The first form of the body is a docstring when it is a string *and*
   there are more forms after it (a lone string is the return value).
6. **Use `progn`**, not `let`, to put the registration and the `defun`
   together in one expansion. A `progn` at the top level keeps its
   subforms top-level, so the compiler sees an ordinary `defun`. If you
   wrap the `defun` in a `let`, it is no longer a top-level definition and
   the compiler complains about undefined functions when the same file
   calls it.

Write the cache lookup so that you can tell "stored `NIL`" from "not
stored": `gethash`'s second value again.

The macro body itself is plain Lisp: pull the docstring out of `body` with
`pop`, then return one backquoted template.

When you have it, `C-c C-c` the macro, then each `defmemo` in the test file
(a `defmemo` form is compiled by `C-c C-c` like any other top-level form),
and run `(run! 'memo-suite)`.

### See what you wrote

At the REPL, in `DS-ALGO/TESTS`:

```lisp
(macroexpand-1 '(defmemo f (x) "Doc." (* x 2)))
```

and, in the test file, put the cursor on the `(defmemo memo-fib ...)` form
and press `C-c M-e`. Read the expansion. Check each of the six points
above against it.

<details><summary>Spoiler: what one working expansion looks like</summary>

For a small recursive function (SBCL's pretty printer output; your names
and gensym numbers will differ, and that's fine):

```lisp
(macroexpand-1 '(defmemo fib (n) "Fib."
                  (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2))))))
```

```lisp
(PROGN
 (SETF (GETHASH 'FIB DS-ALGO::*MEMO-CACHES*) (MAKE-HASH-TABLE :TEST 'EQUAL))
 (DEFUN FIB (&REST #:ARGS126)
   "Fib."
   (LET ((#:CACHE127 (GETHASH 'FIB DS-ALGO::*MEMO-CACHES*)))
     (MULTIPLE-VALUE-BIND (#:VALUE128 #:FOUND129)
         (GETHASH #:ARGS126 #:CACHE127)
       (IF #:FOUND129
           #:VALUE128
           (SETF (GETHASH #:ARGS126 #:CACHE127)
                   (APPLY
                    (LAMBDA (N)
                      (IF (< N 2)
                          N
                          (+ (FIB (- N 1)) (FIB (- N 2)))))
                    #:ARGS126)))))))
```

This is the *finished* version, with gensyms (the `#:` names). Your
first draft has plain `ARGS`, `CACHE`, `VALUE` and `FOUND` instead.
</details>

**Checkpoint:** `(run! 'memo-suite)` is green, with the plain-named draft.

### SLIME tip: tracing and backtraces through a macro

Because the cache lives in the *function*, the ordinary tools work on a
memoized function. Define one at the REPL (in `DS-ALGO/TESTS`) and trace
it:

```lisp
(defmemo fib (n)
  (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))
(trace fib)
(fib 4)
(fib 4)
(untrace fib)
```

The first `(fib 4)` prints seven calls, indented by depth:

```
  0: (FIB 4)
    1: (FIB 3)
      2: (FIB 2)
        3: (FIB 1)
        3: FIB returned 1
        3: (FIB 0)
        3: FIB returned 0
      2: FIB returned 1
      2: (FIB 1)          <- answered from the cache
      2: FIB returned 1
    1: FIB returned 2
    1: (FIB 2)            <- answered from the cache
    1: FIB returned 1
  0: FIB returned 3
```

Every call goes through your generated function, so `trace` shows cache
hits too: they are the calls with no children. The second `(fib 4)` prints
two lines: the answer came straight from the cache. And in a backtrace
from an error *inside* a memoized body, you see two frames per call:

```
((LAMBDA (N) :IN BOOM) 5)
(BOOM 5)
```

The upper frame is the `lambda` your macro wrapped around the body; the
lower is the generated `defun` with its cache. Seeing both tells you your
macro's expansion is in play.

---

## Part 3: Variable capture in `defmemo`

### Test first

Your draft binds plain symbols like `cache` and `args` around the user's
body. A caller who has variables with those names *in scope* at the
`defmemo` form (not as the function's own parameters, which are safe, but as
variables the body mentions from outside) would have them captured:

```lisp
(let ((cache 100))
  (defmemo plus-cache (x) (+ x cache)))     ; body means the 100
```

Under the draft, the expansion has `(let ((cache <hash table>)) ...)`
around the body, so `cache` there means the hash table. You get an
error from adding a number to a hash table.

There's a subtlety in writing the test: symbols belong to packages. The
test file is in `DS-ALGO/TESTS`, so a variable written `cache` there is
`DS-ALGO/TESTS::CACHE`, a *different symbol* from your macro's
`DS-ALGO::CACHE`, and they would never collide even with the broken
macro. A bug that only appears when caller and macro share a package is a
real bug (a macro used inside `DS-ALGO` itself, or by a caller that
imports your symbols), so the test must use the macro's own symbols by
writing them with `ds-algo::`:

```lisp
(test defmemo-does-not-capture-the-callers-variables
  ;; The symbols below are in DS-ALGO, so they are exactly what a macro
  ;; would capture if it bound plain CACHE, ARGS, VALUE or FOUND itself.
  ;; (This lesson's solution names them that way; if you chose other
  ;; names, put yours here.) FUNCALL of a quoted name avoids a
  ;; compile-time "undefined function" warning for a function that the
  ;; test defines while it runs.
  (let ((ds-algo::cache 100)
        (ds-algo::args 20)
        (ds-algo::value 3)
        (ds-algo::found 1))
    (defmemo hygiene-probe (x)
      (+ x ds-algo::cache ds-algo::args ds-algo::value ds-algo::found))
    (is (= 125 (funcall 'hygiene-probe 1)))
    (is (= 125 (funcall 'hygiene-probe 1)))))
```

Compile it and run it against your plain-named draft. It fails with an
error like this one (`make test` shows it as an "Unexpected Error"):

```
The value
  #<HASH-TABLE :TEST EQUAL :COUNT 0 {1203683FC3}>
is not of type
  NUMBER.
```

The body's `ds-algo::cache` meant 100, but the macro's own binding got in
the way. (`ds-algo::cache` uses `::` because `cache` isn't exported; that's
fine for a test that deliberately reaches inside.)

Also add a test of the expansion's *shape*, to practice testing a macro
with `macroexpand-1`:

```lisp
(defun atoms-of (tree)
  "Every atom in TREE, in order."
  (cond ((null tree) '())
        ((atom tree) (list tree))
        (t (append (atoms-of (car tree))
                   (atoms-of (cdr tree))))))

(test defmemo-expands-into-a-defun
  (let ((expansion (macroexpand-1 '(defmemo probe (x) x))))
    (is (consp expansion))
    (is (find 'defun (atoms-of expansion)))))
```

(Put `atoms-of` before the tests that use it.)

### Fix it

Make every variable the macro introduces a `gensym`: compute them in a
`let` in the macro body, before the backquoted template, and insert them
with commas, exactly like `good-swap` in Concepts. Give each a descriptive
prefix (`(gensym "CACHE")`) so the expansion stays readable.

Recompile the macro, then recompile every `defmemo` in the test file
(**macros are expanded when the code that uses them is compiled**, so a
function defined with the old macro keeps the old expansion until you
recompile it). `C-c C-k` on the test file does it. Check that your
`macroexpand-1` output now shows `#:` names.

**Checkpoint:** `(run! 'memo-suite)` is green, with gensyms.

---

## Part 4: Longest common subsequence

A **subsequence** keeps characters in order but may skip some: `"ace"` is a
subsequence of `"abcde"`. The **longest common subsequence** (LCS) of two
strings is the longest string that is a subsequence of both. It's the
heart of `diff`.

### The idea

Let `L(i, j)` be the length of the LCS of the first `i` characters of `a`
and the first `j` characters of `b`. Then:

- if `i` or `j` is 0, `L = 0`;
- if the last characters match, `L(i, j) = L(i-1, j-1) + 1`;
- otherwise `L(i, j) = max(L(i-1, j), L(i, j-1))`.

Bottom-up, that's a table with `(length a) + 1` rows and `(length b) + 1`
columns, filled row by row. For `"ABC"` and `"AC"`:

```
        ""   A   C
  ""     0   0   0
  A      0   1   1
  B      0   1   1
  C      0   1   2
```

The bottom-right cell is the *length*. To recover the string itself, walk
back from that corner: if the two characters match, that character is in
the LCS, so step diagonally up-left; otherwise step toward the larger
neighbor (up or left). Collect characters going backwards, then they come
out in the right order if you `push` them.

### Tests first

First, a second opinion. Here is the *top-down* version of the same
recurrence, written with your own `defmemo`. It's slow and wasteful
(it copies substrings) but it is nearly the formula verbatim, which is
what makes it trustworthy:

```lisp
(defmemo reference-lcs-length (a b)
  (cond ((or (zerop (length a)) (zerop (length b))) 0)
        ((char= (char a 0) (char b 0))
         (1+ (reference-lcs-length (subseq a 1) (subseq b 1))))
        (t (max (reference-lcs-length (subseq a 1) b)
                (reference-lcs-length a (subseq b 1))))))
```

(`defmemo` keys on the argument *list*, and `equal` compares strings by
content, so two calls with equal strings share one entry.) Then the tests,
in your test file:

```lisp
(defun subsequence-p (small big)
  "True if the characters of SMALL appear in BIG in order."
  (let ((i 0))
    (loop for ch across big
          when (and (< i (length small)) (char= ch (char small i)))
            do (incf i))
    (= i (length small))))

(defun random-string (max-length alphabet)
  (let ((s (make-string (random (1+ max-length)))))
    (dotimes (i (length s) s)
      (setf (char s i) (char alphabet (random (length alphabet)))))))

(test lcs-known-answers
  (is (string= "" (lcs "" "")))
  (is (string= "" (lcs "abc" "")))
  (is (string= "" (lcs "" "abc")))
  (is (string= "" (lcs "abc" "xyz")))
  (is (string= "abc" (lcs "abc" "abc")))
  (is (string= "b" (lcs "b" "abc")))
  (is (string= "ace" (lcs "abcde" "ace")))
  (is (= 4 (length (lcs "ABCBDAB" "BDCABA")))))   ; BCBA, BDAB and BCAB all tie

(test lcs-result-is-a-common-subsequence
  (let ((*random-state* (sb-ext:seed-random-state 31)))
    (dotimes (i 100)
      (let* ((a (random-string 12 "abc"))
             (b (random-string 12 "abc"))
             (common (lcs a b)))
        (is (subsequence-p common a))
        (is (subsequence-p common b))))))

(test lcs-length-matches-the-top-down-version
  (let ((*random-state* (sb-ext:seed-random-state 32)))
    (dotimes (i 100)
      (let ((a (random-string 10 "abcd"))
            (b (random-string 10 "abcd")))
        (is (= (reference-lcs-length a b) (length (lcs a b))))))))
```

The first two random tests together say "the answer is a legal common
subsequence" (so it can't be too *long*) and the third says "it's as long
as the reference's" (so it can't be too *short*). The tests use
`random-string` again later, so keep it.

### Implement

`lcs` in `src/memo.lisp`, bottom-up: build the table with
`(make-array (list (1+ m) (1+ n)) :initial-element 0)`, fill it with two
nested `loop`s (`for i from 1 to m`; `char` with index `(1- i)`), then walk
back from `(m, n)` to collect characters, and `coerce` the list of
characters to a `string`.

**Checkpoint:** the LCS tests pass.

---

## Part 5: Edit distance

The **edit distance** (Levenshtein distance) between two strings is the
fewest single-character *insertions, deletions and substitutions* that turn
one into the other. It powers spell checkers and fuzzy search.
`"kitten"` to `"sitting"` takes 3: substitute `k` with `s`, substitute `e`
with `i`, insert `g`.

### The idea

Let `D(i, j)` be the distance between the first `i` characters of `a` and
the first `j` of `b`.

- `D(i, 0) = i` (delete everything), `D(0, j) = j` (insert everything).
- Otherwise `D(i, j)` is the smallest of three choices: delete a character
  of `a` (`D(i-1, j) + 1`), insert one (`D(i, j-1) + 1`), or match or
  substitute the last characters (`D(i-1, j-1)`, plus 1 if they differ).

Fill the first row and column first, then the rest. The answer is the
bottom-right cell. Unlike LCS you don't need to walk back: the number is
the answer.

### Tests first

```lisp
(defmemo reference-edit-distance (a b)
  (cond ((zerop (length a)) (length b))
        ((zerop (length b)) (length a))
        (t (min (1+ (reference-edit-distance (subseq a 1) b))
                (1+ (reference-edit-distance a (subseq b 1)))
                (+ (reference-edit-distance (subseq a 1) (subseq b 1))
                   (if (char= (char a 0) (char b 0)) 0 1))))))

(test edit-distance-known-answers
  (is (= 0 (edit-distance "" "")))
  (is (= 3 (edit-distance "abc" "")))
  (is (= 3 (edit-distance "" "abc")))
  (is (= 0 (edit-distance "same" "same")))
  (is (= 3 (edit-distance "kitten" "sitting")))
  (is (= 2 (edit-distance "flaw" "lawn")))
  (is (= 1 (edit-distance "a" "b")))
  (is (= 1 (edit-distance "cat" "cart")))
  (is (= 2 (edit-distance "abc" "ABc"))))

(test edit-distance-matches-the-top-down-version
  (let ((*random-state* (sb-ext:seed-random-state 34)))
    (dotimes (i 100)
      (let ((a (random-string 8 "abc"))
            (b (random-string 8 "abc")))
        (is (= (reference-edit-distance a b) (edit-distance a b)))))))
```

A distance has mathematical properties you can test without knowing any
answer: it is **symmetric**, zero from a string to itself, never more than
the longer length, at least the difference in lengths, and obeys the
**triangle inequality** (going via a third string never beats going
directly). Write `edit-distance-properties`, a randomized test that
checks all of them on triples of random strings of up to 8 characters
from `"abc"`.

### Implement

The same shape as `lcs`, without the walk back. Initialize row 0 and column
0 with `dotimes`, then the double loop with `min` of three. Use `char=` for
the comparison (it is case-sensitive, which is what the `"abc"` versus
`"ABc"` test expects).

**Checkpoint:** the edit-distance tests pass.

---

## Part 6: The 0/1 knapsack

You have a bag that holds `capacity` weight units and a list of items, each
with a weight and a value. Take each item whole or leave it ("0/1"). What
is the most value you can carry, and which items give it?

Greedy fails: take the best value-per-weight first, and with items
`(10 . 60) (20 . 100) (30 . 120)` and capacity 50 you grab the first two
(value 160) and have no room for the third. The best is the last two:
value 220.

### The idea

`K(i, c)` is the best value using only the first `i` items with room `c`.

- `K(0, c) = 0`.
- If item `i` weighs more than `c`: `K(i, c) = K(i-1, c)`.
- Otherwise, the better of leaving it, `K(i-1, c)`, and taking it:
  `value + K(i-1, c - weight)`.

The table is `(n + 1)` rows by `(capacity + 1)` columns. The best value is
`K(n, capacity)`.

**Recovering the items.** Walk back from the bottom-right corner, one item
at a time from the last to the first: item `i` was taken exactly when
`K(i, c)` differs from `K(i-1, c)`. If it was taken, add it to your result
and reduce `c` by its weight. `push`ing as you go, from last to first,
leaves the items in input order.

An `items` *list* is awkward to index. `(coerce items 'vector)` gives you
`aref` access.

### Tests first

```lisp
(test knapsack-known-answers
  (multiple-value-bind (value chosen) (knapsack '() 10)
    (is (= 0 value))
    (is (null chosen)))
  (multiple-value-bind (value chosen) (knapsack '((5 . 10)) 0)
    (is (= 0 value))
    (is (null chosen)))
  (multiple-value-bind (value chosen) (knapsack '((5 . 10)) 5)
    (is (= 10 value))
    (is (equal '((5 . 10)) chosen)))
  (multiple-value-bind (value chosen) (knapsack '((6 . 10)) 5)
    (is (= 0 value))
    (is (null chosen)))
  ;; The classic: greedy by value-per-weight takes the 10 . 60 first and
  ;; then cannot fit the rest well; the best is the two heavier items.
  (multiple-value-bind (value chosen)
      (knapsack '((10 . 60) (20 . 100) (30 . 120)) 50)
    (is (= 220 value))
    (is (equal '((20 . 100) (30 . 120)) chosen))))
```

Then:

- **Zero-weight and duplicate items**: `((0 . 7) (3 . 4) (3 . 4))` with
  capacity 3 has value 11 and two chosen items; `((3 . 4) (3 . 4) (3 .
  4))` with capacity 6 has value 8. (Use `(is (= 8 (knapsack ...)))`: the
  first value is all `is` sees.)
- A negative capacity `signals error`.
- **Against brute force.** Write `brute-force-knapsack` in the test file: a
  tiny recursive function that, for the first item, takes the better of
  skipping it and (if it fits) taking it, and recurses on the rest. Then a
  randomized test: for 100 random lists of up to 7 items with weights 0 to
  7 and values 0 to 19, and a random capacity below 20, check that the best
  value equals the brute-force value, that the chosen weights sum to at
  most the capacity, that the chosen values sum to the best value, and that
  the chosen items are a subsequence of the input (the same
  `subsequence-p` idea as before, for lists: write
  `subsequence-of-list-p` with `equal`).

### Implement

`knapsack` in `src/memo.lisp`. `check-type` first (`(integer 0)`), then
`destructuring-bind (weight . value)` to take an item apart. The table
accepts `:initial-element 0`, so row 0 is already correct. Return both
results with `(values best chosen)`.

**Checkpoint:** `(run! 'memo-suite)` is green.

---

## Part 7: Prove it from files

`make test`. Then reopen `src/memo.lisp` and confirm that every exported
name has a docstring (`C-c C-d d`: for a macro it shows the lambda list and
docstring too).

---

## Going further

- **Multiple values.** Make `defmemo` cache and return *all* values of the
  function, so `(values a b)` survives the second call. Test first with a
  function that returns two values (`multiple-value-list` in the test).
  `multiple-value-list` and `values-list` are the tools.
- **Deep recursion.** Memoized `fib` of 20,000 exhausts the control stack
  (try it; Topic 12 showed you the error), though the *bottom-up* version
  wouldn't. Why does memoization not help with depth? Write `fib-bottom-up`
  and compare.
- **Cache size.** Add `(memo-size 'name)`. Then ask how a long-running
  program would bound its cache, and look up `:weakness` in
  `make-hash-table`.
- **Coin change.** The fewest coins that make a given amount, from a list
  of denominations: top-down with `defmemo`, then bottom-up with a 1D
  array.
- **Grid paths.** Count the routes from the top-left to the bottom-right of
  a grid, moving only right or down, with and without blocked cells.
- **LCS length only, in O(min(m, n)) memory.** Each row of the table needs
  only the previous row. What do you lose?
- **A diff.** Use `lcs` on two lists of lines instead of two strings
  (generalize `char=` to `equal` and strings to sequences).

## Definition of done

- [ ] `defmemo` and `memo-clear` are exported and documented, and every
      variable `defmemo` introduces is a `gensym`.
- [ ] Tests cover: caching, recursive calls hitting the cache, several
      arguments, no arguments, `&optional`, `equal` keys, docstrings,
      `memo-clear` (including its error), errors not cached, and variable
      capture.
- [ ] `lcs`, `edit-distance` and `knapsack` are tested on empty input,
      one element, known answers, and against a slow reference.
- [ ] `macroexpand-1` of a `defmemo` form shows `#:` names for every
      variable the macro introduces.
- [ ] `make test` passes in a fresh image.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

```lisp
   ;; dynamic programming
   #:defmemo
   #:memo-clear
   #:lcs
   #:edit-distance
   #:knapsack
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In the `ds-algo` system, after `"paths"`:

```lisp
               (:file "memo")
```

In `ds-algo/tests`, after `"paths-tests"`:

```lisp
               (:file "memo-tests")
```
</details>

<details><summary><code>src/memo.lisp</code></summary>

```lisp
;;;; memo.lisp --- memoization and dynamic programming

(in-package :ds-algo)

(defvar *memo-caches* (make-hash-table :test 'eq)
  "Maps the name of each DEFMEMO function to its cache.")

(defmacro defmemo (name lambda-list &body body)
  "Like DEFUN, but remembers results. The first call with a given argument
list runs BODY; later calls with an EQUAL argument list return the saved
value. Only the primary value is cached. Recursive calls to NAME go
through the cache too. Clear it with (MEMO-CLEAR 'NAME)."
  (let ((docstring (when (and (stringp (first body)) (rest body))
                     (list (pop body))))
        (args (gensym "ARGS"))
        (cache (gensym "CACHE"))
        (value (gensym "VALUE"))
        (found (gensym "FOUND")))
    `(progn
       (setf (gethash ',name *memo-caches*) (make-hash-table :test 'equal))
       (defun ,name (&rest ,args)
         ,@docstring
         (let ((,cache (gethash ',name *memo-caches*)))
           (multiple-value-bind (,value ,found) (gethash ,args ,cache)
             (if ,found
                 ,value
                 (setf (gethash ,args ,cache)
                       (apply (lambda ,lambda-list ,@body) ,args)))))))))

(defun memo-clear (name)
  "Forget every cached result of the DEFMEMO function NAME."
  (let ((cache (gethash name *memo-caches*)))
    (unless cache
      (error "~S is not a memoized function." name))
    (clrhash cache)
    name))

(defun lcs (a b)
  "A longest common subsequence of the strings A and B, as a string."
  (let* ((m (length a))
         (n (length b))
         ;; (aref table i j) = length of the LCS of the first i chars of A
         ;; and the first j chars of B
         (table (make-array (list (1+ m) (1+ n)) :initial-element 0)))
    (loop for i from 1 to m
          do (loop for j from 1 to n
                   do (setf (aref table i j)
                            (if (char= (char a (1- i)) (char b (1- j)))
                                (1+ (aref table (1- i) (1- j)))
                                (max (aref table (1- i) j)
                                     (aref table i (1- j)))))))
    ;; Walk back from the corner to recover one actual subsequence.
    (let ((chars '())
          (i m)
          (j n))
      (loop while (and (> i 0) (> j 0))
            do (cond ((char= (char a (1- i)) (char b (1- j)))
                      (push (char a (1- i)) chars)
                      (decf i)
                      (decf j))
                     ((>= (aref table (1- i) j) (aref table i (1- j)))
                      (decf i))
                     (t (decf j))))
      (coerce chars 'string))))

(defun edit-distance (a b)
  "Levenshtein distance between the strings A and B: the fewest single
character insertions, deletions and substitutions that turn A into B."
  (let* ((m (length a))
         (n (length b))
         (table (make-array (list (1+ m) (1+ n)))))
    (dotimes (i (1+ m))
      (setf (aref table i 0) i))
    (dotimes (j (1+ n))
      (setf (aref table 0 j) j))
    (loop for i from 1 to m
          do (loop for j from 1 to n
                   do (setf (aref table i j)
                            (min (1+ (aref table (1- i) j))
                                 (1+ (aref table i (1- j)))
                                 (+ (aref table (1- i) (1- j))
                                    (if (char= (char a (1- i)) (char b (1- j)))
                                        0
                                        1))))))
    (aref table m n)))

(defun knapsack (items capacity)
  "0/1 knapsack. ITEMS is a list of (weight . value) conses with
non-negative integer weights; CAPACITY is a non-negative integer.
Returns (values BEST-VALUE CHOSEN-ITEMS), CHOSEN-ITEMS in input order."
  (check-type capacity (integer 0))
  (let* ((items (coerce items 'vector))
         (n (length items))
         ;; (aref table i c) = best value using only the first i items
         ;; with room for weight c
         (table (make-array (list (1+ n) (1+ capacity)) :initial-element 0)))
    (loop for i from 1 to n
          do (destructuring-bind (weight . value) (aref items (1- i))
               (loop for c from 0 to capacity
                     do (setf (aref table i c)
                              (if (> weight c)
                                  (aref table (1- i) c)
                                  (max (aref table (1- i) c)
                                       (+ value
                                          (aref table (1- i) (- c weight)))))))))
    ;; Walk back: item i was taken exactly when it changed the answer.
    (let ((chosen '())
          (c capacity))
      (loop for i from n above 0
            do (unless (= (aref table i c) (aref table (1- i) c))
                 (let ((item (aref items (1- i))))
                   (push item chosen)
                   (decf c (car item)))))
      (values (aref table n capacity) chosen))))
```

Notes:

- The macro pulls the docstring out first, then creates four gensyms, then
  returns one template. Everything outside the backquote runs at *macro
  expansion time*; everything inside is the code that will run.
- `apply` with a `lambda` built from the user's own lambda list is what
  makes `&optional` and `&key` work with no extra code.
- `(setf (gethash args cache) ...)` returns the stored value, so one form
  both stores and returns.
- The registry `*memo-caches*` is a plain `eq` table because it is keyed by
  symbols.
- `lcs` breaks ties toward the upper neighbor (`>=`), so for `"ABCBDAB"`
  and `"BDCABA"` it returns `"BCBA"`. A different tie rule gives a
  different, equally long answer.
- `knapsack` takes item `i` exactly when the table value changed between
  row `i-1` and row `i` at the current capacity.
</details>

<details><summary><code>tests/memo-tests.lisp</code></summary>

```lisp
;;;; memo-tests.lisp --- tests for defmemo and the dynamic programming problems

(in-package :ds-algo/tests)

(def-suite memo-suite :in all-tests :description "Memoization and DP tests.")
(in-suite memo-suite)

;;; defmemo

(defun atoms-of (tree)
  "Every atom in TREE, in order."
  (cond ((null tree) '())
        ((atom tree) (list tree))
        (t (append (atoms-of (car tree))
                   (atoms-of (cdr tree))))))

(defvar *calls* 0
  "How many times a memoized body has really run.")

(defmemo counted-square (n)
  "Square N, counting real calls."
  (incf *calls*)
  (* n n))

(defmemo counted-add (a b)
  (incf *calls*)
  (+ a b))

(defmemo memo-fib (n)
  (incf *calls*)
  (if (< n 2)
      n
      (+ (memo-fib (- n 1)) (memo-fib (- n 2)))))

(defmemo greeting ()
  (incf *calls*)
  "hello")

(defmemo counted-optional (a &optional (b 10))
  (incf *calls*)
  (+ a b))

(defmemo fails-for-big-n (n)
  (incf *calls*)
  (if (> n 2)
      (error "Too big: ~D" n)
      n))

(defmemo string-keyed (s)
  (incf *calls*)
  (length s))

(test defmemo-runs-the-body-once-per-argument-list
  (memo-clear 'counted-square)
  (setf *calls* 0)
  (is (= 9 (counted-square 3)))
  (is (= 9 (counted-square 3)))
  (is (= 1 *calls*))
  (is (= 16 (counted-square 4)))
  (is (= 2 *calls*)))

(test defmemo-keys-on-every-argument
  (memo-clear 'counted-add)
  (setf *calls* 0)
  (is (= 3 (counted-add 1 2)))
  (is (= 3 (counted-add 2 1)))
  (is (= 3 (counted-add 1 2)))
  (is (= 2 *calls*)))

(test defmemo-memoizes-recursive-calls
  (memo-clear 'memo-fib)
  (setf *calls* 0)
  (is (= 832040 (memo-fib 30)))
  (is (= 31 *calls*))                   ; fib 0 .. fib 30, once each
  (is (= 832040 (memo-fib 30)))
  (is (= 31 *calls*))
  (is (= 2880067194370816120 (memo-fib 90))))

(test defmemo-handles-no-arguments-and-optionals
  (memo-clear 'greeting)
  (memo-clear 'counted-optional)
  (setf *calls* 0)
  (is (string= "hello" (greeting)))
  (is (string= "hello" (greeting)))
  (is (= 1 *calls*))
  (is (= 11 (counted-optional 1)))
  (is (= 11 (counted-optional 1)))
  (is (= 3 (counted-optional 1 2)))
  (is (= 3 *calls*)))

(test defmemo-compares-arguments-with-equal
  (memo-clear 'string-keyed)
  (setf *calls* 0)
  (is (= 3 (string-keyed "abc")))
  (is (= 3 (string-keyed (copy-seq "abc"))))
  (is (= 1 *calls*)))

(test defmemo-does-not-cache-errors
  (memo-clear 'fails-for-big-n)
  (setf *calls* 0)
  (signals error (fails-for-big-n 5))
  (signals error (fails-for-big-n 5))
  (is (= 2 *calls*))
  (is (= 1 (fails-for-big-n 1))))

(test defmemo-keeps-the-docstring
  (is (string= "Square N, counting real calls."
               (documentation 'counted-square 'function))))

(test memo-clear-forgets-results
  (memo-clear 'counted-square)
  (setf *calls* 0)
  (counted-square 5)
  (memo-clear 'counted-square)
  (counted-square 5)
  (is (= 2 *calls*)))

(test memo-clear-only-touches-its-own-function
  (memo-clear 'counted-square)
  (memo-clear 'counted-add)
  (setf *calls* 0)
  (counted-square 2)
  (counted-add 1 1)
  (memo-clear 'counted-square)
  (counted-add 1 1)
  (is (= 2 *calls*)))

(test memo-clear-rejects-functions-that-are-not-memoized
  (signals error (memo-clear 'car))
  (signals error (memo-clear 'no-such-function-anywhere)))

(test defmemo-does-not-capture-the-callers-variables
  ;; The symbols below are in DS-ALGO, so they are exactly what a macro
  ;; would capture if it bound plain CACHE, ARGS, VALUE or FOUND itself.
  ;; (This lesson's solution names them that way; if you chose other
  ;; names, put yours here.) FUNCALL of a quoted name avoids a
  ;; compile-time "undefined function" warning for a function that the
  ;; test defines while it runs.
  (let ((ds-algo::cache 100)
        (ds-algo::args 20)
        (ds-algo::value 3)
        (ds-algo::found 1))
    (defmemo hygiene-probe (x)
      (+ x ds-algo::cache ds-algo::args ds-algo::value ds-algo::found))
    (is (= 125 (funcall 'hygiene-probe 1)))
    (is (= 125 (funcall 'hygiene-probe 1)))))

(test defmemo-expands-into-a-defun
  (let ((expansion (macroexpand-1 '(defmemo probe (x) x))))
    (is (consp expansion))
    (is (find 'defun (atoms-of expansion)))))

;;; Dynamic programming

(defun subsequence-p (small big)
  "True if the characters of SMALL appear in BIG in order."
  (let ((i 0))
    (loop for ch across big
          when (and (< i (length small)) (char= ch (char small i)))
            do (incf i))
    (= i (length small))))

(defun random-string (max-length alphabet)
  (let ((s (make-string (random (1+ max-length)))))
    (dotimes (i (length s) s)
      (setf (char s i) (char alphabet (random (length alphabet)))))))

;; Top-down versions, used as a second opinion for the bottom-up ones.
(defmemo reference-lcs-length (a b)
  (cond ((or (zerop (length a)) (zerop (length b))) 0)
        ((char= (char a 0) (char b 0))
         (1+ (reference-lcs-length (subseq a 1) (subseq b 1))))
        (t (max (reference-lcs-length (subseq a 1) b)
                (reference-lcs-length a (subseq b 1))))))

(defmemo reference-edit-distance (a b)
  (cond ((zerop (length a)) (length b))
        ((zerop (length b)) (length a))
        (t (min (1+ (reference-edit-distance (subseq a 1) b))
                (1+ (reference-edit-distance a (subseq b 1)))
                (+ (reference-edit-distance (subseq a 1) (subseq b 1))
                   (if (char= (char a 0) (char b 0)) 0 1))))))

(test lcs-known-answers
  (is (string= "" (lcs "" "")))
  (is (string= "" (lcs "abc" "")))
  (is (string= "" (lcs "" "abc")))
  (is (string= "" (lcs "abc" "xyz")))
  (is (string= "abc" (lcs "abc" "abc")))
  (is (string= "b" (lcs "b" "abc")))
  (is (string= "ace" (lcs "abcde" "ace")))
  (is (= 4 (length (lcs "ABCBDAB" "BDCABA")))))

(test lcs-result-is-a-common-subsequence
  (let ((*random-state* (sb-ext:seed-random-state 31)))
    (dotimes (i 100)
      (let* ((a (random-string 12 "abc"))
             (b (random-string 12 "abc"))
             (common (lcs a b)))
        (is (subsequence-p common a))
        (is (subsequence-p common b))))))

(test lcs-length-matches-the-top-down-version
  (let ((*random-state* (sb-ext:seed-random-state 32)))
    (dotimes (i 100)
      (let ((a (random-string 10 "abcd"))
            (b (random-string 10 "abcd")))
        (is (= (reference-lcs-length a b) (length (lcs a b))))))))

(test edit-distance-known-answers
  (is (= 0 (edit-distance "" "")))
  (is (= 3 (edit-distance "abc" "")))
  (is (= 3 (edit-distance "" "abc")))
  (is (= 0 (edit-distance "same" "same")))
  (is (= 3 (edit-distance "kitten" "sitting")))
  (is (= 2 (edit-distance "flaw" "lawn")))
  (is (= 1 (edit-distance "a" "b")))
  (is (= 1 (edit-distance "cat" "cart")))
  (is (= 2 (edit-distance "abc" "ABc"))))

(test edit-distance-properties
  (let ((*random-state* (sb-ext:seed-random-state 33)))
    (dotimes (i 100)
      (let ((a (random-string 8 "abc"))
            (b (random-string 8 "abc"))
            (c (random-string 8 "abc")))
        (is (= (edit-distance a b) (edit-distance b a)))
        (is (= 0 (edit-distance a a)))
        (is (<= (edit-distance a c)
                (+ (edit-distance a b) (edit-distance b c))))
        (is (>= (edit-distance a b) (abs (- (length a) (length b)))))
        (is (<= (edit-distance a b) (max (length a) (length b))))))))

(test edit-distance-matches-the-top-down-version
  (let ((*random-state* (sb-ext:seed-random-state 34)))
    (dotimes (i 100)
      (let ((a (random-string 8 "abc"))
            (b (random-string 8 "abc")))
        (is (= (reference-edit-distance a b) (edit-distance a b)))))))

(test knapsack-known-answers
  (multiple-value-bind (value chosen) (knapsack '() 10)
    (is (= 0 value))
    (is (null chosen)))
  (multiple-value-bind (value chosen) (knapsack '((5 . 10)) 0)
    (is (= 0 value))
    (is (null chosen)))
  (multiple-value-bind (value chosen) (knapsack '((5 . 10)) 5)
    (is (= 10 value))
    (is (equal '((5 . 10)) chosen)))
  (multiple-value-bind (value chosen) (knapsack '((6 . 10)) 5)
    (is (= 0 value))
    (is (null chosen)))
  ;; The classic: greedy by value-per-weight takes the 10 . 60 first and
  ;; then cannot fit the rest well; the best is the two heavier items.
  (multiple-value-bind (value chosen)
      (knapsack '((10 . 60) (20 . 100) (30 . 120)) 50)
    (is (= 220 value))
    (is (equal '((20 . 100) (30 . 120)) chosen))))

(test knapsack-zero-weight-and-duplicate-items
  (multiple-value-bind (value chosen) (knapsack '((0 . 7) (3 . 4) (3 . 4)) 3)
    (is (= 11 value))
    (is (= 2 (length chosen))))
  (is (= 8 (knapsack '((3 . 4) (3 . 4) (3 . 4)) 6))))

(test knapsack-rejects-a-bad-capacity
  (signals error (knapsack '((1 . 1)) -1)))

(defun brute-force-knapsack (items capacity)
  "Best value over every subset of ITEMS that fits in CAPACITY."
  (if (null items)
      0
      (let ((without (brute-force-knapsack (rest items) capacity))
            (weight (car (first items))))
        (if (> weight capacity)
            without
            (max without
                 (+ (cdr (first items))
                    (brute-force-knapsack (rest items)
                                          (- capacity weight))))))))

(test knapsack-matches-brute-force
  (let ((*random-state* (sb-ext:seed-random-state 35)))
    (dotimes (i 100)
      (let ((items (loop repeat (random 8)
                         collect (cons (random 8) (random 20))))
            (capacity (random 20)))
        (multiple-value-bind (value chosen) (knapsack items capacity)
          (is (= (brute-force-knapsack items capacity) value))
          (is (<= (reduce #'+ chosen :key #'car) capacity))
          (is (= value (reduce #'+ chosen :key #'cdr)))
          (is (subsequence-of-list-p chosen items)))))))

(defun subsequence-of-list-p (small big)
  "True if SMALL's elements appear in BIG in order (EQUAL), so chosen
items are real input items, listed in input order."
  (cond ((null small) t)
        ((null big) nil)
        ((equal (first small) (first big))
         (subsequence-of-list-p (rest small) (rest big)))
        (t (subsequence-of-list-p small (rest big)))))
```
</details>

## Next

[Topic 15: string search](topic-15-string-search.md): three ways to find a
pattern in a text, a `char` versus `schar` benchmark, and a modular
rolling hash.

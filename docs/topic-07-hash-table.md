# Topic 7: A hash table, conditions and restarts

A hash table finds a value by key in (nearly) constant time, no matter how
many entries it holds. You'll build one from a plain vector and a hash
function, the way every textbook does, and then use it to learn the part
of Common Lisp that has no real counterpart in most other languages: the
**condition system**. In most languages an error unwinds the stack to the
nearest handler. In Lisp, code can signal an error and *offer ways to
recover*, and code far above it can pick one, with the stack still intact.
You've been using that already: it's the list of restarts in the SLIME
debugger.

Read the [introduction](introduction.md) first if you haven't. This lesson
builds on how Topic 2 used `define-condition` and `handler-case`, and
touches nothing from Topics 3 to 6.

## Goals

By the end you will be able to:

- Explain how a hash table works: hash, bucket, collision, load factor,
  and rehashing when the table grows.
- Explain what `sxhash` guarantees, why a hash table can use it for
  `eq`, `eql` and `equal`, and why it can't for `equalp`.
- Write a `(setf ...)` function that also works with `incf`.
- Choose between `handler-case` and `handler-bind`, and say what each does
  to the stack.
- Offer restarts with `restart-case`, and invoke them with
  `invoke-restart` and with the standard `use-value` and `store-value`.
- Pick a restart interactively in the SLIME debugger, and write the
  `:interactive` part that asks you for a value.
- Check a table against CL's own `hash-table` on random operations.

## What you'll build

| Name | Notes |
|------|-------|
| `hashmap` | struct type |
| `(make-hashmap &key (test 'eql) (size 16))` | `test` is one of the symbols `eq`, `eql`, `equal`; `size` is the initial number of buckets. Anything else is an error |
| `(hashmap-get key map &optional default)` | `(values value found-p)`; on a miss, `(values default nil)` |
| `(setf (hashmap-get key map) value)` | store or replace; returns `value` |
| `(hashmap-remove key map)` | `T` if the key was present, else `NIL` |
| `(hashmap-count map)` | number of entries |
| `(hashmap-keys map)` | fresh list of keys, in no particular order |
| `(hashmap-to-alist map)` | fresh alist of `(key . value)`, in no particular order |
| `(hashmap-ref key map)` | the value, or signals `key-not-found` with two restarts |
| `key-not-found` | condition (an `error`); reader `key-not-found-key` |

It's a hash table with **separate chaining**: a vector of buckets, each
bucket a list of `(key . value)` conses. A key goes in bucket `(mod (sxhash
key) (length buckets))`. When the count passes three quarters of the
number of buckets, the table doubles its bucket vector and moves every
entry (a **resize**, or **rehash**).

`hashmap-get` returns two values for the reason `gethash` does: a stored
`NIL` and a missing key look the same in the first value. `hashmap-ref` is
the strict version, and the one that offers restarts.

## Concepts

### Hashing

A **hash function** turns a key into a number. The table uses the number
modulo the bucket count to pick a bucket, then searches only that bucket.
Two keys landing in the same bucket is a **collision**, which separate
chaining handles by keeping a list per bucket. If the table has about as
many buckets as entries, each bucket holds about one entry and the search
is a few steps. If it has far too few, the lists grow, and the table
degrades toward a linear search. That's why it grows.

```
 count = 5, buckets = 8                      after one more entry:
 count/buckets = 0.625  (ok)                 count = 7, buckets = 8: 7/8 > 3/4
 0: ()                                       resize to 16 buckets, then
 1: ((:a . 1))                               recompute every entry's bucket:
 2: ()                                       an entry that was in bucket 3
 3: ((:d . 4) (:b . 2))   <- collision       of 8 may now be in 3 or 11,
 ...                                         so entries can't just be copied.
```

CL gives you a hash function, `sxhash`. Its one guarantee:

> If `(equal a b)`, then `(= (sxhash a) (sxhash b))`.

```lisp
(= (sxhash "abc") (sxhash (copy-seq "abc")))   ; => T   (equal strings)
(eql "abc" (copy-seq "abc"))                   ; => NIL (different objects)
(= (sxhash '(1 2)) (sxhash (list 1 2)))        ; => T
(equalp "abc" "ABC")                           ; => T
(= (sxhash "abc") (sxhash "ABC"))              ; => NIL
```

That guarantee is enough for three of the four standard tests. Anything
`eq` is `eql`, and anything `eql` is `equal`, so two keys the table
considers the same always have the same `sxhash`, and land in the same
bucket. (Two keys with the same hash needn't be the same key; the test
decides that inside the bucket.) The reverse isn't needed: for an `eq`
table, two `equal` strings share a bucket but the `eq` test still tells
them apart.

It is **not** enough for `equalp`, which treats `"abc"` and `"ABC"` as
the same key while `sxhash` gives them different hashes, so they'd land in
different buckets and never meet. A table for `equalp` needs its own hash
function, which is why `make-hashmap` accepts only three tests.

### Association lists and `:test`

Each bucket is an **alist**, a list of conses. `assoc` finds the cons whose
`car` matches:

```lisp
(assoc "b" '(("a" . 1) ("b" . 2)) :test 'equal)   ; => ("b" . 2)
(assoc :z '((:a . 1)))                            ; => NIL
```

`:test` takes a function, or a symbol naming one, which is how
`make-hashmap` can store just `'equal` in the struct and pass it along.
`assoc` returns the *cons* itself, so you can change its `cdr` in place,
and `(setf (cdr entry) value)` updates the table without searching twice.
`delete` removes an element from a list, possibly modifying it:

```lisp
(delete 2 (list 1 2 3))          ; => (1 3)
```

Use the result, not the original variable: `delete` is allowed to destroy
the list you gave it.

### Validating arguments with `check-type`

`(check-type test (member eq eql equal))` signals a `type-error` if `test`
isn't one of those symbols, and offers a `store-value` restart so someone
can supply a correct one and continue. It's a one-line argument check, and
Topic 8 compares it with `declare`. You'll see its restart in the debugger
in Part 8.

### Setf functions, and `incf`

Topic 2 gave `stack-peek` a setf function. The general form:

```lisp
(defun (setf thing) (new-value arg1 arg2) ...)   ; called by (setf (thing a1 a2) v)
```

The new value comes *first*. A place like `(hashmap-get key map)` works
with `incf`, `push` and friends only if its setf function accepts the same
arguments as the reader, including any optional ones. You'll see an error
that says that in Part 5.

### Handlers: `handler-case` and `handler-bind`

You know `handler-case`:

```lisp
(handler-case (/ 1 0)
  (division-by-zero () :nope))     ; => :NOPE
```

When the error is signaled, Lisp finds the `handler-case`, **unwinds the
stack** to it (everything between is gone), and runs the clause. It's
`try`/`catch`.

`handler-bind` is different. Its handler function is called **at the point
where the error was signaled**, on top of the stack that's still there:

```lisp
(handler-bind ((error (lambda (c) (format t "saw: ~a~%" c))))
  (error "oops"))
;; prints "saw: oops", then, because the handler returned
;; instead of transferring control, the error carries on to the debugger.
```

A handler that returns has *declined*, and the search for another handler
continues. To resolve the error, the handler must transfer control
somewhere: `throw`, a non-local exit, or **invoke a restart**. That is the
point of the next section.

### Restarts

A **restart** is a named way to continue from a particular place. A
function that hits a problem it can't decide about establishes restarts
describing its options; the *caller*, or the debugger, picks one.

```lisp
(defun parse-digit (char)
  (or (digit-char-p char)
      (restart-case (error "Not a digit: ~s" char)
        (use-value (v)
          :report "Use a digit instead."
          v)
        (skip-char ()
          :report "Skip it."
          nil))))

(parse-digit #\7)      ; => 7
```

`restart-case` wraps a form, and lists restart clauses after it: a name,
a lambda list (what it takes), options like `:report`, and a body that
returns the value of the whole `restart-case`. If the form returns
normally, the clauses do nothing. If it signals, the restarts are
*available* while the handlers run.

```lisp
(handler-bind ((error (lambda (e)
                        (declare (ignore e))
                        (invoke-restart 'use-value 0))))
  (parse-digit #\x))                      ; => 0

(handler-bind ((error (lambda (e)
                        (declare (ignore e))
                        (invoke-restart 'skip-char))))
  (map 'list #'parse-digit "1x3y"))       ; => (1 NIL 3 NIL)

(handler-bind ((error (lambda (e)
                        (declare (ignore e))
                        (invoke-restart 'use-value 0))))
  (map 'list #'parse-digit "1x3y"))       ; => (1 0 3 0)
```

Look at the last two. The same code, `parse-digit` called by `map`, got
two different recoveries, chosen far away from where the problem
happened, *without unwinding*: the `map` carried on after the restart.
That's the division of labor: the low-level code knows what it *can* do
(substitute a value, skip), the high-level code knows what it *wants*.
Neither has to know the other's details.

Tools for looking at restarts:

```lisp
(find-restart 'skip-char)       ; => NIL, none active here
(compute-restarts)              ; every active restart, innermost first
(restart-name r)                ; the name of a restart object
```

`(invoke-restart 'nope)` with no such restart is an error: *No restart
NOPE is active.*

Why does the order of handlers and `restart-case` matter? A handler runs
while the restarts are still there. If you use `handler-case` instead,
Lisp unwinds the stack to it first, and the restarts, which lived in the
frames that were just thrown away, are gone. In a `handler-case` clause,
`(find-restart 'skip-char)` is `NIL`. You'll test exactly this.

### The standard restart names

Four names have conventional meanings, and CL provides a function for
each that finds the restart of that name and invokes it:

- `use-value`: "use this value in place of the problem value."
- `store-value`: "use this value, and also remember it."
- `continue`: "ignore the problem and go on."
- `abort`: "give up this whole operation."

```lisp
(handler-bind ((error (lambda (c) (use-value 0 c))))
  (parse-digit #\x))                      ; => 0
(use-value 1)                             ; => NIL, no such restart here
```

`(use-value 0 c)` is almost the same as `(invoke-restart 'use-value 0)`.
The functions take an optional condition, which makes them prefer a
restart tied to that condition, and they return `NIL` instead of signaling
if there's no such restart. Notice `parse-digit`'s clause is called
`use-value`: that makes it a restart the standard function can find. A
restart named `skip-char` can't be reached that way.

`use-value` and `store-value` are CL symbols. You aren't defining or
rebinding the functions, only using the symbols as names of restarts in
`restart-case`, which is fine.

### `:interactive`

Choosing a restart in the debugger passes it **no arguments**. A restart
with a parameter, like `(use-value (v) ...)`, needs a way to get a value
from the person. The `:interactive` option takes a function that returns a
list of arguments, and the debugger calls it:

```lisp
(use-value (v)
  :report "Use a digit instead."
  :interactive (lambda () (list (read)))   ; ask, then wrap in a list
  v)
```

The usual convention is to read an expression from `*query-io*`, the
stream for asking the user questions, and `eval` it, so the person can type
`42` or `(+ 40 2)`.

---

## Setup

1. Create `src/hashmap.lisp`:

   ```lisp
   ;;;; hashmap.lisp --- a hash table with separate chaining

   (in-package :ds-algo)
   ```

2. Create `tests/hashmap-tests.lisp`:

   ```lisp
   ;;;; hashmap-tests.lisp --- tests for the hash table

   (in-package :ds-algo/tests)

   (def-suite hashmap-suite :in all-tests :description "Hash table tests.")
   (in-suite hashmap-suite)
   ```

3. In `ds-algo.asd`, add `(:file "hashmap")` after the last component of
   `ds-algo` (it belongs after `"linked-list"`), and `(:file
   "hashmap-tests")` after the last test component.
4. Export the whole API now, under a `;; hash table` comment at the end of
   the `:export` list: `#:hashmap`, `#:make-hashmap`, `#:hashmap-get`,
   `#:hashmap-remove`, `#:hashmap-count`, `#:hashmap-keys`,
   `#:hashmap-to-alist`, `#:hashmap-ref`, `#:key-not-found` and
   `#:key-not-found-key`. Exporting `hashmap-get` also exports its setf
   function. `C-c C-c` the `defpackage`.

---

## Part 1: Get, set and count

### Design

Make `hashmap` a `defstruct` with three slots:

- `buckets`: a `simple-vector` of lists. **Call it `buckets`**: one test
  uses `ds-algo::hashmap-buckets`, because nothing public shows how many
  buckets there are.
- `entry-count`: how many entries. (Not `count`: the accessor would be
  `hashmap-count`, which is your *public* function, and you want that to
  have a docstring.)
- `test`: the symbol `eq`, `eql` or `equal`.

Use `(:constructor %make-hashmap)` so the struct's own constructor is
private, and write `make-hashmap` yourself as an ordinary function: it
does the validation (`check-type` for `test` and for `size` being a
positive integer), then creates the bucket vector with
`(make-array size :initial-element nil)`.

Keep the bucket search in two small internal functions, because every
operation needs them: one that gives the bucket **index** for a key, and
one that returns the **entry** (the `(key . value)` cons) for a key or
`NIL`. Name them with a `hashmap-` prefix so they can't collide with
helpers in later topics; they're in the same package.

### Tests first

| Test | Checks |
|------|--------|
| `new-hashmap-is-empty` | count 0; `(multiple-value-list (hashmap-get :a m))` is `(NIL NIL)` |
| `set-and-get` | `(setf (hashmap-get :a m) 1)` returns 1; two keys set; each comes back as `(value T)`; count 2 |
| `setting-an-existing-key-replaces-the-value` | set `:a` twice; count 1, the second value wins |
| `get-default-and-found-p` | a miss with a default gives `(:none NIL)`; after storing `NIL`, a lookup gives `(NIL T)` even with a default, so `found-p` is what tells them apart |
| `nil-is-a-legal-key` | store under `NIL`, read it back |
| `make-hashmap-validates-its-arguments` | `signals error` for `:test 'equalp`, `:test 'string=`, `:size 0` and `:size -4` |
| `tiny-initial-size-still-works` | `:size 1`; store 50 integer keys; count 50; every key reads back |

Write them, run, and watch them fail. Then implement the struct,
`make-hashmap`, the two helpers, `hashmap-get`, `(setf hashmap-get)` and
`hashmap-count`, each with a docstring.

For `(setf hashmap-get)`: look the key up first. If the entry exists,
replace its `cdr`; if not, add a new `(key . value)` cons to the front of
the right bucket and increase the count. Either way, return the value.
Don't resize yet; Part 4 does.

Try it:

```lisp
(defvar *m* (make-hashmap))
(setf (hashmap-get :a *m*) 1)
*m*     ; the struct prints, buckets and all
```

Use `C-c I` on `*m*` to look at the buckets vector and the lists in it.

**Checkpoint:** the seven tests pass.

---

## Part 2: Which test, and why `sxhash`

Tests first:

| Test | Checks |
|------|--------|
| `test-argument-chooses-the-equality` | default (`eql`) table: store under `(copy-seq "key")`, then look up another `(copy-seq "key")`: found-p is `NIL`. `equal` table: the same lookup finds it. Also an `equal` table with a list key `(list 1 2)` finds a different `(list 1 2)` |
| `eq-test-works-on-symbols-and-fixnums` | an `eq` table finds `:a` and `42` |

Why `copy-seq`? Two equal string literals in one file might be the very
same object, which would make `eql` succeed by accident.

The first test probably passes already if your helper passes `(hashmap-test
map)` to `assoc` as `:test`. If it doesn't, that's the fix: the entry
search must use the table's own test, not a fixed one.

Experiment (REPL, no test):

1. `(sxhash "abc")` and `(sxhash (copy-seq "abc"))`: same number.
2. In an `eql` table, store under `(copy-seq "abc")` and ask for another
   copy. Both strings have the same hash, so they share a bucket; they
   still aren't the same key, because `eql` says no. The hash only
   narrows the search; the test decides.
3. Why `eq` is fine with `sxhash` but `equalp` isn't: re-read the Concepts
   section and explain it to yourself in one sentence before you move on.

**Checkpoint:** both tests pass; you can say why `make-hashmap` rejects
`equalp`.

---

## Part 3: Remove, keys and alist

Tests first:

| Test | Checks |
|------|--------|
| `remove-reports-whether-it-removed` | with `:a` and `:b` stored: removing `:a` returns `T`; again returns `NIL`; a never-stored key `NIL`; count is 1; `:a` is gone and `:b` is still there; storing `:a` again works and count is 2 |
| `keys-and-alist-list-every-entry` | store keys 0 to 9 with value `(* i i)`. `(sort (hashmap-keys m) #'<)` is `(0 ... 9)`; sorting `hashmap-to-alist` by `car` gives `((0 . 0) (1 . 1) ... (9 . 81))`. Order isn't specified, so the test sorts |
| `hashmap-to-alist-returns-fresh-conses` | `setf` the `cdr` of the first pair of a returned alist; the map still holds the original value |

Also extend `new-hashmap-is-empty` so `hashmap-keys` and `hashmap-to-alist`
on a new map are `NIL`, and `nil-is-a-legal-key` so the `NIL` key can be
removed.

Implement:

- `hashmap-remove`: find the bucket, find the entry, and if it's there,
  delete it from the bucket list (`delete` with `:test #'eq`, on the
  entry cons itself), store the result back in the bucket, and decrease
  the count. Return `T`, or `NIL` if the key wasn't there.
- `hashmap-to-alist`: walk every bucket, and for each entry collect a
  **new** cons with the same key and value. That's what "fresh" means
  here: the test above fails if you hand out the table's own conses.
- `hashmap-keys`: built on `hashmap-to-alist`.

`hashmap-to-alist` is a good place for a `loop` with `across` over the
buckets and a nested loop over each list (`loop for bucket across
buckets append (loop for entry in bucket collect ...)`).

**Checkpoint:** the three tests and the extended ones pass.

---

## Part 4: Growing

Tests first:

| Test | Checks |
|------|--------|
| `table-grows-to-keep-the-load-factor-under-three-quarters` | `:size 4`; insert integers 0 to 999, and after *each* insertion check `(<= (* 4 (hashmap-count m)) (* 3 (length (ds-algo::hashmap-buckets m))))`. At the end there are more than 1000 buckets, and the keys, sorted, are exactly 0 to 999 (a resize that loses or duplicates entries fails this) |

The `::` in `ds-algo::hashmap-buckets` is white-box testing: the test
reaches into an internal accessor, because the bucket count isn't public.
That's a trade-off to make deliberately and rarely, and it's why the test
file says so in a comment.

The load factor is count divided by buckets. Comparing `4 * count` with
`3 * buckets` is the same check using integers only, with no fractions or
floating point.

Run it: it fails at the first insertion that crosses the line.

Implement `hashmap-resize` (internal): make a new bucket vector of the
requested size, install it in the struct, and for each entry of the old
buckets, recompute its bucket index (the index depends on the *length* of
the vector, so it changes) and put it there. Entries are moved, not
copied: the same conses. Then call it from `(setf hashmap-get)`, after a
*new* entry is added, when count exceeds three quarters of the buckets;
double the size each time. Replacing an existing key's value must never
grow the table.

### Watch it happen

Trace the resize while you fill a small table: put the cursor on
`hashmap-resize` in its `defun` and press `C-c C-t`. Then:

```lisp
(let ((m (make-hashmap :size 4)))
  (dotimes (i 6) (setf (hashmap-get i m) i))
  (length (ds-algo::hashmap-buckets m)))
```

The trace prints one call, `(DS-ALGO::HASHMAP-RESIZE #S(HASHMAP ...) 8)`,
showing the table still holding its old 4 buckets and the new size, 8.
It happens when the fourth entry makes 4/4 exceed three quarters. (A
third entry would be 3/4, which is not *more than* 3/4.) The `let` then
returns 8. `C-c C-t` again
turns tracing off.

Now see what resizing buys. Comment out the call to `hashmap-resize`,
recompile, and in the REPL run:

```lisp
(let ((m (make-hashmap :size 16)))
  (dotimes (i 1000) (setf (hashmap-get i m) i))
  (reduce #'max (map 'list #'length (ds-algo::hashmap-buckets m))))
```

That's the longest chain. With the resize disabled it's about 64 (1000
entries in 16 buckets). With it enabled, it's 1 for these integer keys.
Put the call back, `C-c C-c`, and rerun the suite.

**Checkpoint:** the growth test passes, and you've seen the chain length
fall.

---

## Part 5: `incf` on a table entry

A word counter is the classic hash table program:

```lisp
(let ((counts (make-hashmap :test 'equal)))
  (dolist (word '("a" "b" "a"))
    (incf (hashmap-get word counts 0)))
  (hashmap-to-alist counts))
;; => (("b" . 1) ("a" . 2)), in some order
```

Tests first: `incf-works-through-the-setf-function`: with the default test,
`incf` the entry `(hashmap-get word m 0)` for each of `:a :b :a :a` and
check that `:a` is 3 and `:b` is 1.

Run it. It fails with *invalid number of arguments: 4*, and this is worth
understanding. `(incf (hashmap-get word m 0))` expands into a call to
`(setf hashmap-get)` with the new value, then `word`, `m` **and `0`**: the
optional default, because the place form had four parts and `incf` passes
all of them along. Your setf function takes three arguments. Read the
error in the debugger and find the `(SETF HASHMAP-GET)` frame in the
backtrace: its arguments are the new value, the key, the map and the 0.

Fix: let `(setf hashmap-get)` take the same optional `default`, and ignore
it (`(declare (ignore default))` right after the lambda list). The default
matters when *reading* the old value, which `incf` does through
`hashmap-get`; the setf function has no use for it.

**Checkpoint:** the word counter works, and you can say why the setf
function has a parameter it ignores.

---

## Part 6: Check it against CL's hash table

If you have a trusted implementation, run both on the same random
operations and compare, as in Topic 6. Add this test:

```lisp
(test random-operations-match-cl-hash-table
  (let ((state (sb-ext:seed-random-state 17))
        (m (make-hashmap :test 'equal :size 2))
        (reference (make-hash-table :test 'equal)))
    (dotimes (step 2000)
      (let ((key (format nil "k~d" (random 60 state))))
        (ecase (random 3 state)
          (0 (setf (hashmap-get key m) step
                   (gethash key reference) step))
          (1 (is (eq (and (nth-value 1 (gethash key reference)) t)
                     (hashmap-remove key m)))
             (remhash key reference))
          (2 (is (equal (multiple-value-list (gethash key reference))
                        (multiple-value-list (hashmap-get key m))))))
        (is (= (hash-table-count reference) (hashmap-count m)))))
    (is (equal (sort (loop for k being the hash-keys of reference collect k)
                     #'string<)
               (sort (hashmap-keys m) #'string<)))))
```

Read it first. `:size 2` forces many resizes. Sixty keys over 2000
operations means lots of overwrites and removals of keys that exist and
keys that don't. `gethash` returns the same two values as `hashmap-get`,
so they compare directly.

It should pass at once. Then see whether it has teeth: in
`hashmap-remove`, forget to decrease the count. Which check fails, and on
which step? Put it back.

**Checkpoint:** the random test passes.

---

## Part 7: Strict lookup, and restarts

`hashmap-get` can't say "this key was supposed to be here". Add
`hashmap-ref`, which returns the value if the key is present and signals
`key-not-found` otherwise, and which offers two restarts so that callers
can recover.

### Tests first

| Test | Checks |
|------|--------|
| `hashmap-ref-returns-present-values` | a stored `NIL` is returned (not an error); a stored `2` is returned |
| `hashmap-ref-signals-key-not-found` | `signals key-not-found` and `signals error`; `handler-case` with a `key-not-found` clause gets `(key-not-found-key c)` equal to the missing key; the condition prints to a non-empty string |
| `key-not-found-offers-use-value-and-store-value` | in a `handler-bind` handler, collect `(mapcar #'restart-name (compute-restarts c))`, then invoke `use-value` with `NIL` to finish; afterwards, both `use-value` and `store-value` are `member`s of the collected names |
| `use-value-returns-without-storing` | a `handler-bind` handler that calls `(invoke-restart 'use-value 42)`; `hashmap-ref` returns 42; the map's count is still 0 and `hashmap-get` still says not found |
| `store-value-stores-and-returns` | the same with `store-value` and 7: the call returns 7, count is 1, `hashmap-get` returns 7, and a second `hashmap-ref` of that key returns 7 with no handler |
| `standard-restart-functions-work-too` | handlers written as `(lambda (c) (use-value :default c))` and `(lambda (c) (store-value :stored c))` behave as above, so the standard functions find your restarts |
| `handler-case-unwinds-so-restarts-are-gone` | `handler-case` with a `key-not-found` clause that returns `:has-restart` if `(find-restart 'use-value)` is non-`NIL` and `:no-restart` otherwise; the result is `:no-restart` |
| `a-handler-can-supply-defaults-for-a-whole-computation` | with `:a` stored as 10, `(+ (hashmap-ref :a m) (hashmap-ref :b m) (hashmap-ref :c m))` inside a `handler-bind` whose handler is `(lambda (c) (use-value 0 c))` is 10: the handler recovers from *two* failures, and the addition carries on |

For the handlers, remember a `(lambda (c) ...)` that doesn't use `c` should
say `(declare (ignore c))`.

Run them: undefined function and undefined condition. Note, too, that
`key-not-found` is a subclass of `error`, as the contract for every
condition in this course says.

### Implement

1. `define-condition key-not-found`: a subclass of `error`, a `key` slot
   with `:initarg :key` and reader `key-not-found-key`, a `:report`
   function that prints `No entry for key ~s.` (with the key), and a
   `:documentation` string.
2. `hashmap-ref`. Look the key up with `hashmap-get`. If it was found,
   return the value. If not, signal `key-not-found` with `error`, passing
   the key, **inside a `restart-case`** whose two clauses are named
   `use-value` and `store-value`, each taking one parameter, the
   replacement value. The `use-value` clause just returns the
   replacement. The `store-value` clause stores it under the key with
   `(setf (hashmap-get ...))`, which returns it too. Give each a
   `:report` string, which is what the debugger prints. (The ones used
   while checking this lesson were "Use a value in place of the missing
   one." and "Store a value under the key, then use it.", but yours may
   differ; the tests check the names only.)
3. A docstring that says what it signals and what the restarts do.

When the tests pass, add the interactive part: both restarts need an
`:interactive` option, a function returning a list of arguments. Write a
small internal helper, `read-replacement-value`, that writes a prompt to
`*query-io*`, calls `finish-output` on it, `read`s an expression from
`*query-io*`, and returns the `eval` of what it read. Each restart's
`:interactive` is then `(lambda () (list (read-replacement-value)))`.
(`eval` is how `use-value` conventionally accepts `42` or `(+ 40 2)`; it
means you shouldn't point this at untrusted input.)

You can check the helper without a debugger: bind `*query-io*` to a stream
over a string.

```lisp
(with-input-from-string (in "(+ 40 2)")
  (let ((*query-io* (make-two-way-stream in *standard-output*)))
    (handler-bind ((key-not-found
                     (lambda (c)
                       (declare (ignore c))
                       (invoke-restart-interactively 'use-value))))
      (hashmap-ref :missing (make-hashmap)))))
;; prints the prompt, then returns 42
```

`invoke-restart-interactively` does what the debugger does: it calls the
restart's `:interactive` function to get the arguments.

**Checkpoint:** all eight tests pass, and the one-liner above returns 42.

---

## Part 8: Choose a restart in the debugger

This is the payoff. In the REPL:

```lisp
(defvar *m* (make-hashmap))
(setf (hashmap-get :a *m*) 1)
(hashmap-ref :missing *m*)
```

The debugger opens, with your report text as the condition:

```
No entry for key :MISSING.
   [Condition of type KEY-NOT-FOUND]

Restarts:
 0: [USE-VALUE] Use a value in place of the missing one.
 1: [STORE-VALUE] Store a value under the key, then use it.
 ...then SLIME's own restarts, which return you to the REPL
```

Your two restarts are the first two, because they were established most
recently (innermost first). The rest are SLIME's.

1. Press **`0`**. Your `:interactive` function reads from `*query-io*`,
   and SLIME routes that read to the REPL buffer: switch to the REPL
   (`C-c C-z`) if it isn't visible, type `42` and press RET. The REPL returns 42.
   Check `(hashmap-count *m*)`: still 1. Use-value didn't store anything.
2. Run `(hashmap-ref :missing *m*)` again and press **`1`**. Enter `(+ 40
   2)`. The REPL returns 42, and this time `(hashmap-get :missing *m*)` is
   `42` and `T`, and the count is 2. Run `(hashmap-ref :missing *m*)` once
   more: no debugger, since the key exists now.
3. In the debugger, look at the backtrace. Find `HASHMAP-REF` with its
   arguments. Press `e` on that frame and evaluate `key`. The stack is
   alive underneath you, which is the difference between a *handler* and a
   *restart chosen after the fact*. (Exit with `a`.)

You've just done by hand what `handler-bind` did in the tests: some code
chose a restart. The difference is who chose. The test's handler chose
automatically, a policy; in the debugger, you chose. `hashmap-ref` didn't
change.

### The standard library does the same

`check-type` offers `store-value` too. Try:

```lisp
(make-hashmap :test 'equalp)
```

The debugger shows `The value of TEST is EQUALP, which is not of type
(MEMBER ...)`, with a restart like `[STORE-VALUE] Supply a new value for
TEST.` Choose it and enter `'equal`: `make-hashmap` carries on with the new
value and returns a table. The check ran again on your replacement, and
passed. (You can do this without the debugger too:
`(handler-bind ((type-error (lambda (c) (declare (ignore c)) (invoke-restart
'store-value 'equal)))) (make-hashmap :test 'equalp))`.)

### `handler-case` versus `handler-bind`, once more

Run both and compare:

```lisp
(handler-case (hashmap-ref :nope *m*)
  (key-not-found (c) (list :caught (key-not-found-key c))))
;; => (:CAUGHT :NOPE)

(handler-bind ((key-not-found (lambda (c) (use-value :substitute c))))
  (hashmap-ref :nope *m*))
;; => :SUBSTITUTE
```

The first gives up on the lookup and reports. The second *finishes* it.
Which is right depends on whether the caller can do something sensible; a
library function offers the choice by establishing restarts.

---

## Part 9: Compare with CL's own

CL has hash tables built in. Work out the equivalents:

| Yours | CL's |
|-------|------|
| `(make-hashmap :test 'equal)` | `(make-hash-table :test 'equal)` |
| `(hashmap-get k m)` | `(gethash k h)` (same two values) |
| `(setf (hashmap-get k m) v)` | `(setf (gethash k h) v)` |
| `(hashmap-remove k m)` | `(remhash k h)` |
| `(hashmap-count m)` | `(hash-table-count h)` |
| `(hashmap-keys m)` | `(loop for k being the hash-keys of h collect k)` |

CL's also has `maphash`, `with-hash-table-iterator`, and tests `eq`, `eql`,
`equal`, `equalp`, with automatic resizing and its own hashing. Time a
hundred thousand integer insertions on both:

```lisp
(time (let ((m (make-hashmap))) (dotimes (i 100000) (setf (hashmap-get i m) i))))
(time (let ((h (make-hash-table))) (dotimes (i 100000) (setf (gethash i h) i))))
```

On the machine these lessons were checked on, yours took about 11 ms and
CL's about 2 ms. Yours isn't bad; it's
general and unoptimized. The built-in table is also *not* the right tool
for every job in this course. Later topics use CL hash tables where
they're the point (a trie, a graph's adjacency lists), and your own
`hashmap` where you're studying the structure itself.

---

## Part 10: Prove it from files, then commit

```sh
make test
```

It must pass in a fresh image. Confirm that nothing is commented out
from Part 4, that no traces are left on, and that `hashmap-resize` is
called from `(setf hashmap-get)`. Commit: one commit for the topic.

## Going further

- **Print it nicely.** Give `hashmap` a `print-object` method (a struct
  can have one) showing `#<HASHMAP 3 entries>` rather than every bucket.
  Use `print-unreadable-object` as in Topic 6.
- **`hashmap-map`.** `(hashmap-map fn map)` calling `fn` on each key and
  value, like `maphash`. Then `do-hashmap`, a macro, once you've met macros
  in Topic 14.
- **A restart that retries.** Add a third restart to `hashmap-ref`,
  `retry`, that looks the key up again. When would a caller invoke it,
  after fixing the cause with `store-value` from another handler?
- **A condition hierarchy.** Make `key-not-found` a subclass of a
  `hashmap-error` that is itself an `error`, and handle both levels.
- **Shrinking.** Halve the table when the load drops below a quarter. Why
  not at exactly the point you'd have grown?
- **`sxhash` is not everything.** In the SBCL these lessons were checked
  with (2.6), `sxhash` of two different non-string vectors, such as
  `(make-array 2)` and `(vector 1)`, returned the *same* number: every such
  key would land in one bucket. Look for it, then think about what a table
  with `equal` keys of that kind would do to your chains.
- **Mutable keys.** Store a list as a key in an `equal` table, then modify
  the list. Why can you no longer find the entry?
- **Open addressing.** Replace the buckets-of-lists with a single vector,
  probing the next slot on a collision. What does deletion have to do?
- **`warn` and `muffle-warning`.** A warning is a condition too, with its
  own standard restart. Make `hashmap-ref` signal a warning, and muffle it.

## Definition of done

- [ ] Every function and the condition in the table is exported and has a
      docstring (check with `C-c C-d d`).
- [ ] `make-hashmap` rejects tests other than `eq`, `eql`, `equal`, and a
      non-positive size.
- [ ] Tests cover: empty, one entry, many, duplicates, a stored `NIL`, a
      `NIL` key, the found-p value, removal of present and absent keys,
      growth under a tiny initial size, and every test function.
- [ ] The random test against CL's `hash-table` passes.
- [ ] `hashmap-ref` has a test for each restart, for both invocation styles
      (`invoke-restart` and the standard functions), and for
      `handler-case`.
- [ ] You've chosen both restarts in the SLIME debugger.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

```lisp
   ;; hash table
   #:hashmap
   #:make-hashmap
   #:hashmap-get
   #:hashmap-remove
   #:hashmap-count
   #:hashmap-keys
   #:hashmap-to-alist
   #:hashmap-ref
   #:key-not-found
   #:key-not-found-key
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In `ds-algo`, after `"linked-list"`:

```lisp
(:file "hashmap")
```

In `ds-algo/tests`, after `"linked-list-tests"`:

```lisp
(:file "hashmap-tests")
```
</details>

<details><summary><code>src/hashmap.lisp</code></summary>

```lisp
;;;; hashmap.lisp --- a hash table with separate chaining

(in-package :ds-algo)

(define-condition key-not-found (error)
  ((key :initarg :key :reader key-not-found-key
        :documentation "The key that was looked up."))
  (:report (lambda (condition stream)
             (format stream "No entry for key ~s." (key-not-found-key condition))))
  (:documentation "Signaled by HASHMAP-REF when the key is absent."))

(defstruct (hashmap (:constructor %make-hashmap))
  "A hash table: a vector of buckets, each an alist of (key . value)."
  (buckets (make-array 16 :initial-element nil) :type simple-vector)
  (entry-count 0 :type fixnum)
  (test 'eql :type symbol))

(defun make-hashmap (&key (test 'eql) (size 16))
  "Make an empty hashmap. TEST is one of the symbols EQ, EQL or EQUAL.
SIZE is the initial number of buckets; the table grows as needed."
  (check-type test (member eq eql equal))
  (check-type size (integer 1))
  (%make-hashmap :buckets (make-array size :initial-element nil)
                 :test test))

(defun hashmap-bucket-index (key map)
  "The index of the bucket where KEY belongs in MAP."
  (mod (sxhash key) (length (hashmap-buckets map))))

(defun hashmap-find-entry (key map)
  "The (key . value) cons for KEY in MAP, or NIL."
  (assoc key (svref (hashmap-buckets map) (hashmap-bucket-index key map))
         :test (hashmap-test map)))

(defun hashmap-resize (map new-size)
  "Rehash every entry of MAP into NEW-SIZE buckets."
  (let ((old (hashmap-buckets map)))
    (setf (hashmap-buckets map) (make-array new-size :initial-element nil))
    (loop for bucket across old
          do (dolist (entry bucket)
               (push entry (svref (hashmap-buckets map)
                                  (hashmap-bucket-index (car entry) map)))))))

(defun hashmap-get (key map &optional default)
  "Look up KEY in MAP. Returns the value and T, or DEFAULT and NIL."
  (let ((entry (hashmap-find-entry key map)))
    (if entry
        (values (cdr entry) t)
        (values default nil))))

(defun (setf hashmap-get) (value key map &optional default)
  "Store VALUE under KEY in MAP, replacing any old value. Returns VALUE.
DEFAULT is accepted and ignored so that (INCF (HASHMAP-GET K M 0)) works."
  (declare (ignore default))
  (let ((entry (hashmap-find-entry key map)))
    (if entry
        (setf (cdr entry) value)
        (progn
          (push (cons key value)
                (svref (hashmap-buckets map) (hashmap-bucket-index key map)))
          (incf (hashmap-entry-count map))
          ;; Load factor above 3/4: double the number of buckets.
          (when (> (* 4 (hashmap-entry-count map))
                   (* 3 (length (hashmap-buckets map))))
            (hashmap-resize map (* 2 (length (hashmap-buckets map)))))
          value))))

(defun hashmap-remove (key map)
  "Remove KEY from MAP. Returns T if it was present, NIL otherwise."
  (let ((index (hashmap-bucket-index key map))
        (entry (hashmap-find-entry key map)))
    (when entry
      (setf (svref (hashmap-buckets map) index)
            (delete entry (svref (hashmap-buckets map) index) :test #'eq))
      (decf (hashmap-entry-count map))
      t)))

(defun hashmap-count (map)
  "The number of entries in MAP."
  (hashmap-entry-count map))

(defun hashmap-to-alist (map)
  "A fresh alist of (key . value) for every entry of MAP, in no set order."
  (loop for bucket across (hashmap-buckets map)
        append (loop for entry in bucket
                     collect (cons (car entry) (cdr entry)))))

(defun hashmap-keys (map)
  "A fresh list of the keys of MAP, in no set order."
  (mapcar #'car (hashmap-to-alist map)))

(defun read-replacement-value ()
  "Prompt on *QUERY-IO* for an expression, evaluate it, and return the value.
Used by the interactive part of the USE-VALUE and STORE-VALUE restarts."
  (format *query-io* "Enter a value to use (evaluated): ")
  (finish-output *query-io*)
  (eval (read *query-io*)))

(defun hashmap-ref (key map)
  "Return the value for KEY in MAP, or signal KEY-NOT-FOUND.
The error offers two restarts: USE-VALUE returns a given value without
storing it; STORE-VALUE stores a given value under KEY and returns it."
  (multiple-value-bind (value found-p) (hashmap-get key map)
    (if found-p
        value
        (restart-case (error 'key-not-found :key key)
          (use-value (replacement)
            :report "Use a value in place of the missing one."
            :interactive (lambda () (list (read-replacement-value)))
            replacement)
          (store-value (replacement)
            :report "Store a value under the key, then use it."
            :interactive (lambda () (list (read-replacement-value)))
            (setf (hashmap-get key map) replacement))))))
```

Notes. `hashmap-find-entry` returns the cons itself, so `(setf (cdr entry)
...)` updates in place. In `hashmap-remove`, `delete` is given the entry
by `eq`, not the key: that removes exactly this cons, whatever the table's
test is. `hashmap-to-alist` builds new conses so callers can't reach into
the table. In the resize, entries are `push`ed onto new buckets, so the
order within a bucket reverses; nothing depends on it. The `(declare
(ignore default))` in the setf function is what lets `incf` pass its
default along. The restart clauses are the whole of the condition-system
work in `hashmap-ref`: the `error` call sits inside the `restart-case`, so
the restarts are active while handlers run.
</details>

<details><summary><code>tests/hashmap-tests.lisp</code></summary>

```lisp
;;;; hashmap-tests.lisp --- tests for the hash table

(in-package :ds-algo/tests)

(def-suite hashmap-suite :in all-tests :description "Hash table tests.")
(in-suite hashmap-suite)

(defun sorted-keys (map)
  "The keys of the integer-keyed hashmap MAP, ascending."
  (sort (hashmap-keys map) #'<))

(test new-hashmap-is-empty
  (let ((m (make-hashmap)))
    (is (= 0 (hashmap-count m)))
    (is (null (hashmap-keys m)))
    (is (null (hashmap-to-alist m)))
    (is (equal '(nil nil) (multiple-value-list (hashmap-get :a m))))))

(test set-and-get
  (let ((m (make-hashmap)))
    (is (eql 1 (setf (hashmap-get :a m) 1)) "setf returns the value")
    (setf (hashmap-get :b m) 2)
    (is (equal '(1 t) (multiple-value-list (hashmap-get :a m))))
    (is (equal '(2 t) (multiple-value-list (hashmap-get :b m))))
    (is (= 2 (hashmap-count m)))))

(test setting-an-existing-key-replaces-the-value
  (let ((m (make-hashmap)))
    (setf (hashmap-get :a m) 1)
    (setf (hashmap-get :a m) 2)
    (is (= 1 (hashmap-count m)))
    (is (eql 2 (hashmap-get :a m)))))

(test get-default-and-found-p
  (let ((m (make-hashmap)))
    (is (equal '(:none nil) (multiple-value-list (hashmap-get :a m :none))))
    ;; A stored NIL is still found; only FOUND-P tells it from a miss.
    (setf (hashmap-get :a m) nil)
    (is (equal '(nil t) (multiple-value-list (hashmap-get :a m :none))))))

(test nil-is-a-legal-key
  (let ((m (make-hashmap)))
    (setf (hashmap-get nil m) :nothing)
    (is (equal '(:nothing t) (multiple-value-list (hashmap-get nil m))))
    (is (hashmap-remove nil m))
    (is (= 0 (hashmap-count m)))))

(test incf-works-through-the-setf-function
  (let ((m (make-hashmap)))
    (dolist (word '(:a :b :a :a))
      (incf (hashmap-get word m 0)))
    (is (= 3 (hashmap-get :a m)))
    (is (= 1 (hashmap-get :b m)))))

(test remove-reports-whether-it-removed
  (let ((m (make-hashmap)))
    (setf (hashmap-get :a m) 1)
    (setf (hashmap-get :b m) 2)
    (is (eq t (hashmap-remove :a m)))
    (is (null (hashmap-remove :a m)))
    (is (null (hashmap-remove :never-there m)))
    (is (= 1 (hashmap-count m)))
    (is (equal '(nil nil) (multiple-value-list (hashmap-get :a m))))
    (is (eql 2 (hashmap-get :b m)))
    ;; and the key can come back
    (setf (hashmap-get :a m) 3)
    (is (eql 3 (hashmap-get :a m)))
    (is (= 2 (hashmap-count m)))))

(test keys-and-alist-list-every-entry
  (let ((m (make-hashmap)))
    (dotimes (i 10)
      (setf (hashmap-get i m) (* i i)))
    (is (equal '(0 1 2 3 4 5 6 7 8 9) (sorted-keys m)))
    (is (equal (loop for i below 10 collect (cons i (* i i)))
               (sort (hashmap-to-alist m) #'< :key #'car)))))

(test hashmap-to-alist-returns-fresh-conses
  (let ((m (make-hashmap)))
    (setf (hashmap-get :a m) 1)
    (setf (cdr (first (hashmap-to-alist m))) :changed)
    (is (eql 1 (hashmap-get :a m)))))

(test test-argument-chooses-the-equality
  (let ((eql-map (make-hashmap))
        (equal-map (make-hashmap :test 'equal)))
    (setf (hashmap-get (copy-seq "key") eql-map) 1)
    (setf (hashmap-get (copy-seq "key") equal-map) 1)
    (is (null (nth-value 1 (hashmap-get (copy-seq "key") eql-map)))
        "EQL does not match two different strings")
    (is (eql 1 (hashmap-get (copy-seq "key") equal-map))
        "EQUAL does")
    (setf (hashmap-get (list 1 2) equal-map) :list)
    (is (eq :list (hashmap-get (list 1 2) equal-map)))))

(test eq-test-works-on-symbols-and-fixnums
  (let ((m (make-hashmap :test 'eq)))
    (setf (hashmap-get :a m) 1)
    (setf (hashmap-get 42 m) 2)
    (is (eql 1 (hashmap-get :a m)))
    (is (eql 2 (hashmap-get 42 m)))))

(test make-hashmap-validates-its-arguments
  (signals error (make-hashmap :test 'equalp))
  (signals error (make-hashmap :test 'string=))
  (signals error (make-hashmap :size 0))
  (signals error (make-hashmap :size -4)))

(test tiny-initial-size-still-works
  (let ((m (make-hashmap :size 1)))
    (dotimes (i 50)
      (setf (hashmap-get i m) i))
    (is (= 50 (hashmap-count m)))
    (dotimes (i 50)
      (is (eql i (hashmap-get i m))))))

(test table-grows-to-keep-the-load-factor-under-three-quarters
  ;; White box: this reaches into the struct with ::, because nothing
  ;; public reveals the bucket count.
  (let ((m (make-hashmap :size 4)))
    (dotimes (i 1000)
      (setf (hashmap-get i m) i)
      (is (<= (* 4 (hashmap-count m))
              (* 3 (length (ds-algo::hashmap-buckets m))))
          "load factor too high after ~a insertions" (1+ i)))
    (is (> (length (ds-algo::hashmap-buckets m)) 1000))
    (is (equal (loop for i below 1000 collect i) (sorted-keys m))
        "resizing must not lose or duplicate entries")))

(test random-operations-match-cl-hash-table
  (let ((state (sb-ext:seed-random-state 17))
        (m (make-hashmap :test 'equal :size 2))
        (reference (make-hash-table :test 'equal)))
    (dotimes (step 2000)
      (let ((key (format nil "k~d" (random 60 state))))
        (ecase (random 3 state)
          (0 (setf (hashmap-get key m) step
                   (gethash key reference) step))
          (1 (is (eq (and (nth-value 1 (gethash key reference)) t)
                     (hashmap-remove key m)))
             (remhash key reference))
          (2 (is (equal (multiple-value-list (gethash key reference))
                        (multiple-value-list (hashmap-get key m))))))
        (is (= (hash-table-count reference) (hashmap-count m)))))
    (is (equal (sort (loop for k being the hash-keys of reference collect k)
                     #'string<)
               (sort (hashmap-keys m) #'string<)))))

;;; Conditions and restarts

(test hashmap-ref-returns-present-values
  (let ((m (make-hashmap)))
    (setf (hashmap-get :a m) nil)
    (is (null (hashmap-ref :a m)))
    (setf (hashmap-get :b m) 2)
    (is (eql 2 (hashmap-ref :b m)))))

(test hashmap-ref-signals-key-not-found
  (let ((m (make-hashmap)))
    (signals key-not-found (hashmap-ref :missing m))
    (signals error (hashmap-ref :missing m))
    (is (eq :missing (handler-case (hashmap-ref :missing m)
                       (key-not-found (c) (key-not-found-key c)))))
    (is (plusp (length (princ-to-string
                        (make-condition 'key-not-found :key :x)))))))

(test key-not-found-offers-use-value-and-store-value
  (let ((m (make-hashmap))
        (names '()))
    (handler-bind ((key-not-found
                     (lambda (c)
                       (setf names (mapcar #'restart-name (compute-restarts c)))
                       (invoke-restart 'use-value nil))))
      (hashmap-ref :missing m))
    (is (member 'use-value names))
    (is (member 'store-value names))))

(test use-value-returns-without-storing
  (let ((m (make-hashmap)))
    (is (eql 42 (handler-bind ((key-not-found
                                 (lambda (c)
                                   (declare (ignore c))
                                   (invoke-restart 'use-value 42))))
                  (hashmap-ref :x m))))
    (is (= 0 (hashmap-count m)))
    (is (null (nth-value 1 (hashmap-get :x m))))))

(test store-value-stores-and-returns
  (let ((m (make-hashmap)))
    (is (eql 7 (handler-bind ((key-not-found
                                (lambda (c)
                                  (declare (ignore c))
                                  (invoke-restart 'store-value 7))))
                 (hashmap-ref :x m))))
    (is (= 1 (hashmap-count m)))
    (is (eql 7 (hashmap-get :x m)))
    ;; Second lookup finds it: no condition this time.
    (is (eql 7 (hashmap-ref :x m)))))

(test standard-restart-functions-work-too
  ;; USE-VALUE and STORE-VALUE are also ordinary functions that find the
  ;; restart of that name and invoke it.
  (let ((m (make-hashmap)))
    (is (eql :default (handler-bind ((key-not-found
                                       (lambda (c) (use-value :default c))))
                        (hashmap-ref :a m))))
    (is (= 0 (hashmap-count m)))
    (is (eql :stored (handler-bind ((key-not-found
                                      (lambda (c) (store-value :stored c))))
                       (hashmap-ref :a m))))
    (is (eql :stored (hashmap-get :a m)))))

(test handler-case-unwinds-so-restarts-are-gone
  ;; Contrast: by the time a HANDLER-CASE clause runs, the stack has been
  ;; unwound and HASHMAP-REF's restarts no longer exist.
  (let ((m (make-hashmap)))
    (is (eq :no-restart
            (handler-case (hashmap-ref :a m)
              (key-not-found ()
                (if (find-restart 'use-value) :has-restart :no-restart)))))))

(test a-handler-can-supply-defaults-for-a-whole-computation
  (let ((m (make-hashmap)))
    (setf (hashmap-get :a m) 10)
    (let ((total (handler-bind ((key-not-found
                                  (lambda (c) (use-value 0 c))))
                   (+ (hashmap-ref :a m)
                      (hashmap-ref :b m)
                      (hashmap-ref :c m)))))
      (is (= 10 total)))))
```
</details>

## Next

[Topic 8](topic-08-binary-heap.md): the binary heap: index arithmetic and
type declarations.

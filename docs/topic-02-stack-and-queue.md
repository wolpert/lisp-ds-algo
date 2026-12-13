# Topic 2: Stack and queue

Two small data structures with opposite rules: a stack gives back the item
you pushed last, a queue gives back the one you added first. You already
have a stack from Topic 0. In this lesson you'll make its failures
*catchable* by defining a condition type of its own, make its top
assignable with a `setf` function, and then build a queue whose `enqueue`
and `dequeue` both take constant time.

Along the way you'll meet `define-condition`, `handler-case`, structure
options, destructive list operations, closures, and what SBCL does when
you redefine a structure in a running image.

Read the [introduction](introduction.md) first if you haven't, and finish
[Topic 0](topic-00-build-and-debug.md) and [Topic 1](topic-01-lists.md).
This lesson assumes both are done and `make test` is green.

## Goals

By the end you will be able to:

- Define a condition with slots and a report message, signal it with
  `error`, and handle exactly that condition with `handler-case`.
- Explain why signaling a specific condition type is better than returning
  `NIL` or calling `(error "some string")`.
- Define a `setf` function, so that `(setf (stack-peek s) x)` works.
- Choose `defstruct` options (`:constructor`, `:conc-name`, `:copier`) on
  purpose.
- Build a queue on a single list with a tail pointer, using `(setf cdr)`.
- Measure the difference between O(n) and O(1) `enqueue` with `time`.
- Know what to do when you change a `defstruct` in a live image.
- Stop the debugger at the point a condition is signaled, even when a
  handler is going to catch it.

**What you'll change and build:**

| Function | What it does |
|----------|--------------|
| `stack-empty` (condition) | signaled by `stack-pop`, `stack-peek` and `(setf stack-peek)` on an empty stack |
| `(stack-empty-stack condition)` | the stack that was empty |
| `(stack-peek stack)` | **changed:** signals `stack-empty` instead of returning `NIL` |
| `(stack-pop stack)` | **changed:** signals `stack-empty` instead of a plain `error` |
| `(setf (stack-peek stack) item)` | **new:** replaces the top item |
| `(make-queue)` | an empty queue |
| `(enqueue item queue)` | add at the back, returns `item`, O(1) |
| `(dequeue queue)` | remove from the front; signals `queue-empty` |
| `(queue-peek queue)` | front item without removing; signals `queue-empty` |
| `(queue-empty-p queue)` | true if empty |
| `(queue-size queue)` | number of items, O(1) |
| `(queue-to-list queue)` | fresh list, front first |
| `queue-empty` (condition), `(queue-empty-queue condition)` | the error and its reader |

## Before you start

```sh
make test     # every check should pass
```

---

## Concepts

Run these in the REPL as you read. Definitions you type at the REPL live
in the image, not in your files, which is exactly right for experiments.

### Conditions: `define-condition`, `error`, `handler-case`

A *condition* is an object describing something that happened. An *error*
is a condition that, if nobody handles it, stops the program in the
debugger. You define your own kinds with `define-condition`:

```lisp
(define-condition out-of-fuel (error)
  ((needed :initarg :needed :reader out-of-fuel-needed))
  (:report (lambda (condition stream)
             (format stream "Need ~D more fuel." (out-of-fuel-needed condition)))))
```

- `(error)` after the name lists the *parent types*. Parenting on `error`
  is what makes it an error.
- Each slot has an `:initarg` (the keyword you pass when creating it) and
  a `:reader` (a function to get the value back out).
- `:report` is a function of the condition and a stream. It produces the
  text the debugger shows. It is *not* the same as a docstring.

`error` accepts the type's name followed by initargs, and creates the
condition for you:

```lisp
(error 'out-of-fuel :needed 3)          ; opens the debugger: "Need 3 more fuel."
```

`handler-case` runs a form, and if a condition of a listed type is
signaled, **unwinds** out of the form and runs that clause instead:

```lisp
(handler-case (error 'out-of-fuel :needed 3)
  (out-of-fuel (c) (list (out-of-fuel-needed c) (princ-to-string c))))
;; => (3 "Need 3 more fuel.")

(handler-case (parse-integer "12x")
  (parse-error () :bad)       ; () means "I don't need the condition object"
  (error () :other))          ; clauses are tried in order; first match wins
;; => :BAD
```

Two rules of thumb:

1. **Handle the narrowest type that means what you mean.**
   `(handler-case ... (error () ...))` also catches typos, bad arguments and
   bugs you'd like to see. A specific condition type is the contract
   between a library and its callers.
2. **Don't use `NIL` for failure when `NIL` can be a value.** A stack
   that can hold `NIL` can't tell "the top is `NIL`" from "nothing there"
   if `stack-peek` returns `NIL` for both. That's the problem a condition
   solves.

FiveAM's `signals` is the test-side mirror: `(signals stack-empty
(stack-pop s))` passes if that form signals a condition of that type.

### `setf` functions

`(setf (stack-peek s) 5)` looks like it needs a special `stack-peek`
"place". You get it by defining a function whose name is the list `(setf
stack-peek)`. Its first parameter is the **new value**; the rest are the
arguments of the accessor:

```lisp
(defvar *settings* (make-hash-table))
(defun setting (name) (gethash name *settings*))
(defun (setf setting) (value name)
  (setf (gethash name *settings*) value))

(setf (setting :volume) 11)   ; => 11
(setting :volume)             ; => 11
(incf (setting :volume))      ; => 12     incf, push, etc. now work too
```

A `setf` function should return the new value, since that is what the
`setf` form returns. You'll see in Part 2 what the macro turns your `setf`
form into.

### Structure options

`defstruct` takes options in a list with the name:

```lisp
(defstruct (point (:conc-name pt-)
                  (:constructor make-point (x y))
                  (:copier nil)
                  (:predicate nil))
  x y)

(make-point 1 2)              ; => #S(POINT :X 1 :Y 2)
(pt-x (make-point 1 2))       ; => 1
(fboundp 'copy-point)         ; => NIL
(fboundp 'point-p)            ; => NIL
```

- `:conc-name` is the prefix for accessor names (default: `point-`).
- `:constructor` names the constructor, and optionally gives it a
  positional argument list. `(:constructor make-queue ())` is the form you
  already know from `make-stack`: a constructor that takes no arguments, so
  every slot gets its default.
- `:copier nil` and `:predicate nil` leave out `copy-point` and `point-p`.

You'll use `:conc-name %queue-` so the slot accessors get an obviously
internal name. Everything public is then a function you wrote, and
exported on purpose. (The `%` prefix is a convention, not a rule of the
language.) Exports control which symbols tests can see unqualified; they
don't make anything private. `ds-algo::%queue-head` still works from
anywhere, it just announces that you're reaching in.

### Changing a cons cell: `(setf cdr)`

You've been building lists. Now change one in place:

```lisp
(let* ((a (list 1 2))
       (tail (last a)))       ; (last a) is the final cons: (2)
  (setf (cdr tail) (list 3))  ; point its cdr at a new cell
  a)                          ; => (1 2 3)
```

`(rplacd cell x)` is the older spelling of `(setf (cdr cell) x)`. The
trick for the queue: if you keep a pointer to the *last* cell, you can
attach a new cell without walking the list. Mutation like this is why
Topic 1 kept saying "fresh" and "shares structure".

### Closures

A function created inside another captures the variables around it, and
those variables live as long as the function does:

```lisp
(defun make-counter ()
  (let ((n 0))
    (lambda () (incf n))))

(defvar *c1* (make-counter))
(defvar *c2* (make-counter))
(list (funcall *c1*) (funcall *c1*) (funcall *c1*) (funcall *c2*))
;; => (1 2 3 1)       each counter has its own N
```

You'll use this idea in Going further, to build a queue out of nothing but
functions.

---

## Setup

1. Create `src/queue.lisp` with just:

   ```lisp
   ;;;; queue.lisp --- a first-in, first-out queue

   (in-package :ds-algo)
   ```

2. Create `tests/queue-tests.lisp` with just:

   ```lisp
   ;;;; queue-tests.lisp --- tests for the queue

   (in-package :ds-algo/tests)

   (def-suite queue-suite :in all-tests :description "Queue tests.")
   (in-suite queue-suite)
   ```

3. In `ds-algo.asd`, add `(:file "queue")` after `"lists"` in `ds-algo`,
   and `(:file "queue-tests")` after `"lists-tests"` in `ds-algo/tests`.
   (`stack.lisp` and `stack-tests.lisp` are edited in place; they are
   already listed.)

4. Exports go in `src/package.lisp`. You'll add them as you go: the stack
   ones go in the `;; stack` group, the queue ones in a new `;; queue`
   group after `;; lists`.

5. Reload (`,reload-system` RET `ds-algo/tests` RET) and run
   `(run! 'queue-suite)` to confirm the empty suite loads.

---

## Part 1: A condition for the empty stack

Today `stack-pop` on an empty stack calls `(error "Cannot pop from an
empty stack.")`: the caller can catch `error`, but that also catches
everything else. And `stack-peek` returns `NIL` on an empty stack, which is
indistinguishable from a stack whose top is `NIL`. Fix both.

### Tests first

Several Topic 0 tests change, because behavior changes:

| Test | Change |
|------|--------|
| `stack-starts-empty` | `stack-pop` must signal `stack-empty` (not just any `error`), and so must `stack-peek` |
| `stack-pop-n-edge-cases` | the `signals error` becomes `signals stack-empty` |

Everything else from Topic 0 stays as it is. (Why didn't the old tests
break? `stack-empty` will be a subtype of `error`, so `(signals error
...)` keeps passing. Tightening them is what makes them test the new
contract.)

Update `stack-starts-empty` to:

```lisp
(test stack-starts-empty
  (let ((s (make-stack)))
    (is (stack-empty-p s))
    (is (= 0 (stack-size s)))
    (signals stack-empty (stack-pop s))
    (signals stack-empty (stack-peek s))))
```

Change the last line of `stack-pop-n-edge-cases` to `(signals stack-empty
(stack-pop-n 2 s))`.

Then add these, at the end of `tests/stack-tests.lisp`:

```lisp
(test stack-empty-is-an-error
  (is (subtypep 'stack-empty 'error)))

(test stack-empty-carries-the-stack
  (let* ((s (make-stack))
         (c (handler-case (stack-pop s)
              (stack-empty (condition) condition))))
    (is (typep c 'stack-empty))
    (is (eq s (stack-empty-stack c)))))

(test stack-empty-report-says-what-happened
  (let ((c (handler-case (stack-peek (make-stack))
             (stack-empty (condition) condition))))
    (is (search "empty" (princ-to-string c)))))

(test stack-can-hold-nil
  ;; Popping NIL is no longer confusable with popping an empty stack.
  (let ((s (make-stack)))
    (stack-push nil s)
    (is (null (stack-peek s)))
    (is (null (stack-pop s)))
    (signals stack-empty (stack-pop s))))

(test callers-can-recover-from-an-empty-stack
  (let ((s (make-stack)))
    (is (eq :empty (handler-case (stack-pop s)
                     (stack-empty () :empty))))
    (is (eq :ok (handler-case (progn (stack-push 1 s) (stack-pop s) :ok)
                  (stack-empty () :empty))))))

```

Also write `stack-peek-does-not-remove` yourself: push `:a`, peek twice,
check the size is still 1.

Export `#:stack-empty` and `#:stack-empty-stack` from the `;; stack` group
and `C-c C-c` the `defpackage`. Compile the tests and run
`(run! 'stack-suite)`: the new ones fail, since `stack-empty` isn't a
condition type yet.

### Then implement

In `src/stack.lisp`:

1. Define `stack-empty` with `define-condition` above the `defstruct`:
   parent type `error`, one slot `stack` (initarg `:stack`, reader
   `stack-empty-stack`), a `:report` that says the stack is empty and
   includes the stack, and a `:documentation` option.
2. Change `stack-pop` and `stack-peek` to signal it, passing the stack.
3. Update their docstrings.

`C-c C-c` each form, rerun the suite.

Now try it by hand. At the REPL (in `DS-ALGO/TESTS` or with prefixes):

```lisp
(handler-case (stack-pop (make-stack))
  (stack-empty (c) (format nil "caught: ~a" c)))
;; => "caught: The stack is empty: #S(STACK :ITEMS NIL)"

(stack-pop (make-stack))      ; the debugger: read the condition and restarts
```

In the debugger, the top line is your `:report` text, followed by the
condition's type. The restarts are just the ones SLIME provides (abort
and so on), because your code offered none. Topic 7 changes that. Press
`a`.

**Checkpoint:** `(run! 'stack-suite)` is green with the new behavior.

---

## Part 2: A `setf` function for `stack-peek`

`(setf (stack-peek s) :new)` should replace the top item and return
`:new`. On an empty stack it must signal `stack-empty`, and leave the
stack empty.

### Tests first

```lisp
(test setf-stack-peek-replaces-the-top
  (let ((s (make-stack)))
    (stack-push 1 s)
    (stack-push 2 s)
    (setf (stack-peek s) :new)
    (is (eq :new (stack-peek s)))
    (is (equal '(:new 1) (stack-to-list s)))
    (is (= 2 (stack-size s)))))

(test setf-stack-peek-returns-the-new-value
  (let ((s (make-stack)))
    (stack-push 1 s)
    (is (eq :new (setf (stack-peek s) :new)))))

(test setf-stack-peek-on-empty-signals
  (let ((s (make-stack)))
    (signals stack-empty (setf (stack-peek s) :x))
    (is (stack-empty-p s))))

(test setf-stack-peek-works-with-incf
  (let ((s (make-stack)))
    (stack-push 10 s)
    (incf (stack-peek s) 5)
    (is (= 15 (stack-peek s)))))
```

The `incf` test is the reason `setf` functions are worth having: `incf`,
`push`, `decf` and friends all work with any place that has an accessor
and a `setf` function. Compile the tests and watch them fail (the failure
is an undefined function `(SETF STACK-PEEK)`).

### Then implement

Define `(setf stack-peek)` in `src/stack.lisp` with a docstring. Its first
parameter is the new value. It needs no export of its own: exporting
`stack-peek` covers the `setf` function with the same name.

### See what `setf` does

In your test file, put the cursor on `(setf (stack-peek s) :new)` and
press `C-c M-e`. The macro expands into something like:

```lisp
(LET* ((#:S128 S) (#:NEW127 :NEW))
  (FUNCALL #'(SETF STACK-PEEK) #:NEW127 #:S128))
```

(The numbers in the names will differ.) `setf` evaluates the pieces once,
in order, and calls your function with the new value first. Do the same on
`(incf (stack-peek s) 5)`: it reads with `stack-peek`, adds, then writes
with your `(setf stack-peek)`. `q` collapses the expansion.

**Checkpoint:** the stack suite passes, including the `incf` test.

---

## Part 3: Where did that condition come from?

`handler-case` has a drawback while debugging: it **unwinds** before it
runs your clause, so by the time the handler sees the condition, the
stack frames that signaled it are gone. If the handler returns `:empty`
and you wonder *which* pop was on the empty stack, the information is
lost.

SBCL can stop at the moment of signaling, whatever handlers exist.
`*break-on-signals*` takes a condition type:

```lisp
(setf *break-on-signals* 'stack-empty)

(handler-case (stack-pop (make-stack))
  (stack-empty () :empty))
```

The debugger opens even though a handler is waiting. The message is
your report text followed by `BREAK was entered because of
*BREAK-ON-SIGNALS*`. The restarts include:

```
[CONTINUE] Return from BREAK.
[RESET] Set *BREAK-ON-SIGNALS* to NIL and continue.
[REASSIGN] Return from BREAK and assign a new value to *BREAK-ON-SIGNALS*.
```

Look at the backtrace: near the top are a few SBCL internals
(`MAYBE-BREAK-ON-SIGNAL`, `%SIGNAL`), then `(ERROR STACK-EMPTY :STACK
#S(STACK :ITEMS NIL))`, then `(STACK-POP #S(STACK :ITEMS NIL))` and
whoever called it. That's the trail the unwinding handler would have
erased. Move to the `STACK-POP` frame and press `v` to see the source,
`e` to evaluate in the frame.

Press `c` (continue): the program carries on and the `handler-case`
returns `:EMPTY`. Then turn it off:

```lisp
(setf *break-on-signals* nil)
```

Use `RESET` to do both in one step. Leave it off in files: like
`fiveam:*on-error*`, it is a debugging switch for your image.

**Checkpoint:** you've stopped inside a handled condition and read the
frame that signaled it.

---

## Part 4: A queue, the slow way

A queue gives back items in the order they arrived. You'll build it in two
steps, so you can feel the difference: first the obvious version, then the
fast one.

### Tests first

Add these to `tests/queue-tests.lisp`:

```lisp
(test queue-starts-empty
  (let ((q (make-queue)))
    (is (queue-empty-p q))
    (is (= 0 (queue-size q)))
    (is (null (queue-to-list q)))))

(test empty-queue-signals
  (let ((q (make-queue)))
    (signals queue-empty (dequeue q))
    (signals queue-empty (queue-peek q))))

(test queue-empty-is-an-error
  (is (subtypep 'queue-empty 'error)))

(test queue-empty-carries-the-queue
  (let* ((q (make-queue))
         (c (handler-case (dequeue q)
              (queue-empty (condition) condition))))
    (is (typep c 'queue-empty))
    (is (eq q (queue-empty-queue c)))
    (is (search "empty" (princ-to-string c)))))

(test enqueue-returns-the-item
  (let ((q (make-queue)))
    (is (eq :a (enqueue :a q)))
    (is (= 1 (queue-size q)))
    (is (not (queue-empty-p q)))))

(test one-element
  (let ((q (make-queue)))
    (enqueue :only q)
    (is (eq :only (queue-peek q)))
    (is (= 1 (queue-size q)))
    (is (eq :only (dequeue q)))
    (is (queue-empty-p q))
    (is (= 0 (queue-size q)))))

(test queue-is-fifo
  (let ((q (make-queue)))
    (dolist (x '(1 2 3 4))
      (enqueue x q))
    (is (= 4 (queue-size q)))
    (is (= 1 (queue-peek q)))
    (is (equal '(1 2 3 4) (queue-to-list q)))
    (is (equal '(1 2 3 4)
               (list (dequeue q) (dequeue q) (dequeue q) (dequeue q))))
    (is (queue-empty-p q))))
```

Write these yourself, from the names:

- `peek-does-not-remove`: peeking twice leaves the size and contents alone.
- `duplicates-and-nil-are-ordinary-items`: enqueue `1 1 NIL NIL 1`, check
  `queue-to-list`, `queue-size`, and that dequeuing gives `1 1 NIL`
  and leaves two items.
- `queue-to-list-is-fresh`: `setf` the first element of the returned list;
  the queue must not change. Then take a snapshot, enqueue one more item,
  and check the snapshot didn't grow. (Why that second check? Hold that
  thought until Part 5.)
- `queues-are-independent`: two queues don't share anything.

Export `#:queue`, `#:make-queue`, `#:enqueue`, `#:dequeue`, `#:queue-peek`,
`#:queue-empty-p`, `#:queue-size`, `#:queue-to-list`, `#:queue-empty` and
`#:queue-empty-queue` under a new `;; queue` comment. Compile everything
and watch it fail.

### Then implement (version 1)

In `src/queue.lisp`:

1. A `queue-empty` condition, like `stack-empty`: slot `queue`, reader
   `queue-empty-queue`, a report, a `:documentation`.
2. A structure `queue` with **one** slot, `head` (a list), and the options
   `(:constructor make-queue ())`, `(:conc-name %queue-)` and
   `(:copier nil)`. Give it a docstring.
3. The six functions. Keep the items in `head`, front first. `enqueue` goes
   to the end of the list, so it has to find the last cell: `last` returns
   it, and `(setf (cdr ...))` attaches the new one. The empty queue is a
   special case. `queue-size` can just count. `dequeue` is `pop`.

All the tests you've written so far should pass.

### Measure it

Add one more test, at the end of the file:

```lisp
(test many-items-stay-in-order
  (let ((q (make-queue))
        (n 50000))
    (dotimes (i n)
      (enqueue i q))
    (is (= n (queue-size q)))
    (is (= 0 (queue-peek q)))
    (is (loop for i from 0 below n
              always (= i (dequeue q))))
    (is (queue-empty-p q))))
```

It passes, and it takes a moment. See why:

```lisp
(let ((q (make-queue)))
  (time (dotimes (i 20000) (enqueue i q))))
```

Look at "seconds of real time" in the output. Try 40000: it's about four
times slower, not twice. Every `enqueue` walks the whole queue to find the
end, so adding N items does about N²/2 steps. That's O(n) per `enqueue`
and O(n²) for the batch. (On the machine this lesson was checked on:
roughly 0.16 seconds for 20,000 and 0.65 for 40,000. Yours will differ,
but the ratio won't.)

**Checkpoint:** version 1 passes every queue test. Note the time for
20,000 items; you'll compare it in a minute.

---

## Part 5: Constant-time enqueue with a tail pointer

The walk is the problem. Keep a second pointer, `tail`, to the *last cell*
of the same list, so you can attach to it directly:

```
 head                    tail
  |                       |
  v                       v
 [1|*]--->[2|*]--->[3|NIL]
```

`head` and `tail` point into one list; there is no second copy. We also
add a `size` slot, so `queue-size` stops counting.

The danger is a **stale tail**. If the queue becomes empty (`head` is
`NIL`) but `tail` still points at the old last cell, the next `enqueue`
will attach its cell to a cell that is no longer in the queue, and the new
item is lost. Write the test that catches it first.

### Tests first

```lisp
(test queue-is-reusable-after-emptying
  ;; The classic tail-pointer bug: dequeue the last item without resetting
  ;; the tail, and the next enqueue is attached to a cell nobody can reach.
  (let ((q (make-queue)))
    (enqueue :a q)
    (dequeue q)
    (enqueue :b q)
    (enqueue :c q)
    (is (equal '(:b :c) (queue-to-list q)))
    (is (= 2 (queue-size q)))
    (is (eq :b (dequeue q)))
    (is (eq :c (dequeue q)))
    (is (queue-empty-p q))
    (enqueue :d q)
    (is (equal '(:d) (queue-to-list q)))))

(test random-operations-agree-with-a-list-model
  ;; Fixed seed so a failure is reproducible. SEED-RANDOM-STATE is SBCL's.
  (let ((*random-state* (sb-ext:seed-random-state 42))
        (q (make-queue))
        (model '()))
    (dotimes (i 2000)
      (if (and model (< (random 10) 4))
          (let ((got (dequeue q))
                (wanted (pop model)))
            (unless (eql got wanted)
              (fail "step ~D: dequeued ~S, wanted ~S" i got wanted)
              (return)))
          (let ((x (random 100)))
            (enqueue x q)
            (setf model (append model (list x)))))
      (unless (= (length model) (queue-size q))
        (fail "step ~D: size is ~D, wanted ~D" i (queue-size q) (length model))
        (return)))
    (is (equal model (queue-to-list q)))))

```

The first test is the bug trap: it empties the queue, then uses it again.
It passes on version 1 (which has no tail) and must keep passing.

The second is a *model-based* test: do thousands of random operations on
your queue and on a plain list, and compare after every step. The
`*random-state*` binding with `sb-ext:seed-random-state` makes the "random"
run identical every time, so a failure is reproducible. (`seed-random-state` is an
SBCL extension. That's fine in this project, and worth knowing if you ever
move the tests to another implementation.)

Once the change below is in, you can also check the invariant by hand at
the REPL:

```lisp
(let ((q (make-queue)))
  (enqueue 1 q)
  (enqueue 2 q)
  q)
```

It prints `#S(QUEUE :HEAD (1 2) :TAIL (2) :SIZE
2)`, and `(eq (last (ds-algo::%queue-head q)) (ds-algo::%queue-tail q))`
is `T`: the tail is not a copy of the last cell but the same cell. Dequeue
both items and print `q` again: you'll see `:HEAD NIL :TAIL NIL :SIZE 0`.

### Redefining a structure in a live image

Now change the `defstruct`: add the slots `tail` (a list) and `size` (a
non-negative integer, default 0). `C-c C-c` it.

The debugger opens. Read it, because you will see this again:

```
WARNING: change in instance length of class QUEUE:
  current length: 1
  new length: 3
attempt to redefine the STRUCTURE-OBJECT class QUEUE incompatibly with the
current definition

Restarts:
  [CONTINUE] Use the new definition of QUEUE, invalidating already-loaded
             code and instances.
  [RECKLESSLY-CONTINUE] Use the new definition of QUEUE as if it were
             compatible, allowing old accessors to use new instances and
             allowing new accessors to use old instances.
  [RETRY] ...
  [ABORT] ...
```

(Restart numbers vary; choose by name.) SBCL won't quietly change the
layout of objects that may already exist. Pick **CONTINUE**. Don't pick
`RECKLESSLY-CONTINUE` unless you know every old object is gone: it lets old
and new code touch each other's instances, and an old instance doesn't
have the new slots.

Then deal with the consequences. These were checked in a batch SBCL, using
a structure like yours:

- Instances made *before* the change are dead. Printing one gives
  `#<UNPRINTABLE instance of #<SB-KERNEL:STRUCTURE-CLASSOID QUEUE> {...}>`,
  and using one raises a type error. If you made a `*q*` at the REPL, make
  a new one.
- Functions compiled against the *old* structure still check for the old
  type. Calling one on a new instance fails with "The value #S(QUEUE ...)
  is not of type QUEUE". Recompile everything that uses the structure:
  `C-c C-k` on `src/queue.lisp`.

If you're ever unsure whether the image is consistent, `make test` in a
fresh image is the answer.

### Then implement (version 2)

Update `enqueue`, `dequeue` and `queue-size`:

- `enqueue`: make a one-cell list for the item. If the queue is empty,
  that cell is both `head` and `tail`. Otherwise attach it after the old
  `tail` with `(setf (cdr ...))`. Either way it becomes the new `tail`.
  Count it. Return the item.
- `dequeue`: take the front cell off `head`. If that leaves the queue
  empty, **reset `tail` to `NIL`**. Count it down. (Run the reuse test with
  that line missing to see it fail: the best way to remember why it's
  there.)
- `queue-size`: return the slot.
- `queue-to-list` still has to hand back a fresh list: the queue's own cells
  must never escape. Now you can see why Part 4 had you check that a
  snapshot doesn't grow when you enqueue more: if `queue-to-list` returned
  `head` itself, the next `enqueue` would extend the caller's list too.

Run `(run! 'queue-suite)`. Then time it again:

```lisp
(let ((q (make-queue)))
  (time (dotimes (i 20000) (enqueue i q))))
```

It should be thousands of times faster: about 0.0001 seconds on the check
machine, against 0.16 for version 1. Doubling to 40,000 doubles the time
instead of quadrupling it. That's the difference between O(n) and O(1) per
operation.

**Checkpoint:** `(run! 'queue-suite)` is green and the timing has dropped.

---

## Part 6: Use the conditions

Both structures now signal conditions, so callers can respond to exactly
the "nothing there" case. Practice at the REPL:

```lisp
(let ((s (make-stack)))
  (handler-case (stack-pop s)
    (stack-empty () :empty)))        ; => :EMPTY

(handler-case (dequeue (make-queue))
  (queue-empty (c) (type-of c)))     ; => QUEUE-EMPTY
```

Now write a small function in your **scratch** area (a `*scratch*` buffer
is fine, not a source file) that empties a queue into a list by calling
`dequeue` until it signals `queue-empty`, using `handler-case`. Compare it
with a version that loops `until (queue-empty-p q)`. Which is clearer? Which
reads better? Which one would you keep if checking and acting could be
separated by something else changing the queue? (Nothing in this project
is thread-safe, but "check, then act" is the pattern that breaks first in
code that is.)

## Part 7: Prove it from files, then commit

```sh
make test
```

It must pass in a fresh image. Check `git diff` for the files you meant to
change: `src/stack.lisp`, `tests/stack-tests.lisp`, `src/package.lisp`,
`ds-algo.asd`, and the two new queue files. Then commit: one commit for the
whole topic.

## Going further

Optional, roughly in order of difficulty:

1. Make `stack-pop-n` all-or-nothing: check the size first, and add a test
   that the stack is unchanged after the error.
2. Add `stack-clear` and `queue-clear`. Remember "export, then use".
3. A **closure-based queue**: `(make-closure-queue)` returns a list of two
   functions, `enqueue` and `dequeue`, sharing hidden `head` and `tail`
   variables. There is no structure at all; the state lives in the
   closure. Compare it with the struct version: what can you no longer do
   at the REPL?
4. A **circular-buffer queue** on a fixed vector: `head` and `count`
   indices, wrapping with `mod`. It signals when full. (This is how a
   bounded queue is built when allocation matters.)
5. A **vector-backed stack**. Topic 3 gives you the tools; compare the two
   stacks in a benchmark.
6. A **deque** (double-ended queue). A singly linked list can't pop from
   the back in O(1). Why not? (Topic 6 returns to this.)
7. Give `stack-empty` a second slot, `operation`, so the report can say
   "pop" or "peek" or "setf peek". Which functions need to change?

## Definition of done

- [ ] `stack-empty` is exported, documented, a subtype of `error`, and
      signaled by `stack-pop`, `stack-peek` and `(setf stack-peek)`.
- [ ] The Topic 0 tests that changed (`stack-starts-empty`,
      `stack-pop-n-edge-cases`) now check `stack-empty`, and the old ones
      still pass.
- [ ] `queue` and its seven functions and `queue-empty` are exported,
      documented and tested: empty, one item, many items, duplicates and
      `NIL` as an item, both error cases.
- [ ] `enqueue`, `dequeue` and `queue-size` are constant time. (You measured
      it.)
- [ ] The queue can be emptied and reused (the stale-tail test).
- [ ] `queue-to-list` and `stack-to-list` return fresh lists.
- [ ] `*break-on-signals*` is not set in any file.
- [ ] `ds-algo.asd` lists `queue` after `lists` and `queue-tests` after
      `lists-tests`.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Two lines added to the `;; stack` group (after `#:stack-pop-n`), then a new
group after `;; lists`:

```lisp
   ;; stack: add these two lines to the existing ";; stack" group, after #:stack-pop-n
   #:stack-empty
   #:stack-empty-stack

   ;; queue
   #:queue
   #:make-queue
   #:enqueue
   #:dequeue
   #:queue-peek
   #:queue-empty-p
   #:queue-size
   #:queue-to-list
   #:queue-empty
   #:queue-empty-queue
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

```lisp
;; ds-algo system, after (:file "lists"):
               (:file "queue")

;; ds-algo/tests system, after (:file "lists-tests"):
               (:file "queue-tests")
```
</details>

<details><summary><code>src/stack.lisp</code> (complete file)</summary>

```lisp
;;;; stack.lisp --- a minimal list-backed stack
;;;;
;;;; Deliberately small. Topic 0 used it to prove the build/test loop works;
;;;; Topic 2 gave it its own condition type, STACK-EMPTY, and a setf-able
;;;; STACK-PEEK.

(in-package :ds-algo)

(define-condition stack-empty (error)
  ((stack :initarg :stack :reader stack-empty-stack
          :documentation "The stack that was empty."))
  (:report (lambda (condition stream)
             (format stream "The stack is empty: ~S"
                     (stack-empty-stack condition))))
  (:documentation "Signalled when popping, peeking at, or replacing the top of
an empty stack."))

(defstruct (stack (:constructor make-stack ()))
  "A last-in, first-out collection."
  (items '() :type list))

(defun stack-push (item stack)
  "Push ITEM onto STACK. Returns ITEM."
  (push item (stack-items stack))
  item)

(defun stack-pop (stack)
  "Remove and return the top item of STACK.
Signals STACK-EMPTY if STACK is empty."
  (when (stack-empty-p stack)
    (error 'stack-empty :stack stack))
  (pop (stack-items stack)))

(defun stack-peek (stack)
  "Return the top item of STACK without removing it.
Signals STACK-EMPTY if STACK is empty."
  (when (stack-empty-p stack)
    (error 'stack-empty :stack stack))
  (first (stack-items stack)))

(defun (setf stack-peek) (new-item stack)
  "Replace the top item of STACK with NEW-ITEM and return NEW-ITEM.
Signals STACK-EMPTY if STACK is empty."
  (when (stack-empty-p stack)
    (error 'stack-empty :stack stack))
  (setf (first (stack-items stack)) new-item))

(defun stack-empty-p (stack)
  "True if STACK holds no items."
  (null (stack-items stack)))

(defun stack-size (stack)
  "Number of items in STACK."
  (length (stack-items stack)))

(defun stack-to-list (stack)
  "Return a fresh list of STACK's items, top first."
  (copy-list (stack-items stack)))

(defun stack-pop-n (n stack)
  "Pop N items from STACK, returning them in the order they were popped.
Signals STACK-EMPTY if STACK has fewer than N items."
  (loop repeat n
        collect (stack-pop stack)))
```

`(error 'stack-empty :stack stack)` creates the condition from its type
and initargs. The `:report` function prints the stack using the reader, so
the debugger shows which stack it was. `stack-pop-n` didn't need changing
beyond its docstring, since it calls `stack-pop`.
</details>

<details><summary><code>src/queue.lisp</code> (complete file)</summary>

```lisp
;;;; queue.lisp --- a first-in, first-out queue with O(1) enqueue and dequeue
;;;;
;;;; The items live in one list. HEAD points at its first cons cell (the
;;;; front of the queue) and TAIL at its last (where the next item goes), so
;;;; neither end needs a walk.

(in-package :ds-algo)

(define-condition queue-empty (error)
  ((queue :initarg :queue :reader queue-empty-queue
          :documentation "The queue that was empty."))
  (:report (lambda (condition stream)
             (format stream "The queue is empty: ~S"
                     (queue-empty-queue condition))))
  (:documentation "Signalled when dequeuing from or peeking at an empty queue."))

(defstruct (queue (:constructor make-queue ())
                  (:conc-name %queue-)
                  (:copier nil))
  "A first-in, first-out collection."
  (head '() :type list)
  (tail '() :type list)
  (size 0 :type (integer 0)))

(defun queue-size (queue)
  "Number of items in QUEUE. Constant time."
  (%queue-size queue))

(defun queue-empty-p (queue)
  "True if QUEUE holds no items."
  (null (%queue-head queue)))

(defun enqueue (item queue)
  "Add ITEM to the back of QUEUE. Returns ITEM. Constant time."
  (let ((cell (list item)))
    (if (null (%queue-tail queue))
        (setf (%queue-head queue) cell)
        (setf (cdr (%queue-tail queue)) cell))
    (setf (%queue-tail queue) cell)
    (incf (%queue-size queue))
    item))

(defun dequeue (queue)
  "Remove and return the item at the front of QUEUE.
Signals QUEUE-EMPTY if QUEUE is empty."
  (when (queue-empty-p queue)
    (error 'queue-empty :queue queue))
  (let ((item (pop (%queue-head queue))))
    (when (null (%queue-head queue))
      (setf (%queue-tail queue) '()))
    (decf (%queue-size queue))
    item))

(defun queue-peek (queue)
  "Return the item at the front of QUEUE without removing it.
Signals QUEUE-EMPTY if QUEUE is empty."
  (when (queue-empty-p queue)
    (error 'queue-empty :queue queue))
  (first (%queue-head queue)))

(defun queue-to-list (queue)
  "Return a fresh list of the items in QUEUE, front first."
  (copy-list (%queue-head queue)))
```

Invariants: `head` is the whole list, `tail` is its last cell (or both are
`NIL`), `size` is the length. `enqueue` and `dequeue` each maintain all
three. `dequeue` is the only place that can leave `tail` pointing at a
cell that is no longer in the list, which is why it resets it.
</details>

<details><summary><code>tests/stack-tests.lisp</code> (complete file)</summary>

The Topic 0 tests are all here. Two changed: `stack-starts-empty` and
`stack-pop-n-edge-cases`.

```lisp
;;;; stack-tests.lisp --- tests for the stack

(in-package :ds-algo/tests)

(def-suite stack-suite :in all-tests :description "Stack tests.")
(in-suite stack-suite)

(test stack-starts-empty
  (let ((s (make-stack)))
    (is (stack-empty-p s))
    (is (= 0 (stack-size s)))
    (signals stack-empty (stack-pop s))
    (signals stack-empty (stack-peek s))))

(test stack-is-lifo
  (let ((s (make-stack)))
    (stack-push 1 s)
    (stack-push 2 s)
    (stack-push 3 s)
    (is (= 3 (stack-size s)))
    (is (= 3 (stack-peek s)))
    (is (equal '(3 2 1)
               (list (stack-pop s) (stack-pop s) (stack-pop s))))
    (is (stack-empty-p s))))

(test stack-to-list-is-top-first
  (let ((s (make-stack)))
    (is (null (stack-to-list s)))
    (stack-push 1 s)
    (stack-push 2 s)
    (is (equal '(2 1) (stack-to-list s)))))

(test stack-to-list-returns-a-copy
  (let ((s (make-stack)))
    (stack-push 1 s)
    (setf (first (stack-to-list s)) :changed)
    (is (equal '(1) (stack-to-list s)))))

(test stack-pop-n-pops-in-order
  (let ((s (make-stack)))
    (dolist (x '(1 2 3))
      (stack-push x s))
    (is (equal '(3 2 1) (stack-pop-n 3 s)))
    (is (stack-empty-p s))))

(test stack-pop-n-edge-cases
  (let ((s (make-stack)))
    (stack-push 1 s)
    (is (null (stack-pop-n 0 s)))
    (is (= 1 (stack-size s)))
    (signals stack-empty (stack-pop-n 2 s))))

;;; Topic 2: the stack-empty condition and (setf stack-peek)

(test stack-empty-is-an-error
  (is (subtypep 'stack-empty 'error)))

(test stack-empty-carries-the-stack
  (let* ((s (make-stack))
         (c (handler-case (stack-pop s)
              (stack-empty (condition) condition))))
    (is (typep c 'stack-empty))
    (is (eq s (stack-empty-stack c)))))

(test stack-empty-report-says-what-happened
  (let ((c (handler-case (stack-peek (make-stack))
             (stack-empty (condition) condition))))
    (is (search "empty" (princ-to-string c)))))

(test stack-peek-does-not-remove
  (let ((s (make-stack)))
    (stack-push :a s)
    (is (eq :a (stack-peek s)))
    (is (eq :a (stack-peek s)))
    (is (= 1 (stack-size s)))))

(test stack-can-hold-nil
  ;; Popping NIL is no longer confusable with popping an empty stack.
  (let ((s (make-stack)))
    (stack-push nil s)
    (is (null (stack-peek s)))
    (is (null (stack-pop s)))
    (signals stack-empty (stack-pop s))))

(test setf-stack-peek-replaces-the-top
  (let ((s (make-stack)))
    (stack-push 1 s)
    (stack-push 2 s)
    (setf (stack-peek s) :new)
    (is (eq :new (stack-peek s)))
    (is (equal '(:new 1) (stack-to-list s)))
    (is (= 2 (stack-size s)))))

(test setf-stack-peek-returns-the-new-value
  (let ((s (make-stack)))
    (stack-push 1 s)
    (is (eq :new (setf (stack-peek s) :new)))))

(test setf-stack-peek-on-empty-signals
  (let ((s (make-stack)))
    (signals stack-empty (setf (stack-peek s) :x))
    (is (stack-empty-p s))))

(test setf-stack-peek-works-with-incf
  (let ((s (make-stack)))
    (stack-push 10 s)
    (incf (stack-peek s) 5)
    (is (= 15 (stack-peek s)))))

(test callers-can-recover-from-an-empty-stack
  (let ((s (make-stack)))
    (is (eq :empty (handler-case (stack-pop s)
                     (stack-empty () :empty))))
    (is (eq :ok (handler-case (progn (stack-push 1 s) (stack-pop s) :ok)
                  (stack-empty () :empty))))))
```
</details>

<details><summary><code>tests/queue-tests.lisp</code> (complete file)</summary>

```lisp
;;;; queue-tests.lisp --- tests for the queue

(in-package :ds-algo/tests)

(def-suite queue-suite :in all-tests :description "Queue tests.")
(in-suite queue-suite)

(test queue-starts-empty
  (let ((q (make-queue)))
    (is (queue-empty-p q))
    (is (= 0 (queue-size q)))
    (is (null (queue-to-list q)))))

(test empty-queue-signals
  (let ((q (make-queue)))
    (signals queue-empty (dequeue q))
    (signals queue-empty (queue-peek q))))

(test queue-empty-is-an-error
  (is (subtypep 'queue-empty 'error)))

(test queue-empty-carries-the-queue
  (let* ((q (make-queue))
         (c (handler-case (dequeue q)
              (queue-empty (condition) condition))))
    (is (typep c 'queue-empty))
    (is (eq q (queue-empty-queue c)))
    (is (search "empty" (princ-to-string c)))))

(test enqueue-returns-the-item
  (let ((q (make-queue)))
    (is (eq :a (enqueue :a q)))
    (is (= 1 (queue-size q)))
    (is (not (queue-empty-p q)))))

(test one-element
  (let ((q (make-queue)))
    (enqueue :only q)
    (is (eq :only (queue-peek q)))
    (is (= 1 (queue-size q)))
    (is (eq :only (dequeue q)))
    (is (queue-empty-p q))
    (is (= 0 (queue-size q)))))

(test queue-is-fifo
  (let ((q (make-queue)))
    (dolist (x '(1 2 3 4))
      (enqueue x q))
    (is (= 4 (queue-size q)))
    (is (= 1 (queue-peek q)))
    (is (equal '(1 2 3 4) (queue-to-list q)))
    (is (equal '(1 2 3 4)
               (list (dequeue q) (dequeue q) (dequeue q) (dequeue q))))
    (is (queue-empty-p q))))

(test peek-does-not-remove
  (let ((q (make-queue)))
    (enqueue 1 q)
    (enqueue 2 q)
    (queue-peek q)
    (queue-peek q)
    (is (= 2 (queue-size q)))
    (is (equal '(1 2) (queue-to-list q)))))

(test duplicates-and-nil-are-ordinary-items
  (let ((q (make-queue)))
    (dolist (x (list 1 1 nil nil 1))
      (enqueue x q))
    (is (= 5 (queue-size q)))
    (is (equal '(1 1 nil nil 1) (queue-to-list q)))
    (is (eql 1 (dequeue q)))
    (is (eql 1 (dequeue q)))
    (is (null (dequeue q)))
    (is (= 2 (queue-size q)))
    (is (not (queue-empty-p q)))))

(test queue-to-list-is-fresh
  (let ((q (make-queue)))
    (enqueue 1 q)
    (enqueue 2 q)
    (setf (first (queue-to-list q)) :changed)
    (is (equal '(1 2) (queue-to-list q)))
    ;; The copy must not share cells with the queue's own list, or the next
    ;; enqueue would also extend the list we handed out.
    (let ((snapshot (queue-to-list q)))
      (enqueue 3 q)
      (is (equal '(1 2) snapshot))
      (is (equal '(1 2 3) (queue-to-list q))))))

(test queue-is-reusable-after-emptying
  ;; The classic tail-pointer bug: dequeue the last item without resetting
  ;; the tail, and the next enqueue is attached to a cell nobody can reach.
  (let ((q (make-queue)))
    (enqueue :a q)
    (dequeue q)
    (enqueue :b q)
    (enqueue :c q)
    (is (equal '(:b :c) (queue-to-list q)))
    (is (= 2 (queue-size q)))
    (is (eq :b (dequeue q)))
    (is (eq :c (dequeue q)))
    (is (queue-empty-p q))
    (enqueue :d q)
    (is (equal '(:d) (queue-to-list q)))))

(test queues-are-independent
  (let ((a (make-queue))
        (b (make-queue)))
    (enqueue 1 a)
    (enqueue 2 b)
    (is (equal '(1) (queue-to-list a)))
    (is (equal '(2) (queue-to-list b)))))

(test many-items-stay-in-order
  (let ((q (make-queue))
        (n 50000))
    (dotimes (i n)
      (enqueue i q))
    (is (= n (queue-size q)))
    (is (= 0 (queue-peek q)))
    (is (loop for i from 0 below n
              always (= i (dequeue q))))
    (is (queue-empty-p q))))

(test random-operations-agree-with-a-list-model
  ;; Fixed seed so a failure is reproducible. SEED-RANDOM-STATE is SBCL's.
  (let ((*random-state* (sb-ext:seed-random-state 42))
        (q (make-queue))
        (model '()))
    (dotimes (i 2000)
      (if (and model (< (random 10) 4))
          (let ((got (dequeue q))
                (wanted (pop model)))
            (unless (eql got wanted)
              (fail "step ~D: dequeued ~S, wanted ~S" i got wanted)
              (return)))
          (let ((x (random 100)))
            (enqueue x q)
            (setf model (append model (list x)))))
      (unless (= (length model) (queue-size q))
        (fail "step ~D: size is ~D, wanted ~D" i (queue-size q) (length model))
        (return)))
    (is (equal model (queue-to-list q)))))
```
</details>

## Next

[Topic 3](topic-03-dynamic-array.md): dynamic array. You'll build a
growable array on a fixed-size vector, by hand, and then compare it with
what Common Lisp gives you built in.

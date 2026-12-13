# Topic 16: The iteration protocol

You've built a lot of containers, and each one answers the same two
questions under a different name. How many items? `stack-size`,
`queue-size`, `dynarray-length`, `ll-length`, `hashmap-count`, `heap-size`,
`tree-size`, `trie-size`. Give me the items? `stack-to-list`,
`queue-to-list`, `dynarray-to-list`, `ll-to-list`, `hashmap-to-alist`,
`heap-to-list`, `tree-to-alist`, `trie-words`. Any code that wants to print,
count or loop over "some container" has to know which one it was handed.

In this last lesson you'll fix that with a **protocol**: a small set of
generic functions that every container answers, plus a written contract for
what each one means. You'll write methods for every container in the
project, and for Lisp's own lists, vectors and strings. Then you'll build
everything else on top of just two of them: an emptiness test, a `mapcar`
for containers, and a macro, `do-container`, that expands into the protocol.
Along the way you'll settle a question that looks like a trick: why is `NIL`
a container?

Read the [introduction](introduction.md) if you haven't. This lesson builds
on CLOS from Topics 6 and 9 (`defgeneric`, `defmethod`, inheritance), macros
from Topic 14, and the conditions from Topics 2 and 7. It touches every
container, so it assumes Topics 0 to 15 are done.

## Goals

By the end you will be able to:

- Say what a protocol is, and which functions of one are required and which
  are derived.
- Write methods that specialize on a struct, on a class (covering its
  subclasses), and on built-in classes such as `sequence` and `t`.
- Explain why `NIL` is a sequence, and what that does to method dispatch.
- Explain the difference between "no applicable method" and a condition of
  your own, and why a fallback method on `t` is worth having.
- Write a macro that expands into calls to a protocol, and show its
  expansion with `macroexpand-1` and `C-c M-e`.
- Add a brand-new kind of container by writing two methods.
- Inspect a generic function in a live image, and change it, with
  `describe`, `M-.` and `remove-method`.

## What you'll build

In `src/protocol.lisp`, package `DS-ALGO`:

| Name | Does |
|------|------|
| `(container-size c)` | Number of items. Generic; **required** |
| `(container-to-list c)` | A fresh list of the items, in the container's own order. Generic; **required** |
| `(container-empty-p c)` | True if there are no items. Generic, with a default method that asks `container-size` |
| `(map-container fn c)` | Call `fn` on each item; returns the list of results. Generic, with a default method that maps over `container-to-list` |
| `(do-container (var c &optional result) &body body)` | Macro: run `body` with `var` bound to each item, like `dolist` |
| `not-a-container` | Condition (a subclass of `error`) for anything that isn't a container. Reader: `(not-a-container-object condition)` |

What `container-to-list` returns for each kind of container:

| Container | Items, in this order |
|-----------|----------------------|
| `stack` | top first |
| `queue` | front first |
| `dynarray` | index order |
| `linked-list` (both kinds) | front to back |
| `hashmap` | `(key . value)` conses, in no set order |
| `heap` | pop order |
| `bst`, `avl-tree` | `(key . value)` conses, in key order |
| `trie` | words, sorted with `string<` |
| any CL `sequence` (a list, a vector, a string) | elements, first to last |

Decisions made for you:

- **Two functions are required, the rest are derived.** A new kind of
  container implements `container-size` and `container-to-list`, and gets
  `container-empty-p`, `map-container` and `do-container` for free.
- **Only the public API.** Every method calls functions exported from
  `DS-ALGO`, never a struct accessor or any other internal. If a container
  changes how it stores its items, the protocol doesn't care.
- **`container-to-list` is always fresh and never consumes.** Changing the
  list you get back can't change the container, and asking twice gives the
  same answer. (For the heap that takes real work: `heap-to-list` pops a
  copy.)
- **Anything else is not a container.** A number, a symbol, a CL hash
  table, a `union-find`, a `graph`: calling the protocol on them signals
  `not-a-container`. (Going further turns two of those into containers.)
- **`do-container` walks a snapshot.** It asks for the list once, up front,
  so changing the container inside the body can't change what is visited.
- **One extra method, for speed.** `stack-size` has to count the list, so
  the stack gets its own `container-empty-p` (Part 4).

## Before you start

```sh
make test     # green, with Topics 0 to 15 done
```

---

## Concepts

### What a protocol is

A **protocol** is a set of generic functions together with an agreement about
what they mean. The agreement is the important half. Anyone can write a
method on `container-size`; the protocol says that the method returns a
non-negative integer equal to the length of `container-to-list`'s answer. Code
that depends on the protocol can then be written once and work on containers
that haven't been invented yet.

You've already used two. `print-object` (Topic 6) is how the printer asks any
object to describe itself, and `make-instance` calls `initialize-instance`,
which you can extend with `:after` methods. The Lisp printer doesn't know
about your classes. It calls a generic function, and your class supplies a
method.

A well-designed protocol has a **small required core** and a larger set of
**derived operations** that are written once in terms of the core. Here the
core is two functions. Everything else is derived:

```
required:   container-size    container-to-list
derived:    container-empty-p    map-container    do-container
```

Keeping the core small is a kindness to whoever writes the next container.

### Methods on anything: structs, classes and built-in types

`defmethod` specializes a parameter on a class, and in Lisp *every* object
has a class. Look at the three kinds you'll meet here:

```lisp
(class-of (make-stack))              ; => #<STRUCTURE-CLASS DS-ALGO:STACK>
(class-of (make-instance 'avl-tree)) ; => #<STANDARD-CLASS DS-ALGO:AVL-TREE>
(class-of "abc")                     ; => #<BUILT-IN-CLASS SB-KERNEL:SIMPLE-CHARACTER-STRING>
```

A `defstruct` makes a class too, so `(defmethod container-size ((s stack))
...)` just works. Built-in types such as numbers, strings and lists have
classes, and you can specialize on them. The exact class of `"abc"` is an
SBCL detail, but you'll never write that name: you'll write `sequence`,
which is one of its superclasses.

Which method runs? The **most specific** applicable one, found with the
object's **class precedence list**: the class itself, then its superclasses,
most specific first, ending in `t`. The list is a handy thing to print.
`sb-mop` is SBCL's name for the metaobject protocol (the portable name for
the same functions is the `closer-mop` library):

```lisp
(mapcar #'class-name (sb-mop:class-precedence-list (class-of #(1 2))))
;; => (SIMPLE-VECTOR VECTOR SIMPLE-ARRAY ARRAY SEQUENCE T)

(mapcar #'class-name
        (sb-mop:class-precedence-list (class-of (make-instance 'avl-tree))))
;; => (AVL-TREE BST STANDARD-OBJECT SB-PCL::SLOT-OBJECT T)
```

Two things follow:

- **One method covers a family.** An `avl-tree` is a `bst`, so a method on
  `bst` serves both. A string, a vector and a list are all `sequence`s, so
  one method on `sequence` serves all three. The abstract `linked-list` class
  from Topic 6 serves the singly and doubly linked lists. You write fewer
  methods, and a new subclass is a container the moment it exists.
- **`t` is last.** Every object is of type `t`, so a method on `t` applies to
  everything but loses to every more specific method. That makes it the
  natural place for a default or a fallback.

### Why `NIL` is a sequence

`NIL` is the empty list, so it is a `sequence`. Ask for its class:

```lisp
(typep nil 'sequence)                ; => T
(class-of nil)                       ; => #<BUILT-IN-CLASS COMMON-LISP:NULL>
(mapcar #'class-name (sb-mop:class-precedence-list (class-of nil)))
;; => (NULL SYMBOL LIST SEQUENCE T)
```

`NIL` is of class `null`, a kind of `symbol`, a kind of `list`, a kind of
`sequence`. So the method you'll write on `sequence` applies to it, and

```lisp
(container-size nil)       ; => 0
(container-to-list nil)    ; => NIL
```

are answers, not errors. That is the same choice `length` makes, and it
follows from the Lisp habit of treating "no results" as the empty list. It has
a cost: a bug that leaves a variable `NIL` where a stack should be will look
like an empty container instead of crashing. You'll write a test that pins
this behavior down, so it's a decision rather than an accident.

Look at that list again: `SYMBOL` comes *before* `SEQUENCE`. If anyone ever
adds a `container-size` method for `symbol`, it will win for `NIL`. You'll
do exactly that on purpose in Part 2.

### The method on `t`, and a condition of your own

What should `(container-size 42)` do? Without a method on `t`, you get
whatever the Lisp system does when no method applies: an error whose class is
internal to the implementation (in SBCL, `SB-PCL::NO-APPLICABLE-METHOD-ERROR`),
whose message names the generic function and the arguments. That's accurate
but it's not your design. A caller can't write `(handler-case ... (???
...))` against it portably, and "no applicable method for `CONTAINER-SIZE`"
tells you nothing the caller can act on.

So you'll add a method on `t` that signals `not-a-container`, a condition
that belongs to your library. It is exported, it carries the offending object,
and its message says what went wrong in the project's own words. A `struct`
with no method of its own (say, a `union-find` from Topic 11) lands here,
because every structure is of type `t` too.

To see which methods apply to a given argument, ask:

```lisp
(compute-applicable-methods #'container-size (list nil))
;; => (#<STANDARD-METHOD DS-ALGO:CONTAINER-SIZE (SEQUENCE) {...}>
;;     #<STANDARD-METHOD DS-ALGO:CONTAINER-SIZE (T) {...}>)

(compute-applicable-methods #'container-size (list (make-union-find 3)))
;; => (#<STANDARD-METHOD DS-ALGO:CONTAINER-SIZE (T) {...}>)
```

The list is in order, most specific first. For `NIL` the `sequence` method
runs, and since it never calls `call-next-method`, the one on `t` never gets
the chance to complain.

### A macro that expands into the protocol

Topic 14 introduced macros as code that writes code. `do-container` is one
that writes a *loop*, and the loop asks the protocol for the items:

```lisp
(do-container (x s)
  (print x))

;; expands into
(dolist (x (container-to-list s))
  (print x))
```

The macro knows nothing about stacks, tries or trees. All of that knowledge
lives in the methods, so adding a container adds it to every loop in the
program. The macro is a thin layer of syntax over a protocol, which is how
most good macros are shaped.

---

## Setup

1. Create `src/protocol.lisp`, starting with `(in-package :ds-algo)`.
2. In `ds-algo.asd`, add `(:file "protocol")` to the `ds-algo` system after
   `"strings"`, and `(:file "protocol-tests")` to `ds-algo/tests` after
   `"strings-tests"`. It must be last: it calls every container.
3. Export from `src/package.lisp`, under `;; iteration protocol`:
   `#:container-size`, `#:container-to-list`, `#:container-empty-p`,
   `#:map-container`, `#:do-container`, `#:not-a-container`,
   `#:not-a-container-object`. `C-c C-c` the `defpackage`. (Export first,
   then use, from Topic 0.)
4. Create `tests/protocol-tests.lisp`:

   ```lisp
   (in-package :ds-algo/tests)

   (def-suite protocol-suite :in all-tests
     :description "Iteration protocol tests.")
   (in-suite protocol-suite)
   ```

   Helper functions and test names in this file all start with `protocol-`,
   so they can't collide with the 15 other test files in the same package.
5. `,reload-system` RET `ds-algo/tests`, so the image knows about the new
   files.

---

## Part 1: The condition and the fallback

Start with the failure case, because it's the smallest piece of the protocol
and every later part leans on it.

### Tests first

Add these three to `tests/protocol-tests.lisp`:

```lisp
(test protocol-not-a-container-is-an-error
  (is (subtypep 'not-a-container 'error)))

(test protocol-non-containers-signal
  (dolist (thing (list 42 3.5 #\a :keyword 'symbol t #'car
                       (make-hash-table) (make-union-find 3) (make-graph)))
    (signals not-a-container (container-size thing))
    (signals not-a-container (container-to-list thing))))

(test protocol-not-a-container-carries-the-object
  (let ((c (handler-case (container-size 42)
             (not-a-container (condition) condition))))
    (is (typep c 'not-a-container))
    (is (eql 42 (not-a-container-object c)))
    (is (search "42" (princ-to-string c)))
    (is (search "not a container" (princ-to-string c)))))
```

The list in `protocol-non-containers-signal` is a gallery of things that are
definitely not containers, including a CL hash table and two structs from
earlier topics. `C-c C-c` each, then `(run! 'protocol-suite)`. All three
fail, and the messages are worth reading: *unknown type specifier:
NOT-A-CONTAINER*. A test that mentions a condition type that doesn't exist yet
is red for the right reason.

### Then implement

In `src/protocol.lisp`, write:

1. The condition `not-a-container`, a subclass of `error`. One slot,
   `object`, with `:initarg :object` and the reader
   `not-a-container-object`. Give it a `:report` that prints the object with
   `~S` and names its class (`(class-name (class-of object))`), and a
   `:documentation` string. The report should contain the words "not a
   container": the test checks.
2. Two `defgeneric`s, `container-size` and `container-to-list`, each with a
   `:documentation` that states the contract from the "What you'll build"
   section: what it returns, that the list is fresh, and that a non-container
   signals `not-a-container`. The docstring is where the protocol's agreement
   lives, so write it for the next person.
3. A method on `t` for each, which signals `not-a-container` with the object.

Run the suite: green.

**Checkpoint:** all three Part 1 tests pass. `(container-size 42)` in the
REPL opens the debugger on a `NOT-A-CONTAINER` that names `42` and `FIXNUM`;
press `a` to abort.

---

## Part 2: Lisp's own sequences

### Tests first

```lisp
(test protocol-nil-is-the-empty-list
  (is (typep nil 'sequence))
  (is (= 0 (container-size nil)))
  (is (null (container-to-list nil))))

(test protocol-sequences
  (is (= 3 (container-size '(a b c))))
  (is (equal '(a b c) (container-to-list '(a b c))))
  (is (= 3 (container-size #(1 2 3))))
  (is (equal '(1 2 3) (container-to-list #(1 2 3))))
  (is (= 2 (container-size "hi")))
  (is (equal '(#\h #\i) (container-to-list "hi")))
  ;; The fill pointer decides what is in a vector.
  (let ((v (make-array 5 :fill-pointer 2 :initial-element 0)))
    (is (= 2 (container-size v)))
    (is (equal '(0 0) (container-to-list v)))))
```

Two more to write yourself, using the Solutions only if you get stuck:

- `protocol-to-list-copies-a-list`: for a non-empty list, the result is
  `equal` to the original but not `eq` to it. (This is the "fresh" rule, and
  it rules out an implementation that returns its argument.)
- `protocol-nil-matches-the-sequence-method-and-the-fallback`: use
  `compute-applicable-methods` as in Concepts. Two methods apply to `NIL`;
  only one applies to a `union-find`. Check the lengths of the lists.

`C-c C-c` them and run. They fail, and now the failure is the Part 1
fallback doing its job: *(A B C) is not a container ... class CONS*, and
*NIL is not a container ... class NULL*. Nothing is undefined; the protocol
is working, it just has nothing to say about lists yet.

### Then implement

Write a `container-size` method and a `container-to-list` method that
specialize their parameter on `sequence`. Name the parameter something other
than `sequence` or `list` (`seq` is fine) to keep your code easy to read.

Two hints. `length` already does the right thing with fill pointers; try it
on `(make-array 5 :fill-pointer 2)`. And the fresh-list requirement means
`coerce` isn't enough: check what `(coerce '(1 2) 'list)` returns and whether
it is `eq` to its argument. `map` takes a result type; look it up with
`C-c C-d h`.

### Exercise: break `NIL` on purpose

Predict, then run, at the REPL (in `DS-ALGO/TESTS`):

```lisp
(defmethod container-size ((s symbol)) :symbol-method)

(container-size nil)
(container-size 'foo)
(container-size '(1 2))
(container-size t)
```

You should get `:SYMBOL-METHOD` for `NIL`, for `FOO` and for `T`, and `2` for
the list. `NIL` is a symbol first and a list second, and the more specific
class wins. This is the kind of bug that only shows up when someone adds a
method somewhere far away, which is why the test from Part 2 about `NIL` is
worth having.

Run `(run! 'protocol-suite)` while the symbol method is installed, and watch
`protocol-nil-is-the-empty-list` catch it. Then remove the method, and check
that you did:

```lisp
(remove-method #'container-size
               (find-method #'container-size '() (list (find-class 'symbol))))
(container-size nil)        ; => 0
(describe #'container-size) ; the SYMBOL method is gone
```

The method lived only in your image. `make test` starts a fresh one and would
never have seen it.

**Checkpoint:** every Part 1 and Part 2 test passes, and `(container-size nil)`
is `0`.

---

## Part 3: Your own containers

Now the real work: a method pair for each container you built. Do the tests
first, as a table, so one set of checks covers every container and a new row
is a single line.

### A table of containers

Add this helper to `tests/protocol-tests.lisp`. It returns one entry for each
kind of container, filled with the same three items, or empty if you ask:

```lisp
(defun protocol-samples (&key (filled t))
  "Return one entry per kind of container: (NAME CONTAINER EXPECTED NORMALIZE).
EXPECTED is what CONTAINER-TO-LIST should return, after NORMALIZE is applied to
it (a hashmap has no set order). With FILLED false every container is empty
and every EXPECTED is NIL."
  (labels ((items (list) (if filled list '()))
           (entry (name container expected &optional (normalize #'identity))
             (list name container expected normalize))
           (fill-tree (class)
             (let ((tree (make-instance class)))
               (dolist (pair (items '((2 . :two) (1 . :one) (3 . :three))) tree)
                 (tree-insert (car pair) (cdr pair) tree)))))
    (list
     (entry :list (copy-list (items '(1 2 3))) (items '(1 2 3)))
     (entry :vector (coerce (items '(1 2 3)) 'vector) (items '(1 2 3)))
     (entry :string (if filled (copy-seq "abc") (make-string 0))
            (items '(#\a #\b #\c)))
     (entry :stack
            (let ((s (make-stack)))
              (dolist (x (items '(1 2 3)) s) (stack-push x s)))
            (items '(3 2 1)))
     (entry :queue
            (let ((q (make-queue)))
              (dolist (x (items '(1 2 3)) q) (enqueue x q)))
            (items '(1 2 3)))
     (entry :dynarray
            (let ((da (make-dynarray)))
              (dolist (x (items '(1 2 3)) da) (dynarray-push x da)))
            (items '(1 2 3)))
     (entry :singly-linked-list
            (let ((ll (make-instance 'singly-linked-list)))
              (dolist (x (items '(1 2 3)) ll) (ll-push-back x ll)))
            (items '(1 2 3)))
     (entry :doubly-linked-list
            (let ((ll (make-instance 'doubly-linked-list)))
              (dolist (x (items '(1 2 3)) ll) (ll-push-front x ll)))
            (items '(3 2 1)))
     (entry :hashmap
            (let ((map (make-hashmap)))
              (dolist (pair (items '((:a . 1) (:b . 2) (:c . 3))) map)
                (setf (hashmap-get (car pair) map) (cdr pair))))
            (items '((:a . 1) (:b . 2) (:c . 3)))
            (lambda (alist) (sort (copy-list alist) #'< :key #'cdr)))
     (entry :heap
            (let ((h (make-heap)))
              (dolist (x (items '(3 1 2)) h) (heap-insert x h)))
            (items '(1 2 3)))
     (entry :bst (fill-tree 'bst)
            (items '((1 . :one) (2 . :two) (3 . :three))))
     (entry :avl-tree (fill-tree 'avl-tree)
            (items '((1 . :one) (2 . :two) (3 . :three))))
     (entry :trie
            (let ((trie (make-trie)))
              (dolist (w (items '("cat" "do" "car")) trie)
                (trie-insert w trie)))
            (items '("car" "cat" "do"))))))
```

Read it before moving on. Each entry is `(name container expected normalize)`:
`expected` is what `container-to-list` must return, and `normalize` is applied
to the actual list first. It is `identity` for everyone except the hashmap,
whose order isn't specified, so its entry sorts. The `items` local function
is how the same table builds the empty containers: it returns `NIL` when
`:filled` is false, so nothing else in the table needs to know about it.

Look at the `expected` values and check them against the order table at the
top of this lesson. The doubly linked list is filled with `ll-push-front`, so
its items come out `(3 2 1)`; the heap was filled with `(3 1 2)` and comes out
`(1 2 3)`.

### The tests

```lisp
(test protocol-items-come-out-in-the-documented-order
  (dolist (entry (protocol-samples))
    (destructuring-bind (name container expected normalize) entry
      (let ((items (container-to-list container)))
        (is (equal expected (funcall normalize items))
            "~A: expected ~S, got ~S" name expected items)))))

(test protocol-size-is-the-length-of-the-list
  (dolist (filled '(t nil))
    (dolist (entry (protocol-samples :filled filled))
      (destructuring-bind (name container expected normalize) entry
        (declare (ignore normalize))
        (is (= (length expected) (container-size container))
            "~A (filled ~A): size ~S, expected ~S"
            name filled (container-size container) (length expected))))))
```

The `is` forms have a message after the test form, in `format` style, so a
failure in a table says *which row*. Write four more yourself, each a loop
over `(protocol-samples)`:

- `protocol-empty-containers`: with `:filled nil`, every container has size 0
  and an empty list.
- `protocol-to-list-is-fresh`: for each filled container, change the first
  element of the returned list (`(setf (first items) :changed)`), then ask
  again and check the answer is still `expected`.
- `protocol-to-list-does-not-consume-the-container`: call
  `container-to-list` twice and check the size didn't change. It's aimed at
  the heap, where a careless implementation pops.
- `protocol-one-method-covers-every-subclass`: for `avl-tree`,
  `singly-linked-list` and `doubly-linked-list`, assert that
  `(find-method #'container-size '() (list (find-class name)) nil)` is `NIL`,
  and the same for `container-to-list`. The last argument, `nil`, means "don't
  signal an error if there's no such method". This test **passes
  immediately**. Its job is to fail later, if someone "helpfully" adds a
  redundant method.

`C-c C-c` everything and run the suite. The first failure is the stack:
*#S(STACK :ITEMS (3 2 1)) is not a container*. (The table is in the order
lists, vectors, strings, stack, ... so the sequence rows pass and the run
stops at the first container with no method.)

### Round 1: the structures

Write methods, a `container-size` and a `container-to-list` each, for the
six kinds that are structs: `stack`, `queue`, `dynarray`, `heap`, `hashmap`
and `trie`. Each body is **one call** to an exported function from an earlier
topic. Open `src/package.lisp` and read the export list to find them; the
names of the functions are the whole job. Don't reach for a struct accessor
such as `stack-items` even though it would work, because the point is
that the protocol depends only on the public API.

Run the suite. Now the first failure is the singly linked list:
*#<SINGLY-LINKED-LIST (1 2 3)> is not a container*.

### Round 2: the classes

Linked lists and trees are CLOS classes with subclasses. Write a method pair
on `linked-list`, and one on `bst`. **Do not** write anything for
`singly-linked-list`, `doubly-linked-list` or `avl-tree`: they inherit. Check
with the class precedence list, if you like:

```lisp
(mapcar #'class-name
        (sb-mop:class-precedence-list (class-of (make-instance 'doubly-linked-list))))
;; => (DOUBLY-LINKED-LIST LINKED-LIST STANDARD-OBJECT SB-PCL::SLOT-OBJECT T)
```

The suite goes green, including the guard test that said nothing could be
inherited more cheaply.

### Try them all

Build the table's containers and print one line each. In the `DS-ALGO/TESTS`
REPL:

```lisp
(dolist (e (protocol-samples))
  (format t "~&~21A ~D ~S~%" (first e)
          (container-size (second e)) (container-to-list (second e))))
```

```
LIST                  3 (1 2 3)
VECTOR                3 (1 2 3)
STRING                3 (#\a #\b #\c)
STACK                 3 (3 2 1)
QUEUE                 3 (1 2 3)
DYNARRAY              3 (1 2 3)
SINGLY-LINKED-LIST    3 (1 2 3)
DOUBLY-LINKED-LIST    3 (3 2 1)
HASHMAP               3 ((:A . 1) (:B . 2) (:C . 3))
HEAP                  3 (1 2 3)
BST                   3 ((1 . :ONE) (2 . :TWO) (3 . :THREE))
AVL-TREE              3 ((1 . :ONE) (2 . :TWO) (3 . :THREE))
TRIE                  3 ("car" "cat" "do")
```

(The hashmap's pairs may come out in a different order on your machine.)
Thirteen very different things, one pair of functions. The `dolist` doesn't
know or care which is which.

**Checkpoint:** `(run! 'protocol-suite)` is green, and your methods contain no
struct accessors.

---

## Part 4: The derived operations

Two functions to write once, for every container, present and future.

### Tests first

```lisp
(test protocol-empty-p
  (dolist (entry (protocol-samples :filled nil))
    (is (eq t (container-empty-p (second entry))) "~A" (first entry)))
  (dolist (entry (protocol-samples))
    (is (eq nil (container-empty-p (second entry))) "~A" (first entry))))

(test protocol-non-containers-are-not-empty-or-mappable
  (signals not-a-container (container-empty-p 42))
  (signals not-a-container (map-container #'identity 42))
  (signals not-a-container (map-container #'identity (make-union-find 3))))

(test protocol-map-container
  (let ((s (make-stack)))
    (dolist (x '(1 2 3)) (stack-push x s))
    (is (equal '(4 3 2) (map-container #'1+ s))))
  (is (equal '(97 98) (map-container #'char-code "ab")))
  (is (null (map-container #'1+ nil)))
  (is (null (map-container #'1+ (make-queue))))
  (dolist (entry (protocol-samples))
    (destructuring-bind (name container expected normalize) entry
      (is (equal expected (funcall normalize (map-container #'identity container)))
          "~A" name))))
```

Also write `protocol-map-container-leaves-the-container-alone`: enqueue 1, 2,
3, call `map-container` with `#'1+`, and check `queue-to-list` is still `(1
2 3)`.

Then the interesting one: **a container that this lesson has never heard of.**
A countdown: `(make-instance 'protocol-countdown :from 3)` holds the integers
3, 2, 1. Its whole implementation is two methods, which belong in the test
file:

```lisp
(defclass protocol-countdown ()
  ((from :initarg :from :reader protocol-countdown-from))
  (:documentation "Test container: the integers FROM down to 1."))

(defmethod container-size ((c protocol-countdown))
  (protocol-countdown-from c))

(defmethod container-to-list ((c protocol-countdown))
  (loop for i from (protocol-countdown-from c) above 0 collect i))
```

with a test that it picks up everything else:

```lisp
(test protocol-a-new-container-gets-the-rest-for-free
  (let ((c (make-instance 'protocol-countdown :from 3))
        (empty (make-instance 'protocol-countdown :from 0)))
    (is (not (container-empty-p c)))
    (is (container-empty-p empty))
    (is (equal '(30 20 10) (map-container (lambda (x) (* 10 x)) c)))))
```

(`protocol-countdown` is a plain class, not a struct, to show that classes
you invent in a test file join the protocol like any other.)

`C-c C-c` all of it and run. The failures are now *undefined function*:
`CONTAINER-EMPTY-P` and `MAP-CONTAINER` don't exist.

### Then implement

1. `container-empty-p`: a `defgeneric` with a `:documentation`, and a
   **default method** on `t` that asks `container-size` whether the answer is
   zero. Because it uses only the protocol, it works for every kind of
   container in the table, and for the countdown. For a non-container it fails
   the right way without any extra code: `container-size` signals
   `not-a-container`.
2. `map-container`: `(map-container fn container)`, `fn` first like `mapcar`.
   A `defgeneric` and a default method that maps over `container-to-list`.

`container-empty-p` is generic even though one method would do, so that a
container that can do better has somewhere to put its better method. Run the
suite: green.

### Exercise: a faster `container-empty-p` for the stack

A stack's size is `length` of a list: it walks every cell. So the default
`container-empty-p` is correct for a stack but O(n). Measure it, with only the
default method in place: push 100,000 items and time a thousand calls:

```lisp
(let ((s (make-stack)))
  (dotimes (i 100000) (stack-push i s))
  (time (dotimes (i 1000) (container-empty-p s))))
```

About 0.09 seconds on a recent machine (100 million list cells visited).
Now add a second method, specialized on `stack`, that calls `stack-empty-p`
(O(1)), `C-c C-c` it, and time the same loop again: it's too fast to
measure.

Which method runs? The one on `stack`: it is more specific than the one on
`t`, so the default is only a default. The other containers keep the default
because their sizes are already O(1) (a counter or a fill pointer). Lists are
the exception, since `length` walks them too; Going further has the fix. Check
the result with `(describe #'container-empty-p)`, which should list exactly
two methods.

The tests didn't change and didn't care, which is the point of a protocol:
a faster method must give the same answers.

**Checkpoint:** the suite is green, `(describe #'container-empty-p)` shows a
`stack` method and a `t` method, and you can say why the countdown needed no
`container-empty-p`.

---

## Part 5: `do-container`, a macro over the protocol

### Tests first

```lisp
(test protocol-do-container-visits-in-protocol-order
  (let ((q (make-queue))
        (seen '()))
    (dolist (x '(1 2 3)) (enqueue x q))
    (do-container (x q) (push x seen))
    (is (equal '(3 2 1) seen)))
  (let ((s (make-stack))
        (seen '()))
    (dolist (x '(1 2 3)) (stack-push x s))
    (do-container (x s) (push x seen))
    (is (equal '(1 2 3) seen))))

(test protocol-do-container-results
  (let ((total 0))
    (is (= 6 (do-container (x '(1 2 3) total) (incf total x)))))
  (is (null (do-container (x '(1 2)) x)))
  ;; An empty container never runs the body, but still returns the result.
  (is (eq :done (do-container (x nil :done)
                  (error "no items")))))

(test protocol-do-container-iterates-over-a-snapshot
  (let ((s (make-stack))
        (visits 0))
    (stack-push 1 s)
    (stack-push 2 s)
    (do-container (x s)
      (stack-push x s)
      (incf visits))
    (is (= 2 visits))
    (is (= 4 (container-size s)))))
```

The snapshot test is the design decision made executable: a loop that pushes
onto the very stack it's reading runs exactly twice, not forever.

Five more, which you write:

- `protocol-do-container-can-return-early`: `(return x)` inside the body
  leaves the loop with `x`. (`dolist`, `loop` and `do` all wrap their bodies
  in a block named `NIL`. A macro that expands into one inherits it.)
- `protocol-do-container-allows-declarations`: a `(declare (ignorable x))` at
  the top of the body must work.
- `protocol-do-container-evaluates-the-container-once`: the container form is
  `(progn (incf evaluations) '(1 2 3))`; afterwards `evaluations` is 1.
- `protocol-do-container-rejects-non-containers`: `(signals not-a-container
  (do-container (x 42) (error "never reached")))`.
- `protocol-do-container-works-on-a-new-container`: sum the countdown with
  `do-container`.

And two about the macro itself:

```lisp
(test protocol-do-container-expands-into-the-protocol
  (is (member 'container-to-list
              (flatten (macroexpand-1 '(do-container (x c) (print x)))))))

(test protocol-everything-is-documented
  (dolist (name '(container-size container-to-list container-empty-p
                  map-container do-container))
    (is (stringp (documentation name 'function)) "~A" name))
  (is (stringp (documentation 'not-a-container 'type))))
```

The first uses `flatten` from Topic 1: it turns the expansion into a flat
list of symbols, so `member` can look for `container-to-list` anywhere in it.
Quote the form: you want to expand it, not run it.

### Watch it fail the strange way

`C-c C-c` each test, in order. The compiler complains while it compiles them:
*return for unknown block: NIL*, and *There is no function named DECLARE*.
Run the suite:

```
The function DS-ALGO/TESTS::X is undefined.
```

Pause here and work out why the error is about a function named `X`. What
function is being called?

<details><summary>Why</summary>

`do-container` doesn't exist yet, so when the compiler meets `(do-container
(x q) (push x seen))` it assumes a call to an ordinary function. An ordinary
call evaluates its arguments first, and the first argument is the form `(x
q)`, which is a call to a function named `X`. The same misreading explains the
other two messages: `(return x)` has no block around it, and `(declare ...)` in
argument position isn't a declaration. Macros change how code is read, and
code compiled before the macro existed was read as something else.
</details>

### Then implement

Write `do-container` with `defmacro`. The lambda list is `((var container
&optional result) &body body)`, destructuring the first argument. The target
expansion, for `(do-container (x s) (print x))`, is:

```lisp
(dolist (x (container-to-list s) nil)
  (print x))
```

(Your result form may be absent where this has `nil`; either is fine.) Give
the macro a docstring that says what the loop returns, that the container is
evaluated once, that the items are a snapshot, and that it signals
`not-a-container` before the body runs.

Three questions, with answers worth knowing:

- *Does it need a `gensym`?* No. The only variable the macro introduces is
  `var`, and the caller chose that name. A `gensym` guards the macro's own
  temporaries (Topic 14's `tmp`), and this macro has none; `dolist` makes its
  own hidden ones.
- *Is the container evaluated once?* Yes, because it's written once in the
  template, as an argument to `container-to-list`, and `dolist` evaluates its
  list form once.
- *Why does `(return x)` work?* It doesn't need your help: `dolist` supplies the
  block.

Now run the suite. **It still fails.** Same error:

```
The function DS-ALGO/TESTS::X is undefined.
```

The macro exists, but the tests in your image were *compiled before it did*
and still contain the misread call. Recompile them: `C-c C-k` in the test
file (or `C-c C-c` each test) and rerun. Green. And that is a situation `make
test` can never hide from you: it loads `src/protocol.lisp` completely before
it reads one line of the tests, which is the same rule as Topic 0's ASDF file
order, applied to macros. Macros must be defined before any code that uses
them is compiled; when you add one in a live image, recompile its users.

### See the expansion

In the REPL:

```lisp
(macroexpand-1 '(do-container (x s) (print x)))
;; => (DOLIST (X (CONTAINER-TO-LIST S) NIL) (PRINT X))
;;    T
```

`macroexpand-1` expands once. `macroexpand` keeps going until the head isn't
a macro, which here means through SBCL's own `dolist`:

```lisp
(macroexpand '(do-container (x s) (print x)))
;; => (BLOCK NIL
;;      (LET ((#:LIST118 (SB-KERNEL:THE* ... (CONTAINER-TO-LIST S))))
;;        (TAGBODY
;;         #:START119
;;          (UNLESS (ENDP #:LIST118)
;;            (LET ((X (CAR #:LIST118)))
;;              (DECLARE (IGNORABLE X))
;;              (SETQ #:LIST118 (CDR #:LIST118))
;;              (TAGBODY (PRINT X)))
;;            (GO #:START119)))))
;;    T
```

The details of that second expansion belong to SBCL and vary by version
(the numbers on `#:LIST118` change every time), but you can read in it where
the `NIL` block, the once-only evaluation of the list, and the hidden
`gensym` variables come from. In Emacs, put the cursor on a `(do-container
...)` form in one of your tests and press `C-c M-e`: the call is replaced
by `(DOLIST ...)`. Press `C-c M-e` again on that `dolist` to go one level
deeper, and `q` to collapse it. This is your debugging tool for any macro you
write.

**Checkpoint:** the whole suite is green, and you've seen the failure mode of a
macro that arrives after its callers.

---

## Part 6: Look inside the protocol (SLIME tip)

A generic function is an object you can examine and change while the program
runs. Do all of these in the REPL (in package `DS-ALGO/TESTS`); none changes a
file.

### 1. `describe` and `M-.`

```lisp
(describe #'container-size)
```

(Note `#'`: you're describing the function object.) The output lists the
lambda list, your docstring, the method combination (`STANDARD`), and every
method, one per specialized class:

```
#<STANDARD-GENERIC-FUNCTION DS-ALGO:CONTAINER-SIZE (11)>
  [generic-function]

Lambda-list: (CONTAINER)
Derived type: (FUNCTION (T) *)
Documentation:
  The number of items in CONTAINER, a non-negative integer.
  ...
Method-combination: STANDARD
Methods:
  (CONTAINER-SIZE (PROTOCOL-COUNTDOWN))
  (CONTAINER-SIZE (BST))
  (CONTAINER-SIZE (LINKED-LIST))
  (CONTAINER-SIZE (TRIE))
  ...
  (CONTAINER-SIZE (SEQUENCE))
  (CONTAINER-SIZE (T))
```

Notice `PROTOCOL-COUNTDOWN`: the method you wrote in the *test* file is part of
the same generic function. A protocol is open: methods can come from any file
that is loaded. The order of the methods in the list is not the order of
precedence; it's just the order SBCL keeps them in.

In the test or the source, put the cursor on `container-size` and press `M-.`.
SLIME lists the `defgeneric` and every `defmethod`, across files. Pick one with
`RET`; `M-,` takes you back. This is how you answer "where does this call
end up?" for any generic function in a project you don't know.

### 2. Two kinds of "this isn't a container"

Make a generic function that has a method for sequences only and no fallback:

```lisp
(defgeneric demo-size (c)
  (:documentation "Scratch: no fallback method."))

(defmethod demo-size ((s sequence)) (length s))
```

Compare how the two fail:

```lisp
(handler-case (demo-size (make-union-find 3))
  (error (e) (type-of e)))
;; => SB-PCL::NO-APPLICABLE-METHOD-ERROR

(handler-case (container-size (make-union-find 3))
  (error (e) (type-of e)))
;; => NOT-A-CONTAINER
```

Then call `(demo-size 42)` bare. The debugger's first line reads:

```
There is no applicable method for the generic function
  #<STANDARD-GENERIC-FUNCTION DS-ALGO/TESTS::DEMO-SIZE (1)>
when called with arguments
  (42).
```

The message names the generic function and the arguments, which is exactly the
information you want when *you* are the programmer reading it. Press `a`. Now
`(container-size 42)`: the message is about the object and the class of
things you passed, and the condition type is yours to handle. When the caller is
another program rather than a person, a condition type of your own is the
better interface. Clean up with `(fmakunbound 'demo-size)`.

### 3. Take the fallback away

You can remove a method from the live generic function and see what the
system does without it:

```lisp
(defparameter *fallback*
  (find-method #'container-size '() (list (find-class t))))

(remove-method #'container-size *fallback*)
(container-size 42)
```

Now the first line is `There is no applicable method for the generic
function #<STANDARD-GENERIC-FUNCTION DS-ALGO:CONTAINER-SIZE (10)> when called
with arguments (42)`, the same shape as the demo. In the backtrace, find the
frame for `CONTAINER-SIZE` and its argument. `a` to abort, then put the method
back and check:

```lisp
(add-method #'container-size *fallback*)
(container-size 42)         ; => a NOT-A-CONTAINER error again
```

(`C-c C-c` on the `defmethod` in `src/protocol.lisp` would restore it too.)

A trap lives here. Delete a `defmethod` from a file, recompile the file, and
**the method is still in the image**: reloading a file adds and redefines
methods but never removes the ones that vanished from the text. Your tests
would pass in the REPL against a method that no longer exists in the source.
`make test`, which starts fresh, is the only judge.

### 4. Trace the protocol

Trace the generic function and run a `do-container` loop over a stack:

```lisp
(let ((s (make-stack)))
  (stack-push 1 s)
  (stack-push 2 s)
  (trace container-to-list)
  (do-container (x s) (print x))
  (untrace))
```

```
  0: (DS-ALGO:CONTAINER-TO-LIST #S(DS-ALGO:STACK :ITEMS (2 1)))
  0: CONTAINER-TO-LIST returned (2 1)
2 
1 
```

One call, then the loop. That's the snapshot design visible: the protocol is
consulted once, up front.

**Checkpoint:** you've seen the method list of a generic function, both failure
modes, and a method removed and restored from a running image.

---

## Part 7: Prove it from files, then commit

```sh
make test
```

It must pass in a fresh image. Also force a full rebuild and watch for
warnings. In SLIME that's `(asdf:load-system :ds-algo/tests :force t)`. Your
two new files must add none. (The reference solutions for the earlier topics
already print one `STYLE-WARNING`, about `FOR-EACH-SEARCHER` being redefined
as a macro in the Topic 15 tests; it appears with or without this topic.)

Check `ds-algo.asd` once more: `protocol` is the last component of each
system. Then commit: one commit for the topic.

You've now written 16 topics' worth of data structures, and this last file is
only a protocol: it contains no algorithm at all, and every container in the
project answers it.

## Going further

- **CL hash tables as containers.** Add `container-size` and
  `container-to-list` methods for `hash-table`, a built-in class: `hash-table-count`,
  and `loop ... being the hash-keys of table using (hash-value v)` to collect
  `(key . value)` conses. It's the same `(key . value)` shape as your
  `hashmap`. Then write a test: `protocol-non-containers-signal` lists
  `(make-hash-table)`, so what must happen to it?
- **Graphs and union-find.** What are the items of a `graph`? Vertices? Edges?
  Of a `union-find`? Pick, document the choice in the `defgeneric`, and
  implement it. A protocol is also a place where you have to decide what
  things *are*.
- **Destructuring in `do-container`.** `(do-container ((k . v) tree) ...)`
  doesn't work because `dolist` can't destructure; the compiler says *(K . V)
  is not a symbol and cannot be used as a local variable*. Make the macro
  accept a destructuring pattern with `destructuring-bind` (be careful about
  `declare` in the body, and the block named `NIL`).
- **Lists have the O(n) problem too.** `(container-empty-p very-long-list)`
  calls `length`. Add a method on `list` that uses `null`, and say what happens
  for `NIL`: which of your methods runs now, and does the answer change?
- **More derived operations.** `container-count-if`, `container-find`,
  `container-reduce`, `container-sort` (returns a sorted fresh list). Each is
  one or two lines on top of `container-to-list`, and works on every container
  at once.
- **Avoid the list.** `container-to-list` builds a whole list even when a loop
  exits early, and for a heap it sorts everything. Add a generic
  `container-do (fn container)` that calls `fn` on each item without
  materializing a list, with an efficient method for a few containers and a
  default that uses `container-to-list`. Then rebuild `do-container` on it
  with a `block` and `return-from` so `(return)` still works. What does that
  do to the snapshot guarantee?
- **A real sequence.** SBCL lets a class *be* a sequence, so `length`, `elt`,
  `map`, `find` and `reduce` work on it. The generic functions are in the
  `sb-sequence` package (`sb-sequence:length`, `sb-sequence:elt`, among
  others). Make a small `stack` subclass of `sequence` and `standard-object`
  and try `(map 'list #'1+ s)`. Compare that with what you wrote here.
- **A restart.** Give `not-a-container` a `use-value` restart (Topic 7) so a
  caller can supply a substitute container. When would that be a good idea
  and when would it hide a bug?
- **Print them.** A `print-object` method written on the protocol (`#<STACK 3
  items>`) would work for every container from one definition. What would
  happen to the way the debugger shows `#S(STACK ...)`?

## Definition of done

- [ ] `container-size`, `container-to-list`, `container-empty-p`,
      `map-container`, `do-container`, `not-a-container` and
      `not-a-container-object` are exported, documented (generics via
      `:documentation`) and tested.
- [ ] `not-a-container` is a subclass of `error` with a `:report`, a reader,
      and a docstring.
- [ ] There is a method pair for every container (stack, queue, dynarray,
      linked-list, hashmap, heap, bst, trie) and for `sequence`; none of them
      calls anything that isn't exported from `DS-ALGO`.
- [ ] `avl-tree`, `singly-linked-list` and `doubly-linked-list` have no
      methods of their own, and a test says so.
- [ ] Tests cover every container filled and empty, the order of the items,
      freshness, `NIL`, non-containers, and `do-container`'s result, early
      return, single evaluation and snapshot.
- [ ] You've seen the macro-defined-after-its-callers failure, and can say why
      `make test` doesn't have it.
- [ ] No `symbol` method on `container-size` is left in your image or in any
      file.
- [ ] `protocol` and `protocol-tests` are the last components in
      `ds-algo.asd`.
- [ ] `make test` passes, and a forced rebuild adds no new warnings.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

```lisp
   ;; iteration protocol
   #:container-size
   #:container-to-list
   #:container-empty-p
   #:map-container
   #:do-container
   #:not-a-container
   #:not-a-container-object
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In the `ds-algo` system, after `"strings"`:

```lisp
               (:file "protocol")
```

In `ds-algo/tests`, after `"strings-tests"`:

```lisp
               (:file "protocol-tests")
```
</details>

<details><summary><code>src/protocol.lisp</code></summary>

```lisp
;;;; protocol.lisp --- one set of generic functions over every container
;;;;
;;;; The protocol: a container answers two questions, CONTAINER-SIZE and
;;;; CONTAINER-TO-LIST. Everything else (CONTAINER-EMPTY-P, MAP-CONTAINER,
;;;; DO-CONTAINER) is built on those two.
;;;;
;;;; This file calls only exported functions of the other files, never their
;;;; internals, so a container can change how it stores its items without
;;;; touching the protocol.
;;;;
;;;; What CONTAINER-TO-LIST returns, by kind of container:
;;;;
;;;;   stack, queue, dynarray, linked lists   top / front / index / front first
;;;;   hashmap                                (key . value) conses, no set order
;;;;   heap                                   pop order
;;;;   bst, avl-tree                          (key . value) conses, in key order
;;;;   trie                                   words, sorted with STRING<
;;;;   any CL sequence (list, vector, string) elements, first to last

(in-package :ds-algo)

;;; Condition

(define-condition not-a-container (error)
  ((object :initarg :object :reader not-a-container-object
           :documentation "The object that is not a container."))
  (:report (lambda (condition stream)
             (let ((object (not-a-container-object condition)))
               (format stream "~S is not a container: no container method ~
                               applies to the class ~S."
                       object (class-name (class-of object))))))
  (:documentation "Signaled when a container function is given an object that
is not a container."))

;;; The two functions every container must implement

(defgeneric container-size (container)
  (:documentation "The number of items in CONTAINER, a non-negative integer.
Signals NOT-A-CONTAINER if CONTAINER is not a container. With
CONTAINER-TO-LIST, this is all a new kind of container has to implement."))

(defgeneric container-to-list (container)
  (:documentation "A fresh list of the items of CONTAINER, in the order that
is natural for it: a stack top first, a queue front first, and so on. Changing
the list never changes CONTAINER. Signals NOT-A-CONTAINER if CONTAINER is not
a container."))

;;; Everything that is not a container

(defmethod container-size ((object t))
  (error 'not-a-container :object object))

(defmethod container-to-list ((object t))
  (error 'not-a-container :object object))

;;; Built-in sequences: lists (and so NIL), vectors, strings

(defmethod container-size ((seq sequence))
  (length seq))

(defmethod container-to-list ((seq sequence))
  (map 'list #'identity seq))

;;; Structures

(defmethod container-size ((s stack))
  (stack-size s))

(defmethod container-to-list ((s stack))
  (stack-to-list s))

(defmethod container-size ((q queue))
  (queue-size q))

(defmethod container-to-list ((q queue))
  (queue-to-list q))

(defmethod container-size ((da dynarray))
  (dynarray-length da))

(defmethod container-to-list ((da dynarray))
  (dynarray-to-list da))

(defmethod container-size ((h heap))
  (heap-size h))

(defmethod container-to-list ((h heap))
  (heap-to-list h))

(defmethod container-size ((map hashmap))
  (hashmap-count map))

(defmethod container-to-list ((map hashmap))
  (hashmap-to-alist map))

(defmethod container-size ((trie trie))
  (trie-size trie))

(defmethod container-to-list ((trie trie))
  (trie-words trie))

;;; Classes. One method on each abstract or base class covers its subclasses.

(defmethod container-size ((ll linked-list))
  (ll-length ll))

(defmethod container-to-list ((ll linked-list))
  (ll-to-list ll))

(defmethod container-size ((tree bst))
  (tree-size tree))

(defmethod container-to-list ((tree bst))
  (tree-to-alist tree))

;;; Derived operations, written once

(defgeneric container-empty-p (container)
  (:documentation "True if CONTAINER holds no items. The default method asks
CONTAINER-SIZE, so it works for every container; a container whose size is
slow to compute can add a faster method. Signals NOT-A-CONTAINER if CONTAINER
is not a container."))

(defmethod container-empty-p ((container t))
  (zerop (container-size container)))

(defmethod container-empty-p ((s stack))
  (stack-empty-p s))

(defgeneric map-container (fn container)
  (:documentation "Call FN on each item of CONTAINER, in the order of
CONTAINER-TO-LIST, and return a fresh list of the results. Signals
NOT-A-CONTAINER if CONTAINER is not a container."))

(defmethod map-container (fn (container t))
  (mapcar fn (container-to-list container)))

(defmacro do-container ((var container &optional result) &body body)
  "Run BODY with VAR bound to each item of CONTAINER, in the order of
CONTAINER-TO-LIST, then return the value of RESULT (NIL if omitted), like
DOLIST. CONTAINER is evaluated once. The items are a snapshot: changing the
container inside BODY does not change which items are visited. A block named
NIL surrounds the loop, so (RETURN value) leaves early. Signals
NOT-A-CONTAINER, before BODY runs, if CONTAINER is not a container."
  `(dolist (,var (container-to-list ,container) ,result)
     ,@body))
```

Notes:

- `container-to-list` for a `sequence` is `(map 'list #'identity seq)`. It
  works for lists, vectors and strings, always conses a new list, and respects
  fill pointers. `coerce` would return a list argument itself.
- The methods are written once for `linked-list` and `bst`; the subclasses
  inherit them. `container-empty-p` has two methods, the default on `t` and
  the O(1) one for `stack`.
- The method on `t` for `container-size` and `container-to-list` is the only
  place `not-a-container` is signaled. `container-empty-p` and
  `map-container` reach it through those two.
- `do-container` is a template over `dolist`. It has no `gensym` because it
  introduces no variable of its own.
</details>

<details><summary><code>tests/protocol-tests.lisp</code></summary>

```lisp
;;;; protocol-tests.lisp --- tests for the container protocol

(in-package :ds-algo/tests)

(def-suite protocol-suite :in all-tests
  :description "Iteration protocol tests.")
(in-suite protocol-suite)

;;; The condition and the fallback method

(test protocol-not-a-container-is-an-error
  (is (subtypep 'not-a-container 'error)))

(test protocol-non-containers-signal
  (dolist (thing (list 42 3.5 #\a :keyword 'symbol t #'car
                       (make-hash-table) (make-union-find 3) (make-graph)))
    (signals not-a-container (container-size thing))
    (signals not-a-container (container-to-list thing))))

(test protocol-not-a-container-carries-the-object
  (let ((c (handler-case (container-size 42)
             (not-a-container (condition) condition))))
    (is (typep c 'not-a-container))
    (is (eql 42 (not-a-container-object c)))
    (is (search "42" (princ-to-string c)))
    (is (search "not a container" (princ-to-string c)))))

;;; Built-in sequences, and NIL

(test protocol-nil-is-the-empty-list
  (is (typep nil 'sequence))
  (is (= 0 (container-size nil)))
  (is (null (container-to-list nil))))

(test protocol-sequences
  (is (= 3 (container-size '(a b c))))
  (is (equal '(a b c) (container-to-list '(a b c))))
  (is (= 3 (container-size #(1 2 3))))
  (is (equal '(1 2 3) (container-to-list #(1 2 3))))
  (is (= 2 (container-size "hi")))
  (is (equal '(#\h #\i) (container-to-list "hi")))
  ;; The fill pointer decides what is in a vector.
  (let ((v (make-array 5 :fill-pointer 2 :initial-element 0)))
    (is (= 2 (container-size v)))
    (is (equal '(0 0) (container-to-list v)))))

(test protocol-to-list-copies-a-list
  (let* ((original (list 1 2 3))
         (copy (container-to-list original)))
    (is (equal original copy))
    (is (not (eq original copy)))))

(test protocol-nil-matches-the-sequence-method-and-the-fallback
  ;; Two methods apply to NIL; the more specific one (SEQUENCE) runs first,
  ;; so the fallback on T never gets to signal.
  (is (= 2 (length (compute-applicable-methods #'container-size (list nil)))))
  (is (= 1 (length (compute-applicable-methods #'container-size
                                               (list (make-union-find 3)))))))

;;; Every kind of container, filled and empty

(defun protocol-samples (&key (filled t))
  "Return one entry per kind of container: (NAME CONTAINER EXPECTED NORMALIZE).
EXPECTED is what CONTAINER-TO-LIST should return, after NORMALIZE is applied to
it (a hashmap has no set order). With FILLED false every container is empty
and every EXPECTED is NIL."
  (labels ((items (list) (if filled list '()))
           (entry (name container expected &optional (normalize #'identity))
             (list name container expected normalize))
           (fill-tree (class)
             (let ((tree (make-instance class)))
               (dolist (pair (items '((2 . :two) (1 . :one) (3 . :three))) tree)
                 (tree-insert (car pair) (cdr pair) tree)))))
    (list
     (entry :list (copy-list (items '(1 2 3))) (items '(1 2 3)))
     (entry :vector (coerce (items '(1 2 3)) 'vector) (items '(1 2 3)))
     (entry :string (if filled (copy-seq "abc") (make-string 0))
            (items '(#\a #\b #\c)))
     (entry :stack
            (let ((s (make-stack)))
              (dolist (x (items '(1 2 3)) s) (stack-push x s)))
            (items '(3 2 1)))
     (entry :queue
            (let ((q (make-queue)))
              (dolist (x (items '(1 2 3)) q) (enqueue x q)))
            (items '(1 2 3)))
     (entry :dynarray
            (let ((da (make-dynarray)))
              (dolist (x (items '(1 2 3)) da) (dynarray-push x da)))
            (items '(1 2 3)))
     (entry :singly-linked-list
            (let ((ll (make-instance 'singly-linked-list)))
              (dolist (x (items '(1 2 3)) ll) (ll-push-back x ll)))
            (items '(1 2 3)))
     (entry :doubly-linked-list
            (let ((ll (make-instance 'doubly-linked-list)))
              (dolist (x (items '(1 2 3)) ll) (ll-push-front x ll)))
            (items '(3 2 1)))
     (entry :hashmap
            (let ((map (make-hashmap)))
              (dolist (pair (items '((:a . 1) (:b . 2) (:c . 3))) map)
                (setf (hashmap-get (car pair) map) (cdr pair))))
            (items '((:a . 1) (:b . 2) (:c . 3)))
            (lambda (alist) (sort (copy-list alist) #'< :key #'cdr)))
     (entry :heap
            (let ((h (make-heap)))
              (dolist (x (items '(3 1 2)) h) (heap-insert x h)))
            (items '(1 2 3)))
     (entry :bst (fill-tree 'bst)
            (items '((1 . :one) (2 . :two) (3 . :three))))
     (entry :avl-tree (fill-tree 'avl-tree)
            (items '((1 . :one) (2 . :two) (3 . :three))))
     (entry :trie
            (let ((trie (make-trie)))
              (dolist (w (items '("cat" "do" "car")) trie)
                (trie-insert w trie)))
            (items '("car" "cat" "do"))))))

(test protocol-items-come-out-in-the-documented-order
  (dolist (entry (protocol-samples))
    (destructuring-bind (name container expected normalize) entry
      (let ((items (container-to-list container)))
        (is (equal expected (funcall normalize items))
            "~A: expected ~S, got ~S" name expected items)))))

(test protocol-size-is-the-length-of-the-list
  (dolist (filled '(t nil))
    (dolist (entry (protocol-samples :filled filled))
      (destructuring-bind (name container expected normalize) entry
        (declare (ignore normalize))
        (is (= (length expected) (container-size container))
            "~A (filled ~A): size ~S, expected ~S"
            name filled (container-size container) (length expected))))))

(test protocol-empty-containers
  (dolist (entry (protocol-samples :filled nil))
    (destructuring-bind (name container expected normalize) entry
      (declare (ignore expected normalize))
      (is (= 0 (container-size container)) "~A" name)
      (is (null (container-to-list container)) "~A" name))))

(test protocol-to-list-is-fresh
  (dolist (entry (protocol-samples))
    (destructuring-bind (name container expected normalize) entry
      (let ((items (container-to-list container)))
        (setf (first items) :changed)
        (is (equal expected (funcall normalize (container-to-list container)))
            "~A: changing the list changed the container" name)))))

(test protocol-to-list-does-not-consume-the-container
  (dolist (entry (protocol-samples))
    (destructuring-bind (name container expected normalize) entry
      (declare (ignore expected normalize))
      (let ((size (container-size container)))
        (container-to-list container)
        (container-to-list container)
        (is (= size (container-size container)) "~A" name)))))

(test protocol-one-method-covers-every-subclass
  ;; AVL-TREE and the two linked lists have no methods of their own.
  (dolist (name '(avl-tree singly-linked-list doubly-linked-list))
    (dolist (generic (list #'container-size #'container-to-list))
      (is (null (find-method generic '() (list (find-class name)) nil))
          "~A has its own method for ~A" name generic))))

;;; The derived operations

(test protocol-empty-p
  (dolist (entry (protocol-samples :filled nil))
    (is (eq t (container-empty-p (second entry))) "~A" (first entry)))
  (dolist (entry (protocol-samples))
    (is (eq nil (container-empty-p (second entry))) "~A" (first entry))))

(test protocol-non-containers-are-not-empty-or-mappable
  (signals not-a-container (container-empty-p 42))
  (signals not-a-container (map-container #'identity 42))
  (signals not-a-container (map-container #'identity (make-union-find 3))))

(test protocol-map-container
  (let ((s (make-stack)))
    (dolist (x '(1 2 3)) (stack-push x s))
    (is (equal '(4 3 2) (map-container #'1+ s))))
  (is (equal '(97 98) (map-container #'char-code "ab")))
  (is (null (map-container #'1+ nil)))
  (is (null (map-container #'1+ (make-queue))))
  (dolist (entry (protocol-samples))
    (destructuring-bind (name container expected normalize) entry
      (is (equal expected (funcall normalize (map-container #'identity container)))
          "~A" name))))

(test protocol-map-container-leaves-the-container-alone
  (let ((q (make-queue)))
    (dolist (x '(1 2 3)) (enqueue x q))
    (map-container #'1+ q)
    (is (equal '(1 2 3) (queue-to-list q)))))

;;; A new kind of container needs only two methods

(defclass protocol-countdown ()
  ((from :initarg :from :reader protocol-countdown-from))
  (:documentation "Test container: the integers FROM down to 1."))

(defmethod container-size ((c protocol-countdown))
  (protocol-countdown-from c))

(defmethod container-to-list ((c protocol-countdown))
  (loop for i from (protocol-countdown-from c) above 0 collect i))

(test protocol-a-new-container-gets-the-rest-for-free
  (let ((c (make-instance 'protocol-countdown :from 3))
        (empty (make-instance 'protocol-countdown :from 0)))
    (is (not (container-empty-p c)))
    (is (container-empty-p empty))
    (is (equal '(30 20 10) (map-container (lambda (x) (* 10 x)) c)))))

;;; do-container

(test protocol-do-container-visits-in-protocol-order
  (let ((q (make-queue))
        (seen '()))
    (dolist (x '(1 2 3)) (enqueue x q))
    (do-container (x q) (push x seen))
    (is (equal '(3 2 1) seen)))
  (let ((s (make-stack))
        (seen '()))
    (dolist (x '(1 2 3)) (stack-push x s))
    (do-container (x s) (push x seen))
    (is (equal '(1 2 3) seen))))

(test protocol-do-container-results
  (let ((total 0))
    (is (= 6 (do-container (x '(1 2 3) total) (incf total x)))))
  (is (null (do-container (x '(1 2)) x)))
  ;; An empty container never runs the body, but still returns the result.
  (is (eq :done (do-container (x nil :done)
                  (error "no items")))))

(test protocol-do-container-can-return-early
  (is (eql 2 (do-container (x '(1 2 3))
               (when (evenp x) (return x))))))

(test protocol-do-container-allows-declarations
  (let ((n 0))
    (do-container (x '(1 2 3))
      (declare (ignorable x))
      (incf n))
    (is (= 3 n))))

(test protocol-do-container-evaluates-the-container-once
  (let ((evaluations 0)
        (visits 0))
    (do-container (x (progn (incf evaluations) '(1 2 3)))
      (declare (ignorable x))
      (incf visits))
    (is (= 1 evaluations))
    (is (= 3 visits))))

(test protocol-do-container-iterates-over-a-snapshot
  (let ((s (make-stack))
        (visits 0))
    (stack-push 1 s)
    (stack-push 2 s)
    (do-container (x s)
      (stack-push x s)
      (incf visits))
    (is (= 2 visits))
    (is (= 4 (container-size s)))))

(test protocol-do-container-rejects-non-containers
  (signals not-a-container (do-container (x 42) (error "never reached")))
  (signals not-a-container (do-container (x (make-union-find 3)) x)))

(test protocol-do-container-works-on-a-new-container
  (let ((sum 0))
    (do-container (x (make-instance 'protocol-countdown :from 3))
      (incf sum x))
    (is (= 6 sum))))

(test protocol-do-container-expands-into-the-protocol
  (is (member 'container-to-list
              (flatten (macroexpand-1 '(do-container (x c) (print x)))))))

(test protocol-everything-is-documented
  (dolist (name '(container-size container-to-list container-empty-p
                  map-container do-container))
    (is (stringp (documentation name 'function)) "~A" name))
  (is (stringp (documentation 'not-a-container 'type))))
```
</details>

## Where to go next

That's the whole curriculum: build and debug (0); recursion and lists (1);
stacks, queues and growable arrays (2, 3); sorting and searching (4, 5);
linked lists and trees with CLOS (6, 9); hash tables and conditions with
restarts (7); heaps (8); tries (10); union-find and the profiler (11); graphs
(12); shortest paths and a second package (13); macros and dynamic programming
(14); string search and type declarations (15); and, here, a protocol over all
of it. You've done them test first, with a debugger you can drive, and `make
test` green.

Where you take Lisp from here is up to you. Some good next steps:

**Read.**

- *Practical Common Lisp* by Peter Seibel, free at
  <http://www.gigamonkeys.com/book/>. The chapters on conditions and
  restarts, CLOS, and macros are the natural next step after Topics 6, 7 and
  14, and the later chapters build whole programs.
- The *Common Lisp HyperSpec* (CLHS), the language standard in hypertext. You
  have a local copy if you ran `make hyperspec`, and `C-c C-d h` opens it. Read
  the *Concepts* sections of chapters like Conditions and Objects, not just the
  pages for single functions.
- The *Common Lisp Cookbook*, <https://lispcookbook.github.io/cl-cookbook/>:
  short, practical answers to "how do I do X in Lisp", from files and
  threads to scripting and building executables.
- *On Lisp* by Paul Graham, free at <https://www.paulgraham.com/onlisp.html>,
  for macros taken seriously, and *The Art of the Metaobject Protocol* by
  Kiczales, des Rivieres and Bobrow, for what `sb-mop` in this lesson is the
  surface of.

**Use libraries.** Quicklisp, which you already use for FiveAM, has thousands
of systems. `(ql:quickload :alexandria)` for the most common utility library
(it has a `flatten` of its own, which is a good reason to import with
`:local-nicknames` from Topic 13 rather than `:use`); `iterate` for an
alternative to `loop`; `cl-ppcre` for regular expressions; `bordeaux-threads`
for threads; `fset` for immutable collections; `trivia` for pattern matching;
`local-time` for dates. Browse with `(ql:system-apropos "json")`, and read a
library's source with `M-.`: your `C-c C-d` and `M-.` skills apply to code you
didn't write. Compare their containers with yours: the interesting question
is always what the *interface* is.

**Try another implementation.** Everything here ran on SBCL. Clozure CL,
ECL and ABCL (Common Lisp on the JVM) are free; LispWorks and Allegro CL have
free personal or trial editions. Port the project: load `ds-algo` and run the
tests. The library code uses only standard Common Lisp, plus the package-local
nicknames from Topic 13, which several implementations support. The tests
call `sb-ext:seed-random-state` for repeatable random data, and a few of the
lessons use SBCL's profiler and `sb-mop`, so expect to adjust those. Each
difference you find tells you where the standard ends and an implementation
begins.

**Build something.** Pick a data structure you didn't write (a skip list, a
red-black tree, a B-tree, an LRU cache) and add it with the same loop: tests
first, then the code, then `make test`, then a `container-size` and a
`container-to-list` method. Or take a problem you care about and write a
small command-line program; `uiop:command-line-arguments` reads arguments,
and `sb-ext:save-lisp-and-die` with `:executable t` writes a standalone
program.

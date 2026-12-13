# Topic 6: Linked lists, with CLOS

Lisp's own lists are linked lists, but you can't see the links, and you
can't give a list a tail pointer or a length. In this topic you build the
textbook versions, singly and doubly linked, as **CLOS** classes. The data
structure is the vehicle; the real subject is Lisp's object system:
classes, generic functions, methods, inheritance, and how to print your
own objects.

Read the [introduction](introduction.md) first if you haven't. This lesson
doesn't call code from earlier topics, except that you'll use the
`list-empty` condition in the style of Topic 2's `stack-empty`.

## Goals

By the end you will be able to:

- Define classes with `defclass`: slots, `:initarg`, `:initform`,
  `:accessor`, `:reader`, and subclasses.
- Create objects with `make-instance` and read and write their slots.
- Define generic functions with `defgeneric` and methods with
  `defmethod`, and explain how a call chooses a method.
- Put shared behavior on a base class and specialized behavior on
  subclasses, and say why that works.
- Use a `:before` method to run a check once for several classes.
- Give your objects a readable printed form with `print-object` and
  `print-unreadable-object`.
- Redefine a class while instances of it exist, and see what happens.
- Keep a pointer structure consistent when you add, remove and reverse
  nodes, including the empty and one-element cases.

## What you'll build

Two classes with a common abstract parent. The constructor is plain
`make-instance` (there are no `make-...` functions this time).

| Name | Kind | Notes |
|------|------|-------|
| `linked-list` | class | abstract base class; make instances of a subclass |
| `singly-linked-list` | class | each node knows only its successor |
| `doubly-linked-list` | class | each node knows its successor and predecessor |
| `list-empty` | condition (an `error`) | reader `list-empty-list` returns the empty list |
| `(ll-push-front item ll)` | generic function | returns `item` |
| `(ll-push-back item ll)` | generic function | returns `item` |
| `(ll-pop-front ll)` | generic function | signals `list-empty` if empty |
| `(ll-pop-back ll)` | generic function | signals `list-empty` if empty |
| `(ll-length ll)` | generic function | number of items |
| `(ll-to-list ll)` | generic function | fresh Lisp list, front to back |
| `(ll-find item ll &key (test #'eql))` | generic function | the stored element and `T`, or `NIL` and `NIL` |
| `(ll-remove item ll &key (test #'eql))` | generic function | removes the first match; `T` if one was removed |
| `(ll-reverse ll)` | generic function | destructive; returns `ll` |

`ll-find` calls `(funcall test item element)`. It returns the element
*stored in the list* as its first value, which matters with a test like
`equal`: you search with one string and get back the list's own string.
The second value is `T` or `NIL`, so you can find a stored `NIL`.

How the costs differ is part of the point:

| Operation | singly | doubly |
|-----------|--------|--------|
| `ll-push-front`, `ll-push-back`, `ll-pop-front`, `ll-length` | O(1) | O(1) |
| `ll-pop-back` | O(n) (must find the node before the tail) | O(1) |
| `ll-find`, `ll-remove`, `ll-reverse`, `ll-to-list` | O(n) | O(n) |

## Concepts

All of these examples use throwaway classes in `CL-USER`; they're not part
of the project. Type them at the REPL.

### `defclass`

```lisp
(defclass animal ()
  ((name :initarg :name :initform "nameless" :reader animal-name)))

(defclass dog (animal)
  ((tricks :initarg :tricks :initform '() :accessor dog-tricks)))

(defvar *d* (make-instance 'dog :name "Rex"))
(animal-name *d*)               ; => "Rex"
(push :sit (dog-tricks *d*))    ; the accessor is a place, so push works
(dog-tricks *d*)                ; => (:SIT)
(slot-value *d* 'name)          ; => "Rex"  (works, but prefer accessors)
(typep *d* 'animal)             ; => T
```

A slot description is `(name option option ...)`:

- `:initarg :name` lets `make-instance` take `:name`.
- `:initform` is the default when no initarg is given. Without one, the
  slot is *unbound* until you set it.
- `:reader` defines a function that reads the slot; `:accessor` defines
  that and a `setf` for it.

`(dog (animal))` says `dog` is a subclass of `animal`: it has the `name`
slot too, and everything that works on an `animal` works on a `dog`. Two
errors you will meet:

```lisp
(make-instance 'dog :nme "x")
;; error: Invalid initialization argument: :NME in call for class
;; #<STANDARD-CLASS DOG>.   (wording abbreviated)

(defclass blank () ((v :initarg :v)))
(slot-value (make-instance 'blank) 'v)
;; error: The slot V is unbound in the object #<BLANK {...}>.
```

Mistyped initargs are an error, which is helpful. Unbound slots are why
you almost always give a slot an `:initform`.

### Generic functions and methods

In many languages a method belongs to a class. In CLOS a **generic
function** is a function in its own right, and **methods** are separate
pieces of code attached to it, each saying which classes of argument it
handles:

```lisp
(defgeneric speak (a)
  (:documentation "Say something."))

(defmethod speak ((a animal))
  (format nil "~a makes a sound." (animal-name a)))

(speak *d*)                     ; => "Rex makes a sound."
```

`(a animal)` in the lambda list is a **specializer**: this method applies
when `a` is an `animal` or any subclass. When you call `(speak x)`, CLOS
collects the methods whose specializers match the actual arguments and
runs the **most specific** one. With nothing applicable, you get an error:

```lisp
(speak 42)
;; error: There is no applicable method for the generic function
;;   #<STANDARD-GENERIC-FUNCTION SPEAK (1)> when called with arguments (42).
```

Every parameter can be specialized, not just the first, and an
unspecialized parameter matches anything. That's why this course's
signature `(ll-push-front item ll)` works: only `ll` is specialized.

`defgeneric` is where the docstring lives (`:documentation`), so exported
generic functions get theirs there. `C-c C-c` on a `defmethod` replaces
that one method; the others are untouched.

### Inheritance, `call-next-method` and `:before`

A method on a subclass is more specific, so it wins, and it can still use
the one it overrides with `call-next-method`:

```lisp
(defmethod speak ((a dog))
  (format nil "~a barks. (~a)" (animal-name a) (call-next-method)))

(speak *d*)       ; => "Rex barks. (Rex makes a sound.)"
```

A method with a **qualifier** adds code around the main method. A
`:before` method runs first, its return value is ignored, and it can see
the same arguments:

```lisp
(defmethod speak :before ((a animal))
  (format t "[before]~%"))

(speak *d*)
;; prints [before]
;; => "Rex barks. (Rex makes a sound.)"
```

The `:before` method is on `animal`, yet it runs for a `dog`, ahead of the
`dog` method. Remember this; you'll use it to write one check that
protects two classes. (Topic 9 goes deeper: `:after`, `:around`, and the
order everything runs in.)

### `print-object`

Printing an instance gives you something like `#<DOG {1204424823}>`, which
tells you nothing. The function `print-object` is a generic function that
the printer calls, so you customize printing with a method:

```lisp
(defmethod print-object ((a animal) stream)
  (print-unreadable-object (a stream :type t)
    (format stream "~a" (animal-name a))))

*d*               ; => #<DOG Rex>
```

`print-unreadable-object` prints the `#<...>` wrapper, which the Lisp
reader will refuse to read back (that's the "unreadable" part, and it's
honest, since you can't rebuild a list from this). `:type t` writes the
class name first. Whatever you print to `stream` inside goes between. Use
`format` with `stream` as the destination, and `~s` for things you want
printed the way the REPL prints them. In `~:s`, the colon makes `NIL`
print as `()`:

```lisp
(format nil "~s ~:s" nil nil)    ; => "NIL ()"
```

---

## Setup

1. Create `src/linked-list.lisp`:

   ```lisp
   ;;;; linked-list.lisp --- singly and doubly linked lists, in CLOS

   (in-package :ds-algo)
   ```

2. Create `tests/linked-list-tests.lisp`:

   ```lisp
   ;;;; linked-list-tests.lisp --- tests for the linked lists

   (in-package :ds-algo/tests)

   (def-suite linked-list-suite :in all-tests :description "Linked list tests.")
   (in-suite linked-list-suite)
   ```

3. In `ds-algo.asd`, add `(:file "linked-list")` after `"sorting"` in
   `ds-algo`, and `(:file "linked-list-tests")` after `"sorting-tests"` in
   `ds-algo/tests`.
4. Part 1 says which names to export.

---

## Part 1: The classes and the condition

### Design

You'll need these pieces. The names marked *internal* are not exported,
and the tests never use them.

- `linked-list`: the base class, with slots for the **head** node, the
  **tail** node and the **count** of items. Both subclasses add nothing
  of their own, but give each a `:documentation` string.
- Nodes are objects too, in classes of their own (*internal*): `ll-node`
  with a `value` and a `next`, and `dll-node` as a **subclass** of it that
  adds `prev`. A doubly linked list's nodes *are* singly linked nodes plus
  a back pointer.
- `list-empty`, a condition that is a subclass of `error`, with one slot
  holding the list, a reader named `list-empty-list`, and a `:report`.

Call the node slots' accessors something unlikely to collide with later
topics, which also have nodes: `ll-node-value`, `ll-node-next`,
`dll-node-prev`. The head, tail and count accessors can be `ll-head`,
`ll-tail` and `ll-count`, also internal.

**Invariants** you will keep true in every operation, so write them in a
comment at the top of the file:

- `count` is the number of nodes. `head` is the first node, `tail` the
  last, and both are `NIL` exactly when `count` is 0.
- Following `next` from `head` visits every node once and ends at `tail`,
  whose `next` is `NIL`.
- For a doubly linked list, also: `head`'s `prev` is `NIL`, and whenever a
  node's `next` is some node `m`, that `m`'s `prev` is the original node.

Nearly every bug in this topic is an operation that forgets to restore one
of these in a special case: the empty list, the one-element list, or an
end.

### Tests first

Add to `tests/linked-list-tests.lisp`:

```lisp
;;; Every behavior is checked on both classes: they must be interchangeable.
(defparameter *list-classes* '(singly-linked-list doubly-linked-list))

(defun make-ll (class &rest items)
  "A new list of CLASS holding ITEMS, front to back."
  (let ((ll (make-instance class)))
    (dolist (item items ll)
      (ll-push-back item ll))))
```

and three tests:

| Test | Checks |
|------|--------|
| `classes-form-a-hierarchy` | instances of each subclass are `typep` `linked-list`; a singly linked list is not a `doubly-linked-list` |
| `new-lists-are-empty` | for each class, `ll-length` is 0 and `ll-to-list` is `NIL` |
| `list-empty-is-an-error-with-a-report` | `(make-condition 'list-empty :list (make-instance 'singly-linked-list))` is `typep` `error`, and printing it with `princ-to-string` gives a non-empty string |

Export the whole API now, in one edit, under a `;; linked lists`
comment at the end of the `:export` list: `#:linked-list`,
`#:singly-linked-list`, `#:doubly-linked-list`, `#:list-empty`,
`#:list-empty-list`, `#:ll-push-front`, `#:ll-push-back`, `#:ll-pop-front`,
`#:ll-pop-back`, `#:ll-length`, `#:ll-to-list`, `#:ll-find`, `#:ll-remove`
and `#:ll-reverse`. (The test file mentions `ll-push-back` in `make-ll`,
and Topic 0 taught you what happens to a name that is read before it is
exported.) `C-c C-c` the `defpackage`, then the tests. They fail.

### Then implement

1. Write the condition, the node classes and the three list classes.
2. Write `(defgeneric ll-length (ll) ...)` and `(defgeneric ll-to-list
   (ll) ...)` with `:documentation`, and **one method each, on
   `linked-list`**, not on the subclasses. `ll-length` returns the count
   slot. `ll-to-list` walks from the head following `next` and collects
   values (`loop for node = ... then ... while node collect ...`). Both
   subclasses inherit them, and the doubly linked nodes work too because
   `dll-node` *is an* `ll-node`.

Run the three tests. None of them needs a push or a pop, so they should
pass now.

**Checkpoint:** three tests pass, with `make-instance` as the only
constructor.

---

## Part 2: Pushing

Tests first. Two more:

| Test | Checks |
|------|--------|
| `push-front-and-push-back-order-items` | for each class: `(ll-push-front 2 ll)` returns 2; push 1 at the front, 3 and 4 at the back (pushing 3 returns 3); `ll-to-list` is `(1 2 3 4)` and `ll-length` is 4 |
| `ll-to-list-returns-a-fresh-list` | `make-ll` with 1, 2, 3; `setf` the first of the returned list to `:changed`; a second `ll-to-list` is still `(1 2 3)` |

Run them: they fail with *undefined function*, because the generic
functions don't exist yet.

To work on one class at a time, narrow the list at the REPL:

```lisp
(setf *list-classes* '(singly-linked-list))
```

**Implement the singly linked methods first.** Write the `defgeneric`
forms for `ll-push-front` and `ll-push-back`, and a method on
`singly-linked-list` for each. For each operation, think through three
cases before you code it:

- the list is **empty**: head and tail are both `NIL`, and both must
  change;
- the list has **one or more nodes**: only one end changes;
- and in every case, `count` goes up by one and the function returns the
  item.

`ll-push-back` is O(1) *because* the list keeps a tail pointer: this is
the reason for it.

Run the tests with only the singly linked class. When they pass, restore
both classes (re-evaluate the `defparameter`) and run again. The doubly
linked class now fails with *no applicable method for the generic
function LL-PUSH-FRONT*, because the generic function exists but nothing
matches a `doubly-linked-list`. Set `fiveam:*on-error*` to `:debug` to
read that error in the debugger, with the arguments of the failing call in
the backtrace; it's the error you'll see most while learning CLOS. (Press
`a` to abort, and set `*on-error*` back to `nil` afterward.)

**Then the doubly linked methods.** Same operations, but each must also
set `prev` pointers: the new front node's old successor now points back
at it, and so on. Check every case against the invariants. Both classes
should now pass the tests.

Notice what you wrote: the four push methods are four separate method
bodies, because the work differs. The two *shared* methods (`ll-length`,
`ll-to-list`) were written once. Deciding what's shared and what isn't is
most of the design work in an object-oriented program.

**Checkpoint:** both classes pass the push tests.

---

## Part 3: Popping and the empty list

Tests first:

| Test | Checks |
|------|--------|
| `pops-take-from-both-ends` | for each class: with 1, 2, 3, 4, `ll-pop-front` returns 1 and `ll-pop-back` returns 4; the list is then `(2 3)` with length 2 |
| `lists-can-be-drained-and-reused` | pop three items from a 3-item list; the length is 0; one more pop signals `list-empty`; then `ll-push-back :a` and `ll-push-front :b` give `(:b :a)`, and two `ll-pop-back` return `:a` then `:b`, and a third signals `list-empty` |
| `popping-an-empty-list-signals-list-empty` | both pops, on a new list of each class, signal `list-empty`; and handling it with `handler-case` and calling `list-empty-list` on the condition returns the same list (`eq`) |

The "drained and reused" test is the one that catches a pop forgetting to
reset the tail (or head) when the list becomes empty: the next push then
links onto a dead node.

Run them: they fail, again with *undefined function*.

### The check, once

Both pops, on both classes, must signal `list-empty` when the list is
empty. Four methods, four copies of the same `when`: that's what
`:before` is for. Write:

- `defgeneric`s for `ll-pop-front` and `ll-pop-back` (with docs that say
  they signal `list-empty`);
- **two `:before` methods on `linked-list`**, one per generic function,
  that signal `list-empty` (with `:list` the list) when the count is zero.

Because they're on the base class, a `:before` method runs ahead of
whichever primary method the subclass supplies. And because the check
runs *first*, the primary methods can assume the list isn't empty: they
don't need an empty case at all.

### Primary methods

Now write the four primary methods (`singly` front and back, `doubly`
front and back), assuming a non-empty list. Think about the cases:

- the list has **exactly one node**: after the pop it's empty, so head
  *and* tail become `NIL`;
- otherwise one end moves. For the singly linked `ll-pop-back`, the new
  tail is the node whose `next` is the old tail: you have to walk the
  list to find it. That's the O(n) in the table, and the reason doubly
  linked lists exist. For the doubly linked list, the new tail is just
  the old tail's `prev`.

Decrement the count and return the *value* (not the node).

Try it at the REPL: `(ll-pop-front (make-instance 'singly-linked-list))`.
The debugger shows your `:report`, and the restarts are only SLIME's own
ways back to the REPL: an `error` signaled with `error` offers nothing
else. (Topic 7 changes that.) Look at the backtrace: the primary method
never ran; your `:before` method signaled first.

Now try the abstract class:

```lisp
(ll-pop-front (make-instance 'linked-list))
```

That is not your `list-empty`. The base class has the `:before` method but
no primary method, so CLOS reports *no primary method*, before running
anything. That's what "abstract" means here: there's nothing to run, so
it can't be used directly.

**Checkpoint:** all push and pop tests pass for both classes.

---

## Part 4: Find and remove

Tests first:

| Test | Checks |
|------|--------|
| `ll-find-returns-the-element-and-found-p` | on `1 2 3 NIL`: `(ll-find 2 ll)` gives `(2 T)` (use `multiple-value-list`); `9` gives `(NIL NIL)`; `NIL` gives `(NIL T)`; an empty list gives `(NIL NIL)` |
| `ll-find-honors-test` | on `"apple" "pear"`: finding `(copy-seq "pear")` with the default test fails (second value `NIL`); with `:test #'equal` succeeds and the first value is the list's own string, `eq` to the one in `ll-to-list`; and a test of `(lambda (n s) (= n (length s)))` finds `"apple"` when searching for `5` |
| `ll-remove-removes-the-first-match` | on `1 2 3 2 4`: `(ll-remove 2 ll)` returns `T`; the list is `(1 3 2 4)`, length 4; removing 9 returns `NIL` and changes nothing |
| `ll-remove-at-the-ends-and-from-empty` | remove the head, the tail, then push at the back (this fails if removing the tail didn't move `tail`), pop the back, remove the last item, then remove from the empty list gets `NIL`; push at the front still works |
| `ll-remove-honors-test` | on `"a" "b"`: removing `(copy-seq "b")` with the default test returns `NIL`; with `:test #'string=` returns true and leaves `("a")` |

Why `copy-seq`? Two string literals in the same file may be the *same
object*, so `eql` could succeed by accident. A fresh copy is surely not
`eql` to anything in the list.

### Implement

`ll-find` is the same walk for both classes, so it's **one method on
`linked-list`**. The generic function has `&key test` in its lambda list;
each method must accept the same keys, and a method is where the default
goes: `&key (test #'eql)`. Return `(values element t)` as soon as a match
is found, and `(values nil nil)` otherwise (a `loop` with `finally
(return (values ...))` and a `return` inside the body does it).

`ll-remove` differs by class, because unlinking needs the previous node:

- **singly:** walk with two variables, the node and the node before it
  (in a `loop`, a second `for previous = nil then node` clause before the
  `for node = ...` clause gives you the previous one). On a match, link
  the previous node (or the head, if there is none) to the match's `next`.
  If the match was the tail, the tail becomes the previous node.
- **doubly:** the node carries its own `prev`, so no second variable is
  needed. Link `prev` and `next` to each other, each only if it exists,
  and update `head` or `tail` when the removed node was at that end.

Both decrement the count and return `T`; with no match, they return
`NIL` (no change). Only the *first* match is removed.

**Checkpoint:** all tests so far pass, for both classes.

---

## Part 5: Reverse

Tests first:

| Test | Checks |
|------|--------|
| `ll-reverse-reverses-in-place` | for each class, on `1 2 3 4`: the result is `eq` to the list; `ll-to-list` is `(4 3 2 1)`; then `ll-pop-back` gives 1, a new `ll-push-back :end` and `ll-push-front :start` give `(:start 4 3 2 :end)`, popping both ends returns `:end` and `:start`, and reversing again gives `(2 3 4)`. Also: reversing an empty list is fine |
| `one-element-lists` | for each class: reversing a one-element list leaves it alone; popping the back of a one-element list returns the item and leaves length 0; popping the front likewise |

The pushes and pops after the reverse are the real test: they fail if
`head` and `tail` weren't swapped, or (doubly) if the `prev` pointers were
left pointing the old way.

**Implement.** "Destructive" means reuse the nodes: relink them, don't make
new ones.

- **singly:** walk the list once, making each node's `next` point at the
  node you just left. Keep three variables: the previous node, the current
  node, and the next one, which you save *before* you overwrite the
  current's `next`. Finally swap `head` and `tail` (`rotatef`). Return the
  list.
- **doubly:** every node has both pointers, so reversing is swapping each
  node's `next` and `prev`, then swapping `head` and `tail`. The only trap
  is walking: after you swap a node's pointers, `next` no longer points
  where you were going. Save the original `next` first.

**Checkpoint:** all tests pass, for both classes.

---

## Part 6: Print it

Tests first. A printed list should show its class and its contents:

```
#<SINGLY-LINKED-LIST (1 2 3)>
```

In the test package REPL that's all you see; from `CL-USER`, the REPL
adds the package prefix to anything not accessible there (`#<DS-ALGO:
SINGLY-LINKED-LIST (1 2 3)>`), so the test must not depend on which
package is current. Write `print-object-shows-class-and-contents`:
`prin1-to-string` of a singly linked list holding `1 2 3` contains
`"SINGLY-LINKED-LIST (1 2 3)>"` (use `search`), and starts with `#`;
a doubly linked list holding `"a"` and `:b` contains
`"DOUBLY-LINKED-LIST (\"a\" :B)>"`; an empty list contains
`"SINGLY-LINKED-LIST ()>"`.

Then write **one** `print-object` method, on `linked-list`. It uses
`print-unreadable-object` with `:type t`, and prints `ll-to-list` with
`~:s`. One method serves both subclasses.

Check it in the REPL, with `(make-instance 'doubly-linked-list)` and then
with some pushes. Now print an instance of the abstract class too:
`(make-instance 'linked-list)` prints `#<LINKED-LIST ()>`, because the
method is on the base class.

**Checkpoint:** the print test passes, and a list printed at the REPL is
readable at a glance.

---

## Part 7: A stress test

A handful of examples can't cover every sequence of operations. Another
way: run random operations on your list and on a plain Lisp list (the
*model*) in parallel, and compare after each step. Whatever
the model says the list contains, yours must contain. Add:

```lisp
(test random-operations-match-a-plain-list
  ;; Drive a linked list and a CL list with the same random operations
  ;; and compare after every step. This is what catches stale head/tail/
  ;; prev pointers.
  (let ((state (sb-ext:seed-random-state 31)))
    (dolist (class *list-classes*)
      (let ((ll (make-instance class))
            (model '()))
        (dotimes (step 400)
          (let ((x (random 6 state)))
            (ecase (random 6 state)
              (0 (ll-push-front x ll) (push x model))
              (1 (ll-push-back x ll) (setf model (append model (list x))))
              (2 (if model
                     (is (eql (pop model) (ll-pop-front ll)))
                     (signals list-empty (ll-pop-front ll))))
              (3 (if model
                     (is (eql (car (last model)) (ll-pop-back ll)))
                     (signals list-empty (ll-pop-back ll)))
                 (setf model (butlast model)))
              (4 (is (eq (and (member x model) t) (ll-remove x ll)))
                 (setf model (remove x model :count 1)))
              (5 (ll-reverse ll) (setf model (reverse model)))))
          (is (equal model (ll-to-list ll)) "~a step ~a" class step)
          (is (= (length model) (ll-length ll)) "~a step ~a" class step))))))
```

Read it before you run it: `ecase` picks one of six operations; the
comparison after each step catches the first moment your list and the
model disagree, and the failure message names the class and step.

It should pass at once if Parts 1 to 5 are right. Then check that it has
teeth: **break something on purpose.** In your doubly linked `ll-remove`,
leave out the line that updates the tail when the last node is removed.
Which tests fail? Is the stress test among them, and does it fail on an
early step? Put it back. (Do the same with `ll-reverse` skipping the
`head`/`tail` swap.)

**Checkpoint:** you've seen a deliberate bug caught by the stress test,
and the suite is green again.

---

## Part 8: The tools for CLOS

Each of these takes a minute. They're what you'll use for the rest of the
course, whenever there are classes.

1. **`describe`.** At the REPL: `(describe (make-instance
   'singly-linked-list))`. You'll see the class and each slot with its
   value:

   ```
   #<DS-ALGO:SINGLY-LINKED-LIST ()>
     [standard-object]
   Slots with :INSTANCE allocation:
     HEAD                           = NIL
     TAIL                           = NIL
     COUNT                          = 0
   ```

2. **The inspector.** `C-c I`, then enter
   `(let ((ll (make-instance 'doubly-linked-list))) (ll-push-back 1 ll)
   (ll-push-back 2 ll) ll)`. The slots are listed with their values. Move
   to `HEAD` and press `RET` to dive into the first node: its `VALUE`,
   `NEXT` and `PREV`. Follow `NEXT` to the second node, and `PREV` back.
   You're walking the pointers the code is written to maintain. `l` goes
   back, `q` closes.
3. **Find all the methods.** In a test file, `M-.` on `ll-push-front`: a
   generic function has many definitions, and SLIME lists the
   `defgeneric` and each `defmethod`. `C-c C-w a` ("who specializes")
   then entering `singly-linked-list` lists the methods that specialize on
   a class. When you wonder "where does this call end up?", this is how
   you find out.
4. **No applicable method, in the debugger.** `(ll-push-back 1 (list 1))`.
   Read the message: *There is no applicable method for the generic
   function ... when called with arguments (1 (1))*. In the backtrace, the
   arguments of the failing call are right there. Abort with `a`.
5. **Redefine a class under live objects.** This is a CLOS feature with no
   analogue in most languages. Using the `animal` and `dog` from the
   Concepts section (not your project classes):

   ```lisp
   (defclass dog (animal)
     ((tricks :initarg :tricks :initform '() :accessor dog-tricks)
      (age :initarg :age :initform 1 :accessor dog-age)))
   ```

   `C-c C-c` it, then ask the old instance, `*d*`, for `(dog-age *d*)`.
   You get `1`, and `(dog-tricks *d*)` still returns `(:SIT)`. The class
   changed under a live object, and CLOS updated the instance the next
   time it was used, filling the new slot from its `:initform`. This is
   why you can add a slot to a class in a running image and keep going,
   with one caveat: only slots that have an initform (or that you set)
   will have sensible values.

Then clean up: nothing here changed project files.

---

## Part 9: Prove it from files, then commit

```sh
make test
```

It must pass in a fresh image. Check that `*list-classes*` still lists
both classes in the file, then commit: one commit for the topic.

## Going further

- **Constructor arguments.** Let `(make-instance 'singly-linked-list
  :items '(1 2 3))` build a list. This is `initialize-instance` with an
  `:after` method on `linked-list`; the tests' `make-ll` helper could then
  go away.
- **`ll-nth`** and `(setf ll-nth)`. Where do the two classes differ in
  cost? Can the doubly linked one walk from whichever end is nearer?
- **Insert after a node.** O(1) given the node, which is why linked lists
  matter. Try a `(ll-insert-after item node ll)`. (Exposing nodes is a
  design question: what has to stay private?)
- **`print-object` for nodes**, and `:identity t` on
  `print-unreadable-object`. When do you want the address?
- **A sentinel node.** Put a dummy node at each end of a doubly linked
  list so no operation has an empty-list or end special case. Compare the
  code.
- **`call-next-method`.** Rewrite the doubly linked `ll-pop-front` so it
  calls the singly linked one and only fixes up the new head's `prev`.
  What has to be true about the node class the singly method creates?
- **Circular lists.** What does `print-object` do on one? What do you
  need to change?

## Definition of done

- [ ] `linked-list`, `singly-linked-list`, `doubly-linked-list` and
      `list-empty` are exported; the generic functions have
      `:documentation`, and every class has a `:documentation` string.
- [ ] `ll-length`, `ll-to-list`, `ll-find` and `print-object` are
      written once, on `linked-list`; the empty check is two `:before`
      methods, written once.
- [ ] Tests cover empty, one element and many, both ends, duplicates,
      the not-found case, a stored `NIL`, a custom `:test`, and every
      operation on both classes.
- [ ] The random model test passes, and you saw it catch a bug.
- [ ] The invariants are written as a comment at the top of
      `src/linked-list.lisp`.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

```lisp
   ;; linked lists
   #:linked-list
   #:singly-linked-list
   #:doubly-linked-list
   #:list-empty
   #:list-empty-list
   #:ll-push-front
   #:ll-push-back
   #:ll-pop-front
   #:ll-pop-back
   #:ll-length
   #:ll-to-list
   #:ll-find
   #:ll-remove
   #:ll-reverse
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In `ds-algo`, after `"sorting"`:

```lisp
(:file "linked-list")
```

In `ds-algo/tests`, after `"sorting-tests"`:

```lisp
(:file "linked-list-tests")
```
</details>

<details><summary><code>src/linked-list.lisp</code></summary>

```lisp
;;;; linked-list.lisp --- singly and doubly linked lists, in CLOS

(in-package :ds-algo)

;;; Condition

(define-condition list-empty (error)
  ((list :initarg :list :reader list-empty-list
         :documentation "The empty linked list that was popped."))
  (:report (lambda (condition stream)
             (format stream "Cannot pop from an empty linked list: ~s."
                     (list-empty-list condition))))
  (:documentation "Signaled when popping from an empty linked list."))

;;; Nodes (internal)

(defclass ll-node ()
  ((value :initarg :value :accessor ll-node-value)
   (next :initarg :next :initform nil :accessor ll-node-next))
  (:documentation "A node of a singly linked list."))

(defclass dll-node (ll-node)
  ((prev :initarg :prev :initform nil :accessor dll-node-prev))
  (:documentation "A node of a doubly linked list: an LL-NODE that also
knows its predecessor."))

;;; Classes

(defclass linked-list ()
  ((head :initform nil :accessor ll-head)
   (tail :initform nil :accessor ll-tail)
   (count :initform 0 :accessor ll-count))
  (:documentation "Abstract base class of the linked lists. Holds the head,
the tail and the length. Make instances of a subclass, not of this class."))

(defclass singly-linked-list (linked-list) ()
  (:documentation "A linked list whose nodes point only forward."))

(defclass doubly-linked-list (linked-list) ()
  (:documentation "A linked list whose nodes point both forward and back."))

;;; Generic functions

(defgeneric ll-push-front (item ll)
  (:documentation "Add ITEM at the front of the linked list LL. Returns ITEM."))

(defgeneric ll-push-back (item ll)
  (:documentation "Add ITEM at the back of the linked list LL. Returns ITEM."))

(defgeneric ll-pop-front (ll)
  (:documentation "Remove and return the first item of LL.
Signals LIST-EMPTY if LL is empty."))

(defgeneric ll-pop-back (ll)
  (:documentation "Remove and return the last item of LL.
Signals LIST-EMPTY if LL is empty."))

(defgeneric ll-length (ll)
  (:documentation "The number of items in LL."))

(defgeneric ll-to-list (ll)
  (:documentation "A fresh Lisp list of the items of LL, front to back."))

(defgeneric ll-find (item ll &key test)
  (:documentation "Look for ITEM in LL, comparing with (funcall TEST ITEM element).
TEST defaults to EQL. Returns the matching element and T, or NIL and NIL."))

(defgeneric ll-remove (item ll &key test)
  (:documentation "Remove the first element of LL that matches ITEM under TEST
\(default EQL). Returns T if an element was removed, NIL otherwise."))

(defgeneric ll-reverse (ll)
  (:documentation "Reverse LL destructively, relinking its nodes. Returns LL."))

;;; Behavior shared by both kinds of list

(defmethod ll-length ((ll linked-list))
  (ll-count ll))

(defmethod ll-to-list ((ll linked-list))
  (loop for node = (ll-head ll) then (ll-node-next node)
        while node
        collect (ll-node-value node)))

(defmethod ll-find (item (ll linked-list) &key (test #'eql))
  (loop for node = (ll-head ll) then (ll-node-next node)
        while node
        when (funcall test item (ll-node-value node))
          do (return (values (ll-node-value node) t))
        finally (return (values nil nil))))

;; :BEFORE methods run ahead of the primary method of whichever subclass
;; is called, so the empty check is written once for both.
(defmethod ll-pop-front :before ((ll linked-list))
  (when (zerop (ll-count ll))
    (error 'list-empty :list ll)))

(defmethod ll-pop-back :before ((ll linked-list))
  (when (zerop (ll-count ll))
    (error 'list-empty :list ll)))

(defmethod print-object ((ll linked-list) stream)
  (print-unreadable-object (ll stream :type t)
    (format stream "~:s" (ll-to-list ll))))

;;; Singly linked

(defmethod ll-push-front (item (ll singly-linked-list))
  (let ((node (make-instance 'll-node :value item :next (ll-head ll))))
    (setf (ll-head ll) node)
    (unless (ll-tail ll)
      (setf (ll-tail ll) node))
    (incf (ll-count ll))
    item))

(defmethod ll-push-back (item (ll singly-linked-list))
  (let ((node (make-instance 'll-node :value item)))
    (if (ll-tail ll)
        (setf (ll-node-next (ll-tail ll)) node)
        (setf (ll-head ll) node))
    (setf (ll-tail ll) node)
    (incf (ll-count ll))
    item))

(defmethod ll-pop-front ((ll singly-linked-list))
  (let ((node (ll-head ll)))
    (setf (ll-head ll) (ll-node-next node))
    (when (null (ll-head ll))
      (setf (ll-tail ll) nil))
    (decf (ll-count ll))
    (ll-node-value node)))

(defmethod ll-pop-back ((ll singly-linked-list))
  ;; No back pointers: walk to the node before the tail. O(n).
  (let ((last (ll-tail ll)))
    (if (eq (ll-head ll) last)
        (setf (ll-head ll) nil
              (ll-tail ll) nil)
        (let ((before (loop for node = (ll-head ll) then (ll-node-next node)
                            when (eq (ll-node-next node) last)
                              return node)))
          (setf (ll-node-next before) nil
                (ll-tail ll) before)))
    (decf (ll-count ll))
    (ll-node-value last)))

(defmethod ll-remove (item (ll singly-linked-list) &key (test #'eql))
  (loop for previous = nil then node
        for node = (ll-head ll) then (ll-node-next node)
        while node
        when (funcall test item (ll-node-value node))
          do (if previous
                 (setf (ll-node-next previous) (ll-node-next node))
                 (setf (ll-head ll) (ll-node-next node)))
             (when (eq node (ll-tail ll))
               (setf (ll-tail ll) previous))
             (decf (ll-count ll))
             (return t)))

(defmethod ll-reverse ((ll singly-linked-list))
  (let ((previous nil)
        (node (ll-head ll)))
    (loop while node
          do (let ((next (ll-node-next node)))
               (setf (ll-node-next node) previous
                     previous node
                     node next)))
    (rotatef (ll-head ll) (ll-tail ll))
    ll))

;;; Doubly linked

(defmethod ll-push-front (item (ll doubly-linked-list))
  (let ((node (make-instance 'dll-node :value item :next (ll-head ll))))
    (if (ll-head ll)
        (setf (dll-node-prev (ll-head ll)) node)
        (setf (ll-tail ll) node))
    (setf (ll-head ll) node)
    (incf (ll-count ll))
    item))

(defmethod ll-push-back (item (ll doubly-linked-list))
  (let ((node (make-instance 'dll-node :value item :prev (ll-tail ll))))
    (if (ll-tail ll)
        (setf (ll-node-next (ll-tail ll)) node)
        (setf (ll-head ll) node))
    (setf (ll-tail ll) node)
    (incf (ll-count ll))
    item))

(defmethod ll-pop-front ((ll doubly-linked-list))
  (let ((node (ll-head ll)))
    (setf (ll-head ll) (ll-node-next node))
    (if (ll-head ll)
        (setf (dll-node-prev (ll-head ll)) nil)
        (setf (ll-tail ll) nil))
    (decf (ll-count ll))
    (ll-node-value node)))

(defmethod ll-pop-back ((ll doubly-linked-list))
  (let ((node (ll-tail ll)))
    (setf (ll-tail ll) (dll-node-prev node))
    (if (ll-tail ll)
        (setf (ll-node-next (ll-tail ll)) nil)
        (setf (ll-head ll) nil))
    (decf (ll-count ll))
    (ll-node-value node)))

(defmethod ll-remove (item (ll doubly-linked-list) &key (test #'eql))
  (loop for node = (ll-head ll) then (ll-node-next node)
        while node
        when (funcall test item (ll-node-value node))
          do (let ((previous (dll-node-prev node))
                   (next (ll-node-next node)))
               (if previous
                   (setf (ll-node-next previous) next)
                   (setf (ll-head ll) next))
               (if next
                   (setf (dll-node-prev next) previous)
                   (setf (ll-tail ll) previous))
               (decf (ll-count ll))
               (return t))))

(defmethod ll-reverse ((ll doubly-linked-list))
  ;; Swap every node's two pointers, then swap the ends.
  (loop for node = (ll-head ll) then next
        for next = (and node (ll-node-next node))
        while node
        do (rotatef (ll-node-next node) (dll-node-prev node)))
  (rotatef (ll-head ll) (ll-tail ll))
  ll)
```

Notes. The three shared generic functions' methods are on `linked-list`
and are inherited unchanged, because `dll-node` is a subclass of
`ll-node`. The two `:before` methods guard both pops of both subclasses,
so the primary methods have no empty case. In the singly linked
`ll-pop-back`, the walk looks for the node whose `next` is the tail. In
`ll-remove` for singly linked lists, `previous = nil then node` is
written *before* `node = ...`, so on each step it still holds the old
`node` when it is updated. In the doubly linked `ll-reverse`, `next` is
computed at the top of each iteration, before the swap.
</details>

<details><summary><code>tests/linked-list-tests.lisp</code></summary>

```lisp
;;;; linked-list-tests.lisp --- tests for the linked lists

(in-package :ds-algo/tests)

(def-suite linked-list-suite :in all-tests :description "Linked list tests.")
(in-suite linked-list-suite)

;;; Every behavior is checked on both classes: they must be interchangeable.
(defparameter *list-classes* '(singly-linked-list doubly-linked-list))

(defun make-ll (class &rest items)
  "A new list of CLASS holding ITEMS, front to back."
  (let ((ll (make-instance class)))
    (dolist (item items ll)
      (ll-push-back item ll))))

(test classes-form-a-hierarchy
  (is (typep (make-instance 'singly-linked-list) 'linked-list))
  (is (typep (make-instance 'doubly-linked-list) 'linked-list))
  (is (not (typep (make-instance 'singly-linked-list) 'doubly-linked-list))))

(test new-lists-are-empty
  (dolist (class *list-classes*)
    (let ((ll (make-instance class)))
      (is (= 0 (ll-length ll)) "~a" class)
      (is (null (ll-to-list ll)) "~a" class))))

(test push-front-and-push-back-order-items
  (dolist (class *list-classes*)
    (let ((ll (make-instance class)))
      (is (eql 2 (ll-push-front 2 ll)) "push-front returns the item")
      (ll-push-front 1 ll)
      (is (eql 3 (ll-push-back 3 ll)) "push-back returns the item")
      (ll-push-back 4 ll)
      (is (equal '(1 2 3 4) (ll-to-list ll)) "~a" class)
      (is (= 4 (ll-length ll)) "~a" class))))

(test ll-to-list-returns-a-fresh-list
  (dolist (class *list-classes*)
    (let ((ll (make-ll class 1 2 3)))
      (setf (first (ll-to-list ll)) :changed)
      (is (equal '(1 2 3) (ll-to-list ll)) "~a" class))))

(test pops-take-from-both-ends
  (dolist (class *list-classes*)
    (let ((ll (make-ll class 1 2 3 4)))
      (is (eql 1 (ll-pop-front ll)) "~a" class)
      (is (eql 4 (ll-pop-back ll)) "~a" class)
      (is (equal '(2 3) (ll-to-list ll)) "~a" class)
      (is (= 2 (ll-length ll)) "~a" class))))

(test lists-can-be-drained-and-reused
  (dolist (class *list-classes*)
    (let ((ll (make-ll class 1 2 3)))
      (is (equal '(1 2 3) (list (ll-pop-front ll) (ll-pop-front ll) (ll-pop-front ll))))
      (is (= 0 (ll-length ll)))
      (signals list-empty (ll-pop-front ll))
      ;; Both ends must have been reset, or this goes wrong.
      (ll-push-back :a ll)
      (ll-push-front :b ll)
      (is (equal '(:b :a) (ll-to-list ll)) "~a" class)
      (is (equal '(:a :b) (list (ll-pop-back ll) (ll-pop-back ll))) "~a" class)
      (signals list-empty (ll-pop-back ll)))))

(test popping-an-empty-list-signals-list-empty
  (dolist (class *list-classes*)
    (let ((ll (make-instance class)))
      (signals list-empty (ll-pop-front ll))
      (signals list-empty (ll-pop-back ll))
      (is (eq ll (handler-case (ll-pop-front ll)
                   (list-empty (c) (list-empty-list c))))
          "the condition reports which list was empty"))))

(test list-empty-is-an-error-with-a-report
  (let ((c (make-condition 'list-empty :list (make-instance 'singly-linked-list))))
    (is (typep c 'error))
    (is (plusp (length (princ-to-string c))))))

(test one-element-lists
  (dolist (class *list-classes*)
    (let ((ll (make-ll class :only)))
      (is (equal '(:only) (ll-to-list (ll-reverse ll))) "~a" class)
      (is (eql :only (ll-pop-back ll)) "~a" class)
      (is (= 0 (ll-length ll)) "~a" class))
    (let ((ll (make-ll class :only)))
      (is (eql :only (ll-pop-front ll)) "~a" class)
      (is (null (ll-to-list ll)) "~a" class))))

(test ll-find-returns-the-element-and-found-p
  (dolist (class *list-classes*)
    (let ((ll (make-ll class 1 2 3 nil)))
      (is (equal '(2 t) (multiple-value-list (ll-find 2 ll))) "~a" class)
      (is (equal '(nil nil) (multiple-value-list (ll-find 9 ll))) "~a" class)
      (is (equal '(nil t) (multiple-value-list (ll-find nil ll)))
          "found-p distinguishes a stored NIL from a miss")
      (is (equal '(nil nil) (multiple-value-list (ll-find 1 (make-instance class))))))))

(test ll-find-honors-test
  (dolist (class *list-classes*)
    (let ((ll (make-ll class "apple" "pear")))
      (is (not (nth-value 1 (ll-find (copy-seq "pear") ll))) "EQL fails on strings")
      (is (equal '("pear" t)
                 (multiple-value-list
                  (ll-find (copy-seq "pear") ll :test #'equal)))
          "~a" class)
      (is (equal '("apple" t)
                 (multiple-value-list
                  (ll-find 5 ll :test (lambda (n s) (= n (length s)))))))
      ;; The stored element comes back, not the argument.
      (is (eq (second (ll-to-list ll))
              (ll-find (copy-seq "pear") ll :test #'equal))))))

(test ll-remove-removes-the-first-match
  (dolist (class *list-classes*)
    (let ((ll (make-ll class 1 2 3 2 4)))
      (is (eq t (ll-remove 2 ll)) "~a" class)
      (is (equal '(1 3 2 4) (ll-to-list ll)) "~a" class)
      (is (= 4 (ll-length ll)) "~a" class)
      (is (null (ll-remove 9 ll)))
      (is (= 4 (ll-length ll))))))

(test ll-remove-at-the-ends-and-from-empty
  (dolist (class *list-classes*)
    (let ((ll (make-ll class 1 2 3)))
      (is (ll-remove 1 ll))
      (is (equal '(2 3) (ll-to-list ll)) "~a head" class)
      (is (ll-remove 3 ll))
      (is (equal '(2) (ll-to-list ll)) "~a tail" class)
      ;; The tail must have moved, or push-back would lose the item.
      (ll-push-back 9 ll)
      (is (equal '(2 9) (ll-to-list ll)) "~a" class)
      (is (eql 9 (ll-pop-back ll)) "~a" class)
      (is (ll-remove 2 ll))
      (is (= 0 (ll-length ll)))
      (is (null (ll-remove 2 ll)))
      (ll-push-front :x ll)
      (is (equal '(:x) (ll-to-list ll)) "~a" class))))

(test ll-remove-honors-test
  (dolist (class *list-classes*)
    (let ((ll (make-ll class "a" "b")))
      (is (null (ll-remove (copy-seq "b") ll)))
      (is (ll-remove (copy-seq "b") ll :test #'string=))
      (is (equal '("a") (ll-to-list ll)) "~a" class))))

(test ll-reverse-reverses-in-place
  (dolist (class *list-classes*)
    (let ((ll (make-ll class 1 2 3 4)))
      (is (eq ll (ll-reverse ll)) "returns the same list")
      (is (equal '(4 3 2 1) (ll-to-list ll)) "~a" class)
      ;; Head and tail must have swapped, and (doubly) so must the links.
      (is (eql 1 (ll-pop-back ll)) "~a" class)
      (ll-push-back :end ll)
      (ll-push-front :start ll)
      (is (equal '(:start 4 3 2 :end) (ll-to-list ll)) "~a" class)
      (is (eql :end (ll-pop-back ll)) "~a" class)
      (is (eql :start (ll-pop-front ll)) "~a" class)
      (ll-reverse ll)
      (is (equal '(2 3 4) (ll-to-list ll)) "~a" class))
    (let ((empty (make-instance class)))
      (is (null (ll-to-list (ll-reverse empty))) "~a" class))))

(test print-object-shows-class-and-contents
  (let ((s (prin1-to-string (make-ll 'singly-linked-list 1 2 3)))
        (d (prin1-to-string (make-ll 'doubly-linked-list "a" :b)))
        (e (prin1-to-string (make-instance 'singly-linked-list))))
    (is (search "SINGLY-LINKED-LIST (1 2 3)>" s) "got ~a" s)
    (is (char= #\# (char s 0)))
    (is (search "DOUBLY-LINKED-LIST (\"a\" :B)>" d) "got ~a" d)
    (is (search "SINGLY-LINKED-LIST ()>" e) "got ~a" e)))

(test random-operations-match-a-plain-list
  ;; Drive a linked list and a CL list with the same random operations
  ;; and compare after every step. This is what catches stale head/tail/
  ;; prev pointers.
  (let ((state (sb-ext:seed-random-state 31)))
    (dolist (class *list-classes*)
      (let ((ll (make-instance class))
            (model '()))
        (dotimes (step 400)
          (let ((x (random 6 state)))
            (ecase (random 6 state)
              (0 (ll-push-front x ll) (push x model))
              (1 (ll-push-back x ll) (setf model (append model (list x))))
              (2 (if model
                     (is (eql (pop model) (ll-pop-front ll)))
                     (signals list-empty (ll-pop-front ll))))
              (3 (if model
                     (is (eql (car (last model)) (ll-pop-back ll)))
                     (signals list-empty (ll-pop-back ll)))
                 (setf model (butlast model)))
              (4 (is (eq (and (member x model) t) (ll-remove x ll)))
                 (setf model (remove x model :count 1)))
              (5 (ll-reverse ll) (setf model (reverse model)))))
          (is (equal model (ll-to-list ll)) "~a step ~a" class step)
          (is (= (length model) (ll-length ll)) "~a step ~a" class step))))))
```
</details>

## Next

[Topic 7](topic-07-hash-table.md): a hash table, and conditions and
restarts in depth.

# Topic 9: Search trees, BST then AVL

A binary search tree keeps its keys in order, so you can look one up by
asking "smaller or larger?" at every step. That is fast only while the tree
stays bushy; feed it sorted data and it degenerates into a linked list. In
this lesson you build a plain BST, watch it fail, and then build an AVL
tree *as a subclass* that fixes the problem. The interesting part is how:
instead of copying the BST and editing it, the AVL tree adds a few CLOS
methods that wrap the BST's own, using **method combination**.

Read [Topic 8](topic-08-binary-heap.md) first if you haven't; this lesson
assumes the project builds and `make test` is green. It also assumes the
CLOS basics from Topic 6 (`defclass`, `defgeneric`, `defmethod`).

## Goals

By the end you will be able to:

- Implement insert, find, delete, min, max and in-order traversal on a
  binary search tree, including the three cases of deletion.
- Explain what a standard method combination does with primary, `:before`,
  `:after` and `:around` methods, and the order they run in.
- Use `call-next-method` to wrap an inherited method.
- Pick the right qualifier for the job: `:before` for preconditions,
  `:after` for side effects and checks, `:around` when you need to change
  the result.
- Rebalance a tree with rotations, and prove with a randomized test and
  an invariant checker that it stays balanced under inserts *and* deletes.
- Inspect a generic function and trace every method that runs.

## What you'll build

All of it in `src/tree.lisp`, exported from `DS-ALGO`:

| Name | Does |
|------|------|
| `bst` | class: an unbalanced binary search tree; `(make-instance 'bst :predicate #'<)` |
| `avl-tree` | class: a subclass of `bst` that stays balanced |
| `(tree-insert key value tree)` | add the pair, or replace the value if the key exists; returns `value` |
| `(tree-find key tree)` | `(values value found-p)` |
| `(tree-delete key tree)` | remove `key`; `T` if it was present, else `NIL` |
| `(tree-min tree)`, `(tree-max tree)` | smallest and largest key; signal `tree-empty` on an empty tree |
| `(tree-size tree)` | number of keys |
| `(tree-height tree)` | longest root-to-leaf path counted in nodes; 0 when empty |
| `(tree-keys tree)` | fresh list of keys in order |
| `(tree-to-alist tree)` | fresh list of `(key . value)` in key order |
| `tree-empty` | the condition (a subclass of `error`) |
| `(tree-empty-tree condition)` | reader: the tree that was empty |

Keys are compared with the tree's `predicate`, which defaults to `#'<`.
Two keys are **equal** when neither is less than the other, so a tree
with `#'string<` works for strings and no `equal` test is needed.

Internal (not exported), but the tests reach in with `ds-algo::`: the
function `avl-check`, the node struct `tnode`, the accessor `tree-root`,
and the variable `*verify-avl*`.

## Before you start

```sh
make test   # must be green
```

---

## Concepts

### Binary search trees

Every node holds a key, a value and two children. Everything in the
left subtree sorts before the node's key and everything in the right
subtree sorts after it:

```
          5
        /   \
      3       8
     / \     / \
    1   4   7   9
```

- **Find:** compare with the node; go left or right; stop at a match or
  at `NIL`. Cost: the height of the tree.
- **Insert:** the same walk, then hang a new node where the walk fell
  off.
- **In-order traversal** (left, node, right) visits keys in sorted order.
- **Delete** has three cases. A leaf is simply dropped. A node with one
  child is replaced by that child. A node with two children can't be
  dropped without orphaning a subtree, so copy the key and value of its
  *in-order successor* (the smallest key in its right subtree) into it,
  then delete the successor from the right subtree. The successor has no
  left child, so that deletion is one of the easy cases.

The height decides everything. Insert 1, 2, 3, 4, 5 in order into a
BST and every node goes to the right: height 5, no better than a list.

### Method combination

You know that `defmethod` picks the most specific method for the
arguments. That is only half the story. A method can carry a
**qualifier**, and a generic function runs *all* the applicable methods
in a fixed order, according to its method combination. The default one is
called `standard`. Try this in the REPL (it uses made-up classes in
`CL-USER`; nothing to do with the project):

```lisp
(defclass animal () ())
(defclass dog (animal) ())

(defgeneric speak (a))

(defmethod speak ((a animal))
  (format t "  animal: generic noise~%") :animal)
(defmethod speak ((a dog))
  (format t "  dog: woof~%") (call-next-method) :dog)

(defmethod speak :before ((a animal)) (format t "  before animal~%"))
(defmethod speak :before ((a dog))    (format t "  before dog~%"))

(defmethod speak :after ((a animal))  (format t "  after animal~%") :ignored)
(defmethod speak :after ((a dog))     (format t "  after dog~%") :ignored)

(defmethod speak :around ((a animal))
  (format t "  around animal, in~%")
  (let ((r (call-next-method)))
    (format t "  around animal, out~%")
    r))
(defmethod speak :around ((a dog))
  (format t "  around dog, in~%")
  (let ((r (call-next-method)))
    (format t "  around dog, out~%")
    (list :wrapped r)))

(speak (make-instance 'dog))
```

It prints:

```
  around dog, in
  around animal, in
  before dog
  before animal
  dog: woof
  animal: generic noise
  after animal
  after dog
  around animal, out
  around dog, out
```

and returns `(:WRAPPED :DOG)`. Read the order closely, because it is the
whole mechanism:

| Qualifier | Runs | Order among its kind | Return value |
|-----------|------|----------------------|--------------|
| `:around` | first, wrapping everything | most specific first | **the generic function's result** |
| `:before` | before the primary method | most specific first | ignored |
| (primary) | the "real" method | most specific first; reaches the next with `call-next-method` | the result, unless an `:around` replaces it |
| `:after` | after the primary method | **least** specific first | ignored |

Three consequences matter for this lesson:

1. `:before` and `:after` methods can't change the result and can't
   cancel the call (except by signalling an error). They are for
   *side effects*: checks, logging, bookkeeping.
2. An `:around` method must call `call-next-method` itself, or nothing
   else runs. It gets the result back, so it can change it. That makes it
   the only qualifier that can wrap a computation, such as "do the
   inherited work, then fix up what it returned".
3. `(call-next-method)` with no arguments passes the method's own
   arguments along unchanged.

You will use all four kinds. `speak` is not part of your project; it is
safe to leave in your REPL image.

### Two other small things

**`slot-value`** reads or sets a slot of a CLOS instance by name, without
needing an accessor: `(slot-value tree 'size)`, and `(incf (slot-value tree
'size))` works because `slot-value` is a place. Use it when you
deliberately want a slot that has no public setter.

**`nth-value`** picks one value from a multiple-value result:
`(nth-value 1 (gethash :a table))` is the found-p flag, which is how you
ask "is it there?" without caring about the value.

### AVL trees

An AVL tree is a BST with one extra rule: at every node, the heights of
the left and right subtrees differ by at most 1. Define

```
balance factor = height(left) - height(right)
```

so every node must have a balance factor of -1, 0 or 1. That rule keeps
the height below about 1.44 * log2(n + 2), so every operation is
O(log n) no matter what order keys arrive in.

Each node stores its own height (a leaf is 1; an empty subtree counts as
0), so a node's balance factor costs two reads.

When an insert or delete pushes a node's balance factor to 2 or -2, fix
it with a **rotation**, which changes the shape of three nodes while
keeping the in-order sequence the same:

```
  rotate right at y                      rotate left at x

        y                x                  x                   y
       / \              / \                / \                 / \
      x   C     ==>    A   y              A   y      ==>      x   C
     / \                  / \                / \             / \
    A   B                B   C              B   C           A   B
```

(`A`, `B`, `C` are whole subtrees. Subtree `B` changes parent: in the
left picture it is `x`'s right child; afterwards it is `y`'s left child.
It still sits between `x` and `y` in key order.)

There are four cases, by the balance factor of the node and of its heavy
child:

| node | heavy child | shape | fix |
|------|-------------|-------|-----|
| > 1 | >= 0 | left-left | rotate right at the node |
| > 1 | < 0 | left-right | rotate left at the child, then right at the node |
| < -1 | <= 0 | right-right | rotate left at the node |
| < -1 | > 0 | right-left | rotate right at the child, then left at the node |

The `>= 0` and `<= 0` matter: after a *delete* a heavy child can be
perfectly balanced (factor 0), and a single rotation is correct then. A
rebalance step is a function of one node whose subtrees are already
valid. Applying it to every node on the path from the changed spot back up
to the root, bottom first, restores the whole tree.

### How the design uses method combination

The recursion is easiest to write as "insert into this subtree, return the
new root of the subtree". That makes the BST's insert and delete into
*internal generic functions*:

```
(bst-insert-node tree node key value)   ; returns the new subtree root
(bst-delete-node tree node key)         ; returns the new subtree root
```

The BST's primary methods recurse by calling the generic function again,
not a plain function, so for an `avl-tree` every level of the recursion
dispatches on the tree's class again. The AVL tree only needs to add an
`:around` method to each one: "call the inherited method, then rebalance
what it returned". Because the BST code recurses through the generic
function, that wrapper runs at *every* level on the way back up, bottom
first, which is exactly the walk rebalancing needs. No BST code is copied
or edited.

Why `:around` and not `:after`? The rebalance may rotate, which replaces
the subtree root; the new root must be *returned*, and an `:after`
method's return value is thrown away. Method qualifiers are not
interchangeable: they differ in what they can do to the result.

`:after` still has a job in this lesson: checking invariants. And
`:before` has one too: guarding `tree-min` and `tree-max` against the
empty tree.

---

## Setup

1. Create `src/tree.lisp`:

   ```lisp
   ;;;; tree.lisp --- binary search trees, and AVL trees built on top of them

   (in-package :ds-algo)
   ```

2. Create `tests/tree-tests.lisp`:

   ```lisp
   ;;;; tree-tests.lisp --- tests for binary search trees and AVL trees

   (in-package :ds-algo/tests)

   (def-suite tree-suite :in all-tests :description "BST and AVL tree tests.")
   (in-suite tree-suite)
   ```

3. In `ds-algo.asd`, add `(:file "tree")` after `"heap"` in the `ds-algo`
   system and `(:file "tree-tests")` after `"heap-tests"` in
   `ds-algo/tests`.

4. **Export first.** Add this group to the `:export` list in
   `src/package.lisp` and `C-c C-c` the `defpackage`:

   ```lisp
      ;; search trees
      #:bst
      #:avl-tree
      #:tree-insert
      #:tree-find
      #:tree-delete
      #:tree-min
      #:tree-max
      #:tree-size
      #:tree-height
      #:tree-keys
      #:tree-to-alist
      #:tree-empty
      #:tree-empty-tree
   ```

5. `,reload-system` RET `ds-algo/tests` RET.

**Names to avoid.** Your solution to Topic 6 may already define node
classes or functions with common names. Call the tree's node struct
`tnode` and give the AVL helpers an `avl-` prefix. If you load a file and
see *redefining ...* warnings for something you did not write in this
lesson, you have a name clash: rename yours.

---

## Part 1: Classes, the condition, and the empty tree

**Tests first.** The shared behavior of `bst` and `avl-tree` is tested
once and run against both classes. This is the pattern for the whole
lesson: an `avl-tree` must pass every test a `bst` passes. In
`tests/tree-tests.lisp`:

```lisp
(defun tree-of (class keys &rest initargs)
  "A tree of CLASS holding KEYS, each with the value (list KEY)."
  (let ((tree (apply #'make-instance class initargs)))
    (dolist (k keys tree)
      (tree-insert k (list k) tree))))

(test tree-starts-empty
  (dolist (class '(bst avl-tree))
    (let ((tree (make-instance class)))
      (is (= 0 (tree-size tree)))
      (is (= 0 (tree-height tree)))
      (is (null (tree-keys tree)))
      (is (null (tree-to-alist tree)))
      (is (equal '(nil nil) (multiple-value-list (tree-find 1 tree))))
      (is (null (tree-delete 1 tree)))
      (signals tree-empty (tree-min tree))
      (signals tree-empty (tree-max tree)))))

(test tree-empty-condition-names-the-tree
  (dolist (class '(bst avl-tree))
    (let* ((tree (make-instance class))
           (c (handler-case (tree-min tree)
                (tree-empty (c) c))))
      (is (eq tree (tree-empty-tree c)))
      (is (plusp (length (princ-to-string c)))))))
```

`tree-of` is a helper in the test package, not a test. If one of the
`dolist` iterations fails, FiveAM shows you the failing form but not
which class it was running; with `(setf fiveam:*on-failure* :debug)` the
debugger opens inside the loop and `e` in the frame (`class`) tells you.

Run them; they fail.

**Now implement**, in `src/tree.lisp`:

1. The condition `tree-empty` (subclass of `error`, slot `tree` with
   initarg `:tree` and reader `tree-empty-tree`, `:report`,
   `:documentation`).
2. The node struct `tnode`: `key`, `value`, `left`, `right`, and a
   `height` slot typed `fixnum` that starts at 1. Constructor
   `(make-tnode key value)`. It is internal: don't export it.
3. The class `bst`, with slots `root` (initform `NIL`, accessor
   `tree-root`), `predicate` (initarg `:predicate`, initform `#'<`,
   reader `tree-predicate`) and `size` (initform 0, **no** accessor;
   you'll read it with `slot-value` from inside the `tree-size` method).
   Then `avl-tree` as an empty subclass of `bst`. Give both classes a
   `:documentation` option.
4. `tree-less-p`, a helper: `(tree-less-p tree a b)` calls the tree's
   predicate on `a` and `b`. Everything that compares keys goes
   through it.
5. A `defgeneric` with a `:documentation` string for each of the nine
   public operations, so the docstrings live in one place and the methods
   stay short.
6. Methods on `bst` for: `tree-size`, `tree-height`, `tree-keys`,
   `tree-to-alist`, `tree-find` and `tree-delete`, written so they are
   correct for an empty tree and nothing else yet (`NIL`/0 answers are
   fine). For `tree-min`/`tree-max`, write a **`:before` method** that
   signals `tree-empty` when `(tree-root tree)` is `NIL`, and leave the
   primary method for Part 3.

**Checkpoint:** both Part 1 tests pass.

---

## Part 2: Insert and find

**Tests first:**

```lisp
(test tree-insert-returns-the-value
  (dolist (class '(bst avl-tree))
    (is (eq :v (tree-insert 1 :v (make-instance class))))))

(test tree-find-returns-value-and-found-flag
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5 3 8))))
      (is (equal '((3) t) (multiple-value-list (tree-find 3 tree))))
      (is (equal '(nil nil) (multiple-value-list (tree-find 4 tree)))))))

(test tree-find-distinguishes-a-nil-value-from-a-missing-key
  (dolist (class '(bst avl-tree))
    (let ((tree (make-instance class)))
      (tree-insert 1 nil tree)
      (is (equal '(nil t) (multiple-value-list (tree-find 1 tree))))
      (is (equal '(nil nil) (multiple-value-list (tree-find 2 tree)))))))

(test tree-insert-existing-key-replaces-the-value
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(1 2 3))))
      (tree-insert 2 :new tree)
      (is (= 3 (tree-size tree)))
      (is (eq :new (tree-find 2 tree)))
      (is (equal '(1 2 3) (tree-keys tree))))))

(test tree-keys-and-alist-are-in-order-and-fresh
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5 3 8 1 4 7 9))))
      (is (equal '(1 3 4 5 7 8 9) (tree-keys tree)))
      (is (equal '((1 1) (3 3) (4 4) (5 5)) (subseq (tree-to-alist tree) 0 4)))
      (setf (first (tree-keys tree)) :changed)
      (is (equal '(1 3 4 5 7 8 9) (tree-keys tree))))))

(test tree-honors-a-custom-predicate
  (dolist (class '(bst avl-tree))
    (let ((down (tree-of class '(5 3 8 1) :predicate #'>))
          (words (tree-of class '("pear" "apple" "fig") :predicate #'string<)))
      (is (equal '(8 5 3 1) (tree-keys down)))
      (is (equal '("apple" "fig" "pear") (tree-keys words)))
      (is (equal '(("fig") t) (multiple-value-list (tree-find "fig" words)))))))
```

(The `nil`-value test is the same trap as in Topic 7: you need the
second value to tell "stored `NIL`" from "absent".)

**Now implement:**

- `bst-insert-node` and `bst-delete-node` are *generic functions*,
  `(tree node key value)` and `(tree node key)`. Declare the generics
  now, with `:documentation`, and write the primary method of
  `bst-insert-node` for `bst`. Four cases: `NIL` node (make a new
  `tnode`); key sorts before the node (set the node's left child to the
  result of inserting into it, return the node); key sorts after (same,
  right); otherwise the key is present (replace the value, return the node).
  Recurse by calling `bst-insert-node` itself, and always pass `tree`.
- `tree-find`: a loop, not recursion. Walk from the root, going left or
  right with `tree-less-p`, and return `(values value t)` at a match, or
  `(values nil nil)` when you fall off.
- `tree-insert`: if the key is not already present (ask `tree-find`, use
  `nth-value`), increase the size; then set the root to the result of
  `bst-insert-node` on the root; return `value`.
- `tree-keys`, `tree-to-alist`: a helper that walks a subtree in order
  calling a function on each node, and two methods that use it to collect
  into a list. The lists must be fresh.
- `tree-height` on a `bst`: a recursive helper, 0 for `NIL`, else one
  more than the taller child.

**Checkpoint:** all the Part 1 and 2 tests pass. Try it:

```lisp
(defvar *t* (make-instance 'bst))
(dolist (k '(5 3 8 1 4 7 9)) (tree-insert k (* k k) *t*))
(tree-find 4 *t*)        ; => 16, T
(tree-to-alist *t*)      ; => ((1 . 1) (3 . 9) (4 . 16) (5 . 25) (7 . 49) (8 . 64) (9 . 81))
(tree-height *t*)        ; => 3
```

---

## Part 3: Min and max

**Tests first:**

```lisp
(test tree-one-element
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5))))
      (is (= 1 (tree-size tree)))
      (is (= 1 (tree-height tree)))
      (is (= 5 (tree-min tree)))
      (is (= 5 (tree-max tree)))
      (is (equal '(5) (tree-keys tree)))
      (is (equal '((5 5)) (tree-to-alist tree))))))
```

and add `(is (= 1 (tree-min tree)))` / `(is (= 9 (tree-max tree)))` to
the in-order test, and the `#'>` checks (`8` is the min and `1` the max
of a descending tree: "min" means "first in the tree's own order").

**Implement** the primary methods for `tree-min` and `tree-max`: follow
left children (or right) to the end and return the key. A small helper
that returns the leftmost node, and one for the rightmost, is also
what delete needs in Part 4.

Notice what the primary methods *don't* do: check for an empty tree.
The `:before` method from Part 1 already did, and it runs first. That is
the pattern: **put preconditions in a `:before` method and let the
primary method assume them.** The empty-tree test from Part 1 now passes
for the right reason, not because of a stub.

**Checkpoint:** `(run! 'tree-suite)` is green.

---

## Part 4: Delete

**Tests first.** Use the tree from the Concepts section, so each case in
the test is a different kind of node:

```lisp
(test tree-delete-leaf-one-child-two-children-and-root
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5 3 8 1 4 7 9))))
      (is (eq t (tree-delete 1 tree)))          ; leaf
      (is (equal '(3 4 5 7 8 9) (tree-keys tree)))
      (is (eq t (tree-delete 3 tree)))          ; one child (4)
      (is (equal '(4 5 7 8 9) (tree-keys tree)))
      (is (eq t (tree-delete 8 tree)))          ; two children (7 and 9)
      (is (equal '(4 5 7 9) (tree-keys tree)))
      (is (eq t (tree-delete 5 tree)))          ; the root
      (is (equal '(4 7 9) (tree-keys tree)))
      (is (= 3 (tree-size tree)))
      (is (null (tree-delete 5 tree)))          ; already gone
      (is (= 3 (tree-size tree))))))

(test tree-delete-everything
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5 3 8 1 4 7 9))))
      (dolist (k '(5 1 9 3 8 4 7))
        (is (eq t (tree-delete k tree))))
      (is (= 0 (tree-size tree)))
      (is (= 0 (tree-height tree)))
      (is (null (tree-keys tree)))
      (signals tree-empty (tree-min tree))
      (tree-insert 1 :again tree)
      (is (equal '(1) (tree-keys tree))))))
```

Then the randomized test that compares the tree with a hash table as a
model. It does inserts and deletes together; deletion code is where trees
get their bugs:

```lisp
(test tree-random-operations-match-a-model
  (dolist (class '(bst avl-tree))
    (let ((*random-state* (sb-ext:seed-random-state 11))
          (tree (make-instance class))
          (model (make-hash-table)))
      (dotimes (step 600)
        (let ((key (random 60)))
          (if (< (random 10) 6)
              (progn (tree-insert key step tree)
                     (setf (gethash key model) step))
              (progn (is (eq (nth-value 1 (gethash key model))
                             (tree-delete key tree)))
                     (remhash key model)))))
      (let ((expected (sort (loop for k being the hash-keys of model
                                    using (hash-value v)
                                  collect (cons k v))
                            #'< :key #'car)))
        (is (equal expected (tree-to-alist tree)))
        (is (= (length expected) (tree-size tree)))))))
```

**Implement:**

- The primary method of `bst-delete-node` for `bst`, with the same shape
  as insert: `NIL` node returns `NIL` (key absent); key before the node
  recurses left and returns the node; key after, right; on a match, the
  three cases from Concepts. For the two-children case, copy the
  successor's key *and* value into the node, then replace the node's right
  child with the result of deleting the successor's key from the right
  subtree (a recursive call to the generic function, as before).
- `tree-delete`: if the key is present, set the root to the result of
  `bst-delete-node`, decrement the size, and return `T`; otherwise return
  `NIL`.

**Checkpoint:** the whole suite is green for both classes. The `avl-tree`
passes only because it *is* a BST for now.

---

## Part 5: See the problem

A BST handles random keys well and sorted keys terribly. Make the tests
say so. These tests are meant to pass with the code you have; they record
the weakness:

```lisp
(test bst-is-not-balanced
  (let ((tree (tree-of 'bst (loop for i from 1 to 100 collect i))))
    (is (= 100 (tree-height tree)))))

(test bst-height-of-a-small-tree
  (is (= 3 (tree-height (tree-of 'bst '(5 3 8 1))))))

(test avl-tree-is-a-bst
  (is (typep (make-instance 'avl-tree) 'bst))
  (is (not (typep (make-instance 'bst) 'avl-tree))))
```

Now measure it at the REPL, in the `DS-ALGO` package:

```lisp
(defun fill-tree (class n)
  (let ((tree (make-instance class)))
    (dotimes (i n tree) (tree-insert i i tree))))

(time (tree-height (fill-tree 'bst 10000)))
```

Each insert walks the whole chain, so this is O(n squared). On one
development machine it took on the order of a second or two for 10,000
keys (yours will differ; the shape is what matters). Try 100,000 if you
are patient: after roughly twenty seconds there, the Lisp reports a
*Control stack exhausted* error. The recursion is as deep as the tree,
and the tree is as deep as the number of keys. SBCL recovers (press `a`
in the debugger), but notice that the BST's recursion is only safe
because the tree is usually shallow. A balanced tree fixes that too.

**Checkpoint:** you've seen a plain BST degrade. Keep the `time`
form; you will run it again with `'avl-tree`.

---

## Part 6: AVL

### 6a: The invariant checker, tests first

You can't trust a rebalancing algorithm without a way to ask "is this
tree actually valid?". Write that first. `avl-check` takes a tree and
verifies, over the whole tree, that:

- the keys come out in strictly increasing order under the predicate,
- every node's stored height equals one more than the taller child,
- every node's balance factor is -1, 0 or 1,
- the number of nodes equals `tree-size`.

It signals an `error` with a message saying what is wrong and where, and
returns `T` if everything holds. It is internal, so the tests call it as
`ds-algo::avl-check`.

A checker is code, and code can be wrong. Test that it can fail:

```lisp
(test avl-check-detects-corruption
  (let ((tree (tree-of 'avl-tree '(1 2 3))))
    (setf (ds-algo::tnode-height (ds-algo::tree-root tree)) 9)
    (signals error (ds-algo::avl-check tree)))
  (let ((tree (tree-of 'avl-tree '(1 2 3))))
    (setf (ds-algo::tnode-key (ds-algo::tree-root tree)) 0)
    (signals error (ds-algo::avl-check tree))))
```

(The tests reach into the tree to damage it, which is why `tree-root`
and `tnode-key` are accessible with `::`.) To implement it, write one
recursive local function with `labels` that returns the height of the
subtree it walks, checking as it goes. Counting nodes and remembering the
previously visited key can be done with two variables the local function
closes over.

Run `avl-check` on the BST from the Part 2 REPL example. Its error should
mention a height mismatch, since plain `bst` nodes don't maintain their
height slot (that is also why this checker is for AVL trees only).

### 6b: Tests for the behavior

```lisp
(test avl-single-and-double-rotations
  ;; Each of the four imbalance shapes ends up with height 2, not 3.
  (dolist (keys '((3 2 1) (1 2 3) (3 1 2) (1 3 2)))
    (let ((tree (tree-of 'avl-tree keys)))
      (is (= 2 (tree-height tree)))
      (is (equal '(1 2 3) (tree-keys tree)))
      (is (ds-algo::avl-check tree)))))

(test avl-sequential-inserts-stay-balanced
  (let ((tree (make-instance 'avl-tree)))
    (loop for i from 1 to 1023
          do (tree-insert i i tree))
    (is (= 1023 (tree-size tree)))
    (is (= 10 (tree-height tree)))        ; a perfect tree
    (is (ds-algo::avl-check tree))))

(defun max-avl-height (n)
  "The AVL height bound 1.44 * log2(n + 2)."
  (* 1.44 (log (+ n 2) 2)))

(test avl-height-stays-logarithmic
  (let ((*random-state* (sb-ext:seed-random-state 12))
        (tree (make-instance 'avl-tree)))
    (dotimes (i 2000)
      (tree-insert (random 100000) i tree))
    (is (<= (tree-height tree) (max-avl-height (tree-size tree))))
    (is (ds-algo::avl-check tree))))

(test avl-invariants-hold-after-every-random-insert-and-delete
  (let ((*random-state* (sb-ext:seed-random-state 13))
        (tree (make-instance 'avl-tree))
        (model '()))
    (dotimes (step 1500)
      (let ((key (random 200)))
        (if (< (random 10) 6)
            (progn (tree-insert key key tree)
                   (pushnew key model))
            (progn (tree-delete key tree)
                   (setf model (remove key model))))
        (ds-algo::avl-check tree)
        (is (<= (tree-height tree) (max-avl-height (tree-size tree))))))
    (is (equal (sort (copy-list model) #'<) (tree-keys tree)))
    (is (= (length model) (tree-size tree)))))

(test avl-deleting-in-ascending-order-keeps-the-invariant
  (let ((tree (tree-of 'avl-tree (loop for i from 1 to 200 collect i))))
    (loop for i from 1 to 200
          do (is (tree-delete i tree))
             (ds-algo::avl-check tree))
    (is (= 0 (tree-size tree)))))
```

Run them. The rotation, sequential and logarithmic tests fail (a plain
BST is too tall); the delete tests fail on the invariant check. The
`avl-check` itself should pass its own test.

### 6c: Rotations and rebalancing

Implement these helpers (plain functions, not generic; they don't depend
on the class):

- `avl-height`: the stored height of a node, 0 for `NIL`.
- `avl-update-height`: set a node's stored height from its children.
- `avl-balance-factor`: left height minus right height.
- `avl-rotate-right`, `avl-rotate-left`: take the node at the top of the
  imbalance, rewire the pivot child as in the picture, update the two
  heights (the lower node first, since the other now depends on it), and
  return the new subtree root.
- `avl-rebalance`: given a node whose subtrees are already valid, update
  its height, compute its balance factor, apply the matching row of the
  four-case table, and return the new subtree root (the node itself if
  nothing was needed).

### 6d: Plug in with `:around` methods

Now the payoff. Add two methods to `src/tree.lisp`, after the BST
methods and the helpers above:

- `bst-insert-node :around` on `avl-tree`: call the next method, and
  return `avl-rebalance` of what it returned.
- `bst-delete-node :around` on `avl-tree`: call the next method. If the
  result is `NIL` the subtree became empty, so return `NIL`; otherwise
  return `avl-rebalance` of it. (Why the `NIL` check? `avl-rebalance` reads
  the node's height. And insert never returns `NIL`.)
- `tree-height` on `avl-tree`: read the root's stored height with
  `avl-height`, in O(1). Because this method is more specific than the
  `bst` one, it wins for AVL trees; the BST's recursive version still
  serves plain BSTs.

Each `:around` method is a single line of real work. Compile them with
`C-c C-c` and run `(run! 'tree-suite)`.

You don't need to change `tree-insert` or `tree-delete`, `tree-find`, or
any BST method.

**Checkpoint:** the whole suite passes. Then run the measurement from Part
5 again:

```lisp
(time (tree-height (fill-tree 'avl-tree 10000)))     ; a few milliseconds; height 14
(time (tree-height (fill-tree 'avl-tree 1000000)))   ; about a second on one machine; height 20
```

(Hedge: your times will differ; the point is milliseconds against
seconds, and a height near log2(n).)

### Mutation check

How do you know the tests would catch a rebalancing bug? Break it on
purpose. In `avl-rebalance`, change the left-right test (the one that
asks whether the left child is right-heavy) to never fire, recompile, and
run the suite: the rotation and random tests fail. Restore it. Do the
same by removing the `avl-rebalance` call from the delete method. A test
suite you have never seen fail is a suite you haven't verified.

---

## Part 7: `:after` as a safety net

`avl-check` walks the whole tree, so you don't want it in every insert.
But you do want it available while debugging. A method with an `:after`
qualifier runs after the primary method and cannot affect the result
(there is nothing for it to change), which makes it the natural home for
a verification hook.

**Test first.** This one runs a workload with verification switched on; any
violation would signal an error out of `tree-insert` or `tree-delete`:

```lisp
(test avl-after-method-verifies-when-asked
  (let ((ds-algo::*verify-avl* t)
        (*random-state* (sb-ext:seed-random-state 14))
        (tree (make-instance 'avl-tree)))
    (dotimes (i 300)
      (tree-insert (random 100) i tree)
      (tree-delete (random 100) tree))
    (is (ds-algo::avl-check tree))))
```

**Implement:**

- A `defvar` `*verify-avl*`, default `NIL`, with a docstring. Internal,
  not exported.
- `tree-insert :after` and `tree-delete :after` on `avl-tree`, each of
  which calls `avl-check` when `*verify-avl*` is true. Their return values
  are ignored, so `tree-insert` still returns the value and `tree-delete`
  still returns `T`.

### See it catch something

That test can't tell you the `:after` method is actually running, so
prove it. At the REPL, in the `DS-ALGO` package:

```lisp
(defvar *t* (make-instance 'avl-tree))
(dolist (k '(2 1 4 3 5)) (tree-insert k k *t*))
(setf *verify-avl* t)

;; Take away the AVL delete wrapper, so deletes stop rebalancing:
(remove-method #'bst-delete-node
               (find-method #'bst-delete-node '(:around)
                            (mapcar #'find-class '(avl-tree t t))))

(tree-delete 1 *t*)
;; error: Unbalanced at 2: left 0, right 2.
```

You removed one method from a running system and changed what the
program does; the `:after` check caught the damage. (The tree is now
damaged, and so is the image's generic function: reload the file with
`C-c C-k` to put the method back, and set `*verify-avl*` back to `NIL`.)
`find-method` takes the generic function, the qualifiers and the
specializing classes (`T` means "any").

**Checkpoint:** `make test` passes in a fresh image.

---

## Part 8: Inspect the generic function (SLIME tip)

A generic function is made of methods, and SLIME and SBCL both let you
look at them.

1. `(describe 'tree-insert)` in the REPL lists the method combination
   (`STANDARD`) and every method, including the AVL `:after`:

   ```
   TREE-INSERT names a generic function:
     Lambda-list: (KEY VALUE TREE)
     ...
     Method-combination: STANDARD
     Methods:
       (TREE-INSERT :AFTER (T T AVL-TREE))
       (TREE-INSERT (T T BST))
   ```

2. In `src/tree.lisp`, put the cursor on `tree-insert` and press `M-.`.
   SLIME shows the definitions of the generic function and of each of its
   methods; pick one with `RET`. `M-,` goes back.
3. **Trace every method that runs.** Insert 1 and 2 into a fresh AVL
   tree, then trace the internal generic function with all its methods
   and insert 3:

   ```lisp
   (defvar *t* (make-instance 'avl-tree))
   (tree-insert 1 :a *t*)
   (tree-insert 2 :b *t*)
   (trace bst-insert-node :methods t)
   (tree-insert 3 :c *t*)
   (untrace)
   ```

   The output is long because every line prints the whole subtree. Skim for
   the lines naming methods. In outline, abbreviated:

   ```
   0: (BST-INSERT-NODE #<AVL-TREE> #S(TNODE :KEY 1 ...) 3 :C)
     1: ((METHOD BST-INSERT-NODE :AROUND (AVL-TREE T T T)) ...)
       2: ((METHOD BST-INSERT-NODE (BST T T T)) ...)
         3: (BST-INSERT-NODE #<AVL-TREE> #S(TNODE :KEY 2 ...) 3 :C)
           ... the same three layers again, and once more with node NIL ...
           3: BST-INSERT-NODE returned ...
       2: (METHOD BST-INSERT-NODE (BST T T T)) returned ...
     1: (METHOD BST-INSERT-NODE :AROUND (AVL-TREE T T T)) returned
          #S(TNODE :KEY 2 :VALUE :B :LEFT #S(TNODE :KEY 1 ...) :RIGHT #S(TNODE :KEY 3 ...) ...)
   ```

   Look at the last "returned" lines: the `:around` method at the root
   returns node 2 as the new root, with 1 and 3 as its children. That is
   the rotation happening on the way back up, inside the `:around` wrapper.
   The BST method below it returned a tree with 1 at the top and a chain
   to the right.

---

## Going further

- **Iterative insert and delete.** The recursion is the clearest way to
  show method combination, but an iterative BST doesn't overflow the stack.
  What would you do with the AVL rebalancing (a parent stack)?
- **Red-black tree** as a second subclass of `bst`, with a different
  `:around` strategy. Compare how many rotations it does for sequential
  inserts and deletes.
- **`print-object` methods** for `bst` and `avl-tree` that show the size
  and height: `#<AVL-TREE 7 keys, height 3>`. `print-unreadable-object`
  from Topic 6.
- **Order statistics.** Store the subtree size in each node and write
  `(tree-nth n tree)` and `(tree-rank key tree)`. Which of the AVL
  methods must also maintain the new slot?
- **A map-like API:** `tree-range` (all keys between two bounds),
  `tree-floor` and `tree-ceiling`.
- **Make `avl-rebalance` a generic function** on the tree class, so a
  different balancing policy can be added as another subclass without
  touching AVL.

## Definition of done

- [ ] Every name in the table is exported, has a docstring (generics via
      `:documentation`), and has tests.
- [ ] Shared tests run against both `bst` and `avl-tree`; there are tests
      for an empty tree, one key, many keys, a missing key, a `NIL` value,
      replacing a value, a custom predicate, and every `signals`.
- [ ] Delete is tested for a leaf, a node with one child, a node with two
      children, the root, a missing key, and deleting everything.
- [ ] A randomized test compares the tree with a hash-table model.
- [ ] AVL height is tested against 1.44 * log2(n + 2), and `avl-check` runs
      after every operation in a randomized insert/delete test.
- [ ] You've seen at least one test fail because you broke the rebalancing
      on purpose, then restored it.
- [ ] `tree-min` and `tree-max` get their empty check from a `:before`
      method, and `avl-tree` gets its balancing from `:around` methods.
- [ ] `(:file "tree")` and `(:file "tree-tests")` are in `ds-algo.asd`.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Add after the previous topic's group:

```lisp
   ;; search trees
   #:bst
   #:avl-tree
   #:tree-insert
   #:tree-find
   #:tree-delete
   #:tree-min
   #:tree-max
   #:tree-size
   #:tree-height
   #:tree-keys
   #:tree-to-alist
   #:tree-empty
   #:tree-empty-tree
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

```lisp
;; in the "ds-algo" system's :components, after "heap"
(:file "tree")

;; in the "ds-algo/tests" system's :components, after "heap-tests"
(:file "tree-tests")
```
</details>

<details><summary><code>src/tree.lisp</code></summary>

```lisp
;;;; tree.lisp --- binary search trees, and AVL trees built on top of them

(in-package :ds-algo)

(define-condition tree-empty (error)
  ((tree :initarg :tree :reader tree-empty-tree))
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "The tree is empty.")))
  (:documentation "Signalled when asking an empty tree for its min or max."))

;;; Nodes (internal)

(defstruct (tnode (:constructor make-tnode (key value)))
  key
  value
  (left nil)
  (right nil)
  (height 1 :type fixnum))

;;; The classes

(defclass bst ()
  ((root :initform nil :accessor tree-root)
   (predicate :initarg :predicate :initform #'< :reader tree-predicate)
   (size :initform 0))
  (:documentation "An unbalanced binary search tree. Keys are ordered by
PREDICATE (default #'<); two keys are equal when neither is less than
the other."))

(defclass avl-tree (bst)
  ()
  (:documentation "A binary search tree that rebalances itself after every
insert and delete, so its height stays O(log n)."))

(defun tree-less-p (tree a b)
  "True if key A sorts before key B in TREE."
  (funcall (tree-predicate tree) a b))

;;; Public generic functions

(defgeneric tree-insert (key value tree)
  (:documentation "Associate VALUE with KEY in TREE, replacing the value if
KEY is already present. Returns VALUE."))

(defgeneric tree-find (key tree)
  (:documentation "Return (values VALUE T) for KEY in TREE, or (values NIL NIL)."))

(defgeneric tree-delete (key tree)
  (:documentation "Remove KEY from TREE. Returns T if it was present, else NIL."))

(defgeneric tree-min (tree)
  (:documentation "Smallest key of TREE. Signals TREE-EMPTY if it is empty."))

(defgeneric tree-max (tree)
  (:documentation "Largest key of TREE. Signals TREE-EMPTY if it is empty."))

(defgeneric tree-height (tree)
  (:documentation "Number of nodes on the longest root-to-leaf path. 0 if empty."))

(defgeneric tree-keys (tree)
  (:documentation "A fresh list of the keys of TREE in order."))

(defgeneric tree-to-alist (tree)
  (:documentation "A fresh list of (KEY . VALUE) conses of TREE in key order."))

(defgeneric tree-size (tree)
  (:documentation "Number of keys in TREE."))

;;; Internal generic functions that do the recursive work. They take the
;;; tree (so AVL methods can specialize on it) and a subtree, and return
;;; the new root of that subtree.

(defgeneric bst-insert-node (tree node key value)
  (:documentation "Insert KEY and VALUE into the subtree NODE of TREE.
Returns the new root of that subtree."))

(defgeneric bst-delete-node (tree node key)
  (:documentation "Delete KEY from the subtree NODE of TREE.
Returns the new root of that subtree (NIL if it became empty)."))

(defmethod bst-insert-node ((tree bst) node key value)
  (cond ((null node)
         (make-tnode key value))
        ((tree-less-p tree key (tnode-key node))
         (setf (tnode-left node)
               (bst-insert-node tree (tnode-left node) key value))
         node)
        ((tree-less-p tree (tnode-key node) key)
         (setf (tnode-right node)
               (bst-insert-node tree (tnode-right node) key value))
         node)
        (t
         (setf (tnode-value node) value)
         node)))

(defun bst-leftmost-node (node)
  (loop while (tnode-left node)
        do (setf node (tnode-left node)))
  node)

(defun bst-rightmost-node (node)
  (loop while (tnode-right node)
        do (setf node (tnode-right node)))
  node)

(defmethod bst-delete-node ((tree bst) node key)
  (cond ((null node)
         nil)
        ((tree-less-p tree key (tnode-key node))
         (setf (tnode-left node) (bst-delete-node tree (tnode-left node) key))
         node)
        ((tree-less-p tree (tnode-key node) key)
         (setf (tnode-right node) (bst-delete-node tree (tnode-right node) key))
         node)
        ((null (tnode-left node))
         (tnode-right node))
        ((null (tnode-right node))
         (tnode-left node))
        (t
         ;; Two children: copy the in-order successor here, then delete it
         ;; from the right subtree.
         (let ((successor (bst-leftmost-node (tnode-right node))))
           (setf (tnode-key node) (tnode-key successor)
                 (tnode-value node) (tnode-value successor)
                 (tnode-right node)
                 (bst-delete-node tree (tnode-right node) (tnode-key successor)))
           node))))

;;; BST methods for the public operations

(defmethod tree-find (key (tree bst))
  (let ((node (tree-root tree)))
    (loop while node
          do (cond ((tree-less-p tree key (tnode-key node))
                    (setf node (tnode-left node)))
                   ((tree-less-p tree (tnode-key node) key)
                    (setf node (tnode-right node)))
                   (t
                    (return-from tree-find (values (tnode-value node) t)))))
    (values nil nil)))

(defmethod tree-insert (key value (tree bst))
  (unless (nth-value 1 (tree-find key tree))
    (incf (slot-value tree 'size)))
  (setf (tree-root tree) (bst-insert-node tree (tree-root tree) key value))
  value)

(defmethod tree-delete (key (tree bst))
  (when (nth-value 1 (tree-find key tree))
    (setf (tree-root tree) (bst-delete-node tree (tree-root tree) key))
    (decf (slot-value tree 'size))
    t))

;; A :before method is a good place for a precondition: the primary
;; methods can then assume the tree is not empty.
(defmethod tree-min :before ((tree bst))
  (when (null (tree-root tree))
    (error 'tree-empty :tree tree)))

(defmethod tree-max :before ((tree bst))
  (when (null (tree-root tree))
    (error 'tree-empty :tree tree)))

(defmethod tree-min ((tree bst))
  (tnode-key (bst-leftmost-node (tree-root tree))))

(defmethod tree-max ((tree bst))
  (tnode-key (bst-rightmost-node (tree-root tree))))

(defun bst-node-height (node)
  "Height computed by walking the subtree. Used by plain BSTs."
  (if node
      (1+ (max (bst-node-height (tnode-left node))
               (bst-node-height (tnode-right node))))
      0))

(defmethod tree-size ((tree bst))
  (slot-value tree 'size))

(defmethod tree-height ((tree bst))
  (bst-node-height (tree-root tree)))

(defun bst-map-nodes (function node)
  "Call FUNCTION on every node of the subtree NODE, smallest key first."
  (when node
    (bst-map-nodes function (tnode-left node))
    (funcall function node)
    (bst-map-nodes function (tnode-right node))))

(defmethod tree-keys ((tree bst))
  (let ((keys '()))
    (bst-map-nodes (lambda (node) (push (tnode-key node) keys))
                        (tree-root tree))
    (nreverse keys)))

(defmethod tree-to-alist ((tree bst))
  (let ((pairs '()))
    (bst-map-nodes (lambda (node)
                          (push (cons (tnode-key node) (tnode-value node)) pairs))
                        (tree-root tree))
    (nreverse pairs)))

;;; AVL: heights, rotations, rebalancing

(defun avl-height (node)
  "Stored height of NODE; 0 for an empty subtree."
  (if node (tnode-height node) 0))

(defun avl-update-height (node)
  (setf (tnode-height node)
        (1+ (max (avl-height (tnode-left node))
                 (avl-height (tnode-right node))))))

(defun avl-balance-factor (node)
  "Height of the left subtree minus height of the right subtree."
  (- (avl-height (tnode-left node))
     (avl-height (tnode-right node))))

(defun avl-rotate-right (node)
  "Rotate the subtree at NODE right. Returns the new subtree root."
  (let ((pivot (tnode-left node)))
    (setf (tnode-left node) (tnode-right pivot)
          (tnode-right pivot) node)
    (avl-update-height node)
    (avl-update-height pivot)
    pivot))

(defun avl-rotate-left (node)
  "Rotate the subtree at NODE left. Returns the new subtree root."
  (let ((pivot (tnode-right node)))
    (setf (tnode-right node) (tnode-left pivot)
          (tnode-left pivot) node)
    (avl-update-height node)
    (avl-update-height pivot)
    pivot))

(defun avl-rebalance (node)
  "Restore the AVL property at NODE, whose subtrees are already balanced.
Returns the new root of the subtree."
  (avl-update-height node)
  (let ((balance (avl-balance-factor node)))
    (cond ((> balance 1)
           (when (minusp (avl-balance-factor (tnode-left node)))
             (setf (tnode-left node) (avl-rotate-left (tnode-left node))))
           (avl-rotate-right node))
          ((< balance -1)
           (when (plusp (avl-balance-factor (tnode-right node)))
             (setf (tnode-right node) (avl-rotate-right (tnode-right node))))
           (avl-rotate-left node))
          (t node))))

;;; AVL methods: method combination does the work.
;;;
;;; The BST primary methods recurse through the generic functions, so the
;;; :around methods below run at every level on the way back up.

(defmethod bst-insert-node :around ((tree avl-tree) node key value)
  (avl-rebalance (call-next-method)))

(defmethod bst-delete-node :around ((tree avl-tree) node key)
  (let ((new-root (call-next-method)))
    (and new-root (avl-rebalance new-root))))

(defmethod tree-height ((tree avl-tree))
  (avl-height (tree-root tree)))

;;; Invariant checking, as an :after method that is off by default.

(defvar *verify-avl* nil
  "When true, every AVL insert and delete checks the whole tree afterwards.")

(defun avl-check (tree)
  "Verify the BST ordering, stored heights, balance factors and size of TREE.
Signals an error describing the first violation; returns T otherwise."
  (let ((count 0)
        (previous nil)
        (have-previous nil))
    (labels ((walk (node)
               (if (null node)
                   0
                   (let ((left (walk (tnode-left node))))
                     (when (and have-previous
                                (not (tree-less-p tree previous (tnode-key node))))
                       (error "Keys out of order at ~S." (tnode-key node)))
                     (setf previous (tnode-key node)
                           have-previous t)
                     (incf count)
                     (let* ((right (walk (tnode-right node)))
                            (height (1+ (max left right))))
                       (unless (= height (tnode-height node))
                         (error "Stored height ~D but real height ~D at ~S."
                                (tnode-height node) height (tnode-key node)))
                       (when (> (abs (- left right)) 1)
                         (error "Unbalanced at ~S: left ~D, right ~D."
                                (tnode-key node) left right))
                       height)))))
      (walk (tree-root tree)))
    (unless (= count (tree-size tree))
      (error "Size is ~D but the tree has ~D keys." (tree-size tree) count))
    t))

(defmethod tree-insert :after (key value (tree avl-tree))
  (when *verify-avl*
    (avl-check tree)))

(defmethod tree-delete :after (key (tree avl-tree))
  (when *verify-avl*
    (avl-check tree)))
```

Notes:

- `tree-insert` and `tree-delete` call `tree-find` first, which costs a
  second O(height) walk, to keep the size count out of the recursion.
  That is a simplicity-over-speed choice; "Going further" mentions the
  alternative.
- The two-children case of `bst-delete-node` copies the successor into
  the node and then deletes the successor from the right subtree through
  the *generic function*. For an `avl-tree`, that recursive call also runs
  the `:around` method, so the right spine is rebalanced too; the outer
  `:around` call then handles the node itself.
- In `avl-rebalance`, the `minusp` and `plusp` tests (rather than "not
  zero") are what make the delete case, where the heavy child has balance
  0, use a single rotation.
- `avl-check` is deliberately independent of the code it checks: it
  recomputes every height from scratch instead of trusting the stored one.
</details>

<details><summary><code>tests/tree-tests.lisp</code></summary>

```lisp
;;;; tree-tests.lisp --- tests for binary search trees and AVL trees

(in-package :ds-algo/tests)

(def-suite tree-suite :in all-tests :description "BST and AVL tree tests.")
(in-suite tree-suite)

(defun tree-of (class keys &rest initargs)
  "A tree of CLASS holding KEYS, each with the value (list KEY)."
  (let ((tree (apply #'make-instance class initargs)))
    (dolist (k keys tree)
      (tree-insert k (list k) tree))))

(defun max-avl-height (n)
  "The AVL height bound 1.44 * log2(n + 2)."
  (* 1.44 (log (+ n 2) 2)))

;;; Behavior every tree class must have. Each test below loops over both
;;; classes: an AVL tree must pass every test a plain BST passes.

(test tree-starts-empty
  (dolist (class '(bst avl-tree))
    (let ((tree (make-instance class)))
      (is (= 0 (tree-size tree)))
      (is (= 0 (tree-height tree)))
      (is (null (tree-keys tree)))
      (is (null (tree-to-alist tree)))
      (is (equal '(nil nil) (multiple-value-list (tree-find 1 tree))))
      (is (null (tree-delete 1 tree)))
      (signals tree-empty (tree-min tree))
      (signals tree-empty (tree-max tree)))))

(test tree-empty-condition-names-the-tree
  (dolist (class '(bst avl-tree))
    (let* ((tree (make-instance class))
           (c (handler-case (tree-min tree)
                (tree-empty (c) c))))
      (is (eq tree (tree-empty-tree c)))
      (is (plusp (length (princ-to-string c)))))))

(test tree-insert-returns-the-value
  (dolist (class '(bst avl-tree))
    (is (eq :v (tree-insert 1 :v (make-instance class))))))

(test tree-one-element
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5))))
      (is (= 1 (tree-size tree)))
      (is (= 1 (tree-height tree)))
      (is (= 5 (tree-min tree)))
      (is (= 5 (tree-max tree)))
      (is (equal '(5) (tree-keys tree)))
      (is (equal '((5 5)) (tree-to-alist tree))))))

(test tree-find-returns-value-and-found-flag
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5 3 8))))
      (is (equal '((3) t) (multiple-value-list (tree-find 3 tree))))
      (is (equal '(nil nil) (multiple-value-list (tree-find 4 tree)))))))

(test tree-find-distinguishes-a-nil-value-from-a-missing-key
  (dolist (class '(bst avl-tree))
    (let ((tree (make-instance class)))
      (tree-insert 1 nil tree)
      (is (equal '(nil t) (multiple-value-list (tree-find 1 tree))))
      (is (equal '(nil nil) (multiple-value-list (tree-find 2 tree)))))))

(test tree-insert-existing-key-replaces-the-value
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(1 2 3))))
      (tree-insert 2 :new tree)
      (is (= 3 (tree-size tree)))
      (is (eq :new (tree-find 2 tree)))
      (is (equal '(1 2 3) (tree-keys tree))))))

(test tree-keys-and-alist-are-in-order-and-fresh
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5 3 8 1 4 7 9))))
      (is (equal '(1 3 4 5 7 8 9) (tree-keys tree)))
      (is (equal '((1 1) (3 3) (4 4) (5 5)) (subseq (tree-to-alist tree) 0 4)))
      (setf (first (tree-keys tree)) :changed)
      (is (equal '(1 3 4 5 7 8 9) (tree-keys tree)))
      (is (= 1 (tree-min tree)))
      (is (= 9 (tree-max tree))))))

(test tree-honors-a-custom-predicate
  (dolist (class '(bst avl-tree))
    (let ((down (tree-of class '(5 3 8 1) :predicate #'>))
          (words (tree-of class '("pear" "apple" "fig") :predicate #'string<)))
      (is (equal '(8 5 3 1) (tree-keys down)))
      (is (= 8 (tree-min down)))
      (is (= 1 (tree-max down)))
      (is (equal '("apple" "fig" "pear") (tree-keys words)))
      (is (equal '(("fig") t) (multiple-value-list (tree-find "fig" words)))))))

(test tree-delete-leaf-one-child-two-children-and-root
  (dolist (class '(bst avl-tree))
    ;;        5
    ;;      /   \
    ;;     3     8
    ;;    / \   / \
    ;;   1   4 7   9
    (let ((tree (tree-of class '(5 3 8 1 4 7 9))))
      (is (eq t (tree-delete 1 tree)))          ; leaf
      (is (equal '(3 4 5 7 8 9) (tree-keys tree)))
      (is (eq t (tree-delete 3 tree)))          ; one child (4)
      (is (equal '(4 5 7 8 9) (tree-keys tree)))
      (is (eq t (tree-delete 8 tree)))          ; two children (7 and 9)
      (is (equal '(4 5 7 9) (tree-keys tree)))
      (is (eq t (tree-delete 5 tree)))          ; the root
      (is (equal '(4 7 9) (tree-keys tree)))
      (is (= 3 (tree-size tree)))
      (is (null (tree-delete 5 tree)))          ; already gone
      (is (= 3 (tree-size tree))))))

(test tree-delete-everything
  (dolist (class '(bst avl-tree))
    (let ((tree (tree-of class '(5 3 8 1 4 7 9))))
      (dolist (k '(5 1 9 3 8 4 7))
        (is (eq t (tree-delete k tree))))
      (is (= 0 (tree-size tree)))
      (is (= 0 (tree-height tree)))
      (is (null (tree-keys tree)))
      (signals tree-empty (tree-min tree))
      (tree-insert 1 :again tree)
      (is (equal '(1) (tree-keys tree))))))

(test tree-random-operations-match-a-model
  (dolist (class '(bst avl-tree))
    (let ((*random-state* (sb-ext:seed-random-state 11))
          (tree (make-instance class))
          (model (make-hash-table)))
      (dotimes (step 600)
        (let ((key (random 60)))
          (if (< (random 10) 6)
              (progn (tree-insert key step tree)
                     (setf (gethash key model) step))
              (progn (is (eq (nth-value 1 (gethash key model))
                             (tree-delete key tree)))
                     (remhash key model)))))
      (let ((expected (sort (loop for k being the hash-keys of model
                                    using (hash-value v)
                                  collect (cons k v))
                            #'< :key #'car)))
        (is (equal expected (tree-to-alist tree)))
        (is (= (length expected) (tree-size tree)))))))

;;; BST specifics

(test bst-is-not-balanced
  (let ((tree (tree-of 'bst (loop for i from 1 to 100 collect i))))
    (is (= 100 (tree-height tree)))))

(test bst-height-of-a-small-tree
  (is (= 3 (tree-height (tree-of 'bst '(5 3 8 1))))))

(test avl-tree-is-a-bst
  (is (typep (make-instance 'avl-tree) 'bst))
  (is (not (typep (make-instance 'bst) 'avl-tree))))

;;; AVL specifics

(test avl-single-and-double-rotations
  ;; Each of the four imbalance shapes ends up with height 2, not 3.
  (dolist (keys '((3 2 1) (1 2 3) (3 1 2) (1 3 2)))
    (let ((tree (tree-of 'avl-tree keys)))
      (is (= 2 (tree-height tree)))
      (is (equal '(1 2 3) (tree-keys tree)))
      (is (ds-algo::avl-check tree)))))

(test avl-sequential-inserts-stay-balanced
  (let ((tree (make-instance 'avl-tree)))
    (loop for i from 1 to 1023
          do (tree-insert i i tree))
    (is (= 1023 (tree-size tree)))
    (is (= 10 (tree-height tree)))        ; a perfect tree
    (is (ds-algo::avl-check tree))))

(test avl-height-stays-logarithmic
  (let ((*random-state* (sb-ext:seed-random-state 12))
        (tree (make-instance 'avl-tree)))
    (dotimes (i 2000)
      (tree-insert (random 100000) i tree))
    (is (<= (tree-height tree) (max-avl-height (tree-size tree))))
    (is (ds-algo::avl-check tree))))

(test avl-invariants-hold-after-every-random-insert-and-delete
  (let ((*random-state* (sb-ext:seed-random-state 13))
        (tree (make-instance 'avl-tree))
        (model '()))
    (dotimes (step 1500)
      (let ((key (random 200)))
        (if (< (random 10) 6)
            (progn (tree-insert key key tree)
                   (pushnew key model))
            (progn (tree-delete key tree)
                   (setf model (remove key model))))
        (ds-algo::avl-check tree)
        (is (<= (tree-height tree) (max-avl-height (tree-size tree))))))
    (is (equal (sort (copy-list model) #'<) (tree-keys tree)))
    (is (= (length model) (tree-size tree)))))

(test avl-deleting-in-ascending-order-keeps-the-invariant
  (let ((tree (tree-of 'avl-tree (loop for i from 1 to 200 collect i))))
    (loop for i from 1 to 200
          do (is (tree-delete i tree))
             (ds-algo::avl-check tree))
    (is (= 0 (tree-size tree)))))

(test avl-after-method-verifies-when-asked
  ;; With *verify-avl* true, the :after methods run avl-check on every
  ;; insert and delete. Run a workload under it; any violation would signal.
  (let ((ds-algo::*verify-avl* t)
        (*random-state* (sb-ext:seed-random-state 14))
        (tree (make-instance 'avl-tree)))
    (dotimes (i 300)
      (tree-insert (random 100) i tree)
      (tree-delete (random 100) tree))
    (is (ds-algo::avl-check tree))))

(test avl-check-detects-corruption
  ;; The checker is code too: prove it can fail.
  (let ((tree (tree-of 'avl-tree '(1 2 3))))
    (setf (ds-algo::tnode-height (ds-algo::tree-root tree)) 9)
    (signals error (ds-algo::avl-check tree)))
  (let ((tree (tree-of 'avl-tree '(1 2 3))))
    (setf (ds-algo::tnode-key (ds-algo::tree-root tree)) 0)
    (signals error (ds-algo::avl-check tree))))
```
</details>

## Next

[Topic 10](topic-10-trie.md): the trie, a tree with one edge per
character.

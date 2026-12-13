# Topic 10: Trie

A trie (say "try") stores a set of strings as a tree with one edge per
character. Words that start the same way share the same path from the
root, so "which words start with `ca`?" is a walk down two edges followed
by a traversal of whatever is below, with no scan over the whole set. It
is the structure behind autocomplete, spell checkers and routing tables.

For the language, this topic is about **strings as vectors of
characters**, Common Lisp's own **hash tables** (the data structure you
built from scratch in Topic 7, now as a tool), and the sorting and
comparison functions that go with strings.

Read [Topic 9](topic-09-search-trees.md) first if you haven't; this lesson
assumes the project builds and `make test` is green.

## Goals

By the end you will be able to:

- Treat a string as a vector: `char`, `length`, `loop ... across`,
  `coerce`.
- Use CL hash tables: `make-hash-table`, `gethash` and its second value,
  `(setf gethash)`, `remhash`, `hash-table-count`, `maphash`.
- Compare and sort strings with `string<` and `sort`, and say what
  `string<` returns.
- Build a result by walking a tree while carrying the path so far.
- Delete from a tree without leaving dead branches behind.
- Choose `check-type` for public entry points, as in Topic 8.

## What you'll build

All of it in `src/trie.lisp`, exported from `DS-ALGO`:

| Name | Does |
|------|------|
| `trie` | the struct |
| `(make-trie)` | a new, empty trie |
| `(trie-insert word trie)` | add `word` (no effect if present); returns `word` |
| `(trie-contains-p word trie)` | true if exactly `word` was inserted |
| `(trie-prefix-p prefix trie)` | true if some stored word starts with `prefix` |
| `(trie-words-with-prefix prefix trie)` | fresh list of the stored words starting with `prefix`, sorted with `string<` |
| `(trie-words trie)` | fresh list of every stored word, sorted |
| `(trie-delete word trie)` | remove `word` and prune empty branches; `T` if it was present |
| `(trie-size trie)` | number of words |

Words must be strings: anything else is a `type-error`. The trie is
**case sensitive** and stores any character, including non-ASCII.

## Before you start

```sh
make test   # must be green
```

---

## Concepts

### Shape

Insert `car`, `cart` and `cat`. Each node has a table from character to
child, and a flag saying "a word ends here":

```
(root)
  c
  a
  ├─ r  *        "car" ends here
  │  └─ t  *     "cart" ends here
  └─ t  *        "cat" ends here
```

(Each letter is the edge you follow; a `*` is a node whose flag is set.)

The flag is essential. Without it you couldn't tell a stored word from a
prefix: after inserting only `cart`, the path `c-a-r` exists, but `car`
is not a word. That distinction is the difference between
`trie-contains-p` and `trie-prefix-p`.

Looking up a word of length `m` costs `m` steps, independent of how many
words are stored. That is the selling point.

### Strings are vectors

A string is a one-dimensional array of characters, so the sequence
functions work on it, and indexing is O(1):

```lisp
(length "cat")                          ; => 3
(char "cat" 1)                          ; => #\a
(loop for c across "cat" collect c)     ; => (#\c #\a #\t)
(coerce "cat" 'list)                    ; => (#\c #\a #\t)
(coerce '(#\c #\a #\t) 'string)         ; => "cat"
(reverse (coerce "ab" 'list))           ; => (#\b #\a)
```

`char` is the string-specific accessor (Topic 15 compares it with `aref`
and `schar`). Characters are compared with `eql`, which is also what the
default hash table uses, so `#\a` is a fine hash key.

One more thing worth knowing: **a string is not `eql` to a copy of
itself.** `(eql "a" "a")` is not guaranteed to be true. If you need to
compare strings, use `string=` or `equal`.

### Comparing and sorting strings

`string<` compares by character code, and returns a *mismatch index* when
true and `NIL` when false:

```lisp
(string< "app" "apple")    ; => 3      (true: "app" ends first; 3 is where they differ)
(string< "apple" "app")    ; => NIL
(string< "b" "apple")      ; => NIL
(string< "app" "app")      ; => NIL    (equal is not less)
(string< "Cat" "apple")    ; => 0      uppercase letters sort before lowercase
(sort (list "pear" "apple" "app") #'string<)   ; => ("app" "apple" "pear")
```

Any non-`NIL` value counts as true, so `#'string<` works directly as a
predicate. This is the same `predicate` convention as `sort`, `heap` and
`bst`. Remember `sort` on a list is **destructive**: use its return
value, and give it a list you own (not a literal, and not something you
will use again). The words your trie returns are built fresh, so sorting
them in place is safe.

### Hash tables as a tool

You know what a hash table is from Topic 7. CL has them built in:

```lisp
(defvar *h* (make-hash-table))        ; default test is EQL
(setf (gethash #\a *h*) 1)            ; => 1
(gethash #\a *h*)                     ; => 1, T
(gethash #\z *h*)                     ; => NIL, NIL
(hash-table-count *h*)                ; => 1
(maphash (lambda (key value) (format t "~s -> ~s~%" key value)) *h*)
;; #\a -> 1
(remhash #\a *h*)                     ; => T
```

`gethash` returns two values, like `tree-find`: the second says whether
the key was present, which is how you tell a stored `NIL` from a missing
key. `maphash` calls a function on every entry for its side effects, and
**the order is unspecified**, which matters here: the trie's children come
out in no particular order, so the results of any traversal must be
sorted before they are returned.

Giving every node its own hash table, even leaves, is memory-hungry. That
is the real-world cost of this representation (see Going further).

### Walking while remembering the path

To list every word below a node you walk the subtree, and when you reach a
node whose flag is set, the path you took *is* the word. The usual trick
is to pass the path down as an argument. Because `cons`ing onto the front
of a list is O(1) and appending to the end is not, build the path
**reversed** (last character first) and reverse it once at the end:

```lisp
(coerce (reverse '(#\t #\a #\c)) 'string)    ; => "cat"
```

A local recursive function with `labels` (Topic 1) that carries the path
down and pushes finished words onto a list is a good fit.

### `check-type` again

The trie's public functions take a string from a human, so they are the
place to validate with `check-type`, as discussed in Topic 8:

```lisp
(check-type word string)
;; The value of WORD is 42, which is not of type STRING.
;; with the STORE-VALUE restart "Supply a new value for WORD."
```

---

## Setup

1. Create `src/trie.lisp`:

   ```lisp
   ;;;; trie.lisp --- a prefix tree of strings

   (in-package :ds-algo)
   ```

2. Create `tests/trie-tests.lisp`:

   ```lisp
   ;;;; trie-tests.lisp --- tests for the trie

   (in-package :ds-algo/tests)

   (def-suite trie-suite :in all-tests :description "Trie tests.")
   (in-suite trie-suite)
   ```

3. In `ds-algo.asd`, add `(:file "trie")` after `"tree"` and
   `(:file "trie-tests")` after `"tree-tests"`.

4. **Export first.** Add this group to the `:export` list in
   `src/package.lisp` and `C-c C-c` the `defpackage`:

   ```lisp
      ;; trie
      #:trie
      #:make-trie
      #:trie-insert
      #:trie-contains-p
      #:trie-prefix-p
      #:trie-words-with-prefix
      #:trie-words
      #:trie-delete
      #:trie-size
   ```

5. `,reload-system` RET `ds-algo/tests` RET.

---

## Part 1: Insert and contains

**Tests first.** Add a helper and the first tests:

```lisp
(defun trie-of (words)
  "A trie holding WORDS."
  (let ((trie (make-trie)))
    (dolist (w words trie)
      (trie-insert w trie))))

(test trie-starts-empty
  (let ((trie (make-trie)))
    (is (= 0 (trie-size trie)))
    (is (not (trie-contains-p "a" trie)))
    (is (not (trie-contains-p "" trie)))))

(test trie-insert-returns-the-word
  (is (equal "cat" (trie-insert "cat" (make-trie)))))

(test trie-one-word
  (let ((trie (trie-of '("cat"))))
    (is (= 1 (trie-size trie)))
    (is (trie-contains-p "cat" trie))
    (is (not (trie-contains-p "ca" trie)))
    (is (not (trie-contains-p "cats" trie)))
    (is (not (trie-contains-p "dog" trie)))))

(test trie-insert-is-idempotent
  (let ((trie (trie-of '("cat" "cat" "cat"))))
    (is (= 1 (trie-size trie)))))

(test trie-rejects-non-strings
  (let ((trie (make-trie)))
    (signals type-error (trie-insert 42 trie))
    (signals type-error (trie-insert :cat trie))
    (signals type-error (trie-contains-p nil trie))
    (is (= 0 (trie-size trie)))))
```

The helper is not a test and not exported; the test package uses
`DS-ALGO`, so give it a name no library function has.

`C-c C-c` them all; they fail.

**Now implement**, in `src/trie.lisp`:

1. A node struct, `trie-node`, with two slots: `children` (a hash table;
   give the slot a default of `(make-hash-table)`, evaluated afresh for each
   node) and `terminal-p` (the "a word ends here" flag, default `NIL`).
   Use `(:constructor make-trie-node ())`.
2. The trie struct, `trie`, with a `root` (a fresh `trie-node`) and a
   `size` (a fixnum, 0). Constructor `(:constructor make-trie ())`.
   `trie-size` is then the slot accessor, so you don't write it. Give
   both structs docstrings.
3. A helper `trie-find-node` that follows a string from the root and
   returns the node it ends at, or `NIL` if some character has no edge.
   Insert will not use it (it needs to *create* missing nodes), but
   `contains`, `prefix-p` and `words-with-prefix` all start the same way,
   so write the walk once.
4. `trie-insert`: `check-type` first. Then walk from the root; for each
   character, take the existing child or create and store a new one
   (`or` with `setf gethash` does both). At the end, if the final node's
   flag is not already set, set it and add one to the size. Return the
   word.
5. `trie-contains-p`: `check-type`; find the node; true only if it exists
   *and* its flag is set. Make it return exactly `T` or `NIL`, not the flag
   or the node.

**Debugging note.** If `trie-size` goes wrong on duplicates, the bug is
almost always that the size is incremented every time instead of only when
the flag changes. If `make-trie` gives you tries that share words, the
`children` default is shared: check that the initform expression is
evaluated per node, which it is when it is `(make-hash-table)` and not a
variable you defined elsewhere.

**Checkpoint:** all five tests pass.

---

## Part 2: Prefixes, and listing words

**Tests first:**

```lisp
(test trie-contains-is-not-prefix
  (let ((trie (trie-of '("car" "cart"))))
    (is (trie-contains-p "car" trie))
    (is (trie-contains-p "cart" trie))
    (is (not (trie-contains-p "ca" trie)))
    (is (trie-prefix-p "ca" trie))
    (is (trie-prefix-p "car" trie))
    (is (trie-prefix-p "cart" trie))
    (is (not (trie-prefix-p "carts" trie)))
    (is (not (trie-prefix-p "x" trie)))
    (is (trie-prefix-p "" trie))))

(test trie-words-are-sorted
  (let ((trie (trie-of '("pear" "apple" "app" "fig" "apricot" "banana"))))
    (is (= 6 (trie-size trie)))
    (is (equal '("app" "apple" "apricot" "banana" "fig" "pear")
               (trie-words trie)))))

(test trie-words-with-prefix
  (let ((trie (trie-of '("pear" "apple" "app" "fig" "apricot" "banana"))))
    (is (equal '("app" "apple" "apricot") (trie-words-with-prefix "ap" trie)))
    (is (equal '("app" "apple") (trie-words-with-prefix "app" trie)))
    (is (equal '("apple") (trie-words-with-prefix "appl" trie)))
    (is (equal '("fig") (trie-words-with-prefix "fig" trie)))
    (is (null (trie-words-with-prefix "figs" trie)))
    (is (null (trie-words-with-prefix "z" trie)))
    (is (equal (trie-words trie) (trie-words-with-prefix "" trie)))))

(test trie-returns-fresh-strings-and-lists
  (let ((trie (trie-of '("ab" "ac"))))
    (let ((words (trie-words trie)))
      (setf (char (first words) 0) #\z)
      (setf (rest words) nil))
    (is (equal '("ab" "ac") (trie-words trie)))))
```

Add to the empty-trie test:

```lisp
    (is (null (trie-words trie)))
    (is (not (trie-prefix-p "a" trie)))
    (is (not (trie-prefix-p "" trie)))
    (is (null (trie-words-with-prefix "a" trie)))
```

Note the middle one: an empty trie has no stored words at all, so even
the empty prefix answers `NIL`. The rule for `trie-prefix-p` is
"**some stored word** starts with this", not "this path exists".

**Now implement:**

- `trie-prefix-p`: `check-type`; find the node; it is a prefix if the
  node exists and either its flag is set (a word ends exactly here) or it
  has at least one child. (Why is that enough? Because delete, in Part 4,
  will never leave a childless unflagged node behind, other than the root
  of an empty trie. That is also why the empty trie answers no.) Return
  exactly `T` or `NIL`.
- A collector that, given a node and the reversed path to it, returns a
  list of every word at or below that node. Use `labels` and `maphash`
  and build each word with `coerce` ... `'string` from the reversed
  path, as in the Concepts section. The order out of `maphash` is
  arbitrary.
- `trie-words-with-prefix`: `check-type`; find the node for the prefix;
  if there is none, `NIL`; otherwise collect from there, starting the
  reversed path as the *reversed prefix characters*, and `sort` the result
  with `#'string<`.
- `trie-words`: the same as the prefix query with the empty prefix.

**Checkpoint:** all the tests pass.

---

## Part 3: Edge cases

**Tests first.** These are the inputs that tend to break string code:

```lisp
(test trie-empty-string-is-a-word
  (let ((trie (make-trie)))
    (trie-insert "" trie)
    (is (= 1 (trie-size trie)))
    (is (trie-contains-p "" trie))
    (is (equal '("") (trie-words trie)))
    (trie-insert "a" trie)
    (is (equal '("" "a") (trie-words trie)))))

(test trie-is-case-sensitive
  (let ((trie (trie-of '("Cat" "cat"))))
    (is (= 2 (trie-size trie)))
    (is (trie-contains-p "Cat" trie))
    (is (not (trie-contains-p "CAT" trie)))
    (is (equal '("Cat" "cat") (trie-words trie)))))

(test trie-handles-non-ascii
  (let* ((accented (coerce (list #\c #\a #\f (code-char 233)) 'string))
         (greek (coerce (list (code-char 955) #\x) 'string))
         (trie (trie-of (list accented "cafe" greek))))
    (is (trie-contains-p accented trie))
    (is (equal (list "cafe" accented) (trie-words-with-prefix "caf" trie)))
    (is (trie-prefix-p (string (code-char 955)) trie))))
```

The non-ASCII test builds its strings with `code-char` (233 is an
`e` with an acute accent, 955 is a Greek lambda) so the test passes no
matter what encoding your editor and SBCL agree on. You can type the
characters literally if you prefer.

Most of these should pass already if you followed the design. The
empty string is a word whose node is the root; the case-sensitive test
works because characters are compared with `eql`; non-ASCII works because
SBCL's characters are Unicode. If something fails, you've found a real
edge: find out why before changing anything. If all of them pass, convince
yourself they could fail: change `trie-contains-p` to ignore the flag for
a moment and see which tests catch it (then undo).

**Checkpoint:** the whole suite is green.

---

## Part 4: Delete, and the trouble with leaving things behind

Deleting a word is two steps: clear its flag, then **prune**. If you only
clear the flag, a trie where you inserted and deleted `abcd` still has
the nodes `a-b-c-d` hanging there. Memory leaks, but worse, a
sloppy `trie-prefix-p` that only checks that the path exists would say
"yes, a word starts with `abc`" for a word that was deleted.

**Tests first:**

```lisp
(test trie-delete-leaf-and-prunes-the-branch
  (let ((trie (trie-of '("cat" "car"))))
    (is (eq t (trie-delete "cat" trie)))
    (is (= 1 (trie-size trie)))
    (is (not (trie-contains-p "cat" trie)))
    (is (trie-contains-p "car" trie))
    (is (not (trie-prefix-p "cat" trie)))
    (is (trie-prefix-p "ca" trie))))

(test trie-delete-prunes-all-the-way-up
  (let ((trie (trie-of '("a" "abcd"))))
    (is (eq t (trie-delete "abcd" trie)))
    (is (not (trie-prefix-p "ab" trie)))
    (is (not (trie-prefix-p "abc" trie)))
    (is (trie-contains-p "a" trie))
    (is (equal '("a") (trie-words trie)))
    ;; Nothing is left hanging below "a".
    (is (= 0 (hash-table-count
              (ds-algo::trie-node-children
               (gethash #\a (ds-algo::trie-node-children
                             (ds-algo::trie-root trie)))))))))

(test trie-delete-keeps-words-that-share-the-path
  (let ((trie (trie-of '("car" "cart" "carton"))))
    (is (eq t (trie-delete "cart" trie)))
    (is (equal '("car" "carton") (trie-words trie)))
    (is (trie-prefix-p "cart" trie))     ; "carton" still starts with it
    (is (not (trie-contains-p "cart" trie)))
    (is (eq t (trie-delete "car" trie)))
    (is (equal '("carton") (trie-words trie)))))

(test trie-delete-missing-words
  (let ((trie (trie-of '("cart"))))
    (is (null (trie-delete "car" trie)))      ; a prefix, not a word
    (is (null (trie-delete "carts" trie)))    ; longer than any word
    (is (null (trie-delete "dog" trie)))
    (is (= 1 (trie-size trie)))
    (is (trie-contains-p "cart" trie))
    (is (eq t (trie-delete "cart" trie)))
    (is (null (trie-delete "cart" trie)))
    (is (= 0 (trie-size trie)))
    (is (= 0 (hash-table-count (ds-algo::trie-node-children
                                (ds-algo::trie-root trie)))))))
```

and in the empty-string test, deleting `""` clears the flag at the root:

```lisp
    (is (eq t (trie-delete "" trie)))
    (is (not (trie-contains-p "" trie)))
    (is (trie-contains-p "a" trie))
    (is (= 1 (trie-size trie)))
```

Also add `(is (null (trie-delete "a" trie)))` to the empty-trie test and
`(signals type-error (trie-delete 'cat trie))` to the non-strings test.

Two of those tests reach into the structure with `ds-algo::` to count
children. Tests that look inside are brittle, but "no dead branches left
behind" is a property the public API can't show you. Keep such tests few
and comment why.

**Now implement `trie-delete`** (docstring: returns `T` if the word was
present). A good approach is not recursion but a record of the walk:

1. `check-type`, then walk down from the root. As you go, push a pair
   `(parent . char)` for each step onto a list, so the *most recent* step
   is first. If a character has no edge, the word is absent: return `NIL`.
2. At the end, if the final node's flag is not set, the word was a
   prefix and not a word: return `NIL` and change nothing.
3. Clear the flag and subtract one from the size.
4. Walk the recorded list from the deepest step back toward the root. For
   each pair, look at the child it led to: if that child has no flag and
   no children, remove it from its parent's table with `remhash`;
   otherwise stop, since everything above it is still needed.
5. Return `T`.

(For step 4, `loop for (parent . char) in path` destructures each pair,
and `while` ends the loop at the first node you must keep.)

**Checkpoint:** every test passes.

---

## Part 5: A randomized check against a model

Hand-picked words only find the bugs you thought of. This test throws
random short words over a tiny alphabet (so words collide and share
prefixes constantly) at the trie and at a hash table that serves as the
model:

```lisp
(test trie-random-operations-match-a-model
  (let ((*random-state* (sb-ext:seed-random-state 15))
        (trie (make-trie))
        (model (make-hash-table :test #'equal))
        (alphabet "abc"))
    (flet ((random-word ()
             (let ((word (make-string (random 5))))
               (dotimes (i (length word) word)
                 (setf (char word i)
                       (char alphabet (random (length alphabet))))))))
      (dotimes (step 800)
        (let ((word (random-word)))
          (case (random 3)
            (0 (trie-insert word trie)
               (setf (gethash word model) t))
            (1 (is (eq (gethash word model) (trie-delete word trie)))
               (remhash word model))
            (2 (is (eq (and (gethash word model) t)
                       (trie-contains-p word trie)))))))
      (let ((expected (sort (loop for w being the hash-keys of model collect w)
                            #'string<)))
        (is (equal expected (trie-words trie)))
        (is (= (length expected) (trie-size trie)))
        (dolist (prefix '("" "a" "ab" "abc" "b" "ca" "cc"))
          (is (equal (remove-if-not
                      (lambda (w) (and (>= (length w) (length prefix))
                                       (string= prefix w :end2 (length prefix))))
                      expected)
                     (trie-words-with-prefix prefix trie))))))))
```

Things worth noticing in the test itself: the model is a hash table with
`:test #'equal`, because the default `eql` test would treat two equal
strings as different keys; `(random 3)` picks an operation; the final
`remove-if-not` is a deliberately slow, obvious way to compute what
`trie-words-with-prefix` should return, and `:end2` limits the `string=`
comparison to the first `(length prefix)` characters of `w`.

**Checkpoint:** it passes. Then break something (make `trie-delete` skip
the pruning loop) and watch which tests fail, then restore it.

---

## Part 6: Look inside (SLIME tip)

1. At the REPL, in the `DS-ALGO` package, build a small trie:

   ```lisp
   (defvar *tr* (make-trie))
   (dolist (w '("car" "cart" "cat")) (trie-insert w *tr*))
   *tr*
   ;; => #S(TRIE :ROOT #S(TRIE-NODE :CHILDREN #<HASH-TABLE :TEST EQL :COUNT 1 {...}>
   ;;                     :TERMINAL-P NIL)
   ;;            :SIZE 3)
   ```

   (The printed form is shortened by the way structs print; the hash table
   hides its contents. A printed trie is not much help.)
2. `C-c I`, evaluate `*tr*`, and walk it: `RET` on `ROOT`, then on
   `CHILDREN`. SLIME's inspector shows a hash table's entries as
   key and value lines you can follow with `RET`: `#\c`, then the node,
   then its children `#\a`, and so on, down to a node whose `TERMINAL-P`
   is `T`. `l` goes back and `q` quits.
3. Put the cursor on `trie-find-node` in `src/trie.lisp` and press
   `C-c C-w c`. The cross-reference buffer lists everything that calls it:
   `trie-contains-p`, `trie-prefix-p`, `trie-words-with-prefix`. If you
   were about to change its behavior, that is your list of things to
   re-test. `RET` on an entry jumps to it.

---

## Going further

- **`trie-dump`**: a function that prints the trie as an indented outline
  like the picture in Concepts, using `maphash` and sorted children.
  It is the debugging tool this lesson didn't give you; the inspector is
  slow for anything large.
- **Autocomplete with counts**: store a count in each terminal node, and
  write `(trie-top-completions prefix n trie)` returning the `n` most
  frequent words. How does it change `trie-insert`?
- **Longest prefix**: `(trie-longest-prefix string trie)` returns the
  longest stored word that is a prefix of `string` (IP routing works this
  way).
- **Wildcards**: `(trie-match "c?t" trie)` where `?` matches any one
  character. Where does the recursion branch?
- **Memory**: a trie node per character is expensive. Wrap the building
  of a trie and of an `equal` hash table holding the same 10,000 words in
  `time`, and compare the "bytes consed" lines. Then read about *radix
  trees*, which merge chains of single-child nodes.
- **Children in an alist**: for tries over a tiny alphabet, an
  association list per node might beat a hash table. Measure with `time`.

## Definition of done

- [ ] Every name in the table is exported, has a docstring, and has tests.
- [ ] Tests cover: empty trie, one word, shared prefixes, duplicates,
      the empty string, case, non-ASCII, a word that is a prefix of
      another, every `signals`.
- [ ] `trie-contains-p` and `trie-prefix-p` are tested to differ.
- [ ] Delete is tested for a leaf, a word inside another word, a missing
      word, a prefix that is not a word, and pruning.
- [ ] A randomized test compares the trie with a model.
- [ ] All returned words and lists are fresh (a test mutates them).
- [ ] `(:file "trie")` and `(:file "trie-tests")` are in `ds-algo.asd`.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

Add after the previous topic's group:

```lisp
   ;; trie
   #:trie
   #:make-trie
   #:trie-insert
   #:trie-contains-p
   #:trie-prefix-p
   #:trie-words-with-prefix
   #:trie-words
   #:trie-delete
   #:trie-size
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

```lisp
;; in the "ds-algo" system's :components, after "tree"
(:file "trie")

;; in the "ds-algo/tests" system's :components, after "tree-tests"
(:file "trie-tests")
```
</details>

<details><summary><code>src/trie.lisp</code></summary>

```lisp
;;;; trie.lisp --- a prefix tree of strings

(in-package :ds-algo)

(defstruct (trie-node (:constructor make-trie-node ()))
  "One node of a trie: the children reachable by one more character, and
whether the path to this node spells a stored word."
  (children (make-hash-table) :type hash-table)
  (terminal-p nil))

(defstruct (trie (:constructor make-trie ()))
  "A set of strings stored as a tree with one edge per character."
  (root (make-trie-node) :type trie-node)
  (size 0 :type fixnum))

(defun trie-find-node (string trie)
  "Return the node reached by following STRING from the root, or NIL."
  (let ((node (trie-root trie)))
    (loop for char across string
          do (setf node (gethash char (trie-node-children node)))
             (unless node
               (return-from trie-find-node nil)))
    node))

(defun trie-insert (word trie)
  "Add WORD to TRIE. Does nothing if it is already there. Returns WORD."
  (check-type word string)
  (let ((node (trie-root trie)))
    (loop for char across word
          do (setf node
                   (or (gethash char (trie-node-children node))
                       (setf (gethash char (trie-node-children node))
                             (make-trie-node)))))
    (unless (trie-node-terminal-p node)
      (setf (trie-node-terminal-p node) t)
      (incf (trie-size trie))))
  word)

(defun trie-contains-p (word trie)
  "True if WORD itself was inserted into TRIE (not just a longer word
that starts with it)."
  (check-type word string)
  (let ((node (trie-find-node word trie)))
    (and node (trie-node-terminal-p node) t)))

(defun trie-prefix-p (prefix trie)
  "True if some word stored in TRIE starts with PREFIX. A word is a prefix
of itself."
  (check-type prefix string)
  (let ((node (trie-find-node prefix trie)))
    (and node
         (or (trie-node-terminal-p node)
             (plusp (hash-table-count (trie-node-children node))))
         t)))

(defun trie-collect (node reversed-chars)
  "Return a list of every word at or below NODE, given that the path to NODE
spells REVERSED-CHARS (a list of characters, last one first). Unsorted."
  (let ((words '()))
    (labels ((walk (node reversed-chars)
               (when (trie-node-terminal-p node)
                 (push (coerce (reverse reversed-chars) 'string) words))
               (maphash (lambda (char child)
                          (walk child (cons char reversed-chars)))
                        (trie-node-children node))))
      (walk node reversed-chars))
    words))

(defun trie-words-with-prefix (prefix trie)
  "Return a fresh list of the words in TRIE that start with PREFIX, sorted
with STRING<."
  (check-type prefix string)
  (let ((node (trie-find-node prefix trie)))
    (when node
      (sort (trie-collect node (reverse (coerce prefix 'list)))
            #'string<))))

(defun trie-words (trie)
  "Return a fresh list of every word in TRIE, sorted with STRING<."
  (trie-words-with-prefix "" trie))

(defun trie-delete (word trie)
  "Remove WORD from TRIE, and any branch left holding no words.
Returns T if WORD was present, NIL otherwise."
  (check-type word string)
  (let ((path '())                      ; (parent . char) pairs, deepest first
        (node (trie-root trie)))
    (loop for char across word
          do (let ((child (gethash char (trie-node-children node))))
               (unless child
                 (return-from trie-delete nil))
               (push (cons node char) path)
               (setf node child)))
    (unless (trie-node-terminal-p node)
      (return-from trie-delete nil))
    (setf (trie-node-terminal-p node) nil)
    (decf (trie-size trie))
    ;; Walk back up, cutting off nodes that no longer lead to any word.
    (loop for (parent . char) in path
          for child = (gethash char (trie-node-children parent))
          while (and (not (trie-node-terminal-p child))
                     (zerop (hash-table-count (trie-node-children child))))
          do (remhash char (trie-node-children parent)))
    t))
```

Notes:

- `(and node (trie-node-terminal-p node) t)` ends in `t` so the function
  returns exactly `T` or `NIL`, not the flag's value or the node.
- `trie-collect` is called with the *reversed* prefix characters, so words
  below the prefix come out spelled correctly after a single `reverse`.
- `trie-delete` records `(parent . char)` pairs instead of recursing, so
  pruning is a loop over that list. The loop uses `for child =` with no
  `then`, which re-evaluates the form on every iteration; `while` stops it
  at the first node that must stay.
</details>

<details><summary><code>tests/trie-tests.lisp</code></summary>

```lisp
;;;; trie-tests.lisp --- tests for the trie

(in-package :ds-algo/tests)

(def-suite trie-suite :in all-tests :description "Trie tests.")
(in-suite trie-suite)

(defun trie-of (words)
  "A trie holding WORDS."
  (let ((trie (make-trie)))
    (dolist (w words trie)
      (trie-insert w trie))))

(test trie-starts-empty
  (let ((trie (make-trie)))
    (is (= 0 (trie-size trie)))
    (is (null (trie-words trie)))
    (is (not (trie-contains-p "a" trie)))
    (is (not (trie-contains-p "" trie)))
    (is (not (trie-prefix-p "a" trie)))
    (is (not (trie-prefix-p "" trie)))
    (is (null (trie-words-with-prefix "a" trie)))
    (is (null (trie-delete "a" trie)))))

(test trie-insert-returns-the-word
  (is (equal "cat" (trie-insert "cat" (make-trie)))))

(test trie-one-word
  (let ((trie (trie-of '("cat"))))
    (is (= 1 (trie-size trie)))
    (is (trie-contains-p "cat" trie))
    (is (not (trie-contains-p "ca" trie)))
    (is (not (trie-contains-p "cats" trie)))
    (is (not (trie-contains-p "dog" trie)))
    (is (equal '("cat") (trie-words trie)))))

(test trie-contains-is-not-prefix
  (let ((trie (trie-of '("car" "cart"))))
    (is (trie-contains-p "car" trie))
    (is (trie-contains-p "cart" trie))
    (is (not (trie-contains-p "ca" trie)))
    (is (trie-prefix-p "ca" trie))
    (is (trie-prefix-p "car" trie))
    (is (trie-prefix-p "cart" trie))
    (is (not (trie-prefix-p "carts" trie)))
    (is (not (trie-prefix-p "x" trie)))
    (is (trie-prefix-p "" trie))))

(test trie-insert-is-idempotent
  (let ((trie (trie-of '("cat" "cat" "cat"))))
    (is (= 1 (trie-size trie)))
    (is (equal '("cat") (trie-words trie)))))

(test trie-words-are-sorted
  (let ((trie (trie-of '("pear" "apple" "app" "fig" "apricot" "banana"))))
    (is (= 6 (trie-size trie)))
    (is (equal '("app" "apple" "apricot" "banana" "fig" "pear")
               (trie-words trie)))))

(test trie-words-with-prefix
  (let ((trie (trie-of '("pear" "apple" "app" "fig" "apricot" "banana"))))
    (is (equal '("app" "apple" "apricot") (trie-words-with-prefix "ap" trie)))
    (is (equal '("app" "apple") (trie-words-with-prefix "app" trie)))
    (is (equal '("apple") (trie-words-with-prefix "appl" trie)))
    (is (equal '("fig") (trie-words-with-prefix "fig" trie)))
    (is (null (trie-words-with-prefix "figs" trie)))
    (is (null (trie-words-with-prefix "z" trie)))
    (is (equal (trie-words trie) (trie-words-with-prefix "" trie)))))

(test trie-returns-fresh-strings-and-lists
  (let ((trie (trie-of '("ab" "ac"))))
    (let ((words (trie-words trie)))
      (setf (char (first words) 0) #\z)
      (setf (rest words) nil))
    (is (equal '("ab" "ac") (trie-words trie)))))

(test trie-empty-string-is-a-word
  (let ((trie (make-trie)))
    (trie-insert "" trie)
    (is (= 1 (trie-size trie)))
    (is (trie-contains-p "" trie))
    (is (equal '("") (trie-words trie)))
    (trie-insert "a" trie)
    (is (equal '("" "a") (trie-words trie)))
    (is (eq t (trie-delete "" trie)))
    (is (not (trie-contains-p "" trie)))
    (is (trie-contains-p "a" trie))
    (is (= 1 (trie-size trie)))))

(test trie-is-case-sensitive
  (let ((trie (trie-of '("Cat" "cat"))))
    (is (= 2 (trie-size trie)))
    (is (trie-contains-p "Cat" trie))
    (is (not (trie-contains-p "CAT" trie)))
    (is (equal '("Cat" "cat") (trie-words trie)))))

(test trie-handles-non-ascii
  (let* ((accented (coerce (list #\c #\a #\f (code-char 233)) 'string))
         (greek (coerce (list (code-char 955) #\x) 'string))
         (trie (trie-of (list accented "cafe" greek))))
    (is (trie-contains-p accented trie))
    (is (equal (list "cafe" accented) (trie-words-with-prefix "caf" trie)))
    (is (trie-prefix-p (string (code-char 955)) trie))))

(test trie-delete-leaf-and-prunes-the-branch
  (let ((trie (trie-of '("cat" "car"))))
    (is (eq t (trie-delete "cat" trie)))
    (is (= 1 (trie-size trie)))
    (is (not (trie-contains-p "cat" trie)))
    (is (trie-contains-p "car" trie))
    (is (not (trie-prefix-p "cat" trie)))
    (is (trie-prefix-p "ca" trie))))

(test trie-delete-prunes-all-the-way-up
  (let ((trie (trie-of '("a" "abcd"))))
    (is (eq t (trie-delete "abcd" trie)))
    (is (not (trie-prefix-p "ab" trie)))
    (is (not (trie-prefix-p "abc" trie)))
    (is (trie-contains-p "a" trie))
    (is (equal '("a") (trie-words trie)))
    ;; Nothing is left hanging below "a".
    (is (= 0 (hash-table-count
              (ds-algo::trie-node-children
               (gethash #\a (ds-algo::trie-node-children
                             (ds-algo::trie-root trie)))))))))

(test trie-delete-keeps-words-that-share-the-path
  (let ((trie (trie-of '("car" "cart" "carton"))))
    (is (eq t (trie-delete "cart" trie)))
    (is (equal '("car" "carton") (trie-words trie)))
    (is (trie-prefix-p "cart" trie))     ; "carton" still starts with it
    (is (not (trie-contains-p "cart" trie)))
    (is (eq t (trie-delete "car" trie)))
    (is (equal '("carton") (trie-words trie)))))

(test trie-delete-missing-words
  (let ((trie (trie-of '("cart"))))
    (is (null (trie-delete "car" trie)))      ; a prefix, not a word
    (is (null (trie-delete "carts" trie)))    ; longer than any word
    (is (null (trie-delete "dog" trie)))
    (is (= 1 (trie-size trie)))
    (is (trie-contains-p "cart" trie))
    (is (eq t (trie-delete "cart" trie)))
    (is (null (trie-delete "cart" trie)))
    (is (= 0 (trie-size trie)))
    (is (= 0 (hash-table-count (ds-algo::trie-node-children
                                (ds-algo::trie-root trie)))))))

(test trie-rejects-non-strings
  (let ((trie (make-trie)))
    (signals type-error (trie-insert 42 trie))
    (signals type-error (trie-insert :cat trie))
    (signals type-error (trie-contains-p nil trie))
    (signals type-error (trie-prefix-p 1 trie))
    (signals type-error (trie-words-with-prefix #\a trie))
    (signals type-error (trie-delete 'cat trie))
    (is (= 0 (trie-size trie)))))

(test trie-random-operations-match-a-model
  (let ((*random-state* (sb-ext:seed-random-state 15))
        (trie (make-trie))
        (model (make-hash-table :test #'equal))
        (alphabet "abc"))
    (flet ((random-word ()
             (let ((word (make-string (random 5))))
               (dotimes (i (length word) word)
                 (setf (char word i)
                       (char alphabet (random (length alphabet))))))))
      (dotimes (step 800)
        (let ((word (random-word)))
          (case (random 3)
            (0 (trie-insert word trie)
               (setf (gethash word model) t))
            (1 (is (eq (gethash word model) (trie-delete word trie)))
               (remhash word model))
            (2 (is (eq (and (gethash word model) t)
                       (trie-contains-p word trie)))))))
      (let ((expected (sort (loop for w being the hash-keys of model collect w)
                            #'string<)))
        (is (equal expected (trie-words trie)))
        (is (= (length expected) (trie-size trie)))
        ;; Every stored word is also a prefix, and prefix queries agree
        ;; with a filter over the model.
        (dolist (prefix '("" "a" "ab" "abc" "b" "ca" "cc"))
          (is (equal (remove-if-not
                      (lambda (w) (and (>= (length w) (length prefix))
                                       (string= prefix w :end2 (length prefix))))
                      expected)
                     (trie-words-with-prefix prefix trie))))))))
```
</details>

## Next

[Topic 11](topic-11-union-find.md): union-find, and making code fast
with declarations and the profiler.

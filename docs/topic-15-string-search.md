# Topic 15: String search

Find every place a short *pattern* occurs inside a long *text*. It is the
job behind `grep`, a text editor's find box, and the DNA-matching code in a
genetics lab, and it has a famously simple solution that is slow in the
worst case, and two cleverer ones that are not.

You'll write three searchers (naive, Knuth-Morris-Pratt, and Rabin-Karp)
that must all return exactly the same answers, and test them against each
other. Then you'll look at the part Lisp makes especially visible: what
the compiler can do with a string once you tell it exactly what kind of
string it is, measured with `time`.

Read the [introduction](introduction.md) if you haven't. This lesson needs
nothing beyond the basics, but it builds on the habit from Topics 11 and 14
of checking a fast algorithm against a slow, obviously correct one.

## Goals

By the end you will be able to:

- Explain why naive search is O(n times m) in the worst case, and how KMP
  and Rabin-Karp each avoid it.
- Build the KMP prefix table and explain what each entry means.
- Use a rolling hash with modular arithmetic, and say why you must still
  compare characters when the hashes match.
- Explain the difference between `char`, `schar` and `aref`, and what a
  `simple-string` declaration promises the compiler.
- Benchmark with `time` and read the result without fooling yourself.
- Read a type error in the SLIME debugger and find the offending value.

## What you'll build

In `src/strings.lisp`, package `DS-ALGO`. Every search returns a **list of
the start indices of every match, ascending, overlapping matches
included**. The empty pattern matches at every index from 0 to the length
of the text (so, `(length text)` + 1 matches).

| Name | Does |
|------|------|
| `(naive-search pattern text)` | Tries every alignment |
| `(kmp-search pattern text)` | Knuth-Morris-Pratt, O(n + m) |
| `(rabin-karp-search pattern text &key (modulus 1000000007))` | Rolling hash, verified; `modulus` is for testing collisions |
| `(kmp-prefix-table pattern)` | The KMP table: a vector the same length as `pattern` |

Decisions made for you:

- Matching is case-sensitive and compares characters with `char=`.
- All three accept any kind of string (simple or not, `base-char` or full
  Unicode).
- A pattern longer than the text has no matches: `NIL`.
- `rabin-karp-search` checks that `modulus` is a positive integer
  (`check-type`).

## Before you start

```sh
make test     # green, with Topics 0 to 14 done
```

---

## Concepts

### Strings are vectors of characters

A string is a one-dimensional array whose elements are characters, so
everything you know about vectors applies:

```lisp
(length "hello")             ; => 5
(char "hello" 1)             ; => #\e
(aref "hello" 1)             ; => #\e
(subseq "hello" 1 3)         ; => "el"
(string= "hello" "help" :end1 3 :end2 3)   ; => T   (compare a part)
```

Three accessors read one character:

- **`aref`** works on any array.
- **`char`** works on any string.
- **`schar`** works only on a *simple* string.

What is a **simple** string? One that is not adjustable, has no fill
pointer, and isn't displaced to another array: a plain, fixed block of
characters. Almost every string you meet is simple: literals, `subseq`
results, `format nil`, `string-upcase`. A string with a fill pointer
(made with `make-array ... :fill-pointer`) is *not*:

```lisp
(simple-string-p "abc")                                 ; => T
(simple-string-p (make-array 3 :element-type 'character
                               :adjustable t :fill-pointer 3
                               :initial-element #\a))   ; => NIL
(stringp (make-array 3 :element-type 'character
                       :adjustable t :fill-pointer 3
                       :initial-element #\a))           ; => T
```

Why do the three exist at all? Speed. `char` has to check at run time which
kind of string it was handed (simple? adjustable? displaced?) before it
can find the element. `schar` skips that check.

Here's the important and slightly surprising part: **the function you
pick matters much less than what the compiler knows.** If you tell SBCL
the argument is a `simple-string`, it generates direct memory reads for
`aref`, `char` and `schar` alike. If you don't, all three go through a
slow generic path. You'll measure this in Part 4.

### Type declarations as promises

You met `declare` in Topics 8 and 11:

```lisp
(defun count-chars (s)
  (declare (simple-string s))
  (length s))
```

A `declare` is a *promise* from you to the compiler. In SBCL at its
default settings the promise is *checked* when the function is entered, so
a lie produces an error rather than a crash:

```lisp
(count-chars "hello")     ; => 5
(count-chars (make-array 3 :element-type 'character
                           :adjustable t :fill-pointer 3
                           :initial-element #\a))
;; The value "aaa" is not of type SIMPLE-STRING when binding S
```

That is both a protection and a design problem. Your search functions
should accept any string, but the fast code wants a simple one. The usual
answer: **convert at the door**. `(coerce x 'simple-string)` returns `x`
itself, at no cost, if it is already simple, and copies it into a simple
string otherwise. Inside, you can then declare freely.

### Characters and `char-code`

A character is a distinct type, not a small integer, but each has a
numeric code:

```lisp
(char-code #\a)        ; => 97
(char-code #\A)        ; => 65
(code-char 955)        ; => #\GREEK_SMALL_LETTER_LAMDA
```

SBCL characters are Unicode, so codes go up to 1,114,111 (`char-code-limit`
is 1,114,112). `char-code` turns a character into a number you can do
arithmetic on, which is what a hash function wants.

### `mod`, and negative numbers

Hashing is done "modulo a prime", keeping numbers small. Lisp has two
remainder functions and they disagree on negatives:

```lisp
(mod 7 5)       ; => 2
(mod -3 5)      ; => 2    always between 0 and 4
(rem -3 5)      ; => -3   takes the sign of the dividend
```

`mod` always lands in `[0, modulus)` for a positive modulus, which is what
you want. SBCL integers don't overflow (they become bignums), so you can't
corrupt a hash by multiplying too much, but you can make it slow; taking
`mod` after every step keeps the numbers small enough for fast fixnum
arithmetic.

### The three algorithms

**Naive.** For every start position, compare the pattern with the text one
character at a time, stop at the first mismatch. Simple, and fine for
ordinary text where mismatches come early. The worst case is a text like
`aaaaaaaaaaaa...` and a pattern like `aaab`: every alignment matches the
first few characters before failing. That's O(n times m).

**Knuth-Morris-Pratt (KMP).** The naive search throws away what it learned
from a partial match. Suppose you've matched `"abab"` of the pattern
`"ababc"` against the text and the next character is wrong. You know the
last four text characters are `abab`, so you know the *next* alignment
worth trying begins at the text's `ab`; there's no need to look at those
characters again. The **prefix table** says, for each prefix of the
pattern, how far you can safely fall back.

`table[i]` is the length of the longest *proper* prefix of `pattern[0..i]`
(shorter than the whole thing) that is also a *suffix* of it. For
`"ABABCABAB"`:

```
index:    0 1 2 3 4 5 6 7 8
pattern:  A B A B C A B A B
table:    0 0 1 2 0 1 2 3 4
```

Take index 7 (`ABABCABA`): the prefix `ABA` is also its suffix, length 3.
The searcher keeps `k`, the number of pattern characters currently matched.
On each text character: while `k > 0` and the next pattern character
doesn't match, fall back with `k = table[k-1]`. If the character now
matches, `k` grows by one. When `k` equals the pattern length you have a
match ending here (its start is `i - m + 1`); then fall back one step,
`k = table[k-1]`, to find overlapping matches. The text index never moves
backward, so the total work is O(n); building the table is the same loop
run on the pattern itself, O(m).

**Rabin-Karp.** Give every window of `m` characters of the text a number (a
*hash*), and compare it with the pattern's hash. Only when the numbers are
equal do you look at the characters. The trick is a **rolling hash**: treat
the window as a number in base 256 (or any base), where the characters'
codes are the digits:

```
hash("abc") = 97 * 256^2 + 98 * 256 + 99 = 6,382,179
```

Moving the window one step right means removing the leading digit,
shifting, and adding a new last digit:

```
new = (old - code(out) * 256^(m-1)) * 256 + code(in)
```

All of it modulo a big prime, so the numbers stay small. Different strings
can have the same hash (a *collision*), so a hash match is only a
*candidate*; you confirm it by comparing the characters. That makes the
answer always right and the speed *usually* O(n + m). Its real strength is
not single patterns, but searching for many patterns at once.

---

## Setup

1. Create `src/strings.lisp` starting with `(in-package :ds-algo)`.
2. Add `(:file "strings")` to the `ds-algo` system and `(:file
   "strings-tests")` to `ds-algo/tests`, after the last entry of each.
3. Create `tests/strings-tests.lisp`:

   ```lisp
   (in-package :ds-algo/tests)

   (def-suite strings-suite :in all-tests :description "String search tests.")
   (in-suite strings-suite)
   ```

4. Export under `;; string search`: `#:naive-search`, `#:kmp-search`,
   `#:rabin-karp-search`, `#:kmp-prefix-table`.

---

## Part 1: Naive search

### Tests first

All three searches must behave identically, so write the tests once and
run them over a *list of searchers*. Put this at the top of
`tests/strings-tests.lisp`:

```lisp
(defparameter *searchers* '(naive-search)
  "Names of the search functions. Each takes (pattern text) and returns the
same list of start indices.")

(defmacro for-each-searcher ((var) &body body)
  "Run BODY once per search function, with VAR bound to it."
  `(dolist (,var *searchers*)
     ,@body))
```

(Another small macro! `,var` and `,@body`, just like Topic 14. It's safe
here: `var` is the *caller's* variable, so nothing is captured. You'll add
the other two names to the list as you write them; recompile the
`defparameter` each time. `funcall` accepts a function's name as well as
the function itself, so a name that isn't defined yet is only a problem
when it is actually called.)

Then:

```lisp
(test search-finds-one-match
  (for-each-searcher (search-fn)
    (is (equal '(4) (funcall search-fn "dog" "the dog sat")))
    (is (equal '(0) (funcall search-fn "the" "the dog sat")))
    (is (equal '(8) (funcall search-fn "sat" "the dog sat")))))

(test search-finds-overlapping-matches
  (for-each-searcher (search-fn)
    (is (equal '(0 1 2) (funcall search-fn "aa" "aaaa")))
    (is (equal '(0 2 4) (funcall search-fn "aba" "abababa")))
    (is (equal '(0 1 2 3) (funcall search-fn "a" "aaaa")))))
```

and more of the same shape:

- No match: absent pattern, empty text, pattern longer than the text. All
  return `NIL`.
- Edge cases: pattern equals the whole text; one-character texts.
- **The empty pattern**: `(funcall search-fn "" "abc")` is `(0 1 2 3)`, and
  with an empty text it is `(0)`.
- Case-sensitivity: `"DOG"` doesn't match `"the dog sat"`.
- **Non-ASCII**: `"λx"` in `"a λλx λx"` is at `(3 6)`; `"é"` in `"café"` is
  at `(3)`; `"日本"` in `"日本日本"` is at `(0 2)`. (SBCL reads source
  files as UTF-8 by default, so these literals are fine.)
- **A reference to compare against.** The most important test: write the
  slow, obviously correct answer using CL's own `string=`, and compare
  random inputs. A small alphabet makes matches likely.

  ```lisp
  (defun reference-search (pattern text)
    "The slow, obviously correct answer, built on CL's STRING=."
    (loop for start from 0 to (- (length text) (length pattern))
          when (string= pattern text :start2 start
                                     :end2 (+ start (length pattern)))
            collect start))

  (defun random-text (length alphabet)
    (let ((s (make-string length)))
      (dotimes (i length s)
        (setf (char s i) (char alphabet (random (length alphabet)))))))

  (test search-matches-the-reference-on-random-strings
    (let ((*random-state* (sb-ext:seed-random-state 41)))
      (dotimes (i 300)
        (let ((pattern (random-text (random 5) "ab"))
              (text (random-text (random 30) "ab")))
          (for-each-searcher (search-fn)
            (is (equal (reference-search pattern text)
                       (funcall search-fn pattern text))))))))
  ```

  (`reference-search` is itself a naive search. That's the point: it's
  short enough to trust. When a fast search disagrees with it, the fast
  one is wrong.)

### Implement

`naive-search` in `src/strings.lisp`: for each start index from 0 through
`(- (length text) (length pattern))`, collect the index if all the
characters match. `loop` with `when ... collect` and a nested `loop` using
`always` does it in a few lines. Note what happens when the pattern is
longer than the text: the upper bound is negative, so the loop does zero
iterations, and the result is `NIL` for free. And the empty pattern: an
`always` over zero characters is true, so every index matches. Use plain
`char` for now, and no declarations.

**Checkpoint:** the tests pass with `*searchers*` as `'(naive-search)`.

---

## Part 2: Knuth-Morris-Pratt

### Tests first

Add `kmp-search` to `*searchers*` and recompile the `defparameter`. The
shared tests now fail for KMP. Then test the table directly:

```lisp
(test kmp-prefix-table-known-answers
  (is (equalp #() (kmp-prefix-table "")))
  (is (equalp #(0) (kmp-prefix-table "a")))
  (is (equalp #(0 0 0) (kmp-prefix-table "abc")))
  (is (equalp #(0 1 2 3) (kmp-prefix-table "aaaa")))
  (is (equalp #(0 0 1 2 0 1 2 3 4) (kmp-prefix-table "ABABCABAB")))
  (is (equalp #(0 0 1 0 1 2 3) (kmp-prefix-table "abacaba"))))
```

(`equalp` compares vectors element by element, whatever their element
type, so `#(0 1)` equals a specialized array of fixnums.) And test the
table against its *definition*: for random patterns, for each index
`end`, find the longest proper prefix of `pattern[0..end]` that is also a
suffix of it by trying lengths from `end` down to 1 with `string=` and
its `:end1`, `:start2`, `:end2` arguments, and compare with what the table
holds. It's a brute-force oracle for the clever table.

### Implement

`kmp-prefix-table`: a `make-array` of `m` zeros (`:element-type 'fixnum`
makes it a specialized array of small integers), a `k` starting at 0, and
a loop over `i` from 1 below `m`. For each `i`: while `k` is positive and
`pattern[i]` differs from `pattern[k]`, set `k` to `table[k-1]`; if they
now match, increment `k`; store `k` at `table[i]`.

`kmp-search`: handle the empty pattern first (every index 0 to `n`);
otherwise build the table and run the loop described in Concepts. Use
`push` for matches and `nreverse` at the end. After recording a match,
fall back one step so overlapping matches are found: `aa` in `aaaa` must
give `(0 1 2)`.

If a test fails, don't stare at the algorithm. Take the *smallest* failing
input (`(kmp-search "aa" "aaaa")`), and `trace` `kmp-prefix-table` or step
through by hand with the table in front of you.

**Checkpoint:** all tests pass with `kmp-search` in the list.

---

## Part 3: Rabin-Karp

### Tests first

Add `rabin-karp-search` to `*searchers*`. Then the part specific to this
algorithm: hash *collisions*. With a huge modulus they almost never
happen, so the check "compare characters when the hashes match" is never
exercised. With a **tiny** modulus nearly every window collides with the
pattern, so correctness rests *entirely* on that check:

```lisp
(test rabin-karp-survives-hash-collisions
  ;; With a tiny modulus almost every window collides with the pattern, so
  ;; the character-by-character check is what keeps the answer right.
  (let ((*random-state* (sb-ext:seed-random-state 44)))
    (dolist (modulus '(1 2 7 13))
      (dotimes (i 100)
        (let ((pattern (random-text (random 5) "abc"))
              (text (random-text (random 40) "abc")))
          (is (equal (reference-search pattern text)
                     (rabin-karp-search pattern text :modulus modulus))))))))
```

(That's why the function has a `:modulus` keyword: so a test can turn the
hash into a bad one on purpose. With modulus 1, every hash is 0.) Also:

- A modulus of 0 `signals type-error` (that's what `check-type` signals).
- A long text of 5000 `z`s with a single `a` at index 4990: `"az"` is found
  at `(4990)` and `"za"` at `(4989)`. This catches rolling-update bugs
  that only show up after many steps.

### Implement

1. Handle the empty pattern (all indices) and `m > n` (`NIL`) first.
2. Compute `high`, base to the power `m - 1`, modulo `modulus`, by
   repeated multiplication. (You can use `expt` and `mod` on the result;
   but the loop keeps numbers small.)
3. Compute the hash of the pattern and of the first window with the same
   loop: `(mod (+ (* hash base) (char-code c)) modulus)` for each
   character. Use base 256.
4. For each start index: if the window hash equals the pattern hash **and**
   the characters really match, collect the index. Then, unless this was
   the last window, roll the hash: subtract the leaving character's
   contribution (`(char-code out)` times `high`), multiply by the base, add
   the entering character, take `mod`.

Because `(mod x m)` is never negative, you don't need to special-case the
subtraction going below zero.

You need a "do the characters really match at this position" helper in two
places (naive search and Rabin-Karp's confirmation). Pull it out into one
small internal function, `match-at-p`, and use it in both. You'll also want
a small helper for "the list of all indices", used by the empty-pattern
case in both KMP and Rabin-Karp.

**Checkpoint:** all search tests pass with all three searchers in the list.

---

## Part 4: Types, and measuring them

Everything so far uses plain `char` with no declarations. It works. Now
see what that costs.

### Benchmark harness

Do this at the REPL (in `DS-ALGO/TESTS`; scratch work, not a file). It's
the worst case for naive search: a long text of `a`s with one `b` in the
middle, and a pattern of many `a`s ending in `b`.

```lisp
(defparameter *text*
  (let ((s (make-string 1000000 :initial-element #\a)))
    (setf (char s 500000) #\b)
    s))
(defparameter *pattern*
  (concatenate 'string (make-string 300 :initial-element #\a) "b"))

(time (naive-search *pattern* *text*))
(time (kmp-search *pattern* *text*))
(time (rabin-karp-search *pattern* *text*))
```

Each returns `(499700)`: the pattern ends at the `b`. Look at the
`Evaluation took` block: *real time*, *bytes consed*, and cycles. On the
machine this lesson was written on, with the undeclared `char` code:

| Search | Time |
|--------|------|
| naive | about 0.85 seconds |
| KMP | about 12 milliseconds |
| Rabin-Karp | about 9 milliseconds |

Your numbers will differ, but the ratios should be recognizable: naive does
about 300 comparisons for nearly every one of the million alignments
(roughly 300 million), KMP looks at each text character about once.

**Benchmarking cautions.**

- Run each `time` form two or three times and ignore the first: caches
  and the garbage collector make a single run noisy.
- Trust ratios, not absolute numbers.
- Make the measured work big enough (this one takes about a second) that a
  few milliseconds of noise doesn't matter. For something fast, wrap it in
  `(dotimes (i 100) ...)`.
- A function that finishes in "0.000 seconds" has told you nothing.
- On ordinary text with *no* long partial matches the naive search is not
  slow at all. Try 5 million characters of random lowercase text and the
  pattern `"needle"`: on the lesson's machine all three searchers finished
  in under 40 milliseconds, and the naive search (about 18 ms) beat
  Rabin-Karp (about 38 ms). The worst case matters when the data is
  adversarial or repetitive, not on average.

### Test first: any string in, any string out

Before declaring anything, add a test that the searchers accept every
kind of string. It passes today; it is a guard for the next step.

```lisp
(test search-accepts-any-kind-of-string
  (let ((base (coerce "the dog sat" 'simple-base-string))
        (fancy (make-array 11 :element-type 'character :adjustable t
                              :fill-pointer 11
                              :initial-contents "the dog sat")))
    (for-each-searcher (search-fn)
      (is (equal '(4) (funcall search-fn "dog" base)))
      (is (equal '(4) (funcall search-fn "dog" fancy)))
      (is (equal '(4) (funcall search-fn (coerce "dog" 'simple-base-string)
                               fancy))))))
```

`simple-base-string` is the compact string type for characters up to code
127; `fancy` is adjustable with a fill pointer, so it is *not* simple.

### Declare, and watch it break

1. In `naive-search`, add `(declare (simple-string pattern text))` at the
   top of the function body. Recompile it and run `(run! 'strings-suite)`.
   `search-accepts-any-kind-of-string` fails in the debugger:

   ```
   The value
     "the dog sat"
   is not of type
     SIMPLE-STRING
   when binding TEXT
   ```

2. **Use the debugger.** In the `*sldb*` buffer, find the frame for
   `NAIVE-SEARCH`, press `t` to show its locals (`PATTERN`, `TEXT`), and
   `e` to evaluate `(list (simple-string-p text) (type-of text) (length
   text))` in that frame. You'll see `NIL`, `(VECTOR CHARACTER 11)` and
   `11`: a string with a fill pointer. The compiler believed your promise,
   and you broke it. Abort with `a`.
3. Fix it by converting at the door: bind new local variables
   `pattern` and `text` to the `coerce` of the arguments to
   `'simple-string`, and put the `declare` on *those*. For a string that
   is already simple, `coerce` returns the same object; there's no copying
   on the usual path.
4. Replace `char` with `schar` on the declared strings. Do the same to
   `kmp-prefix-table`, `kmp-search`, and `rabin-karp-search`, and to your
   `match-at-p` helper (declare its arguments, plus `(fixnum start)`;
   `declare` goes right after the docstring). Declare `m` and `n` (the
   lengths) and `k` as `fixnum` where you've named them.

   One edge to know: `kmp-prefix-table` is exported, so it also takes any
   string and coerces.

5. Rerun the benchmark. On the machine this lesson was written on:

   | Search | Undeclared `char` | Declared `simple-string` and `schar` |
   |--------|---------|---------|
   | naive | about 0.85 s | about 0.27 s |
   | KMP | about 12 ms | about 3 ms |
   | Rabin-Karp | about 9 ms | about 8 ms |

   The naive and KMP searches got about **three to four times faster** from
   the declarations alone: that's the difference between a generic lookup
   (find out the string's kind, then fetch) and a direct memory read.
   Rabin-Karp barely moved: its time is dominated by arithmetic and `mod`,
   not by character fetches. (If you wrote `aref` instead of `char` in the
   undeclared version, the naive search takes about 1.5 s: the fully
   generic path is slower still.)

6. **`char` versus `schar`, honestly.** Change one `schar` back to `char`
   in `match-at-p`, rerun the benchmark. Is there any difference? There
   shouldn't be: once the compiler knows the argument is a `simple-string`,
   `char`, `schar` and `aref` all compile to the same instruction. The
   win is the type information, not the function you pick.

**Checkpoint:** `(run! 'strings-suite)` is green with the declarations,
and the benchmark shows what they bought you.

---

## Part 5: Prove it from files

`make test` in a fresh image. Your REPL has been used for benchmarking and
`defparameter`s of text; none of that lives in the project.

---

## Going further

- **Count only.** Write `(count-matches pattern text)` with KMP that never
  builds the list. How does the benchmark change? (Hint: `consed` in the
  `time` output.)
- **Case-insensitive search.** Add `&key (test #'char=)` to the three
  searchers, and compare with `char-equal`. What does this do to your
  `schar`/`fixnum` speed? Is there a faster way (such as a case-folded copy
  of both strings)?
- **Z-algorithm.** Another linear-time method, built on an array of "how
  long is the longest match with the pattern's prefix starting here". Test
  it with `*searchers*`: that's the payoff for writing the tests once.
- **Boyer-Moore-Horspool.** Compare from the *end* of the pattern, and skip
  ahead using a table of the last position of each character. On English
  text it often beats KMP. Which characters should the table cover, with
  Unicode strings?
- **Many patterns at once.** Rabin-Karp's strength. Search for a whole list
  of equal-length patterns with one pass: put their hashes in a hash
  table. Or build the Topic 10 trie of the patterns and slide it along
  the text (the first step toward the Aho-Corasick automaton).
- **Check your `consed` bytes.** `time` reports memory use. Which of your
  three allocates the most, and where?

## Definition of done

- [ ] `strings.lisp` is in `ds-algo.asd`, and all four names are exported
      under `;; string search`.
- [ ] One shared test list runs every test against all three searchers.
- [ ] Tests cover: one match, no match, overlapping matches, the empty
      pattern, empty text, a pattern longer than the text, the whole text,
      case, non-ASCII, base strings and non-simple strings, a random
      comparison with `reference-search`, the prefix table against its
      definition, and Rabin-Karp with tiny moduli.
- [ ] Declarations are on `simple-string` copies made by `coerce`, and
      `search-accepts-any-kind-of-string` still passes.
- [ ] You ran the benchmark before and after the declarations.
- [ ] Every exported function has a docstring.
- [ ] `make test` passes in a fresh image.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export lines</summary>

```lisp
   ;; string search
   #:naive-search
   #:kmp-search
   #:rabin-karp-search
   #:kmp-prefix-table
```
</details>

<details><summary><code>ds-algo.asd</code> lines</summary>

In the `ds-algo` system, after `"memo"`:

```lisp
               (:file "strings")
```

In `ds-algo/tests`, after `"memo-tests"`:

```lisp
               (:file "strings-tests")
```
</details>

<details><summary><code>src/strings.lisp</code> (the final, declared version)</summary>

```lisp
;;;; strings.lisp --- substring search: naive, Knuth-Morris-Pratt, Rabin-Karp

(in-package :ds-algo)

;;; Every search returns the list of ALL start indices where PATTERN occurs
;;; in TEXT (overlapping matches included), in ascending order. The empty
;;; pattern matches at every index from 0 to (length text).

(defun all-indices (text)
  "The list 0, 1, ..., (length TEXT): where the empty pattern matches."
  (loop for i from 0 to (length text) collect i))

(defun match-at-p (pattern text start)
  "True if PATTERN occurs in TEXT beginning at index START."
  (declare (simple-string pattern text)
           (fixnum start))
  (loop for k from 0 below (length pattern)
        always (char= (schar pattern k) (schar text (+ start k)))))

(defun naive-search (pattern text)
  "Start indices of every occurrence of PATTERN in TEXT, ascending.
Tries every alignment: O(n*m) in the worst case."
  (let ((pattern (coerce pattern 'simple-string))
        (text (coerce text 'simple-string)))
    (declare (simple-string pattern text))
    (loop for start from 0 to (- (length text) (length pattern))
          when (match-at-p pattern text start)
            collect start)))

(defun kmp-prefix-table (pattern)
  "The Knuth-Morris-Pratt prefix table of PATTERN: a vector the length of
PATTERN whose element i is the length of the longest proper prefix of
PATTERN[0..i] that is also a suffix of it."
  (let* ((pattern (coerce pattern 'simple-string))
         (m (length pattern))
         (table (make-array m :element-type 'fixnum :initial-element 0))
         (k 0))
    (declare (simple-string pattern)
             (fixnum m k))
    (loop for i from 1 below m
          do (loop while (and (> k 0)
                              (char/= (schar pattern i) (schar pattern k)))
                   do (setf k (aref table (1- k))))
             (when (char= (schar pattern i) (schar pattern k))
               (incf k))
             (setf (aref table i) k))
    table))

(defun kmp-search (pattern text)
  "Start indices of every occurrence of PATTERN in TEXT, ascending, in
O(n + m) time using the prefix table."
  (let* ((pattern (coerce pattern 'simple-string))
         (text (coerce text 'simple-string))
         (m (length pattern))
         (n (length text)))
    (declare (simple-string pattern text)
             (fixnum m n))
    (if (zerop m)
        (all-indices text)
        (let ((table (kmp-prefix-table pattern))
              (k 0)                     ; characters of PATTERN matched so far
              (matches '()))
          (declare (fixnum k))
          (dotimes (i n)
            (loop while (and (> k 0)
                             (char/= (schar text i) (schar pattern k)))
                  do (setf k (aref table (1- k))))
            (when (char= (schar text i) (schar pattern k))
              (incf k))
            (when (= k m)
              (push (1+ (- i m)) matches)
              (setf k (aref table (1- k)))))
          (nreverse matches)))))

(defun rabin-karp-search (pattern text &key (modulus 1000000007))
  "Start indices of every occurrence of PATTERN in TEXT, ascending.
Compares a rolling hash of each window of TEXT with the hash of PATTERN,
and checks the characters only when the hashes agree. MODULUS is the
hash modulus; smaller values mean more false alarms but the same answer."
  (check-type modulus (integer 1))
  (let* ((pattern (coerce pattern 'simple-string))
         (text (coerce text 'simple-string))
         (m (length pattern))
         (n (length text))
         (base 256))
    (declare (simple-string pattern text)
             (fixnum m n))
    (cond
      ((zerop m) (all-indices text))
      ((> m n) '())
      (t
       (let ((high 1)                   ; BASE^(m-1) mod MODULUS
             (pattern-hash 0)
             (window-hash 0)
             (matches '()))
         (dotimes (i (1- m))
           (setf high (mod (* high base) modulus)))
         (dotimes (i m)
           (setf pattern-hash (mod (+ (* pattern-hash base)
                                      (char-code (schar pattern i)))
                                   modulus)
                 window-hash (mod (+ (* window-hash base)
                                     (char-code (schar text i)))
                                  modulus)))
         (loop for start from 0 to (- n m)
               do (when (and (= window-hash pattern-hash)
                             (match-at-p pattern text start))
                    (push start matches))
                  (when (< start (- n m))
                    ;; Slide the window one character to the right.
                    (setf window-hash
                          (mod (+ (* (- window-hash
                                        (* (char-code (schar text start)) high))
                                     base)
                                  (char-code (schar text (+ start m))))
                               modulus))))
         (nreverse matches))))))
```

Notes:

- Each public function begins by `coerce`-ing its string arguments to
  `simple-string` and rebinding the same names; the `declare` then applies
  to the new bindings. For the common case (already simple) `coerce`
  returns its argument.
- `kmp-search`'s `(setf k (aref table (1- k)))` after a full match is what
  finds overlapping matches.
- `rabin-karp-search` uses `(mod ...)` after each multiply-and-add, so
  intermediate values stay far below the fixnum limit. The
  `(- window-hash (* (char-code ...) high))` can be negative; `mod` brings
  it back to `[0, modulus)`.
- `match-at-p` is the only place the characters are compared in naive
  search and in Rabin-Karp's confirmation step.
</details>

<details><summary><code>tests/strings-tests.lisp</code></summary>

```lisp
;;;; strings-tests.lisp --- tests for substring search

(in-package :ds-algo/tests)

(def-suite strings-suite :in all-tests :description "String search tests.")
(in-suite strings-suite)

(defun reference-search (pattern text)
  "The slow, obviously correct answer, built on CL's STRING=."
  (loop for start from 0 to (- (length text) (length pattern))
        when (string= pattern text :start2 start
                                   :end2 (+ start (length pattern)))
          collect start))

(defun random-text (length alphabet)
  (let ((s (make-string length)))
    (dotimes (i length s)
      (setf (char s i) (char alphabet (random (length alphabet)))))))

(defparameter *searchers* '(naive-search kmp-search rabin-karp-search)
  "Names of the search functions. Each takes (pattern text) and returns the
same list of start indices.")

(defmacro for-each-searcher ((var) &body body)
  "Run BODY once per search function, with VAR bound to it."
  `(dolist (,var *searchers*)
     ,@body))

(test search-finds-one-match
  (for-each-searcher (search-fn)
    (is (equal '(4) (funcall search-fn "dog" "the dog sat")))
    (is (equal '(0) (funcall search-fn "the" "the dog sat")))
    (is (equal '(8) (funcall search-fn "sat" "the dog sat")))))

(test search-finds-no-match
  (for-each-searcher (search-fn)
    (is (null (funcall search-fn "cat" "the dog sat")))
    (is (null (funcall search-fn "x" "")))
    (is (null (funcall search-fn "abc" "ab")))))

(test search-finds-overlapping-matches
  (for-each-searcher (search-fn)
    (is (equal '(0 1 2) (funcall search-fn "aa" "aaaa")))
    (is (equal '(0 2 4) (funcall search-fn "aba" "abababa")))
    (is (equal '(0 1 2 3) (funcall search-fn "a" "aaaa")))))

(test search-whole-text-and-single-characters
  (for-each-searcher (search-fn)
    (is (equal '(0) (funcall search-fn "abc" "abc")))
    (is (equal '(0) (funcall search-fn "a" "a")))
    (is (null (funcall search-fn "a" "b")))))

(test search-empty-pattern-matches-everywhere
  (for-each-searcher (search-fn)
    (is (equal '(0 1 2 3) (funcall search-fn "" "abc")))
    (is (equal '(0) (funcall search-fn "" "")))))

(test search-is-case-sensitive
  (for-each-searcher (search-fn)
    (is (null (funcall search-fn "DOG" "the dog sat")))))

(test search-handles-non-ascii-characters
  (for-each-searcher (search-fn)
    (is (equal '(3 6) (funcall search-fn "λx" "a λλx λx")))
    (is (equal '(3) (funcall search-fn "é" "café")))
    (is (equal '(0 2) (funcall search-fn "日本" "日本日本")))))

(test search-accepts-any-kind-of-string
  (let ((base (coerce "the dog sat" 'simple-base-string))
        (fancy (make-array 11 :element-type 'character :adjustable t
                              :fill-pointer 11
                              :initial-contents "the dog sat")))
    (for-each-searcher (search-fn)
      (is (equal '(4) (funcall search-fn "dog" base)))
      (is (equal '(4) (funcall search-fn "dog" fancy)))
      (is (equal '(4) (funcall search-fn (coerce "dog" 'simple-base-string)
                               fancy))))))

(test search-matches-the-reference-on-random-strings
  (let ((*random-state* (sb-ext:seed-random-state 41)))
    (dotimes (i 300)
      (let ((pattern (random-text (random 5) "ab"))
            (text (random-text (random 30) "ab")))
        (for-each-searcher (search-fn)
          (is (equal (reference-search pattern text)
                     (funcall search-fn pattern text))))))))

(test search-matches-the-reference-on-a-larger-alphabet
  (let ((*random-state* (sb-ext:seed-random-state 42)))
    (dotimes (i 100)
      (let ((pattern (random-text (1+ (random 4)) "abcde"))
            (text (random-text (random 200) "abcde")))
        (for-each-searcher (search-fn)
          (is (equal (reference-search pattern text)
                     (funcall search-fn pattern text))))))))

;;; Knuth-Morris-Pratt prefix table

(test kmp-prefix-table-known-answers
  (is (equalp #() (kmp-prefix-table "")))
  (is (equalp #(0) (kmp-prefix-table "a")))
  (is (equalp #(0 0 0) (kmp-prefix-table "abc")))
  (is (equalp #(0 1 2 3) (kmp-prefix-table "aaaa")))
  (is (equalp #(0 0 1 2 0 1 2 3 4) (kmp-prefix-table "ABABCABAB")))
  (is (equalp #(0 0 1 0 1 2 3) (kmp-prefix-table "abacaba"))))

(test kmp-prefix-table-has-the-pattern-s-length
  (is (= 0 (length (kmp-prefix-table ""))))
  (is (= 7 (length (kmp-prefix-table "abacaba")))))

(test kmp-prefix-table-matches-the-definition
  ;; table[i] = length of the longest proper prefix of pattern[0..i]
  ;; that is also a suffix of it.
  (let ((*random-state* (sb-ext:seed-random-state 43)))
    (dotimes (i 100)
      (let* ((pattern (random-text (random 12) "ab"))
             (table (kmp-prefix-table pattern)))
        (dotimes (end (length pattern))
          (let ((expected
                  (loop for len from end downto 1 ; proper: shorter than end+1
                        when (string= pattern pattern
                                      :end1 len
                                      :start2 (- (1+ end) len)
                                      :end2 (1+ end))
                          return len
                        finally (return 0))))
            (is (= expected (aref table end)))))))))

;;; Rabin-Karp specifics

(test rabin-karp-survives-hash-collisions
  ;; With a tiny modulus almost every window collides with the pattern, so
  ;; the character-by-character check is what keeps the answer right.
  (let ((*random-state* (sb-ext:seed-random-state 44)))
    (dolist (modulus '(1 2 7 13))
      (dotimes (i 100)
        (let ((pattern (random-text (random 5) "abc"))
              (text (random-text (random 40) "abc")))
          (is (equal (reference-search pattern text)
                     (rabin-karp-search pattern text :modulus modulus))))))))

(test rabin-karp-rejects-a-bad-modulus
  (signals type-error (rabin-karp-search "a" "abc" :modulus 0)))

(test rabin-karp-handles-long-text-without-overflow
  (let ((text (make-string 5000 :initial-element #\z)))
    (setf (char text 4990) #\a)
    (is (equal '(4990) (rabin-karp-search "az" text)))
    (is (equal '(4989) (rabin-karp-search "za" text)))))
```
</details>

## Next

[Topic 16: the iteration protocol](topic-16-iteration-protocol.md): one set
of generic functions that works over every container you've built. (Not
written yet.)

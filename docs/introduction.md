# Introduction

This project is a guided way to learn (or relearn) Common Lisp by building
classic data structures and algorithms, test-first, entirely inside Emacs.
Each topic is a short lesson with exercises. You write the code; the lesson
tells you what to build, which parts of the language it exercises, and how
to know you're done.

This page explains how the pieces fit together and what you'll learn. Start
here, then go to [Topic 0](topic-00-build-and-debug.md).

## What you'll learn

**The language.** Each topic is chosen so the data structure forces you to
use a new part of Common Lisp:

| #  | Topic | Lisp you'll practice |
|----|-------|----------------------|
| 0 | [The build system and the debugger](topic-00-build-and-debug.md) | ASDF systems, packages and exports, FiveAM, the SLIME debugger, restarts |
| 1 | [List utilities](topic-01-lists.md) | recursion, `cons`/`car`/`cdr`, tail calls, `labels`, folds |
| 2 | [Stack and queue](topic-02-stack-and-queue.md) | `define-condition`, `defstruct` options, setf functions, tail pointers |
| 3 | [Dynamic array](topic-03-dynamic-array.md) | `make-array`, `replace`, adjustable arrays and fill pointers |
| 4 | [Elementary sorts](topic-04-elementary-sorts.md) | `loop`, `rotatef`, `:key` arguments, stability |
| 5 | [Merge sort, quicksort, binary search](topic-05-merge-and-quick-sort.md) | recursion on index ranges, displaced arrays, `labels` |
| 6 | [Linked lists](topic-06-linked-lists.md) | `defclass`, generic functions, `print-object` |
| 7 | [Hash table](topic-07-hash-table.md) | `sxhash`, `restart-case`, `handler-bind`, `use-value`/`store-value` |
| 8 | [Binary heap](topic-08-binary-heap.md) | index arithmetic, type declarations vs `check-type` |
| 9 | [Search trees (BST, AVL)](topic-09-search-trees.md) | CLOS inheritance, `:before`/`:after`/`:around` methods |
| 10 | [Trie](topic-10-trie.md) | strings and characters, CL hash tables, `maphash` |
| 11 | [Union-find](topic-11-union-find.md) | optimization declarations, `disassemble`, `sb-sprof` |
| 12 | [Graph traversal](topic-12-graph-traversal.md) | `equal` hash tables, BFS/DFS, topological sort |
| 13 | [Shortest paths](topic-13-shortest-paths.md) | a second package, local nicknames, Dijkstra, Bellman-Ford |
| 14 | [Dynamic programming](topic-14-dynamic-programming.md) | `defmacro`, backquote, `gensym`, a memoization macro |
| 15 | [String search](topic-15-string-search.md) | `char`/`schar`/`aref`, `simple-string`, KMP, Rabin-Karp |
| 16 | [Iteration protocol](topic-16-iteration-protocol.md) | protocols with generic functions, methods on built-in classes |

Each topic builds on the code from the ones before it, so work through
them in order.

**The workflow.** Just as important as the language: working the Lisp way,
inside a running program. You'll get used to compiling one function at a
time, running tests without restarting anything, fixing a bug while the
program is stopped in the debugger, and then resuming it.

## How the pieces fit together

```
  Emacs                                SBCL (a running Lisp "image")
 ┌──────────────────────────┐         ┌───────────────────────────────┐
 │ .lisp buffers            │         │ SWANK server                  │
 │ REPL buffer              │◄──────► │ ASDF    (builds systems)      │
 │ debugger, inspector,     │  SLIME  │ Quicklisp (fetches libraries) │
 │ trace, docs              │ protocol│ FiveAM  (runs tests)          │
 └──────────────────────────┘         │ DS-ALGO (your code)           │
                                      └───────────────────────────────┘
  `make test`: a separate, fresh SBCL that loads everything from files
```

- **SBCL** is the Common Lisp implementation. When you start it you get an
  *image*: a live program holding every function, variable and package
  you've loaded. You change the image by compiling forms into it.
- **SLIME** is the Emacs side; **SWANK** is the Lisp side. `M-x slime`
  starts SBCL, loads SWANK into it, and connects. From then on, Emacs asks
  the image to compile, evaluate, describe or inspect things on your behalf.
- **ASDF** is the build system. `ds-algo.asd` declares which files make up
  each *system* and in what order to load them. `(asdf:load-system
  "ds-algo")` compiles whatever changed and loads it.
- **Quicklisp** downloads and installs libraries (like FiveAM) and hands
  them to ASDF. `~/.sbclrc` loads it into every SBCL you start.
- **FiveAM** is the test framework: `def-suite`, `test`, `is`, `signals`.
- **The Makefile** runs the tests in a *fresh* image built only from the
  files on disk (`make test`), and sets up the environment (`make setup`,
  `make doctor`).

### Image-based development, and why `make test` exists

In most languages you edit files, then build and run from scratch. In Lisp
you usually keep one image running for hours and compile changes into it
as you go. It's fast and lets you inspect a live program, but the image
can drift away from the files:

- You defined a helper at the REPL and never saved it to a file.
- You renamed a function; the old name still exists in the image, and
  something still calls it.
- A file loads in the wrong order, but the image already has what it needs
  from an earlier load.

Everything works in SLIME; a fresh image fails. `make test` is the
referee: before you commit, it proves the files alone are enough. You'll
see this happen for real in Topic 0.

## The project layout

```
ds-algo.asd              two systems: "ds-algo" and "ds-algo/tests"
src/package.lisp         the DS-ALGO package: which names are public
src/<topic>.lisp         the implementation for one topic
tests/package.lisp       the DS-ALGO/TESTS package and the root suite
tests/<topic>-tests.lisp the tests for one topic
docs/                    these lessons
Makefile                 make test, make setup, make doctor
```

**Packages.** A package is a namespace for symbols. `DS-ALGO` holds the
library; its `:export` list in `src/package.lisp` is the public API. The
test package `DS-ALGO/TESTS` *uses* both `DS-ALGO` and `FIVEAM`, so test
files can write `stack-push` and `is` without prefixes. Only exported names
are visible that way, so a new public function means a new line in
`:export`.

**Systems.** `ds-algo.asd` lists the files of each system. Both use
`:serial t`, meaning each file is loaded after the one before it, so
`package.lisp` must come first. The test system depends on `ds-algo` and
`fiveam`, and its `test-op` runs the `all-tests` suite.

**Suites.** `tests/package.lisp` defines `all-tests`. Each topic's test file
defines its own suite `:in all-tests`, so running `all-tests` runs
everything, and you can run one topic's suite on its own.

## The everyday loop

1. `M-x slime` once per session.
2. Load the tests (which loads the library too):
   `,load-system` RET `ds-algo/tests` RET at the REPL.
3. Write or change a test. Put the cursor in it and press `C-c C-c`.
4. Write or change the code. `C-c C-c` on each form you touch.
5. Run the tests: `,test-system` RET `ds-algo` RET for everything, or
   `(fiveam:run! 'stack-suite)` for one suite.
6. When something breaks, read the debugger before dismissing it.
7. Before committing: `make test` (from Emacs: `M-x compile` RET
   `make test` RET).

**Which package is the REPL in?** The prompt tells you: `CL-USER>` at
startup. From there, names need a prefix (`ds-algo:make-stack`,
`fiveam:run!`). Switch with `,in-package` RET `ds-algo/tests` RET and
you can type them bare, just as the test files do.

## Emacs reference card

In a `.lisp` buffer:

| Keys | Does |
|------|------|
| `C-c C-c` | Compile the top-level form at point |
| `C-u C-c C-c` | Same, with maximum debug info (all locals visible in the debugger) |
| `C-c C-k` | Compile and load the whole file |
| `C-x C-e` | Evaluate the form before point, show result in the echo area |
| `C-c C-z` | Switch to the REPL |
| `M-.` / `M-,` | Jump to a definition / jump back |
| `C-c C-d d` | Describe the symbol at point |
| `C-c C-d h` | Open the HyperSpec page for a standard symbol |
| `C-c C-t` | Toggle tracing of the function at point |
| `C-c I` | Inspect the value of an expression |
| `C-c M-e` | Expand the macro at point inline (`q` to collapse) |
| `C-c C-w c` | Who calls this function? |

At the REPL, type `,` for shortcuts: `load-system`, `reload-system`,
`test-system`, `in-package`, `help`.

In the debugger (the `*sldb ...*` buffer):

| Keys | Does |
|------|------|
| `0`-`9` | Invoke that numbered restart |
| `n` / `p` | Move down / up through the backtrace |
| `t` | Show or hide a frame's local variables |
| `v` | Jump to the source of a frame |
| `e` | Evaluate an expression inside a frame (sees its locals) |
| `i` | Inspect the result of an expression evaluated in a frame |
| `r` | Restart a frame: call that function again from the top |
| `a` / `q` | Abort to the REPL / quit the debugger |

**A note on lispy.** Your Lisp buffers run `lispy-mode`. When the cursor is
right before an opening paren or after a closing one, letter keys become
structural-editing commands instead of typing letters (for example `j` and
`k` move between forms). Move the cursor inside the form to type normally.
`C-c C-c` and the other SLIME keys work everywhere.

## How each lesson is laid out

- **Goals:** what you'll be able to do afterwards.
- **Parts:** short steps, each ending in something you can see work.
- **Definition of done:** the checklist before you commit.
- **Solutions:** collapsed at the end. Try first; peek when stuck.

Every topic is done the same way:

- Tests first. Cover normal cases, empty input, a single element, and
  every error the code can signal (`signals`).
- Every exported symbol has a docstring (check with `C-c C-d d`).
- `make test` passes in a fresh image.
- One commit per topic.

# Build Plan: Data Structures & Algorithms in Common Lisp

Goal: relearn Common Lisp by implementing classic data structures and
algorithms, test-first, working entirely inside Emacs.

## Current state of this machine (checked 2026-12-12)

| Piece            | Status                                              |
|------------------|-----------------------------------------------------|
| SBCL             | 2.6.0 (`/usr/bin/sbcl`), ships ASDF 3.3.1           |
| Emacs            | 31.1                                                |
| SLIME            | installed from MELPA, `~/elisp/slime.el`, bare config |
| lispy            | installed (`~/elisp/prog.el`), not hooked to any mode |
| rainbow-delimiters, macrostep, company | installed, not wired to Lisp |
| Quicklisp        | **not installed**                                   |
| Test library     | **none**                                            |
| HyperSpec        | not installed (available via apt `hyperspec`)       |

## Toolchain decisions

- **Implementation:** SBCL. Already installed, fastest open-source CL, best
  SLIME support.
- **Build system:** ASDF (bundled with SBCL). One `.asd` file defines the
  library system and its test system.
- **Libraries:** Quicklisp. It is the standard way to fetch libraries and is
  what most tutorials assume. (Avoid the Debian `cl-*` packages; they lag and
  mix poorly with Quicklisp.)
- **Test framework:** **FiveAM**. The most widely used CL test library, simple
  `def-suite` / `test` / `is` API, good SLIME integration, and
  `run!` returns a boolean so the CLI runner can exit non-zero on failure.
  Parachute is the main alternative if FiveAM's output ever annoys you.
- **Emacs IDE:** keep SLIME (already installed and configured). SLY is a
  fine fork, but switching buys little while relearning.

## Phase 0: Environment setup (one time)

**Automated:** `make setup` performs every step below and is safe to re-run.
`make doctor` reports what is and isn't in place. The manual steps are kept
here for reference. Note the HyperSpec step: the Debian package fetches over
FTP, which LispWorks no longer serves, so the Makefile pre-places the tarball
(fetched over HTTPS and hash-checked) where the package's install script looks.

### 0.1 Install Quicklisp

```sh
curl -O https://beta.quicklisp.org/quicklisp.lisp
sbcl --load quicklisp.lisp \
     --eval '(quicklisp-quickstart:install)' \
     --eval '(ql-util:without-prompting (ql:add-to-init-file))' \
     --quit
rm quicklisp.lisp
```

This creates `~/quicklisp/` and adds a loader to `~/.sbclrc`, so every SBCL
(including the one SLIME starts) has `ql:quickload` available.

### 0.2 Make ASDF find this project

> Superseded: `make start` now writes this entry, pointing at the learner's
> workspace instead of this repository.

Create `~/.config/common-lisp/source-registry.conf.d/50-projects.conf`:

```lisp
(:tree "/home/wolpert/projects/lisp-ds-algo/")
```

Now `(asdf:load-system :ds-algo)` works from any REPL, no symlinks needed.

### 0.3 Pre-fetch the test library

```sh
sbcl --non-interactive --eval '(ql:quickload :fiveam)'
```

### 0.4 Local HyperSpec (offline docs from `C-c C-d h`)

```sh
sudo apt install hyperspec
```

Installs to `/usr/share/doc/hyperspec/`.

## Phase 1: Emacs configuration

Replace `~/elisp/slime.el` with a fuller config:

```elisp
;;; slime.el --- SLIME for SBCL -*- lexical-binding: t; -*-
;;; Commentary:
;;; Common Lisp development with SLIME + SBCL.
;;; Code:

(use-package slime
  :ensure t
  :init
  (setq inferior-lisp-program "sbcl"
        slime-lisp-implementations
        '((sbcl ("sbcl" "--dynamic-space-size" "2048"))))
  :config
  ;; slime-fancy: REPL, inspector, autodoc, fuzzy completion, etc.
  ;; slime-asdf: REPL shortcuts ,load-system ,test-system ,reload-system
  ;; slime-company: company-mode completion backend
  (slime-setup '(slime-fancy slime-asdf slime-company))
  (setq common-lisp-hyperspec-root "file:///usr/share/doc/hyperspec/"))

(use-package slime-company
  :ensure t
  :after (slime company)
  :config (setq slime-company-completion 'fuzzy))

;; Structural editing and readability in Lisp buffers and the REPL.
(dolist (hook '(lisp-mode-hook slime-repl-mode-hook))
  (add-hook hook #'lispy-mode)
  (add-hook hook #'rainbow-delimiters-mode))

;;; slime.el ends here
```

Notes:

- `lispy` is already installed; this just turns it on for CL. If lispy's
  single-key style feels like too much while relearning, swap in
  `paredit-mode` (install `paredit`).
- `macrostep` is already installed; slime-fancy includes `slime-macrostep`,
  so `C-c M-e` expands macros inline. This matters a lot once you start
  writing macros.

### Verification checklist

1. Restart Emacs, `M-x slime`. The REPL comes up with `CL-USER>`.
2. At the REPL: `(ql:quickload :fiveam)` succeeds.
3. `,load-system` then `ds-algo` succeeds (after Phase 2).
4. On a CL symbol, `C-c C-d h` opens the local HyperSpec page.
5. `C-c M-e` on a `loop` form expands it inline.

## Phase 2: Project skeleton

> The code below now lives in `starter/`. Learners don't edit it there:
> `make start DIR=...` copies it into a workspace with its own git repository,
> and the paths in the rest of this plan refer to that workspace.

```
lisp-ds-algo/
├── ds-algo.asd          ; defines :ds-algo and :ds-algo/tests
├── Makefile             ; `make test` from the shell (and later CI)
├── README.md
├── PLAN.md
├── src/
│   ├── package.lisp     ; defpackage :ds-algo
│   └── <topic>.lisp     ; one file per data structure / algorithm
└── tests/
    ├── package.lisp     ; defpackage :ds-algo/tests, root FiveAM suite
    └── <topic>-tests.lisp  ; mirrors src/, one sub-suite per topic
```

### `ds-algo.asd` shape

```lisp
(defsystem "ds-algo"
  :description "Data structures and algorithms in Common Lisp."
  :license "See LICENSE"
  :serial t
  :pathname "src/"
  :components ((:file "package")
               (:file "stack"))       ; add one line per new topic
  :in-order-to ((test-op (test-op "ds-algo/tests"))))

(defsystem "ds-algo/tests"
  :depends-on ("ds-algo" "fiveam")
  :serial t
  :pathname "tests/"
  :components ((:file "package")
               (:file "stack-tests"))
  :perform (test-op (o c)
             (symbol-call :fiveam :run! (find-symbol* :all-tests :ds-algo/tests))))
```

Start with a single `:ds-algo` package. Once there are several topics, it's
worth splitting into one package per topic (good practice for learning
`defpackage`, `:export` and `:import-from`).

### `Makefile`

`make test` (the default target) loads `ds-algo/tests` into a fresh SBCL
started with `--no-userinit`, runs the `all-tests` suite, and exits 1 on any
failure. Running without your `~/.sbclrc` keeps it behaving the way CI would.

## Phase 3: The Emacs-only workflow

Daily loop, never leaving Emacs:

1. `M-x slime` once per session.
2. In the REPL: `,load-system` then `ds-algo/tests` (loads lib and tests).
3. Write a test in `tests/foo-tests.lisp`, `C-c C-c` to compile that form.
4. Write the implementation in `src/foo.lisp`, `C-c C-c` per form, or
   `C-c C-k` for the whole file.
5. Run tests:
   - one test: at the REPL `(fiveam:run! 'foo-push-pop)`
   - a suite: `(fiveam:run! 'stack-suite)`
   - everything: `,test-system` then `ds-algo`
6. On failure you land in the SLIME debugger: `v` jumps to source,
   `e` evaluates in a frame, `r` restarts. Learning the debugger is half the
   value of CL; don't just abort out of it.
7. `M-x compile` with `make test` for a clean-image check before commits
   (catches anything that only worked because of REPL state).

Optional quality-of-life: setting `fiveam:*run-test-when-defined*` to `t`
in the REPL makes every `C-c C-c` on a `test` form run it immediately.

## Phase 4: Curriculum

> The lessons in [`docs/`](docs/introduction.org) are now the source of
> truth for the curriculum. The table below is the original plan; the
> written lessons refined some topics (for example, conditions start in
> Topic 2, and Topic 13 introduces a second package).

Ordered so each topic also introduces a new piece of the language.

| #  | Topic                                   | Lisp concepts practiced |
|----|-----------------------------------------|-------------------------|
| 0  | Build system and debugger ([lesson](docs/topic-00-build-and-debug.org)) | ASDF, packages/exports, FiveAM, SLIME debugger and restarts |
| 1  | List utilities (reverse, flatten, my-mapcar, folds) | recursion, `cons`/`car`/`cdr`, tail calls, `labels` |
| 2  | Stack and queue                         | `defstruct`, closures, `push`/`pop`, setf places |
| 3  | Dynamic array                           | `make-array` with `:adjustable`/`:fill-pointer`, `vector-push-extend` |
| 4  | Elementary sorts (insertion, selection, bubble) | `loop`, `rotatef`, `:key`/`:test` keyword args |
| 5  | Merge sort, quicksort                   | recursion on vectors, `subseq`, `&key` with defaults |
| 6  | Singly and doubly linked lists          | `defclass`, `defgeneric`/`defmethod`, `print-object` |
| 7  | Hash table (own implementation, chaining and open addressing) | `sxhash`, conditions (`define-condition`, `error`, `restart-case`) |
| 8  | Binary heap / priority queue            | generic comparators, `declare` and type declarations |
| 9  | Binary search tree, then AVL or red-black | CLOS inheritance, `:before`/`:after` methods |
| 10 | Trie                                    | nested hash tables, string handling |
| 11 | Union-find                              | `(declare (optimize speed))`, profiling with `sb-sprof` |
| 12 | Graphs: BFS, DFS, topological sort       | adjacency representations, `loop` collecting |
| 13 | Shortest paths: Dijkstra, Bellman-Ford   | reusing the heap from #8 across systems/packages |
| 14 | Dynamic programming (LCS, knapsack, edit distance) | write a `defmemo` **macro**, `macroexpand`/macrostep |
| 15 | String algorithms (KMP, Rabin-Karp)      | `char` vs `aref`, `simple-string` performance |
| 16 | Iteration protocol over all containers   | generic functions as a uniform interface, `do-` macros |

Per topic, the definition of done:

- Tests first: normal cases, empty input, single element, duplicates, and
  an error case (assert the right condition is signalled with
  `signals`).
- A docstring on every exported symbol (check with `C-c C-d d`).
- `make test` passes from a clean image.
- One commit per topic.

Optional later additions: property-based tests with `cl-quickcheck` for
sorts and heaps (compare against `sort`), and a GitHub Actions workflow that
runs `make test`.

## Execution order

1. Phase 0 (Quicklisp, source registry, FiveAM, HyperSpec).
2. Phase 1 (update `~/elisp/slime.el`, restart Emacs, run the checklist).
3. Phase 2 (skeleton with a trivial stack + one passing test, to prove the
   whole loop works end to end in both SLIME and `make test`).
4. Phase 4, one topic at a time.

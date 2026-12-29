# lisp-ds-algo

Data structures and algorithms in Common Lisp, written test-first as a way
to relearn the language.

**Start with [docs/introduction.org](docs/introduction.org)**, then work
through the lessons in `docs/`, beginning with
[Topic 0](docs/topic-00-build-and-debug.org). [PLAN.md](PLAN.md) records
the toolchain decisions and the full curriculum.

## Getting started

This repository is the course: the lessons and the starter code. You do
the exercises in a workspace of your own, in a separate git repository, so
your work never mixes with the course and `git pull` here can bring in new
lessons without touching it.

```sh
make setup                    # install what you need (see below)
make start DIR=~/my-ds-algo   # create your workspace
```

`make start` copies `starter/` into the new directory, makes a first
commit there, and tells ASDF to load `ds-algo` from it. If you keep several
workspaces, run `make registry` in the one you want SLIME to use.

## Requirements

SBCL, Quicklisp, FiveAM, and (optionally) the local HyperSpec.

```sh
make setup    # install/verify everything (safe to re-run)
make doctor   # report what's installed, change nothing
```

## Running the tests

In your workspace, from the shell, in a fresh SBCL image:

```sh
make test
```

From SLIME (`M-x slime`):

```
CL-USER> ,test-system RET ds-algo RET
```

or, while working on one topic:

```lisp
(ql:quickload :ds-algo/tests)
(fiveam:run! 'ds-algo/tests::stack-suite)
```

## Reading the lessons in Emacs

The lessons are Org files, and they also build into one Info manual. This
needs Emacs and `makeinfo` (from the `texinfo` package).

```sh
make info        # build build/info/ds-algo.info
make info-open   # build it and show it in the running Emacs
```

`make info-open` needs the Emacs server (`M-x server-start`). To list the
manual in the `C-h i` menu, add this to your init file, with the path to
your copy of the project:

```elisp
(with-eval-after-load 'info
  (add-to-list 'Info-additional-directory-list
               "/path/to/lisp-ds-algo/build/info"))
```

To add a lesson, create `docs/topic-NN-name.org`, give its top heading a
`CUSTOM_ID` equal to the file name without `.org`, and add an `#+INCLUDE`
line to `docs/manual.org`.

## Layout

```
docs/      the lessons (Org) and the Info manual's master file
starter/   the starter code that `make start` copies
Makefile   setup, make start, and the Info manual
```

A workspace looks like this:

```
ds-algo.asd        system definitions (library + tests)
src/package.lisp   the DS-ALGO package and its exports
src/<topic>.lisp   one file per data structure / algorithm
tests/             FiveAM suites, one file per topic, mirroring src/
Makefile           make test, make registry
```

`make test` in this repository checks that the starter code passes. Keep
`starter/` as a learner should first see it; solutions belong in the lessons.

Adding a topic to your workspace: create `src/<topic>.lisp` and
`tests/<topic>-tests.lisp`, add both to `ds-algo.asd`, export the public
symbols in `src/package.lisp`, and give the test file a suite
`:in all-tests`.

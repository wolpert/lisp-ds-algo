# lisp-ds-algo

Data structures and algorithms in Common Lisp, written test-first as a way
to relearn the language.

**Start with [docs/introduction.md](docs/introduction.md)**, then work
through the lessons in `docs/`, beginning with
[Topic 0](docs/topic-00-build-and-debug.md). [PLAN.md](PLAN.md) records
the toolchain decisions and the full curriculum.

## Requirements

SBCL, Quicklisp, FiveAM, and (optionally) the local HyperSpec.

```sh
make setup    # install/verify everything (safe to re-run)
make doctor   # report what's installed, change nothing
```

## Running the tests

From the shell, in a fresh SBCL image:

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

## Layout

```
ds-algo.asd        system definitions (library + tests)
src/package.lisp   the DS-ALGO package and its exports
src/<topic>.lisp   one file per data structure / algorithm
tests/             FiveAM suites, one file per topic, mirroring src/
```

Adding a topic: create `src/<topic>.lisp` and `tests/<topic>-tests.lisp`,
add both to `ds-algo.asd`, export the public symbols in
`src/package.lisp`, and give the test file a suite `:in all-tests`.

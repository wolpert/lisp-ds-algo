# Topic 0: The build system and the debugger

Before writing any new data structures, get comfortable with the tools
you'll use for all of them. You'll make three small changes to the stack
in `src/stack.lisp`, and along the way you'll see how ASDF builds the
project, how packages control what the tests can see, and how to use the
SLIME debugger to fix a bug while the program is still running.

Read the [introduction](introduction.md) first if you haven't.

## Goals

By the end you will be able to:

- Load and test the project from SLIME, and from a fresh image with
  `make test`, and explain why both exist.
- Read `ds-algo.asd` and know what happens when its file order is wrong.
- Add a public function: export it, test it, implement it.
- Change existing behaviour test-first.
- Read a debugger backtrace, inspect locals in a frame, fix the code, and
  resume the program without starting over.
- Use trace, the inspector, macro expansion, cross-reference and the
  HyperSpec from inside Emacs.

**What you'll change:**

1. `stack-pop` on an empty stack signals an error instead of returning `NIL`.
2. A new function, `stack-to-list`.
3. A new function, `stack-pop-n`, which arrives with a bug planted in it.

## Before you start

From a shell in the project directory:

```sh
make doctor   # every line should say ok
make test     # every check should pass
```

If `make test` fails, fix that first: this lesson assumes you start green.

---

## Part 1: Start the image and run the tests

1. Open `src/stack.lisp` in Emacs.
2. `M-x slime`. A REPL appears with the prompt `CL-USER>`.
3. At the REPL, type `,load-system` RET, then `ds-algo/tests` RET.
   ASDF compiles the library, then FiveAM, then the tests, and loads them
   all into the image.
4. Run the tests three ways and compare the output:

   ```lisp
   ;; everything, via ASDF (what ,test-system does)
   (asdf:test-system "ds-algo")

   ;; one suite, directly through FiveAM
   (fiveam:run! 'ds-algo/tests::stack-suite)

   ;; one test
   (fiveam:run! 'ds-algo/tests::stack-is-lifo)
   ```

   The `::` reaches into a package for a symbol it doesn't export. It
   works anywhere but is a sign you're poking at internals.
5. Switch the REPL into the test package so you can drop the prefixes:
   `,in-package` RET `ds-algo/tests` RET. The prompt changes to
   `DS-ALGO/TESTS>`. Now `(run! 'stack-suite)` works.
6. Use the image directly. Nothing here needs a test:

   ```lisp
   (defvar *s* (make-stack))
   (stack-push 10 *s*)
   (stack-push 20 *s*)
   *s*                    ; => #S(STACK :ITEMS (20 10))
   (stack-pop *s*)        ; => 20
   ```

   `*s*` now lives in the image. It isn't in any file, which is exactly
   the kind of thing `make test` will never see.

**Checkpoint:** you can load the system and run tests at every level from
the REPL.

---

## Part 2: How ASDF sees the project

Open `ds-algo.asd` and read it next to this:

```lisp
(defsystem "ds-algo"
  :serial t                  ; load each file after the previous one
  :pathname "src/"           ; component paths are relative to src/
  :components ((:file "package")
               (:file "stack"))
  :in-order-to ((test-op (test-op "ds-algo/tests"))))
```

- `:components` lists the files without `.lisp`.
- `:serial t` makes each file depend on the one before it. `package.lisp`
  creates the `DS-ALGO` package; `stack.lisp` starts with
  `(in-package :ds-algo)`, so the order matters.
- `:in-order-to` says "testing ds-algo means testing ds-algo/tests".
- The second system, `ds-algo/tests`, `:depends-on ("ds-algo" "fiveam")`
  and its `:perform (test-op ...)` calls `fiveam:run!` on `all-tests`.

### Exercise: break the build where only a fresh image can see it

1. In `ds-algo.asd`, swap the two components so `"stack"` comes before
   `"package"`. Save.
2. At the REPL: `,reload-system` RET `ds-algo` RET. It works.
3. In Emacs, `M-x compile` RET `make test` RET. It fails:

   ```
   The name "DS-ALGO" does not designate any package.
   ```

4. Explain the difference before reading on.

   <details><summary>Why</summary>

   Your SLIME image already has a `DS-ALGO` package from Part 1, so when
   `stack.lisp` is compiled first, `(in-package :ds-algo)` finds it.
   `make test` starts a brand-new SBCL where `stack.lisp` runs before any
   package exists. The files are wrong; the warm image hides it. This is
   the reason `make test` is part of the definition of done.
   </details>

5. Swap the components back. Run `make test` again to confirm it passes.

**Checkpoint:** you can read an `.asd` file and you've seen the image hide
a broken build.

---

## Part 3: Change behaviour, test first

Popping an empty stack returns `NIL` today. That's ambiguous: was the
stack empty, or did someone push `NIL`? Make it signal an error instead.

1. **Red.** In `tests/stack-tests.lisp`, in `stack-starts-empty`, replace

   ```lisp
   (is (null (stack-pop s)))
   ```

   with

   ```lisp
   (signals error (stack-pop s))
   ```

   Put the cursor in the `test` form and press `C-c C-c`. Run
   `(run! 'stack-starts-empty)`. It fails with *"Failed to signal a
   ERROR"*. Good: the test proves the old behaviour is gone once it
   passes.

2. **Green.** In `src/stack.lisp`, change `stack-pop` so it calls
   `(error "Cannot pop from an empty stack.")` when the stack is empty.
   Update its docstring to match. `C-c C-c` on the `defun`, then rerun the
   test.

3. **Try it at the REPL.** `(stack-pop (make-stack))` now opens the
   debugger. Read the first line (the condition) and the list of
   restarts, then press `a` to abort back to the REPL. Part 5 covers the
   debugger in depth.

`signals` checks that a form signals a condition of the given type.
`error` is the most general one. Topic 2 comes back to the stack and gives
it a condition type of its own, so callers can handle exactly the
empty-stack case.

**Checkpoint:** `(run! 'stack-suite)` is green with the new behaviour.

---

## Part 4: Add a public function

Add `stack-to-list`, which returns the stack's items as a **fresh** list,
top first. Fresh matters: if it returned the internal list, a caller
could `setf` an element and silently change the stack.

1. **Export first.** In `src/package.lisp`, add `#:stack-to-list` to the
   `:export` list. `C-c C-c` on the `defpackage` form.

2. **Red.** Add two tests to `tests/stack-tests.lisp`:
   - `stack-to-list-is-top-first`: an empty stack gives `NIL`; after
     pushing 1 then 2, the result is `(2 1)`.
   - `stack-to-list-returns-a-copy`: push 1, `setf` the first element of
     the returned list to `:changed`, then check `stack-to-list` still
     returns `(1)`.

   `C-c C-c` each, then `(run! 'stack-suite)`. They fail with an
   *undefined function* error.

3. **Green.** Implement `stack-to-list` in `src/stack.lisp` with a
   docstring. (Hint: look up `copy-list` with `C-c C-d h`.)

### Sidebar: what "export first" protects you from

Do it the wrong way round once, on purpose, with a function that doesn't
exist yet, so you recognise the error when it happens by accident:

1. In `tests/stack-tests.lisp`, add a scratch test that calls a
   not-yet-exported `stack-clear`:

   ```lisp
   (test scratch
     (is (null (stack-clear (make-stack)))))
   ```

   `C-c C-c` it. You get a warning about an undefined function, but
   something less visible happened too: the reader found no exported
   `STACK-CLEAR`, so it quietly created a brand-new symbol,
   `DS-ALGO/TESTS::STACK-CLEAR`, in the test package.
2. Now add `#:stack-clear` to the export list in `src/package.lisp` and
   `C-c C-c` the `defpackage`. The debugger opens with a `NAME-CONFLICT`:
   two different symbols named `STACK-CLEAR` both want to be visible in
   `DS-ALGO/TESTS`.
3. Read the restarts:
   - **KEEP-OLD** keeps the accidental test-package symbol (shadowing the
     real one). Almost never what you want.
   - **TAKE-NEW** "Make DS-ALGO::STACK-CLEAR accessible in DS-ALGO/TESTS
     (uninterning DS-ALGO/TESTS::STACK-CLEAR)": throws the accident away
     and uses the real one. Choose this.
4. Clean up: delete the scratch test and remove `#:stack-clear` from the
   export list. Recompile both files with `C-c C-k`. Lisp warns that
   `DS-ALGO` "also exports" `STACK-CLEAR`: removing a name from
   `:export` doesn't unexport it from the running image. That leftover
   is harmless, and a fresh image (`make test`) won't have it.

The rule: **export, then use.** Symbols are created when code is *read*,
not when it runs.

**Checkpoint:** both new tests pass.

---

## Part 5: The debugger

Now for the part that makes Lisp different. You'll add a function with a
bug in it, let it crash, investigate the stopped program, fix the code,
and resume.

### Set up

1. Export `#:stack-pop-n` from `src/package.lisp` and `C-c C-c` the
   `defpackage`.
2. Add these tests to `tests/stack-tests.lisp` and `C-c C-c` each:

   ```lisp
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
       (signals error (stack-pop-n 2 s))))
   ```

3. Add this to `src/stack.lisp` exactly as written. It has a bug; don't
   fix it yet.

   ```lisp
   (defun stack-pop-n (n stack)
     "Pop N items from STACK, returning them in the order they were popped."
     (loop for i from 0 to n
           collect (stack-pop stack)))
   ```

   Compile it with **`C-u C-c C-c`**. The prefix compiles with maximum
   debug information, so every local variable is visible in the debugger.

4. By default FiveAM catches errors and reports them, which is what you
   want for `make test`. Interactively you want the debugger instead:

   ```lisp
   (setf fiveam:*on-error* :debug)
   ```

   (`fiveam:*on-failure* :debug` does the same for failed `is` checks.)

### Crash

Run `(run! 'stack-pop-n-pops-in-order)`. An `*sldb ...*` buffer opens.
It has three sections.

**The condition** is at the top: `Cannot pop from an empty stack.` That's
your own error from Part 3, so something popped once too often.

**The restarts** come next. These are the ways out that the code on the
stack has offered, numbered. Near the top you'll see FiveAM's:

```
0: [RETEST] Rerun the test #<TEST-CASE STACK-POP-N-POPS-IN-ORDER>
1: [IGNORE] Signal an exceptional test failure and abort the test ...
```

and further down, SLIME's `[ABORT] Return to SLIME's top level`. Nothing
has been unwound yet: the program is paused at the moment of the error,
waiting for you to choose.

**The backtrace** is at the bottom, newest call first. Find these frames:

```
(STACK-POP #S(STACK :ITEMS NIL))
(STACK-POP-N 3 #S(STACK :ITEMS NIL))
```

Already a clue: `STACK-POP-N` was asked for 3 items, and the stack is
empty, yet it called `STACK-POP` again.

### Investigate

Move the cursor onto the `STACK-POP-N` frame (`n` and `p` move between
frames), then:

1. **`t`** shows the frame's locals: `N = 3`, the `STACK`, and the loop
   variable `I`. What is `I`? Why is that a problem?
2. **`e`** evaluates an expression *inside that frame*, where it can see
   the locals. Try `(stack-size stack)`, then `(list n i)`.
3. **`i`** does the same but opens the result in the inspector. Try
   `stack`. In the inspector, `RET` on a value dives into it, `l` goes
   back, and `q` closes it.
4. **`v`** jumps to the source of the frame, with the call highlighted.

<details><summary>The bug</summary>

`loop for i from 0 to n` includes `n`, so it runs `n + 1` times: `I` is
3 when the fourth pop fails. It should be `below n`.
</details>

### Fix and resume

Leave the debugger open.

1. In `src/stack.lisp`, change `to` to `below` and press `C-c C-c`. The
   image now has the fixed function, even though a call to the old one is
   paused in the debugger.
2. Switch back to the `*sldb ...*` buffer and invoke `[RETEST]`, either by
   pressing its number or by putting the cursor on it and pressing `RET`.
3. FiveAM reruns the test against the new definition. It passes, and the
   run carries on as if nothing had happened.

You fixed a bug without stopping the program. In a long computation, or
a server, that's the difference between resuming and starting over.

**Why not `r`?** `r` restarts the selected frame, calling the *new*
`stack-pop-n` again with the same arguments. Try it next time: it fails
immediately, because the arguments include a stack that the broken call
already emptied. Restarting a frame doesn't undo side effects, so restart
from a point where the inputs are rebuilt. Here that's the test, which
creates its own stack.

Finally, put FiveAM back to reporting mode:

```lisp
(setf fiveam:*on-error* nil)
```

**Checkpoint:** `(run! 'stack-suite)` is green, with no restarts needed.

---

## Part 6: The rest of the toolbox

Each of these takes a minute. Do them all once so you remember they exist.

1. **Trace.** In `src/stack.lisp`, put the cursor on the name
   `stack-pop` and press `C-c C-t`. Run `(stack-pop-n 2 (let ((s
   (make-stack))) (stack-push 1 s) (stack-push 2 s) s))`. The REPL shows
   every call to `stack-pop` with its argument and return value. `C-c
   C-t` again turns it off. (`C-c T` opens a fuller trace dialog.)
2. **Inspector.** `C-c I`, then enter `(let ((s (make-stack))) (stack-push
   :a s) s)`. Browse the struct and its slots. `q` closes it.
3. **Macro expansion.** In `stack-push`, put the cursor on `(push item
   (stack-items stack))` and press `C-c M-e`. You'll see `push` is a macro
   that expands into a `setf` of the struct slot. Press `C-c M-e` again
   on parts of the expansion to go deeper; `q` collapses it all. Topic 14
   has you write a macro; this is how you'll debug it.
4. **Cross-reference.** In a test file, `M-.` on `stack-pop` jumps to its
   definition; `M-,` jumps back. In `src/stack.lisp`, `C-c C-w c` on
   `stack-pop` lists every function that calls it.
5. **Documentation.** `C-c C-d d` on `stack-pop-n` shows your docstring
   and arglist. `C-c C-d h` on `loop` opens the HyperSpec. The `loop`
   page is long; Section 6.1.2.1.1 covers `for ... from ... to/below`.
6. **`break`.** Put `(break "n=~a" n)` as the first form in the body of
   `stack-pop-n`, `C-c C-c`, and call it. You land in the debugger on
   purpose, with every local available. Press `c` (or the `[CONTINUE]`
   restart) to carry on. Remove the `break` and recompile.

---

## Part 7: Prove it from files, then commit

Your image has picked up a lot this session: `*s*`, traced functions,
scratch tests. None of that is in the files, so check the files alone:

```sh
make test
```

It must pass. Then commit: one commit for the whole topic.

## Definition of done

- [ ] `stack-pop` on an empty stack signals an error; the docstring says so.
- [ ] `stack-to-list` and `stack-pop-n` are exported, documented and tested.
- [ ] Tests cover the empty stack, one item, many items, and the error
      cases (`signals`).
- [ ] `C-c C-d d` shows a docstring for every exported function.
- [ ] `ds-algo.asd` lists `package` before `stack` again.
- [ ] No `break` left in the code; `fiveam:*on-error*` isn't set in any file.
- [ ] `make test` passes.
- [ ] One commit.

## Solutions

Try first. These are one way to do it, not the only one.

<details><summary><code>src/package.lisp</code> export list</summary>

```lisp
  (:export
   ;; stack
   #:stack
   #:make-stack
   #:stack-push
   #:stack-pop
   #:stack-peek
   #:stack-empty-p
   #:stack-size
   #:stack-to-list
   #:stack-pop-n))
```
</details>

<details><summary><code>src/stack.lisp</code> changes</summary>

```lisp
(defun stack-pop (stack)
  "Remove and return the top item of STACK.
Signals an error if STACK is empty."
  (when (stack-empty-p stack)
    (error "Cannot pop from an empty stack."))
  (pop (stack-items stack)))

(defun stack-to-list (stack)
  "Return a fresh list of STACK's items, top first."
  (copy-list (stack-items stack)))

(defun stack-pop-n (n stack)
  "Pop N items from STACK, returning them in the order they were popped.
Signals an error if STACK has fewer than N items."
  (loop repeat n
        collect (stack-pop stack)))
```

`loop repeat n` is the idiom when you don't need the counter. Note that
when `stack-pop-n` fails partway through, the items it already popped are
gone. Making it all-or-nothing (check the size first) is a reasonable
improvement; if you make it, add a test that the stack is unchanged after
the error.
</details>

<details><summary><code>tests/stack-tests.lisp</code> additions</summary>

```lisp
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
```

plus the two `stack-pop-n` tests from Part 5, and the `signals` change in
`stack-starts-empty` from Part 3.
</details>

## Next

Topic 1, list utilities: recursion, `cons` cells, and `labels`. (Not
written yet.)

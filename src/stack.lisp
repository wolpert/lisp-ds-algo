;;;; stack.lisp --- a minimal list-backed stack
;;;;
;;;; Deliberately small: it exists to prove the build/test loop works.
;;;; Curriculum topic #2 revisits it (error on empty pop via a condition,
;;;; a vector-backed variant, a queue).

(in-package :ds-algo)

(defstruct (stack (:constructor make-stack ()))
  "A last-in, first-out collection."
  (items '() :type list))

(defun stack-push (item stack)
  "Push ITEM onto STACK. Returns ITEM."
  (push item (stack-items stack))
  item)

(defun stack-pop (stack)
  "Remove and return the top item of STACK, or errors if it is empty."
  (if (stack-empty-p stack) (error "Cannot pop from an empty stack."))
  (pop (stack-items stack)))

(defun stack-peek (stack)
  "Return the top item of STACK without removing it, or NIL if empty."
  (first (stack-items stack)))

(defun stack-empty-p (stack)
  "True if STACK holds no items."
  (null (stack-items stack)))

(defun stack-size (stack)
  "Number of items in STACK."
  (length (stack-items stack)))

;;;; stack-tests.lisp --- tests for the stack

(in-package :ds-algo/tests)

(def-suite stack-suite :in all-tests :description "Stack tests.")
(in-suite stack-suite)

(test stack-starts-empty
  (let ((s (make-stack)))
    (is (stack-empty-p s))
    (is (= 0 (stack-size s)))
    (is (null (stack-pop s)))))

(test stack-is-lifo
  (let ((s (make-stack)))
    (stack-push 1 s)
    (stack-push 2 s)
    (stack-push 3 s)
    (stack-push 4 s)
    (is (= 3 (stack-size s)))
    (is (= 3 (stack-peek s)))
    (is (equal '(3 2 1)
               (list (stack-pop s) (stack-pop s) (stack-pop s))))
    (is (stack-empty-p s))))

;;;; package.lisp --- the ds-algo package

(defpackage :ds-algo
  (:use :cl)
  (:export
   ;; stack
   #:stack
   #:make-stack
   #:stack-push
   #:stack-pop
   #:stack-peek
   #:stack-empty-p
   #:stack-size))

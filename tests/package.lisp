;;;; package.lisp --- test package and root suite

(defpackage :ds-algo/tests
  (:use :cl :fiveam :ds-algo)
  (:export #:all-tests))

(in-package :ds-algo/tests)

(def-suite all-tests
  :description "Every ds-algo test. Topic suites go :in this one.")

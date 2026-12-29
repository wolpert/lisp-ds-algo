;;;; ds-algo.asd --- system definitions for the library and its tests

(defsystem "ds-algo"
  :description "Data structures and algorithms in Common Lisp."
  :author "Ned Wolpert"
  :license "See LICENSE"
  :version "0.1.0"
  :serial t
  :pathname "src/"
  :components (
	       (:file "package")
               (:file "stack")
	       )       ; add one line per new topic
  :in-order-to ((test-op (test-op "ds-algo/tests"))))

(defsystem "ds-algo/tests"
  :description "FiveAM test suite for ds-algo."
  :depends-on ("ds-algo" "fiveam")
  :serial t
  :pathname "tests/"
  :components ((:file "package")
               (:file "stack-tests"))
  :perform (test-op (o c)
             (symbol-call :fiveam :run!
                          (find-symbol* :all-tests :ds-algo/tests))))

;;; build-info.el --- export the lessons to Texinfo  -*- lexical-binding: t; -*-

;; Run by `make info':
;;   emacs -Q --batch -l docs/build-info.el -f ds-algo-export-texinfo OUTPUT.texi

(require 'ox-texinfo)

(defconst ds-algo-docs-directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory holding manual.org and the lessons.")

(defun ds-algo-link-lessons (_backend)
  "Turn links between lesson files into links inside the manual.
In the .org files a lesson links to [[file:topic-01-lists.org]], which
works in Emacs and on GitHub.  In the manual all lessons are one
document, so point at the lesson's top heading, whose CUSTOM_ID is the
file name without its extension."
  (goto-char (point-min))
  (while (re-search-forward "\\[\\[file:\\([[:alnum:]-]+\\)\\.org\\]" nil t)
    (replace-match "[[#\\1]")))

(defun ds-algo-export-texinfo ()
  "Export manual.org to the Texinfo file named on the command line."
  (let ((output (expand-file-name (pop command-line-args-left)))
        ;; Runs after #+INCLUDE lines are expanded.  A link to a missing
        ;; lesson or heading stops the export with an error.
        (org-export-before-parsing-functions '(ds-algo-link-lessons))
        (org-export-with-broken-links nil)
        ;; Never run code blocks during export.
        (org-export-use-babel nil))
    (with-current-buffer
        (find-file-noselect (expand-file-name "manual.org" ds-algo-docs-directory))
      (org-export-to-file 'texinfo output))))

;;; build-info.el ends here

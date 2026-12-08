;;; my-org.el --- Org mode configuration -*- lexical-binding: t; -*-

(use-package org
  :ensure nil
  :init
  (setq org-directory (expand-file-name "~/org/"))
  (make-directory org-directory t)
  :bind
  (("C-c a" . org-agenda)
   ("C-c c" . org-capture)
   ("C-c l" . org-store-link))
  :hook
  ((org-mode . org-indent-mode)
   (org-mode . visual-line-mode))
  :config
  (setq org-agenda-files
        (mapcar (lambda (file) (expand-file-name file org-directory))
                '("inbox.org" "tasks.org" "projects.org"))
        org-default-notes-file (expand-file-name "inbox.org" org-directory)
        org-log-done 'time
        org-hide-emphasis-markers t
        org-startup-folded 'content
        org-startup-with-inline-images t
        org-todo-keywords
        '((sequence "TODO(t)" "NEXT(n)" "WAIT(w)" "|" "DONE(d)" "CANCELLED(c)")))
  (dolist (file org-agenda-files)
    (unless (file-exists-p file)
      (write-region "" nil file))))

(setq org-capture-templates
      '(("t" "Task" entry (file "inbox.org") "* TODO %?\n  %U\n")
        ("n" "Note" entry (file "inbox.org") "* %?\n  %U\n")
        ("p" "Project" entry (file "projects.org") "* TODO %?\n** Tasks\n")))

(provide 'my-org)
;;; my-org.el ends here

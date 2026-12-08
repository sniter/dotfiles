;;; init.el --- Personal configuration -*- lexical-binding: t; -*-

;; Keep this file as the entry point. Feature configuration lives in lisp/.
(add-to-list 'load-path (expand-file-name "lisp" user-emacs-directory))

(require 'my-packages)
(require 'my-settings)
(require 'my-org)
(require 'my-org-roam)

;; Keep Custom's generated settings in this file.
(custom-set-variables
 '(package-selected-packages '(org-roam)))
(custom-set-faces)

;;; init.el ends here

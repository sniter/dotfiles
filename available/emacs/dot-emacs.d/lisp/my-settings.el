;;; my-settings.el --- General settings -*- lexical-binding: t; -*-

;; Minibuffer completion
(fido-vertical-mode 1)

;; Remember minibuffer history
(savehist-mode 1)

;; Case-insensitive completion
(setq completion-ignore-case t
      read-file-name-completion-ignore-case t
      read-buffer-completion-ignore-case t)

;; Set default font face
(set-face-attribute 'default nil
                    :family "BlexMono Nerd Font Propo Regular"
                    :height 130
                    :weight 'normal)

(provide 'my-settings)
;;; my-settings.el ends here

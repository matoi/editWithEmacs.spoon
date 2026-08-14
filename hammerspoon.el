;;; hammerspoon.el --- Edit macOS text fields through Hammerspoon -*- lexical-binding: t; -*-

;; Copyright (C) 2021 Daniel M. German <dmg@turingmachine.org>
;;                             Jeremy Friesen <emacs@jeremyfriesen.com>
;;

;; Author: Daniel M. German <dmg@turingmachine.org>
;;         Jeremy Friesen <emacs@jeremyfriesen.com>
;; 
;; Maintainer: Daniel M. German <dmg@turingmachine.org>
;;
;; Keywords: hammerspoon, os x
;; Homepage: https://github.com/dmgerman/editWithEmacs.spoon

;; GNU Emacs is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; GNU Emacs is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with GNU Emacs.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Use emacs and hammerspoon to edit text in any input box in os x
;; See: https://github.com/dmgerman/editWithEmacs.spoon
;;

;;; Code:

(require 'seq)

(defgroup hammerspoon nil
  "Edit text in macOS applications via Hammerspoon."
  :group 'external)

(defcustom hammerspoon-buffer-mode 'markdown
  "Major mode used for Hammerspoon editing buffers.

Choose among `markdown', `org', and `text'."
  :type '(choice (const :tag "Markdown" markdown)
                 (const :tag "Org" org)
                 (const :tag "Text" text))
  :group 'hammerspoon)

(defcustom hammerspoon-buffer-name "*hammerspoon_edit*"
  "Name of the buffer used to edit in emacs."
  :type 'string
  :group 'hammerspoon)

(defcustom hammerspoon-edit-display 'current-frame
  "How to display the Hammerspoon editing buffer.

When set to `current-frame', reuse the currently selected frame.
When set to `dedicated-frame', show the editing buffer in a dedicated
frame and close that frame after `hammerspoon-edit-end'."
  :type '(choice (const :tag "Current frame" current-frame)
                 (const :tag "Dedicated frame" dedicated-frame))
  :group 'hammerspoon)

(defcustom hammerspoon-edit-dedicated-frame-title "hammerspoon edit"
  "Title used for dedicated Hammerspoon edit frames."
  :type 'string
  :group 'hammerspoon)

(defcustom hammerspoon-edit-dedicated-frame-width nil
  "Width of dedicated Hammerspoon edit frames.

When nil, let Emacs choose the width."
  :type '(choice (const :tag "Default" nil)
                 integer)
  :group 'hammerspoon)

(defcustom hammerspoon-edit-dedicated-frame-height nil
  "Height of dedicated Hammerspoon edit frames.

When nil, let Emacs choose the height."
  :type '(choice (const :tag "Default" nil)
                 integer)
  :group 'hammerspoon)

(defcustom hammerspoon-edit-dedicated-frame-left nil
  "Left position of dedicated Hammerspoon edit frames.

When nil, let Emacs choose the horizontal position."
  :type '(choice (const :tag "Default" nil)
                 integer)
  :group 'hammerspoon)

(defcustom hammerspoon-edit-dedicated-frame-top nil
  "Top position of dedicated Hammerspoon edit frames.

When nil, let Emacs choose the vertical position."
  :type '(choice (const :tag "Default" nil)
                 integer)
  :group 'hammerspoon)

(defcustom hammerspoon-edit-dedicated-frame-parameters nil
  "Additional frame parameters used for dedicated Hammerspoon edit frames.

These parameters are merged after the standard title, size, and position
settings, so they can be used for further customization."
  :type '(alist :key-type symbol :value-type sexp)
  :group 'hammerspoon)

(defcustom hammerspoon-edit-confirm-cancel t
  "When non-nil, ask for confirmation before canceling a modified edit session."
  :type 'boolean
  :group 'hammerspoon)

(defun hammerspoon--buffer-mode-function ()
  "Resolve `hammerspoon-buffer-mode' to a major mode function."
  (pcase hammerspoon-buffer-mode
    ('markdown 'markdown-mode)
    ('org 'org-mode)
    ('text 'text-mode)
    (_ 'text-mode)))

(defun hammerspoon--activate-buffer-mode ()
  "Activate `hammerspoon-buffer-mode' with a safe fallback."
  (let ((mode-function (hammerspoon--buffer-mode-function)))
    (if (fboundp mode-function)
        (funcall mode-function)
      (text-mode))))

(defvar hammerspoon-edit-minor-map nil
  "Keymap used in hammer-edit-minor-mode.")

(defvar-local hammerspoon-edit-frame nil
  "Frame displaying the active Hammerspoon editing buffer.")

(defun hammerspoon--dedicated-frame-parameters ()
  "Build frame parameters for dedicated Hammerspoon edit frames."
  (append
   (delq nil
         `((hammerspoon-edit-frame . t)
           (minibuffer . t)
           (name . ,hammerspoon-edit-dedicated-frame-title)
           ,(and hammerspoon-edit-dedicated-frame-width
                 `(width . ,hammerspoon-edit-dedicated-frame-width))
           ,(and hammerspoon-edit-dedicated-frame-height
                 `(height . ,hammerspoon-edit-dedicated-frame-height))
           ,(and hammerspoon-edit-dedicated-frame-left
                 `(left . ,hammerspoon-edit-dedicated-frame-left))
           ,(and hammerspoon-edit-dedicated-frame-top
                 `(top . ,hammerspoon-edit-dedicated-frame-top))))
   hammerspoon-edit-dedicated-frame-parameters))

(defun hammerspoon--make-dedicated-frame ()
  "Create and return a dedicated frame for Hammerspoon editing."
  (let ((frame (make-frame (hammerspoon--dedicated-frame-parameters))))
    (select-frame-set-input-focus frame)
    frame))

(defun hammerspoon--display-edit-buffer (buffer)
  "Display BUFFER according to `hammerspoon-edit-display'."
  (if (eq hammerspoon-edit-display 'dedicated-frame)
      (let* ((frame (or (and (frame-live-p hammerspoon-edit-frame)
                             hammerspoon-edit-frame)
                        (hammerspoon--make-dedicated-frame)))
             (window (frame-selected-window frame)))
        (setq-local hammerspoon-edit-frame frame)
        (select-frame-set-input-focus frame)
        (set-window-buffer window buffer)
        (set-window-dedicated-p window t))
    (let ((frame (hammerspoon--target-frame)))
      (setq-local hammerspoon-edit-frame nil)
      (with-selected-frame frame
        (switch-to-buffer buffer))
      (when (display-graphic-p frame)
        (select-frame-set-input-focus frame)))))

(defun hammerspoon--target-frame ()
  "Return the frame in which a Hammerspoon edit should be displayed.
Prefer the selected frame when it is graphical, then another graphical frame.
The selected terminal frame is retained only when no graphical frame exists."
  (let ((selected (selected-frame)))
    (if (display-graphic-p selected)
        selected
      (or (seq-find #'display-graphic-p (frame-list))
          selected))))

(defun hammerspoon--close-edit-frame ()
  "Close the dedicated Hammerspoon edit frame for the current buffer."
  (let ((frame hammerspoon-edit-frame))
    (setq-local hammerspoon-edit-frame nil)
    (when (frame-live-p frame)
      (delete-frame frame))))

(defun hammerspoon--dismiss-edit-buffer ()
  "Dismiss the active Hammerspoon edit buffer from the current window."
  (let ((frame hammerspoon-edit-frame))
    (if (frame-live-p frame)
        (hammerspoon--close-edit-frame)
      (let ((buffer (current-buffer))
            (window (selected-window)))
        (bury-buffer buffer)
        (unless (eq (window-buffer window) buffer)
          (set-window-buffer window (other-buffer buffer t)))))))

(unless hammerspoon-edit-minor-map
  (let ((map (make-sparse-keymap)))

    (define-key map (kbd "C-c C-c") 'hammerspoon-edit-end)
    (define-key map (kbd "C-c C-k") 'hammerspoon-edit-cancel)
    (define-key map (kbd "C-c m")   'hammerspoon-toggle-mode)
    (define-key map (kbd "C-c h")   'hammerspoon-test) ;; for testing

    (setq hammerspoon-edit-minor-map map)))

(define-minor-mode hammerspoon-edit-minor-mode
  "Minor mode to help with editing with hammerspoon"

  :global nil
  :lighter   "_hs-edit_"
  :keymap hammerspoon-edit-minor-map

  ;; if disabling `undo-tree-mode', rebuild `buffer-undo-list' from tree so
  ;; Emacs undo can work
  )

(defun hammerspoon-toggle-mode ()
  "Cycle the edit buffer major mode through Markdown, Org, and Text."
  (interactive)
  (cond
   ((derived-mode-p 'markdown-mode)
    (org-mode))
   ((derived-mode-p 'org-mode)
    (text-mode))
   (t
    (if (fboundp 'markdown-mode)
        (markdown-mode)
      (text-mode))))
  (hammerspoon-edit-minor-mode))

(defun hammerspoon-do (command)
  "Send Hammerspoon the given COMMAND and return non-nil on success."
  (interactive "sHammerspoon Command:")
  (let ((hs-binary (executable-find "hs")))
    (if hs-binary
        (condition-case error-data
            (let ((status (call-process hs-binary nil 0 nil "-c" command)))
              (if (and (integerp status) (zerop status))
                  t
                (message "Hammerspoon command failed with status %s" status)
                nil))
          (error
           (message "Hammerspoon command failed: %s"
                    (error-message-string error-data))
           nil))
      (message "Hammerspoon hs executable not found; enable the hs.ipc CLI")
      nil)))

(defun hammerspoon--clipboard-text ()
  "Return system clipboard text without consulting `kill-ring'.
On macOS, use pbpaste so this also works when a terminal frame is selected."
  (let ((pbpaste (executable-find "pbpaste")))
    (cond
     (pbpaste
      (with-temp-buffer
        (when (zerop (call-process pbpaste nil t nil))
          (buffer-string))))
     ((display-graphic-p)
      (condition-case nil
          (gui-get-selection 'CLIPBOARD 'STRING)
        (error nil))))))

(defun hammerspoon--set-clipboard-text (text)
  "Put TEXT on the system clipboard and `kill-ring'.
Return non-nil when the system clipboard was updated."
  (kill-new text)
  (let ((pbcopy (executable-find "pbcopy")))
    (cond
     (pbcopy
      (with-temp-buffer
        (insert text)
        (zerop (call-process-region (point-min) (point-max)
                                    pbcopy nil nil nil))))
     ((display-graphic-p)
      (condition-case nil
          (progn
            (gui-set-selection 'CLIPBOARD text)
            t)
        (error nil)))
     (t nil))))

(defun hammerspoon--lua-quote-single (str)
  "Escape STR for use inside a Lua single-quoted string literal."
  (replace-regexp-in-string "[\\\\']" "\\\\\\&" (or str "")))

(defun hammerspoon-alert (message)
  "Show given MESSAGE via Hammerspoon's alert system."
  (hammerspoon-do
   (concat "hs.alert.show('" (hammerspoon--lua-quote-single message) "', 1)")))

(defun hammerspoon-test ()
  "Show a test message via Hammerspoon's alert system.

If you see a message, Hammerspoon is working correctly."
  (interactive)
  (hammerspoon-alert "Hammerspoon test message..."))

(defun hammerspoon-edit-end ()
  "Send, via Hammerspoon, contents of buffer back to originating window."
  (interactive)
  (unless (hammerspoon--set-clipboard-text
           (buffer-substring-no-properties (point-min) (point-max)))
    (user-error "Could not place the edited text on the system clipboard"))
  (if (hammerspoon-do "spoon.editWithEmacs:endEditing()")
      (hammerspoon--dismiss-edit-buffer)
    (user-error "Could not return text through Hammerspoon; edit buffer preserved")))

(defun hammerspoon-edit-cancel ()
  "Cancel the active Hammerspoon edit session."
  (interactive)
  (when (or (not hammerspoon-edit-confirm-cancel)
            (not (buffer-modified-p))
            (yes-or-no-p "Discard changes and cancel this Hammerspoon edit session? "))
    (if (hammerspoon-do "spoon.editWithEmacs:cancelEditing()")
        (hammerspoon--dismiss-edit-buffer)
      (user-error "Could not cancel through Hammerspoon; edit buffer preserved"))))

(defun hammerspoon-edit-begin ()
  "Receive, from Hammerspoon, text to edit in Emacs"
  (interactive)
  (let ((hs-edit-buffer (get-buffer-create hammerspoon-buffer-name))
        (transfer-text (hammerspoon--clipboard-text)))
    (with-current-buffer hs-edit-buffer
      (when (buffer-modified-p)
        (user-error "Existing Hammerspoon edit buffer contains unsent changes"))
      (hammerspoon--display-edit-buffer hs-edit-buffer)
      (erase-buffer) ; Ensure we have a clean buffer
      (when transfer-text
        (insert transfer-text))
      (goto-char (point-min))
      (set-buffer-modified-p nil)
      (hammerspoon--activate-buffer-mode)
      (hammerspoon-edit-minor-mode))
    (message "Type C-c C-c to send back to originating window")))


(provide 'hammerspoon)

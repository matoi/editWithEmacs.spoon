;;; test-hammerspoon.el --- Tests for hammerspoon.el  -*- lexical-binding: t; -*-

;;; Commentary:

;; Run with:
;;   emacs --batch -Q -L . -l test-hammerspoon.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'hammerspoon)

;;; --- hammerspoon--buffer-mode-function ---

(ert-deftest test-buffer-mode/markdown ()
  "Markdown mode symbol is resolved."
  (let ((hammerspoon-buffer-mode 'markdown))
    (should (eq 'markdown-mode (hammerspoon--buffer-mode-function)))))

(ert-deftest test-buffer-mode/org ()
  "Org mode symbol is resolved."
  (let ((hammerspoon-buffer-mode 'org))
    (should (eq 'org-mode (hammerspoon--buffer-mode-function)))))

(ert-deftest test-buffer-mode/text ()
  "Text mode symbol is resolved."
  (let ((hammerspoon-buffer-mode 'text))
    (should (eq 'text-mode (hammerspoon--buffer-mode-function)))))

(ert-deftest test-buffer-mode/unknown ()
  "Unknown mode falls back to text-mode."
  (let ((hammerspoon-buffer-mode 'nonexistent))
    (should (eq 'text-mode (hammerspoon--buffer-mode-function)))))

;;; --- hammerspoon--activate-buffer-mode ---

(ert-deftest test-activate-buffer-mode/fallback ()
  "When configured mode is unavailable, falls back to text-mode."
  (let ((hammerspoon-buffer-mode 'markdown))
    ;; markdown-mode is not available in batch, should fall back
    (with-temp-buffer
      (hammerspoon--activate-buffer-mode)
      (should (or (derived-mode-p 'markdown-mode)
                  (derived-mode-p 'text-mode))))))

(ert-deftest test-activate-buffer-mode/text ()
  "Text mode is always available."
  (let ((hammerspoon-buffer-mode 'text))
    (with-temp-buffer
      (hammerspoon--activate-buffer-mode)
      (should (derived-mode-p 'text-mode)))))

;;; --- hammerspoon--lua-quote-single ---

(ert-deftest test-hammerspoon-do/success ()
  "A zero hs exit status is reported as success."
  (cl-letf (((symbol-function 'executable-find) (lambda (_) "/usr/bin/hs"))
            ((symbol-function 'call-process) (lambda (&rest _) 0)))
    (should (hammerspoon-do "return true"))))

(ert-deftest test-hammerspoon-do/failure ()
  "A nonzero hs exit status is reported as failure."
  (cl-letf (((symbol-function 'executable-find) (lambda (_) "/usr/bin/hs"))
            ((symbol-function 'call-process) (lambda (&rest _) 1)))
    (should-not (hammerspoon-do "error('test')"))))

(ert-deftest test-hammerspoon-do/missing-cli ()
  "A missing hs CLI is reported as failure."
  (cl-letf (((symbol-function 'executable-find) (lambda (_) nil)))
    (should-not (hammerspoon-do "return true"))))

(ert-deftest test-lua-quote-single/plain ()
  "Plain string passes through unchanged."
  (should (equal "hello" (hammerspoon--lua-quote-single "hello"))))

(ert-deftest test-lua-quote-single/single-quote ()
  "Single quote is escaped."
  (should (equal "it\\'s" (hammerspoon--lua-quote-single "it's"))))

(ert-deftest test-lua-quote-single/backslash ()
  "Backslash is escaped."
  (should (equal "a\\\\b" (hammerspoon--lua-quote-single "a\\b"))))

(ert-deftest test-lua-quote-single/nil ()
  "nil returns empty string."
  (should (equal "" (hammerspoon--lua-quote-single nil))))

(ert-deftest test-lua-quote-single/injection ()
  "Lua injection via closing quote is escaped."
  (let ((malicious "x' .. os.execute('id') .. 'y"))
    (let ((result (hammerspoon--lua-quote-single malicious)))
      ;; No unescaped single quotes should remain
      (should-not (string-match-p "[^\\\\]'" result))
      ;; The original content is preserved (just escaped)
      (should (string-match-p "os\\.execute" result)))))

(ert-deftest test-lua-quote-single/multiple-quotes ()
  "Multiple single quotes are all escaped."
  (should (equal "a\\'b\\'c" (hammerspoon--lua-quote-single "a'b'c"))))

(ert-deftest test-lua-quote-single/mixed ()
  "Both backslash and single quote in one string."
  (should (equal "a\\\\\\'b" (hammerspoon--lua-quote-single "a\\'b"))))

;;; --- hammerspoon--dedicated-frame-parameters ---

(ert-deftest test-frame-params/defaults ()
  "Default parameters include name and minibuffer."
  (let ((hammerspoon-edit-dedicated-frame-title "test frame")
        (hammerspoon-edit-dedicated-frame-width nil)
        (hammerspoon-edit-dedicated-frame-height nil)
        (hammerspoon-edit-dedicated-frame-left nil)
        (hammerspoon-edit-dedicated-frame-top nil)
        (hammerspoon-edit-dedicated-frame-parameters nil))
    (let ((params (hammerspoon--dedicated-frame-parameters)))
      (should (assq 'hammerspoon-edit-frame params))
      (should (equal t (cdr (assq 'hammerspoon-edit-frame params))))
      (should (equal "test frame" (cdr (assq 'name params))))
      (should (equal t (cdr (assq 'minibuffer params))))
      ;; width/height should be absent when nil
      (should-not (assq 'width params))
      (should-not (assq 'height params)))))

(ert-deftest test-frame-params/with-size ()
  "Size parameters are included when set."
  (let ((hammerspoon-edit-dedicated-frame-title "test")
        (hammerspoon-edit-dedicated-frame-width 120)
        (hammerspoon-edit-dedicated-frame-height 50)
        (hammerspoon-edit-dedicated-frame-left 100)
        (hammerspoon-edit-dedicated-frame-top 200)
        (hammerspoon-edit-dedicated-frame-parameters nil))
    (let ((params (hammerspoon--dedicated-frame-parameters)))
      (should (equal 120 (cdr (assq 'width params))))
      (should (equal 50 (cdr (assq 'height params))))
      (should (equal 100 (cdr (assq 'left params))))
      (should (equal 200 (cdr (assq 'top params)))))))

(ert-deftest test-frame-params/extra-parameters ()
  "Additional frame parameters are merged."
  (let ((hammerspoon-edit-dedicated-frame-title "test")
        (hammerspoon-edit-dedicated-frame-width nil)
        (hammerspoon-edit-dedicated-frame-height nil)
        (hammerspoon-edit-dedicated-frame-left nil)
        (hammerspoon-edit-dedicated-frame-top nil)
        (hammerspoon-edit-dedicated-frame-parameters '((alpha . 0.9))))
    (let ((params (hammerspoon--dedicated-frame-parameters)))
      (should (equal 0.9 (cdr (assq 'alpha params)))))))

;;; --- hammerspoon-edit-begin (buffer setup) ---

(ert-deftest test-edit-begin/buffer-created ()
  "Edit begin creates the named buffer with minor mode active."
  (let ((hammerspoon-buffer-name "*test-hs-edit*")
        (hammerspoon-buffer-mode 'text)
        (hammerspoon-edit-display 'current-frame))
    ;; Stub clipboard to return known text
    (cl-letf (((symbol-function 'hammerspoon--clipboard-text)
               (lambda () "hello from clipboard")))
      (hammerspoon-edit-begin)
      (let ((buf (get-buffer "*test-hs-edit*")))
        (should buf)
        (with-current-buffer buf
          (should (derived-mode-p 'text-mode))
          (should hammerspoon-edit-minor-mode)
          (should (equal "hello from clipboard"
                         (buffer-substring-no-properties (point-min) (point-max))))
          (should-not (buffer-modified-p)))
        (kill-buffer buf)))))

(ert-deftest test-edit-begin/nil-clipboard ()
  "Edit begin with nil clipboard creates an empty buffer."
  (let ((hammerspoon-buffer-name "*test-hs-edit-nil*")
        (hammerspoon-buffer-mode 'text)
        (hammerspoon-edit-display 'current-frame))
    (cl-letf (((symbol-function 'hammerspoon--clipboard-text)
               (lambda () nil)))
      (hammerspoon-edit-begin)
      (let ((buf (get-buffer "*test-hs-edit-nil*")))
        (should buf)
        (with-current-buffer buf
          (should (equal "" (buffer-substring-no-properties
                            (point-min) (point-max)))))
        (kill-buffer buf)))))

(ert-deftest test-edit-begin/point-at-beginning ()
  "Point is at the beginning of the buffer after edit-begin."
  (let ((hammerspoon-buffer-name "*test-hs-edit-point*")
        (hammerspoon-buffer-mode 'text)
        (hammerspoon-edit-display 'current-frame))
    (cl-letf (((symbol-function 'hammerspoon--clipboard-text)
               (lambda () "some text here")))
      (hammerspoon-edit-begin)
      (let ((buf (get-buffer "*test-hs-edit-point*")))
        (should buf)
        (with-current-buffer buf
          (should (= (point) (point-min))))
        (kill-buffer buf)))))

(ert-deftest test-edit-begin/refuses-to-overwrite-modified-buffer ()
  "A stale edit buffer with unsent changes is preserved."
  (let* ((hammerspoon-buffer-name "*test-hs-edit-modified*")
         (buf (get-buffer-create hammerspoon-buffer-name)))
    (unwind-protect
        (progn
          (with-current-buffer buf
            (insert "unsent text"))
          (cl-letf (((symbol-function 'hammerspoon--clipboard-text)
                     (lambda () "new text")))
            (should-error (hammerspoon-edit-begin) :type 'user-error))
          (with-current-buffer buf
            (should (equal (buffer-string) "unsent text"))))
      (kill-buffer buf))))

(ert-deftest test-clipboard-text/uses-pbpaste-in-terminal ()
  "Clipboard transfer remains available with a terminal frame selected."
  (cl-letf (((symbol-function 'executable-find)
             (lambda (program) (and (equal program "pbpaste") "/usr/bin/pbpaste")))
            ((symbol-function 'call-process)
             (lambda (&rest _arguments)
               (insert "terminal clipboard")
               0)))
    (should (equal (hammerspoon--clipboard-text) "terminal clipboard"))))

(ert-deftest test-target-frame/prefers-graphical-frame ()
  "A graphical frame is preferred over the selected terminal frame."
  (let ((terminal-frame 'terminal)
        (graphical-frame 'graphical))
    (cl-letf (((symbol-function 'selected-frame) (lambda () terminal-frame))
              ((symbol-function 'frame-list)
               (lambda () (list terminal-frame graphical-frame)))
              ((symbol-function 'display-graphic-p)
               (lambda (&optional frame) (eq frame graphical-frame))))
      (should (eq (hammerspoon--target-frame) graphical-frame)))))

;;; --- hammerspoon--dismiss-edit-buffer ---

(ert-deftest test-dismiss/no-frame ()
  "Dismiss without a dedicated frame buries the buffer."
  (let ((buf (get-buffer-create "*test-dismiss*")))
    (with-current-buffer buf
      (setq-local hammerspoon-edit-frame nil))
    (with-current-buffer buf
      (hammerspoon--dismiss-edit-buffer))
    ;; Buffer should still exist but be buried
    (should (buffer-live-p buf))
    (kill-buffer buf)))

;;; --- hammerspoon-edit-cancel confirmation ---

(ert-deftest test-cancel/unmodified-no-prompt ()
  "Cancel on an unmodified buffer proceeds without prompting."
  (let ((hammerspoon-buffer-name "*test-hs-cancel*")
        (hammerspoon-buffer-mode 'text)
        (hammerspoon-edit-display 'current-frame)
        (hammerspoon-edit-confirm-cancel t)
        (hs-called nil))
    (cl-letf (((symbol-function 'hammerspoon--clipboard-text) (lambda () "text"))
              ((symbol-function 'hammerspoon-do) (lambda (cmd) (setq hs-called cmd)))
              ((symbol-function 'hammerspoon--dismiss-edit-buffer) #'ignore))
      (hammerspoon-edit-begin)
      (let ((buf (get-buffer "*test-hs-cancel*")))
        (with-current-buffer buf
          ;; Buffer is unmodified, cancel should not prompt
          (hammerspoon-edit-cancel)
          (should (equal "spoon.editWithEmacs:cancelEditing()" hs-called)))
        (when (buffer-live-p buf) (kill-buffer buf))))))

(ert-deftest test-cancel/confirm-disabled ()
  "Cancel proceeds without prompt when confirm-cancel is nil."
  (let ((hammerspoon-buffer-name "*test-hs-cancel2*")
        (hammerspoon-buffer-mode 'text)
        (hammerspoon-edit-display 'current-frame)
        (hammerspoon-edit-confirm-cancel nil)
        (hs-called nil))
    (cl-letf (((symbol-function 'hammerspoon--clipboard-text) (lambda () "text"))
              ((symbol-function 'hammerspoon-do) (lambda (cmd) (setq hs-called cmd)))
              ((symbol-function 'hammerspoon--dismiss-edit-buffer) #'ignore))
      (hammerspoon-edit-begin)
      (let ((buf (get-buffer "*test-hs-cancel2*")))
        (with-current-buffer buf
          ;; Modify buffer
          (insert "modification")
          ;; With confirm-cancel nil, should still cancel without prompt
          (hammerspoon-edit-cancel)
          (should (equal "spoon.editWithEmacs:cancelEditing()" hs-called)))
        (when (buffer-live-p buf) (kill-buffer buf))))))

;;; --- hammerspoon-edit-end ---

(ert-deftest test-edit-end/calls-hammerspoon ()
  "Edit end copies buffer contents and calls Hammerspoon."
  (let ((hammerspoon-buffer-name "*test-hs-end*")
        (hammerspoon-buffer-mode 'text)
        (hammerspoon-edit-display 'current-frame)
        (hs-called nil))
    (cl-letf (((symbol-function 'hammerspoon--clipboard-text) (lambda () "original"))
              ((symbol-function 'hammerspoon--set-clipboard-text)
               (lambda (text) (kill-new text) t))
              ((symbol-function 'hammerspoon-do)
               (lambda (cmd) (setq hs-called cmd) t))
              ((symbol-function 'hammerspoon--dismiss-edit-buffer) #'ignore))
      (hammerspoon-edit-begin)
      (let ((buf (get-buffer "*test-hs-end*")))
        (with-current-buffer buf
          (hammerspoon-edit-end)
          (should (equal "spoon.editWithEmacs:endEditing()" hs-called))
          ;; Buffer content should be on the kill ring
          (should (equal "original" (car kill-ring))))
        (when (buffer-live-p buf) (kill-buffer buf))))))

(ert-deftest test-edit-end/preserves-buffer-when-hammerspoon-fails ()
  "A failed IPC request must not dismiss the edit buffer."
  (let ((dismissed nil))
    (with-temp-buffer
      (insert "unsent")
      (cl-letf (((symbol-function 'hammerspoon--set-clipboard-text) (lambda (_) t))
                ((symbol-function 'hammerspoon-do) (lambda (_) nil))
                ((symbol-function 'hammerspoon--dismiss-edit-buffer)
                 (lambda () (setq dismissed t))))
        (should-error (hammerspoon-edit-end) :type 'user-error)
        (should-not dismissed)
        (should (equal (buffer-string) "unsent"))))))

(ert-deftest test-cancel/preserves-buffer-when-hammerspoon-fails ()
  "A failed cancel request must not dismiss the edit buffer."
  (let ((hammerspoon-edit-confirm-cancel nil)
        (dismissed nil))
    (with-temp-buffer
      (insert "unsent")
      (cl-letf (((symbol-function 'hammerspoon-do) (lambda (_) nil))
                ((symbol-function 'hammerspoon--dismiss-edit-buffer)
                 (lambda () (setq dismissed t))))
        (should-error (hammerspoon-edit-cancel) :type 'user-error)
        (should-not dismissed)))))

;;; --- Keymap ---

(ert-deftest test-keymap/bindings-exist ()
  "Minor mode keymap has the expected bindings."
  (should hammerspoon-edit-minor-map)
  (should (eq 'hammerspoon-edit-end
              (lookup-key hammerspoon-edit-minor-map (kbd "C-c C-c"))))
  (should (eq 'hammerspoon-edit-cancel
              (lookup-key hammerspoon-edit-minor-map (kbd "C-c C-k"))))
  (should (eq 'hammerspoon-toggle-mode
              (lookup-key hammerspoon-edit-minor-map (kbd "C-c m"))))
  (should (eq 'hammerspoon-test
              (lookup-key hammerspoon-edit-minor-map (kbd "C-c h")))))

;;; --- hammerspoon-toggle-mode ---

(ert-deftest test-toggle-mode/from-text ()
  "Toggle from text-mode goes to markdown (or text if markdown unavailable)."
  (with-temp-buffer
    (text-mode)
    (hammerspoon-toggle-mode)
    ;; In batch mode, markdown-mode may not exist, so it stays at markdown or text
    (should (or (derived-mode-p 'markdown-mode)
                (derived-mode-p 'text-mode)))
    (should hammerspoon-edit-minor-mode)))

(ert-deftest test-toggle-mode/from-org ()
  "Toggle from org-mode goes to text-mode."
  (with-temp-buffer
    (when (fboundp 'org-mode)
      (org-mode)
      (hammerspoon-toggle-mode)
      (should (derived-mode-p 'text-mode))
      (should hammerspoon-edit-minor-mode))))

(provide 'test-hammerspoon)

;;; test-hammerspoon.el ends here

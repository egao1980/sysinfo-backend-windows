(defpackage #:sysinfo-backend-windows/tests
  (:use #:cl #:rove)
  (:local-nicknames (#:si #:sysinfo-protocol)
                    (#:win #:sysinfo-backend-windows)
                    (#:suite #:sysinfo-protocol/suite)
                    (#:parity #:sysinfo-protocol/parity)))

(in-package #:sysinfo-backend-windows/tests)

(defun windows-p () (member :windows *features*))

(defun backend () (win:make-windows-sysinfo-backend))

(defun report (failures)
  (format nil "~{~s~^~%~}" failures))

(defmacro deftest-windows (name &body body)
  `(deftest ,name
     (if (not (windows-p)) (skip "Windows only") (progn ,@body))))

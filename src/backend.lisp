(in-package #:sysinfo-backend-windows)

(defclass windows-sysinfo-backend (si:sysinfo-backend) ()
  (:documentation "kernel32, ntdll, psapi and iphlpapi. Off Windows the class
exists but supports nothing."))

(defun make-windows-sysinfo-backend ()
  (make-instance 'windows-sysinfo-backend))

(defun use-windows-sysinfo-backend ()
  "Make a Windows backend the default (*SYSINFO-BACKEND*). → the backend."
  (setf si:*sysinfo-backend* (make-windows-sysinfo-backend)))

;;; Defined in cpu.lisp, which loads later.
#+(or windows win32)
(declaim (ftype (function () t) %read-cpu-frequency))

;;; Everything but the load average (Windows has none). No method off Windows.
(defmethod si:backend-supports-p ((b windows-sysinfo-backend) metric)
  #+(or windows win32)
  (case metric
    (:load-average nil)
    ;; Only when the OS answers (a VM may not): the same probe as the method.
    (:cpu-frequency (and (%read-cpu-frequency) t))
    (t (and (member metric si:+metrics+) t)))
  #-(or windows win32)
  (progn metric nil))

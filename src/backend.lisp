(in-package #:sysinfo-backend-windows)

(defclass windows-sysinfo-backend (si:sysinfo-backend) ()
  (:documentation "kernel32, ntdll, psapi and iphlpapi. Off Windows the class
exists but supports nothing."))

(defun make-windows-sysinfo-backend ()
  (make-instance 'windows-sysinfo-backend))

(defun use-windows-sysinfo-backend ()
  "Make a Windows backend the default (*SYSINFO-BACKEND*). → the backend."
  (setf si:*sysinfo-backend* (make-windows-sysinfo-backend)))

;;; Contract stub: no metric yet.
(defmethod si:backend-supports-p ((b windows-sysinfo-backend) metric)
  (declare (ignore metric))
  nil)

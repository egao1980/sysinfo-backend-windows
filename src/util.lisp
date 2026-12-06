(in-package #:sysinfo-backend-windows)

;;; Pure helpers, loaded on every OS. Contract stubs.

(defun %filetime-unix-seconds (filetime)
  "FILETIME (100 ns ticks since 1601-01-01 UTC, integer) → seconds since the
Unix epoch (double-float)."
  (declare (ignore filetime))
  (error "not implemented"))

(defun %ticks-seconds (ticks)
  "A duration in 100 ns ticks → seconds (double-float)."
  (declare (ignore ticks))
  (error "not implemented"))

(defun %drive-options (drive-type read-only-p)
  "GetDriveType code and the volume's read-only flag → mount options as
psutil prints them, split: (\"rw\" \"fixed\"), (\"ro\" \"cdrom\")."
  (declare (ignore drive-type read-only-p))
  (error "not implemented"))

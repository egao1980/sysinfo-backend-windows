(in-package #:sysinfo-backend-windows)

;;; Loading on Windows makes this the default backend unless one is set.
#+windows
(unless si:*sysinfo-backend*
  (use-windows-sysinfo-backend))

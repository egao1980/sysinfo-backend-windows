(defpackage #:sysinfo-backend-windows
  (:use #:cl)
  (:local-nicknames (#:si #:sysinfo-protocol))
  (:export #:windows-sysinfo-backend
           #:make-windows-sysinfo-backend
           #:use-windows-sysinfo-backend))

(in-package #:sysinfo-backend-windows)

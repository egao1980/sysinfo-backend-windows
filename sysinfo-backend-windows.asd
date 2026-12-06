(defsystem "sysinfo-backend-windows"
  :version "0.1.0"
  :description "Windows backend for sysinfo-protocol (kernel32, ntdll, psapi, iphlpapi)"
  :author "egao1980"
  :license "MIT"
  ;; System DLLs only: nothing to ship.
  :depends-on ((:version "sysinfo-protocol" "0.1.1") "cffi" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "backend")
               ;; Pure helpers: loaded and tested on every OS.
               (:file "util")
               (:file "register"))
  :in-order-to ((test-op (test-op "sysinfo-backend-windows/tests"))))

(defsystem "sysinfo-backend-windows/tests"
  :depends-on ("sysinfo-backend-windows" "sysinfo-protocol/suite" "sysinfo-protocol/parity" "rove")
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "suite-test")
               (:file "parity-test")
               (:file "backend-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))

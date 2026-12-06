(in-package #:sysinfo-backend-windows/tests)

;;; sysinfo-protocol/suite: every check passes on this Windows machine.
;;; Windows has no load average; a VM may not report a CPU frequency.

(deftest-windows windows-suite
  (multiple-value-bind (failures passed skipped) (suite:run-sysinfo-suite :backend (backend))
    (ok (null failures) (report failures))
    (ok (>= (length passed) 12) (format nil "passed ~s" passed))
    (ok (member 'suite::load-average skipped) "no load average on Windows")
    (ok (subsetp skipped '(suite::load-average suite::cpu-frequency))
        (format nil "skipped ~s" skipped))))

(deftest-windows windows-default-backend
  (ok (typep si:*sysinfo-backend* 'win:windows-sysinfo-backend)
      "loading sets *sysinfo-backend*"))

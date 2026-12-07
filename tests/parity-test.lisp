(in-package #:sysinfo-backend-windows/tests)

;;; psutil on the same machine (uv run --with psutil). Skipped without uv.

(deftest windows-psutil-parity
  (cond ((not (windows-p)) (skip "Windows only"))
        ((not (parity:psutil-available-p))
         ;; CI installs uv (test.yml): a skip there would hide a broken setup.
         (if (uiop:getenv "CI")
             (fail "uv / psutil not available in CI")
             (skip "uv / psutil not available")))
        (t (multiple-value-bind (failures passed skipped)
               (parity:run-psutil-parity :backend (backend))
             (ok (null failures) (report failures))
             (ok (subsetp skipped '(parity::load-average))
                 (format nil "skipped ~s" skipped))
             (ok (>= (length passed) 12) (format nil "passed ~s" passed))))))

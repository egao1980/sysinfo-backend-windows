(in-package #:sysinfo-backend-windows/tests)

;;; Pure helpers: every OS.

(deftest filetime-conversion
  (ok (= 0d0 (win::%filetime-unix-seconds 116444736000000000)) "1970-01-01")
  (ok (= 1.5d0 (win::%filetime-unix-seconds 116444736015000000)))
  (ok (typep (win::%filetime-unix-seconds 133000000000000000) 'double-float))
  (ok (= 2d0 (win::%ticks-seconds 20000000)))
  (ok (= 0d0 (win::%ticks-seconds 0))))

(deftest drive-options
  (ok (equal '("rw" "removable") (win::%drive-options 2 nil)))
  (ok (equal '("rw" "fixed") (win::%drive-options 3 nil)))
  (ok (equal '("rw" "remote") (win::%drive-options 4 nil)))
  (ok (equal '("ro" "cdrom") (win::%drive-options 5 t)))
  (ok (equal '("rw" "ramdisk") (win::%drive-options 6 nil))))

;;; Off Windows the system loads and supports nothing.

(deftest off-windows-supports-nothing
  (if (windows-p)
      (skip "off Windows only")
      (let ((b (backend)))
        (ok (notany (lambda (metric) (si:backend-supports-p b metric)) si:+metrics+))
        (ok (signals (si:backend-cpu-count b t) 'si:unsupported-metric))
        (ok (signals (si:backend-process-info b 0) 'si:unsupported-metric))
        (ok (not (typep si:*sysinfo-backend* 'win:windows-sysinfo-backend))
            "loading does not set *sysinfo-backend*"))))

;;; Live.

(deftest-windows supported-metrics
  (let ((b (backend)))
    (ok (not (si:backend-supports-p b :load-average)))
    (ok (signals (si:backend-load-average b) 'si:unsupported-metric))
    (ok (every (lambda (metric) (si:backend-supports-p b metric))
               (set-difference si:+metrics+ '(:load-average :cpu-frequency))))))

(deftest-windows cpu-times-fields
  (let ((times (si:backend-cpu-times (backend))))
    (ok (typep (si:cpu-times-irq times) 'double-float) "interrupt time")
    (ok (null (si:cpu-times-nice times)))
    (ok (null (si:cpu-times-iowait times)))))

(deftest-windows process-errors
  (let ((b (backend)))
    (ok (signals (si:backend-process-info b 99999996) 'si:no-such-process))
    (ok (signals (si:backend-process-cmdline b 99999996) 'si:no-such-process))
    (ok (not (si:backend-pid-exists-p b 99999996)))
    (ok (signals (si:backend-disk-usage b "Q:\\no\\such\\dir-4b1f") 'si:sysinfo-error))))

(deftest-windows system-processes
  (let* ((b (backend))
         (pids (si:backend-pids b)))
    (ok (member 0 pids))
    (ok (member 4 pids))
    (ok (equal "System Idle Process" (si:process-info-name (si:backend-process-info b 0))))
    (ok (equal "System" (si:process-info-name (si:backend-process-info b 4))))
    (ok (si:backend-pid-exists-p b 4))))

(deftest-windows own-process
  (let* ((b (backend))
         (pid (si:backend-current-pid b))
         (me (si:backend-process-info b pid)))
    (ok (= pid (si:process-info-pid me)))
    (ok (find #\\ (si:process-info-username me)) "DOMAIN\\user")
    (ok (null (si:process-info-uid me)) "no uid on Windows")
    (ok (eq :running (si:process-info-status me)))
    (ok (plusp (si:process-info-rss me)))
    (ok (plusp (si:process-info-num-threads me)))
    (ok (stringp (si:process-info-exe me)))
    (ok (consp (si:backend-process-cmdline b pid)))))

(deftest-windows system-drive
  (let* ((b (backend))
         (parts (si:backend-disk-partitions b nil)))
    (ok (find "C:\\" parts :key #'si:disk-partition-mountpoint :test #'equal))
    (ok (plusp (si:disk-usage-total (si:backend-disk-usage b "C:\\"))))))

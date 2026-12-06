(in-package #:sysinfo-backend-windows)

;;; psutil/arch/windows/mem.c and _pswindows.py swap_memory.

(defmethod si:backend-virtual-memory ((b windows-sysinfo-backend))
  ;; GlobalMemoryStatusEx fills a MEMORYSTATUSEX; dwLength goes in first.
  (let ((buffer (%octets +memory-status-size+)))
    (%put-u32 buffer 0 +memory-status-size+)
    (cffi:with-pointer-to-vector-data (p buffer)
      (%ok "GlobalMemoryStatusEx" (%global-memory-status-ex p)))
    (%decode-memory-status buffer)))

(defun %pagefile-usage ()
  "NtQuerySystemInformation(SystemPageFileInformation): a chain of
SYSTEM_PAGEFILE_INFORMATION → (values size in-use), in pages."
  (loop with size = 4096
        repeat 8
        do (let ((buffer (%octets size))
                 (status 0))
             (cffi:with-foreign-object (returned :uint32)
               (setf (cffi:mem-ref returned :uint32) 0)
               (cffi:with-pointer-to-vector-data (p buffer)
                 (setf status (%nt-query-system-information
                               +system-pagefile-information+ p size returned))))
             (cond ((= status +status-info-length-mismatch+)
                    (setf size (* 2 size)))
                   (t
                    (%nt-ok "NtQuerySystemInformation(SystemPageFileInformation)" status)
                    (return (%decode-pagefiles buffer)))))
        finally (error 'si:sysinfo-error
                       :message "NtQuerySystemInformation(SystemPageFileInformation): buffer kept growing"
                       :cause +status-info-length-mismatch+)))

(defmethod si:backend-swap-memory ((b windows-sysinfo-backend))
  ;; K32GetPerformanceInfo fills a PERFORMANCE_INFORMATION: DWORD cb 0; SIZE_T
  ;; CommitTotal 8, CommitLimit 16, CommitPeak 24, PhysicalTotal 32, …,
  ;; PageSize 80. Counts are pages.
  (let ((buffer (%octets +performance-information-size+)))
    (%put-u32 buffer 0 +performance-information-size+)
    (cffi:with-pointer-to-vector-data (p buffer)
      (%ok "K32GetPerformanceInfo"
           (%get-performance-info p +performance-information-size+)))
    (multiple-value-bind (size in-use) (%pagefile-usage)
      (%swap-memory (%u64 buffer 16) (%u64 buffer 32) (%u64 buffer 80) size in-use))))

(in-package #:sysinfo-backend-windows)

;;; psutil/arch/windows/cpu.c and sys.c.

(defun %logical-cpu-count ()
  "GetActiveProcessorCount(ALL_PROCESSOR_GROUPS)."
  (let ((count (%get-active-processor-count +all-processor-groups+)))
    (if (zerop count)
        (%win32-error "GetActiveProcessorCount" (%get-last-error))
        count)))

(defun %physical-cpu-count ()
  "Number of RelationProcessorCore records, or NIL when the OS will not say.
GetLogicalProcessorInformationEx fills SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX
records of varying Size."
  (loop with size = 4096
        repeat 4
        do (let ((buffer (%octets size))
                 (ok nil)
                 (length 0))
             (cffi:with-foreign-object (length-ptr :uint32)
               (setf (cffi:mem-ref length-ptr :uint32) size)
               (cffi:with-pointer-to-vector-data (p buffer)
                 (setf ok (%get-logical-processor-information-ex
                           +relation-processor-core+ p length-ptr)))
               (setf length (cffi:mem-ref length-ptr :uint32)))
             (cond (ok
                    (let ((count (%count-records buffer length)))
                      (return (and (plusp count) count))))
                   ;; Too small: the OS wrote the size it needs.
                   ((> length size) (setf size length))
                   (t (return nil))))))

(defmethod si:backend-cpu-count ((b windows-sysinfo-backend) logical)
  (if logical
      (%logical-cpu-count)
      (%physical-cpu-count)))

(defun %per-cpu-times ()
  "NtQuerySystemInformation(SystemProcessorPerformanceInformation): one
SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION per logical CPU → list of CPU-TIMES."
  (let* ((count (%logical-cpu-count))
         (size (* count +processor-performance-size+))
         (buffer (%octets size))
         (written 0))
    (cffi:with-foreign-object (returned :uint32)
      (setf (cffi:mem-ref returned :uint32) 0)
      (cffi:with-pointer-to-vector-data (p buffer)
        (%nt-ok "NtQuerySystemInformation(SystemProcessorPerformanceInformation)"
                (%nt-query-system-information
                 +system-processor-performance-information+ p size returned)))
      (setf written (floor (cffi:mem-ref returned :uint32) +processor-performance-size+)))
    (%decode-cpu-records buffer (if (plusp written) (min written count) count))))

(defmethod si:backend-per-cpu-times ((b windows-sysinfo-backend))
  (%per-cpu-times))

(defmethod si:backend-cpu-times ((b windows-sysinfo-backend))
  ;; GetSystemTimes: three FILETIMEs. Kernel time includes idle time.
  ;; irq = the per-CPU interrupt times summed, as psutil.
  (let ((buffer (%octets 24)))
    (cffi:with-pointer-to-vector-data (p buffer)
      (%ok "GetSystemTimes"
           (%get-system-times p (cffi:inc-pointer p 8) (cffi:inc-pointer p 16))))
    (let ((idle (%u64 buffer 0))
          (kernel (%u64 buffer 8))
          (user (%u64 buffer 16)))
      (si:make-cpu-times :user (%ticks-seconds user)
                         :system (%ticks-seconds (max 0 (- kernel idle)))
                         :idle (%ticks-seconds idle)
                         :irq (reduce #'+ (%per-cpu-times)
                                      :key #'si:cpu-times-irq :initial-value 0d0)))))

(defun %read-cpu-frequency ()
  "CallNtPowerInformation(ProcessorInformation): one PROCESSOR_POWER_INFORMATION
per logical CPU; the first one is reported, as psutil.
→ CPU-FREQUENCY, or NIL when the OS does not answer (some VMs)."
  (let* ((size (* (%logical-cpu-count) +processor-power-size+))
         (buffer (%octets size))
         (status (cffi:with-pointer-to-vector-data (p buffer)
                   (%call-nt-power-information +processor-information+
                                               (cffi:null-pointer) 0 p size))))
    (and (zerop status)
         (%decode-cpu-frequency buffer))))

(defmethod si:backend-cpu-frequency ((b windows-sysinfo-backend))
  (or (%read-cpu-frequency)
      (error 'si:unsupported-metric :metric :cpu-frequency
                                    :message "the OS reports no processor frequency")))

;;; No BACKEND-LOAD-AVERAGE method: Windows has none (protocol default).

(defmethod si:backend-boot-time ((b windows-sysinfo-backend))
  ;; Now minus the time since boot (GetTickCount64, sleep included).
  (let ((buffer (%octets 8)))
    (cffi:with-pointer-to-vector-data (p buffer)
      (%get-system-time-as-file-time p))
    (- (%filetime-unix-seconds (%u64 buffer 0))
       (/ (%get-tick-count-64) 1000d0))))

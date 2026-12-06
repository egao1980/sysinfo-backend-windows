(in-package #:sysinfo-backend-windows)

;;; psutil/arch/windows/disk.c.

(defun %logical-drives ()
  "GetLogicalDriveStringsW → (\"C:\\\\\" \"D:\\\\\" …)."
  ;; 26 drives × 4 characters + the last NUL = 105 at most.
  (let* ((chars 256)
         (buffer (%octets (* 2 chars)))
         (written (cffi:with-pointer-to-vector-data (p buffer)
                    (let ((n (%get-logical-drive-strings (1- chars) p)))
                      (if (zerop n)
                          (%win32-error "GetLogicalDriveStringsW" (%get-last-error))
                          n)))))
    (when (>= written chars)
      (error 'si:sysinfo-error :message "GetLogicalDriveStringsW: drive list too long"))
    (%decode-drive-strings buffer)))

(defun %volume-information (root)
  "GetVolumeInformationW → (values fstype read-only-p), or NIL when no volume
answers (an empty CD or card reader: error 21, device not ready)."
  (let ((fs-name (%octets (* 2 262)))   ; MAX_PATH + 1 characters, and a NUL
        (ok nil)
        (flags 0))
    (cffi:with-foreign-object (flags-ptr :uint32)
      (setf (cffi:mem-ref flags-ptr :uint32) 0)
      (cffi:with-pointer-to-vector-data (p fs-name)
        (setf ok (%get-volume-information root (cffi:null-pointer) 0
                                          (cffi:null-pointer) (cffi:null-pointer)
                                          flags-ptr p 261)))
      (setf flags (cffi:mem-ref flags-ptr :uint32)))
    (when ok
      (values (%utf16z fs-name 0 (length fs-name))
              (logtest flags +file-read-only-volume+)))))

(defmethod si:backend-disk-partitions ((b windows-sysinfo-backend) all)
  ;; SEM_FAILCRITICALERRORS: no "insert a disk" dialog for an empty drive.
  (let ((old-mode (%set-error-mode +sem-failcriticalerrors+)))
    (unwind-protect
         (loop for root in (%logical-drives)
               for type = (%get-drive-type root)
               when (%partition-wanted-p root type all)
                 collect (multiple-value-bind (fstype read-only-p) (%volume-information root)
                           (si:make-disk-partition
                            :device root
                            :mountpoint root
                            :fstype (or fstype "")
                            ;; No volume: psutil prints the drive type alone.
                            :options (if fstype
                                         (%drive-options type read-only-p)
                                         (rest (%drive-options type nil))))))
      (%set-error-mode old-mode))))

(defmethod si:backend-disk-usage ((b windows-sysinfo-backend) path)
  ;; GetDiskFreeSpaceExW: three ULARGE_INTEGERs: free to the caller, total,
  ;; total free. psutil: used = total - total free.
  (let ((buffer (%octets 24)))
    (cffi:with-pointer-to-vector-data (p buffer)
      (%ok (format nil "GetDiskFreeSpaceExW(~s)" path)
           (%get-disk-free-space-ex path p (cffi:inc-pointer p 8) (cffi:inc-pointer p 16))))
    (let* ((total (%u64 buffer 8))
           (free (min total (%u64 buffer 16)))
           (used (- total free)))
      (si:make-disk-usage :total total
                          :used used
                          :free free
                          :percent (si:usage-percent used total)))))

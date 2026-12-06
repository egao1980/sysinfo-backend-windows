(in-package #:sysinfo-backend-windows)

;;; Pure helpers, loaded on every OS: unit conversion and the decoders for
;;; the Win32 structs. No FFI here.

(defconstant +filetime-unix-epoch+ 116444736000000000
  "1970-01-01 UTC as a FILETIME (100 ns ticks since 1601-01-01).")

(defun %filetime-unix-seconds (filetime)
  "FILETIME (100 ns ticks since 1601-01-01 UTC, integer) → seconds since the
Unix epoch (double-float)."
  ;; Integer subtract first: the difference is exact, one rounding in the divide.
  (/ (- filetime +filetime-unix-epoch+) 1d7))

(defun %ticks-seconds (ticks)
  "A duration in 100 ns ticks → seconds (double-float)."
  (/ ticks 1d7))

(defun %drive-options (drive-type read-only-p)
  "GetDriveType code and the volume's read-only flag → mount options as
psutil prints them, split: (\"rw\" \"fixed\"), (\"ro\" \"cdrom\")."
  ;; Names: psutil_get_drive_type (psutil/arch/windows/disk.c).
  (list (if read-only-p "ro" "rw")
        (case drive-type
          (0 "unknown")
          (1 "unmounted")
          (2 "removable")
          (3 "fixed")
          (4 "remote")
          (5 "cdrom")
          (6 "ramdisk")
          (t "?"))))

(defun %partition-wanted-p (root drive-type all)
  "psutil disk_partitions: ALL NIL skips unknown (0), no-root (1), remote (4)
and ramdisk (6) drives, and the floppy A:\\."
  (or all
      (not (or (member drive-type '(0 1 4 6))
               (and (eql drive-type 2) (string-equal root "A:\\"))))))

;;; --- octet vectors ----------------------------------------------------------
;;; A Win32 call fills a Lisp octet vector (pinned for the call). The decoders
;;; below read it at the documented x64 offsets, little-endian. A read past
;;; the end is a Lisp error, never a wild memory read.

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

(defun %octets (size)
  "A zeroed octet vector of SIZE."
  (make-array size :element-type '(unsigned-byte 8) :initial-element 0))

(defun %u16 (octets offset)
  (declare (type octets octets))
  (logior (aref octets offset) (ash (aref octets (+ offset 1)) 8)))

(defun %u32 (octets offset)
  (logior (%u16 octets offset) (ash (%u16 octets (+ offset 2)) 16)))

(defun %u64 (octets offset)
  (logior (%u32 octets offset) (ash (%u32 octets (+ offset 4)) 32)))

(defun %put-u32 (octets offset value)
  (declare (type octets octets))
  (dotimes (i 4 value)
    (setf (aref octets (+ offset i)) (ldb (byte 8 (* 8 i)) value))))

(defun %utf16 (octets start end)
  "UTF-16LE octets [START, END) → string. A lone surrogate does not signal."
  (let ((babel-encodings:*suppress-character-coding-errors* t))
    (babel:octets-to-string octets :start start :end end :encoding :utf-16le)))

(defun %utf16z (octets start limit)
  "The NUL-terminated UTF-16LE string at START, read no further than LIMIT."
  (let ((end (loop for i from start by 2
                   when (or (> (+ i 2) limit) (zerop (%u16 octets i)))
                     return i)))
    (%utf16 octets start end)))

;;; --- struct sizes (x64) -----------------------------------------------------

(defconstant +process-entry-size+ 568 "sizeof(PROCESSENTRY32W), tlhelp32.h.")
(defconstant +processor-performance-size+ 48
  "sizeof(SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION), winternl.h.")
(defconstant +processor-power-size+ 24 "sizeof(PROCESSOR_POWER_INFORMATION).")
(defconstant +memory-status-size+ 64 "sizeof(MEMORYSTATUSEX), sysinfoapi.h.")
(defconstant +performance-information-size+ 104 "sizeof(PERFORMANCE_INFORMATION), psapi.h.")
(defconstant +process-memory-counters-size+ 72 "sizeof(PROCESS_MEMORY_COUNTERS), psapi.h.")
(defconstant +mib-if-row2-size+ 1352 "sizeof(MIB_IF_ROW2), netioapi.h.")

;;; --- CPU --------------------------------------------------------------------

(defun %decode-cpu-record (octets offset)
  "SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION at OFFSET → CPU-TIMES.
LARGE_INTEGER IdleTime 0, KernelTime 8, UserTime 16, DpcTime 24,
InterruptTime 32; ULONG InterruptCount 40. KernelTime includes idle."
  (let ((idle (%u64 octets offset))
        (kernel (%u64 octets (+ offset 8)))
        (user (%u64 octets (+ offset 16)))
        (interrupt (%u64 octets (+ offset 32))))
    (si:make-cpu-times :user (%ticks-seconds user)
                       :system (%ticks-seconds (max 0 (- kernel idle)))
                       :idle (%ticks-seconds idle)
                       :irq (%ticks-seconds interrupt))))

(defun %decode-cpu-records (octets count)
  "COUNT consecutive records → list of CPU-TIMES."
  (loop for i below count
        collect (%decode-cpu-record octets (* i +processor-performance-size+))))

(defun %decode-cpu-frequency (octets)
  "The first PROCESSOR_POWER_INFORMATION (ULONG Number 0, MaxMhz 4,
CurrentMhz 8, MhzLimit 12, MaxIdleState 16, CurrentIdleState 20)
→ CPU-FREQUENCY, or NIL when the OS reports no current frequency."
  (let ((max (%u32 octets 4))
        (current (%u32 octets 8)))
    (and (plusp current)
         (si:make-cpu-frequency :current (float current 1d0)
                                :min 0d0
                                :max (float max 1d0)))))

(defun %count-records (octets length)
  "Number of SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX records in the first
LENGTH octets. Each starts with DWORD Relationship 0, DWORD Size 4."
  (let ((end (min length (length octets)))
        (offset 0)
        (count 0))
    (loop
      (when (> (+ offset 8) end) (return count))
      (let ((size (%u32 octets (+ offset 4))))
        (when (zerop size) (return count))
        (incf count)
        (incf offset size)))))

;;; --- memory -----------------------------------------------------------------

(defun %decode-memory-status (octets)
  "MEMORYSTATUSEX (DWORD dwLength 0, dwMemoryLoad 4; DWORDLONG ullTotalPhys 8,
ullAvailPhys 16) → VIRTUAL-MEMORY."
  (let* ((total (%u64 octets 8))
         (available (min total (%u64 octets 16))))
    (si:make-virtual-memory :total total
                            :available available
                            :used (- total available)
                            :free available
                            :percent (si:usage-percent (- total available) total))))

(defun %decode-pagefiles (octets)
  "A chain of SYSTEM_PAGEFILE_INFORMATION (ULONG NextEntryOffset 0,
TotalSize 4, TotalInUse 8, PeakUsage 12; UNICODE_STRING PageFileName 16)
→ (values size in-use), in pages, summed over the page files. A zeroed
buffer (no page file) gives 0, 0."
  (let ((size 0) (in-use 0) (offset 0))
    (loop
      (when (> (+ offset 16) (length octets)) (return))
      (incf size (%u32 octets (+ offset 4)))
      (incf in-use (%u32 octets (+ offset 8)))
      (let ((next (%u32 octets offset)))
        (when (zerop next) (return))
        (incf offset next)))
    (values size in-use)))

(defun %swap-memory (commit-limit physical-total page-size size in-use)
  "psutil swap_memory on Windows: total = commit limit - physical memory;
used = total × the page files' usage ratio (psutil reads that ratio from
the `Paging File(_Total)\\% Usage' counter). Arguments in pages, PAGE-SIZE
in bytes. → SWAP-MEMORY."
  (let* ((total (* page-size (max 0 (- commit-limit physical-total))))
         (in-use (min in-use size))
         (used (if (zerop size) 0 (floor (* total in-use) size))))
    (si:make-swap-memory :total total
                         :used used
                         :free (- total used)
                         :percent (if (zerop total) 0d0 (si:usage-percent in-use size)))))

;;; --- disks ------------------------------------------------------------------

(defun %decode-drive-strings (octets)
  "GetLogicalDriveStringsW output (\"C:\\\" NUL \"D:\\\" NUL NUL) → list of strings."
  (loop with start = 0
        for end = (loop for i from start by 2
                        when (or (> (+ i 2) (length octets)) (zerop (%u16 octets i)))
                          return i)
        while (> end start)
        collect (%utf16 octets start end)
        do (setf start (+ end 2))))

;;; --- network ----------------------------------------------------------------

(defun %decode-adapters (octets base)
  "The IP_ADAPTER_ADDRESSES_LH chain GetAdaptersAddresses wrote into OCTETS,
which sat at address BASE → ((if-index . friendly-name) …).
ULONG Length 0, DWORD IfIndex 4, Next 8 (pointer), PWCHAR FriendlyName 72.
The pointers are absolute and point into the same buffer."
  (let ((end (length octets))
        (offset 0)
        (adapters '()))
    (loop
      (unless (<= 0 offset (- end 80))
        (error 'si:sysinfo-error :message "IP_ADAPTER_ADDRESSES chain outside its buffer"))
      (let ((next (%u64 octets (+ offset 8)))
            (name (- (%u64 octets (+ offset 72)) base)))
        (unless (<= 0 name (- end 2))
          (error 'si:sysinfo-error :message "adapter FriendlyName outside its buffer"))
        (push (cons (%u32 octets (+ offset 4)) (%utf16z octets name end)) adapters)
        (when (zerop next) (return (nreverse adapters)))
        (unless (> (- next base) offset)
          (error 'si:sysinfo-error :message "IP_ADAPTER_ADDRESSES chain goes backwards"))
        (setf offset (- next base))))))

(defun %decode-if-row (octets name)
  "MIB_IF_ROW2 → NET-IO-COUNTERS called NAME. ULONG64 InOctets 1208,
InUcastPkts 1216, InNUcastPkts 1224, InDiscards 1232, InErrors 1240,
OutOctets 1280, OutUcastPkts 1288, OutNUcastPkts 1296, OutDiscards 1304,
OutErrors 1312. Packets = unicast + non-unicast, as psutil."
  (flet ((u (offset) (%u64 octets offset)))
    (si:make-net-io-counters :name name
                             :bytes-sent (u 1280)
                             :bytes-recv (u 1208)
                             :packets-sent (+ (u 1288) (u 1296))
                             :packets-recv (+ (u 1216) (u 1224))
                             :errin (u 1240)
                             :errout (u 1312)
                             :dropin (u 1232)
                             :dropout (u 1304))))

;;; --- processes --------------------------------------------------------------

(defun %decode-pids (octets byte-count)
  "The first BYTE-COUNT octets as DWORD pids → sorted list."
  (sort (loop for offset from 0 below (- byte-count 3) by 4
              collect (%u32 octets offset))
        #'<))

(defun %decode-process-entry (octets)
  "PROCESSENTRY32W → (values pid ppid threads exe-name). DWORD dwSize 0,
th32ProcessID 8, cntThreads 28, th32ParentProcessID 32; WCHAR szExeFile[260] 44."
  (values (%u32 octets 8)
          (%u32 octets 32)
          (%u32 octets 28)
          (%utf16z octets 44 (+ 44 (* 2 260)))))

(defun %process-name (pid exe-name)
  "psutil's names for the two kernel pseudo-processes; EXE-NAME otherwise."
  (case pid
    (0 "System Idle Process")
    (4 "System")
    (t exe-name)))

(defun %decode-unicode-string (octets base)
  "The UNICODE_STRING at offset 0 of OCTETS, which sat at address BASE
\(USHORT Length 0, in octets; PWSTR Buffer 8, pointing into the same block)
→ string."
  (let ((length (logandc2 (%u16 octets 0) 1))
        (start (- (%u64 octets 8) base)))
    (cond ((zerop length) "")
          ((<= 16 start (+ start length) (length octets))
           (%utf16 octets start (+ start length)))
          (t (error 'si:sysinfo-error
                    :message "UNICODE_STRING buffer outside its block")))))

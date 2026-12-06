(in-package #:sysinfo-backend-windows)

;;; psutil/arch/windows/{pids,proc,proc_info,proc_utils}.c.
;;; A pid exists when the process list holds exactly that pid. Nothing is
;;; opened before that match: OpenProcess rounds a pid down to a multiple of 4.

(defmethod si:backend-current-pid ((b windows-sysinfo-backend))
  (%get-current-process-id))

(defun %enum-pids ()
  "K32EnumProcesses → sorted list of pids (0 and 4 included)."
  (loop with capacity = 4096
        repeat 8
        do (let* ((size (* 4 capacity))
                  (buffer (%octets size))
                  (written 0))
             (cffi:with-foreign-object (needed :uint32)
               (setf (cffi:mem-ref needed :uint32) 0)
               (cffi:with-pointer-to-vector-data (p buffer)
                 (%ok "K32EnumProcesses" (%enum-processes p size needed)))
               (setf written (cffi:mem-ref needed :uint32)))
             ;; A full buffer may be a cut-off list: grow and ask again.
             (if (< written size)
                 (return (%decode-pids buffer written))
                 (setf capacity (* 2 capacity))))
        finally (error 'si:sysinfo-error :message "K32EnumProcesses: buffer kept growing")))

(defmethod si:backend-pids ((b windows-sysinfo-backend))
  (%enum-pids))

(defmethod si:backend-pid-exists-p ((b windows-sysinfo-backend) pid)
  (and (typep pid '(unsigned-byte 32))
       (member pid (%enum-pids))
       t))

(defun %snapshot-entry (pid)
  "Walk a toolhelp process snapshot (PROCESSENTRY32W rows) for exactly PID.
→ (ppid threads exe-name), or NIL when PID is not there."
  (let ((snapshot (%create-toolhelp32-snapshot +th32cs-snapprocess+ 0)))
    (when (%invalid-handle-p snapshot)
      (%win32-error "CreateToolhelp32Snapshot" (%get-last-error)))
    (unwind-protect
         (let ((entry (%octets +process-entry-size+)))
           (%put-u32 entry 0 +process-entry-size+) ; dwSize
           (cffi:with-pointer-to-vector-data (p entry)
             (loop for more = (%process32-first snapshot p)
                     then (%process32-next snapshot p)
                   while more
                   do (multiple-value-bind (id ppid threads name) (%decode-process-entry entry)
                        (when (= id pid)
                          (return (list ppid threads name)))))))
      (%close-handle snapshot))))

(defun %call-with-process-handle (pid function)
  "Call FUNCTION with a PROCESS_QUERY_LIMITED_INFORMATION handle of PID, or
with NIL when Windows refuses one (pid 0, pid 4, protected processes). A pid
that went away after the snapshot → NO-SUCH-PROCESS."
  (let ((handle (if (zerop pid)
                    (cffi:null-pointer)
                    (%open-process +process-query-limited-information+ nil pid))))
    (cond ((not (cffi:null-pointer-p handle))
           (unwind-protect (funcall function handle)
             (%close-handle handle)))
          ;; Refused or gone? Ask the process list, not GetLastError: the
          ;; answer must not hang on the thread's last-error value.
          ((or (zerop pid) (member pid (%enum-pids)))
           (funcall function nil))
          (t
           (error 'si:no-such-process :pid pid :message "OpenProcess")))))

;;; Field readers: a refused field is NIL, they never signal.

(defun %process-times (handle)
  "GetProcessTimes: FILETIME creation 0, exit 8, kernel 16, user 24.
→ (values creation user kernel) in 100 ns ticks, or NIL."
  (let ((buffer (%octets 32)))
    (when (cffi:with-pointer-to-vector-data (p buffer)
            (%get-process-times handle p (cffi:inc-pointer p 8)
                                (cffi:inc-pointer p 16) (cffi:inc-pointer p 24)))
      (values (%u64 buffer 0) (%u64 buffer 24) (%u64 buffer 16)))))

(defun %process-memory (handle)
  "K32GetProcessMemoryInfo fills a PROCESS_MEMORY_COUNTERS: DWORD cb 0;
SIZE_T WorkingSetSize 16, PagefileUsage 56. → (values rss vms), or NIL."
  (let ((buffer (%octets +process-memory-counters-size+)))
    (%put-u32 buffer 0 +process-memory-counters-size+)
    (when (cffi:with-pointer-to-vector-data (p buffer)
            (%get-process-memory-info handle p +process-memory-counters-size+))
      (values (%u64 buffer 16) (%u64 buffer 56)))))

(defun %process-image-name (handle)
  "QueryFullProcessImageNameW (Win32 path) → string, or NIL."
  (let* ((chars 32768)
         (buffer (%octets (* 2 chars)))
         (written nil))
    (cffi:with-foreign-object (size :uint32)
      (setf (cffi:mem-ref size :uint32) chars)
      (when (cffi:with-pointer-to-vector-data (p buffer)
              (%query-full-process-image-name handle 0 p size))
        (setf written (cffi:mem-ref size :uint32))))
    (and written
         (<= 1 written (1- chars))
         (%utf16 buffer 0 (* 2 written)))))

(defun %process-priority (handle)
  "GetPriorityClass: the class number psutil reports as nice, or NIL."
  (let ((class (%get-priority-class handle)))
    (and (plusp class) class)))

(defun %token-username (token)
  "GetTokenInformation(TokenUser) fills a TOKEN_USER (PSID Sid at 0, pointing
into the same buffer); LookupAccountSidW names it. → \"DOMAIN\\user\", or NIL."
  (let ((user (%octets 256))            ; TOKEN_USER 16 + a SID of 68 at most
        (name (%octets 1024))           ; 512 characters each
        (domain (%octets 1024))
        (ok nil))
    (cffi:with-foreign-objects ((returned :uint32) (name-chars :uint32)
                                (domain-chars :uint32) (use :uint32))
      (setf (cffi:mem-ref returned :uint32) 0
            (cffi:mem-ref name-chars :uint32) 512
            (cffi:mem-ref domain-chars :uint32) 512
            (cffi:mem-ref use :uint32) 0)
      (cffi:with-pointer-to-vector-data (user-ptr user)
        (when (%get-token-information token +token-user+ user-ptr 256 returned)
          (let ((sid (cffi:mem-ref user-ptr :pointer 0)))
            (unless (cffi:null-pointer-p sid)
              (cffi:with-pointer-to-vector-data (name-ptr name)
                (cffi:with-pointer-to-vector-data (domain-ptr domain)
                  (setf ok (%lookup-account-sid (cffi:null-pointer) sid
                                                name-ptr name-chars
                                                domain-ptr domain-chars use)))))))))
    (when ok
      (format nil "~a\\~a" (%utf16z domain 0 1022) (%utf16z name 0 1022)))))

(defun %process-username (handle)
  "OpenProcessToken(TOKEN_QUERY) → the token's user, or NIL."
  (cffi:with-foreign-object (token-ptr :pointer)
    (setf (cffi:mem-ref token-ptr :pointer) (cffi:null-pointer))
    (when (%open-process-token handle +token-query+ token-ptr)
      (let ((token (cffi:mem-ref token-ptr :pointer)))
        (unwind-protect (%token-username token)
          (%close-handle token))))))

(defmethod si:backend-process-info ((b windows-sysinfo-backend) pid)
  (let ((entry (and (typep pid '(unsigned-byte 32)) (%snapshot-entry pid))))
    (unless entry
      (error 'si:no-such-process :pid pid))
    (destructuring-bind (ppid threads name) entry
      (%call-with-process-handle
       pid
       (lambda (handle)
         (multiple-value-bind (created user kernel) (and handle (%process-times handle))
           (multiple-value-bind (rss vms) (and handle (%process-memory handle))
             (si:make-process-info
              :pid pid
              :ppid ppid
              :name (%process-name pid name)
              :exe (and handle (%process-image-name handle))
              :status :running
              :uid nil
              :username (and handle (%process-username handle))
              :create-time (and created (%filetime-unix-seconds created))
              :num-threads threads
              :rss rss
              :vms vms
              :cpu-user (and user (%ticks-seconds user))
              :cpu-system (and kernel (%ticks-seconds kernel))
              :nice (and handle (%process-priority handle))))))))))

(defun %command-line (handle pid)
  "NtQueryInformationProcess(ProcessCommandLineInformation): a UNICODE_STRING
followed by its characters, in one block → string."
  ;; UNICODE_STRING (16) + the longest string a USHORT length allows + NUL.
  (let* ((size 65568)
         (buffer (%octets size))
         (base 0))
    (cffi:with-foreign-object (returned :uint32)
      (setf (cffi:mem-ref returned :uint32) 0)
      (cffi:with-pointer-to-vector-data (p buffer)
        (setf base (cffi:pointer-address p))
        (%nt-ok "NtQueryInformationProcess(ProcessCommandLineInformation)"
                (%nt-query-information-process
                 handle +process-command-line-information+ p size returned)
                pid)))
    (%decode-unicode-string buffer base)))

(defun %split-command-line (line)
  "CommandLineToArgvW → list of strings. The argv block is freed with LocalFree."
  ;; An empty line is not passed on: CommandLineToArgvW would answer with
  ;; the path of this executable.
  (if (zerop (length line))
      '()
      (cffi:with-foreign-object (argc :int)
        (setf (cffi:mem-ref argc :int) 0)
        (let ((argv (%command-line-to-argv line argc)))
          (when (cffi:null-pointer-p argv)
            (%win32-error "CommandLineToArgvW" (%get-last-error)))
          (unwind-protect
               (let ((babel-encodings:*suppress-character-coding-errors* t))
                 (loop for i below (cffi:mem-ref argc :int)
                       collect (cffi:foreign-string-to-lisp
                                (cffi:mem-aref argv :pointer i) :encoding :utf-16le)))
            (%local-free argv))))))

(defmethod si:backend-process-cmdline ((b windows-sysinfo-backend) pid)
  (unless (si:backend-pid-exists-p b pid)
    (error 'si:no-such-process :pid pid))
  (if (member pid '(0 4))
      '()                               ; the kernel pseudo-processes: psutil gives []
      (let ((handle (%open-process +process-query-limited-information+ nil pid)))
        (when (cffi:null-pointer-p handle)
          (%win32-error "OpenProcess" (%get-last-error) pid))
        (unwind-protect (%split-command-line (%command-line handle pid))
          (%close-handle handle)))))

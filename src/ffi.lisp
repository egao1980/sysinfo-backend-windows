(in-package #:sysinfo-backend-windows)

;;; Win32 through CFFI, 64-bit Windows only. System DLLs, opened at ASDF load
;;; by absolute path under %SystemRoot%\System32. The K32* functions are the
;;; psapi API as kernel32 exports it, so psapi.dll itself is not loaded.
;;;
;;; Types: HANDLE and pointers :pointer, DWORD / ULONG / UINT :uint32,
;;; WORD :uint16, BOOL :boolean (an int), NTSTATUS :uint32 (compared unsigned).
;;; Buffers are Lisp octet vectors pinned for the call; util.lisp decodes them.

(defun %system32-library (name)
  "Absolute pathname of the system DLL NAME in %SystemRoot%\\System32."
  (let ((root (or (uiop:getenv "SystemRoot") (uiop:getenv "windir") "C:\\Windows")))
    (uiop:parse-native-namestring
     (concatenate 'string (string-right-trim "\\/" root) "\\System32\\" name))))

(dolist (dll '("kernel32.dll" "ntdll.dll" "advapi32.dll" "iphlpapi.dll"
               "shell32.dll" "powrprof.dll"))
  (cffi:load-foreign-library (%system32-library dll)))

;;; LPCWSTR arguments: Lisp strings as NUL-terminated UTF-16LE.
(cffi:defctype %wstring (:string :encoding :utf-16le))

;;; --- constants --------------------------------------------------------------

(defconstant +error-file-not-found+ 2)
(defconstant +error-access-denied+ 5)
(defconstant +error-invalid-parameter+ 87)
(defconstant +error-buffer-overflow+ 111)
(defconstant +error-no-data+ 232)

(defconstant +status-info-length-mismatch+ #xC0000004)
(defconstant +status-access-denied+ #xC0000022)
(defconstant +status-invalid-cid+ #xC000000B)
(defconstant +status-process-is-terminating+ #xC000010A)
(defconstant +status-not-found+ #xC0000225)

(defconstant +all-processor-groups+ #xFFFF "ALL_PROCESSOR_GROUPS, winnt.h.")
(defconstant +relation-processor-core+ 0 "LOGICAL_PROCESSOR_RELATIONSHIP.")
(defconstant +system-processor-performance-information+ 8 "SYSTEM_INFORMATION_CLASS.")
(defconstant +system-pagefile-information+ 18 "SYSTEM_INFORMATION_CLASS.")
(defconstant +processor-information+ 11 "POWER_INFORMATION_LEVEL.")
(defconstant +process-command-line-information+ 60 "PROCESSINFOCLASS.")
(defconstant +sem-failcriticalerrors+ 1)
(defconstant +file-read-only-volume+ #x00080000)
(defconstant +th32cs-snapprocess+ 2)
(defconstant +process-query-limited-information+ #x1000)
(defconstant +token-query+ 8)
(defconstant +token-user+ 1 "TOKEN_INFORMATION_CLASS.")

;;; --- kernel32 ---------------------------------------------------------------

;;; DWORD GetLastError(void)
(cffi:defcfun ("GetLastError" %get-last-error) :uint32)

;;; BOOL CloseHandle(HANDLE)
(cffi:defcfun ("CloseHandle" %close-handle) :boolean
  (handle :pointer))

;;; HLOCAL LocalFree(HLOCAL): frees the CommandLineToArgvW block.
(cffi:defcfun ("LocalFree" %local-free) :pointer
  (memory :pointer))

;;; UINT SetErrorMode(UINT): → the previous mode.
(cffi:defcfun ("SetErrorMode" %set-error-mode) :uint32
  (mode :uint32))

;;; DWORD GetActiveProcessorCount(WORD GroupNumber): 0 on failure.
(cffi:defcfun ("GetActiveProcessorCount" %get-active-processor-count) :uint32
  (group :uint16))

;;; BOOL GetLogicalProcessorInformationEx(LOGICAL_PROCESSOR_RELATIONSHIP,
;;;   PSYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX Buffer, PDWORD ReturnedLength)
;;; ReturnedLength: buffer size in, octets written (or needed) out.
(cffi:defcfun ("GetLogicalProcessorInformationEx" %get-logical-processor-information-ex)
    :boolean
  (relationship :int) (buffer :pointer) (length :pointer))

;;; BOOL GetSystemTimes(LPFILETIME idle, LPFILETIME kernel, LPFILETIME user)
;;; FILETIME = 8 octets, read as one little-endian 64-bit count.
(cffi:defcfun ("GetSystemTimes" %get-system-times) :boolean
  (idle :pointer) (kernel :pointer) (user :pointer))

;;; void GetSystemTimeAsFileTime(LPFILETIME)
(cffi:defcfun ("GetSystemTimeAsFileTime" %get-system-time-as-file-time) :void
  (filetime :pointer))

;;; ULONGLONG GetTickCount64(void): milliseconds since boot.
(cffi:defcfun ("GetTickCount64" %get-tick-count-64) :uint64)

;;; BOOL GlobalMemoryStatusEx(LPMEMORYSTATUSEX): dwLength set by the caller.
(cffi:defcfun ("GlobalMemoryStatusEx" %global-memory-status-ex) :boolean
  (buffer :pointer))

;;; BOOL K32GetPerformanceInfo(PPERFORMANCE_INFORMATION, DWORD cb)
(cffi:defcfun ("K32GetPerformanceInfo" %get-performance-info) :boolean
  (buffer :pointer) (size :uint32))

;;; DWORD GetLogicalDriveStringsW(DWORD nBufferLength, LPWSTR lpBuffer)
;;; Lengths in characters. → characters written without the last NUL; 0 on
;;; failure; more than nBufferLength when the buffer is too small.
(cffi:defcfun ("GetLogicalDriveStringsW" %get-logical-drive-strings) :uint32
  (chars :uint32) (buffer :pointer))

;;; UINT GetDriveTypeW(LPCWSTR lpRootPathName)
(cffi:defcfun ("GetDriveTypeW" %get-drive-type) :uint32
  (root %wstring))

;;; BOOL GetVolumeInformationW(LPCWSTR root, LPWSTR name, DWORD nameChars,
;;;   LPDWORD serial, LPDWORD maxComponentLength, LPDWORD flags,
;;;   LPWSTR fileSystemName, DWORD fileSystemNameChars)
(cffi:defcfun ("GetVolumeInformationW" %get-volume-information) :boolean
  (root %wstring) (name :pointer) (name-chars :uint32) (serial :pointer)
  (max-component :pointer) (flags :pointer) (fs-name :pointer) (fs-name-chars :uint32))

;;; BOOL GetDiskFreeSpaceExW(LPCWSTR dir, PULARGE_INTEGER freeToCaller,
;;;   PULARGE_INTEGER total, PULARGE_INTEGER totalFree)
(cffi:defcfun ("GetDiskFreeSpaceExW" %get-disk-free-space-ex) :boolean
  (directory %wstring) (available :pointer) (total :pointer) (free :pointer))

;;; DWORD GetCurrentProcessId(void)
(cffi:defcfun ("GetCurrentProcessId" %get-current-process-id) :uint32)

;;; BOOL K32EnumProcesses(DWORD *pids, DWORD cb, LPDWORD cbNeeded): octets.
(cffi:defcfun ("K32EnumProcesses" %enum-processes) :boolean
  (pids :pointer) (size :uint32) (needed :pointer))

;;; HANDLE CreateToolhelp32Snapshot(DWORD flags, DWORD pid)
;;; INVALID_HANDLE_VALUE on failure.
(cffi:defcfun ("CreateToolhelp32Snapshot" %create-toolhelp32-snapshot) :pointer
  (flags :uint32) (pid :uint32))

;;; BOOL Process32FirstW / Process32NextW(HANDLE, LPPROCESSENTRY32W)
;;; dwSize set by the caller.
(cffi:defcfun ("Process32FirstW" %process32-first) :boolean
  (snapshot :pointer) (entry :pointer))
(cffi:defcfun ("Process32NextW" %process32-next) :boolean
  (snapshot :pointer) (entry :pointer))

;;; HANDLE OpenProcess(DWORD access, BOOL inherit, DWORD pid): NULL on failure.
(cffi:defcfun ("OpenProcess" %open-process) :pointer
  (access :uint32) (inherit :boolean) (pid :uint32))

;;; BOOL GetProcessTimes(HANDLE, LPFILETIME creation, LPFILETIME exit,
;;;   LPFILETIME kernel, LPFILETIME user)
(cffi:defcfun ("GetProcessTimes" %get-process-times) :boolean
  (process :pointer) (creation :pointer) (exit :pointer) (kernel :pointer) (user :pointer))

;;; BOOL QueryFullProcessImageNameW(HANDLE, DWORD flags, LPWSTR name,
;;;   PDWORD size): size in characters, in and out. Flags 0 = Win32 path.
(cffi:defcfun ("QueryFullProcessImageNameW" %query-full-process-image-name) :boolean
  (process :pointer) (flags :uint32) (name :pointer) (chars :pointer))

;;; BOOL K32GetProcessMemoryInfo(HANDLE, PPROCESS_MEMORY_COUNTERS, DWORD cb)
(cffi:defcfun ("K32GetProcessMemoryInfo" %get-process-memory-info) :boolean
  (process :pointer) (counters :pointer) (size :uint32))

;;; DWORD GetPriorityClass(HANDLE): 0 on failure.
(cffi:defcfun ("GetPriorityClass" %get-priority-class) :uint32
  (process :pointer))

;;; --- ntdll ------------------------------------------------------------------

;;; NTSTATUS NtQuerySystemInformation(SYSTEM_INFORMATION_CLASS, PVOID,
;;;   ULONG length, PULONG returnLength)
(cffi:defcfun ("NtQuerySystemInformation" %nt-query-system-information) :uint32
  (class :int) (buffer :pointer) (length :uint32) (returned :pointer))

;;; NTSTATUS NtQueryInformationProcess(HANDLE, PROCESSINFOCLASS, PVOID,
;;;   ULONG length, PULONG returnLength)
(cffi:defcfun ("NtQueryInformationProcess" %nt-query-information-process) :uint32
  (process :pointer) (class :int) (buffer :pointer) (length :uint32) (returned :pointer))

;;; --- powrprof ---------------------------------------------------------------

;;; NTSTATUS CallNtPowerInformation(POWER_INFORMATION_LEVEL, PVOID in,
;;;   ULONG inLength, PVOID out, ULONG outLength)
(cffi:defcfun ("CallNtPowerInformation" %call-nt-power-information) :uint32
  (level :int) (input :pointer) (input-length :uint32)
  (output :pointer) (output-length :uint32))

;;; --- iphlpapi ---------------------------------------------------------------

;;; ULONG GetAdaptersAddresses(ULONG family, ULONG flags, PVOID reserved,
;;;   PIP_ADAPTER_ADDRESSES, PULONG size): → the error code itself.
(cffi:defcfun ("GetAdaptersAddresses" %get-adapters-addresses) :uint32
  (family :uint32) (flags :uint32) (reserved :pointer) (buffer :pointer) (size :pointer))

;;; DWORD GetIfEntry2(PMIB_IF_ROW2): InterfaceIndex set by the caller;
;;; → the error code itself.
(cffi:defcfun ("GetIfEntry2" %get-if-entry2) :uint32
  (row :pointer))

;;; --- advapi32 ---------------------------------------------------------------

;;; BOOL OpenProcessToken(HANDLE process, DWORD access, PHANDLE token)
(cffi:defcfun ("OpenProcessToken" %open-process-token) :boolean
  (process :pointer) (access :uint32) (token :pointer))

;;; BOOL GetTokenInformation(HANDLE, TOKEN_INFORMATION_CLASS, LPVOID,
;;;   DWORD length, PDWORD returnLength)
(cffi:defcfun ("GetTokenInformation" %get-token-information) :boolean
  (token :pointer) (class :int) (buffer :pointer) (length :uint32) (returned :pointer))

;;; BOOL LookupAccountSidW(LPCWSTR system, PSID, LPWSTR name, LPDWORD nameChars,
;;;   LPWSTR domain, LPDWORD domainChars, PSID_NAME_USE use)
(cffi:defcfun ("LookupAccountSidW" %lookup-account-sid) :boolean
  (system :pointer) (sid :pointer) (name :pointer) (name-chars :pointer)
  (domain :pointer) (domain-chars :pointer) (use :pointer))

;;; --- shell32 ----------------------------------------------------------------

;;; LPWSTR *CommandLineToArgvW(LPCWSTR line, int *argc): NULL on failure;
;;; one block, freed with LocalFree.
(cffi:defcfun ("CommandLineToArgvW" %command-line-to-argv) :pointer
  (line %wstring) (argc :pointer))

;;; --- errors: protocol conditions only ---------------------------------------

(defun %win32-error (call code &optional pid)
  "Signal the condition for Win32 error CODE from CALL. With PID:
ERROR_INVALID_PARAMETER → NO-SUCH-PROCESS, ERROR_ACCESS_DENIED → ACCESS-DENIED."
  (cond ((and pid (= code +error-invalid-parameter+))
         (error 'si:no-such-process :pid pid :message call :cause code))
        ((and pid (= code +error-access-denied+))
         (error 'si:access-denied :pid pid :message call :cause code))
        (t
         (error 'si:sysinfo-error :message (format nil "~a failed" call) :cause code))))

(defun %ok (call result &optional pid)
  "RESULT of a BOOL call. False → the condition for GetLastError, read at once."
  (or result (%win32-error call (%get-last-error) pid)))

(defun %nt-ok (call status &optional pid)
  "STATUS of an NTSTATUS call. A failure (severity bits set) → a condition."
  (cond ((< status #x80000000) status)
        ((and pid (member status (list +status-access-denied+ +status-not-found+)))
         (error 'si:access-denied :pid pid :message call :cause status))
        ((and pid (member status (list +status-invalid-cid+ +status-process-is-terminating+)))
         (error 'si:no-such-process :pid pid :message call :cause status))
        (t
         (error 'si:sysinfo-error :message (format nil "~a failed" call) :cause status))))

(defun %invalid-handle-p (handle)
  "True for INVALID_HANDLE_VALUE, (HANDLE)-1."
  (= (cffi:pointer-address handle) #xFFFFFFFFFFFFFFFF))

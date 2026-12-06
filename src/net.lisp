(in-package #:sysinfo-backend-windows)

;;; psutil/arch/windows/net.c: the adapters of GetAdaptersAddresses, each
;;; read with GetIfEntry2, named by FriendlyName.

(defun %adapters ()
  "GetAdaptersAddresses(AF_UNSPEC, 0) → ((if-index . friendly-name) …)."
  (loop with size = 16384               ; the docs suggest 15 KB to start
        repeat 6
        do (let ((buffer (%octets size))
                 (code 0)
                 (base 0)
                 (needed 0))
             (cffi:with-foreign-object (size-ptr :uint32)
               (setf (cffi:mem-ref size-ptr :uint32) size)
               (cffi:with-pointer-to-vector-data (p buffer)
                 (setf base (cffi:pointer-address p)
                       code (%get-adapters-addresses 0 0 (cffi:null-pointer) p size-ptr)))
               (setf needed (cffi:mem-ref size-ptr :uint32)))
             (cond ((zerop code) (return (%decode-adapters buffer base)))
                   ((= code +error-no-data+) (return '()))
                   ((= code +error-buffer-overflow+) (setf size (max needed (* 2 size))))
                   (t (%win32-error "GetAdaptersAddresses" code))))
        finally (error 'si:sysinfo-error
                       :message "GetAdaptersAddresses: buffer kept growing"
                       :cause +error-buffer-overflow+)))

(defun %interface-counters (index name)
  "GetIfEntry2 on a zeroed MIB_IF_ROW2 with InterfaceIndex (NET_IFINDEX at 8)
set → NET-IO-COUNTERS, or NIL when the interface went away meanwhile."
  (let ((row (%octets +mib-if-row2-size+)))
    (%put-u32 row 8 index)
    (let ((code (cffi:with-pointer-to-vector-data (p row)
                  (%get-if-entry2 p))))
      (cond ((zerop code) (%decode-if-row row name))
            ((= code +error-file-not-found+) nil)
            (t (%win32-error (format nil "GetIfEntry2(~s)" name) code))))))

(defmethod si:backend-net-io-counters ((b windows-sysinfo-backend))
  ;; An adapter without an IPv4 interface has IfIndex 0: nothing to look up.
  ;; Two adapters with one name: the later one wins (psutil fills a dict).
  (remove-duplicates
   (loop for (index . name) in (%adapters)
         for counters = (and (plusp index) (%interface-counters index name))
         when counters collect counters)
   :key #'si:net-io-counters-name :test #'string=))

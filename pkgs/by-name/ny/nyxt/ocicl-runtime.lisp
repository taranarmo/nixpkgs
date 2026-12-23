(defpackage #:ocicl-runtime
  (:use #:cl)
  (:export #:*download*))

(in-package #:ocicl-runtime)

(defvar *download* nil)

(defparameter *root*
  (uiop:ensure-directory-pathname (uiop:getcwd)))

(defparameter *ocicl-dir*
  (merge-pathnames #p"ocicl/" *root*))

(defparameter *systems* (make-hash-table :test #'equal))

(labels ((trim (s)
           (string-trim '(#\Space #\Tab #\Return) s))
         (split-csv (line)
           (loop with start = 0
                 for pos = (position #\, line :start start)
                 collect (trim (subseq line start pos))
                 while pos
                 do (setf start (1+ pos))))
         (asd-stem (rel)
           (let* ((slash (position #\/ rel :from-end t))
                  (base (if slash (subseq rel (1+ slash)) rel))
                  (dot (search ".asd" base :from-end t :test #'char-equal)))
             (if dot (subseq base 0 dot) base))))
  (with-open-file (in (merge-pathnames #p"ocicl.csv" *root*) :direction :input)
    (loop for line = (read-line in nil nil)
          while line
          for trimmed = (trim line)
          when (plusp (length trimmed))
          do (let ((fields (split-csv trimmed)))
               (when (>= (length fields) 3)
                 (let* ((sys-name (string-downcase (first fields)))
                        (rel (third fields))
                        (stem (string-downcase (asd-stem rel)))
                        (path (merge-pathnames rel *ocicl-dir*)))
                   (setf (gethash sys-name *systems*) path)
                   (setf (gethash stem *systems*) path)))))))

(defun find-ocicl-system (name)
  (let* ((key (string-downcase (asdf:coerce-name name)))
         (slash (position #\/ key))
         (primary (if slash (subseq key 0 slash) key))
         (path (or (gethash key *systems*)
                   (gethash primary *systems*))))
    (when path
      (probe-file path))))

(push #'find-ocicl-system asdf:*system-definition-search-functions*)

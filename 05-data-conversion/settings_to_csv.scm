(use-modules (ice-9 rdelim) (ice-9 format) (srfi srfi-13))

(define (fail message)
  (throw 'conversion-error message))

(define (read-settings path)
  (call-with-input-file path
    (lambda (port)
      (set-port-encoding! port "UTF-8")
      (set-port-conversion-strategy! port 'error)
      (let loop ((number 1) (rows '()) (keys '()))
        (let ((raw (read-line port)))
          (if (eof-object? raw)
              (reverse rows)
              (let ((line (string-trim-both raw)))
                (if (or (string-null? line) (string-prefix? "#" line))
                    (loop (+ number 1) rows keys)
                    (let ((separator (string-index line #\=)))
                      (unless separator
                        (fail (format #f "Line ~a: EXPECTED_KEY_EQUALS_VALUE" number)))
                      (let ((key (string-trim-both (substring line 0 separator)))
                            (value (string-trim-both (substring line (+ separator 1)))))
                        (when (string-null? key)
                          (fail (format #f "Line ~a: EMPTY_KEY" number)))
                        (when (member key keys)
                          (fail (format #f "Line ~a: DUPLICATE_KEY" number)))
                        (loop (+ number 1) (cons (cons key value) rows) (cons key keys))))))))))))

(define (csv-field text)
  (string-append "\""
    (list->string
      (apply append
        (map (lambda (ch) (if (char=? ch #\") (list ch ch) (list ch)))
             (string->list text))))
    "\""))

(define (convert input output)
  (when (and (file-exists? output)
             (= (stat:dev (stat input)) (stat:dev (stat output)))
             (= (stat:ino (stat input)) (stat:ino (stat output))))
    (fail "INPUT_AND_OUTPUT_MUST_DIFFER"))
  (let ((rows (read-settings input)))
    (call-with-output-file output
      (lambda (port)
        (set-port-encoding! port "UTF-8")
        (display "key,value\r\n" port)
        (for-each
          (lambda (row)
            (display (string-append (csv-field (car row)) ","
                                   (csv-field (cdr row)) "\r\n") port))
          rows)))
    (format #t "Records: ~a~%Saved: ~a~%" (length rows) output)))

(catch #t
  (lambda ()
    (let ((args (cdr (command-line))))
      (cond
        ((equal? args '("--help")) (display "guile -s settings_to_csv.scm input.conf output.csv\n"))
        ((= (length args) 2) (convert (car args) (cadr args)))
        (else (fail "USE_HELP")))))
  (lambda (key . details)
    (format (current-error-port) "Error: ~a ~s~%" key details)
    (exit 2)))

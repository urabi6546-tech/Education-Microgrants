;; achievement-validator.clar
;; Records student enrollments, completions, and vendor receipts.
;; This contract has no traits and performs no cross-contract calls.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-NO-ADMIN          u100)
(define-constant ERR-UNAUTHORIZED      u101)
(define-constant ERR-NOT-VALIDATOR     u110)
(define-constant ERR-ENROLLMENT-MISSING u200)
(define-constant ERR-INVALID-AMOUNT    u220)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Data variables
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-data-var contract-admin (optional principal) none)

;; Monotonic id for receipts.
(define-data-var next-receipt-id uint u0)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Data maps
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Registry of trusted validators (teachers, NGOs, etc.).
(define-map validators
  { validator: principal }
  {
    active: bool
  }
)

;; Enrollment and completion for a given (student, program-id) pair.
(define-map enrollments
  { student: principal, program-id: uint }
  {
    program-label: (string-utf8 64),
    enrolled: bool,
    completed: bool
  }
)

;; Receipts for student spending with vendors.
(define-map receipts
  { student: principal, receipt-id: uint }
  {
    vendor: principal,
    amount: uint,
    program-id: (optional uint),
    receipt-hash: (buff 32)
  }
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Private helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-private (assert-admin)
  (let ((current (var-get contract-admin)))
    (if (is-none current)
        (err ERR-NO-ADMIN)
        (let ((admin-principal (unwrap-panic current)))
          (if (is-eq admin-principal tx-sender)
              (ok true)
              (err ERR-UNAUTHORIZED)))))
)

(define-private (assert-validator)
  (let ((maybe (map-get? validators { validator: tx-sender })))
    (if (is-none maybe)
        (err ERR-NOT-VALIDATOR)
        (let ((row (unwrap-panic maybe)))
          (if (get active row)
              (ok true)
              (err ERR-NOT-VALIDATOR)))))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Admin functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (set-admin (new-admin principal))
  (let ((current (var-get contract-admin)))
    (if (is-none current)
        (begin
          (var-set contract-admin (some new-admin))
          (ok new-admin))
        (match (assert-admin)
          success
            (begin
              (var-set contract-admin (some new-admin))
              (ok new-admin))
          err-code (err err-code))))
)

(define-public (add-validator (validator principal))
  (match (assert-admin)
    success
      (begin
        (map-set validators { validator: validator }
          { active: true })
        (ok true))
    err-code (err err-code))
)

(define-public (remove-validator (validator principal))
  (match (assert-admin)
    success
      (begin
        (map-set validators { validator: validator }
          { active: false })
        (ok true))
    err-code (err err-code))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Validator functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Record or update enrollment for a student and program.
(define-public (record-enrollment
    (student principal)
    (program-id uint)
    (program-label (string-utf8 64)))
  (match (assert-validator)
    success
      (let ((maybe (map-get? enrollments { student: student, program-id: program-id })))
        (if (is-none maybe)
            (begin
              (map-set enrollments { student: student, program-id: program-id }
                {
                  program-label: program-label,
                  enrolled: true,
                  completed: false
                })
              (ok true))
            (let ((row (unwrap-panic maybe)))
              (map-set enrollments { student: student, program-id: program-id }
                {
                  program-label: program-label,
                  enrolled: true,
                  completed: (get completed row)
                })
              (ok true))))
    err-code (err err-code))
)

;; Mark a program as completed for a student.
(define-public (record-completion
    (student principal)
    (program-id uint))
  (match (assert-validator)
    success
      (let ((maybe (map-get? enrollments { student: student, program-id: program-id })))
        (if (is-none maybe)
            (err ERR-ENROLLMENT-MISSING)
            (let ((row (unwrap-panic maybe)))
              (map-set enrollments { student: student, program-id: program-id }
                {
                  program-label: (get program-label row),
                  enrolled: true,
                  completed: true
                })
              (ok true))))
    err-code (err err-code))
)

;; Record a spending receipt associated with a student and optional program.
(define-public (record-receipt
    (student principal)
    (vendor principal)
    (amount uint)
    (program-id (optional uint))
    (receipt-hash (buff 32)))
  (match (assert-validator)
    success
      (if (<= amount u0)
          (err ERR-INVALID-AMOUNT)
          (let ((new-id (+ (var-get next-receipt-id) u1)))
            (begin
              (var-set next-receipt-id new-id)
              (map-set receipts { student: student, receipt-id: new-id }
                {
                  vendor: vendor,
                  amount: amount,
                  program-id: program-id,
                  receipt-hash: receipt-hash
                })
              (ok new-id))))
    err-code (err err-code))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only views
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (get-admin)
  (var-get contract-admin)
)

(define-read-only (is-validator (who principal))
  (let ((maybe (map-get? validators { validator: who })))
    (if (is-none maybe)
        false
        (let ((row (unwrap-panic maybe)))
          (get active row))))
)

(define-read-only (get-enrollment
    (student principal)
    (program-id uint))
  (map-get? enrollments { student: student, program-id: program-id })
)

(define-read-only (is-completed
    (student principal)
    (program-id uint))
  (let ((maybe (map-get? enrollments { student: student, program-id: program-id })))
    (if (is-none maybe)
        false
        (let ((row (unwrap-panic maybe)))
          (get completed row))))
)

(define-read-only (get-receipt
    (student principal)
    (receipt-id uint))
  (map-get? receipts { student: student, receipt-id: receipt-id })
)

(define-read-only (get-receipt-count)
  (var-get next-receipt-id)
)

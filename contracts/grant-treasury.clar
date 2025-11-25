;; grant-treasury.clar
;; Manages a shared donation pool and milestone-based microgrants for students.
;; This contract intentionally avoids traits and cross-contract calls.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-NO-ADMIN                u100)
(define-constant ERR-UNAUTHORIZED            u101)
(define-constant ERR-STUDENT-ALREADY-REG     u200)
(define-constant ERR-STUDENT-NOT-FOUND       u201)
(define-constant ERR-MILESTONE-NOT-FOUND     u210)
(define-constant ERR-MILESTONE-ALREADY-ACH   u211)
(define-constant ERR-MILESTONE-ALREADY-PAID  u212)
(define-constant ERR-MILESTONE-NOT-ACHIEVED  u213)
(define-constant ERR-INVALID-AMOUNT          u220)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Data variables
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Optional admin. The first caller to (set-admin ...) initializes this.
(define-data-var contract-admin (optional principal) none)

;; Global accounting for the treasury.
(define-data-var total-donated   uint u0)
(define-data-var total-withdrawn uint u0)

;; Auto-incrementing identifier for milestones.
(define-data-var next-milestone-id uint u0)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Data maps
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Basic student profile and aggregate grant data.
(define-map students
  { student: principal }
  {
    is-registered: bool,
    metadata: (optional (string-utf8 128)),
    total-awarded: uint,
    total-withdrawn: uint
  }
)

;; Milestones are global, but each refers back to a student.
(define-map milestones
  { id: uint }
  {
    student: principal,
    label: (string-utf8 64),
    amount: uint,
    achieved: bool,
    paid: bool
  }
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Private helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Ensure that there is an admin and that tx-sender is that admin.
;; Returns (ok true) on success or an error code otherwise.
(define-private (assert-admin)
  (let ((current (var-get contract-admin)))
    (if (is-none current)
        (err ERR-NO-ADMIN)
        (let ((admin-principal (unwrap-panic current)))
          (if (is-eq admin-principal tx-sender)
              (ok true)
              (err ERR-UNAUTHORIZED)))))
)

;; Internal helper: update a student row, preserving registration and metadata.
(define-private (update-student-totals
    (student principal)
    (delta-awarded uint)
    (delta-withdrawn uint))
  (let ((maybe-row (map-get? students { student: student })))
    (if (is-none maybe-row)
        (err ERR-STUDENT-NOT-FOUND)
        (let ((row (unwrap-panic maybe-row)))
          (map-set students { student: student }
            {
              is-registered: (get is-registered row),
              metadata: (get metadata row),
              total-awarded: (+ (get total-awarded row) delta-awarded),
              total-withdrawn: (+ (get total-withdrawn row) delta-withdrawn)
            })
          (ok true))))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public admin functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Initialize or change the admin.
;; - If no admin is set, anyone may call this once to set it.
;; - After initialization, only the current admin may change it.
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

;; Register a new student or update metadata for an existing one.
(define-public (register-student
    (student principal)
    (metadata (optional (string-utf8 128))))
  (match (assert-admin)
    success
      (let ((maybe-row (map-get? students { student: student })))
        (if (is-none maybe-row)
            (begin
              (map-set students { student: student }
                {
                  is-registered: true,
                  metadata: metadata,
                  total-awarded: u0,
                  total-withdrawn: u0
                })
              (ok true))
            (let ((row (unwrap-panic maybe-row)))
              (map-set students { student: student }
                {
                  is-registered: true,
                  metadata: (if (is-some metadata) metadata (get metadata row)),
                  total-awarded: (get total-awarded row),
                  total-withdrawn: (get total-withdrawn row)
                })
              (ok true))))
    err-code (err err-code))
)

;; Define a new milestone for a student with a grant amount.
(define-public (create-milestone
    (student principal)
    (label (string-utf8 64))
    (amount uint))
  (match (assert-admin)
    success
      (if (<= amount u0)
          (err ERR-INVALID-AMOUNT)
          (let ((maybe-row (map-get? students { student: student })))
            (if (is-none maybe-row)
                (err ERR-STUDENT-NOT-FOUND)
                (let ((new-id (+ (var-get next-milestone-id) u1)))
                  (var-set next-milestone-id new-id)
                  (map-set milestones { id: new-id }
                    {
                      student: student,
                      label: label,
                      amount: amount,
                      achieved: false,
                      paid: false
                    })
                  (match (update-student-totals student amount u0)
                    update-ok (ok new-id)
                    update-err (err update-err))))))
    err-code (err err-code))
)

;; Mark a milestone as achieved (but not yet paid).
(define-public (mark-milestone-achieved (milestone-id uint))
  (match (assert-admin)
    success
      (let ((maybe (map-get? milestones { id: milestone-id })))
        (if (is-none maybe)
            (err ERR-MILESTONE-NOT-FOUND)
            (let ((m (unwrap-panic maybe)))
              (if (get achieved m)
                  (err ERR-MILESTONE-ALREADY-ACH)
                  (begin
                    (map-set milestones { id: milestone-id }
                      {
                        student: (get student m),
                        label: (get label m),
                        amount: (get amount m),
                        achieved: true,
                        paid: (get paid m)
                      })
                    (ok true))))))
    err-code (err err-code))
)

;; Disburse STX for an achieved milestone to a recipient (student or vendor).
(define-public (disburse-milestone
    (milestone-id uint)
    (recipient principal))
  (match (assert-admin)
    success
      (let ((maybe (map-get? milestones { id: milestone-id })))
        (if (is-none maybe)
            (err ERR-MILESTONE-NOT-FOUND)
            (let ((m (unwrap-panic maybe)))
              (if (get paid m)
                  (err ERR-MILESTONE-ALREADY-PAID)
                  (if (not (get achieved m))
                      (err ERR-MILESTONE-NOT-ACHIEVED)
                      (let (
                            (amount (get amount m))
                            (student (get student m))
                            (student-row (map-get? students { student: (get student m) })))
                        (if (or (is-none student-row) (<= amount u0))
                            (err ERR-STUDENT-NOT-FOUND)
                            (match (as-contract (stx-transfer? amount tx-sender recipient))
                              transfer-ok
                                (begin
                                  (var-set total-withdrawn (+ (var-get total-withdrawn) amount))
                                  (map-set milestones { id: milestone-id }
                                    {
                                      student: student,
                                      label: (get label m),
                                      amount: amount,
                                      achieved: (get achieved m),
                                      paid: true
                                    })
                                  (match (update-student-totals student u0 amount)
                                    update-ok (ok true)
                                    update-err (err update-err)))
                              transfer-err (err transfer-err)))))))))
    err-code (err err-code))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public donation function
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Donate STX into the shared treasury.
;; The donor explicitly specifies the amount to transfer from their balance
;; into this contract.
(define-public (donate (amount uint))
  (if (<= amount u0)
      (err ERR-INVALID-AMOUNT)
      (let ((contract-principal (as-contract tx-sender)))
        (match (stx-transfer? amount tx-sender contract-principal)
          transfer-ok
            (begin
              (var-set total-donated (+ (var-get total-donated) amount))
              (ok transfer-ok))
          transfer-err (err transfer-err))))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only views
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (get-admin)
  (var-get contract-admin)
)

(define-read-only (get-stats)
  {
    total-donated: (var-get total-donated),
    total-withdrawn: (var-get total-withdrawn),
    next-milestone-id: (var-get next-milestone-id)
  }
)

(define-read-only (get-student (student principal))
  (map-get? students { student: student })
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones { id: milestone-id })
)

(define-read-only (student-has-unpaid-achieved-milestone (student principal))
  ;; This helper checks whether the student has at least one milestone
  ;; that is achieved but not yet paid. Since Clarity does not support
  ;; iteration over maps, this function is a simple example and always
  ;; returns false. Off-chain tooling can scan all milestones instead.
  false
)

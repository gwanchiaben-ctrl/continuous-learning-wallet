;; Continuous Learning Wallet Smart Contract
;; A comprehensive educational platform for managing credentials, courses, and token-based access

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-course-not-available (err u106))
(define-constant err-already-enrolled (err u107))
(define-constant err-not-enrolled (err u108))
(define-constant err-course-incomplete (err u109))
(define-constant err-invalid-credential (err u110))
(define-constant err-provider-only (err u111))
(define-constant err-prerequisite-not-met (err u112))

;; Data Variables
(define-data-var total-supply uint u0)
(define-data-var course-counter uint u0)
(define-data-var credential-counter uint u0)
(define-data-var platform-fee-percentage uint u5)

;; Data Maps

;; Learner profiles with metadata and status
(define-map learners
  principal
  {
    username: (string-ascii 50),
    registered-at: uint,
    total-courses-completed: uint,
    reputation-score: uint,
    is-active: bool
  }
)

;; Token balances for each account
(define-map token-balances
  principal
  uint
)

;; Content provider accounts
(define-map providers
  principal
  {
    provider-name: (string-ascii 100),
    registered-at: uint,
    total-courses: uint,
    total-revenue: uint,
    is-verified: bool
  }
)

;; Course catalog with detailed information
(define-map courses
  uint
  {
    course-id: uint,
    provider: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    price: uint,
    duration-hours: uint,
    difficulty-level: uint,
    created-at: uint,
    total-enrolled: uint,
    is-active: bool,
    prerequisite-course: (optional uint)
  }
)

;; Course enrollments tracking
(define-map enrollments
  { learner: principal, course-id: uint }
  {
    enrolled-at: uint,
    completed: bool,
    completion-date: (optional uint),
    progress-percentage: uint,
    rating: (optional uint)
  }
)

;; Educational credentials issued to learners
(define-map credentials
  uint
  {
    credential-id: uint,
    learner: principal,
    course-id: uint,
    issuer: principal,
    credential-type: (string-ascii 50),
    issued-at: uint,
    expiry-date: (optional uint),
    metadata: (string-ascii 200)
  }
)

;; Learner credential ownership tracking
(define-map learner-credentials
  { learner: principal, credential-id: uint }
  bool
)

;; Course completion records
(define-map completion-records
  { learner: principal, course-id: uint }
  {
    completed-at: uint,
    final-score: uint,
    time-spent-hours: uint
  }
)

;; Token transfer history
(define-map transfer-history
  { from: principal, to: principal, timestamp: uint }
  uint
)

;; Private Functions

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u100)
)

(define-private (transfer-tokens-internal (from principal) (to principal) (amount uint))
  (let
    (
      (from-balance (default-to u0 (map-get? token-balances from)))
      (to-balance (default-to u0 (map-get? token-balances to)))
    )
    (if (>= from-balance amount)
      (begin
        (map-set token-balances from (- from-balance amount))
        (map-set token-balances to (+ to-balance amount))
        (ok true)
      )
      err-insufficient-balance
    )
  )
)

;; Public Functions

;; Register a new learner account
(define-public (register-learner (username (string-ascii 50)))
  (let
    (
      (caller tx-sender)
    )
    (if (is-none (map-get? learners caller))
      (begin
        (map-set learners caller {
          username: username,
          registered-at: burn-block-height,
          total-courses-completed: u0,
          reputation-score: u100,
          is-active: true
        })
        (map-set token-balances caller u100)
        (ok true)
      )
      err-already-exists
    )
  )
)

;; Register as a content provider
(define-public (register-provider (provider-name (string-ascii 100)))
  (let
    (
      (caller tx-sender)
    )
    (if (is-none (map-get? providers caller))
      (begin
        (map-set providers caller {
          provider-name: provider-name,
          registered-at: burn-block-height,
          total-courses: u0,
          total-revenue: u0,
          is-verified: false
        })
        (ok true)
      )
      err-already-exists
    )
  )
)

;; Create a new course (provider only)
(define-public (create-course 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (price uint)
  (duration-hours uint)
  (difficulty-level uint)
  (prerequisite-course (optional uint))
)
  (let
    (
      (caller tx-sender)
      (provider-info (map-get? providers caller))
      (new-course-id (+ (var-get course-counter) u1))
    )
    (if (is-some provider-info)
      (begin
        (map-set courses new-course-id {
          course-id: new-course-id,
          provider: caller,
          title: title,
          description: description,
          price: price,
          duration-hours: duration-hours,
          difficulty-level: difficulty-level,
          created-at: burn-block-height,
          total-enrolled: u0,
          is-active: true,
          prerequisite-course: prerequisite-course
        })
        (map-set providers caller
          (merge (unwrap-panic provider-info) { total-courses: (+ (get total-courses (unwrap-panic provider-info)) u1) })
        )
        (var-set course-counter new-course-id)
        (ok new-course-id)
      )
      err-provider-only
    )
  )
)

;; Enroll in a course
(define-public (enroll-in-course (course-id uint))
  (let
    (
      (caller tx-sender)
      (course-info (map-get? courses course-id))
      (learner-info (map-get? learners caller))
      (enrollment-key { learner: caller, course-id: course-id })
    )
    (if (and (is-some course-info) (is-some learner-info))
      (let
        (
          (course (unwrap-panic course-info))
          (course-price (get price course))
          (prerequisite (get prerequisite-course course))
        )
        (if (is-some (map-get? enrollments enrollment-key))
          err-already-enrolled
          (if (and (is-some prerequisite) 
                   (is-none (map-get? completion-records { learner: caller, course-id: (unwrap-panic prerequisite) })))
            err-prerequisite-not-met
            (match (transfer-tokens-internal caller (get provider course) course-price)
              success
                (begin
                  (map-set enrollments enrollment-key {
                    enrolled-at: burn-block-height,
                    completed: false,
                    completion-date: none,
                    progress-percentage: u0,
                    rating: none
                  })
                  (map-set courses course-id
                    (merge course { total-enrolled: (+ (get total-enrolled course) u1) })
                  )
                  (ok true)
                )
              error err-insufficient-balance
            )
          )
        )
      )
      err-not-found
    )
  )
)

;; Update course progress
(define-public (update-progress (course-id uint) (progress uint))
  (let
    (
      (caller tx-sender)
      (enrollment-key { learner: caller, course-id: course-id })
      (enrollment-info (map-get? enrollments enrollment-key))
    )
    (if (is-some enrollment-info)
      (begin
        (map-set enrollments enrollment-key
          (merge (unwrap-panic enrollment-info) { progress-percentage: progress })
        )
        (ok true)
      )
      err-not-enrolled
    )
  )
)

;; Complete a course
(define-public (complete-course (course-id uint) (final-score uint) (time-spent uint))
  (let
    (
      (caller tx-sender)
      (enrollment-key { learner: caller, course-id: course-id })
      (enrollment-info (map-get? enrollments enrollment-key))
      (learner-info (map-get? learners caller))
    )
    (if (and (is-some enrollment-info) (is-some learner-info))
      (begin
        (map-set enrollments enrollment-key
          (merge (unwrap-panic enrollment-info) {
            completed: true,
            completion-date: (some burn-block-height),
            progress-percentage: u100
          })
        )
        (map-set completion-records { learner: caller, course-id: course-id } {
          completed-at: burn-block-height,
          final-score: final-score,
          time-spent-hours: time-spent
        })
        (map-set learners caller
          (merge (unwrap-panic learner-info) {
            total-courses-completed: (+ (get total-courses-completed (unwrap-panic learner-info)) u1)
          })
        )
        (ok true)
      )
      err-not-enrolled
    )
  )
)

;; Issue a credential to a learner
(define-public (issue-credential
  (learner principal)
  (course-id uint)
  (credential-type (string-ascii 50))
  (expiry-date (optional uint))
  (metadata (string-ascii 200))
)
  (let
    (
      (caller tx-sender)
      (completion-key { learner: learner, course-id: course-id })
      (completion-info (map-get? completion-records completion-key))
      (new-credential-id (+ (var-get credential-counter) u1))
    )
    (if (is-some completion-info)
      (begin
        (map-set credentials new-credential-id {
          credential-id: new-credential-id,
          learner: learner,
          course-id: course-id,
          issuer: caller,
          credential-type: credential-type,
          issued-at: burn-block-height,
          expiry-date: expiry-date,
          metadata: metadata
        })
        (map-set learner-credentials { learner: learner, credential-id: new-credential-id } true)
        (var-set credential-counter new-credential-id)
        (ok new-credential-id)
      )
      err-course-incomplete
    )
  )
)

;; Transfer tokens between accounts
(define-public (transfer-tokens (recipient principal) (amount uint))
  (let
    (
      (caller tx-sender)
    )
    (if (> amount u0)
      (match (transfer-tokens-internal caller recipient amount)
        success
          (begin
            (map-set transfer-history { from: caller, to: recipient, timestamp: burn-block-height } amount)
            (ok true)
          )
        error err-insufficient-balance
      )
      err-invalid-amount
    )
  )
)

;; Mint new tokens (contract owner only)
(define-public (mint-tokens (recipient principal) (amount uint))
  (if (is-eq tx-sender contract-owner)
    (let
      (
        (current-balance (default-to u0 (map-get? token-balances recipient)))
      )
      (begin
        (map-set token-balances recipient (+ current-balance amount))
        (var-set total-supply (+ (var-get total-supply) amount))
        (ok true)
      )
    )
    err-owner-only
  )
)

;; Rate a course after completion
(define-public (rate-course (course-id uint) (rating uint))
  (let
    (
      (caller tx-sender)
      (enrollment-key { learner: caller, course-id: course-id })
      (enrollment-info (map-get? enrollments enrollment-key))
    )
    (if (and (is-some enrollment-info) (get completed (unwrap-panic enrollment-info)))
      (if (<= rating u5)
        (begin
          (map-set enrollments enrollment-key
            (merge (unwrap-panic enrollment-info) { rating: (some rating) })
          )
          (ok true)
        )
        (err u113)
      )
      err-not-enrolled
    )
  )
)

;; Deactivate a course (provider only)
(define-public (deactivate-course (course-id uint))
  (let
    (
      (caller tx-sender)
      (course-info (map-get? courses course-id))
    )
    (if (is-some course-info)
      (let
        (
          (course (unwrap-panic course-info))
        )
        (if (is-eq caller (get provider course))
          (begin
            (map-set courses course-id (merge course { is-active: false }))
            (ok true)
          )
          err-unauthorized
        )
      )
      err-not-found
    )
  )
)

;; Update learner reputation
(define-public (update-reputation (learner principal) (new-score uint))
  (if (is-eq tx-sender contract-owner)
    (let
      (
        (learner-info (map-get? learners learner))
      )
      (if (is-some learner-info)
        (begin
          (map-set learners learner
            (merge (unwrap-panic learner-info) { reputation-score: new-score })
          )
          (ok true)
        )
        err-not-found
      )
    )
    err-owner-only
  )
)

;; Verify provider account (owner only)
(define-public (verify-provider (provider principal))
  (if (is-eq tx-sender contract-owner)
    (let
      (
        (provider-info (map-get? providers provider))
      )
      (if (is-some provider-info)
        (begin
          (map-set providers provider
            (merge (unwrap-panic provider-info) { is-verified: true })
          )
          (ok true)
        )
        err-not-found
      )
    )
    err-owner-only
  )
)

;; Read-Only Functions

;; Get learner information
(define-read-only (get-learner-info (learner principal))
  (ok (map-get? learners learner))
)

;; Get token balance
(define-read-only (get-token-balance (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

;; Get course details
(define-read-only (get-course-details (course-id uint))
  (ok (map-get? courses course-id))
)

;; Get enrollment status
(define-read-only (get-enrollment-status (learner principal) (course-id uint))
  (ok (map-get? enrollments { learner: learner, course-id: course-id }))
)

;; Get credential information
(define-read-only (get-credential-info (credential-id uint))
  (ok (map-get? credentials credential-id))
)

;; Verify credential ownership
(define-read-only (verify-credential (learner principal) (credential-id uint))
  (ok (default-to false (map-get? learner-credentials { learner: learner, credential-id: credential-id })))
)

;; Get provider information
(define-read-only (get-provider-info (provider principal))
  (ok (map-get? providers provider))
)

;; Get completion record
(define-read-only (get-completion-record (learner principal) (course-id uint))
  (ok (map-get? completion-records { learner: learner, course-id: course-id }))
)

;; Get total token supply
(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

;; Get total courses created
(define-read-only (get-total-courses)
  (ok (var-get course-counter))
)

;; Get total credentials issued
(define-read-only (get-total-credentials)
  (ok (var-get credential-counter))
)

;; Get platform fee percentage
(define-read-only (get-platform-fee)
  (ok (var-get platform-fee-percentage))
)

;; Check if learner has prerequisite
(define-read-only (has-completed-prerequisite (learner principal) (prerequisite-course-id uint))
  (ok (is-some (map-get? completion-records { learner: learner, course-id: prerequisite-course-id })))
)

;; title: learning-wallet
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;


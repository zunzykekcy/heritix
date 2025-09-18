;; Heritage Registry Contract
;; Manages heritage site registration, tokenization, and metadata for preservation funding

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-SITE-NOT-FOUND (err u101))
(define-constant ERR-SITE-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-INSUFFICIENT-BALANCE (err u104))
(define-constant ERR-INVALID-STATUS (err u105))
(define-constant ERR-TOKEN-TRANSFER-FAILED (err u106))
(define-constant MAX-DESCRIPTION-LENGTH u500)
(define-constant MIN-FUNDING-GOAL u1000)

;; Data Variables
(define-data-var site-counter uint u0)
(define-data-var contract-admin principal CONTRACT-OWNER)

;; Data Maps
(define-map heritage-sites
  { site-id: uint }
  {
    name: (string-ascii 100),
    location: (string-ascii 150),
    description: (string-ascii 500),
    owner: principal,
    funding-goal: uint,
    funds-raised: uint,
    status: (string-ascii 20),
    created-at: uint,
    token-supply: uint,
    token-price: uint,
    verification-status: bool
  }
)

(define-map site-tokens
  { site-id: uint, holder: principal }
  { balance: uint }
)

(define-map user-sites
  { user: principal }
  { site-ids: (list 50 uint) }
)

(define-map preservation-records
  { site-id: uint, record-id: uint }
  {
    activity: (string-ascii 200),
    cost: uint,
    timestamp: uint,
    verifier: principal
  }
)

(define-map site-record-counters
  { site-id: uint }
  { counter: uint }
)

;; Public Functions

;; Register a new heritage site for tokenization
(define-public (register-heritage-site 
    (name (string-ascii 100))
    (location (string-ascii 150))
    (description (string-ascii 500))
    (funding-goal uint)
    (token-supply uint)
    (token-price uint)
  )
  (let
    (
      (site-id (+ (var-get site-counter) u1))
      (current-block stacks-block-height)
    )
    ;; Validate inputs
    (asserts! (> funding-goal MIN-FUNDING-GOAL) ERR-INVALID-AMOUNT)
    (asserts! (> token-supply u0) ERR-INVALID-AMOUNT)
    (asserts! (> token-price u0) ERR-INVALID-AMOUNT)
    (asserts! (<= (len description) MAX-DESCRIPTION-LENGTH) ERR-INVALID-AMOUNT)
    
    ;; Create site record
    (map-set heritage-sites
      { site-id: site-id }
      {
        name: name,
        location: location,
        description: description,
        owner: tx-sender,
        funding-goal: funding-goal,
        funds-raised: u0,
        status: "active",
        created-at: current-block,
        token-supply: token-supply,
        token-price: token-price,
        verification-status: false
      }
    )
    
    ;; Initialize site record counter
    (map-set site-record-counters
      { site-id: site-id }
      { counter: u0 }
    )
    
    ;; Update user's site list
    (let
      (
        (current-sites (default-to (list) (get site-ids (map-get? user-sites { user: tx-sender }))))
      )
      (map-set user-sites
        { user: tx-sender }
        { site-ids: (unwrap! (as-max-len? (append current-sites site-id) u50) ERR-INVALID-AMOUNT) }
      )
    )
    
    ;; Update counter
    (var-set site-counter site-id)
    
    (ok site-id)
  )
)

;; Purchase heritage tokens for a specific site
(define-public (purchase-heritage-tokens (site-id uint) (token-amount uint))
  (let
    (
      (site-data (unwrap! (map-get? heritage-sites { site-id: site-id }) ERR-SITE-NOT-FOUND))
      (total-cost (* token-amount (get token-price site-data)))
      (current-balance (default-to u0 (get balance (map-get? site-tokens { site-id: site-id, holder: tx-sender }))))
      (available-tokens (- (get token-supply site-data) (get funds-raised site-data)))
    )
    ;; Validate purchase
    (asserts! (is-eq (get status site-data) "active") ERR-INVALID-STATUS)
    (asserts! (> token-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= token-amount available-tokens) ERR-INSUFFICIENT-BALANCE)
    
    ;; Transfer STX payment (simplified - in real implementation would use stx-transfer?)
    ;; For now, we'll just update the records
    
    ;; Update token balance for user
    (map-set site-tokens
      { site-id: site-id, holder: tx-sender }
      { balance: (+ current-balance token-amount) }
    )
    
    ;; Update site funds raised
    (map-set heritage-sites
      { site-id: site-id }
      (merge site-data { funds-raised: (+ (get funds-raised site-data) token-amount) })
    )
    
    (ok token-amount)
  )
)

;; Add a preservation activity record (only site owner or admin)
(define-public (add-preservation-record
    (site-id uint)
    (activity (string-ascii 200))
    (cost uint)
  )
  (let
    (
      (site-data (unwrap! (map-get? heritage-sites { site-id: site-id }) ERR-SITE-NOT-FOUND))
      (record-counter (default-to u0 (get counter (map-get? site-record-counters { site-id: site-id }))))
      (new-record-id (+ record-counter u1))
    )
    ;; Authorization check
    (asserts! (or 
      (is-eq tx-sender (get owner site-data))
      (is-eq tx-sender (var-get contract-admin))
    ) ERR-UNAUTHORIZED)
    
    ;; Add preservation record
    (map-set preservation-records
      { site-id: site-id, record-id: new-record-id }
      {
        activity: activity,
        cost: cost,
        timestamp: stacks-block-height,
        verifier: tx-sender
      }
    )
    
    ;; Update counter
    (map-set site-record-counters
      { site-id: site-id }
      { counter: new-record-id }
    )
    
    (ok new-record-id)
  )
)

;; Update site status (admin only)
(define-public (update-site-status (site-id uint) (new-status (string-ascii 20)))
  (let
    (
      (site-data (unwrap! (map-get? heritage-sites { site-id: site-id }) ERR-SITE-NOT-FOUND))
    )
    ;; Admin authorization
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    ;; Update status
    (map-set heritage-sites
      { site-id: site-id }
      (merge site-data { status: new-status })
    )
    
    (ok true)
  )
)

;; Verify heritage site (admin only)
(define-public (verify-heritage-site (site-id uint))
  (let
    (
      (site-data (unwrap! (map-get? heritage-sites { site-id: site-id }) ERR-SITE-NOT-FOUND))
    )
    ;; Admin authorization
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    ;; Update verification status
    (map-set heritage-sites
      { site-id: site-id }
      (merge site-data { verification-status: true })
    )
    
    (ok true)
  )
)

;; Read Only Functions

;; Get heritage site details
(define-read-only (get-heritage-site (site-id uint))
  (map-get? heritage-sites { site-id: site-id })
)

;; Get user's token balance for a site
(define-read-only (get-token-balance (site-id uint) (holder principal))
  (default-to u0 (get balance (map-get? site-tokens { site-id: site-id, holder: holder })))
)

;; Get user's registered sites
(define-read-only (get-user-sites (user principal))
  (default-to (list) (get site-ids (map-get? user-sites { user: user })))
)

;; Get preservation record
(define-read-only (get-preservation-record (site-id uint) (record-id uint))
  (map-get? preservation-records { site-id: site-id, record-id: record-id })
)

;; Get total sites registered
(define-read-only (get-total-sites)
  (var-get site-counter)
)

;; Get contract admin
(define-read-only (get-contract-admin)
  (var-get contract-admin)
)

;; Get site funding progress percentage
(define-read-only (get-funding-progress (site-id uint))
  (match (map-get? heritage-sites { site-id: site-id })
    site-data (ok (/ (* (get funds-raised site-data) u100) (get funding-goal site-data)))
    ERR-SITE-NOT-FOUND
  )
)

;; Check if user holds tokens for a site
(define-read-only (is-token-holder (site-id uint) (user principal))
  (> (get-token-balance site-id user) u0)
)

;; Private Functions

;; Helper function to validate string length
(define-private (is-valid-string-length (str (string-ascii 500)) (max-len uint))
  (<= (len str) max-len)
)


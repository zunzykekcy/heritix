;; Funding Manager Contract
;; Handles token sales, fund collection, and preservation project funding for heritage sites

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-PROJECT-NOT-FOUND (err u201))
(define-constant ERR-INSUFFICIENT-FUNDS (err u202))
(define-constant ERR-INVALID-AMOUNT (err u203))
(define-constant ERR-PROJECT-NOT-ACTIVE (err u204))
(define-constant ERR-ALREADY-FUNDED (err u205))
(define-constant ERR-FUNDING-GOAL-NOT-MET (err u206))
(define-constant ERR-TRANSFER-FAILED (err u207))
(define-constant MIN-PROJECT-AMOUNT u500)
(define-constant MAX-FUNDING-PERCENTAGE u150) ;; 150% of goal max

;; Data Variables
(define-data-var project-counter uint u0)
(define-data-var total-funds-raised uint u0)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee

;; Data Maps
(define-map funding-projects
  { project-id: uint }
  {
    site-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 400),
    funding-goal: uint,
    current-funding: uint,
    project-owner: principal,
    beneficiary: principal,
    deadline: uint,
    status: (string-ascii 20),
    created-at: uint,
    milestone-count: uint
  }
)

(define-map project-contributors
  { project-id: uint, contributor: principal }
  { contribution-amount: uint, contribution-date: uint }
)

(define-map user-contributions
  { user: principal }
  { total-contributed: uint, projects-supported: uint }
)

(define-map project-milestones
  { project-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    target-amount: uint,
    completed: bool,
    completion-date: (optional uint),
    evidence: (string-ascii 300)
  }
)

(define-map milestone-counters
  { project-id: uint }
  { counter: uint }
)

(define-map project-funds
  { project-id: uint }
  { available-balance: uint, withdrawn-amount: uint }
)

;; Public Functions

;; Create a new funding project for heritage preservation
(define-public (create-funding-project
    (site-id uint)
    (title (string-ascii 100))
    (description (string-ascii 400))
    (funding-goal uint)
    (beneficiary principal)
    (deadline-blocks uint)
  )
  (let
    (
      (project-id (+ (var-get project-counter) u1))
      (deadline (+ stacks-block-height deadline-blocks))
    )
    ;; Validate inputs
    (asserts! (> funding-goal MIN-PROJECT-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (> deadline-blocks u100) ERR-INVALID-AMOUNT) ;; At least 100 blocks
    (asserts! (> site-id u0) ERR-INVALID-AMOUNT)
    
    ;; Create project record
    (map-set funding-projects
      { project-id: project-id }
      {
        site-id: site-id,
        title: title,
        description: description,
        funding-goal: funding-goal,
        current-funding: u0,
        project-owner: tx-sender,
        beneficiary: beneficiary,
        deadline: deadline,
        status: "active",
        created-at: stacks-block-height,
        milestone-count: u0
      }
    )
    
    ;; Initialize project funds tracking
    (map-set project-funds
      { project-id: project-id }
      { available-balance: u0, withdrawn-amount: u0 }
    )
    
    ;; Initialize milestone counter
    (map-set milestone-counters
      { project-id: project-id }
      { counter: u0 }
    )
    
    ;; Update global counter
    (var-set project-counter project-id)
    
    (ok project-id)
  )
)

;; Contribute funds to a heritage preservation project
(define-public (contribute-to-project (project-id uint) (amount uint))
  (let
    (
      (project-data (unwrap! (map-get? funding-projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (current-contribution (default-to u0 (get contribution-amount (map-get? project-contributors { project-id: project-id, contributor: tx-sender }))))
      (user-stats (default-to { total-contributed: u0, projects-supported: u0 } (map-get? user-contributions { user: tx-sender })))
      (project-balance (default-to { available-balance: u0, withdrawn-amount: u0 } (map-get? project-funds { project-id: project-id })))
    )
    ;; Validate contribution
    (asserts! (is-eq (get status project-data) "active") ERR-PROJECT-NOT-ACTIVE)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (< stacks-block-height (get deadline project-data)) ERR-PROJECT-NOT-ACTIVE)
    (asserts! (<= (+ (get current-funding project-data) amount) (* (get funding-goal project-data) MAX-FUNDING-PERCENTAGE)) ERR-INVALID-AMOUNT)
    
    ;; In a real implementation, we would transfer STX here
    ;; For this example, we'll just update the records
    
    ;; Update project contribution record
    (map-set project-contributors
      { project-id: project-id, contributor: tx-sender }
      { contribution-amount: (+ current-contribution amount), contribution-date: stacks-block-height }
    )
    
    ;; Update user contribution stats
    (map-set user-contributions
      { user: tx-sender }
      {
        total-contributed: (+ (get total-contributed user-stats) amount),
        projects-supported: (if (is-eq current-contribution u0) 
                               (+ (get projects-supported user-stats) u1)
                               (get projects-supported user-stats))
      }
    )
    
    ;; Update project funding status
    (map-set funding-projects
      { project-id: project-id }
      (merge project-data { current-funding: (+ (get current-funding project-data) amount) })
    )
    
    ;; Update project balance
    (map-set project-funds
      { project-id: project-id }
      (merge project-balance { available-balance: (+ (get available-balance project-balance) amount) })
    )
    
    ;; Update global funds raised
    (var-set total-funds-raised (+ (var-get total-funds-raised) amount))
    
    (ok amount)
  )
)

;; Add a milestone to a project (project owner only)
(define-public (add-project-milestone
    (project-id uint)
    (description (string-ascii 200))
    (target-amount uint)
  )
  (let
    (
      (project-data (unwrap! (map-get? funding-projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (milestone-counter (default-to u0 (get counter (map-get? milestone-counters { project-id: project-id }))))
      (milestone-id (+ milestone-counter u1))
    )
    ;; Authorization check
    (asserts! (is-eq tx-sender (get project-owner project-data)) ERR-UNAUTHORIZED)
    (asserts! (> target-amount u0) ERR-INVALID-AMOUNT)
    
    ;; Add milestone
    (map-set project-milestones
      { project-id: project-id, milestone-id: milestone-id }
      {
        description: description,
        target-amount: target-amount,
        completed: false,
        completion-date: none,
        evidence: ""
      }
    )
    
    ;; Update counters
    (map-set milestone-counters
      { project-id: project-id }
      { counter: milestone-id }
    )
    
    (map-set funding-projects
      { project-id: project-id }
      (merge project-data { milestone-count: milestone-id })
    )
    
    (ok milestone-id)
  )
)

;; Complete a milestone (project owner only)
(define-public (complete-milestone
    (project-id uint)
    (milestone-id uint)
    (evidence (string-ascii 300))
  )
  (let
    (
      (project-data (unwrap! (map-get? funding-projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (milestone-data (unwrap! (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id }) ERR-PROJECT-NOT-FOUND))
    )
    ;; Authorization and validation
    (asserts! (is-eq tx-sender (get project-owner project-data)) ERR-UNAUTHORIZED)
    (asserts! (not (get completed milestone-data)) ERR-ALREADY-FUNDED)
    
    ;; Update milestone
    (map-set project-milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge milestone-data {
        completed: true,
        completion-date: (some stacks-block-height),
        evidence: evidence
      })
    )
    
    (ok milestone-id)
  )
)

;; Withdraw funds from a project (beneficiary only)
(define-public (withdraw-project-funds (project-id uint) (amount uint))
  (let
    (
      (project-data (unwrap! (map-get? funding-projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (project-balance (unwrap! (map-get? project-funds { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (platform-fee (/ (* amount (var-get platform-fee-percentage)) u100))
      (net-amount (- amount platform-fee))
    )
    ;; Authorization and validation
    (asserts! (is-eq tx-sender (get beneficiary project-data)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (get available-balance project-balance)) ERR-INSUFFICIENT-FUNDS)
    
    ;; In real implementation, transfer STX to beneficiary
    ;; For now, just update records
    
    ;; Update project balance
    (map-set project-funds
      { project-id: project-id }
      {
        available-balance: (- (get available-balance project-balance) amount),
        withdrawn-amount: (+ (get withdrawn-amount project-balance) amount)
      }
    )
    
    (ok net-amount)
  )
)

;; Update project status (admin only)
(define-public (update-project-status (project-id uint) (new-status (string-ascii 20)))
  (let
    (
      (project-data (unwrap! (map-get? funding-projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    )
    ;; Admin authorization
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    ;; Update status
    (map-set funding-projects
      { project-id: project-id }
      (merge project-data { status: new-status })
    )
    
    (ok true)
  )
)

;; Read Only Functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? funding-projects { project-id: project-id })
)

;; Get user's contribution to a project
(define-read-only (get-user-contribution (project-id uint) (user principal))
  (default-to u0 (get contribution-amount (map-get? project-contributors { project-id: project-id, contributor: user })))
)

;; Get user's total contribution stats
(define-read-only (get-user-stats (user principal))
  (default-to { total-contributed: u0, projects-supported: u0 } (map-get? user-contributions { user: user }))
)

;; Get project milestone
(define-read-only (get-milestone (project-id uint) (milestone-id uint))
  (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id })
)

;; Get project funding progress percentage
(define-read-only (get-project-progress (project-id uint))
  (match (map-get? funding-projects { project-id: project-id })
    project-data (ok (/ (* (get current-funding project-data) u100) (get funding-goal project-data)))
    ERR-PROJECT-NOT-FOUND
  )
)

;; Get total projects count
(define-read-only (get-total-projects)
  (var-get project-counter)
)

;; Get total platform funds raised
(define-read-only (get-total-funds-raised)
  (var-get total-funds-raised)
)

;; Get project balance information
(define-read-only (get-project-balance (project-id uint))
  (map-get? project-funds { project-id: project-id })
)

;; Check if project funding goal is met
(define-read-only (is-funding-goal-met (project-id uint))
  (match (map-get? funding-projects { project-id: project-id })
    project-data (>= (get current-funding project-data) (get funding-goal project-data))
    false
  )
)

;; Get platform fee percentage
(define-read-only (get-platform-fee)
  (var-get platform-fee-percentage)
)

;; Private Functions

;; Helper function to calculate remaining time for a project
(define-private (get-remaining-blocks (project-id uint))
  (match (map-get? funding-projects { project-id: project-id })
    project-data (if (> (get deadline project-data) stacks-block-height)
                    (- (get deadline project-data) stacks-block-height)
                    u0)
    u0
  )
)


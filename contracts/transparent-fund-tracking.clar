;; Transparent Fund Tracking Contract
;; Tracks donations from donors to beneficiaries with complete transparency

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-amount (err u101))
(define-constant err-donation-not-found (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-already-disbursed (err u105))
(define-constant err-milestone-not-found (err u106))
(define-constant err-invalid-project (err u107))

;; Data Variables
(define-data-var donation-counter uint u0)
(define-data-var project-counter uint u0)
(define-data-var milestone-counter uint u0)

;; Donation status types
(define-constant status-pending u1)
(define-constant status-allocated u2)
(define-constant status-disbursed u3)
(define-constant status-completed u4)

;; Data Maps

;; Store donation information
(define-map donations
  { donation-id: uint }
  {
    donor: principal,
    amount: uint,
    project-id: uint,
    status: uint,
    use-case: (string-ascii 256),
    timestamp: uint,
    disbursement-tx: (optional (string-ascii 64))
  }
)

;; Store project information
(define-map projects
  { project-id: uint }
  {
    name: (string-ascii 128),
    beneficiary: principal,
    total-allocated: uint,
    total-disbursed: uint,
    total-completed: uint,
    is-active: bool,
    created-at: uint
  }
)

;; Store milestone verification data
(define-map milestones
  { milestone-id: uint }
  {
    project-id: uint,
    description: (string-ascii 256),
    target-amount: uint,
    actual-amount: uint,
    verification-hash: (string-ascii 64),
    gps-coordinates: (string-ascii 64),
    verified: bool,
    verified-at: uint
  }
)

;; Track fund flow from donor to beneficiary
(define-map fund-flow
  { donation-id: uint, flow-step: uint }
  {
    from: principal,
    to: principal,
    amount: uint,
    description: (string-ascii 256),
    timestamp: uint
  }
)

;; Track audit trail
(define-map audit-trail
  { audit-id: uint }
  {
    donation-id: uint,
    action: (string-ascii 64),
    actor: principal,
    details: (string-ascii 256),
    timestamp: uint
  }
)

(define-data-var audit-counter uint u0)

;; Private Functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (increment-donation-counter)
  (let ((current (var-get donation-counter)))
    (var-set donation-counter (+ current u1))
    current
  )
)

(define-private (increment-project-counter)
  (let ((current (var-get project-counter)))
    (var-set project-counter (+ current u1))
    current
  )
)

(define-private (increment-milestone-counter)
  (let ((current (var-get milestone-counter)))
    (var-set milestone-counter (+ current u1))
    current
  )
)

(define-private (increment-audit-counter)
  (let ((current (var-get audit-counter)))
    (var-set audit-counter (+ current u1))
    current
  )
)

;; Public Functions

;; Create a new charitable project
(define-public (create-project (name (string-ascii 128)) (beneficiary principal))
  (let
    (
      (project-id (increment-project-counter))
    )
    (map-set projects
      { project-id: project-id }
      {
        name: name,
        beneficiary: beneficiary,
        total-allocated: u0,
        total-disbursed: u0,
        total-completed: u0,
        is-active: true,
        created-at: stacks-block-height
      }
    )
    (ok project-id)
  )
)

;; Record a new donation
(define-public (record-donation (amount uint) (project-id uint) (use-case (string-ascii 256)))
  (let
    (
      (donation-id (increment-donation-counter))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-invalid-project))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (get is-active project) err-invalid-project)
    
    (map-set donations
      { donation-id: donation-id }
      {
        donor: tx-sender,
        amount: amount,
        project-id: project-id,
        status: status-pending,
        use-case: use-case,
        timestamp: stacks-block-height,
        disbursement-tx: none
      }
    )
    
    ;; Record initial fund flow step
    (map-set fund-flow
      { donation-id: donation-id, flow-step: u0 }
      {
        from: tx-sender,
        to: contract-owner,
        amount: amount,
        description: "Donation received",
        timestamp: stacks-block-height
      }
    )
    
    ;; Create audit trail entry
    (map-set audit-trail
      { audit-id: (increment-audit-counter) }
      {
        donation-id: donation-id,
        action: "DONATION_RECORDED",
        actor: tx-sender,
        details: use-case,
        timestamp: stacks-block-height
      }
    )
    
    (ok donation-id)
  )
)

;; Allocate donation to project
(define-public (allocate-donation (donation-id uint))
  (let
    (
      (donation (unwrap! (map-get? donations { donation-id: donation-id }) err-donation-not-found))
      (project-id (get project-id donation))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-invalid-project))
    )
    (asserts! (is-eq (get status donation) status-pending) err-invalid-status)
    (asserts! (is-contract-owner) err-owner-only)
    
    ;; Update donation status
    (map-set donations
      { donation-id: donation-id }
      (merge donation { status: status-allocated })
    )
    
    ;; Update project total allocated
    (map-set projects
      { project-id: project-id }
      (merge project { total-allocated: (+ (get total-allocated project) (get amount donation)) })
    )
    
    ;; Record fund flow
    (map-set fund-flow
      { donation-id: donation-id, flow-step: u1 }
      {
        from: contract-owner,
        to: (get beneficiary project),
        amount: (get amount donation),
        description: "Funds allocated to project",
        timestamp: stacks-block-height
      }
    )
    
    ;; Create audit trail
    (map-set audit-trail
      { audit-id: (increment-audit-counter) }
      {
        donation-id: donation-id,
        action: "DONATION_ALLOCATED",
        actor: tx-sender,
        details: "Funds allocated to beneficiary",
        timestamp: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Disburse funds to beneficiary
(define-public (disburse-funds (donation-id uint) (tx-hash (string-ascii 64)))
  (let
    (
      (donation (unwrap! (map-get? donations { donation-id: donation-id }) err-donation-not-found))
      (project-id (get project-id donation))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-invalid-project))
    )
    (asserts! (is-eq (get status donation) status-allocated) err-invalid-status)
    (asserts! (is-contract-owner) err-owner-only)
    
    ;; Update donation status and tx hash
    (map-set donations
      { donation-id: donation-id }
      (merge donation { 
        status: status-disbursed,
        disbursement-tx: (some tx-hash)
      })
    )
    
    ;; Update project total disbursed
    (map-set projects
      { project-id: project-id }
      (merge project { total-disbursed: (+ (get total-disbursed project) (get amount donation)) })
    )
    
    ;; Record fund flow
    (map-set fund-flow
      { donation-id: donation-id, flow-step: u2 }
      {
        from: (get beneficiary project),
        to: (get beneficiary project),
        amount: (get amount donation),
        description: "Funds disbursed to beneficiary wallet",
        timestamp: stacks-block-height
      }
    )
    
    ;; Create audit trail
    (map-set audit-trail
      { audit-id: (increment-audit-counter) }
      {
        donation-id: donation-id,
        action: "FUNDS_DISBURSED",
        actor: tx-sender,
        details: tx-hash,
        timestamp: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Create project milestone
(define-public (create-milestone 
  (project-id uint) 
  (description (string-ascii 256)) 
  (target-amount uint))
  (let
    (
      (milestone-id (increment-milestone-counter))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-invalid-project))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set milestones
      { milestone-id: milestone-id }
      {
        project-id: project-id,
        description: description,
        target-amount: target-amount,
        actual-amount: u0,
        verification-hash: "",
        gps-coordinates: "",
        verified: false,
        verified-at: u0
      }
    )
    
    (ok milestone-id)
  )
)

;; Verify milestone completion with GPS and photo verification
(define-public (verify-milestone 
  (milestone-id uint) 
  (actual-amount uint)
  (verification-hash (string-ascii 64))
  (gps-coords (string-ascii 64)))
  (let
    (
      (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) err-milestone-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone {
        actual-amount: actual-amount,
        verification-hash: verification-hash,
        gps-coordinates: gps-coords,
        verified: true,
        verified-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Mark donation as completed
(define-public (complete-donation (donation-id uint))
  (let
    (
      (donation (unwrap! (map-get? donations { donation-id: donation-id }) err-donation-not-found))
      (project-id (get project-id donation))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-invalid-project))
    )
    (asserts! (is-eq (get status donation) status-disbursed) err-invalid-status)
    (asserts! (is-contract-owner) err-owner-only)
    
    ;; Update donation status
    (map-set donations
      { donation-id: donation-id }
      (merge donation { status: status-completed })
    )
    
    ;; Update project completed amount
    (map-set projects
      { project-id: project-id }
      (merge project { total-completed: (+ (get total-completed project) (get amount donation)) })
    )
    
    ;; Create audit trail
    (map-set audit-trail
      { audit-id: (increment-audit-counter) }
      {
        donation-id: donation-id,
        action: "DONATION_COMPLETED",
        actor: tx-sender,
        details: "Impact verified and donation completed",
        timestamp: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-donation (donation-id uint))
  (map-get? donations { donation-id: donation-id })
)

(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones { milestone-id: milestone-id })
)

(define-read-only (get-fund-flow (donation-id uint) (flow-step uint))
  (map-get? fund-flow { donation-id: donation-id, flow-step: flow-step })
)

(define-read-only (get-audit-entry (audit-id uint))
  (map-get? audit-trail { audit-id: audit-id })
)

(define-read-only (get-donation-count)
  (var-get donation-counter)
)

(define-read-only (get-project-count)
  (var-get project-counter)
)


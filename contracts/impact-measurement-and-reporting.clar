;; Impact Measurement and Reporting Contract
;; Quantifies and reports charitable impact with standardized metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-certificate-not-found (err u202))
(define-constant err-invalid-metric (err u203))
(define-constant err-donor-fund-not-found (err u204))
(define-constant err-recurring-donation-not-found (err u205))
(define-constant err-story-not-found (err u206))
(define-constant err-invalid-amount (err u207))

;; Impact Categories
(define-constant category-education u1)
(define-constant category-health u2)
(define-constant category-poverty-reduction u3)
(define-constant category-environment u4)

;; Data Variables
(define-data-var certificate-counter uint u0)
(define-data-var recurring-donation-counter uint u0)
(define-data-var donor-fund-counter uint u0)
(define-data-var story-counter uint u0)

;; Data Maps

;; Store impact metrics
(define-map impact-metrics
  { metric-id: uint }
  {
    category: uint,
    donation-id: uint,
    metric-name: (string-ascii 128),
    baseline-value: uint,
    target-value: uint,
    achieved-value: uint,
    unit: (string-ascii 32),
    verified: bool,
    timestamp: uint
  }
)

;; Store impact certificates
(define-map impact-certificates
  { certificate-id: uint }
  {
    donor: principal,
    donation-id: uint,
    total-impact-score: uint,
    outcomes-achieved: (string-ascii 512),
    certificate-hash: (string-ascii 64),
    issued-at: uint,
    valid: bool
  }
)

;; Store recurring donations
(define-map recurring-donations
  { recurring-id: uint }
  {
    donor: principal,
    project-id: uint,
    amount: uint,
    frequency: uint,
    last-payment: uint,
    next-payment: uint,
    impact-threshold: uint,
    is-active: bool,
    total-paid: uint
  }
)

;; Store donor-advised funds
(define-map donor-advised-funds
  { fund-id: uint }
  {
    donor: principal,
    total-balance: uint,
    allocated-amount: uint,
    beneficiary-criteria: (string-ascii 256),
    min-impact-score: uint,
    is-active: bool,
    created-at: uint
  }
)

;; Store beneficiary stories
(define-map beneficiary-stories
  { story-id: uint }
  {
    beneficiary: principal,
    donor: principal,
    project-id: uint,
    story-text: (string-ascii 512),
    media-hash: (string-ascii 64),
    verified: bool,
    posted-at: uint
  }
)

(define-data-var metric-counter uint u0)

;; Private Functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (increment-metric-counter)
  (let ((current (var-get metric-counter)))
    (var-set metric-counter (+ current u1))
    current
  )
)

(define-private (increment-certificate-counter)
  (let ((current (var-get certificate-counter)))
    (var-set certificate-counter (+ current u1))
    current
  )
)

(define-private (increment-recurring-counter)
  (let ((current (var-get recurring-donation-counter)))
    (var-set recurring-donation-counter (+ current u1))
    current
  )
)

(define-private (increment-fund-counter)
  (let ((current (var-get donor-fund-counter)))
    (var-set donor-fund-counter (+ current u1))
    current
  )
)

(define-private (increment-story-counter)
  (let ((current (var-get story-counter)))
    (var-set story-counter (+ current u1))
    current
  )
)

(define-private (calculate-impact-score (achieved uint) (target uint))
  (if (is-eq target u0)
    u0
    (/ (* achieved u100) target)
  )
)

;; Public Functions

;; Record impact metric for a donation
(define-public (record-impact-metric
  (category uint)
  (donation-id uint)
  (metric-name (string-ascii 128))
  (baseline-value uint)
  (target-value uint)
  (unit (string-ascii 32)))
  (let
    (
      (metric-id (increment-metric-counter))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= category category-environment) err-invalid-metric)
    
    (map-set impact-metrics
      { metric-id: metric-id }
      {
        category: category,
        donation-id: donation-id,
        metric-name: metric-name,
        baseline-value: baseline-value,
        target-value: target-value,
        achieved-value: u0,
        unit: unit,
        verified: false,
        timestamp: stacks-block-height
      }
    )
    
    (ok metric-id)
  )
)

;; Update achieved impact value
(define-public (update-impact-achievement (metric-id uint) (achieved-value uint))
  (let
    (
      (metric (unwrap! (map-get? impact-metrics { metric-id: metric-id }) err-invalid-metric))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set impact-metrics
      { metric-id: metric-id }
      (merge metric {
        achieved-value: achieved-value,
        verified: true
      })
    )
    
    (ok true)
  )
)

;; Issue impact certificate to donor
(define-public (issue-impact-certificate
  (donor principal)
  (donation-id uint)
  (total-impact-score uint)
  (outcomes-achieved (string-ascii 512))
  (certificate-hash (string-ascii 64)))
  (let
    (
      (certificate-id (increment-certificate-counter))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set impact-certificates
      { certificate-id: certificate-id }
      {
        donor: donor,
        donation-id: donation-id,
        total-impact-score: total-impact-score,
        outcomes-achieved: outcomes-achieved,
        certificate-hash: certificate-hash,
        issued-at: stacks-block-height,
        valid: true
      }
    )
    
    (ok certificate-id)
  )
)

;; Setup recurring donation
(define-public (create-recurring-donation
  (project-id uint)
  (amount uint)
  (frequency uint)
  (impact-threshold uint))
  (let
    (
      (recurring-id (increment-recurring-counter))
    )
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set recurring-donations
      { recurring-id: recurring-id }
      {
        donor: tx-sender,
        project-id: project-id,
        amount: amount,
        frequency: frequency,
        last-payment: stacks-block-height,
        next-payment: (+ stacks-block-height frequency),
        impact-threshold: impact-threshold,
        is-active: true,
        total-paid: u0
      }
    )
    
    (ok recurring-id)
  )
)

;; Process recurring payment based on impact results
(define-public (process-recurring-payment (recurring-id uint) (impact-score uint))
  (let
    (
      (recurring (unwrap! (map-get? recurring-donations { recurring-id: recurring-id }) err-recurring-donation-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (get is-active recurring) err-unauthorized)
    (asserts! (>= impact-score (get impact-threshold recurring)) err-invalid-metric)
    
    (map-set recurring-donations
      { recurring-id: recurring-id }
      (merge recurring {
        last-payment: stacks-block-height,
        next-payment: (+ stacks-block-height (get frequency recurring)),
        total-paid: (+ (get total-paid recurring) (get amount recurring))
      })
    )
    
    (ok true)
  )
)

;; Cancel recurring donation
(define-public (cancel-recurring-donation (recurring-id uint))
  (let
    (
      (recurring (unwrap! (map-get? recurring-donations { recurring-id: recurring-id }) err-recurring-donation-not-found))
    )
    (asserts! (is-eq tx-sender (get donor recurring)) err-unauthorized)
    
    (map-set recurring-donations
      { recurring-id: recurring-id }
      (merge recurring { is-active: false })
    )
    
    (ok true)
  )
)

;; Create donor-advised fund
(define-public (create-donor-advised-fund
  (initial-balance uint)
  (beneficiary-criteria (string-ascii 256))
  (min-impact-score uint))
  (let
    (
      (fund-id (increment-fund-counter))
    )
    (asserts! (> initial-balance u0) err-invalid-amount)
    
    (map-set donor-advised-funds
      { fund-id: fund-id }
      {
        donor: tx-sender,
        total-balance: initial-balance,
        allocated-amount: u0,
        beneficiary-criteria: beneficiary-criteria,
        min-impact-score: min-impact-score,
        is-active: true,
        created-at: stacks-block-height
      }
    )
    
    (ok fund-id)
  )
)

;; Allocate funds from donor-advised fund
(define-public (allocate-from-donor-fund (fund-id uint) (amount uint) (project-id uint))
  (let
    (
      (fund (unwrap! (map-get? donor-advised-funds { fund-id: fund-id }) err-donor-fund-not-found))
    )
    (asserts! (is-eq tx-sender (get donor fund)) err-unauthorized)
    (asserts! (get is-active fund) err-unauthorized)
    (asserts! (<= (+ (get allocated-amount fund) amount) (get total-balance fund)) err-invalid-amount)
    
    (map-set donor-advised-funds
      { fund-id: fund-id }
      (merge fund {
        allocated-amount: (+ (get allocated-amount fund) amount)
      })
    )
    
    (ok true)
  )
)

;; Post beneficiary story
(define-public (post-beneficiary-story
  (donor principal)
  (project-id uint)
  (story-text (string-ascii 512))
  (media-hash (string-ascii 64)))
  (let
    (
      (story-id (increment-story-counter))
    )
    (map-set beneficiary-stories
      { story-id: story-id }
      {
        beneficiary: tx-sender,
        donor: donor,
        project-id: project-id,
        story-text: story-text,
        media-hash: media-hash,
        verified: false,
        posted-at: stacks-block-height
      }
    )
    
    (ok story-id)
  )
)

;; Verify beneficiary story
(define-public (verify-story (story-id uint))
  (let
    (
      (story (unwrap! (map-get? beneficiary-stories { story-id: story-id }) err-story-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set beneficiary-stories
      { story-id: story-id }
      (merge story { verified: true })
    )
    
    (ok true)
  )
)

;; Revoke impact certificate
(define-public (revoke-certificate (certificate-id uint))
  (let
    (
      (certificate (unwrap! (map-get? impact-certificates { certificate-id: certificate-id }) err-certificate-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set impact-certificates
      { certificate-id: certificate-id }
      (merge certificate { valid: false })
    )
    
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-impact-metric (metric-id uint))
  (map-get? impact-metrics { metric-id: metric-id })
)

(define-read-only (get-impact-certificate (certificate-id uint))
  (map-get? impact-certificates { certificate-id: certificate-id })
)

(define-read-only (get-recurring-donation (recurring-id uint))
  (map-get? recurring-donations { recurring-id: recurring-id })
)

(define-read-only (get-donor-fund (fund-id uint))
  (map-get? donor-advised-funds { fund-id: fund-id })
)

(define-read-only (get-beneficiary-story (story-id uint))
  (map-get? beneficiary-stories { story-id: story-id })
)

(define-read-only (get-certificate-count)
  (var-get certificate-counter)
)

(define-read-only (get-recurring-count)
  (var-get recurring-donation-counter)
)

(define-read-only (get-donor-fund-count)
  (var-get donor-fund-counter)
)

(define-read-only (get-story-count)
  (var-get story-counter)
)


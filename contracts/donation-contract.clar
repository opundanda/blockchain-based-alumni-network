;; title: donation-contract
;; version: 1.0.0
;; summary: Smart contract to manage donations and fund allocation transparently
;; description: Handles donation processing, fund allocation, withdrawal management, and transparent tracking

;; Error codes
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-insufficient-funds (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-amount (err u204))
(define-constant err-invalid-purpose (err u205))
(define-constant err-transfer-failed (err u206))
(define-constant err-already-allocated (err u207))
(define-constant err-owner-already-set (err u208))

;; Donation purposes
(define-constant purpose-scholarship "scholarship")
(define-constant purpose-research "research")
(define-constant purpose-infrastructure "infrastructure")
(define-constant purpose-general "general")

;; Data Variables
(define-data-var owner (optional principal) none)
(define-data-var total-donations uint u0)
(define-data-var total-donated-amount uint u0)
(define-data-var donation-counter uint u0)

;; Data Maps
(define-map donations
  { donation-id: uint }
  {
    donor: principal,
    amount: uint,
    purpose: (string-ascii 50),
    message: (string-ascii 200),
    timestamp: uint,
    allocated: bool,
    allocation-id: uint
  }
)

(define-map donor-donation-count
  { donor: principal }
  { count: uint, total-amount: uint }
)

(define-map fund-allocations
  { allocation-id: uint }
  {
    purpose: (string-ascii 50),
    amount: uint,
    recipient: principal,
    description: (string-ascii 200),
    timestamp: uint,
    withdrawn: bool,
    authorized-by: principal
  }
)

(define-map allocation-counter
  { key: (string-ascii 10) }
  { count: uint }
)

(define-map purpose-balances
  { purpose: (string-ascii 50) }
  { balance: uint }
)

(define-map authorized-allocators
  { allocator: principal }
  { authorized: bool }
)

;; Private Helpers
(define-private (is-contract-owner)
  (match (var-get owner)
    owner-p (is-eq tx-sender owner-p)
    false
  )
)

(define-private (is-authorized-allocator (allocator principal))
  (default-to false (get authorized (map-get? authorized-allocators { allocator: allocator })))
)

;; Public Functions

;; One-time owner setup
(define-public (set-owner (new-owner principal))
  (begin
    (asserts! (is-none (var-get owner)) err-owner-already-set)
    (var-set owner (some new-owner))
    (ok true)
  )
)

;; Make a donation
(define-public (make-donation (amount uint) (purpose (string-ascii 50)) (message (string-ascii 200)))
  (let
    (
      (donor tx-sender)
      (new-donation-id (+ (var-get donation-counter) u1))
      (donor-stats (default-to { count: u0, total-amount: u0 } (map-get? donor-donation-count { donor: donor })))
      (purpose-balance (default-to { balance: u0 } (map-get? purpose-balances { purpose: purpose })))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> (len purpose) u0) err-invalid-purpose)
    
    ;; Transfer STX to contract
    (unwrap! (stx-transfer? amount tx-sender (as-contract tx-sender)) err-transfer-failed)
    
    ;; Record donation
    (map-set donations
      { donation-id: new-donation-id }
      {
        donor: donor,
        amount: amount,
        purpose: purpose,
        message: message,
        timestamp: new-donation-id,
        allocated: false,
        allocation-id: u0
      }
    )
    
    ;; Update donor stats
    (map-set donor-donation-count
      { donor: donor }
      {
        count: (+ (get count donor-stats) u1),
        total-amount: (+ (get total-amount donor-stats) amount)
      }
    )
    
    ;; Update purpose balance
    (map-set purpose-balances
      { purpose: purpose }
      { balance: (+ (get balance purpose-balance) amount) }
    )
    
    ;; Update totals
    (var-set donation-counter new-donation-id)
    (var-set total-donations (+ (var-get total-donations) u1))
    (var-set total-donated-amount (+ (var-get total-donated-amount) amount))
    
    (ok new-donation-id)
  )
)

;; Allocate funds to a specific purpose
(define-public (allocate-funds 
    (donation-id uint) 
    (recipient principal) 
    (description (string-ascii 200)))
  (let
    (
      (donation-data (unwrap! (map-get? donations { donation-id: donation-id }) err-not-found))
      (allocation-count-data (default-to { count: u0 } (map-get? allocation-counter { key: "counter" })))
      (new-allocation-id (+ (get count allocation-count-data) u1))
      (purpose (get purpose donation-data))
      (amount (get amount donation-data))
      (purpose-balance (unwrap! (map-get? purpose-balances { purpose: purpose }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-authorized-allocator tx-sender)) err-unauthorized)
    (asserts! (not (get allocated donation-data)) err-already-allocated)
    (asserts! (>= (get balance purpose-balance) amount) err-insufficient-funds)
    
    ;; Create allocation record
    (map-set fund-allocations
      { allocation-id: new-allocation-id }
      {
        purpose: purpose,
        amount: amount,
        recipient: recipient,
        description: description,
        timestamp: new-allocation-id,
        withdrawn: false,
        authorized-by: tx-sender
      }
    )
    
    ;; Mark donation as allocated
    (map-set donations
      { donation-id: donation-id }
      (merge donation-data { allocated: true, allocation-id: new-allocation-id })
    )
    
    ;; Update purpose balance
    (map-set purpose-balances
      { purpose: purpose }
      { balance: (- (get balance purpose-balance) amount) }
    )
    
    ;; Update allocation counter
    (map-set allocation-counter
      { key: "counter" }
      { count: new-allocation-id }
    )
    
    (ok new-allocation-id)
  )
)

;; Withdraw allocated funds
(define-public (withdraw-allocation (allocation-id uint))
  (let
    (
      (allocation-data (unwrap! (map-get? fund-allocations { allocation-id: allocation-id }) err-not-found))
      (recipient (get recipient allocation-data))
      (amount (get amount allocation-data))
    )
    (asserts! (is-eq tx-sender recipient) err-unauthorized)
    (asserts! (not (get withdrawn allocation-data)) err-already-allocated)
    
    ;; Transfer funds to recipient
    (unwrap! (as-contract (stx-transfer? amount tx-sender recipient)) err-transfer-failed)
    
    ;; Mark as withdrawn
    (map-set fund-allocations
      { allocation-id: allocation-id }
      (merge allocation-data { withdrawn: true })
    )
    
    (ok true)
  )
)

;; Add authorized allocator
(define-public (add-allocator (allocator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-allocators
      { allocator: allocator }
      { authorized: true }
    )
    (ok true)
  )
)

;; Remove authorized allocator
(define-public (remove-allocator (allocator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-allocators
      { allocator: allocator }
      { authorized: false }
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-donation (donation-id uint))
  (ok (map-get? donations { donation-id: donation-id }))
)

(define-read-only (get-donor-stats (donor principal))
  (ok (map-get? donor-donation-count { donor: donor }))
)

(define-read-only (get-allocation (allocation-id uint))
  (ok (map-get? fund-allocations { allocation-id: allocation-id }))
)

(define-read-only (get-purpose-balance (purpose (string-ascii 50)))
  (ok (default-to { balance: u0 } (map-get? purpose-balances { purpose: purpose })))
)

(define-read-only (get-total-donations)
  (ok (var-get total-donations))
)

(define-read-only (get-total-donated-amount)
  (ok (var-get total-donated-amount))
)

(define-read-only (get-contract-balance)
  (ok (stx-get-balance (as-contract tx-sender)))
)

(define-read-only (is-allocator (allocator principal))
  (ok (is-authorized-allocator allocator))
)

(define-read-only (get-donation-count)
  (ok (var-get donation-counter))
)


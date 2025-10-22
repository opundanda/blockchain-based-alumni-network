;; title: alumni-registry
;; version: 1.0.0
;; summary: Smart contract to register verified alumni and their contributions
;; description: Manages alumni registration, verification, profile updates, and contribution tracking

;; Error codes
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-not-verified (err u105))
(define-constant err-owner-already-set (err u106))

;; Data Variables
(define-data-var owner (optional principal) none)
(define-data-var total-alumni uint u0)
(define-data-var total-contributions uint u0)

;; Data Maps
(define-map alumni
  { alumni-id: principal }
  {
    name: (string-ascii 100),
    graduation-year: uint,
    degree: (string-ascii 50),
    verified: bool,
    registration-seq: uint,
    reputation-score: uint,
    active: bool
  }
)

(define-map alumni-contributions
  { alumni-id: principal, contribution-id: uint }
  {
    contribution-type: (string-ascii 50),
    description: (string-ascii 200),
    value: uint,
    seq: uint,
    verified: bool
  }
)

(define-map alumni-contribution-count
  { alumni-id: principal }
  { count: uint }
)

(define-map verifiers
  { verifier: principal }
  { authorized: bool }
)

;; Authorization Helpers
(define-private (is-contract-owner)
  (match (var-get owner)
    owner-p (is-eq tx-sender owner-p)
    false
  )
)

(define-private (is-authorized-verifier (verifier principal))
  (default-to false (get authorized (map-get? verifiers { verifier: verifier })))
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

;; Register a new alumni member
(define-public (register-alumni (name (string-ascii 100)) (graduation-year uint) (degree (string-ascii 50)))
  (let
    (
      (alumni-id tx-sender)
    )
    (asserts! (is-none (map-get? alumni { alumni-id: alumni-id })) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-data)
    (asserts! (> graduation-year u1900) err-invalid-data)
    (asserts! (> (len degree) u0) err-invalid-data)
    
    (map-set alumni
      { alumni-id: alumni-id }
      {
        name: name,
        graduation-year: graduation-year,
        degree: degree,
        verified: false,
        registration-seq: (+ (var-get total-alumni) u1),
        reputation-score: u0,
        active: true
      }
    )
    
    (map-set alumni-contribution-count
      { alumni-id: alumni-id }
      { count: u0 }
    )
    
    (var-set total-alumni (+ (var-get total-alumni) u1))
    (ok true)
  )
)

;; Update alumni profile
(define-public (update-profile (name (string-ascii 100)) (degree (string-ascii 50)))
  (let
    (
      (alumni-id tx-sender)
      (alumni-data (unwrap! (map-get? alumni { alumni-id: alumni-id }) err-not-found))
    )
    (asserts! (> (len name) u0) err-invalid-data)
    (asserts! (> (len degree) u0) err-invalid-data)
    
    (map-set alumni
      { alumni-id: alumni-id }
      (merge alumni-data { name: name, degree: degree })
    )
    (ok true)
  )
)

;; Verify an alumni member (only authorized verifiers)
(define-public (verify-alumni (alumni-id principal))
  (let
    (
      (alumni-data (unwrap! (map-get? alumni { alumni-id: alumni-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-authorized-verifier tx-sender)) err-unauthorized)
    
    (map-set alumni
      { alumni-id: alumni-id }
      (merge alumni-data { verified: true })
    )
    (ok true)
  )
)

;; Add a contribution record
(define-public (add-contribution 
    (contribution-type (string-ascii 50)) 
    (description (string-ascii 200)) 
    (value uint))
  (let
    (
      (alumni-id tx-sender)
      (alumni-data (unwrap! (map-get? alumni { alumni-id: alumni-id }) err-not-found))
      (contribution-count-data (unwrap! (map-get? alumni-contribution-count { alumni-id: alumni-id }) err-not-found))
      (new-contribution-id (+ (get count contribution-count-data) u1))
    )
    (asserts! (get verified alumni-data) err-not-verified)
    (asserts! (> (len contribution-type) u0) err-invalid-data)
    (asserts! (> (len description) u0) err-invalid-data)
    
    (map-set alumni-contributions
      { alumni-id: alumni-id, contribution-id: new-contribution-id }
      {
        contribution-type: contribution-type,
        description: description,
        value: value,
        seq: new-contribution-id,
        verified: false
      }
    )
    
    (map-set alumni-contribution-count
      { alumni-id: alumni-id }
      { count: new-contribution-id }
    )
    
    (var-set total-contributions (+ (var-get total-contributions) u1))
    (ok new-contribution-id)
  )
)

;; Verify a contribution and update reputation
(define-public (verify-contribution (alumni-id principal) (contribution-id uint) (reputation-points uint))
  (let
    (
      (contribution-data (unwrap! (map-get? alumni-contributions { alumni-id: alumni-id, contribution-id: contribution-id }) err-not-found))
      (alumni-data (unwrap! (map-get? alumni { alumni-id: alumni-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-authorized-verifier tx-sender)) err-unauthorized)
    
    (map-set alumni-contributions
      { alumni-id: alumni-id, contribution-id: contribution-id }
      (merge contribution-data { verified: true })
    )
    
    (map-set alumni
      { alumni-id: alumni-id }
      (merge alumni-data { reputation-score: (+ (get reputation-score alumni-data) reputation-points) })
    )
    (ok true)
  )
)

;; Add authorized verifier (only contract owner)
(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set verifiers
      { verifier: verifier }
      { authorized: true }
    )
    (ok true)
  )
)

;; Remove authorized verifier (only contract owner)
(define-public (remove-verifier (verifier principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set verifiers
      { verifier: verifier }
      { authorized: false }
    )
    (ok true)
  )
)

;; Deactivate alumni account
(define-public (deactivate-account)
  (let
    (
      (alumni-id tx-sender)
      (alumni-data (unwrap! (map-get? alumni { alumni-id: alumni-id }) err-not-found))
    )
    (map-set alumni
      { alumni-id: alumni-id }
      (merge alumni-data { active: false })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-alumni-info (alumni-id principal))
  (ok (map-get? alumni { alumni-id: alumni-id }))
)

(define-read-only (get-contribution (alumni-id principal) (contribution-id uint))
  (ok (map-get? alumni-contributions { alumni-id: alumni-id, contribution-id: contribution-id }))
)

(define-read-only (get-contribution-count (alumni-id principal))
  (ok (map-get? alumni-contribution-count { alumni-id: alumni-id }))
)

(define-read-only (is-verified (alumni-id principal))
  (ok (default-to false (get verified (map-get? alumni { alumni-id: alumni-id }))))
)

(define-read-only (get-reputation (alumni-id principal))
  (ok (default-to u0 (get reputation-score (map-get? alumni { alumni-id: alumni-id }))))
)

(define-read-only (get-total-alumni)
  (ok (var-get total-alumni))
)

(define-read-only (get-total-contributions)
  (ok (var-get total-contributions))
)

(define-read-only (is-verifier (verifier principal))
  (ok (is-authorized-verifier verifier))
)


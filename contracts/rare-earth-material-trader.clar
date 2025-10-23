;; title: rare-earth-material-trader
;; version: 1.0.0
;; summary: Tracks rare earth materials from mine to buyer with compliance verification
;; description: A comprehensive smart contract for managing rare earth material trading,
;; provenance tracking, compliance verification, and quality assurance in the supply chain.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-conflict-zone (err u105))
(define-constant err-insufficient-quality (err u106))
(define-constant err-expired-certification (err u107))
(define-constant err-invalid-price (err u108))
(define-constant err-trade-not-active (err u109))
(define-constant err-already-completed (err u110))

;; Material status constants
(define-constant status-registered u1)
(define-constant status-in-transit u2)
(define-constant status-quality-check u3)
(define-constant status-available u4)
(define-constant status-in-trade u5)
(define-constant status-sold u6)

;; Data Variables
(define-data-var material-nonce uint u0)
(define-data-var trade-nonce uint u0)
(define-data-var compliance-verifier principal contract-owner)

;; Data Maps

;; Material registry tracking provenance and status
(define-map materials
  { material-id: uint }
  {
    owner: principal,
    origin-mine: (string-ascii 100),
    material-type: (string-ascii 50),
    quantity: uint,
    quality-score: uint,
    status: uint,
    registered-at: uint,
    last-updated: uint,
    is-conflict-free: bool
  }
)

;; Compliance certifications for materials
(define-map certifications
  { material-id: uint, cert-type: (string-ascii 50) }
  {
    issuer: principal,
    issued-at: uint,
    expires-at: uint,
    verified: bool,
    cert-hash: (buff 32)
  }
)

;; Quality check records
(define-map quality-checks
  { material-id: uint, check-id: uint }
  {
    inspector: principal,
    purity-level: uint,
    grade: (string-ascii 20),
    passed: bool,
    checked-at: uint,
    notes: (string-ascii 200)
  }
)

;; Active trades
(define-map trades
  { trade-id: uint }
  {
    material-id: uint,
    seller: principal,
    buyer: principal,
    price: uint,
    status: uint,
    created-at: uint,
    completed-at: (optional uint)
  }
)

;; Provenance tracking - records each step in the supply chain
(define-map provenance-chain
  { material-id: uint, step: uint }
  {
    location: (string-ascii 100),
    handler: principal,
    timestamp: uint,
    action: (string-ascii 50),
    verified: bool
  }
)

;; Material check counter
(define-map material-check-count
  { material-id: uint }
  { count: uint }
)

;; Provenance step counter
(define-map material-provenance-count
  { material-id: uint }
  { count: uint }
)

;; Conflict zone registry
(define-map conflict-zones
  { region: (string-ascii 100) }
  { flagged: bool, flagged-at: uint }
)

;; Public Functions

;; Register a new rare earth material
(define-public (register-material
    (origin-mine (string-ascii 100))
    (material-type (string-ascii 50))
    (quantity uint)
    (is-conflict-free bool))
  (let
    (
      (material-id (+ (var-get material-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! is-conflict-free err-conflict-zone)
    (asserts! (> quantity u0) err-invalid-status)
    
    (map-set materials
      { material-id: material-id }
      {
        owner: tx-sender,
        origin-mine: origin-mine,
        material-type: material-type,
        quantity: quantity,
        quality-score: u0,
        status: status-registered,
        registered-at: current-block,
        last-updated: current-block,
        is-conflict-free: is-conflict-free
      }
    )
    
    ;; Initialize counters
    (map-set material-check-count { material-id: material-id } { count: u0 })
    (map-set material-provenance-count { material-id: material-id } { count: u0 })
    
    (var-set material-nonce material-id)
    (ok material-id)
  )
)

;; Add compliance certification to a material
(define-public (add-certification
    (material-id uint)
    (cert-type (string-ascii 50))
    (expires-at uint)
    (cert-hash (buff 32)))
  (let
    (
      (material (unwrap! (map-get? materials { material-id: material-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (var-get compliance-verifier)) err-unauthorized)
    (asserts! (> expires-at current-block) err-invalid-status)
    
    (map-set certifications
      { material-id: material-id, cert-type: cert-type }
      {
        issuer: tx-sender,
        issued-at: current-block,
        expires-at: expires-at,
        verified: true,
        cert-hash: cert-hash
      }
    )
    (ok true)
  )
)

;; Record quality check for a material
(define-public (record-quality-check
    (material-id uint)
    (purity-level uint)
    (grade (string-ascii 20))
    (passed bool)
    (notes (string-ascii 200)))
  (let
    (
      (material (unwrap! (map-get? materials { material-id: material-id }) err-not-found))
      (check-counter (default-to { count: u0 } (map-get? material-check-count { material-id: material-id })))
      (check-id (+ (get count check-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get owner material)) err-unauthorized)
    (asserts! (<= purity-level u100) err-invalid-status)
    
    (map-set quality-checks
      { material-id: material-id, check-id: check-id }
      {
        inspector: tx-sender,
        purity-level: purity-level,
        grade: grade,
        passed: passed,
        checked-at: current-block,
        notes: notes
      }
    )
    
    (map-set material-check-count
      { material-id: material-id }
      { count: check-id }
    )
    
    ;; Update material status and quality score
    (map-set materials
      { material-id: material-id }
      (merge material {
        quality-score: purity-level,
        status: (if passed status-available status-quality-check),
        last-updated: current-block
      })
    )
    (ok check-id)
  )
)

;; Add provenance step to material tracking
(define-public (add-provenance-step
    (material-id uint)
    (location (string-ascii 100))
    (action (string-ascii 50)))
  (let
    (
      (material (unwrap! (map-get? materials { material-id: material-id }) err-not-found))
      (prov-counter (default-to { count: u0 } (map-get? material-provenance-count { material-id: material-id })))
      (step (+ (get count prov-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get owner material)) err-unauthorized)
    
    (map-set provenance-chain
      { material-id: material-id, step: step }
      {
        location: location,
        handler: tx-sender,
        timestamp: current-block,
        action: action,
        verified: true
      }
    )
    
    (map-set material-provenance-count
      { material-id: material-id }
      { count: step }
    )
    
    (ok step)
  )
)

;; Create a trade offer
(define-public (create-trade
    (material-id uint)
    (buyer principal)
    (price uint))
  (let
    (
      (material (unwrap! (map-get? materials { material-id: material-id }) err-not-found))
      (trade-id (+ (var-get trade-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get owner material)) err-unauthorized)
    (asserts! (is-eq (get status material) status-available) err-invalid-status)
    (asserts! (> price u0) err-invalid-price)
    (asserts! (get is-conflict-free material) err-conflict-zone)
    
    (map-set trades
      { trade-id: trade-id }
      {
        material-id: material-id,
        seller: tx-sender,
        buyer: buyer,
        price: price,
        status: status-in-trade,
        created-at: current-block,
        completed-at: none
      }
    )
    
    ;; Update material status
    (map-set materials
      { material-id: material-id }
      (merge material {
        status: status-in-trade,
        last-updated: current-block
      })
    )
    
    (var-set trade-nonce trade-id)
    (ok trade-id)
  )
)

;; Complete a trade
(define-public (complete-trade (trade-id uint))
  (let
    (
      (trade (unwrap! (map-get? trades { trade-id: trade-id }) err-not-found))
      (material-id (get material-id trade))
      (material (unwrap! (map-get? materials { material-id: material-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get buyer trade)) err-unauthorized)
    (asserts! (is-eq (get status trade) status-in-trade) err-trade-not-active)
    
    ;; Update trade status
    (map-set trades
      { trade-id: trade-id }
      (merge trade {
        status: status-sold,
        completed-at: (some current-block)
      })
    )
    
    ;; Transfer ownership
    (map-set materials
      { material-id: material-id }
      (merge material {
        owner: (get buyer trade),
        status: status-sold,
        last-updated: current-block
      })
    )
    
    (ok true)
  )
)

;; Flag a region as conflict zone
(define-public (flag-conflict-zone (region (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set conflict-zones
      { region: region }
      { flagged: true, flagged-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Update compliance verifier
(define-public (set-compliance-verifier (new-verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set compliance-verifier new-verifier)
    (ok true)
  )
)

;; Read-Only Functions

;; Get material details
(define-read-only (get-material (material-id uint))
  (ok (unwrap! (map-get? materials { material-id: material-id }) err-not-found))
)

;; Get certification details
(define-read-only (get-certification (material-id uint) (cert-type (string-ascii 50)))
  (ok (unwrap! (map-get? certifications { material-id: material-id, cert-type: cert-type }) err-not-found))
)

;; Get quality check details
(define-read-only (get-quality-check (material-id uint) (check-id uint))
  (ok (unwrap! (map-get? quality-checks { material-id: material-id, check-id: check-id }) err-not-found))
)

;; Get trade details
(define-read-only (get-trade (trade-id uint))
  (ok (unwrap! (map-get? trades { trade-id: trade-id }) err-not-found))
)

;; Get provenance step
(define-read-only (get-provenance-step (material-id uint) (step uint))
  (ok (unwrap! (map-get? provenance-chain { material-id: material-id, step: step }) err-not-found))
)

;; Check if region is conflict zone
(define-read-only (is-conflict-zone (region (string-ascii 100)))
  (ok (default-to { flagged: false, flagged-at: u0 } (map-get? conflict-zones { region: region })))
)

;; Get material check count
(define-read-only (get-check-count (material-id uint))
  (ok (get count (default-to { count: u0 } (map-get? material-check-count { material-id: material-id }))))
)

;; Get provenance count
(define-read-only (get-provenance-count (material-id uint))
  (ok (get count (default-to { count: u0 } (map-get? material-provenance-count { material-id: material-id }))))
)

;; Get current material nonce
(define-read-only (get-material-nonce)
  (ok (var-get material-nonce))
)

;; Get current trade nonce
(define-read-only (get-trade-nonce)
  (ok (var-get trade-nonce))
)


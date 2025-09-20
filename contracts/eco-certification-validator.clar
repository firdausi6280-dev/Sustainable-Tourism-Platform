;; title: eco-certification-validator
;; version: 1.0.0
;; summary: Verification of sustainable accommodation and activity certifications
;; description: Smart contract for managing and validating eco-certifications in tourism industry

;; traits
;;

;; token definitions
;;

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-input (err u201))
(define-constant err-not-found (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-certification-expired (err u204))
(define-constant err-certification-revoked (err u205))

;; Certification types
(define-constant cert-green-key "GREEN_KEY")
(define-constant cert-earthcheck "EARTHCHECK")
(define-constant cert-leed "LEED")
(define-constant cert-rainforest "RAINFOREST_ALLIANCE")
(define-constant cert-fair-trade "FAIR_TRADE")
(define-constant cert-travelife "TRAVELIFE")

;; Status types
(define-constant status-active "active")
(define-constant status-expired "expired")
(define-constant status-revoked "revoked")
(define-constant status-pending "pending")

;; data vars
(define-data-var next-certification-id uint u1)
(define-data-var next-provider-id uint u1)
(define-data-var contract-admin principal tx-sender)
(define-data-var validation-fee uint u100)

;; data maps
(define-map certifications
  uint
  {
    provider-id: uint,
    certification-type: (string-ascii 30),
    certification-level: (string-ascii 20),
    issuing-authority: (string-ascii 50),
    issue-date: uint,
    expiry-date: uint,
    status: (string-ascii 10),
    verification-score: uint,
    last-verified: uint
  }
)

(define-map providers
  uint
  {
    owner: principal,
    name: (string-ascii 100),
    provider-type: (string-ascii 20), ;; hotel, restaurant, activity, transport
    location: (string-ascii 100),
    contact-info: (string-ascii 200),
    registration-date: uint,
    verification-status: (string-ascii 15),
    total-certifications: uint
  }
)

(define-map certification-authorities
  (string-ascii 50)
  {
    name: (string-ascii 100),
    verification-standards: (string-ascii 500),
    accreditation-status: (string-ascii 15),
    contact-info: (string-ascii 200),
    registration-date: uint
  }
)

(define-map provider-certifications
  { provider-id: uint, certification-type: (string-ascii 30) }
  uint ;; certification-id
)

(define-map certification-history
  { certification-id: uint, version: uint }
  {
    previous-status: (string-ascii 10),
    new-status: (string-ascii 10),
    change-reason: (string-ascii 200),
    changed-by: principal,
    timestamp: uint
  }
)

;; public functions

;; Register a new service provider
(define-public (register-provider
    (name (string-ascii 100))
    (provider-type (string-ascii 20))
    (location (string-ascii 100))
    (contact-info (string-ascii 200))
  )
  (let (
    (provider-id (var-get next-provider-id))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> (len provider-type) u0) err-invalid-input)
    (asserts! (> (len location) u0) err-invalid-input)
    
    (map-set providers provider-id {
      owner: tx-sender,
      name: name,
      provider-type: provider-type,
      location: location,
      contact-info: contact-info,
      registration-date: current-time,
      verification-status: status-pending,
      total-certifications: u0
    })
    
    (var-set next-provider-id (+ provider-id u1))
    (ok provider-id)
  )
)

;; Add a new certification for a provider
(define-public (add-certification
    (provider-id uint)
    (certification-type (string-ascii 30))
    (certification-level (string-ascii 20))
    (issuing-authority (string-ascii 50))
    (issue-date uint)
    (expiry-date uint)
  )
  (let (
    (certification-id (var-get next-certification-id))
    (provider (unwrap! (map-get? providers provider-id) err-not-found))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    (asserts! (is-eq tx-sender (get owner provider)) err-owner-only)
    (asserts! (> expiry-date issue-date) err-invalid-input)
    (asserts! (> expiry-date current-time) err-invalid-input)
    (asserts! (> (len certification-type) u0) err-invalid-input)
    (asserts! (> (len issuing-authority) u0) err-invalid-input)
    
    ;; Check if certification already exists for this provider and type
    (asserts! (is-none (map-get? provider-certifications 
      { provider-id: provider-id, certification-type: certification-type }))
      err-already-exists)
    
    ;; Create certification record
    (map-set certifications certification-id {
      provider-id: provider-id,
      certification-type: certification-type,
      certification-level: certification-level,
      issuing-authority: issuing-authority,
      issue-date: issue-date,
      expiry-date: expiry-date,
      status: status-pending,
      verification-score: u0,
      last-verified: current-time
    })
    
    ;; Link certification to provider
    (map-set provider-certifications 
      { provider-id: provider-id, certification-type: certification-type }
      certification-id)
    
    ;; Update provider's certification count
    (map-set providers provider-id 
      (merge provider { total-certifications: (+ (get total-certifications provider) u1) }))
    
    (var-set next-certification-id (+ certification-id u1))
    (ok certification-id)
  )
)

;; Validate a certification (admin only)
(define-public (validate-certification
    (certification-id uint)
    (verification-score uint)
    (new-status (string-ascii 10))
  )
  (let (
    (certification (unwrap! (map-get? certifications certification-id) err-not-found))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    (history-version (get-certification-history-count certification-id))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (<= verification-score u100) err-invalid-input)
    
    ;; Record status change in history
    (map-set certification-history 
      { certification-id: certification-id, version: history-version }
      {
        previous-status: (get status certification),
        new-status: new-status,
        change-reason: "Administrative validation",
        changed-by: tx-sender,
        timestamp: current-time
      })
    
    ;; Update certification
    (map-set certifications certification-id (merge certification {
      status: new-status,
      verification-score: verification-score,
      last-verified: current-time
    }))
    
    (ok true)
  )
)

;; Verify provider certification status
(define-public (verify-provider
    (provider-id uint)
    (certification-type (string-ascii 30))
  )
  (let (
    (certification-id (unwrap! (map-get? provider-certifications 
      { provider-id: provider-id, certification-type: certification-type })
      err-not-found))
    (certification (unwrap! (map-get? certifications certification-id) err-not-found))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    ;; Check if certification is still valid
    (if (> current-time (get expiry-date certification))
      (begin
        (try! (update-certification-status certification-id status-expired "Certification expired"))
        (ok { valid: false, reason: "expired", certification: certification })
      )
      (if (is-eq (get status certification) status-active)
        (ok { valid: true, reason: "active", certification: certification })
        (ok { valid: false, reason: (get status certification), certification: certification })
      )
    )
  )
)

;; Update certification status with reason
(define-public (update-certification-status
    (certification-id uint)
    (new-status (string-ascii 10))
    (reason (string-ascii 200))
  )
  (let (
    (certification (unwrap! (map-get? certifications certification-id) err-not-found))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    (history-version (get-certification-history-count certification-id))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    
    ;; Record status change in history
    (map-set certification-history 
      { certification-id: certification-id, version: history-version }
      {
        previous-status: (get status certification),
        new-status: new-status,
        change-reason: reason,
        changed-by: tx-sender,
        timestamp: current-time
      })
    
    ;; Update certification status
    (map-set certifications certification-id (merge certification {
      status: new-status,
      last-verified: current-time
    }))
    
    (ok true)
  )
)

;; Get certification details
(define-public (get-certification-details (certification-id uint))
  (match (map-get? certifications certification-id)
    certification (ok certification)
    err-not-found
  )
)

;; Get provider details
(define-public (get-provider-details (provider-id uint))
  (match (map-get? providers provider-id)
    provider (ok provider)
    err-not-found
  )
)

;; Register certification authority (admin only)
(define-public (register-certification-authority
    (authority-id (string-ascii 50))
    (name (string-ascii 100))
    (standards (string-ascii 500))
    (contact-info (string-ascii 200))
  )
  (let (
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (> (len authority-id) u0) err-invalid-input)
    (asserts! (> (len name) u0) err-invalid-input)
    
    (map-set certification-authorities authority-id {
      name: name,
      verification-standards: standards,
      accreditation-status: status-active,
      contact-info: contact-info,
      registration-date: current-time
    })
    
    (ok true)
  )
)

;; read only functions

;; Check if provider has valid certification
(define-read-only (has-valid-certification
    (provider-id uint)
    (certification-type (string-ascii 30))
  )
  (match (map-get? provider-certifications 
    { provider-id: provider-id, certification-type: certification-type })
    certification-id
      (match (map-get? certifications certification-id)
        certification
          (let (
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
          )
            (and 
              (is-eq (get status certification) status-active)
              (> (get expiry-date certification) current-time)
            )
          )
        false
      )
    false
  )
)

;; Get provider's certifications
(define-read-only (get-provider-certifications (provider-id uint))
  (let (
    (provider (unwrap! (map-get? providers provider-id) (err "Provider not found")))
  )
    (ok (get total-certifications provider))
  )
)

;; Get certification authority details
(define-read-only (get-certification-authority (authority-id (string-ascii 50)))
  (map-get? certification-authorities authority-id)
)

;; Check certification expiry status
(define-read-only (is-certification-expired (certification-id uint))
  (match (map-get? certifications certification-id)
    certification
      (let (
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      )
        (> current-time (get expiry-date certification))
      )
    false
  )
)

;; Get total registered providers
(define-read-only (get-total-providers)
  (- (var-get next-provider-id) u1)
)

;; Get total certifications
(define-read-only (get-total-certifications)
  (- (var-get next-certification-id) u1)
)

;; private functions

;; Get certification history count for versioning
(define-private (get-certification-history-count (certification-id uint))
  (let (
    (version u0)
  )
    ;; Simple implementation - in real scenario would iterate through history
    (if (is-some (map-get? certification-history { certification-id: certification-id, version: u0 }))
      (if (is-some (map-get? certification-history { certification-id: certification-id, version: u1 }))
        (if (is-some (map-get? certification-history { certification-id: certification-id, version: u2 }))
          u3
          u2
        )
        u1
      )
      u0
    )
  )
)

;; Validate certification type
(define-private (is-valid-certification-type (cert-type (string-ascii 30)))
  (or 
    (is-eq cert-type cert-green-key)
    (or
      (is-eq cert-type cert-earthcheck)
      (or
        (is-eq cert-type cert-leed)
        (or
          (is-eq cert-type cert-rainforest)
          (or
            (is-eq cert-type cert-fair-trade)
            (is-eq cert-type cert-travelife)
          )
        )
      )
    )
  )
)


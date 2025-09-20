;; title: carbon-footprint-tracker
;; version: 1.0.0
;; summary: Real-time calculation of travel carbon footprint with transportation and accommodation data
;; description: Smart contract for tracking and calculating carbon emissions from travel activities

;; traits
;;

;; token definitions
;;

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-input (err u101))
(define-constant err-not-found (err u102))
(define-constant err-already-exists (err u103))

;; Emission factors (kg CO2e per unit)
(define-constant emission-factor-flight u120) ;; per km
(define-constant emission-factor-train u14)   ;; per km  
(define-constant emission-factor-car u120)    ;; per km
(define-constant emission-factor-bus u80)     ;; per km
(define-constant emission-factor-hotel u30)   ;; per night
(define-constant emission-factor-hostel u15)  ;; per night
(define-constant emission-factor-airbnb u25)  ;; per night

;; data vars
(define-data-var next-trip-id uint u1)
(define-data-var contract-admin principal tx-sender)

;; data maps
(define-map trips 
  uint 
  {
    user: principal,
    transport-type: (string-ascii 20),
    distance: uint,
    accommodation-type: (string-ascii 20),
    nights: uint,
    total-emissions: uint,
    timestamp: uint,
    status: (string-ascii 10)
  }
)

(define-map user-footprints 
  principal 
  {
    total-emissions: uint,
    trip-count: uint,
    last-updated: uint
  }
)

(define-map emission-factors
  (string-ascii 20)
  uint
)

(define-map user-monthly-footprints
  { user: principal, year: uint, month: uint }
  uint
)

;; public functions

;; Register a new trip and calculate its carbon footprint
(define-public (register-trip 
    (transport-type (string-ascii 20))
    (distance uint)
    (accommodation-type (string-ascii 20))
    (nights uint)
  )
  (let (
    (trip-id (var-get next-trip-id))
    (transport-emissions (calculate-transport-emissions transport-type distance))
    (accommodation-emissions (calculate-accommodation-emissions accommodation-type nights))
    (total-emissions (+ transport-emissions accommodation-emissions))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    (asserts! (> distance u0) err-invalid-input)
    (asserts! (>= nights u0) err-invalid-input)
    (asserts! (> (len transport-type) u0) err-invalid-input)
    
    ;; Store trip data
    (map-set trips trip-id {
      user: tx-sender,
      transport-type: transport-type,
      distance: distance,
      accommodation-type: accommodation-type,
      nights: nights,
      total-emissions: total-emissions,
      timestamp: current-time,
      status: "active"
    })
    
    ;; Update user's total footprint
    (update-user-footprint tx-sender total-emissions)
    
    ;; Update monthly footprint
    (update-monthly-footprint tx-sender current-time total-emissions)
    
    ;; Increment trip counter
    (var-set next-trip-id (+ trip-id u1))
    
    (ok trip-id)
  )
)

;; Calculate transport emissions based on type and distance
(define-public (calculate-footprint 
    (transport-type (string-ascii 20))
    (distance uint)
    (accommodation-type (string-ascii 20))
    (nights uint)
  )
  (let (
    (transport-emissions (calculate-transport-emissions transport-type distance))
    (accommodation-emissions (calculate-accommodation-emissions accommodation-type nights))
  )
    (ok (+ transport-emissions accommodation-emissions))
  )
)

;; Update emission factors (admin only)
(define-public (update-emission-factors 
    (transport-type (string-ascii 20))
    (factor uint)
  )
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (> factor u0) err-invalid-input)
    (map-set emission-factors transport-type factor)
    (ok true)
  )
)

;; Get trip details by ID
(define-public (get-trip (trip-id uint))
  (match (map-get? trips trip-id)
    trip (ok trip)
    err-not-found
  )
)

;; Update trip status (user or admin only)
(define-public (update-trip-status 
    (trip-id uint)
    (new-status (string-ascii 10))
  )
  (let (
    (trip (unwrap! (map-get? trips trip-id) err-not-found))
  )
    (asserts! (or 
      (is-eq tx-sender (get user trip))
      (is-eq tx-sender (var-get contract-admin))
    ) err-owner-only)
    
    (map-set trips trip-id (merge trip { status: new-status }))
    (ok true)
  )
)

;; Get user's carbon footprint statistics
(define-public (get-user-footprint (user principal))
  (match (map-get? user-footprints user)
    footprint (ok footprint)
    (ok { total-emissions: u0, trip-count: u0, last-updated: u0 })
  )
)

;; Get monthly footprint for a user
(define-public (get-monthly-footprint 
    (user principal)
    (year uint)
    (month uint)
  )
  (match (map-get? user-monthly-footprints { user: user, year: year, month: month })
    footprint (ok footprint)
    (ok u0)
  )
)

;; read only functions

;; Calculate transport emissions
(define-read-only (calculate-transport-emissions 
    (transport-type (string-ascii 20))
    (distance uint)
  )
  (let (
    (factor (default-to u100 (map-get? emission-factors transport-type)))
  )
    (if (is-eq transport-type "flight")
      (* distance emission-factor-flight)
      (if (is-eq transport-type "train")
        (* distance emission-factor-train)
        (if (is-eq transport-type "car")
          (* distance emission-factor-car)
          (if (is-eq transport-type "bus")
            (* distance emission-factor-bus)
            (* distance u100) ;; default factor
          )
        )
      )
    )
  )
)

;; Calculate accommodation emissions
(define-read-only (calculate-accommodation-emissions 
    (accommodation-type (string-ascii 20))
    (nights uint)
  )
  (if (is-eq accommodation-type "hotel")
    (* nights emission-factor-hotel)
    (if (is-eq accommodation-type "hostel")
      (* nights emission-factor-hostel)
      (if (is-eq accommodation-type "airbnb")
        (* nights emission-factor-airbnb)
        (* nights u20) ;; default factor
      )
    )
  )
)

;; Get emission factor for transport type
(define-read-only (get-emission-factor (transport-type (string-ascii 20)))
  (default-to u100 (map-get? emission-factors transport-type))
)

;; Check if user exists in footprint tracking
(define-read-only (user-exists (user principal))
  (is-some (map-get? user-footprints user))
)

;; Get total number of trips registered
(define-read-only (get-total-trips)
  (- (var-get next-trip-id) u1)
)

;; private functions

;; Update user's total footprint
(define-private (update-user-footprint (user principal) (new-emissions uint))
  (let (
    (current-footprint (default-to 
      { total-emissions: u0, trip-count: u0, last-updated: u0 }
      (map-get? user-footprints user)
    ))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    (map-set user-footprints user {
      total-emissions: (+ (get total-emissions current-footprint) new-emissions),
      trip-count: (+ (get trip-count current-footprint) u1),
      last-updated: current-time
    })
  )
)

;; Update monthly footprint tracking
(define-private (update-monthly-footprint (user principal) (timestamp uint) (emissions uint))
  (let (
    ;; Simplified: assuming year 2024 and month calculation from timestamp
    (year u2024)
    (month (+ (mod (/ timestamp u2629746) u12) u1)) ;; Rough month calculation
    (current-monthly (default-to u0 
      (map-get? user-monthly-footprints { user: user, year: year, month: month })
    ))
  )
    (map-set user-monthly-footprints 
      { user: user, year: year, month: month }
      (+ current-monthly emissions)
    )
  )
)


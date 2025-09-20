;; title: impact-based-rewards
;; version: 1.0.0
;; summary: Token rewards for choosing eco-friendly options and local community support
;; description: Smart contract managing gamified reward system for sustainable tourism choices

;; traits
;;

;; token definitions
;; SIP-010 compliant fungible token for eco-rewards
(define-fungible-token eco-token)

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-invalid-input (err u301))
(define-constant err-not-found (err u302))
(define-constant err-insufficient-balance (err u303))
(define-constant err-reward-already-claimed (err u304))
(define-constant err-activity-not-eligible (err u305))

;; Token symbol and metadata
(define-constant token-name "EcoTourism Token")
(define-constant token-symbol "ECT")
(define-constant token-decimals u6)

;; Reward multipliers (base 100 = 1x multiplier)
(define-constant multiplier-eco-certified u150)     ;; 1.5x for eco-certified providers
(define-constant multiplier-local-business u120)   ;; 1.2x for local businesses
(define-constant multiplier-low-carbon u180)       ;; 1.8x for low-carbon transport
(define-constant multiplier-carbon-offset u200)    ;; 2.0x for carbon offsetting
(define-constant multiplier-community-support u130) ;; 1.3x for community activities

;; Base reward amounts (in micro-tokens)
(define-constant base-transport-reward u1000)
(define-constant base-accommodation-reward u500)
(define-constant base-activity-reward u300)
(define-constant base-carbon-offset-reward u1500)

;; data vars
(define-data-var contract-admin principal tx-sender)
(define-data-var total-supply uint u0)
(define-data-var reward-pool uint u10000000) ;; 10M tokens for rewards
(define-data-var next-reward-id uint u1)
(define-data-var daily-reward-limit uint u5000)

;; data maps
(define-map token-balances principal uint)
(define-map allowances { owner: principal, spender: principal } uint)

(define-map user-rewards
  principal
  {
    total-earned: uint,
    total-redeemed: uint,
    daily-earned: uint,
    last-claim-day: uint,
    achievement-level: uint,
    streak-days: uint
  }
)

(define-map reward-activities
  uint
  {
    user: principal,
    activity-type: (string-ascii 20), ;; transport, accommodation, activity, offset
    activity-details: (string-ascii 200),
    base-reward: uint,
    multiplier: uint,
    final-reward: uint,
    timestamp: uint,
    verified: bool,
    claimed: bool
  }
)

(define-map achievement-levels
  uint
  {
    level-name: (string-ascii 30),
    required-tokens: uint,
    benefits: (string-ascii 200),
    unlock-reward: uint
  }
)

(define-map daily-limits
  { user: principal, day: uint }
  uint
)

(define-map community-contributions
  { user: principal, contribution-type: (string-ascii 30) }
  {
    total-amount: uint,
    last-contribution: uint,
    contribution-count: uint
  }
)

(define-map referral-rewards
  { referrer: principal, referred: principal }
  {
    reward-amount: uint,
    claimed: bool,
    referral-date: uint
  }
)

;; public functions

;; Initialize achievement levels (admin only)
(define-public (initialize-achievement-levels)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    
    ;; Bronze Level
    (map-set achievement-levels u1 {
      level-name: "Bronze Explorer",
      required-tokens: u1000,
      benefits: "5% bonus on all rewards",
      unlock-reward: u100
    })
    
    ;; Silver Level
    (map-set achievement-levels u2 {
      level-name: "Silver Adventurer",
      required-tokens: u5000,
      benefits: "10% bonus, exclusive activities",
      unlock-reward: u500
    })
    
    ;; Gold Level
    (map-set achievement-levels u3 {
      level-name: "Gold Guardian",
      required-tokens: u15000,
      benefits: "15% bonus, priority booking",
      unlock-reward: u1500
    })
    
    ;; Platinum Level
    (map-set achievement-levels u4 {
      level-name: "Platinum Pioneer",
      required-tokens: u50000,
      benefits: "20% bonus, VIP experiences",
      unlock-reward: u5000
    })
    
    (ok true)
  )
)

;; Award tokens for sustainable choices
(define-public (award-tokens
    (user principal)
    (activity-type (string-ascii 20))
    (activity-details (string-ascii 200))
    (is-eco-certified bool)
    (is-local-business bool)
    (is-low-carbon bool)
    (supports-community bool)
  )
  (let (
    (reward-id (var-get next-reward-id))
    (base-reward (get-base-reward activity-type))
    (multiplier (calculate-multiplier is-eco-certified is-local-business is-low-carbon supports-community))
    (final-reward (/ (* base-reward multiplier) u100))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    (current-day (/ current-time u86400)) ;; Convert to days
  )
    (asserts! (> final-reward u0) err-invalid-input)
    (asserts! (>= (var-get reward-pool) final-reward) err-insufficient-balance)
    
    ;; Check daily limits
    (asserts! (check-daily-limit user current-day final-reward) err-invalid-input)
    
    ;; Record the reward activity
    (map-set reward-activities reward-id {
      user: user,
      activity-type: activity-type,
      activity-details: activity-details,
      base-reward: base-reward,
      multiplier: multiplier,
      final-reward: final-reward,
      timestamp: current-time,
      verified: true,
      claimed: false
    })
    
    ;; Update reward pool
    (var-set reward-pool (- (var-get reward-pool) final-reward))
    
    ;; Update daily limits
    (update-daily-limit user current-day final-reward)
    
    ;; Increment reward ID
    (var-set next-reward-id (+ reward-id u1))
    
    (ok reward-id)
  )
)

;; Claim pending rewards
(define-public (claim-rewards (reward-id uint))
  (let (
    (reward-activity (unwrap! (map-get? reward-activities reward-id) err-not-found))
    (user (get user reward-activity))
    (reward-amount (get final-reward reward-activity))
  )
    (asserts! (is-eq tx-sender user) err-owner-only)
    (asserts! (not (get claimed reward-activity)) err-reward-already-claimed)
    (asserts! (get verified reward-activity) err-activity-not-eligible)
    
    ;; Transfer tokens to user
    (try! (ft-mint? eco-token reward-amount user))
    
    ;; Mark as claimed
    (map-set reward-activities reward-id 
      (merge reward-activity { claimed: true }))
    
    ;; Update user rewards tracking
    (update-user-rewards user reward-amount)
    
    ;; Check for achievement level updates
    (check-achievement-unlock user)
    
    (ok reward-amount)
  )
)

;; Calculate total rewards for user activity
(define-public (calculate-rewards
    (activity-type (string-ascii 20))
    (is-eco-certified bool)
    (is-local-business bool)
    (is-low-carbon bool)
    (supports-community bool)
  )
  (let (
    (base-reward (get-base-reward activity-type))
    (multiplier (calculate-multiplier is-eco-certified is-local-business is-low-carbon supports-community))
  )
    (ok (/ (* base-reward multiplier) u100))
  )
)

;; Get user token balance
(define-public (get-balance (user principal))
  (ok (ft-get-balance eco-token user))
)

;; Get user reward statistics
(define-public (get-user-rewards (user principal))
  (match (map-get? user-rewards user)
    rewards (ok rewards)
    (ok {
      total-earned: u0,
      total-redeemed: u0,
      daily-earned: u0,
      last-claim-day: u0,
      achievement-level: u0,
      streak-days: u0
    })
  )
)

;; Redeem tokens for benefits
(define-public (redeem-tokens (amount uint) (benefit-type (string-ascii 50)))
  (let (
    (user-balance (ft-get-balance eco-token tx-sender))
    (current-rewards (default-to 
      { total-earned: u0, total-redeemed: u0, daily-earned: u0, 
        last-claim-day: u0, achievement-level: u0, streak-days: u0 }
      (map-get? user-rewards tx-sender)))
  )
    (asserts! (>= user-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-input)
    
    ;; Burn tokens
    (try! (ft-burn? eco-token amount tx-sender))
    
    ;; Update redemption tracking
    (map-set user-rewards tx-sender 
      (merge current-rewards {
        total-redeemed: (+ (get total-redeemed current-rewards) amount)
      }))
    
    (ok true)
  )
)

;; Transfer tokens between users
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    (asserts! (is-eq tx-sender sender) err-owner-only)
    (ft-transfer? eco-token amount sender recipient)
  )
)

;; Get reward activity details
(define-public (get-reward-activity (reward-id uint))
  (match (map-get? reward-activities reward-id)
    activity (ok activity)
    err-not-found
  )
)

;; Get achievement level details
(define-public (get-achievement-level (level uint))
  (match (map-get? achievement-levels level)
    achievement (ok achievement)
    err-not-found
  )
)

;; Admin function to mint tokens for rewards pool
(define-public (mint-reward-tokens (amount uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok true)
  )
)

;; read only functions

;; Get token info
(define-read-only (get-name)
  (ok token-name)
)

(define-read-only (get-symbol)
  (ok token-symbol)
)

(define-read-only (get-decimals)
  (ok token-decimals)
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply eco-token))
)

;; Calculate base reward for activity type
(define-read-only (get-base-reward (activity-type (string-ascii 20)))
  (if (is-eq activity-type "transport")
    base-transport-reward
    (if (is-eq activity-type "accommodation")
      base-accommodation-reward
      (if (is-eq activity-type "activity")
        base-activity-reward
        (if (is-eq activity-type "offset")
          base-carbon-offset-reward
          u100 ;; default small reward
        )
      )
    )
  )
)

;; Calculate reward multiplier based on eco-factors
(define-read-only (calculate-multiplier 
    (is-eco-certified bool)
    (is-local-business bool)
    (is-low-carbon bool)
    (supports-community bool)
  )
  (let (
    (base-multiplier u100)
    (eco-bonus (if is-eco-certified (- multiplier-eco-certified u100) u0))
    (local-bonus (if is-local-business (- multiplier-local-business u100) u0))
    (carbon-bonus (if is-low-carbon (- multiplier-low-carbon u100) u0))
    (community-bonus (if supports-community (- multiplier-community-support u100) u0))
  )
    (+ base-multiplier eco-bonus local-bonus carbon-bonus community-bonus)
  )
)

;; Check if user has reached daily limit
(define-read-only (check-daily-limit (user principal) (day uint) (reward-amount uint))
  (let (
    (current-daily-earned (default-to u0 (map-get? daily-limits { user: user, day: day })))
  )
    (<= (+ current-daily-earned reward-amount) (var-get daily-reward-limit))
  )
)

;; Get user's achievement level based on total earned
(define-read-only (get-user-achievement-level (user principal))
  (let (
    (user-data (default-to 
      { total-earned: u0, total-redeemed: u0, daily-earned: u0,
        last-claim-day: u0, achievement-level: u0, streak-days: u0 }
      (map-get? user-rewards user)))
    (total-earned (get total-earned user-data))
  )
    (if (>= total-earned u50000)
      u4 ;; Platinum
      (if (>= total-earned u15000)
        u3 ;; Gold
        (if (>= total-earned u5000)
          u2 ;; Silver
          (if (>= total-earned u1000)
            u1 ;; Bronze
            u0 ;; None
          )
        )
      )
    )
  )
)

;; Get remaining daily reward limit
(define-read-only (get-remaining-daily-limit (user principal) (day uint))
  (let (
    (current-daily-earned (default-to u0 (map-get? daily-limits { user: user, day: day })))
  )
    (- (var-get daily-reward-limit) current-daily-earned)
  )
)

;; Get total rewards in pool
(define-read-only (get-reward-pool-balance)
  (var-get reward-pool)
)

;; private functions

;; Update user's reward tracking
(define-private (update-user-rewards (user principal) (reward-amount uint))
  (let (
    (current-rewards (default-to 
      { total-earned: u0, total-redeemed: u0, daily-earned: u0,
        last-claim-day: u0, achievement-level: u0, streak-days: u0 }
      (map-get? user-rewards user)))
    (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    (current-day (/ current-time u86400))
  )
    (map-set user-rewards user (merge current-rewards {
      total-earned: (+ (get total-earned current-rewards) reward-amount),
      last-claim-day: current-day
    }))
  )
)

;; Update daily spending limit tracking
(define-private (update-daily-limit (user principal) (day uint) (reward-amount uint))
  (let (
    (current-daily (default-to u0 (map-get? daily-limits { user: user, day: day })))
  )
    (map-set daily-limits { user: user, day: day } (+ current-daily reward-amount))
  )
)

;; Check and process achievement level unlocks
(define-private (check-achievement-unlock (user principal))
  (let (
    (current-level (get-user-achievement-level user))
    (user-data (default-to 
      { total-earned: u0, total-redeemed: u0, daily-earned: u0,
        last-claim-day: u0, achievement-level: u0, streak-days: u0 }
      (map-get? user-rewards user)))
  )
    (if (> current-level (get achievement-level user-data))
      (let (
        (achievement (unwrap-panic (map-get? achievement-levels current-level)))
        (unlock-reward (get unlock-reward achievement))
      )
        ;; Award achievement unlock bonus
        (unwrap-panic (ft-mint? eco-token unlock-reward user))
        ;; Update user level
        (map-set user-rewards user (merge user-data {
          achievement-level: current-level
        }))
        true
      )
      ;; No level change
      false
    )
  )
)


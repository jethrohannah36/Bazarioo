;; BazarioReferrals - Member referral rewards system
;; Allows members to earn rewards by referring new members to the marketplace

(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u200))
(define-constant err-already-referred (err u201))
(define-constant err-self-referral (err u202))
(define-constant err-not-member (err u203))
(define-constant err-insufficient-balance (err u204))

;; Referral tracking data
(define-data-var referral-reward uint u500000) ;; 0.5 STX reward per referral
(define-data-var total-referrals uint u0)

;; Track who referred whom
(define-map referrals
  { referrer: principal, referee: principal }
  {
    referral-block: uint,
    reward-claimed: bool,
    referee-joined: bool
  }
)

;; Track total referrals per member  
(define-map member-referral-stats
  principal
  {
    total-referrals: uint,
    total-rewards: uint,
    pending-rewards: uint,
    last-referral-block: uint
  }
)

;; Track referee status (to prevent double referrals)
(define-map referee-status
  principal
  { referred-by: (optional principal) }
)

;; Create a referral relationship
(define-public (refer-member (referee principal))
  (let (
    (referrer tx-sender)
    (existing-referral (map-get? referrals { referrer: referrer, referee: referee }))
    (referee-status-info (default-to { referred-by: none } (map-get? referee-status referee)))
    (referrer-stats (default-to 
      { total-referrals: u0, total-rewards: u0, pending-rewards: u0, last-referral-block: u0 }
      (map-get? member-referral-stats referrer)
    ))
  )
    (asserts! (not (is-eq referrer referee)) err-self-referral)
    (asserts! (is-none existing-referral) err-already-referred)
    (asserts! (is-none (get referred-by referee-status-info)) err-already-referred)
    
    ;; Create referral record
    (map-set referrals 
      { referrer: referrer, referee: referee }
      {
        referral-block: stacks-block-height,
        reward-claimed: false,
        referee-joined: false
      }
    )
    
    ;; Update referee status
    (map-set referee-status referee { referred-by: (some referrer) })
    
    ;; Update referrer stats
    (map-set member-referral-stats referrer
      (merge referrer-stats {
        total-referrals: (+ (get total-referrals referrer-stats) u1),
        last-referral-block: stacks-block-height
      })
    )
    
    (var-set total-referrals (+ (var-get total-referrals) u1))
    (ok true)
  )
)

;; Complete referral when referee joins marketplace
(define-public (complete-referral (referrer principal) (referee principal))
  (let (
    (referral-info (unwrap! (map-get? referrals { referrer: referrer, referee: referee }) err-unauthorized))
    (referrer-stats (default-to 
      { total-referrals: u0, total-rewards: u0, pending-rewards: u0, last-referral-block: u0 }
      (map-get? member-referral-stats referrer)
    ))
    (reward-amount (var-get referral-reward))
  )
    (asserts! (not (get referee-joined referral-info)) err-unauthorized)
    
    ;; Mark referral as completed
    (map-set referrals 
      { referrer: referrer, referee: referee }
      (merge referral-info { referee-joined: true })
    )
    
    ;; Add pending reward to referrer
    (map-set member-referral-stats referrer
      (merge referrer-stats {
        pending-rewards: (+ (get pending-rewards referrer-stats) reward-amount)
      })
    )
    
    (ok reward-amount)
  )
)

;; Claim referral rewards
(define-public (claim-referral-rewards)
  (let (
    (claimer tx-sender)
    (stats (unwrap! (map-get? member-referral-stats claimer) err-not-member))
    (pending-amount (get pending-rewards stats))
  )
    (asserts! (> pending-amount u0) err-insufficient-balance)
    
    ;; Transfer rewards from contract
    (try! (as-contract (stx-transfer? pending-amount tx-sender claimer)))
    
    ;; Update stats
    (map-set member-referral-stats claimer
      (merge stats {
        total-rewards: (+ (get total-rewards stats) pending-amount),
        pending-rewards: u0
      })
    )
    
    (ok pending-amount)
  )
)

;; Fund the referral contract (owner only)
(define-public (fund-contract (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (ok amount)
  )
)

;; Update referral reward amount (owner only)
(define-public (set-referral-reward (new-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (var-set referral-reward new-amount)
    (ok new-amount)
  )
)

;; Get referral information
(define-read-only (get-referral-info (referrer principal) (referee principal))
  (map-get? referrals { referrer: referrer, referee: referee })
)

;; Get member referral statistics
(define-read-only (get-member-stats (member principal))
  (map-get? member-referral-stats member)
)

;; Get who referred a specific member
(define-read-only (get-referrer (member principal))
  (match (map-get? referee-status member)
    status (get referred-by status)
    none
  )
)

;; Get current referral reward amount
(define-read-only (get-referral-reward)
  (var-get referral-reward)
)

;; Get total referrals in system
(define-read-only (get-total-referrals)
  (var-get total-referrals)
)

;; Get contract balance
(define-read-only (get-contract-balance)
  (stx-get-balance (as-contract tx-sender))
)

;; Calculate potential earnings for referrer
(define-read-only (calculate-potential-earnings (referrer principal))
  (match (map-get? member-referral-stats referrer)
    stats (ok {
      pending-rewards: (get pending-rewards stats),
      total-referrals: (get total-referrals stats),
      total-earned: (get total-rewards stats),
      next-reward: (var-get referral-reward)
    })
    (ok {
      pending-rewards: u0,
      total-referrals: u0,
      total-earned: u0,
      next-reward: (var-get referral-reward)
    })
  )
)

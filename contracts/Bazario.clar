(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-invalid-listing (err u102))
(define-constant err-insufficient-payment (err u103))
(define-constant err-listing-not-available (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-invalid-vote (err u106))
(define-constant err-proposal-not-active (err u107))
(define-constant err-already-voted (err u108))
(define-constant err-escrow-not-found (err u109))
(define-constant err-escrow-already-released (err u110))
(define-constant err-escrow-not-disputed (err u111))
(define-constant err-dispute-timeout (err u112))
(define-constant err-escrow-expired (err u113))
(define-constant err-invalid-escrow-status (err u114))
(define-constant err-auction-not-found (err u115))
(define-constant err-auction-ended (err u116))
(define-constant err-auction-not-ended (err u117))
(define-constant err-bid-too-low (err u118))
(define-constant err-cannot-bid-own-auction (err u119))
(define-constant err-auction-not-active (err u120))

(define-data-var membership-fee uint u1000000)
(define-data-var listing-fee uint u100000)
(define-data-var platform-fee-percentage uint u250)
(define-data-var next-listing-id uint u1)
(define-data-var next-proposal-id uint u1)
(define-data-var next-escrow-id uint u1)
(define-data-var total-members uint u0)
(define-data-var contract-balance uint u0)
(define-data-var escrow-dispute-period uint u2016)
(define-data-var next-auction-id uint u1)
(define-data-var auction-fee uint u150000)
(define-data-var min-bid-increment uint u50000)

(define-map members principal bool)
(define-map member-join-block principal uint)
(define-map listings
  uint
  {
    seller: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    price: uint,
    available: bool,
    created-at: uint,
    category: (string-ascii 50)
  }
)

(define-map purchases
  uint
  {
    buyer: principal,
    listing-id: uint,
    amount: uint,
    timestamp: uint
  }
)

(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    votes-for: uint,
    votes-against: uint,
    end-block: uint,
    executed: bool,
    proposal-type: (string-ascii 50)
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, amount: uint }
)

(define-map member-reputation principal uint)

(define-map escrows
  uint
  {
    buyer: principal,
    seller: principal,
    amount: uint,
    listing-id: uint,
    status: (string-ascii 20),
    created-at: uint,
    expires-at: uint,
    dispute-raised-at: (optional uint),
    dispute-reason: (optional (string-ascii 200))
  }
)

(define-map escrow-messages
  { escrow-id: uint, message-id: uint }
  {
    sender: principal,
    message: (string-ascii 300),
    timestamp: uint
  }
)

(define-map escrow-message-count uint uint)

(define-map auctions
  uint
  {
    seller: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    starting-price: uint,
    reserve-price: uint,
    current-bid: uint,
    highest-bidder: (optional principal),
    start-block: uint,
    end-block: uint,
    status: (string-ascii 20),
    category: (string-ascii 50),
    bid-count: uint
  }
)

(define-map auction-bids
  { auction-id: uint, bid-id: uint }
  {
    bidder: principal,
    amount: uint,
    timestamp: uint
  }
)

(define-map auction-bid-count uint uint)

(define-map bidder-refunds
  { auction-id: uint, bidder: principal }
  uint
)

(define-public (join-marketplace)
  (let
    (
      (membership-cost (var-get membership-fee))
    )
    (asserts! (is-none (map-get? members tx-sender)) err-unauthorized)
    (try! (stx-transfer? membership-cost tx-sender (as-contract tx-sender)))
    (map-set members tx-sender true)
    (map-set member-join-block tx-sender stacks-block-height)
    (map-set member-reputation tx-sender u100)
    (var-set total-members (+ (var-get total-members) u1))
    (var-set contract-balance (+ (var-get contract-balance) membership-cost))
    (ok true)
  )
)

(define-public (create-listing (title (string-ascii 100)) (description (string-ascii 500)) (price uint) (category (string-ascii 50)))
  (let
    (
      (listing-id (var-get next-listing-id))
      (listing-cost (var-get listing-fee))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (> price u0) err-invalid-listing)
    (try! (stx-transfer? listing-cost tx-sender (as-contract tx-sender)))
    (map-set listings listing-id
      {
        seller: tx-sender,
        title: title,
        description: description,
        price: price,
        available: true,
        created-at: stacks-block-height,
        category: category
      }
    )
    (var-set next-listing-id (+ listing-id u1))
    (var-set contract-balance (+ (var-get contract-balance) listing-cost))
    (ok listing-id)
  )
)

(define-public (purchase-item (listing-id uint))
  (let
    (
      (listing (unwrap! (map-get? listings listing-id) err-invalid-listing))
      (item-price (get price listing))
      (seller (get seller listing))
      (platform-fee (/ (* item-price (var-get platform-fee-percentage)) u10000))
      (seller-amount (- item-price platform-fee))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (get available listing) err-listing-not-available)
    (asserts! (not (is-eq tx-sender seller)) err-unauthorized)
    (let ((transfer-result (try! (stx-transfer? item-price tx-sender (as-contract tx-sender)))))
      (let ((seller-transfer-result (try! (as-contract (stx-transfer? seller-amount (as-contract tx-sender) seller)))))
        (begin
          (map-set listings listing-id (merge listing { available: false }))
          (map-set purchases listing-id
            {
              buyer: tx-sender,
              listing-id: listing-id,
              amount: item-price,
              timestamp: stacks-block-height
            }
          )
          (var-set contract-balance (+ (var-get contract-balance) platform-fee))
          (unwrap! (update-reputation seller u10) err-unauthorized)
          (ok true)
        )
      )
    )
  )
)

(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)) (proposal-type (string-ascii 50)))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (end-block (+ stacks-block-height u1440))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (map-set proposals proposal-id
      {
        proposer: tx-sender,
        title: title,
        description: description,
        votes-for: u0,
        votes-against: u0,
        end-block: end-block,
        executed: false,
        proposal-type: proposal-type
      }
    )
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (vote-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-vote))
      (voter-reputation (default-to u0 (map-get? member-reputation tx-sender)))
      (vote-key { proposal-id: proposal-id, voter: tx-sender })
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (< stacks-block-height (get end-block proposal)) err-proposal-not-active)
    (asserts! (is-none (map-get? votes vote-key)) err-already-voted)
    (map-set votes vote-key { vote: vote-for, amount: voter-reputation })
    (if vote-for
      (map-set proposals proposal-id 
        (merge proposal { votes-for: (+ (get votes-for proposal) voter-reputation) }))
      (map-set proposals proposal-id 
        (merge proposal { votes-against: (+ (get votes-against proposal) voter-reputation) }))
    )
    (ok true)
  )
)

(define-public (update-listing-availability (listing-id uint) (available bool))
  (let
    (
      (listing (unwrap! (map-get? listings listing-id) err-invalid-listing))
    )
    (asserts! (is-eq tx-sender (get seller listing)) err-unauthorized)
    (map-set listings listing-id (merge listing { available: available }))
    (ok true)
  )
)

(define-public (set-membership-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set membership-fee new-fee)
    (ok true)
  )
)

(define-public (set-listing-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set listing-fee new-fee)
    (ok true)
  )
)

(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u1000) err-invalid-listing)
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

(define-public (withdraw-funds (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get contract-balance)) err-insufficient-payment)
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set contract-balance (- (var-get contract-balance) amount))
    (ok true)
  )
)

(define-private (is-member (user principal))
  (default-to false (map-get? members user))
)

(define-private (update-reputation (user principal) (points uint))
  (let
    (
      (current-rep (default-to u0 (map-get? member-reputation user)))
    )
    (map-set member-reputation user (+ current-rep points))
    (ok true)
  )
)

(define-public (create-escrow (listing-id uint))
  (let
    (
      (listing (unwrap! (map-get? listings listing-id) err-invalid-listing))
      (item-price (get price listing))
      (seller (get seller listing))
      (escrow-id (var-get next-escrow-id))
      (expires-at (+ stacks-block-height u1440))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (get available listing) err-listing-not-available)
    (asserts! (not (is-eq tx-sender seller)) err-unauthorized)
    (try! (stx-transfer? item-price tx-sender (as-contract tx-sender)))
    (map-set escrows escrow-id
      {
        buyer: tx-sender,
        seller: seller,
        amount: item-price,
        listing-id: listing-id,
        status: "active",
        created-at: stacks-block-height,
        expires-at: expires-at,
        dispute-raised-at: none,
        dispute-reason: none
      }
    )
    (map-set escrow-message-count escrow-id u0)
    (var-set next-escrow-id (+ escrow-id u1))
    (var-set contract-balance (+ (var-get contract-balance) item-price))
    (ok escrow-id)
  )
)

(define-public (confirm-delivery (escrow-id uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) err-escrow-not-found))
      (buyer (get buyer escrow))
      (seller (get seller escrow))
      (amount (get amount escrow))
      (platform-fee (/ (* amount (var-get platform-fee-percentage)) u10000))
      (seller-amount (- amount platform-fee))
    )
    (asserts! (is-eq tx-sender buyer) err-unauthorized)
    (asserts! (is-eq (get status escrow) "active") err-invalid-escrow-status)
    (try! (as-contract (stx-transfer? seller-amount (as-contract tx-sender) seller)))
    (map-set escrows escrow-id (merge escrow { status: "completed" }))
    (var-set contract-balance (- (var-get contract-balance) seller-amount))
    (unwrap! (update-reputation seller u10) err-unauthorized)
    (unwrap! (update-reputation buyer u5) err-unauthorized)
    (ok true)
  )
)

(define-public (release-escrow-auto (escrow-id uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) err-escrow-not-found))
      (seller (get seller escrow))
      (amount (get amount escrow))
      (platform-fee (/ (* amount (var-get platform-fee-percentage)) u10000))
      (seller-amount (- amount platform-fee))
    )
    (asserts! (is-eq (get status escrow) "active") err-invalid-escrow-status)
    (asserts! (> stacks-block-height (get expires-at escrow)) err-escrow-expired)
    (asserts! (is-none (get dispute-raised-at escrow)) err-escrow-not-disputed)
    (try! (as-contract (stx-transfer? seller-amount (as-contract tx-sender) seller)))
    (map-set escrows escrow-id (merge escrow { status: "auto-released" }))
    (var-set contract-balance (- (var-get contract-balance) seller-amount))
    (unwrap! (update-reputation seller u5) err-unauthorized)
    (ok true)
  )
)

(define-public (raise-dispute (escrow-id uint) (reason (string-ascii 200)))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) err-escrow-not-found))
      (buyer (get buyer escrow))
    )
    (asserts! (is-eq tx-sender buyer) err-unauthorized)
    (asserts! (is-eq (get status escrow) "active") err-invalid-escrow-status)
    (asserts! (< stacks-block-height (get expires-at escrow)) err-escrow-expired)
    (map-set escrows escrow-id 
      (merge escrow 
        { 
          status: "disputed",
          dispute-raised-at: (some stacks-block-height),
          dispute-reason: (some reason)
        }
      )
    )
    (ok true)
  )
)

(define-public (resolve-dispute (escrow-id uint) (award-to-buyer bool))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) err-escrow-not-found))
      (buyer (get buyer escrow))
      (seller (get seller escrow))
      (amount (get amount escrow))
      (dispute-start (unwrap! (get dispute-raised-at escrow) err-escrow-not-disputed))
      (platform-fee (/ (* amount (var-get platform-fee-percentage)) u10000))
      (award-amount (- amount platform-fee))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status escrow) "disputed") err-invalid-escrow-status)
    (asserts! (> stacks-block-height (+ dispute-start (var-get escrow-dispute-period))) err-dispute-timeout)
    (if award-to-buyer
      (begin
        (try! (as-contract (stx-transfer? award-amount (as-contract tx-sender) buyer)))
        (map-set escrows escrow-id (merge escrow { status: "refunded" }))
        (unwrap! (update-reputation seller (- u10)) err-unauthorized)
      )
      (begin
        (try! (as-contract (stx-transfer? award-amount (as-contract tx-sender) seller)))
        (map-set escrows escrow-id (merge escrow { status: "seller-awarded" }))
        (unwrap! (update-reputation seller u10) err-unauthorized)
        (unwrap! (update-reputation buyer u5) err-unauthorized)
      )
    )
    (var-set contract-balance (- (var-get contract-balance) award-amount))
    (ok true)
  )
)

(define-public (add-escrow-message (escrow-id uint) (message (string-ascii 300)))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) err-escrow-not-found))
      (buyer (get buyer escrow))
      (seller (get seller escrow))
      (message-count (default-to u0 (map-get? escrow-message-count escrow-id)))
      (new-message-id (+ message-count u1))
    )
    (asserts! (or (is-eq tx-sender buyer) (is-eq tx-sender seller)) err-unauthorized)
    (map-set escrow-messages 
      { escrow-id: escrow-id, message-id: new-message-id }
      {
        sender: tx-sender,
        message: message,
        timestamp: stacks-block-height
      }
    )
    (map-set escrow-message-count escrow-id new-message-id)
    (ok new-message-id)
  )
)

(define-public (cancel-escrow (escrow-id uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) err-escrow-not-found))
      (buyer (get buyer escrow))
      (seller (get seller escrow))
      (amount (get amount escrow))
    )
    (asserts! (or (is-eq tx-sender buyer) (is-eq tx-sender seller)) err-unauthorized)
    (asserts! (is-eq (get status escrow) "active") err-invalid-escrow-status)
    (asserts! (is-none (get dispute-raised-at escrow)) err-escrow-not-disputed)
    (try! (as-contract (stx-transfer? amount (as-contract tx-sender) buyer)))
    (map-set escrows escrow-id (merge escrow { status: "cancelled" }))
    (var-set contract-balance (- (var-get contract-balance) amount))
    (ok true)
  )
)

(define-public (create-auction (title (string-ascii 100)) (description (string-ascii 500)) (starting-price uint) (reserve-price uint) (duration-blocks uint) (category (string-ascii 50)))
  (let
    (
      (auction-id (var-get next-auction-id))
      (auction-cost (var-get auction-fee))
      (end-block (+ stacks-block-height duration-blocks))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (> starting-price u0) err-invalid-listing)
    (asserts! (>= reserve-price starting-price) err-invalid-listing)
    (asserts! (> duration-blocks u144) err-invalid-listing)
    (try! (stx-transfer? auction-cost tx-sender (as-contract tx-sender)))
    (map-set auctions auction-id
      {
        seller: tx-sender,
        title: title,
        description: description,
        starting-price: starting-price,
        reserve-price: reserve-price,
        current-bid: u0,
        highest-bidder: none,
        start-block: stacks-block-height,
        end-block: end-block,
        status: "active",
        category: category,
        bid-count: u0
      }
    )
    (map-set auction-bid-count auction-id u0)
    (var-set next-auction-id (+ auction-id u1))
    (var-set contract-balance (+ (var-get contract-balance) auction-cost))
    (ok auction-id)
  )
)

(define-public (place-bid (auction-id uint) (bid-amount uint))
  (let
    (
      (auction (unwrap! (map-get? auctions auction-id) err-auction-not-found))
      (current-bid (get current-bid auction))
      (min-bid (if (is-eq current-bid u0) 
                  (get starting-price auction)
                  (+ current-bid (var-get min-bid-increment))))
      (bid-count (default-to u0 (map-get? auction-bid-count auction-id)))
      (new-bid-id (+ bid-count u1))
      (previous-bidder (get highest-bidder auction))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (is-eq (get status auction) "active") err-auction-not-active)
    (asserts! (< stacks-block-height (get end-block auction)) err-auction-ended)
    (asserts! (not (is-eq tx-sender (get seller auction))) err-cannot-bid-own-auction)
    (asserts! (>= bid-amount min-bid) err-bid-too-low)
    (try! (stx-transfer? bid-amount tx-sender (as-contract tx-sender)))
    (match previous-bidder
      prev-bidder
      (begin
        (map-set bidder-refunds { auction-id: auction-id, bidder: prev-bidder } current-bid)
        (try! (as-contract (stx-transfer? current-bid (as-contract tx-sender) prev-bidder)))
      )
      true
    )
    (map-set auctions auction-id 
      (merge auction 
        { 
          current-bid: bid-amount,
          highest-bidder: (some tx-sender),
          bid-count: (+ (get bid-count auction) u1)
        }
      )
    )
    (map-set auction-bids
      { auction-id: auction-id, bid-id: new-bid-id }
      {
        bidder: tx-sender,
        amount: bid-amount,
        timestamp: stacks-block-height
      }
    )
    (map-set auction-bid-count auction-id new-bid-id)
    (var-set contract-balance (+ (var-get contract-balance) bid-amount))
    (var-set contract-balance (- (var-get contract-balance) current-bid))
    (ok true)
  )
)

(define-public (end-auction (auction-id uint))
  (let
    (
      (auction (unwrap! (map-get? auctions auction-id) err-auction-not-found))
      (seller (get seller auction))
      (current-bid (get current-bid auction))
      (reserve-price (get reserve-price auction))
      (highest-bidder (get highest-bidder auction))
      (platform-fee (/ (* current-bid (var-get platform-fee-percentage)) u10000))
      (seller-amount (- current-bid platform-fee))
    )
    (asserts! (is-eq (get status auction) "active") err-auction-not-active)
    (asserts! (>= stacks-block-height (get end-block auction)) err-auction-not-ended)
    (if (and (> current-bid u0) (>= current-bid reserve-price))
      (begin
        (try! (as-contract (stx-transfer? seller-amount (as-contract tx-sender) seller)))
        (map-set auctions auction-id (merge auction { status: "sold" }))
        (var-set contract-balance (- (var-get contract-balance) seller-amount))
        (unwrap! (update-reputation seller u15) err-unauthorized)
        (match highest-bidder
          winner (unwrap! (update-reputation winner u5) err-unauthorized)
          true
        )
      )
      (begin
        (map-set auctions auction-id (merge auction { status: "unsold" }))
        (match highest-bidder
          bidder 
          (begin
            (try! (as-contract (stx-transfer? current-bid (as-contract tx-sender) bidder)))
            (var-set contract-balance (- (var-get contract-balance) current-bid))
          )
          true
        )
      )
    )
    (ok true)
  )
)

(define-public (cancel-auction (auction-id uint))
  (let
    (
      (auction (unwrap! (map-get? auctions auction-id) err-auction-not-found))
      (seller (get seller auction))
      (current-bid (get current-bid auction))
      (highest-bidder (get highest-bidder auction))
    )
    (asserts! (is-eq tx-sender seller) err-unauthorized)
    (asserts! (is-eq (get status auction) "active") err-auction-not-active)
    (asserts! (is-eq current-bid u0) err-bid-too-low)
    (map-set auctions auction-id (merge auction { status: "cancelled" }))
    (ok true)
  )
)

(define-public (extend-auction (auction-id uint) (additional-blocks uint))
  (let
    (
      (auction (unwrap! (map-get? auctions auction-id) err-auction-not-found))
      (seller (get seller auction))
      (current-end (get end-block auction))
      (new-end (+ current-end additional-blocks))
    )
    (asserts! (is-eq tx-sender seller) err-unauthorized)
    (asserts! (is-eq (get status auction) "active") err-auction-not-active)
    (asserts! (< stacks-block-height current-end) err-auction-ended)
    (asserts! (<= additional-blocks u1440) err-invalid-listing)
    (map-set auctions auction-id (merge auction { end-block: new-end }))
    (ok true)
  )
)

(define-read-only (get-listing (listing-id uint))
  (map-get? listings listing-id)
)

(define-read-only (get-member-status (user principal))
  (default-to false (map-get? members user))
)

(define-read-only (get-member-reputation (user principal))
  (default-to u0 (map-get? member-reputation user))
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-purchase (listing-id uint))
  (map-get? purchases listing-id)
)

(define-read-only (get-membership-fee)
  (var-get membership-fee)
)

(define-read-only (get-listing-fee)
  (var-get listing-fee)
)

(define-read-only (get-platform-fee)
  (var-get platform-fee-percentage)
)

(define-read-only (get-total-members)
  (var-get total-members)
)

(define-read-only (get-contract-balance)
  (var-get contract-balance)
)

(define-read-only (get-member-join-block (user principal))
  (map-get? member-join-block user)
)

(define-read-only (get-escrow (escrow-id uint))
  (map-get? escrows escrow-id)
)

(define-read-only (get-escrow-message (escrow-id uint) (message-id uint))
  (map-get? escrow-messages { escrow-id: escrow-id, message-id: message-id })
)

(define-read-only (get-escrow-message-count (escrow-id uint))
  (default-to u0 (map-get? escrow-message-count escrow-id))
)

(define-read-only (get-next-escrow-id)
  (var-get next-escrow-id)
)

(define-read-only (get-escrow-dispute-period)
  (var-get escrow-dispute-period)
)

(define-read-only (get-auction (auction-id uint))
  (map-get? auctions auction-id)
)

(define-read-only (get-auction-bid (auction-id uint) (bid-id uint))
  (map-get? auction-bids { auction-id: auction-id, bid-id: bid-id })
)

(define-read-only (get-auction-bid-count (auction-id uint))
  (default-to u0 (map-get? auction-bid-count auction-id))
)

(define-read-only (get-bidder-refund (auction-id uint) (bidder principal))
  (default-to u0 (map-get? bidder-refunds { auction-id: auction-id, bidder: bidder }))
)

(define-read-only (get-next-auction-id)
  (var-get next-auction-id)
)

(define-read-only (get-auction-fee)
  (var-get auction-fee)
)

(define-read-only (get-min-bid-increment)
  (var-get min-bid-increment)
)




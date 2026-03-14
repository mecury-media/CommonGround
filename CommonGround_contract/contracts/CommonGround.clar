;; title: CommonGround
;; version: 1.0.0
;; summary: Transparent residential-association governance layer
;; description: Manages bylaw proposals, dues collection, and shared-amenity
;;              decisions for a residential community on-chain.

;; ============================================================================
;; CONSTANTS
;; ============================================================================

;; Deployer is the initial board admin
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_ALREADY_MEMBER (err u1001))
(define-constant ERR_NOT_MEMBER (err u1002))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u1003))
(define-constant ERR_VOTING_CLOSED (err u1004))
(define-constant ERR_ALREADY_VOTED (err u1005))
(define-constant ERR_INVALID_AMOUNT (err u1006))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1007))
(define-constant ERR_AMENITY_NOT_FOUND (err u1008))
(define-constant ERR_AMENITY_UNAVAILABLE (err u1009))
(define-constant ERR_PROPOSAL_STILL_ACTIVE (err u1010))
(define-constant ERR_ALREADY_FINALIZED (err u1011))
(define-constant ERR_NOT_ADMIN (err u1012))
(define-constant ERR_INVALID_INPUT (err u1013))

;; Proposal status values
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_PASSED u2)
(define-constant STATUS_REJECTED u3)

;; Proposal categories
(define-constant CATEGORY_BYLAW u1)
(define-constant CATEGORY_DUES u2)
(define-constant CATEGORY_AMENITY u3)

;; ============================================================================
;; DATA VARIABLES
;; ============================================================================

;; Auto-incrementing IDs
(define-data-var next-proposal-id uint u1)
(define-data-var next-amenity-id uint u1)

;; Association treasury balance (tracked internally)
(define-data-var treasury-balance uint u0)

;; Current quarterly dues amount (in microSTX)
(define-data-var dues-amount uint u1000000) ;; default 1 STX

;; Total member count
(define-data-var member-count uint u0)

;; Voting duration in blocks (~7 days at ~10 min/block)
(define-data-var voting-period uint u1008)

;; ============================================================================
;; DATA MAPS
;; ============================================================================

;; Board admins (can create proposals, add members, manage amenities)
(define-map admins principal bool)

;; Registered community members
(define-map members principal
  {
    joined-at: uint,          ;; block height when joined
    dues-paid-through: uint,  ;; block height through which dues are paid
    is-active: bool           ;; membership standing
  }
)

;; Governance proposals (bylaws, dues changes, amenity decisions)
(define-map proposals uint
  {
    proposer: principal,
    title: (string-ascii 80),
    description: (string-ascii 256),
    category: uint,           ;; CATEGORY_BYLAW | CATEGORY_DUES | CATEGORY_AMENITY
    new-value: uint,          ;; interpreted per category (e.g. new dues amount)
    status: uint,             ;; STATUS_ACTIVE | STATUS_PASSED | STATUS_REJECTED
    votes-for: uint,
    votes-against: uint,
    created-at: uint,         ;; block height
    end-height: uint          ;; voting deadline block height
  }
)

;; Track per-member votes on each proposal
(define-map votes { proposal-id: uint, voter: principal } bool)

;; Shared amenities (pool, gym, clubhouse, etc.)
(define-map amenities uint
  {
    name: (string-ascii 40),
    description: (string-ascii 120),
    is-available: bool,
    reserved-by: (optional principal),
    reservation-until: uint   ;; block height
  }
)

;; Dues payment ledger
(define-map payment-history { payer: principal, payment-id: uint } uint)
(define-map payment-count principal uint)

;; ============================================================================
;; PRIVATE FUNCTIONS
;; ============================================================================

;; Check if caller is an admin
(define-private (is-admin (caller principal))
  (default-to false (map-get? admins caller))
)

;; Check if caller is a registered member
(define-private (is-member (caller principal))
  (match (map-get? members caller)
    member (get is-active member)
    false
  )
)

;; Check if caller is admin or contract owner
(define-private (is-authorized (caller principal))
  (or (is-eq caller CONTRACT_OWNER) (is-admin caller))
)

;; ============================================================================
;; PUBLIC FUNCTIONS - ADMIN MANAGEMENT
;; ============================================================================

;; Add a new board admin (only contract owner)
(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set admins new-admin true)
    (ok true)
  )
)

;; Remove a board admin (only contract owner)
(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-delete admins admin)
    (ok true)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - MEMBERSHIP
;; ============================================================================

;; Admin registers a new community member
(define-public (add-member (new-member principal))
  (begin
    (asserts! (is-authorized tx-sender) ERR_NOT_ADMIN)
    (asserts! (is-none (map-get? members new-member)) ERR_ALREADY_MEMBER)
    (map-set members new-member {
      joined-at: stacks-block-height,
      dues-paid-through: stacks-block-height,
      is-active: true
    })
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

;; Admin deactivates a member
(define-public (deactivate-member (member principal))
  (let
    (
      (member-data (unwrap! (map-get? members member) ERR_NOT_MEMBER))
    )
    (asserts! (is-authorized tx-sender) ERR_NOT_ADMIN)
    (map-set members member (merge member-data { is-active: false }))
    (var-set member-count (- (var-get member-count) u1))
    (ok true)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - DUES GOVERNANCE
;; ============================================================================

;; Admin sets the current dues amount (microSTX)
(define-public (set-dues-amount (amount uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR_NOT_ADMIN)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (var-set dues-amount amount)
    (ok amount)
  )
)

;; Member pays their quarterly dues
(define-public (pay-dues)
  (let
    (
      (payer tx-sender)
      (amount (var-get dues-amount))
      (member-data (unwrap! (map-get? members payer) ERR_NOT_MEMBER))
      (current-count (default-to u0 (map-get? payment-count payer)))
      (period (var-get voting-period))
    )
    (asserts! (get is-active member-data) ERR_NOT_MEMBER)
    (try! (stx-transfer? amount payer (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    ;; Extend dues-paid-through by one voting period (~quarter)
    (map-set members payer
      (merge member-data { dues-paid-through: (+ stacks-block-height period) })
    )
    ;; Record payment
    (map-set payment-history { payer: payer, payment-id: (+ current-count u1) } amount)
    (map-set payment-count payer (+ current-count u1))
    (ok amount)
  )
)

;; Admin can withdraw from treasury
(define-public (withdraw-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-authorized tx-sender) ERR_NOT_ADMIN)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= amount (var-get treasury-balance)) ERR_INSUFFICIENT_BALANCE)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok amount)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - PROPOSALS & VOTING
;; ============================================================================

;; Any active member can create a proposal
(define-public (create-proposal
    (title (string-ascii 80))
    (description (string-ascii 256))
    (category uint)
    (new-value uint)
  )
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (end-height (+ stacks-block-height (var-get voting-period)))
    )
    (asserts! (is-member tx-sender) ERR_NOT_MEMBER)
    (asserts! (> (len title) u0) ERR_INVALID_INPUT)
    (asserts! (or (is-eq category CATEGORY_BYLAW)
                  (or (is-eq category CATEGORY_DUES)
                      (is-eq category CATEGORY_AMENITY))) ERR_INVALID_INPUT)
    (map-set proposals proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      category: category,
      new-value: new-value,
      status: STATUS_ACTIVE,
      votes-for: u0,
      votes-against: u0,
      created-at: stacks-block-height,
      end-height: end-height
    })
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Active member casts a vote on an open proposal
(define-public (vote (proposal-id uint) (in-favor bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
    (asserts! (is-member tx-sender) ERR_NOT_MEMBER)
    (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_VOTING_CLOSED)
    (asserts! (<= stacks-block-height (get end-height proposal)) ERR_VOTING_CLOSED)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
              ERR_ALREADY_VOTED)
    ;; Record vote
    (map-set votes { proposal-id: proposal-id, voter: tx-sender } in-favor)
    ;; Update tallies
    (if in-favor
      (map-set proposals proposal-id
        (merge proposal { votes-for: (+ (get votes-for proposal) u1) }))
      (map-set proposals proposal-id
        (merge proposal { votes-against: (+ (get votes-against proposal) u1) }))
    )
    (ok true)
  )
)

;; Finalize a proposal after voting period ends
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (passed (> (get votes-for proposal) (get votes-against proposal)))
    )
    (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_ALREADY_FINALIZED)
    (asserts! (> stacks-block-height (get end-height proposal)) ERR_PROPOSAL_STILL_ACTIVE)
    ;; Set final status
    (map-set proposals proposal-id
      (merge proposal {
        status: (if passed STATUS_PASSED STATUS_REJECTED)
      })
    )
    ;; If passed and category is DUES, auto-update dues amount
    (if (and passed (is-eq (get category proposal) CATEGORY_DUES))
      (var-set dues-amount (get new-value proposal))
      false
    )
    (ok passed)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - AMENITY MANAGEMENT
;; ============================================================================

;; Admin registers a shared amenity
(define-public (register-amenity
    (name (string-ascii 40))
    (description (string-ascii 120))
  )
  (let
    (
      (amenity-id (var-get next-amenity-id))
    )
    (asserts! (is-authorized tx-sender) ERR_NOT_ADMIN)
    (asserts! (> (len name) u0) ERR_INVALID_INPUT)
    (map-set amenities amenity-id {
      name: name,
      description: description,
      is-available: true,
      reserved-by: none,
      reservation-until: u0
    })
    (var-set next-amenity-id (+ amenity-id u1))
    (ok amenity-id)
  )
)

;; Member reserves an amenity for a number of blocks
(define-public (reserve-amenity (amenity-id uint) (duration uint))
  (let
    (
      (amenity (unwrap! (map-get? amenities amenity-id) ERR_AMENITY_NOT_FOUND))
    )
    (asserts! (is-member tx-sender) ERR_NOT_MEMBER)
    (asserts! (> duration u0) ERR_INVALID_INPUT)
    ;; Available if flagged available OR previous reservation expired
    (asserts! (or (get is-available amenity)
                  (< (get reservation-until amenity) stacks-block-height))
              ERR_AMENITY_UNAVAILABLE)
    (map-set amenities amenity-id
      (merge amenity {
        is-available: false,
        reserved-by: (some tx-sender),
        reservation-until: (+ stacks-block-height duration)
      })
    )
    (ok true)
  )
)

;; Release an amenity reservation (reserver or admin)
(define-public (release-amenity (amenity-id uint))
  (let
    (
      (amenity (unwrap! (map-get? amenities amenity-id) ERR_AMENITY_NOT_FOUND))
    )
    (asserts! (or (is-authorized tx-sender)
                  (is-eq (some tx-sender) (get reserved-by amenity)))
              ERR_UNAUTHORIZED)
    (map-set amenities amenity-id
      (merge amenity {
        is-available: true,
        reserved-by: none,
        reservation-until: u0
      })
    )
    (ok true)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - CONFIGURATION
;; ============================================================================

;; Admin updates the voting period (in blocks)
(define-public (set-voting-period (blocks uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR_NOT_ADMIN)
    (asserts! (> blocks u0) ERR_INVALID_INPUT)
    (var-set voting-period blocks)
    (ok blocks)
  )
)

;; ============================================================================
;; READ-ONLY FUNCTIONS
;; ============================================================================

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get member details
(define-read-only (get-member (member principal))
  (map-get? members member)
)

;; Get amenity details
(define-read-only (get-amenity (amenity-id uint))
  (map-get? amenities amenity-id)
)

;; Get current dues amount
(define-read-only (get-dues-amount)
  (var-get dues-amount)
)

;; Get treasury balance
(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

;; Get total member count
(define-read-only (get-member-count)
  (var-get member-count)
)

;; Get total proposal count
(define-read-only (get-proposal-count)
  (- (var-get next-proposal-id) u1)
)

;; Get total amenity count
(define-read-only (get-amenity-count)
  (- (var-get next-amenity-id) u1)
)

;; Check if a member has voted on a proposal
(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

;; Get the current voting period
(define-read-only (get-voting-period)
  (var-get voting-period)
)

;; Check if a principal is an admin
(define-read-only (is-board-admin (account principal))
  (is-admin account)
)

;; Check if a member's dues are current
(define-read-only (is-dues-current (member principal))
  (match (map-get? members member)
    member-data (>= (get dues-paid-through member-data) stacks-block-height)
    false
  )
)

;; Get a member's payment count
(define-read-only (get-payment-count (member principal))
  (default-to u0 (map-get? payment-count member))
)

;; AwardDAO - Industry Recognition Protocol
;; Nomination pools and community-driven winner selection mechanics
;; Written in Clarity 2+ for the Stacks blockchain

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-AWARD-NOT-FOUND        (err u101))
(define-constant ERR-AWARD-ALREADY-EXISTS   (err u102))
(define-constant ERR-NOMINATION-NOT-FOUND   (err u103))
(define-constant ERR-ALREADY-NOMINATED      (err u104))
(define-constant ERR-ALREADY-VOTED          (err u105))
(define-constant ERR-VOTING-CLOSED          (err u106))
(define-constant ERR-VOTING-OPEN            (err u107))
(define-constant ERR-NOMINATIONS-CLOSED     (err u108))
(define-constant ERR-NOMINATIONS-OPEN       (err u109))
(define-constant ERR-INVALID-PERIOD         (err u110))
(define-constant ERR-WINNER-ALREADY-SET     (err u111))
(define-constant ERR-NO-NOMINATIONS         (err u112))
(define-constant ERR-INSUFFICIENT-STAKE     (err u113))
(define-constant ERR-SELF-NOMINATION        (err u114))
(define-constant ERR-SELF-VOTE              (err u115))
(define-constant ERR-AWARD-FINALIZED        (err u116))
(define-constant ERR-INVALID-STRING         (err u117))
(define-constant ERR-MAX-NOMINATIONS        (err u118))
(define-constant ERR-NOT-NOMINEE            (err u119))
(define-constant ERR-TRANSFER-FAILED        (err u120))

;; Governance parameters
(define-constant MIN-NOMINATION-STAKE      u1000000)  ;; 1 STX in microSTX
(define-constant MIN-VOTING-STAKE          u500000)   ;; 0.5 STX in microSTX
(define-constant MAX-NOMINATIONS-PER-AWARD u50)
(define-constant MIN-NOMINATION-PERIOD     u144)      ;; ~1 day in blocks
(define-constant MIN-VOTING-PERIOD         u144)      ;; ~1 day in blocks
(define-constant MAX-PERIOD                u52560)    ;; ~1 year in blocks

;; Award states (encoded as uint)
;; u0 = NOMINATION_OPEN
;; u1 = VOTING_OPEN
;; u2 = FINALIZED
(define-constant STATE-NOMINATION-OPEN u0)
(define-constant STATE-VOTING-OPEN     u1)
(define-constant STATE-FINALIZED       u2)

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Global counters
(define-data-var award-id-nonce   uint u0)
(define-data-var nomination-nonce uint u0)

;; Award pool definition
(define-map awards
  { award-id: uint }
  {
    creator:              principal,
    name:                 (string-ascii 64),
    description:          (string-ascii 256),
    category:             (string-ascii 32),
    state:                uint,
    nomination-start:     uint,   ;; block height when nominations opened
    nomination-end:       uint,   ;; block height when nominations close
    voting-start:         uint,   ;; block height when voting opens
    voting-end:           uint,   ;; block height when voting closes
    prize-pool:           uint,   ;; total microSTX in prize pool
    nomination-count:     uint,
    winner-nomination-id: uint,   ;; 0 = no winner yet
    created-at:           uint
  }
)

;; Nomination record
(define-map nominations
  { nomination-id: uint }
  {
    award-id:    uint,
    nominee:     principal,
    nominator:   principal,
    title:       (string-ascii 64),
    description: (string-ascii 256),
    vote-count:  uint,
    stake:       uint,    ;; stake locked by nominator
    created-at:  uint
  }
)

;; Lookup: (award-id, nominee) -> nomination-id
(define-map award-nominee-to-nomination
  { award-id: uint, nominee: principal }
  { nomination-id: uint }
)

;; Lookup: (award-id, voter) -> vote record
(define-map voter-vote
  { award-id: uint, voter: principal }
  { nomination-id: uint, voted-at: uint }
)

;; Prize contributions per award per contributor
(define-map award-contributions
  { award-id: uint, contributor: principal }
  { amount: uint }
)

;; Nomination stake per nominator per award (used for refunds)
(define-map nominator-stake
  { award-id: uint, nominator: principal }
  { amount: uint, refunded: bool }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (get-award-or-err (award-id uint))
  (match (map-get? awards { award-id: award-id })
    award (ok award)
    ERR-AWARD-NOT-FOUND
  )
)

(define-private (get-nomination-or-err (nomination-id uint))
  (match (map-get? nominations { nomination-id: nomination-id })
    nom (ok nom)
    ERR-NOMINATION-NOT-FOUND
  )
)

(define-private (next-award-id)
  (let ((id (var-get award-id-nonce)))
    (var-set award-id-nonce (+ id u1))
    id
  )
)

(define-private (next-nomination-id)
  (let ((id (var-get nomination-nonce)))
    (var-set nomination-nonce (+ id u1))
    id
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - AWARD MANAGEMENT
;; ============================================================

;; Create a new award pool.
;; nom-duration  - number of blocks the nomination window stays open
;; vote-duration - number of blocks the voting window stays open
;; initial-prize - optional microSTX seed for the prize pool (0 = no seed)
(define-public (create-award
  (name          (string-ascii 64))
  (description   (string-ascii 256))
  (category      (string-ascii 32))
  (nom-duration  uint)
  (vote-duration uint)
  (initial-prize uint)
)
  (let
    (
      (award-id      (next-award-id))
      (current-block stacks-block-height)
      (nom-end       (+ current-block nom-duration))
      (vote-start    (+ current-block nom-duration))
      (vote-end      (+ current-block nom-duration vote-duration))
    )
    ;; Validate periods
    (asserts! (>= nom-duration  MIN-NOMINATION-PERIOD) ERR-INVALID-PERIOD)
    (asserts! (>= vote-duration MIN-VOTING-PERIOD)      ERR-INVALID-PERIOD)
    (asserts! (<= nom-duration  MAX-PERIOD)             ERR-INVALID-PERIOD)
    (asserts! (<= vote-duration MAX-PERIOD)             ERR-INVALID-PERIOD)

    ;; Handle optional initial prize contribution
    (if (> initial-prize u0)
      (begin
        (try! (stx-transfer? initial-prize tx-sender (as-contract tx-sender)))
        (map-set award-contributions
          { award-id: award-id, contributor: tx-sender }
          { amount: initial-prize }
        )
      )
      true
    )

    ;; Store award record
    (map-set awards
      { award-id: award-id }
      {
        creator:              tx-sender,
        name:                 name,
        description:          description,
        category:             category,
        state:                STATE-NOMINATION-OPEN,
        nomination-start:     current-block,
        nomination-end:       nom-end,
        voting-start:         vote-start,
        voting-end:           vote-end,
        prize-pool:           initial-prize,
        nomination-count:     u0,
        winner-nomination-id: u0,
        created-at:           current-block
      }
    )
    (ok award-id)
  )
)

;; Contribute additional STX to an award's prize pool (any time before finalization)
(define-public (contribute-to-prize (award-id uint) (amount uint))
  (let
    (
      (award (try! (get-award-or-err award-id)))
      (existing
        (default-to { amount: u0 }
          (map-get? award-contributions { award-id: award-id, contributor: tx-sender })
        )
      )
    )
    (asserts! (not (is-eq (get state award) STATE-FINALIZED)) ERR-AWARD-FINALIZED)
    (asserts! (> amount u0)                                    ERR-INSUFFICIENT-STAKE)

    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))

    (map-set award-contributions
      { award-id: award-id, contributor: tx-sender }
      { amount: (+ (get amount existing) amount) }
    )
    (map-set awards
      { award-id: award-id }
      (merge award { prize-pool: (+ (get prize-pool award) amount) })
    )
    (ok true)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - NOMINATIONS
;; ============================================================

;; Nominate a principal for an award.
;; Caller locks MIN-NOMINATION-STAKE which is returned after finalization.
(define-public (nominate
  (award-id    uint)
  (nominee     principal)
  (title       (string-ascii 64))
  (description (string-ascii 256))
)
  (let
    (
      (award         (try! (get-award-or-err award-id)))
      (nomination-id (next-nomination-id))
      (current-block stacks-block-height)
    )
    ;; State and timing checks
    (asserts! (is-eq (get state award) STATE-NOMINATION-OPEN) ERR-NOMINATIONS-CLOSED)
    (asserts! (<= current-block (get nomination-end award))   ERR-NOMINATIONS-CLOSED)
    (asserts! (>= current-block (get nomination-start award)) ERR-NOMINATIONS-CLOSED)

    ;; Business rule checks
    (asserts! (not (is-eq nominee tx-sender))                 ERR-SELF-NOMINATION)
    (asserts! (< (get nomination-count award) MAX-NOMINATIONS-PER-AWARD) ERR-MAX-NOMINATIONS)
    (asserts!
      (is-none (map-get? award-nominee-to-nomination { award-id: award-id, nominee: nominee }))
      ERR-ALREADY-NOMINATED
    )

    ;; Lock nomination stake
    (try! (stx-transfer? MIN-NOMINATION-STAKE tx-sender (as-contract tx-sender)))
    (map-set nominator-stake
      { award-id: award-id, nominator: tx-sender }
      { amount: MIN-NOMINATION-STAKE, refunded: false }
    )

    ;; Store nomination
    (map-set nominations
      { nomination-id: nomination-id }
      {
        award-id:    award-id,
        nominee:     nominee,
        nominator:   tx-sender,
        title:       title,
        description: description,
        vote-count:  u0,
        stake:       MIN-NOMINATION-STAKE,
        created-at:  current-block
      }
    )

    ;; Index nominee -> nomination-id
    (map-set award-nominee-to-nomination
      { award-id: award-id, nominee: nominee }
      { nomination-id: nomination-id }
    )

    ;; Bump nomination count on the award
    (map-set awards
      { award-id: award-id }
      (merge award { nomination-count: (+ (get nomination-count award) u1) })
    )
    (ok nomination-id)
  )
)

;; Permissionless transition: move award from nomination phase to voting phase.
;; Can be called by anyone once the nomination deadline has passed.
(define-public (open-voting (award-id uint))
  (let
    (
      (award         (try! (get-award-or-err award-id)))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get state award) STATE-NOMINATION-OPEN) ERR-VOTING-OPEN)
    (asserts! (> current-block (get nomination-end award))    ERR-NOMINATIONS-OPEN)
    (asserts! (> (get nomination-count award) u0)             ERR-NO-NOMINATIONS)

    (map-set awards
      { award-id: award-id }
      (merge award { state: STATE-VOTING-OPEN })
    )
    (ok true)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - VOTING
;; ============================================================

;; Cast a vote for a nomination.
;; A minimum balance of MIN-VOTING-STAKE is required (checked via round-trip transfer).
;; Each address may vote exactly once per award.
(define-public (vote (award-id uint) (nomination-id uint))
  (let
    (
      (award         (try! (get-award-or-err award-id)))
      (nomination    (try! (get-nomination-or-err nomination-id)))
      (current-block stacks-block-height)
    )
    ;; State and timing checks
    (asserts! (is-eq (get state award) STATE-VOTING-OPEN)      ERR-VOTING-CLOSED)
    (asserts! (<= current-block (get voting-end award))         ERR-VOTING-CLOSED)
    (asserts! (>= current-block (get voting-start award))       ERR-VOTING-CLOSED)

    ;; Nomination must belong to this award
    (asserts! (is-eq (get award-id nomination) award-id)        ERR-NOMINATION-NOT-FOUND)

    ;; Cannot vote for yourself
    (asserts! (not (is-eq (get nominee nomination) tx-sender))  ERR-SELF-VOTE)

    ;; One vote per address per award
    (asserts!
      (is-none (map-get? voter-vote { award-id: award-id, voter: tx-sender }))
      ERR-ALREADY-VOTED
    )

    ;; Proof-of-stake gating: verify voter holds MIN-VOTING-STAKE
    ;; Round-trip transfer (to contract then back) acts as balance verification
    (try! (stx-transfer? MIN-VOTING-STAKE tx-sender (as-contract tx-sender)))
    (try! (as-contract (stx-transfer? MIN-VOTING-STAKE tx-sender tx-sender)))

    ;; Record vote
    (map-set voter-vote
      { award-id: award-id, voter: tx-sender }
      { nomination-id: nomination-id, voted-at: current-block }
    )

    ;; Increment vote count on the nomination
    (map-set nominations
      { nomination-id: nomination-id }
      (merge nomination { vote-count: (+ (get vote-count nomination) u1) })
    )
    (ok true)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - FINALIZATION
;; ============================================================

;; Permissionless finalization: declare a winner and pay out the prize pool.
;; Caller supplies the claimed winning nomination-id. The contract verifies it
;; belongs to this award. Off-chain tallying determines who has the most votes;
;; anyone can submit the result after voting ends.
(define-public (finalize-award (award-id uint) (claimed-winner-id uint))
  (let
    (
      (award         (try! (get-award-or-err award-id)))
      (winner-nom    (try! (get-nomination-or-err claimed-winner-id)))
      (current-block stacks-block-height)
    )
    ;; Must still be in voting state (not yet finalized)
    (asserts! (is-eq (get state award) STATE-VOTING-OPEN)  ERR-VOTING-CLOSED)
    ;; Voting window must have closed
    (asserts! (> current-block (get voting-end award))      ERR-VOTING-OPEN)
    ;; Claimed winner must belong to this award
    (asserts! (is-eq (get award-id winner-nom) award-id)    ERR-NOT-NOMINEE)
    ;; Guard against double-finalization
    (asserts! (is-eq (get winner-nomination-id award) u0)   ERR-WINNER-ALREADY-SET)

    ;; Update award: mark finalized and record winner
    (map-set awards
      { award-id: award-id }
      (merge award {
        state:                STATE-FINALIZED,
        winner-nomination-id: claimed-winner-id
      })
    )

    ;; Pay out the prize pool to the winner
    (let ((prize (get prize-pool award)))
      (if (> prize u0)
        (try! (as-contract
          (stx-transfer? prize tx-sender (get nominee winner-nom))
        ))
        true
      )
    )
    (ok claimed-winner-id)
  )
)

;; Reclaim nomination stake after the award has been finalized.
;; Each nominator may reclaim their own locked stake exactly once.
(define-public (reclaim-stake (award-id uint))
  (let
    (
      (award (try! (get-award-or-err award-id)))
      (stake-record
        (unwrap!
          (map-get? nominator-stake { award-id: award-id, nominator: tx-sender })
          ERR-INSUFFICIENT-STAKE
        )
      )
    )
    ;; Award must be finalized before stake can be reclaimed
    (asserts! (is-eq (get state award) STATE-FINALIZED) ERR-VOTING-OPEN)
    ;; Prevent double-reclaim
    (asserts! (not (get refunded stake-record))          ERR-TRANSFER-FAILED)

    ;; Mark refunded first (checks-effects-interactions pattern)
    (map-set nominator-stake
      { award-id: award-id, nominator: tx-sender }
      (merge stake-record { refunded: true })
    )

    ;; Return the locked stake to the nominator
    (try! (as-contract
      (stx-transfer? (get amount stake-record) tx-sender tx-sender)
    ))
    (ok (get amount stake-record))
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - CREATOR ADMIN
;; ============================================================

;; Award creator can extend the nomination deadline (before voting opens)
(define-public (extend-nomination-period (award-id uint) (extra-blocks uint))
  (let ((award (try! (get-award-or-err award-id))))
    (asserts! (is-eq tx-sender (get creator award))             ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state award) STATE-NOMINATION-OPEN)   ERR-NOMINATIONS-CLOSED)
    (asserts! (<= extra-blocks MAX-PERIOD)                       ERR-INVALID-PERIOD)

    (map-set awards
      { award-id: award-id }
      (merge award {
        nomination-end: (+ (get nomination-end award) extra-blocks),
        voting-start:   (+ (get voting-start award)   extra-blocks),
        voting-end:     (+ (get voting-end award)     extra-blocks)
      })
    )
    (ok true)
  )
)

;; Award creator can extend the voting deadline (while voting is still open)
(define-public (extend-voting-period (award-id uint) (extra-blocks uint))
  (let ((award (try! (get-award-or-err award-id))))
    (asserts! (is-eq tx-sender (get creator award))          ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state award) STATE-VOTING-OPEN)    ERR-VOTING-CLOSED)
    (asserts! (<= extra-blocks MAX-PERIOD)                    ERR-INVALID-PERIOD)

    (map-set awards
      { award-id: award-id }
      (merge award { voting-end: (+ (get voting-end award) extra-blocks) })
    )
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-award (award-id uint))
  (map-get? awards { award-id: award-id })
)

(define-read-only (get-nomination (nomination-id uint))
  (map-get? nominations { nomination-id: nomination-id })
)

;; Look up a nomination by the nominee's principal rather than its ID
(define-read-only (get-nomination-by-nominee (award-id uint) (nominee principal))
  (match (map-get? award-nominee-to-nomination { award-id: award-id, nominee: nominee })
    lookup (map-get? nominations { nomination-id: (get nomination-id lookup) })
    none
  )
)

(define-read-only (get-voter-vote (award-id uint) (voter principal))
  (map-get? voter-vote { award-id: award-id, voter: voter })
)

(define-read-only (get-contribution (award-id uint) (contributor principal))
  (map-get? award-contributions { award-id: award-id, contributor: contributor })
)

(define-read-only (get-nominator-stake (award-id uint) (nominator principal))
  (map-get? nominator-stake { award-id: award-id, nominator: nominator })
)

(define-read-only (get-award-count)
  (var-get award-id-nonce)
)

(define-read-only (get-nomination-count-global)
  (var-get nomination-nonce)
)

;; Returns true if the nomination window is currently open
(define-read-only (is-nomination-open (award-id uint))
  (match (map-get? awards { award-id: award-id })
    award
      (and
        (is-eq (get state award) STATE-NOMINATION-OPEN)
        (<= stacks-block-height (get nomination-end award))
        (>= stacks-block-height (get nomination-start award))
      )
    false
  )
)

;; Returns true if the voting window is currently open
(define-read-only (is-voting-open (award-id uint))
  (match (map-get? awards { award-id: award-id })
    award
      (and
        (is-eq (get state award) STATE-VOTING-OPEN)
        (<= stacks-block-height (get voting-end award))
        (>= stacks-block-height (get voting-start award))
      )
    false
  )
)

;; Returns the winning nomination record for a finalized award, or none
(define-read-only (get-winner (award-id uint))
  (match (map-get? awards { award-id: award-id })
    award
      (if (is-eq (get state award) STATE-FINALIZED)
        (map-get? nominations { nomination-id: (get winner-nomination-id award) })
        none
      )
    none
  )
)

;; Returns the vote count for a given nomination-id
(define-read-only (get-vote-count (nomination-id uint))
  (match (map-get? nominations { nomination-id: nomination-id })
    nom (get vote-count nom)
    u0
  )
)

;; Returns a human-readable state label for an award
(define-read-only (get-award-state (award-id uint))
  (match (map-get? awards { award-id: award-id })
    award
      (if (is-eq (get state award) STATE-NOMINATION-OPEN)
        (ok "nomination-open")
        (if (is-eq (get state award) STATE-VOTING-OPEN)
          (ok "voting-open")
          (ok "finalized")
        )
      )
    ERR-AWARD-NOT-FOUND
  )
)

;; Returns the total prize pool for an award in microSTX
(define-read-only (get-prize-pool (award-id uint))
  (match (map-get? awards { award-id: award-id })
    award (ok (get prize-pool award))
    ERR-AWARD-NOT-FOUND
  )
)

;; Returns true if the voter has already cast a vote in this award
(define-read-only (has-voted (award-id uint) (voter principal))
  (is-some (map-get? voter-vote { award-id: award-id, voter: voter }))
)

;; Returns true if the principal is already nominated in this award
(define-read-only (is-nominated (award-id uint) (nominee principal))
  (is-some (map-get? award-nominee-to-nomination { award-id: award-id, nominee: nominee }))
)

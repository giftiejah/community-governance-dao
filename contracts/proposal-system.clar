;; proposal-system
;; Smart contract for submitting and tracking governance proposals

;; Constants
(define-constant CONTRACT-ADMIN tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u5001))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u5002))
(define-constant ERR-INVALID-STATUS (err u5003))
(define-constant ERR-INVALID-PARAMS (err u5004))
(define-constant ERR-NOT-AUTHOR (err u5005))
(define-constant ERR-ALREADY-EXISTS (err u5006))

;; Proposal statuses
(define-constant STATUS-DRAFT u0)
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-APPROVED u2)
(define-constant STATUS-REJECTED u3)
(define-constant STATUS-CANCELLED u4)
(define-constant STATUS-EXECUTED u5)

;; Data Vars
(define-data-var proposal-id-counter uint u0)
(define-data-var contract-paused bool false)
(define-data-var min-quorum uint u10)
(define-data-var min-threshold uint u50)

;; Data Maps
(define-map proposals
  { proposal-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 500),
    author: principal,
    category: (string-ascii 50),
    requested-budget: uint,
    status: uint,
    voting-start: uint,
    voting-end: uint,
    yes-votes: uint,
    no-votes: uint,
    abstain-votes: uint,
    quorum-target: uint,
    threshold-target: uint,
    created-at: uint,
    updated-at: uint
  }
)

(define-map proposal-history
  { proposal-id: uint, index: uint }
  {
    actor: principal,
    action: (string-ascii 50),
    note: (string-ascii 200)
  }
)

(define-map authors
  { author: principal }
  { proposals: uint, executed: uint, cancelled: uint }
)

;; Public Functions

(define-public (submit-proposal
  (title (string-ascii 200))
  (description (string-ascii 500))
  (category (string-ascii 50))
  (requested-budget uint)
  (voting-duration uint)
  )
  (let
    (
      (new-id (+ (var-get proposal-id-counter) u1))
      (now u1000)
      (quorum (var-get min-quorum))
      (threshold (var-get min-threshold))
    )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (asserts! (> voting-duration u0) ERR-INVALID-PARAMS)

    (map-set proposals { proposal-id: new-id }
      {
        title: title,
        description: description,
        author: tx-sender,
        category: category,
        requested-budget: requested-budget,
        status: STATUS-DRAFT,
        voting-start: u0,
        voting-end: u0,
        yes-votes: u0,
        no-votes: u0,
        abstain-votes: u0,
        quorum-target: quorum,
        threshold-target: threshold,
        created-at: now,
        updated-at: now
      }
    )

    (record-history new-id tx-sender "submit" "proposal submitted")
    (update-author-stats tx-sender u1 u0 u0)

    (var-set proposal-id-counter new-id)
    (ok new-id)
  )
)

(define-public (update-proposal
  (proposal-id uint)
  (new-title (string-ascii 200))
  (new-description (string-ascii 500))
  (new-category (string-ascii 50))
  (new-budget uint))
  (let
    (
      (p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (is-eq (get author p) tx-sender) ERR-NOT-AUTHOR)
    (asserts! (is-eq (get status p) STATUS-DRAFT) ERR-INVALID-STATUS)

    (map-set proposals { proposal-id: proposal-id }
      (merge p {
        title: new-title,
        description: new-description,
        category: new-category,
        requested-budget: new-budget,
        updated-at: (+ (get updated-at p) u1)
      })
    )

    (record-history proposal-id tx-sender "update" "proposal updated")
    (ok true)
  )
)

(define-public (activate-proposal (proposal-id uint) (start uint) (end uint))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND)))
    (asserts! (is-eq (get author p) tx-sender) ERR-NOT-AUTHOR)
    (asserts! (is-eq (get status p) STATUS-DRAFT) ERR-INVALID-STATUS)
    (asserts! (and (> end start) (> start u0)) ERR-INVALID-PARAMS)

    (map-set proposals { proposal-id: proposal-id }
      (merge p { status: STATUS-ACTIVE, voting-start: start, voting-end: end, updated-at: (+ (get updated-at p) u1) })
    )

    (record-history proposal-id tx-sender "activate" "voting opened")
    (ok true)
  )
)

(define-public (cancel-proposal (proposal-id uint) (note (string-ascii 200)))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND)))
    (asserts! (is-eq (get author p) tx-sender) ERR-NOT-AUTHOR)
    (asserts! (or (is-eq (get status p) STATUS-DRAFT) (is-eq (get status p) STATUS-ACTIVE)) ERR-INVALID-STATUS)

    (map-set proposals { proposal-id: proposal-id }
      (merge p { status: STATUS-CANCELLED, updated-at: (+ (get updated-at p) u1) })
    )

    (update-author-stats tx-sender u0 u0 u1)
    (record-history proposal-id tx-sender "cancel" note)
    (ok true)
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND)))
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (let
      (
        (total (+ (+ (get yes-votes p) (get no-votes p)) (get abstain-votes p)))
        (meets-quorum (>= total (get quorum-target p)))
        (approval (if (> total u0) (/ (* (get yes-votes p) u100) total) u0))
        (approved (and meets-quorum (>= approval (get threshold-target p))))
      )
      (map-set proposals { proposal-id: proposal-id }
        (merge p { status: (if approved STATUS-APPROVED STATUS-REJECTED), updated-at: (+ (get updated-at p) u1) })
      )
      (record-history proposal-id tx-sender "finalize" "proposal finalized")
      (ok approved)
    )
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND)))
    (asserts! (is-eq (get status p) STATUS-APPROVED) ERR-INVALID-STATUS)

    (map-set proposals { proposal-id: proposal-id }
      (merge p { status: STATUS-EXECUTED, updated-at: (+ (get updated-at p) u1) })
    )

    (update-author-stats (get author p) u0 u1 u0)
    (record-history proposal-id tx-sender "execute" "proposal executed")
    (ok true)
  )
)

(define-public (tally-votes (proposal-id uint) (yes uint) (no uint) (abstain uint))
  (let ((p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND)))
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-INVALID-STATUS)

    (map-set proposals { proposal-id: proposal-id }
      (merge p { yes-votes: (+ (get yes-votes p) yes), no-votes: (+ (get no-votes p) no), abstain-votes: (+ (get abstain-votes p) abstain), updated-at: (+ (get updated-at p) u1) })
    )

    (record-history proposal-id tx-sender "tally" "votes tallied")
    (ok true)
  )
)

(define-public (update-config (new-quorum uint) (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-ADMIN) ERR-NOT-AUTHORIZED)
    (asserts! (and (> new-quorum u0) (<= new-quorum u100)) ERR-INVALID-PARAMS)
    (asserts! (and (> new-threshold u0) (<= new-threshold u100)) ERR-INVALID-PARAMS)
    (var-set min-quorum new-quorum)
    (var-set min-threshold new-threshold)
    (ok true)
  )
)

(define-public (toggle-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-ADMIN) ERR-NOT-AUTHORIZED)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

;; Read-only
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-proposal-counter)
  (var-get proposal-id-counter)
)

(define-read-only (is-paused)
  (var-get contract-paused)
)

(define-read-only (get-author-stats (author principal))
  (map-get? authors { author: author })
)

;; Private helpers
(define-private (record-history (proposal-id uint) (actor principal) (action (string-ascii 50)) (note (string-ascii 200)))
  (let ((idx (count-history proposal-id)))
    (map-set proposal-history { proposal-id: proposal-id, index: idx }
      { actor: actor, action: action, note: note }
    )
  )
)

(define-private (count-history (proposal-id uint))
  ;; naive counter derived from yes-votes as a monotonically increasing field surrogate
  (match (map-get? proposals { proposal-id: proposal-id })
    p (+ (get yes-votes p) (get no-votes p))
    u0
  )
)

(define-private (update-author-stats (author principal) (p-inc uint) (e-inc uint) (c-inc uint))
  (let ((cur (default-to { proposals: u0, executed: u0, cancelled: u0 } (map-get? authors { author: author }))))
    (map-set authors { author: author }
      { proposals: (+ (get proposals cur) p-inc), executed: (+ (get executed cur) e-inc), cancelled: (+ (get cancelled cur) c-inc) }
    )
  )
)


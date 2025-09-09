;; voting-mechanism
;; Smart contract to handle community voting and consensus

;; Constants
(define-constant CONTRACT-ADMIN tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u6001))
(define-constant ERR-PROPOSAL-CLOSED (err u6002))
(define-constant ERR-ALREADY-VOTED (err u6003))
(define-constant ERR-NOT-MEMBER (err u6004))
(define-constant ERR-INVALID-PARAMS (err u6005))

(define-constant VOTE-YES u1)
(define-constant VOTE-NO u2)
(define-constant VOTE-ABSTAIN u3)

;; Data Vars
(define-data-var contract-paused bool false)

;; Data Maps
(define-map members
  { who: principal }
  { weight: uint, joined-at: uint, active: bool }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { choice: uint, weight: uint }
)

(define-map proposal-windows
  { proposal-id: uint }
  { start: uint, end: uint, open: bool }
)

(define-map proposal-totals
  { proposal-id: uint }
  { yes: uint, no: uint, abstain: uint }
)

;; Public functions

(define-public (join (weight uint))
  (let ((now u1000))
    (asserts! (and (> weight u0) (<= weight u1000)) ERR-INVALID-PARAMS)
    (map-set members { who: tx-sender } { weight: weight, joined-at: now, active: true })
    (ok true)
  )
)

(define-public (leave)
  (begin
    (asserts! (is-some (map-get? members { who: tx-sender })) ERR-NOT-MEMBER)
    (map-set members { who: tx-sender } (merge (default-to { weight: u0, joined-at: u0, active: false } (map-get? members { who: tx-sender })) { active: false }))
    (ok true)
  )
)

(define-public (open-voting (proposal-id uint) (start uint) (end uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-ADMIN) ERR-NOT-AUTHORIZED)
    (asserts! (and (> end start) (> start u0)) ERR-INVALID-PARAMS)
    (map-set proposal-windows { proposal-id: proposal-id } { start: start, end: end, open: true })
    (map-set proposal-totals { proposal-id: proposal-id } { yes: u0, no: u0, abstain: u0 })
    (ok true)
  )
)

(define-public (cast-vote (proposal-id uint) (choice uint))
  (let
    (
      (m (unwrap! (map-get? members { who: tx-sender }) ERR-NOT-MEMBER))
      (w (unwrap! (map-get? proposal-windows { proposal-id: proposal-id }) ERR-PROPOSAL-CLOSED))
      (already (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! (get active m) ERR-NOT-MEMBER)
    (asserts! (and (>= choice VOTE-YES) (<= choice VOTE-ABSTAIN)) ERR-INVALID-PARAMS)
    (asserts! (get open w) ERR-PROPOSAL-CLOSED)
    (asserts! (is-none already) ERR-ALREADY-VOTED)

    (map-set votes { proposal-id: proposal-id, voter: tx-sender } { choice: choice, weight: (get weight m) })

    (let ((tot (default-to { yes: u0, no: u0, abstain: u0 } (map-get? proposal-totals { proposal-id: proposal-id }))))
      (map-set proposal-totals { proposal-id: proposal-id }
        (merge tot {
          yes: (+ (get yes tot) (if (is-eq choice VOTE-YES) (get weight m) u0)),
          no: (+ (get no tot) (if (is-eq choice VOTE-NO) (get weight m) u0)),
          abstain: (+ (get abstain tot) (if (is-eq choice VOTE-ABSTAIN) (get weight m) u0))
        })
      )
    )

    (ok true)
  )
)

(define-public (close-voting (proposal-id uint))
  (let ((w (unwrap! (map-get? proposal-windows { proposal-id: proposal-id }) ERR-PROPOSAL-CLOSED)))
    (asserts! (is-eq tx-sender CONTRACT-ADMIN) ERR-NOT-AUTHORIZED)
    (asserts! (get open w) ERR-PROPOSAL-CLOSED)
    (map-set proposal-windows { proposal-id: proposal-id } (merge w { open: false }))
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
(define-read-only (get-member (who principal))
  (map-get? members { who: who })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-proposal-window (proposal-id uint))
  (map-get? proposal-windows { proposal-id: proposal-id })
)

(define-read-only (get-totals (proposal-id uint))
  (map-get? proposal-totals { proposal-id: proposal-id })
)


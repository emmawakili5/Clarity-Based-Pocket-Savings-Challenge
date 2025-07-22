(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-challenge-not-active (err u104))
(define-constant err-early-withdrawal (err u105))
(define-constant err-invalid-amount (err u106))

(define-data-var challenge-fee uint u10000)
(define-data-var penalty-rate uint u20)
(define-data-var min-deposit uint u1000000)

(define-map challenges
  { participant: principal }
  {
    total-saved: uint,
    target-amount: uint,
    start-block: uint,
    duration-blocks: uint,
    frequency: uint,
    last-deposit-block: uint,
    is-active: bool,
    penalty-paid: uint
  }
)

(define-map deposits
  { participant: principal, deposit-id: uint }
  {
    amount: uint,
    block-height: uint,
    locked-until: uint
  }
)

(define-map participant-deposit-count
  { participant: principal }
  { count: uint }
)

(define-public (start-challenge (target uint) (duration uint) (frequency uint))
  (let (
    (participant tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (>= target (var-get min-deposit)) err-invalid-amount)
    (asserts! (> duration u0) err-invalid-amount)
    (asserts! (> frequency u0) err-invalid-amount)
    (asserts! (is-none (map-get? challenges { participant: participant })) err-already-exists)
    
    (try! (stx-transfer? (var-get challenge-fee) participant contract-owner))
    
    (map-set challenges
      { participant: participant }
      {
        total-saved: u0,
        target-amount: target,
        start-block: current-block,
        duration-blocks: duration,
        frequency: frequency,
        last-deposit-block: u0,
        is-active: true,
        penalty-paid: u0
      }
    )
    
    (map-set participant-deposit-count
      { participant: participant }
      { count: u0 }
    )
    
    (ok true)
  )
)

(define-public (make-deposit (amount uint))
  (let (
    (participant tx-sender)
    (current-block stacks-block-height)
    (challenge-data (unwrap! (map-get? challenges { participant: participant }) err-not-found))
    (deposit-count (default-to { count: u0 } (map-get? participant-deposit-count { participant: participant })))
    (new-count (+ (get count deposit-count) u1))
    (lock-duration (get frequency challenge-data))
  )
    (asserts! (get is-active challenge-data) err-challenge-not-active)
    (asserts! (>= amount (var-get min-deposit)) err-invalid-amount)
    (asserts! (<= (+ current-block (get duration-blocks challenge-data)) 
                  (+ (get start-block challenge-data) (get duration-blocks challenge-data))) err-challenge-not-active)
    
    (try! (stx-transfer? amount participant (as-contract tx-sender)))
    
    (map-set deposits
      { participant: participant, deposit-id: new-count }
      {
        amount: amount,
        block-height: current-block,
        locked-until: (+ current-block lock-duration)
      }
    )
    
    (map-set participant-deposit-count
      { participant: participant }
      { count: new-count }
    )
    
    (map-set challenges
      { participant: participant }
      (merge challenge-data {
        total-saved: (+ (get total-saved challenge-data) amount),
        last-deposit-block: current-block
      })
    )
    
    (ok new-count)
  )
)

(define-public (withdraw-deposit (deposit-id uint))
  (let (
    (participant tx-sender)
    (current-block stacks-block-height)
    (deposit-data (unwrap! (map-get? deposits { participant: participant, deposit-id: deposit-id }) err-not-found))
    (challenge-data (unwrap! (map-get? challenges { participant: participant }) err-not-found))
    (locked-until (get locked-until deposit-data))
    (amount (get amount deposit-data))
    (is-early (< current-block locked-until))
    (penalty-amount (if is-early (/ (* amount (var-get penalty-rate)) u100) u0))
    (withdrawal-amount (- amount penalty-amount))
  )
    (asserts! (get is-active challenge-data) err-challenge-not-active)
    
    (if is-early
      (begin
        (map-set challenges
          { participant: participant }
          (merge challenge-data {
            penalty-paid: (+ (get penalty-paid challenge-data) penalty-amount)
          })
        )
        (and (> penalty-amount u0) (try! (as-contract (stx-transfer? penalty-amount tx-sender contract-owner))))
      )
      true
    )
    
    (map-delete deposits { participant: participant, deposit-id: deposit-id })
    
    (try! (as-contract (stx-transfer? withdrawal-amount tx-sender participant)))
    
    (ok withdrawal-amount)
  )
)

(define-public (complete-challenge)
  (let (
    (participant tx-sender)
    (current-block stacks-block-height)
    (challenge-data (unwrap! (map-get? challenges { participant: participant }) err-not-found))
    (target-met (>= (get total-saved challenge-data) (get target-amount challenge-data)))
    (duration-complete (>= current-block (+ (get start-block challenge-data) (get duration-blocks challenge-data))))
  )
    (asserts! (get is-active challenge-data) err-challenge-not-active)
    (asserts! (or target-met duration-complete) err-challenge-not-active)
    
    (map-set challenges
      { participant: participant }
      (merge challenge-data { is-active: false })
    )
    
    (ok target-met)
  )
)

(define-read-only (get-challenge (participant principal))
  (map-get? challenges { participant: participant })
)

(define-read-only (get-deposit (participant principal) (deposit-id uint))
  (map-get? deposits { participant: participant, deposit-id: deposit-id })
)

(define-read-only (get-deposit-count (participant principal))
  (default-to { count: u0 } (map-get? participant-deposit-count { participant: participant }))
)

(define-read-only (get-challenge-progress (participant principal))
  (match (map-get? challenges { participant: participant })
    challenge-data
    (let (
      (current-block stacks-block-height)
      (progress-pct (/ (* (get total-saved challenge-data) u100) (get target-amount challenge-data)))
      (blocks-remaining (if (> (+ (get start-block challenge-data) (get duration-blocks challenge-data)) current-block)
                          (- (+ (get start-block challenge-data) (get duration-blocks challenge-data)) current-block)
                          u0))
    )
      (ok {
        progress-percentage: progress-pct,
        blocks-remaining: blocks-remaining,
        is-complete: (>= (get total-saved challenge-data) (get target-amount challenge-data))
      })
    )
    err-not-found
  )
)

(define-public (set-challenge-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set challenge-fee new-fee)
    (ok true)
  )
)

(define-public (set-penalty-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u50) err-invalid-amount)
    (var-set penalty-rate new-rate)
    (ok true)
  )
)

(define-public (set-min-deposit (new-min uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set min-deposit new-min)
    (ok true)
  )
)

(define-read-only (get-contract-settings)
  {
    challenge-fee: (var-get challenge-fee),
    penalty-rate: (var-get penalty-rate),
    min-deposit: (var-get min-deposit),
    owner: contract-owner
  }
)

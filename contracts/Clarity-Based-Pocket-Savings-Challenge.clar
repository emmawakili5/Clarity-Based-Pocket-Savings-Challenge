(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-challenge-not-active (err u104))
(define-constant err-early-withdrawal (err u105))
(define-constant err-invalid-amount (err u106))

(define-constant err-invalid-buddy (err u107))
(define-constant err-boost-active (err u108))
(define-constant err-not-authorized (err u109))

(define-constant max-streak-bonus u50)
(define-constant streak-threshold u7)

(define-constant milestone-25 u25)
(define-constant milestone-50 u50)
(define-constant milestone-75 u75)
(define-constant milestone-100 u100)
(define-constant reward-percentage u5)

(define-data-var reward-pool-balance uint u0)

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


(define-map buddy-relationships
  { participant: principal }
  { buddy: (optional principal), buddy-approved: bool }
)

(define-map active-boosts
  { participant: principal }
  { boosted-by: principal, expires-block: uint }
)

(define-public (nominate-buddy (buddy-principal principal))
  (let (
    (participant tx-sender)
  )
    (asserts! (not (is-eq participant buddy-principal)) err-invalid-buddy)
    (asserts! (is-some (map-get? challenges { participant: participant })) err-not-found)
    
    (map-set buddy-relationships
      { participant: participant }
      { buddy: (some buddy-principal), buddy-approved: false }
    )
    
    (ok true)
  )
)

(define-public (approve-buddy-role (participant-principal principal))
  (let (
    (buddy tx-sender)
    (relationship (unwrap! (map-get? buddy-relationships { participant: participant-principal }) err-not-found))
  )
    (asserts! (is-eq (unwrap! (get buddy relationship) err-invalid-buddy) buddy) err-not-authorized)
    
    (map-set buddy-relationships
      { participant: participant-principal }
      (merge relationship { buddy-approved: true })
    )
    
    (ok true)
  )
)

(define-public (buddy-boost (participant-principal principal) (duration-blocks uint))
  (let (
    (buddy tx-sender)
    (current-block stacks-block-height)
    (relationship (unwrap! (map-get? buddy-relationships { participant: participant-principal }) err-not-found))
  )
    (asserts! (get buddy-approved relationship) err-not-authorized)
    (asserts! (is-eq (unwrap! (get buddy relationship) err-invalid-buddy) buddy) err-not-authorized)
    (asserts! (is-none (map-get? active-boosts { participant: participant-principal })) err-boost-active)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    (asserts! (<= duration-blocks u1008) err-invalid-amount)
    
    (map-set active-boosts
      { participant: participant-principal }
      { boosted-by: buddy, expires-block: (+ current-block duration-blocks) }
    )
    
    (ok (+ current-block duration-blocks))
  )
)

(define-read-only (get-buddy-status (participant principal))
  (let (
    (relationship (map-get? buddy-relationships { participant: participant }))
    (active-boost (map-get? active-boosts { participant: participant }))
  )
    {
      buddy-relationship: relationship,
      active-boost: active-boost,
      is-boost-active: (and 
        (is-some active-boost)
        (> (get expires-block (unwrap-panic active-boost)) stacks-block-height)
      )
    }
  )
)


(define-map participant-streaks
  { participant: principal }
  {
    current-streak: uint,
    longest-streak: uint,
    last-streak-block: uint,
    bonus-earned: uint
  }
)

(define-read-only (get-streak-data (participant principal))
  (default-to 
    { current-streak: u0, longest-streak: u0, last-streak-block: u0, bonus-earned: u0 }
    (map-get? participant-streaks { participant: participant })
  )
)

(define-read-only (calculate-streak-bonus (participant principal))
  (let (
    (streak-data (get-streak-data participant))
    (current-streak (get current-streak streak-data))
  )
    (if (>= current-streak streak-threshold)
      (if (>= max-streak-bonus (/ (* current-streak u5) u1))
        max-streak-bonus
       (/ (* current-streak u5) u1))
      u0
    )
  )
)

(define-private (update-streak (participant principal) (current-block uint))
  (let (
    (challenge-data (unwrap-panic (map-get? challenges { participant: participant })))
    (streak-data (get-streak-data participant))
    (frequency (get frequency challenge-data))
    (last-block (get last-streak-block streak-data))
    (expected-next (+ last-block frequency))
    (is-on-time (<= current-block (+ expected-next (/ frequency u4))))
    (new-streak (if (and (> last-block u0) is-on-time)
                   (+ (get current-streak streak-data) u1)
                   u1))
    (new-longest (if (> new-streak (get longest-streak streak-data))
                    new-streak
                    (get longest-streak streak-data)))
  )
    (map-set participant-streaks
      { participant: participant }
      {
        current-streak: new-streak,
        longest-streak: new-longest,
        last-streak-block: current-block,
        bonus-earned: (+ (get bonus-earned streak-data) (calculate-streak-bonus participant))
      }
    )
    new-streak
  )
)

(define-public (get-streak-adjusted-penalty (participant principal) (base-penalty uint))
  (let (
    (streak-bonus (calculate-streak-bonus participant))
    (adjusted-rate (if (> streak-bonus u0)
                     (let ((reduced-rate (- (var-get penalty-rate) streak-bonus)))
                       (if (> reduced-rate u5) reduced-rate u5))
                     (var-get penalty-rate)))
  )
    (ok (/ (* base-penalty adjusted-rate) (var-get penalty-rate)))
  )
)


(define-map milestone-claims
  { participant: principal }
  {
    claimed-25: bool,
    claimed-50: bool,
    claimed-75: bool,
    claimed-100: bool
  }
)

(define-read-only (get-reward-pool-balance)
  (var-get reward-pool-balance)
)

(define-read-only (get-milestone-status (participant principal))
  (default-to
    { claimed-25: false, claimed-50: false, claimed-75: false, claimed-100: false }
    (map-get? milestone-claims { participant: participant })
  )
)

(define-private (calculate-milestone-reward (target-amount uint))
  (/ (* target-amount reward-percentage) u100)
)

(define-read-only (check-eligible-milestone (participant principal))
  (match (map-get? challenges { participant: participant })
    challenge-data
    (let (
      (progress-pct (/ (* (get total-saved challenge-data) u100) (get target-amount challenge-data)))
      (claims (get-milestone-status participant))
    )
      (if (and (>= progress-pct milestone-100) (not (get claimed-100 claims)))
        (some milestone-100)
        (if (and (>= progress-pct milestone-75) (not (get claimed-75 claims)))
          (some milestone-75)
          (if (and (>= progress-pct milestone-50) (not (get claimed-50 claims)))
            (some milestone-50)
            (if (and (>= progress-pct milestone-25) (not (get claimed-25 claims)))
              (some milestone-25)
              none
            )
          )
        )
      )
    )
    none
  )
)

(define-public (claim-milestone-reward)
  (let (
    (participant tx-sender)
    (eligible-milestone (unwrap! (check-eligible-milestone participant) err-not-found))
    (challenge-data (unwrap! (map-get? challenges { participant: participant }) err-not-found))
    (reward-amount (calculate-milestone-reward (get target-amount challenge-data)))
    (claims (get-milestone-status participant))
    (pool-balance (var-get reward-pool-balance))
  )
    (asserts! (get is-active challenge-data) err-challenge-not-active)
    (asserts! (>= pool-balance reward-amount) err-insufficient-balance)
    
    (var-set reward-pool-balance (- pool-balance reward-amount))
    
    (map-set milestone-claims
      { participant: participant }
      (if (is-eq eligible-milestone milestone-100)
        (merge claims { claimed-100: true })
        (if (is-eq eligible-milestone milestone-75)
          (merge claims { claimed-75: true })
          (if (is-eq eligible-milestone milestone-50)
            (merge claims { claimed-50: true })
            (merge claims { claimed-25: true })
          )
        )
      )
    )
    
    (try! (as-contract (stx-transfer? reward-amount tx-sender participant)))
    (ok reward-amount)
  )
)

(define-public (fund-reward-pool (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set reward-pool-balance (+ (var-get reward-pool-balance) amount))
    (ok (var-get reward-pool-balance))
  )
)


(define-map participant-lifetime-stats
  { participant: principal }
  {
    total-saved-all-time: uint,
    challenges-completed: uint,
    last-updated-block: uint
  }
)

(define-map participant-leaderboard-rank
  { participant: principal }
  { rank: uint, total-saved: uint, completed-challenges: uint }
)

(define-data-var top-saver principal tx-sender)
(define-data-var top-saver-amount uint u0)
(define-data-var total-leaderboard-participants uint u0)

(define-read-only (get-lifetime-stats (participant principal))
  (default-to
    { total-saved-all-time: u0, challenges-completed: u0, last-updated-block: u0 }
    (map-get? participant-lifetime-stats { participant: participant })
  )
)

(define-public (record-completion-stats)
  (let (
    (participant tx-sender)
    (current-block stacks-block-height)
    (challenge-data (unwrap! (map-get? challenges { participant: participant }) err-not-found))
    (lifetime (get-lifetime-stats participant))
    (new-total (+ (get total-saved-all-time lifetime) (get total-saved challenge-data)))
  )
    (asserts! (not (get is-active challenge-data)) err-challenge-not-active)
    (asserts! (>= (get total-saved challenge-data) (get target-amount challenge-data)) err-invalid-amount)
    
    (map-set participant-lifetime-stats
      { participant: participant }
      {
        total-saved-all-time: new-total,
        challenges-completed: (+ (get challenges-completed lifetime) u1),
        last-updated-block: current-block
      }
    )
    
    (if (> new-total (var-get top-saver-amount))
      (begin
        (var-set top-saver participant)
        (var-set top-saver-amount new-total)
        true
      )
      true
    )
    
    (ok new-total)
  )
)

(define-public (update-leaderboard-position)
  (let (
    (participant tx-sender)
    (stats (get-lifetime-stats participant))
    (total-saved (get total-saved-all-time stats))
    (completed (get challenges-completed stats))
    (current-rank-data (map-get? participant-leaderboard-rank { participant: participant }))
  )
    (asserts! (> total-saved u0) err-invalid-amount)
    
    (map-set participant-leaderboard-rank
      { participant: participant }
      { rank: u0, total-saved: total-saved, completed-challenges: completed }
    )
    
    (if (is-none current-rank-data)
      (var-set total-leaderboard-participants (+ (var-get total-leaderboard-participants) u1))
      true
    )
    
    (ok total-saved)
  )
)

(define-read-only (get-top-saver)
  {
    participant: (var-get top-saver),
    total-saved: (var-get top-saver-amount)
  }
)

(define-read-only (get-participant-stats (participant principal))
  (match (map-get? participant-leaderboard-rank { participant: participant })
    rank-data
    (some {
      total-saved: (get total-saved rank-data),
      completed-challenges: (get completed-challenges rank-data),
      lifetime-stats: (get-lifetime-stats participant)
    })
    none
  )
)

(define-read-only (get-total-participants)
  (var-get total-leaderboard-participants)
)

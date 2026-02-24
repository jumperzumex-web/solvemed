;; SolveMed - Medical Crowdsourced Problem Solving Platform
;; A blockchain-based system for tokenizing medical innovation through crowdsourced problem-solving

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-voted (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-problem-closed (err u106))
(define-constant err-invalid-input (err u107))
(define-constant err-deadline-passed (err u108))
(define-constant err-already-finalized (err u109))

;; Problem status types
(define-constant status-open u1)
(define-constant status-in-review u2)
(define-constant status-solved u3)
(define-constant status-closed u4)

;; Data Variables
(define-data-var problem-counter uint u0)
(define-data-var solution-counter uint u0)
(define-data-var min-reputation-to-vote uint u10)
(define-data-var voting-period uint u144) ;; blocks (~24 hours)

;; Data Maps

;; Problems: stores medical problems submitted to the platform
(define-map problems
  { problem-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    reward-amount: uint,
    status: uint,
    created-at: uint,
    deadline: uint,
    solution-count: uint,
    winning-solution: (optional uint)
  }
)

;; Solutions: stores proposed solutions to problems
(define-map solutions
  { solution-id: uint }
  {
    problem-id: uint,
    proposer: principal,
    description: (string-ascii 500),
    supporting-data: (string-ascii 200),
    submitted-at: uint,
    vote-count: uint,
    vote-weight: uint,
    is-finalized: bool
  }
)

;; User reputation: tracks contributor reputation scores
(define-map user-reputation
  { user: principal }
  {
    reputation-score: uint,
    problems-created: uint,
    solutions-submitted: uint,
    solutions-accepted: uint,
    total-rewards-earned: uint
  }
)

;; Votes: tracks which users voted for which solutions
(define-map votes
  { solution-id: uint, voter: principal }
  { vote-weight: uint, voted-at: uint }
)

;; Problem fundings: tracks reward pool for each problem
(define-map problem-funds
  { problem-id: uint }
  { amount: uint, claimed: bool }
)

;; Private Functions

;; Get or initialize user reputation
(define-private (get-user-rep (user principal))
  (default-to
    {
      reputation-score: u0,
      problems-created: u0,
      solutions-submitted: u0,
      solutions-accepted: u0,
      total-rewards-earned: u0
    }
    (map-get? user-reputation { user: user })
  )
)

;; Update user reputation score
(define-private (update-reputation (user principal) (points uint))
  (let
    (
      (current-rep (get-user-rep user))
      (new-score (+ (get reputation-score current-rep) points))
    )
    (map-set user-reputation
      { user: user }
      (merge current-rep { reputation-score: new-score })
    )
  )
)

;; Increment problem creation count for user
(define-private (increment-problems-created (user principal))
  (let
    (
      (current-rep (get-user-rep user))
    )
    (map-set user-reputation
      { user: user }
      (merge current-rep 
        { problems-created: (+ (get problems-created current-rep) u1) }
      )
    )
  )
)

;; Increment solution submission count for user
(define-private (increment-solutions-submitted (user principal))
  (let
    (
      (current-rep (get-user-rep user))
    )
    (map-set user-reputation
      { user: user }
      (merge current-rep 
        { solutions-submitted: (+ (get solutions-submitted current-rep) u1) }
      )
    )
  )
)

;; Check if deadline has passed
(define-private (is-deadline-passed (deadline uint))
  (> stacks-block-height deadline)
)

;; Public Functions

;; Create a new medical problem with reward pool
(define-public (create-problem 
    (title (string-ascii 100))
    (description (string-ascii 500))
    (reward-amount uint)
    (deadline uint)
  )
  (let
    (
      (problem-id (+ (var-get problem-counter) u1))
      (creator tx-sender)
    )
    (asserts! (> (len title) u0) err-invalid-input)
    (asserts! (> (len description) u0) err-invalid-input)
    (asserts! (> reward-amount u0) err-invalid-input)
    (asserts! (> deadline stacks-block-height) err-invalid-input)
    
    ;; Store problem details
    (map-set problems
      { problem-id: problem-id }
      {
        creator: creator,
        title: title,
        description: description,
        reward-amount: reward-amount,
        status: status-open,
        created-at: stacks-block-height,
        deadline: deadline,
        solution-count: u0,
        winning-solution: none
      }
    )
    
    ;; Initialize problem funding
    (map-set problem-funds
      { problem-id: problem-id }
      { amount: reward-amount, claimed: false }
    )
    
    ;; Update creator's reputation
    (increment-problems-created creator)
    (update-reputation creator u5)
    
    ;; Increment counter
    (var-set problem-counter problem-id)
    
    (ok problem-id)
  )
)

;; Submit a solution to a problem
(define-public (submit-solution
    (problem-id uint)
    (description (string-ascii 500))
    (supporting-data (string-ascii 200))
  )
  (let
    (
      (solution-id (+ (var-get solution-counter) u1))
      (proposer tx-sender)
      (problem (unwrap! (map-get? problems { problem-id: problem-id }) err-not-found))
    )
    (asserts! (> (len description) u0) err-invalid-input)
    (asserts! (is-eq (get status problem) status-open) err-problem-closed)
    (asserts! (not (is-deadline-passed (get deadline problem))) err-deadline-passed)
    
    ;; Store solution
    (map-set solutions
      { solution-id: solution-id }
      {
        problem-id: problem-id,
        proposer: proposer,
        description: description,
        supporting-data: supporting-data,
        submitted-at: stacks-block-height,
        vote-count: u0,
        vote-weight: u0,
        is-finalized: false
      }
    )
    
    ;; Update problem solution count
    (map-set problems
      { problem-id: problem-id }
      (merge problem { solution-count: (+ (get solution-count problem) u1) })
    )
    
    ;; Update proposer's reputation
    (increment-solutions-submitted proposer)
    (update-reputation proposer u3)
    
    ;; Increment solution counter
    (var-set solution-counter solution-id)
    
    (ok solution-id)
  )
)

;; Vote on a solution
(define-public (vote-on-solution (solution-id uint))
  (let
    (
      (voter tx-sender)
      (voter-rep (get-user-rep voter))
      (solution (unwrap! (map-get? solutions { solution-id: solution-id }) err-not-found))
      (problem (unwrap! (map-get? problems { problem-id: (get problem-id solution) }) err-not-found))
      (rep-weight (/ (get reputation-score voter-rep) u10))
      (vote-weight (if (> rep-weight u0) rep-weight u1))
    )
    ;; Check voter has minimum reputation
    (asserts! (>= (get reputation-score voter-rep) (var-get min-reputation-to-vote)) err-unauthorized)
    
    ;; Check problem is in review status
    (asserts! (is-eq (get status problem) status-in-review) err-invalid-status)
    
    ;; Check not already voted
    (asserts! (is-none (map-get? votes { solution-id: solution-id, voter: voter })) err-already-voted)
    
    ;; Record vote
    (map-set votes
      { solution-id: solution-id, voter: voter }
      { vote-weight: vote-weight, voted-at: stacks-block-height }
    )
    
    ;; Update solution vote counts
    (map-set solutions
      { solution-id: solution-id }
      (merge solution 
        {
          vote-count: (+ (get vote-count solution) u1),
          vote-weight: (+ (get vote-weight solution) vote-weight)
        }
      )
    )
    
    ;; Give voter reputation for participating
    (update-reputation voter u1)
    
    (ok true)
  )
)

;; Finalize a solution and distribute rewards
(define-public (finalize-solution (solution-id uint))
  (let
    (
      (solution (unwrap! (map-get? solutions { solution-id: solution-id }) err-not-found))
      (problem-id (get problem-id solution))
      (problem (unwrap! (map-get? problems { problem-id: problem-id }) err-not-found))
      (funding (unwrap! (map-get? problem-funds { problem-id: problem-id }) err-not-found))
      (proposer (get proposer solution))
      (reward (get amount funding))
    )
    ;; Only problem creator can finalize
    (asserts! (is-eq tx-sender (get creator problem)) err-unauthorized)
    
    ;; Check solution not already finalized
    (asserts! (not (get is-finalized solution)) err-already-finalized)
    
    ;; Check problem is in review or open status
    (asserts! (or (is-eq (get status problem) status-in-review) 
                  (is-eq (get status problem) status-open)) err-invalid-status)
    
    ;; Check funds not already claimed
    (asserts! (not (get claimed funding)) err-insufficient-funds)
    
    ;; Mark solution as finalized
    (map-set solutions
      { solution-id: solution-id }
      (merge solution { is-finalized: true })
    )
    
    ;; Update problem status to solved
    (map-set problems
      { problem-id: problem-id }
      (merge problem 
        {
          status: status-solved,
          winning-solution: (some solution-id)
        }
      )
    )
    
    ;; Mark funds as claimed
    (map-set problem-funds
      { problem-id: problem-id }
      (merge funding { claimed: true })
    )
    
    ;; Update winner's reputation
    (let
      (
        (winner-rep (get-user-rep proposer))
      )
      (map-set user-reputation
        { user: proposer }
        (merge winner-rep
          {
            solutions-accepted: (+ (get solutions-accepted winner-rep) u1),
            total-rewards-earned: (+ (get total-rewards-earned winner-rep) reward),
            reputation-score: (+ (get reputation-score winner-rep) u50)
          }
        )
      )
    )
    
    (ok true)
  )
)

;; Update problem status (owner or creator only)
(define-public (update-problem-status (problem-id uint) (new-status uint))
  (let
    (
      (problem (unwrap! (map-get? problems { problem-id: problem-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) 
                  (is-eq tx-sender (get creator problem))) err-unauthorized)
    (asserts! (<= new-status status-closed) err-invalid-input)
    
    (map-set problems
      { problem-id: problem-id }
      (merge problem { status: new-status })
    )
    
    (ok true)
  )
)

;; Close a problem without selecting a solution
(define-public (close-problem (problem-id uint))
  (let
    (
      (problem (unwrap! (map-get? problems { problem-id: problem-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) 
                  (is-eq tx-sender (get creator problem))) err-unauthorized)
    
    (map-set problems
      { problem-id: problem-id }
      (merge problem { status: status-closed })
    )
    
    (ok true)
  )
)

;; Update minimum reputation required to vote (owner only)
(define-public (set-min-reputation (new-min uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set min-reputation-to-vote new-min)
    (ok true)
  )
)

;; Update voting period (owner only)
(define-public (set-voting-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set voting-period new-period)
    (ok true)
  )
)

;; Read-only Functions

;; Get problem details
(define-read-only (get-problem (problem-id uint))
  (map-get? problems { problem-id: problem-id })
)

;; Get solution details
(define-read-only (get-solution (solution-id uint))
  (map-get? solutions { solution-id: solution-id })
)

;; Get user reputation
(define-read-only (get-user-reputation (user principal))
  (ok (get-user-rep user))
)

;; Get vote information
(define-read-only (get-vote (solution-id uint) (voter principal))
  (map-get? votes { solution-id: solution-id, voter: voter })
)

;; Get problem funding info
(define-read-only (get-problem-funding (problem-id uint))
  (map-get? problem-funds { problem-id: problem-id })
)

;; Get total problem count
(define-read-only (get-problem-count)
  (ok (var-get problem-counter))
)

;; Get total solution count
(define-read-only (get-solution-count)
  (ok (var-get solution-counter))
)

;; Get minimum reputation to vote
(define-read-only (get-min-reputation-to-vote)
  (ok (var-get min-reputation-to-vote))
)

;; Get voting period
(define-read-only (get-voting-period)
  (ok (var-get voting-period))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; Check if user has voted on solution
(define-read-only (has-voted (solution-id uint) (voter principal))
  (ok (is-some (map-get? votes { solution-id: solution-id, voter: voter })))
)

;; Get problem status label
(define-read-only (get-status-name (status uint))
  (if (is-eq status status-open)
    (ok "Open")
    (if (is-eq status status-in-review)
      (ok "In Review")
      (if (is-eq status status-solved)
        (ok "Solved")
        (if (is-eq status status-closed)
          (ok "Closed")
          err-invalid-status
        )
      )
    )
  )
)

;; title: solvemed
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;


;; bandwidth-meter contract
;; Estimates mental load from calendar + task complexity

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-load (err u101))
(define-constant err-user-not-found (err u102))
(define-constant err-invalid-complexity (err u103))
(define-constant err-threshold-exceeded (err u104))
(define-constant err-invalid-duration (err u105))

;; Data variables
(define-data-var max-load-capacity uint u1000)
(define-data-var high-load-threshold uint u750)
(define-data-var medium-load-threshold uint u500)
(define-data-var total-users uint u0)

;; Complexity weights for different task types
(define-constant complexity-low u10)
(define-constant complexity-medium u25)
(define-constant complexity-high u50)
(define-constant complexity-critical u100)

;; Data maps
(define-map user-loads
  principal
  {
    current-load: uint,
    peak-load: uint,
    total-tasks: uint,
    calendar-events: uint,
    last-updated: uint
  }
)

(define-map task-complexity
  { user: principal, task-id: uint }
  {
    complexity-score: uint,
    duration: uint,
    priority: uint,
    completed: bool
  }
)

(define-map load-history
  { user: principal, timestamp: uint }
  {
    load-value: uint,
    event-count: uint
  }
)

(define-map user-config
  principal
  {
    custom-max-load: uint,
    alert-threshold: uint,
    auto-track: bool
  }
)

;; Private functions
(define-private (is-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (calculate-load-level (load uint))
  (if (>= load (var-get high-load-threshold))
    u3
    (if (>= load (var-get medium-load-threshold))
      u2
      u1
    )
  )
)

;; Read-only functions
(define-read-only (get-user-load (user principal))
  (ok (default-to 
    { current-load: u0, peak-load: u0, total-tasks: u0, calendar-events: u0, last-updated: u0 }
    (map-get? user-loads user)
  ))
)

(define-read-only (get-task-details (user principal) (task-id uint))
  (ok (map-get? task-complexity { user: user, task-id: task-id }))
)

(define-read-only (get-load-level (user principal))
  (let (
    (user-data (unwrap! (map-get? user-loads user) err-user-not-found))
    (current-load (get current-load user-data))
  )
    (ok (calculate-load-level current-load))
  )
)

(define-read-only (get-capacity-remaining (user principal))
  (let (
    (user-data (unwrap! (map-get? user-loads user) err-user-not-found))
    (current-load (get current-load user-data))
    (max-capacity (var-get max-load-capacity))
  )
    (ok (if (> current-load max-capacity) u0 (- max-capacity current-load)))
  )
)

(define-read-only (is-overloaded (user principal))
  (let (
    (user-data (unwrap! (map-get? user-loads user) err-user-not-found))
    (current-load (get current-load user-data))
  )
    (ok (>= current-load (var-get high-load-threshold)))
  )
)

(define-read-only (get-load-statistics (user principal))
  (let (
    (user-data (unwrap! (map-get? user-loads user) err-user-not-found))
  )
    (ok {
      current: (get current-load user-data),
      peak: (get peak-load user-data),
      tasks: (get total-tasks user-data),
      events: (get calendar-events user-data),
      level: (calculate-load-level (get current-load user-data))
    })
  )
)

(define-read-only (get-max-capacity)
  (ok (var-get max-load-capacity))
)

(define-read-only (get-total-users)
  (ok (var-get total-users))
)

;; Public functions
(define-public (initialize-user)
  (let (
    (existing (map-get? user-loads tx-sender))
  )
    (if (is-none existing)
      (begin
        (map-set user-loads tx-sender {
          current-load: u0,
          peak-load: u0,
          total-tasks: u0,
          calendar-events: u0,
          last-updated: stacks-block-height
        })
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
      )
      (ok false)
    )
  )
)

(define-public (add-task (task-id uint) (complexity uint) (duration uint) (priority uint))
  (let (
    (user-data (unwrap! (map-get? user-loads tx-sender) err-user-not-found))
    (current-load (get current-load user-data))
    (new-load (+ current-load complexity))
    (new-peak (if (> new-load (get peak-load user-data)) new-load (get peak-load user-data)))
  )
    (asserts! (<= complexity complexity-critical) err-invalid-complexity)
    (asserts! (> duration u0) err-invalid-duration)
    
    (map-set task-complexity 
      { user: tx-sender, task-id: task-id }
      { complexity-score: complexity, duration: duration, priority: priority, completed: false }
    )
    
    (map-set user-loads tx-sender {
      current-load: new-load,
      peak-load: new-peak,
      total-tasks: (+ (get total-tasks user-data) u1),
      calendar-events: (get calendar-events user-data),
      last-updated: stacks-block-height
    })
    
    (ok new-load)
  )
)

(define-public (complete-task (task-id uint))
  (let (
    (task-data (unwrap! (map-get? task-complexity { user: tx-sender, task-id: task-id }) err-user-not-found))
    (user-data (unwrap! (map-get? user-loads tx-sender) err-user-not-found))
    (complexity (get complexity-score task-data))
    (current-load (get current-load user-data))
    (new-load (if (>= current-load complexity) (- current-load complexity) u0))
  )
    (map-set task-complexity
      { user: tx-sender, task-id: task-id }
      (merge task-data { completed: true })
    )
    
    (map-set user-loads tx-sender
      (merge user-data { current-load: new-load, last-updated: stacks-block-height })
    )
    
    (ok new-load)
  )
)

(define-public (add-calendar-event (duration uint))
  (let (
    (user-data (unwrap! (map-get? user-loads tx-sender) err-user-not-found))
    (event-load (/ duration u10))
    (current-load (get current-load user-data))
    (new-load (+ current-load event-load))
  )
    (asserts! (> duration u0) err-invalid-duration)
    
    (map-set user-loads tx-sender {
      current-load: new-load,
      peak-load: (if (> new-load (get peak-load user-data)) new-load (get peak-load user-data)),
      total-tasks: (get total-tasks user-data),
      calendar-events: (+ (get calendar-events user-data) u1),
      last-updated: stacks-block-height
    })
    
    (ok new-load)
  )
)

(define-public (record-load-snapshot)
  (let (
    (user-data (unwrap! (map-get? user-loads tx-sender) err-user-not-found))
    (current-load (get current-load user-data))
  )
    (map-set load-history
      { user: tx-sender, timestamp: stacks-block-height }
      { load-value: current-load, event-count: (get calendar-events user-data) }
    )
    (ok true)
  )
)

(define-public (set-user-config (custom-max uint) (alert-threshold uint) (auto-track bool))
  (begin
    (map-set user-config tx-sender {
      custom-max-load: custom-max,
      alert-threshold: alert-threshold,
      auto-track: auto-track
    })
    (ok true)
  )
)

;; Admin functions
(define-public (set-max-capacity (new-capacity uint))
  (begin
    (asserts! (is-owner) err-owner-only)
    (var-set max-load-capacity new-capacity)
    (ok true)
  )
)

(define-public (set-thresholds (high uint) (medium uint))
  (begin
    (asserts! (is-owner) err-owner-only)
    (asserts! (> high medium) err-invalid-load)
    (var-set high-load-threshold high)
    (var-set medium-load-threshold medium)
    (ok true)
  )
)

;; auto-throttle contract
;; Limits new tasks and notifications when load exceeds threshold

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-throttled (err u201))
(define-constant err-user-not-found (err u202))
(define-constant err-invalid-priority (err u203))
(define-constant err-invalid-rate (err u204))
(define-constant err-not-throttled (err u205))

;; Throttle levels
(define-constant throttle-none u0)
(define-constant throttle-low u1)
(define-constant throttle-medium u2)
(define-constant throttle-high u3)
(define-constant throttle-critical u4)

;; Priority levels
(define-constant priority-critical u4)
(define-constant priority-high u3)
(define-constant priority-medium u2)
(define-constant priority-low u1)

;; Data variables
(define-data-var global-throttle-enabled bool true)
(define-data-var notification-rate-limit uint u10)
(define-data-var total-throttled-users uint u0)
(define-data-var total-blocked-tasks uint u0)

;; Data maps
(define-map throttle-status
  principal
  {
    is-throttled: bool,
    throttle-level: uint,
    blocked-tasks: uint,
    allowed-tasks: uint,
    last-notification: uint,
    notification-count: uint
  }
)

(define-map task-queue
  { user: principal, task-id: uint }
  {
    priority: uint,
    queued-at: uint,
    allowed: bool,
    reason: (string-ascii 50)
  }
)

(define-map user-overrides
  principal
  {
    manual-override: bool,
    override-until: uint,
    bypass-throttle: bool
  }
)

(define-map throttle-config
  principal
  {
    min-priority: uint,
    max-notifications: uint,
    auto-recover: bool,
    recovery-rate: uint
  }
)

(define-map notification-log
  { user: principal, timestamp: uint }
  {
    notification-type: (string-ascii 30),
    was-sent: bool
  }
)

;; Private functions
(define-private (is-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (should-throttle (level uint) (priority uint))
  (if (>= priority priority-critical)
    false
    (if (is-eq level throttle-critical)
      true
      (if (is-eq level throttle-high)
        (< priority priority-high)
        (if (is-eq level throttle-medium)
          (< priority priority-medium)
          false
        )
      )
    )
  )
)

(define-private (calculate-throttle-level (load uint))
  (if (>= load u900)
    throttle-critical
    (if (>= load u750)
      throttle-high
      (if (>= load u500)
        throttle-medium
        (if (>= load u300)
          throttle-low
          throttle-none
        )
      )
    )
  )
)

;; Read-only functions
(define-read-only (get-throttle-status (user principal))
  (ok (default-to
    { is-throttled: false, throttle-level: u0, blocked-tasks: u0, allowed-tasks: u0, last-notification: u0, notification-count: u0 }
    (map-get? throttle-status user)
  ))
)

(define-read-only (is-throttled (user principal))
  (let (
    (status (default-to
      { is-throttled: false, throttle-level: u0, blocked-tasks: u0, allowed-tasks: u0, last-notification: u0, notification-count: u0 }
      (map-get? throttle-status user)
    ))
  )
    (ok (get is-throttled status))
  )
)

(define-read-only (can-accept-task (user principal) (priority uint))
  (let (
    (status (default-to
      { is-throttled: false, throttle-level: u0, blocked-tasks: u0, allowed-tasks: u0, last-notification: u0, notification-count: u0 }
      (map-get? throttle-status user)
    ))
    (override-data (map-get? user-overrides user))
  )
    (ok (or
      (not (get is-throttled status))
      (and (is-some override-data) (get bypass-throttle (unwrap-panic override-data)))
      (not (should-throttle (get throttle-level status) priority))
    ))
  )
)

(define-read-only (get-task-queue-status (user principal) (task-id uint))
  (ok (map-get? task-queue { user: user, task-id: task-id }))
)

(define-read-only (get-notification-limit (user principal))
  (let (
    (config (map-get? throttle-config user))
  )
    (ok (if (is-some config)
      (get max-notifications (unwrap-panic config))
      (var-get notification-rate-limit)
    ))
  )
)

(define-read-only (get-global-stats)
  (ok {
    throttled-users: (var-get total-throttled-users),
    blocked-tasks: (var-get total-blocked-tasks),
    throttle-enabled: (var-get global-throttle-enabled)
  })
)

;; Public functions
(define-public (initialize-throttle)
  (let (
    (existing (map-get? throttle-status tx-sender))
  )
    (if (is-none existing)
      (begin
        (map-set throttle-status tx-sender {
          is-throttled: false,
          throttle-level: u0,
          blocked-tasks: u0,
          allowed-tasks: u0,
          last-notification: u0,
          notification-count: u0
        })
        (ok true)
      )
      (ok false)
    )
  )
)

(define-public (activate-throttle (load uint))
  (let (
    (status (default-to
      { is-throttled: false, throttle-level: u0, blocked-tasks: u0, allowed-tasks: u0, last-notification: u0, notification-count: u0 }
      (map-get? throttle-status tx-sender)
    ))
    (level (calculate-throttle-level load))
  )
    (map-set throttle-status tx-sender
      (merge status {
        is-throttled: true,
        throttle-level: level
      })
    )
    (if (not (get is-throttled status))
      (var-set total-throttled-users (+ (var-get total-throttled-users) u1))
      false
    )
    (ok level)
  )
)

(define-public (deactivate-throttle)
  (let (
    (status (unwrap! (map-get? throttle-status tx-sender) err-user-not-found))
  )
    (asserts! (get is-throttled status) err-not-throttled)
    
    (map-set throttle-status tx-sender
      (merge status {
        is-throttled: false,
        throttle-level: throttle-none
      })
    )
    (var-set total-throttled-users (if (> (var-get total-throttled-users) u0) (- (var-get total-throttled-users) u1) u0))
    (ok true)
  )
)

(define-public (check-task-admission (task-id uint) (priority uint))
  (let (
    (status (unwrap! (map-get? throttle-status tx-sender) err-user-not-found))
    (should-block (and (get is-throttled status) (should-throttle (get throttle-level status) priority)))
  )
    (asserts! (and (>= priority priority-low) (<= priority priority-critical)) err-invalid-priority)
    
    (if should-block
      (begin
        (map-set task-queue { user: tx-sender, task-id: task-id }
          { priority: priority, queued-at: stacks-block-height, allowed: false, reason: "throttled-load-high" }
        )
        (map-set throttle-status tx-sender
          (merge status { blocked-tasks: (+ (get blocked-tasks status) u1) })
        )
        (var-set total-blocked-tasks (+ (var-get total-blocked-tasks) u1))
        (err u201)
      )
      (begin
        (map-set task-queue { user: tx-sender, task-id: task-id }
          { priority: priority, queued-at: stacks-block-height, allowed: true, reason: "accepted" }
        )
        (map-set throttle-status tx-sender
          (merge status { allowed-tasks: (+ (get allowed-tasks status) u1) })
        )
        (ok true)
      )
    )
  )
)

(define-public (request-notification (notification-type (string-ascii 30)))
  (let (
    (status (unwrap! (map-get? throttle-status tx-sender) err-user-not-found))
    (notification-count (get notification-count status))
    (last-notification (get last-notification status))
    (blocks-since-last (- stacks-block-height last-notification))
  )
    (if (and (get is-throttled status) (>= notification-count (var-get notification-rate-limit)))
      (begin
        (map-set notification-log { user: tx-sender, timestamp: stacks-block-height }
          { notification-type: notification-type, was-sent: false }
        )
        (ok false)
      )
      (begin
        (map-set notification-log { user: tx-sender, timestamp: stacks-block-height }
          { notification-type: notification-type, was-sent: true }
        )
        (map-set throttle-status tx-sender
          (merge status {
            notification-count: (+ notification-count u1),
            last-notification: stacks-block-height
          })
        )
        (ok true)
      )
    )
  )
)

(define-public (set-manual-override (enable bool) (duration uint))
  (begin
    (map-set user-overrides tx-sender {
      manual-override: enable,
      override-until: (+ stacks-block-height duration),
      bypass-throttle: enable
    })
    (ok true)
  )
)

(define-public (configure-throttle (min-priority uint) (max-notifications uint) (auto-recover bool) (recovery-rate uint))
  (begin
    (asserts! (and (>= min-priority u1) (<= min-priority u4)) err-invalid-priority)
    (asserts! (> recovery-rate u0) err-invalid-rate)
    
    (map-set throttle-config tx-sender {
      min-priority: min-priority,
      max-notifications: max-notifications,
      auto-recover: auto-recover,
      recovery-rate: recovery-rate
    })
    (ok true)
  )
)

(define-public (reset-notification-count)
  (let (
    (status (unwrap! (map-get? throttle-status tx-sender) err-user-not-found))
  )
    (map-set throttle-status tx-sender
      (merge status { notification-count: u0 })
    )
    (ok true)
  )
)

;; Admin functions
(define-public (set-global-throttle (enabled bool))
  (begin
    (asserts! (is-owner) err-owner-only)
    (var-set global-throttle-enabled enabled)
    (ok true)
  )
)

(define-public (set-notification-rate-limit (limit uint))
  (begin
    (asserts! (is-owner) err-owner-only)
    (var-set notification-rate-limit limit)
    (ok true)
  )
)

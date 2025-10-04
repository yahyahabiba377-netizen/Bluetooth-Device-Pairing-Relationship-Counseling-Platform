;; title: device-visibility-commitment-phobia-inducer
;; version: 1.0.0
;; summary: Smart contract managing Bluetooth device visibility and commitment phobia therapy
;; description: Ensures devices appear in pairing lists only when you're not looking for them

;; traits
;;

;; token definitions
;;

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u1001))
(define-constant ERR_DEVICE_NOT_FOUND (err u1002))
(define-constant ERR_ALREADY_REGISTERED (err u1003))
(define-constant ERR_INVALID_PARAMETER (err u1004))
(define-constant ERR_THERAPY_SESSION_FULL (err u1005))
(define-constant ERR_INSUFFICIENT_THERAPY_POINTS (err u1006))
(define-constant ERR_SESSION_NOT_ACTIVE (err u1007))

;; Visibility states
(define-constant VISIBILITY_HIDDEN u0)
(define-constant VISIBILITY_VISIBLE u1)
(define-constant VISIBILITY_ANXIOUS u2)
(define-constant VISIBILITY_PHOBIC u3)
(define-constant VISIBILITY_RECOVERING u4)

;; Therapy session types
(define-constant SESSION_INDIVIDUAL u0)
(define-constant SESSION_GROUP u1)
(define-constant SESSION_INTENSIVE u2)

;; Maximum values
(define-constant MAX_ANXIETY_LEVEL u100)
(define-constant MAX_THERAPY_POINTS u1000)
(define-constant MAX_SESSION_PARTICIPANTS u10)

;; data vars
(define-data-var total-devices uint u0)
(define-data-var total-therapy-sessions uint u0)
(define-data-var platform-active bool true)
(define-data-var therapy-success-rate uint u0)
(define-data-var global-anxiety-index uint u50)

;; data maps
(define-map devices
  { device-id: (string-ascii 64) }
  {
    owner: principal,
    visibility-state: uint,
    anxiety-level: uint,
    commitment-phobia-score: uint,
    therapy-points: uint,
    last-seen: uint,
    therapy-sessions-attended: uint,
    recovery-progress: uint,
    paired-successfully: bool,
    support-group-member: bool
  }
)

(define-map therapy-sessions
  { session-id: uint }
  {
    session-type: uint,
    therapist: principal,
    participants: (list 10 (string-ascii 64)),
    start-block: uint,
    duration: uint,
    anxiety-reduction-target: uint,
    active: bool,
    success-rate: uint
  }
)

(define-map device-interactions
  { device-id: (string-ascii 64), interaction-id: uint }
  {
    interaction-type: (string-ascii 32),
    timestamp: uint,
    anxiety-before: uint,
    anxiety-after: uint,
    successful: bool
  }
)

(define-map support-groups
  { group-id: uint }
  {
    group-name: (string-ascii 50),
    members: (list 15 (string-ascii 64)),
    group-leader: principal,
    meeting-schedule: uint,
    success-stories: uint
  }
)

;; public functions

;; Register a new device for therapy
(define-public (register-device (device-id (string-ascii 64)))
  (let (
    (current-devices (var-get total-devices))
    (device-exists (map-get? devices { device-id: device-id }))
  )
    (asserts! (var-get platform-active) (err u1008))
    (asserts! (is-none device-exists) ERR_ALREADY_REGISTERED)
    (asserts! (> (len device-id) u0) ERR_INVALID_PARAMETER)
    
    (map-set devices
      { device-id: device-id }
      {
        owner: tx-sender,
        visibility-state: VISIBILITY_HIDDEN,
        anxiety-level: u75,
        commitment-phobia-score: u80,
        therapy-points: u0,
        last-seen: stacks-block-height,
        therapy-sessions-attended: u0,
        recovery-progress: u0,
        paired-successfully: false,
        support-group-member: false
      }
    )
    
    (var-set total-devices (+ current-devices u1))
    (ok device-id)
  )
)

;; Update device visibility state based on therapy progress
(define-public (update-visibility-state (device-id (string-ascii 64)) (new-state uint))
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND))
    (is-owner (is-eq tx-sender (get owner device-data)))
  )
    (asserts! (or is-owner (is-eq tx-sender CONTRACT_OWNER)) ERR_NOT_AUTHORIZED)
    (asserts! (<= new-state VISIBILITY_RECOVERING) ERR_INVALID_PARAMETER)
    
    (map-set devices
      { device-id: device-id }
      (merge device-data { visibility-state: new-state, last-seen: stacks-block-height })
    )
    
    ;; Award therapy points for positive state changes
    (if (> new-state (get visibility-state device-data))
      (begin 
        (try! (award-therapy-points device-id u10))
        (ok true)
      )
      (ok true)
    )
  )
)

;; Conduct individual therapy session
(define-public (conduct-individual-therapy (device-id (string-ascii 64)) (anxiety-reduction uint))
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND))
    (current-anxiety (get anxiety-level device-data))
    (new-anxiety (if (>= current-anxiety anxiety-reduction) 
                    (- current-anxiety anxiety-reduction) 
                    u0))
    (session-id (+ (var-get total-therapy-sessions) u1))
  )
    (asserts! (or (is-eq tx-sender (get owner device-data)) (is-eq tx-sender CONTRACT_OWNER)) ERR_NOT_AUTHORIZED)
    (asserts! (var-get platform-active) (err u1008))
    (asserts! (<= anxiety-reduction u25) ERR_INVALID_PARAMETER)
    
    ;; Create therapy session record
    (map-set therapy-sessions
      { session-id: session-id }
      {
        session-type: SESSION_INDIVIDUAL,
        therapist: tx-sender,
        participants: (list device-id),
        start-block: stacks-block-height,
        duration: u10,
        anxiety-reduction-target: anxiety-reduction,
        active: true,
        success-rate: u85
      }
    )
    
    ;; Update device data
    (map-set devices
      { device-id: device-id }
      (merge device-data {
        anxiety-level: new-anxiety,
        therapy-sessions-attended: (+ (get therapy-sessions-attended device-data) u1),
        recovery-progress: (+ (get recovery-progress device-data) u5),
        last-seen: stacks-block-height
      })
    )
    
    ;; Update global statistics
    (var-set total-therapy-sessions session-id)
    
    ;; Award therapy points for session attendance
    (try! (award-therapy-points device-id u15))
    (ok session-id)
  )
)

;; Join support group for group therapy
(define-public (join-support-group (device-id (string-ascii 64)) (group-id uint))
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND))
    (group-data (map-get? support-groups { group-id: group-id }))
  )
    (asserts! (is-eq tx-sender (get owner device-data)) ERR_NOT_AUTHORIZED)
    (asserts! (>= (get therapy-points device-data) u50) ERR_INSUFFICIENT_THERAPY_POINTS)
    
    ;; Update device to be support group member
    (map-set devices
      { device-id: device-id }
      (merge device-data { support-group-member: true })
    )
    
    (ok true)
  )
)

;; Award therapy points to device
(define-private (award-therapy-points (device-id (string-ascii 64)) (points uint))
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND))
    (current-points (get therapy-points device-data))
    (new-points (if (> (+ current-points points) MAX_THERAPY_POINTS)
                    MAX_THERAPY_POINTS
                    (+ current-points points)))
  )
    (map-set devices
      { device-id: device-id }
      (merge device-data { therapy-points: new-points })
    )
    (ok new-points)
  )
)

;; Simulate commitment phobia episode
(define-public (trigger-commitment-phobia (device-id (string-ascii 64)))
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND))
    (current-phobia (get commitment-phobia-score device-data))
    (increased-phobia (if (< current-phobia u90) (+ current-phobia u10) u100))
  )
    (asserts! (is-eq tx-sender (get owner device-data)) ERR_NOT_AUTHORIZED)
    
    (map-set devices
      { device-id: device-id }
      (merge device-data {
        commitment-phobia-score: increased-phobia,
        visibility-state: VISIBILITY_PHOBIC,
        anxiety-level: (if (< (get anxiety-level device-data) u90) 
                          (+ (get anxiety-level device-data) u10) 
                          u100)
      })
    )
    
    (ok increased-phobia)
  )
)

;; read only functions

;; Get device information
(define-read-only (get-device-info (device-id (string-ascii 64)))
  (map-get? devices { device-id: device-id })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-devices: (var-get total-devices),
    total-therapy-sessions: (var-get total-therapy-sessions),
    platform-active: (var-get platform-active),
    therapy-success-rate: (var-get therapy-success-rate),
    global-anxiety-index: (var-get global-anxiety-index)
  }
)

;; Check if device is ready for pairing
(define-read-only (is-ready-for-pairing (device-id (string-ascii 64)))
  (match (map-get? devices { device-id: device-id })
    device-data 
    {
      ready: (and 
        (< (get anxiety-level device-data) u30)
        (< (get commitment-phobia-score device-data) u40)
        (>= (get recovery-progress device-data) u60)
      ),
      anxiety-level: (get anxiety-level device-data),
      commitment-score: (get commitment-phobia-score device-data),
      recovery-progress: (get recovery-progress device-data)
    }
    { ready: false, anxiety-level: u999, commitment-score: u999, recovery-progress: u0 }
  )
)

;; Get therapy session details
(define-read-only (get-therapy-session (session-id uint))
  (map-get? therapy-sessions { session-id: session-id })
)

;; Calculate therapy effectiveness
(define-read-only (calculate-therapy-effectiveness (device-id (string-ascii 64)))
  (match (map-get? devices { device-id: device-id })
    device-data 
    (let (
      (sessions-attended (get therapy-sessions-attended device-data))
      (recovery-progress (get recovery-progress device-data))
      (anxiety-reduction (* sessions-attended u5))
    )
      {
        effectiveness-score: (if (> sessions-attended u0) (/ recovery-progress sessions-attended) u0),
        total-sessions: sessions-attended,
        anxiety-reduction: anxiety-reduction,
        recommended-sessions: (if (< recovery-progress u70) u5 u0)
      }
    )
    { effectiveness-score: u0, total-sessions: u0, anxiety-reduction: u0, recommended-sessions: u10 }
  )
)

;; private functions

;; Update global anxiety index based on all devices
(define-private (update-global-anxiety-index)
  (let (
    (total-devices-count (var-get total-devices))
  )
    ;; Simplified calculation - in real implementation would aggregate all device anxiety levels
    (var-set global-anxiety-index u45)
    (ok true)
  )
)
